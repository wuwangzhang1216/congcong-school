"""Submit only unsent reading slots. Use the existing shared cost and token ledger."""

import argparse
import json
import time
import httpx
from collections import deque
from concurrent.futures import wait, FIRST_COMPLETED, ThreadPoolExecutor
from client import client
from plan import read, pack, digest, MODEL, EFFORT
from standard_store import D, connect, durable, lock
from standard import RESP, STOP, settle, dispatch, require, NANO, WORKERS
from reading_extra import extras
from reading_budget import budget, claim_reading
from reading_plan import RUN, KIND, request


def plan():
    raw = (RUN / "plan.jsonl").read_bytes()
    require(digest(raw) == read(RUN / "plan.json")["sha"], "pinned curriculum")
    return [json.loads(r) for r in raw.splitlines()]


def sample(items):
    return [
        next(
            j
            for j in items
            if j["ref"]["grade"] == g and j["ref"]["subject"] == s and j["active"]
        )
        for s, grades in zip(
            ("math", "science", "english", "chinese"), ((1, 5), (2, 6), (3, 6), (1, 4))
        )
        for g in grades
    ]


def report(db, legacy):
    calls = dict(
        db.execute(
            "select state,count(*) from calls where kind=? group by state", (KIND,)
        )
    )
    cost, estimate = db.execute(
        "select coalesce(sum(cost),0),coalesce(sum(usd_est_nano),0) from calls where kind=?",
        (KIND,),
    ).fetchone()
    spent = db.execute("select sum(cost) from calls").fetchone()[0]
    info = dict(
        states=calls,
        reading_bound=cost / NANO,
        estimated=estimate / NANO,
        project_bound=(spent + legacy) / NANO + 3,
        updated=time.strftime("%F %T %Z"),
    )
    durable(RUN / "progress.json", pack(info).encode())
    print(info, flush=True)


def run(mode):
    _guard = lock("standard") if mode != "status" else None
    roots = read(D / "roots.json")
    legacy, tokens = budget(roots)
    require((MODEL, EFFORT) == ("gpt-6-luna", "high"), "model")
    db = connect()
    report(db, legacy)
    if mode == "status":
        return
    items = plan()
    pilot = {j["slot"] for j in sample(items)}
    if mode == "sample":
        items = sample(items)
    if mode == "repair":
        extra = extras(db)
        items = [extra.get(x["slot"], x) for x in items]
        bad = {}
        for slot, reason in db.execute(
            "select slot,reason from reading_bad where slot not in (select slot from readings) order by rowid"
        ):
            bad.setdefault(slot, []).append(reason)
        items = [j for j in items if j["slot"] in bad and len(bad[j["slot"]]) <= 4]
        for j in items:
            slot = j["slot"]
            failures = bad[slot]
            j["revision"] = dict(
                attempt=len(failures),
                defects=failures,
                instruction="消除以下格式或内容问题。配对要8项各不相同，按证据检查正确项和单位，严格遵守篇幅与题数。",
            )

    def task(j):
        feedback = j.get("revision")
        slot = j["slot"]
        name = slot + "#" + str(feedback["attempt"]) if feedback else slot
        return name, request(j, feedback, pilot=not feedback and slot in pilot)

    queue = deque()
    with db:
        existing = {
            job: (uid, state)
            for uid, job, state in db.execute(
                "select uid,job,state from calls where kind=?", (KIND,)
            )
        }
        for j in items:
            slot, req = task(j)
            if mode == "repair":
                # Only completed requests with an explicit local failure can be replaced.
                previous = j["slot"]
                n = j["revision"]["attempt"] - 1
                if n:
                    previous += "#" + str(n)
                require(
                    db.execute(
                        "select 1 from calls join reading_bad using(uid) where job=? and (state='received' or (state='held' and uid in (select original from reading_extras))) and kind=?",
                        (previous, KIND),
                    ).fetchone(),
                    "unconfirmed predecessor",
                )
            uid = req["custom_id"]
            prev, state = existing.get(slot, (None, "queued"))
            if prev:
                require(prev == uid, "changed request for " + slot)
            else:
                require(not (RESP / (uid + ".json")).exists(), "existing response")
                db.execute(
                    "insert into calls(uid,job,kind,state,n) values(?,?,?,'queued',?)",
                    (uid, slot, KIND, j["ref"]["count"]),
                )
            if state == "queued":
                queue.append((uid, req))
    errors = []

    def finish(uid, req, err):
        if not err:
            settle(db, uid, req, acceptor=lambda *args: None)
        else:
            errors.append(err)
            print("held", uid, err, flush=True)
            with db:
                db.execute(
                    "update calls set state='held',details=? where uid=? and state='sent'",
                    (err, uid),
                )

    for j in items:
        slot, req = task(j)
        uid, state = existing.get(slot, (None, None))
        if state == "sent":
            finish(
                uid, req, None if (RESP / (uid + ".json")).exists() else "unconfirmed"
            )
    api = client().with_options(timeout=httpx.Timeout(1200, connect=30), max_retries=0)
    active = {}
    last = 0
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        while queue or active:
            if time.monotonic() - last > 12:
                require(budget(roots) == (legacy, tokens), "ledger moved")
                report(db, legacy)
                last = time.monotonic()
            while (
                queue
                and len(active) < WORKERS
                and not STOP.exists()
                and not (RUN / "STOP").exists()
                and len(errors) < 3
            ):
                uid, req = queue[0]
                if not claim_reading(db, uid, req, legacy, tokens):
                    break
                queue.popleft()
                active[pool.submit(dispatch, api, uid, req)] = (uid, req)
            if not active:
                break
            done, _ = wait(active, timeout=1, return_when=FIRST_COMPLETED)
            for f in done:
                finish(*active.pop(f), f.result())
    report(db, legacy)
    if queue or errors:
        raise SystemExit("Paused. Check reserved budget, STOP and held requests.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "mode",
        choices=["sample", "all", "status", "repair"],
        nargs="?",
        default="status",
    )
    run(parser.parse_args().mode)
