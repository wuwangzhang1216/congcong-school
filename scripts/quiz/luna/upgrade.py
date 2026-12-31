"""Rebuild only unpaid work. Preserve immutable receipts and stable lesson order."""
import json
import tiktoken
from batch import ledger,load_batch
from plan import OUT, ROOT, pack, read, request, reserve, digest, USD
from references import enrich, EXTRA

def upgrade():
    if not (OUT/'PAUSE').exists():
        raise SystemExit("Pause first")
    db=ledger(ROOT/'.git'/'luna-usage.sqlite')
    sent={h for h, in db.execute('SELECT hash FROM jobs')}
    enc=tiktoken.get_encoding('o200k_base')
    base=read(OUT/'plan.json')
    report={}
    for b in base['batches']:
        if b['sha256'] in sent:continue
        _,reqs=load_batch(b,for_submit=False)
        req_list=[]
        for req in reqs.values():
            r=enrich(json.loads(req['body']['input']))
            prompt=req['body']['instructions'].removesuffix(EXTRA)+EXTRA
            req_list.append(request(r,prompt))
            report[r['lesson']['id']]=dict(book=r['book']['id'],references=len(r['passages']),
                notes=len(r.get('unit_notes',[])),titles=r['unmatched_titles'],outline=bool(r['outline']))
        lines=list(map(pack,req_list))
        blob=('\n'.join(lines)+'\n').encode()
        h=digest(blob)
        name=b['file'][:8]+'-'+h[:12]+'.jsonl'
        b.update(file=name,sha256=h,input_est=sum(len(enc.encode_ordinary(s)) for s in lines),
                 units=sum(map(reserve,req_list)),revision=3)
        (OUT/name).write_bytes(blob)
    for k in base["total"]:
        base["total"][k]=sum(b[k] for b in base['batches'])
    print(base["total"],base["total"]["units"]/USD,len(report),sum(bool(r["references"]) for r in report.values()),sum(not r["outline"] for r in report.values()))
    (OUT/'sources.json').write_text(json.dumps(report,ensure_ascii=False,indent=1))
    (OUT/'plan-next.json').write_text(json.dumps(base,indent=2))

if __name__=='__main__':
    upgrade()
