"""Resolve only confirmed rejected slots. Never replay a paid or uncertain request."""

import json
import time
import sys
from collections import Counter
from plan import read, pack, digest
from standard_store import connect, lock, durable, D
from standard import STOP, RESP, check_ledger, require
from stem_plan import build, RUN, KIND
from stem_run import run_round, groups, report, signature


def record_declines(db, jobs):
    """Keep the full reservation. A 400 is an explicit refusal, not a missing response."""
    with db:
        for uid, n in db.execute(
            "select uid,n from calls where kind=? and state='held' and details='BadRequestError 400'",
            (KIND,),
        ).fetchall():
            if uid not in jobs:
                continue
            g = jobs[uid]
            require(
                not (RESP / (uid + ".json")).exists() and len(g["positions"]) == n,
                "ambiguous 400",
            )
            ref = json.loads(g["request"]["body"]["input"])
            require(
                not db.execute(
                    "select 1 from stem_slots where uid=?", (uid,)
                ).fetchone(),
                "partial response",
            )
            for slot in g["positions"]:
                db.execute(
                    "insert into stem_rejected values(?,?,?,?,?,?)",
                    (uid, ref["book"]["id"], ref["lesson"]["id"], slot, "HTTP 400", ""),
                )
            c = db.execute(
                "update calls set state='declined' where uid=? and state='held'", (uid,)
            )
            require(c.rowcount == 1, "unexpected state")
            print("Explicit HTTP 400, keeping reservation", uid, n, flush=True)


def remaining(db, base, seq):
    ready = {
        (b, k, s): json.loads(d)["candidate"]
        for b, k, s, d in db.execute("select book,lesson,slot,data from stem_slots")
    }
    failed = {}
    for uid, b, k, s, why, text in db.execute(
        """select r.* from stem_rejected r join calls using(uid) where state in ('received','declined') and kind=? order by r.rowid""",
        (KIND,),
    ):
        failed.setdefault((b, k, s), []).append(dict(issue=why, question=text))
    jobs = {}
    n = 0
    for g in base.values():
        ref = json.loads(g["request"]["body"]["input"])
        book, lesson = ref["book"]["id"], ref["lesson"]["id"]
        slots = []
        originals = []
        avoid = []
        locked = list(ref["locked"])
        for slot, old in zip(g["positions"], ref["original"], strict=True):
            key = book, lesson, slot
            if key in ready:
                q = ready[key]
                locked.append({k: q[k] for k in ("question", "type", "options")})
                continue
            require(key in failed, "unknown billing state for " + str(key))
            originals.append(old)
            slots.append(slot)
            avoid.append(dict(slot=len(slots), previous=failed[key]))
        if slots:
            n += len(slots)
            # One request per lesson in a round. Include already written questions in
            # the next context so simultaneous requests cannot produce duplicates.
            if any(e["issue"] == "HTTP 400" for a in avoid for e in a["previous"]):
                slots, originals, avoid = slots[:2], originals[:2], avoid[:2]
            req = build(ref, originals, locked, dict(round=seq, excluded=avoid))
            uid = req["custom_id"]
            require(uid not in base and uid not in jobs, "duplicate replacement")
            jobs[uid] = dict(positions=slots, request=req)

    require(
        len(ready) + n == sum(len(g["positions"]) for g in base.values()),
        "unknown slots",
    )
    return jobs


def verify(db):
    targets = {
        (t["book"], t["lesson"], t["slot"]): t for t in read(RUN / "targets.json")
    }
    kinds = Counter()
    subjects = Counter()
    pictures = 0
    for b, lesson, s, d in db.execute(
        "select book,lesson,slot,data from stem_slots join calls using(uid) where kind=? and state='received'",
        (KIND,),
    ):
        row = json.loads(d)
        e = targets.pop((b, lesson, s))
        q = row["candidate"]
        require(
            (row["book"], row["lesson"], row["slot"], q["slot"], q["id"])
            == (b, lesson, s, s, e["id"]),
            "identity drift",
        )
        require(
            q["action"] == "rewrite"
            and signature(q["question"]) != signature(e["question"]),
            "old stem",
        )
        pictures += int("numberTask" in q)
        kinds[q["type"]] += 1
        subjects[row["subject"]] += 1
    require(
        not targets
        and pictures == 18
        and subjects == read(RUN / "plan.json")["subjects"],
        "partial coverage",
    )
    audit = dict(
        questions=sum(kinds.values()),
        pictures=pictures,
        types=kinds,
        subjects=subjects,
        unchanged=0,
    )
    durable(RUN / "rewritten.json", pack(audit).encode())
    print(audit, flush=True)


def finish(db):
    _guard = lock("standard")
    base = groups()
    legacy, _ = check_ledger(read(D / "roots.json"))
    record_declines(db, base)
    for seq in range(1, 7):
        require(not STOP.exists() and not (RUN / "STOP").exists(), "paused")
        label = KIND + "_" + str(seq)
        counts = dict(
            db.execute(
                "select state,count(*) from calls where kind=? and job=? group by state",
                (KIND, label),
            )
        )
        if counts and set(counts) <= {"received", "declined"}:
            continue
        path = RUN / ("repair-" + str(seq) + ".json")
        if counts:
            bundle = read(path)
            jobs = bundle["jobs"]
            require(
                bundle["digest"] == digest(pack(jobs).encode()),
                "repair manifest changed",
            )
            for uid, g in jobs.items():
                ref = json.loads(g["request"]["body"]["input"])
                require(
                    uid == g["request"]["custom_id"]
                    and g["request"]
                    == build(ref, ref["original"], ref["locked"], ref["avoid"]),
                    "repair request changed",
                )
        else:
            require(
                not db.execute(
                    "select 1 from calls where kind=? and state not in ('received','declined')",
                    (KIND,),
                ).fetchone(),
                "held calls need reconciliation",
            )
            jobs = remaining(db, base, seq)
            if not jobs:
                break
            durable(
                path, pack(dict(jobs=jobs, digest=digest(pack(jobs).encode()))).encode()
            )
        print(
            "targeted round",
            seq,
            len(jobs),
            "lessons",
            sum(len(g["positions"]) for g in jobs.values()),
            "questions",
            flush=True,
        )
        run_round(db, jobs, label)
        record_declines(db, jobs)
    require(report(db, legacy) == 8278, "incomplete after targeted recovery")
    verify(db)
    durable(RUN / "DRAINED", b"complete\n")


def follow():
    _guard = lock("stem-finish")
    db = connect()
    while not STOP.exists() and not (RUN / "STOP").exists():
        counts = dict(
            db.execute(
                "select state,count(*) from calls where job=? and kind=? group by state",
                (KIND + "_0", KIND),
            )
        )
        if sum(counts.get(k, 0) for k in ("received", "held", "declined")) == 3640:
            try:
                finish(db)
                return
            except BlockingIOError:
                pass
        if counts.get("held") and counts.get("queued") and not counts.get("sent"):
            raise SystemExit("held calls need reconciliation")
        time.sleep(8)


if __name__ == "__main__":
    if sys.argv[1:] == ["--follow"]:
        follow()
    else:
        print("Use --follow to fill structurally rejected slots only")
