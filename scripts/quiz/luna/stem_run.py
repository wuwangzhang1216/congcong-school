"""One-way, budgeted replacement of v1.9.3 unchanged stems; no old fallback."""

import json
import sqlite3
import time
import unicodedata
from collections import deque
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
import httpx
from jsonschema import ValidationError
from client import client
from plan import digest, read, pack, reserve
from standard import (
    NANO,
    LIMIT,
    WORKERS,
    STOP,
    RESP,
    claim,
    dispatch,
    settle,
    require,
    check_ledger,
)
from standard_store import D, connect, lock, durable, normalize, playable, slot_map
from stem_plan import KIND, RUN, BASE, build
from companion import WORK
from validate import parse


def signature(t):
    return "".join(
        c
        for c in unicodedata.normalize("NFKC", t).casefold()
        if c.isalnum() and not c.isdecimal()
    )


def groups():
    plan = read(RUN / "plan.json")
    blob = (RUN / "requests.jsonl").read_bytes()
    require(
        read(WORK / "published.json")["tag"] == plan["source"] == BASE, "source release"
    )
    require(
        digest(blob) == plan["sha"]
        and digest((RUN / "targets.json").read_bytes()) == plan["targets"],
        "manifest hash",
    )
    targets = read(RUN / "targets.json")
    expected = {
        (v["book"], v["lesson"], v["slot"]): (v["id"], v["question"]) for v in targets
    }
    all_jobs = {}
    for line in blob.splitlines():
        g = json.loads(line)
        req = g["request"]
        ref = json.loads(req["body"]["input"])
        require(req == build(ref, ref["original"], ref["locked"]), "request changed")
        uid = req["custom_id"]
        require(
            uid not in all_jobs
            and req["body"]["model"] == "gpt-6-luna"
            and req["body"]["reasoning"] == {"effort": "high"},
            "uid or model",
        )
        for s, q in zip(g["positions"], ref["original"], strict=True):
            require(
                expected.pop((ref["book"]["id"], ref["lesson"]["id"], s))
                == (q["id"], q["question"]),
                "target mismatch",
            )
        all_jobs[uid] = g
    require(
        not expected
        and len(all_jobs) == plan["lessons"] == 3640
        and len(targets) == plan["questions"] == 8278,
        "incomplete manifest",
    )
    return all_jobs


def check(q, old, grade, avoid):
    if not q or q["action"] != "rewrite" or q["reason"]:
        return "missing or ambiguous slot"
    if not all(
        q[k].strip() for k in ("question", "spoken", "answer", "explanation", "hint")
    ):
        return "empty content"
    if signature(q["question"]) in avoid or not signature(q["question"]):
        return "unchanged or duplicate"
    if grade <= 2 and q["type"] == "fill_blank_text":
        return "typing for early readers"
    normalize(q)
    if not playable(q):
        return "unplayable"
    if "numberTask" in old:
        if (
            q["type"] != "choice"
            or q["options"] != old["options"]
            or q["answer"] not in list("ABCD"[: len(q["options"])])
            or q["options"]["ABCD".index(q["answer"])] != old["answer"]
        ):
            return "visual mismatch"
        q["answer"] = old["answer"]
    return None


def ingest(db, req, raw, positions):
    uid = req["custom_id"]
    ref = json.loads(req["body"]["input"])
    b, lesson_id, grade = ref["book"]["id"], ref["lesson"]["id"], ref["book"]["grade"]
    try:
        items = parse(raw)
    except (ValidationError, ValueError, TypeError, KeyError):
        items = []
    by = slot_map(items, positions, False)
    avoid = {signature(x["question"]) for x in ref["original"] + ref["locked"]}
    for i, (s, old) in enumerate(zip(positions, ref["original"], strict=True), 1):
        q = by.get(i)
        reason = check(q, old, grade, avoid)
        if reason:
            db.execute(
                "insert into stem_rejected values(?,?,?,?,?,?)",
                (uid, b, lesson_id, s, reason, q["question"] if q else ""),
            )
            continue
        avoid.add(signature(q["question"]))
        row = dict(
            book=b,
            lesson=lesson_id,
            slot=s,
            grade=grade,
            subject=ref["book"]["subject"],
            candidate={**old, **q, "slot": s},
        )
        db.execute(
            "insert into stem_slots values(?,?,?,?,?)",
            (b, lesson_id, s, uid, pack(row)),
        )


