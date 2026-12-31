"""Offline tests. No credentials, network or current run directory needed."""

import unittest
import tempfile
from pathlib import Path
from unittest.mock import patch
from standard_store import connect, normalize
import standard


class StandardTests(unittest.TestCase):
    def setUp(self):
        self.ids = {"a": 1, "b": 2}
        self.usage = dict(input_tokens=10, output_tokens=100, total_tokens=110)
        self.status = dict(
            status="cancelled",
            request_counts=dict(total=2, completed=1, failed=0),
            usage=self.usage.copy(),
        )
        self.output = dict(
            a=dict(custom_id="a", response=dict(body=dict(usage=self.usage)))
        )

    def test_partial_overload(self):
        errors = {
            "b": dict(
                custom_id="b",
                response=dict(
                    status_code=503, body=dict(error=dict(code="server_is_overloaded"))
                ),
            )
        }
        self.assertEqual(
            standard.receipt(self.status, self.ids, self.output, errors), {"b"}
        )
        self.status["usage"]["output_tokens"] += 1
        with self.assertRaises(ValueError):
            standard.receipt(self.status, self.ids, self.output, errors)

    def test_repair_coordinate_system(self):
        from standard_store import slot_map

        def case(seq):
            return slot_map([dict(slot=s) for s in seq], [2, 4], True)

        self.assertEqual(case([2, 4])[1]["slot"], 2)
        self.assertEqual(case([1, 2])[1]["slot"], 1)
        self.assertEqual(case([2]), {})
        self.assertEqual(case([2, 2]), {})

    def test_cancel_partial(self):
        self.assertEqual(
            standard.receipt(self.status, self.ids, self.output, {}), {"b"}
        )
        err = dict(
            b=dict(custom_id="b", error=dict(code="batch_cancelled"), response=None)
        )
        self.assertEqual(
            standard.receipt(self.status, self.ids, self.output, err), {"b"}
        )
        err["b"]["error"]["usage"] = self.usage
        self.status["request_counts"]["failed"] = 1
        self.assertFalse(standard.receipt(self.status, self.ids, self.output, err))

    def test_no_midflight_replay(self):
        for state in ["in_progress", "cancelling", "completed", "failed"]:
            with self.assertRaises(ValueError):
                standard.receipt(
                    dict(self.status, status=state), self.ids, self.output, {}
                )

    def test_missing_usage_or_result(self):
        for change in [
            dict(usage=None),
            dict(usage=dict(self.usage, input_tokens=20)),
            dict(request_counts=dict(total=2, completed=2, failed=0)),
        ]:
            with self.assertRaises(ValueError):
                standard.receipt(dict(self.status, **change), self.ids, self.output, {})

    def test_crash_fence(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "test.sqlite"
            db = connect(path)
            req = {"body": {"max_output_tokens": 128}}
            db.execute(
                "insert into calls(uid,kind,state) values('a','standard','queued')"
            )
            db.commit()
            with patch.object(standard, "LIMIT", 1):
                self.assertFalse(standard.claim(db, "a", req, 0))
            self.assertFalse(standard.claim(db, "a", req, standard.MAX_TOKENS))
            self.assertTrue(standard.claim(db, "a", req, 0))
            db.close()
            db = connect(path)
            with self.assertRaises(ValueError):
                standard.claim(db, "a", req, 0)
            self.assertEqual(
                db.execute("select cost,tokens from calls").fetchone(),
                standard.envelope(req),
            )
            db.close()

    def test_shuffle(self):
        q = dict(
            type="matching",
            answer="A-1,B-2,C-3,D-4",
            options=list("abcd1234"),
            action="rewrite",
        )
        normalize(q)
        self.assertEqual(
            [q["options"][int(pair[-1]) + 3] for pair in q["answer"].split(",")],
            list("1234"),
        )
        q = dict(
            type="word_order", answer="a,b,c", options=list("abc"), action="rewrite"
        )
        normalize(q)
        self.assertEqual(q["options"], list("bca"))
        self.assertEqual(q["answer"], "a,b,c")


class FinalContentTests(unittest.TestCase):
    def test_visual_identity(self):
        from materialize import same_exercise

        row = {
            "question": "一共有几个苹果？",
            "options": ["4", "5", "6"],
            "numberTask": {"visual": {"count": 5, "layout": "line"}},
        }
        other = {**row, "numberTask": {"visual": {"count": 5, "layout": "scatter"}}}
        self.assertFalse(same_exercise(row, other))
        self.assertTrue(same_exercise(row, dict(row, options=["6", "5", "4"])))

    def test_valid_letter_options(self):
        from standard_store import playable

        r = dict(type="choice", options=["P", "R", "V", "B"], answer="B")
        self.assertTrue(playable(r))
        self.assertEqual(r["answer"], "R")
        self.assertTrue(
            playable(dict(type="choice", options=["May", "may", "MAY"], answer="B"))
        )
        self.assertFalse(
            playable(dict(type="choice", options=["May", "may", "May"], answer="B"))
        )
        self.assertTrue(
            playable(
                dict(type="word_order", options=["A", "B", "a", "b"], answer="A,a,B,b")
            )
        )
        self.assertFalse(
            playable(
                dict(type="word_order", options=["A", "B", "a", "b"], answer="A,a,B,B")
            )
        )

    def test_edge_punctuation(self):
        from companion import speech

        for raw, text in {
            ":": "冒号",
            "：“": "冒号，前双引号",
            "。”": "句号，后双引号",
            "(": "左括号",
            ")": "右括号",
        }.items():
            self.assertEqual(speech(raw, "options")["text"], text)

    def test_workshop_preserves_core(self):
        from sync_ios import stage_workshop
        import json

        with tempfile.TemporaryDirectory() as tmp, patch("sync_ios.BUNDLE", Path(tmp)):
            base = Path(tmp)
            lesson = base / "data/books/g1up/lessons"
            lesson.mkdir(parents=True)
            questions = [
                dict(
                    id=i,
                    question="练习",
                    answer=str(i),
                    audio={"question": "old"},
                    numberTask={"visual": {"count": i}},
                )
                for i in range(18)
            ]
            (base / "number-workshop.json").write_text(json.dumps(questions))
            for q in questions:
                q.update(audio={"question": "new"}, hint="数一数")
            path = lesson / "test.json"
            path.write_text(json.dumps(dict(questions=questions)))
            stage_workshop(base, base / "new.json")
            self.assertEqual(json.loads((base / "new.json").read_bytes()), questions)
            questions[0]["numberTask"]["visual"]["count"] = 2
            path.write_text(json.dumps(dict(questions=questions)))
            with self.assertRaises(ValueError):
                stage_workshop(base, base / "new.json")
