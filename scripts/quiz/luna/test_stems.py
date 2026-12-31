"""Offline invariants for regenerating existing IDs rather than adding extra exercises."""

from pathlib import Path
import json
import sqlite3
import tempfile
import unittest
from unittest.mock import patch
from plan import pack
from standard_store import connect
from standard import claim
from stem_plan import NEW, KIND, build
from stem_run import ingest, check, init, signature
from stem_finish import remaining, record_declines
from stem_display import adapt
from sync_ios import stage_workshop
from test_luna import response


def item(**fields):
    return dict(
        dict(
            type="calculation",
            question="车上有9人，下车3人，还剩几人？",
            spoken="车上有九人，下车三人，还剩几人？",
            answer="6",
            options=[],
            action="rewrite",
            reason="",
            explanation="九减三等于六。",
            hint="用车上的人数减去下车人数。",
            slot=1,
        ),
        **fields,
    )


def old(i):
    return dict(
        id=i,
        type="calculation",
        question="算一算，2+5等于多少？",
        answer="7",
        options=[],
    )


class Stems(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name)
        self.db = connect(self.base / "a.db")
        self.addCleanup(self.db.close)
        with patch("stem_run.RUN", self.base):
            init(self.db)
        self.ref = dict(
            book=dict(id="b", subject="math", grade=1), lesson=dict(id="u1")
        )
        self.req = build(self.ref, [old(11), old(12)], [])
        self.uid = self.req["custom_id"]
        self.group = dict(positions=[3, 7], request=self.req)
        self.db.execute(
            "insert into calls(uid,job,kind,state,n) values(?,?,?,?,?)",
            (self.uid, "job", KIND, "received", 2),
        )
        self.db.commit()

    def test_wire(self):
        body = self.req["body"]
        self.assertEqual(
            (body["model"], body["reasoning"]["effort"]), ("gpt-6-luna", "high")
        )
        self.assertTrue(body["text"]["format"]["strict"])
        self.assertEqual(
            NEW["properties"]["items"]["items"]["properties"]["action"]["enum"],
            ["rewrite"],
        )
        self.assertFalse(body["store"])

    def test_sparse_slots_and_duplicates(self):
        ingest(
            self.db,
            self.req,
            response([item(slot=2), item(slot=1), item(slot=1)]),
            [3, 7],
        )
        row = self.db.execute("select slot,data from stem_slots").fetchone()
        self.assertEqual((row[0], json.loads(row[1])["candidate"]["id"]), (7, 12))
        self.assertEqual(
            self.db.execute("select slot from stem_rejected").fetchone()[0], 3
        )
        with self.assertRaises(sqlite3.IntegrityError):
            ingest(self.db, self.req, response([item(slot=2)]), [3, 7])

    def test_explicit_missing_only(self):
        ingest(self.db, self.req, response([item(slot=2)]), [3, 7])
        jobs = remaining(self.db, {self.uid: self.group}, 1)
        self.db.execute("update calls set state='held'")
        with self.assertRaises(ValueError):
            remaining(self.db, {self.uid: self.group}, 1)
        self.assertNotIn(self.uid, jobs)
        fix = next(iter(jobs.values()))
        self.assertEqual(fix["positions"], [3])
        ref = json.loads(fix["request"]["body"]["input"])
        self.assertEqual(ref["original"][0]["id"], 11)
        self.assertEqual(ref["locked"][0]["question"], item()["question"])

    def test_explicit_400_preserves_reserve_and_timeout_stays_held(self):
        self.db.execute(
            "update calls set state='held',cost=99,details='APITimeoutError None'"
        )
        base = {self.uid: self.group}
        record_declines(self.db, base)
        self.assertEqual(
            self.db.execute("select state from calls").fetchone()[0], "held"
        )
        self.db.execute("update calls set details='BadRequestError 400'")
        record_declines(self.db, base)
        self.assertEqual(
            self.db.execute("select state,cost from calls").fetchone(), ("declined", 99)
        )
        jobs = remaining(self.db, base, 1)
        self.assertNotIn(self.uid, jobs)
        self.assertEqual(next(iter(jobs.values()))["positions"], [3, 7])

    def test_budget_and_fence(self):
        self.db.execute("update calls set state='queued'")
        self.db.commit()
        with patch("standard.LIMIT", 1):
            self.assertFalse(claim(self.db, self.uid, self.req, 0, kind=KIND))
        with self.assertRaises(ValueError):
            claim(self.db, self.uid, self.req, 0)
        self.assertTrue(claim(self.db, self.uid, self.req, 0, kind=KIND))
        with self.assertRaises(ValueError):
            claim(self.db, self.uid, self.req, 0, kind=KIND)

    def test_no_fallback(self):
        avoid = {signature(old(1)["question"])}
        for q in [
            item(action="keep"),
            item(question="算一算，８+１等于多少!"),
            item(spoken=""),
            item(answer="６个人"),
            item(type="fill_blank_text"),
        ]:
            self.assertIsNotNone(check(q, old(1), 1, avoid))
        self.assertIsNone(check(item(), old(1), 1, avoid))

    def test_picture_identity(self):
        original = dict(
            old(1),
            numberTask={"visual": {"count": 2}},
            type="choice",
            answer="2",
            options=["1", "2", "3"],
        )
        q = item(
            type="choice",
            answer="B",
            options=original["options"],
            question="给苹果点上标记，一共能点几次？",
        )
        self.assertTrue(check(dict(q, answer="A"), original, 1, set()))
        self.assertTrue(check(dict(q, options=["3", "2", "1"]), original, 1, set()))
        self.assertIsNone(check(q, original, 1, set()))
        self.assertEqual(q["answer"], "2")

    def test_shapes_and_quotes(self):
        from companion import jobs, speech

        row = dict(
            subject="math",
            grade=1,
            candidate=item(
                type="matching",
                options=["长方形", "圆", "三角形", "平行四边形", "▱", "△", "○", "▭"],
            ),
        )
        spoken = [j["text"] for j in jobs(row)]
        self.assertTrue(all(len(t) > 5 for t in spoken[-4:]))
        self.assertTrue(set(spoken[-4:]).isdisjoint(spoken[2:6]))
        self.assertEqual(speech("”", "options")["text"], "后双引号")

    def test_display(self):
        q = item(question="水还剩空格升。", spoken="水还剩空格升。")
        self.assertEqual(adapt(q)["question"], "水还剩____升。")
        self.assertEqual(adapt(q)["spoken"], q["spoken"])
        q = item(question="请在空格里写上答案。")
        self.assertEqual(adapt(q), q)

    def test_workshop_copy_only(self):
        base = self.base
        folder = base / "data/books/g1up/lessons"
        folder.mkdir(parents=True)
        path = folder / "task.json"
        data = [
            dict(
                id=i,
                question="看图",
                type="choice",
                options=["1", "2", "3"],
                answer="1",
                numberTask=dict(visual=dict(count=1)),
            )
            for i in range(18)
        ]
        (base / "number-workshop.json").write_text(pack(data))
        for i, q in enumerate(data):
            q["question"] = "点一点，第" + str(i) + "图有几个？"
        path.write_text(pack(dict(questions=data)))
        with patch("sync_ios.BUNDLE", base):
            with self.assertRaises(ValueError):
                stage_workshop(base, base / "out.json")
            stage_workshop(base, base / "out.json", rewrite=True)
            for change in [
                dict(answer="2"),
                dict(options=["2", "3", "1"]),
                dict(numberTask=dict(visual=dict(count=3))),
            ]:
                path.write_text(
                    pack(dict(questions=[dict(data[0], **change), *data[1:]]))
                )
                with self.assertRaises(ValueError):
                    stage_workshop(base, base / "out.json", rewrite=True)
