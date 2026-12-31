import unittest
import tempfile
from pathlib import Path
from unittest.mock import patch
from types import SimpleNamespace
from finish_ios import ready, verify_assets, checksum, finish, Hold
from quality import check_lesson
from test_luna import response


class FinishTest(unittest.TestCase):
    def test_any_pending_or_unproved_data_prevents_release(self):
        args = [
            dict(batches=[{}], total=dict(questions=7)),
            dict(complete=1, pending=0, active=0, verifying=0, expiry_unconfirmed=0),
            dict(primary_screened=True, deferred=[], verified=1),
            dict(
                batches=2,
                failed=0,
                pending=0,
                unique=10,
                ready=10,
                approved=6,
                complete=6,
            ),
            dict(ready=6, processed=6, totals=dict(questions=7, luna=6)),
        ]
        self.assertTrue(ready(*args, 1))
        for index, wrong in [
            (
                1,
                dict(
                    active=1, verifying=1, expiry_unconfirmed=1, pending=1, complete=0
                ),
            ),
            (2, dict(primary_screened=False, deferred=["held"], verified=0)),
            (3, dict(failed=1, pending=1, approved=7, complete=5, ready=9, batches=1)),
        ]:
            for k, v in wrong.items():
                with patch.dict(args[index], {k: v}):
                    self.assertFalse(ready(*args, 1))
        with patch.dict(args[-1], ready=5), self.assertRaises(Hold):
            ready(*args, 1)
        with patch.dict(args[-1]["totals"], questions=8), self.assertRaises(Hold):
            ready(*args, 1)

    def test_incomplete_run_has_no_external_side_effect(self):
        with (
            patch("finish_ios.preflight", return_value=None),
            patch("finish_ios.github") as net,
            patch("finish_ios.activate") as activate,
        ):
            self.assertFalse(finish(SimpleNamespace(plan="fixture", activate=True)))
            net.assert_not_called()
            activate.assert_not_called()

    def test_only_expected_verified_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "a"
            path.write_bytes(b"version")
            paths = {"a": path}
            item = dict(state="uploaded", size=7, digest="sha256:" + checksum(path))
            verify_assets(paths, {"a": item})
            verify_assets(paths, {}, partial=True)
            for remote in [
                {},
                {"a": item, "extra": item},
                {"a": dict(item, size=5)},
                {"a": dict(item, digest="mismatch")},
            ]:
                with self.assertRaises(Hold):
                    verify_assets(paths, remote)

    def test_preserve_interactive_slots(self):
        ref = dict(
            book=dict(grade=4),
            lesson=dict(id="lesson"),
            original=[dict(id=1, numberTask={})],
        )
        q = dict(
            slot=1,
            question="排序",
            options=list("abcd"),
            answer="a,b,c,d",
            type="word_order",
            hint="检查",
            spoken="读一读",
            explanation="看看顺序",
            action="rewrite",
            reason="",
        )
        blind = dict(slot=1, risk="ok", reason="", answer=q["answer"])
        result = check_lesson(ref, response([q]), response([blind]))[0]
        self.assertIn("protected_interaction", result["errors"])