def init(db):
    if not (RUN / "pre-run.sqlite").exists():
        with sqlite3.connect(RUN / "pre-run.tmp") as bak:
            db.backup(bak)
        (RUN / "pre-run.tmp").replace(RUN / "pre-run.sqlite")
    db.executescript("""
    create table if not exists stem_slots(book text,lesson text,slot integer,uid text,data text,primary key(book,lesson,slot));
    create table if not exists stem_rejected(uid text,book text,lesson text,slot integer,reason text,question text,primary key(uid,slot));
    """)


def report(db, legacy):
    a = db.execute(
        "select state,count(*),sum(n) from calls where kind=? group by state", (KIND,)
    ).fetchall()
    bound, estimate = db.execute(
        "select coalesce(sum(cost),0),coalesce(sum(usd_est_nano),0) from calls where kind=?",
        (KIND,),
    ).fetchone()
    spent = db.execute("select sum(cost) from calls").fetchone()[0]
    count = db.execute("select count(*) from stem_slots").fetchone()[0]
    v = dict(
        updated=time.strftime("%F %T %Z"),
        requests={s: n for s, n, _ in a},
        accepted=count,
        remaining=8278 - count,
        estimated=estimate / NANO,
        reserved=bound / NANO,
        headroom=(LIMIT - spent) / NANO,
        project_ceiling=(legacy + 3 * NANO + spent) / NANO,
    )
    durable(RUN / "progress.json", pack(v).encode())
    print(v, flush=True)
    return count


def run_round(db, jobs, round_id):
    roots = read(D / "roots.json")
    legacy, tok = check_ledger(roots)
    prior = dict(
        db.execute(
            "select uid,state from calls where job=? and kind=?", (round_id, KIND)
        )
    )
    require(not prior or prior.keys() == jobs.keys(), "changed round")
    if not prior:
        with db:
            for uid, g in jobs.items():
                require(not (RESP / (uid + ".json")).exists(), "received before")
                reserve(g["request"])
                db.execute(
                    "insert into calls(uid,job,kind,state,n) values(?,?,?,'queued',?)",
                    (uid, round_id, KIND, len(g["positions"])),
                )
    queue = deque()
    errors = []

    def finish(uid, error):
        if error:
            errors.append(error)
            with db:
                db.execute(
                    "update calls set state='held',details=? where uid=? and state='sent'",
                    (error, uid),
                )
            print("held", uid, error, flush=True)
        else:
            g = jobs[uid]
            settle(
                db,
                uid,
                g["request"],
                acceptor=lambda conn, r, raw: ingest(conn, r, raw, g["positions"]),
            )

    for uid, g in jobs.items():
        state = prior.get(uid, "queued")
        if state == "sent":
            finish(uid, None if (RESP / (uid + ".json")).exists() else "unconfirmed")
        elif state == "queued":
            queue.append(uid)
    report(db, legacy)
    if not queue:
        return
    api = client().with_options(timeout=httpx.Timeout(1200, connect=30), max_retries=0)
    active = {}
    last = time.monotonic()
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        while queue or active:
            if time.monotonic() - last >= 10:
                require(check_ledger(roots) == (legacy, tok), "ledger moved")
                report(db, legacy)
                last = time.monotonic()
            while (
                queue
                and len(active) < WORKERS
                and not (RUN / "STOP").exists()
                and not STOP.exists()
                and len(errors) < 4
            ):
                uid = queue[0]
                req = jobs[uid]["request"]
                if not claim(db, uid, req, tok, kind=KIND):
                    break
                queue.popleft()
                active[pool.submit(dispatch, api, uid, req)] = uid
            if not active:
                break
            done, _ = wait(active, timeout=1, return_when=FIRST_COMPLETED)
            for future in done:
                finish(active.pop(future), future.result())
    report(db, legacy)
    if queue:
        raise SystemExit("Paused: check stop, budget, and held responses")


def main(live):
    _guard = lock("standard")
    if (RUN / "DRAINED").exists():
        return
    jobs = groups()
    legacy, _ = check_ledger(read(D / "roots.json"))
    db = connect()
    init(db)
    print(
        len(jobs),
        "unique requests",
        sum(len(v["positions"]) for v in jobs.values()),
        "targets",
        WORKERS,
        "workers",
    )
    if not live:
        report(db, legacy)
        return
    run_round(db, jobs, KIND + "_0")
    if report(db, legacy) == 8278:
        durable(RUN / "DRAINED", b"complete\n")


if __name__ == "__main__":
    import sys

    main(sys.argv[1:] == ["--run"])
