import json
import unittest
from quality import check_lesson
from second_pass import body
from test_luna import response
from references import enrich
from plan import DATA,read
from voice import manifest
from pathlib import Path
from tempfile import TemporaryDirectory


class Quality(unittest.TestCase):
    def test_book_and_page(self):
        for key,num,title in [("chinese-g6up",2,"灯光"),("science-g6down",4,"白醋")]:
            p=DATA/"books"/key/"lessons"/f"{key}-u{num}-exam.json"
            if not p.exists(): self.skipTest("local source pack required")
            lesson=read(p)
            # The current exam can change with each release. Supply a stable query
            # to test retrieval against the real textbook, not an old exam theme.
            query = "阅读《灯光》，找出描写。" if title == "灯光" else "观察白醋和小苏打。"
            ref=enrich(dict(book=dict(id=key),lesson=dict(id=lesson["id"],title=lesson["title"],unitNumber=num),
                            knowledge={},original=[dict(question=query)]))
            self.assertTrue(ref["unit_notes"])
            if title=="灯光":
                passage=next(x for x in ref["passages"] if x["title"]==title)
                self.assertEqual(passage["pdfPage"],31)
                text=passage["text"]
                self.assertGreater(len(text),1000)
                self.assertIn("亲爱的战友",text)
            else:
                self.assertEqual([x["pdfPage"] for x in ref["passages"]],[66,67,68])
                text=next(x["text"] for x in ref["passages"] if x["pdfPage"]==67)
                self.assertIn("三勺白醋",text)
                self.assertIn("一勺小苏打",text)

    def test_hidden_answer_and_mismatch(self):
        ref=dict(book=dict(id="g",grade=4),lesson={"id":"test"},passages=[],original=[dict(knowledge_point="词语")])
        q=dict(slot=1,question="从小到大",options=list("21436587"),answer="A-6,B-5,C-8,D-7",type="matching",
               hint="检查",spoken="请配对",explanation="未提供给复核模型",action="rewrite",reason="")
        data=json.loads(body(ref,[q])["input"])["items"][0]
        for key in ("answer","explanation","reason"):
            self.assertNotIn(key,data)
        blind=dict(slot=1,risk="ok",reason="",answer="A-2,B-1,C-4,D-3")
        result=check_lesson(ref,response([q]),response([blind]))[0]
        self.assertEqual(result["candidate"]["answer"],blind["answer"])
        result=check_lesson(ref,response([q]),response([{**blind,"answer":"A-1,B-2,C-4,D-3"}]))[0]
        self.assertIn("disagree",result["errors"])

    def test_tts_quarantine_and_dedup(self):
        row=dict(candidate=dict(action="rewrite",slot=1,spoken="比一比"),book="g",grade=1,
                 subject="math",lesson="g1",errors=[])
        with TemporaryDirectory() as d:
            p=Path(d)
            (p/"screened.jsonl").write_text("\n".join(json.dumps(x) for x in [
                row,dict(row,lesson="g2"),dict(row,lesson="g3",errors=["ambiguous"])]))
            items,links=manifest(p)
            self.assertEqual((len(items),len(links)),(1,2))


if __name__=="__main__":
    unittest.main()
