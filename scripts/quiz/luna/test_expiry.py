"""Exercise the real SQLite send fence with an offline Batch API."""

from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from batch import claim, ledger
from expiry import Hold, poll, split, send
from plan import MODEL, digest, pack, reserve


def encode(items):
    return "".join(pack(x) + "\n" for x in items).encode()


def error(uid, code="batch_expired"):
    return dict(custom_id=uid, response=None, error=dict(code=code))


def good(uid):
    return dict(
        custom_id=uid,
        response=dict(body={"usage": {"input_tokens": 1, "output_tokens": 2}}),
        error=None,
    )


class Job(SimpleNamespace):
    def model_dump(self, **kwargs):
        return vars(self).copy()


class Provider:
    def __init__(self, blob):
        self.files = SimpleNamespace(
            create=self.upload,
            content=lambda fid: SimpleNamespace(content=self.data[fid]),
        )
        self.batches = SimpleNamespace(
            create=self.create,
            retrieve=lambda jid: self.jobs[jid],
            list=lambda **_: list(self.jobs.values()),
        )
        self.data = {"original": blob}
        self.jobs = {}
        self.timeout = False
        self.new("root", "original", {"sha256": digest(blob)})

    def new(self, jid, file, meta):
        j = Job(
            id=jid,
            input_file_id=file,
            metadata=meta,
            status="in_progress",
            endpoint="/v1/responses",
            output_file_id=None,
            error_file_id=None,
            request_counts=dict(
                total=len(self.data[file].splitlines()), completed=0, failed=0
            ),
            usage=dict(input_tokens=0, output_tokens=0, total_tokens=0),
        )
        self.jobs[jid] = j
        return j

    def upload(self, file, purpose):
        fid = "upload-" + str(len(self.data))
        self.data[fid] = file[1]
        return SimpleNamespace(id=fid)

    def create(self, input_file_id, endpoint, completion_window, metadata):
        j = self.new("child" + str(len(self.jobs)), input_file_id, metadata)
        if self.timeout:
            raise TimeoutError()
        return j

    def finish(self, jid, output=(), errors=(), status="expired"):
        j = self.jobs[jid]
        j.status = status
        j.request_counts.update(completed=len(output), failed=len(errors))
        j.usage = dict(
            input_tokens=len(output),
            output_tokens=2 * len(output),
            total_tokens=3 * len(output),
        )
        if output:
            j.output_file_id = jid + "-out"
            self.data[j.output_file_id] = encode(output)
        if errors:
            j.error_file_id = jid + "-err"
            self.data[j.error_file_id] = encode(errors)


class ExpiryTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        self.enterContext(patch("expiry.OUT", self.out))
        self.path = self.out / "input.jsonl"
        self.ids = ["a", "b", "c"]
        self.requests = [
            dict(
                custom_id=x,
                method="POST",
                url="/v1/responses",
                body=dict(
                    model=MODEL, max_output_tokens=80, reasoning=dict(effort="high")
                ),
            )
            for x in self.ids
        ]
        self.blob = encode(self.requests)
        self.path.write_bytes(self.blob)
        self.api = Provider(self.blob)
        self.db = ledger(self.out / "ledger")
        self.addCleanup(self.db.close)
        self.batch = dict(
            sha256=digest(self.blob),
            units=sum(map(reserve, self.requests)),
            output_cap=240,
        )
        claim(self.db, self.batch, self.ids)
        with self.db:
            self.db.execute("update jobs set id='root',state='in_progress'")
        self.initial = self.totals()

    def totals(self):
        return self.db.execute(
            "select sum(units),sum(cap),(select count(*) from submitted) from jobs join tokens using(hash)"
        ).fetchone()

    def run_poll(self, submit=True):
        return poll(self.api, self.db, self.batch, "root", self.path, resubmit=submit)

    def test_never_speculate(self):
        for status in [
            "in_progress",
            "validating",
            "finalizing",
            "cancelled",
            "failed",
            "cancelling",
        ]:
            self.api.jobs["root"].status = status
            self.assertIsNone(self.run_poll())
        self.api.finish("root", errors=list(map(error, self.ids)))
        self.assertIsNone(self.run_poll(False))
        self.assertEqual(len(self.api.jobs), 1)

    def test_repeated_partial_and_full_expiration(self):
        self.api.finish("root", [good("b")], [error("c"), error("a")])
        self.run_poll()
        self.run_poll()
        self.assertEqual(len(self.api.jobs), 2)
        self.assertEqual(
            self.api.data[self.api.jobs["child1"].input_file_id],
            encode(self.requests[::2]),
        )
        self.api.finish("child1", errors=[error("a"), error("c")])
        self.run_poll()
        self.api.finish(
            "child2", [good("c")], [error("a", "server_error")], status="completed"
        )
        result = self.run_poll()
        self.assertEqual(result.output, encode([good("b"), good("c")]))
        self.assertEqual(result.errors, encode([error("a", "server_error")]))
        self.assertEqual(self.run_poll(), result)
        self.assertEqual(len(self.api.jobs), 3)
        self.assertEqual(self.initial, self.totals())

    def test_no_files_strict_zero_only(self):
        self.api.finish("root")
        self.api.jobs["root"].usage["input_tokens"] = 3
        with self.assertRaises(Hold):
            self.run_poll()
        self.api.jobs["root"].usage = None
        with self.assertRaises(Hold):
            self.run_poll()
        self.api.finish("root")
        self.run_poll()
        self.assertEqual(
            self.api.data[self.api.jobs["child1"].input_file_id], self.blob
        )

    def test_ambiguous_create_reconciles_without_repost(self):
        self.api.finish("root", errors=list(map(error, self.ids)))
        self.api.timeout = True
        with self.assertRaises(TimeoutError):
            self.run_poll()
        child = self.api.jobs.pop("child1")
        with self.assertRaises(Hold):
            self.run_poll()
        self.api.jobs["child1"] = child
        self.run_poll()
        self.api.finish("child1", list(map(good, self.ids)), status="completed")
        self.assertEqual(self.run_poll().output, encode(list(map(good, self.ids))))
        self.assertEqual(len(self.api.jobs), 2)

    def test_second_writer_cannot_submit(self):
        self.api.finish("root")
        self.run_poll()
        other = ledger(self.out / "ledger")
        self.addCleanup(other.close)
        send(self.api, other, "root", "root", self.blob, self.blob, "attempt", 3)
        self.assertEqual(len(self.api.jobs), 2)

    def test_guard_changed_input_pause_missing_reservation_or_over_budget(self):
        self.api.finish("root")
        self.path.write_bytes(self.blob + b" ")
        with self.assertRaises(Hold):
            self.run_poll()
        self.path.write_bytes(self.blob)
        (self.out / "PAUSE").touch()
        with self.assertRaises(Hold):
            self.run_poll()
        (self.out / "PAUSE").unlink()
        with patch("expiry.LIMIT", 1), self.assertRaises(Hold):
            self.run_poll()
        with self.db:
            self.db.execute("delete from submitted where uid='a'")
        with self.assertRaises(Hold):
            self.run_poll()
        self.assertEqual(len(self.api.jobs), 1)

    def test_bad_or_uncertain_id_holds(self):
        self.api.finish("root", errors=list(map(error, self.ids)))
        for rows in [
            [error("a")],
            [error("b"), error("c"), error("b")],
            [error("x"), error("a"), error("c")],
            [error("a"), error("b"), {**error("c"), "response": {}}],
            [error("a"), error("b"), {**error("c"), "usage": {"total_tokens": 10}}],
        ]:
            with self.assertRaises(Hold):
                split(vars(self.api.jobs["root"]), b"", encode(rows), self.ids)
        self.assertEqual(len(self.api.jobs), 1)

    def test_zero_expired_does_not_retry_completed(self):
        self.api.finish("root", list(map(good, self.ids)))
        self.assertEqual(len(self.run_poll().output.splitlines()), 3)
        self.assertEqual(len(self.api.jobs), 1)
