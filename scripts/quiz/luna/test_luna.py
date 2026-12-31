import json
import sqlite3
import unittest
from jsonschema import ValidationError
from batch import claim, ledger
from plan import LIMIT
from validate import parse, audit, check_answer


def response(items):
    content = [{"type":"output_text","text":json.dumps({"items":items})}]
    return {"status":"completed","output":[{"type":"message","content":content}]}


class Checks(unittest.TestCase):
    def setUp(self):
        self.item = dict(slot=1, action="rewrite", type="calculation", answer="9",
                         question="3+6", options=[], hint="从六向后数三次", spoken="三加六是多少",
                         explanation="6加3等于9", reason="")
        self.ref = dict(book={"id":"x","grade":1},lesson={"id":"l"},original=[{"id":23}])

    def test_strict(self):
        with self.assertRaises(ValidationError):
            parse(response([{**self.item,"extra":1}]))
        with self.assertRaises(ValidationError):
            parse(response([{"slot":1}]))
        with self.assertRaises(ValueError):
            parse({"status":"incomplete"})
        with self.assertRaises(ValueError):
            parse({"status":"completed","output":[{"type":"message","content":[{"type":"refusal"}]}]})

    def test_identity(self):
        self.assertEqual(audit(self.ref,response([self.item]))["questions"][0]["id"],23)
        for rows in ([], [self.item,self.item], [{**self.item,"slot":2}]):
            with self.assertRaises(ValueError):
                audit(self.ref,response(rows))
        self.ref["original"][0]["numberTask"] = {}
        with self.assertRaises(ValueError):
            audit(self.ref,response([self.item]))

    def test_answers(self):
        for kind, opts, good, bad in [
            ("matching", list("abcdefgh"), "A-2,B-1,C-4,D-3","A-2,B-1,C-4,D-4"),
            ("word_order", ["are","you","How"],"How,are,you","How,are,I"),
            ("fill_blank", [],"0.5","1/2"),
            ("choice", ["红","蓝","绿"],"C","D"),
            ("true_false", [],"对","Y")]:
            self.assertTrue(check_answer(dict(type=kind,options=opts,answer=good)))
            self.assertFalse(check_answer(dict(type=kind,options=opts,answer=bad)))

    def test_duplicate_and_limit(self):
        db = ledger(":memory:")
        claim(db,{"sha256":"a","units":LIMIT-1,"output_cap":370000000},["one"])
        with self.assertRaises(sqlite3.IntegrityError):
            claim(db,{"sha256":"b","units":1},["one"])
        with self.assertRaises(ValueError):
            claim(db,{"sha256":"c","units":2},["two"])
        claim(db,{"sha256":"d","units":1},["two"])
        db.close()


if __name__ == "__main__":
    unittest.main()
