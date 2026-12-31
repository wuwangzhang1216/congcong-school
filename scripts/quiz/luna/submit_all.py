"""Preflight every remaining shard, then submit concurrently without waiting for inference."""
from concurrent.futures import ThreadPoolExecutor, as_completed
from batch import ledger, submit, load_batch
from client import client
from plan import ROOT, OUT, read, LIMIT, USD


def send(db_path, api, batch):
    db=ledger(db_path)
    try:
        submit(api,db,batch)
    finally:
        db.close()


def run():
    path=ROOT/".git"/"luna-usage.sqlite"
    db=ledger(path)
    jobs=dict(db.execute("SELECT hash,id FROM jobs"))
    if not all(jobs.values()) or (OUT/"PAUSE").exists():
        raise SystemExit("Unresolved job or queue paused")
    api=client()
    todo=[b for b in read(OUT/"plan.json")["batches"] if b["sha256"] not in jobs]
    if not todo:
        return
    seen={uid for uid, in db.execute("SELECT uid FROM submitted")}
    spent=db.execute("SELECT COALESCE(SUM(units),0) FROM jobs").fetchone()[0]
    tokens=db.execute("SELECT COALESCE(SUM(cap),0) FROM tokens").fetchone()[0]
    for b in todo:
        _, reqs=load_batch(b)
        if seen.intersection(reqs):
            raise ValueError("Duplicate request")
        seen.update(reqs)
        spent+=b["units"]
        tokens+=b["units"]-4*b["output_cap"]
    if spent>LIMIT or tokens>550_000_000:
        raise ValueError("Full plan exceeds cap")
    print(len(todo),sum(b["questions"] for b in todo),spent/USD,tokens,flush=True)
    failures=[]
    with ThreadPoolExecutor(max_workers=min(len(todo),32)) as pool:
        tasks={pool.submit(send,path,api,b):b for b in todo}
        for future in as_completed(tasks):
            exc=future.exception()
            if exc:
                failures.append((tasks[future]["file"],type(exc).__name__,getattr(exc,"status_code",None)))
    if failures:
        raise SystemExit(str(failures))


if __name__=="__main__":
    run()
