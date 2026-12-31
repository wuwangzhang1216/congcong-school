from plan import OUT, read, pack, request, reserve, USD, digest
from references import enrich, EXTRA
from batch import load_batch
from second_pass import body,client
from validate import parse
from quality import check_lesson
import json
from concurrent.futures import ThreadPoolExecutor

def run(req):
    ref=enrich(json.loads(req["body"]["input"]))
    req=request(ref,req["body"]["instructions"]+EXTRA)
    uid=req["custom_id"]
    sub=OUT/"recheck"/uid
    sub.mkdir(parents=True,exist_ok=True)
    (sub/"reference.json").write_text(json.dumps(ref,ensure_ascii=False,indent=2))
    def call(name,payload):
        target=sub/(name+".json")
        if not target.exists():
            if reserve({"body":payload})*2>USD/8: raise ValueError("recheck budget")
            result=client().responses.create(**payload)
            target.write_text(result.model_dump_json())
        return read(target)
    raw=call("lesson",req["body"])
    items=parse(raw)
    verify=call("solve",body(ref,items))
    rows=check_lesson(ref,raw,verify)
    (sub/"result.json").write_text(json.dumps(rows,ensure_ascii=False,indent=2))
    print(uid,ref["lesson"]["id"],[(p.get("title"),p.get("pdfPage"),len(p["text"])) for p in ref["passages"]],flush=True)

if __name__=="__main__":
    _,reqs=load_batch(read(OUT/"plan.json")["batches"][0],for_submit=False)
    tests=[req for req in reqs.values() if json.loads(req["body"]["input"])["lesson"]["id"] in
           ("chinese-g6up-u2-exam","science-g6down-u4-exam")]
    assert len(tests)==2
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(run,tests))
