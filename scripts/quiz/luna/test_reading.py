"""Offline coverage for curriculum mapping, media identities, grading and no-replay rules."""

from pathlib import Path
import tempfile
import unittest
from reading_plan import request, KIND
from reading_budget import claim_reading
from reading_content import question
from reading_edge import attach, read_grid
from standard import NANO, MAX_TOKENS
from standard_store import connect

JOB = dict(slot="english-g3up-2026-r3-u1-1", ref=dict(grade=3, subject="english"))
SENTENCES = ["The bus is at the bus stop.", "We can see it."]


def q(kind, parts=(), answer="", stem="Match the items.", grade=3, ev=(1,)):
    raw = dict(
        kind=kind,
        parts=parts,
        answer=answer,
        stem=stem,
        why="文中说明了地点。",
        evidence=ev,
        skill="detail",
    )
    return question(raw, 1, dict(JOB, ref=dict(JOB["ref"], grade=grade)), SENTENCES)


class ReadingTests(unittest.TestCase):
    def test_wire(self):
        req = request(JOB)
        b = req["body"]
        self.assertEqual(b["model"], "gpt-6-luna")
        self.assertEqual(b["reasoning"]["effort"], "high")
        self.assertTrue(b["text"]["format"]["strict"])
        self.assertFalse(b["store"])
        self.assertEqual(req, request(JOB))
        self.assertNotEqual(req, request(JOB, dict(attempt=1)))

    def test_mapping(self):
        pairs = q(
            "pairs",
            ["first", "one", "second", "two", "third", "three", "fourth", "four"],
        )
        self.assertEqual(pairs["type"], "matching")
        for i, p in enumerate(pairs["answer"].split(",")):
            self.assertEqual(
                pairs["options"][3 + int(p[-1])], ["one", "two", "three", "four"][i]
            )
        order = q("order", ["first", "second", "last"])
        self.assertEqual(order["answer"], "first,second,last")
        self.assertNotEqual(order["answer"].split(","), order["options"])
        choice = q("choice", ["red", "green", "blue"], "green")
        self.assertEqual(choice["options"]["ABCD".index(choice["answer"])], "green")
        self.assertEqual(q("number", answer="42")["type"], "fill_blank")

    def test_alphabet(self):
        item = q("pairs", list("AaBbCcDd"))
        self.assertEqual(
            item["options"][:4], ["Capital A", "Capital B", "Capital C", "Capital D"]
        )
        self.assertEqual(
            set(item["options"][4:]), {"Small a", "Small b", "Small c", "Small d"}
        )
        item = q("choice", ["B", "D", "A"], "B")
        self.assertEqual(item["options"]["ABCD".index(item["answer"])], "Capital B")
        self.assertEqual(q("true_false", answer="True")["answer"], "对")
        with self.assertRaises(ValueError):
            q("pairs", list("AaBbCcCa"))

    def test_avoid_ambiguous_answers(self):
        for fn in (
            lambda: q("pairs", ["red", "a", "blue", "b", "yellow", "b", "pink", "d"]),
            lambda: q("cloze", answer="bus stop", stem="Where do we wait?"),
            lambda: q("cloze", answer="bus stop", stem="At the ___.", grade=2),
            lambda: q("cloze", answer="corner", stem="At the ___."),
            lambda: q("choice", ["A", "B", "C"], "D"),
            lambda: q("true_false", answer="对", ev=(0,)),
            lambda: q("order", ["start", "start", "end"]),
        ):
            with self.assertRaises(ValueError):
                fn()

    def test_diagram_audio(self):
        self.assertEqual(read_grid("■□／■■"), "第1行，实格，空格。第2行，实格，实格。")
        self.assertEqual(
            read_grid("■表示实格，□表示空格，／隔开各行。"),
            "实心方格表示实格，空心方格表示空格，斜线隔开各行。",
        )
        self.assertEqual(read_grid("4 + 2"), "4 + 2")

    def test_edge(self):
        row = dict(
            sentences=[dict(text=t) for t in SENTENCES],
            questions=[q("cloze", answer="bus stop", stem="At the ___.")],
        )
        clips = attach(row, JOB["ref"])
        audio = row["questions"][0]["audio"]
        self.assertEqual(len(clips), 4)
        self.assertEqual(audio["options"], [])
        prompt = clips[audio["question"].removeprefix("/audio/")]
        self.assertIn("blank", prompt["text"])
        self.assertNotIn("bus", prompt["text"])
        self.assertEqual(prompt["language"], "English")
        self.assertEqual(attach(row, JOB["ref"]), clips)

    def test_budget(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = connect(Path(tmp) / "test.sqlite")
            req = request(JOB)
            db.execute(
                "insert into calls(uid,kind,state) values('x',?,'queued')", (KIND,)
            )
            db.commit()
            self.assertFalse(claim_reading(db, "x", req, 95 * NANO, 0))
            self.assertFalse(claim_reading(db, "x", req, 0, MAX_TOKENS))
            self.assertTrue(claim_reading(db, "x", req, 0, 0))
            with self.assertRaises(ValueError):
                claim_reading(db, "x", req, 0, 0)
            db.close()


if __name__ == "__main__":
    unittest.main()
