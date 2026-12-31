"""Isolate confirmed defects only in the new, unpublished run, preserving paid receipts."""

import json
import sys
from standard_store import connect
from standard import require
from stem_plan import KIND, RUN
from plan import digest, read


def isolate(db, findings, apply=False):
    require(not (RUN / "DRAINED").exists(), "finished bank")
    db.execute("begin immediate")
    try:
        db.execute(
            """create table if not exists stem_findings(book text,lesson text,slot integer,uid text,data text,reason text,primary key(book,lesson,slot,uid))"""
        )
        for f in findings:
            k = f["book"], f["lesson"], f["slot"]
            if db.execute(
                "select 1 from stem_findings where book=? and lesson=? and slot=? and uid=?",
                (*k, f["uid"]),
            ).fetchone():
                continue
            item = db.execute(
                """select s.uid,s.data,c.state,c.job from stem_slots s join calls c using(uid)
                           where s.book=? and s.lesson=? and s.slot=?""",
                k,
            ).fetchone()
            require(
                item
                and item[0] == f["uid"]
                and item[2] == "received"
                and item[3] == KIND + "_0",
                "not a first-round answer",
            )
            uid, data, _, _ = item
            q = json.loads(data)["candidate"]
            require(
                f["id"] == q["id"]
                and f["question"] == q["question"]
                and f["sha"] == digest(data.encode()),
                "unexpected content",
            )
            require(f["reason"].strip() and not q.get("numberTask"), "invalid finding")
            db.execute(
                "insert into stem_findings values(?,?,?,?,?,?)",
                (*k, uid, data, f["reason"]),
            )
            db.execute(
                "insert into stem_rejected values(?,?,?,?,?,?)",
                (uid, *k, f["reason"], q["question"]),
            )
            c = db.execute(
                "delete from stem_slots where book=? and lesson=? and slot=? and uid=?",
                (*k, uid),
            )
            require(c.rowcount == 1, "record changed")
            print("isolated" if apply else "candidate", k, flush=True)
        if apply:
            db.commit()
    finally:
        db.rollback()


if __name__ == "__main__":
    isolate(connect(), read(RUN / "findings.json"), sys.argv[1:] == ["--apply"])
