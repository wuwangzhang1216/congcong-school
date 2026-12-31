"""Cut over only unexecuted generation work after final Batch reconciliation.

A committed 'sent' is a one-way fence, even after a timeout or crash. Responses
are durably spooled before parsing. No verifier, retries or fallback models.
"""

import argparse
import json
import sqlite3
import time
import httpx
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
from client import client
from plan import OUT, ROOT, pack, read, USD, reserve, MODEL
from standard_store import (
    D,
    accept,
    connect,
    durable,
    import_paid,
    lock,
    manifest,
    mapping,
    outputs,
)

NANO = 10**9
LIMIT = 35 * NANO
MAX_TOKENS = 550_000_000
WORKERS = 64
STOP = D / "STOP"
RESP = D / "responses"
LEGACY = ROOT / ".git/luna-usage.sqlite"


def require(ok, why):
    if not ok:
        raise ValueError(why)


def ledger(path):
    with sqlite3.connect(f"file:{path}?mode=ro", uri=True) as db:
        jobs = {j: (h, u) for j, h, u in db.execute("SELECT id,hash,units FROM jobs")}
        tokens = db.execute("SELECT SUM(cap) FROM tokens").fetchone()[0]
    return jobs, tokens


def check_ledger(roots):
    require((OUT / "PAUSE").exists(), "legacy dispatch is not paused")
    baseline = ledger(D / "precutover.sqlite")
    require(ledger(LEGACY) == baseline, "legacy reservations changed")
    jobs, tokens = baseline
    require(
        {j: x["sha"] for j, x in roots.items()} == {j: h for j, (h, _) in jobs.items()},
        "root mismatch",
    )
    legacy = sum(u for _, u in jobs.values()) * (NANO // USD)
    require(legacy + 3 * NANO + LIMIT <= 98 * NANO, "cumulative budget")
    return legacy, tokens


def envelope(req):
    out = req["body"]["max_output_tokens"]
    size = reserve(req) - 5 * out
    return size * 250 + out * 500, size + out


def receipt(status, reqs, paid, errors):
    """A cancelled remainder can be absent or explicitly marked batch_cancelled."""
    state = status["status"]
    require(
        state in ("completed", "cancelled", "expired") and not status.get("errors"),
        "not final",
    )
    c = status["request_counts"]
    require(
        not paid.keys() & errors.keys() and paid.keys() | errors.keys() <= reqs.keys(),
        "IDs",
    )
    require(c["total"] == len(reqs) and c["completed"] == len(paid), "count mismatch")
    require(
        all(v.get("response") and not v.get("error") for v in paid.values()),
        "ambiguous result",
    )
    safe = set()
    for uid, v in errors.items():
        e = v.get("error") or {}
        if (
            e.get("code") == "batch_" + state
            and state != "completed"
            and v.get("response", "missing") is None
            and not e.get("usage")
            and not v.get("usage")
        ):
            safe.add(uid)
        # Some partially cancelled files record 503s with zero failed requests.
        # Require the batch usage to balance exactly against completed outputs below.
        resp = v.get("response") or {}
        body = resp.get("body") or {}
        if (
            state == "cancelled"
            and resp.get("status_code") == 503
            and not e
            and (body.get("error") or {}).get("code") == "server_is_overloaded"
            and not body.get("output")
            and not body.get("usage")
            and not resp.get("usage")
            and not v.get("usage")
        ):
            safe.add(uid)
    require(
        c["failed"] in (len(errors) - len(safe), len(errors)), "unexplained failures"
    )
    absent = reqs.keys() - paid.keys() - errors.keys()
    if absent or safe:
        require(state != "completed", "missing results")
        usage = status.get("usage") or {}
        totals = {"input_tokens": 0, "output_tokens": 0, "total_tokens": 0}
        for v in [*paid.values(), *errors.values()]:
            if v["custom_id"] in safe:
                continue
            u = ((v.get("response") or {}).get("body") or {}).get("usage") or {}
            for k in totals:
                totals[k] += u.get(k, 0)
        require(all(usage.get(k) == v for k, v in totals.items()), "unreconciled usage")
    return absent | safe


def fetch(api, job, status, k):
    file_id = status.get(k + "_file_id")
    if not file_id:
        return {}
    local = D / job / (k + ".jsonl")
    if not local.exists():
        durable(local, api.files.content(file_id).content)
    return outputs(local)


def register(db, api, job, x, status, reqs):
    require(
        status["id"] == job
        and status["metadata"]["sha256"] == x["sha"]
        and status["endpoint"] == "/v1/responses"
        and status["model"] == MODEL,
        "unexpected batch",
    )
    paid = fetch(api, job, status, "output")
    errors = fetch(api, job, status, "error")
    safe = receipt(status, reqs, paid, errors)
    durable(D / job / "receipt.json", pack(status).encode())
    with db:
        for uid, req in reqs.items():
            n = len(json.loads(req["body"]["input"])["original"])
            if uid in paid:
                kind, state = "batch", "received"
                accept(db, req, paid[uid]["response"]["body"])
            elif uid in safe:
                kind, state = "standard", "queued"
            else:
                kind, state = "batch", "held"
            db.execute(
                "insert into calls(uid,job,kind,state,n) values(?,?,?,?,?)",
                (uid, job, kind, state, n),
            )
    print("final", x["file"], "recovered", len(paid), "queued", len(safe), flush=True)


def inventory(db, roots):
    base = read(ROOT / "dist/ios-sync/voice-ready.json")
    keys = {(r["book"], r["lesson"], r["slot"]) for r in base}
    require(len(keys) == len(base), "duplicate previous slots")
    queues = {}
    byid = {}
    for j, x in roots.items():
        if "/" in x["file"] or x["state"] != "in_progress":
            continue
        reqs = manifest(x)
        queues[j] = reqs
        for uid, r in reqs.items():
            require(
                uid not in byid and not (OUT / f"bench-{uid}.json").exists(), "overlap"
            )
            byid[uid] = r
            ref, b, lesson_id, pos = mapping(r)
            require(
                ("repair" in ref) == x["file"].startswith("repair-"),
                "unrecognized manifest",
            )
            for s in pos:
                require((b, lesson_id, s) not in keys, "duplicate slot")
                keys.add((b, lesson_id, s))
    for key in db.execute(
        "select book,lesson,slot from slots join calls using(uid) where kind='batch' and job not in (%s)"
        % (",".join("?" * len(queues))),
        tuple(queues),
    ):
        require(key not in keys, "overlap with paid batch")
    return queues, byid


def claim(db, uid, req, token_base, *, kind="standard"):
    cost, tokens = envelope(req)
    with db:
        db.execute("begin immediate")
        spent, used = db.execute(
            "select coalesce(sum(cost),0),coalesce(sum(tokens),0) from calls"
        ).fetchone()
        if spent + cost > LIMIT or token_base + used + tokens > MAX_TOKENS:
            return False
        c = db.execute(
            "update calls set state='sent',cost=?,tokens=? where uid=? and kind=? and state='queued'",
            (cost, tokens, uid, kind),
        )
        require(c.rowcount == 1, "replay refused")
    return True


def dispatch(api, uid, req):
    try:
        result = api.responses.create(**req["body"], service_tier="default")
        durable(RESP / (uid + ".json"), result.model_dump_json().encode())
    except Exception as e:
        return type(e).__name__ + " " + str(getattr(e, "status_code", None))
    return None


def settle(db, uid, req, *, acceptor=accept):
    raw = read(RESP / (uid + ".json"))
    u = raw.get("usage")
    if not u:
        raise ValueError("no usage")
    i, o = u["input_tokens"], u["output_tokens"]
    require(i >= 0 and o >= 0 and i + o == u["total_tokens"], "invalid usage")
    bound = i * 250 + o * 500
    detail = u.get("input_tokens_details") or {}
    writes = detail.get("cache_write_tokens") or 0
    long = (detail.get("cache_write_tokens_details") or {}).get("ttl_12h_tokens") or 0
    est = (
        100 * i
        + 500 * o
        + 25 * writes
        + 125 * long
        - 90 * (detail.get("cached_tokens") or 0)
    )
    cap, tok = envelope(req)
    require(bound <= cap and i + o <= tok and 0 <= est <= bound, "unexpected usage")
    with db:
        c = db.execute(
            """update calls set state='received',cost=?,tokens=?,details=?,usd_est_nano=?
                    where uid=? and state='sent'""",
            (bound, i + o, raw["id"], est, uid),
        )
        require(c.rowcount == 1, "duplicate settlement")
        acceptor(db, req, raw)


def progress(db, running, waiting, old):
    grouped = db.execute(
        "select kind,state,count(*),sum(n) from calls group by kind,state"
    )
    status = {k + "_" + s: dict(requests=n, questions=q) for k, s, n, q in grouped}
    spend, tokens, estimate = db.execute(
        "select sum(cost),sum(tokens),sum(usd_est_nano) from calls"
    ).fetchone()
    info = dict(
        updated=time.strftime("%F %T %Z"),
        model=MODEL,
        effort="high",
        workers=WORKERS,
        active=running,
        awaiting_batches=len(waiting),
        states=status,
        playable=db.execute("select count(*) from slots").fetchone()[0],
        skipped=dict(db.execute("select reason,count(*) from skipped group by reason")),
        legacy_reserved_usd=old / NANO,
        standard_limit_usd=LIMIT / NANO,
        standard_estimate_usd=(estimate or 0) / NANO,
        standard_max_including_inflight_usd=(spend or 0) / NANO,
        standard_tokens_reserved=tokens or 0,
    )
    durable(D / "progress.json", pack(info).encode())
    print(pack(info), flush=True)


def run(live):
    _guard = lock("standard")
    roots = read(D / "roots.json")
    old, token_base = check_ledger(roots)
    # A missing ledger after the first send cannot be reconstructed from successes alone.
    if RESP.exists():
        require((D / "standard.sqlite").is_file(), "dispatch ledger missing")
    db = connect()
    if RESP.exists() and any(RESP.glob("*.json")):
        indexed = {
            uid
            for (uid,) in db.execute(
                "select uid from calls where kind='standard' and state!='queued'"
            )
        }
        require(
            all(p.stem in indexed for p in RESP.glob("*.json")), "unindexed response"
        )
    import_paid(db)
    queues, byid = inventory(db, roots)
    print(
        len(queues),
        "generation/repair manifests,",
        len(byid),
        "total requests before reconciliation",
        flush=True,
    )
    if not live:
        return
    RESP.mkdir(exist_ok=True)
    require(not (D / "DRAINED").exists(), "already drained")
    api = client().with_options(timeout=httpx.Timeout(1200, connect=30), max_retries=0)
    for (uid,) in db.execute("select uid from calls where state='sent'").fetchall():
        if (RESP / (uid + ".json")).is_file():
            settle(db, uid, byid[uid])
        else:
            with db:
                db.execute(
                    "update calls set state='held',details='interrupted' where uid=?",
                    (uid,),
                )
    waiting = set(queues) - {j for (j,) in db.execute("select distinct job from calls")}
    active = {}
    poll = last = 0
    stopped = False
    cooldown = 0
    consecutive_errors = 0
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        while True:
            if STOP.exists() or not (OUT / "PAUSE").exists():
                stopped = True
            if waiting and time.monotonic() >= poll and not stopped:
                try:
                    statuses = api.batches.list(limit=100).data
                    for batch in statuses:
                        if batch.id in waiting and batch.status in (
                            "cancelled",
                            "completed",
                            "expired",
                        ):
                            j = batch.id
                            try:
                                register(
                                    db, api, j, roots[j], batch.model_dump(), queues[j]
                                )
                                waiting.remove(j)
                            except Exception as exc:
                                print(
                                    "receipt pending",
                                    j,
                                    type(exc).__name__,
                                    str(exc)[:100]
                                    if isinstance(exc, ValueError)
                                    else "",
                                    flush=True,
                                )
                except Exception as exc:
                    print(
                        "reconcile",
                        type(exc).__name__,
                        str(exc)[:100] if isinstance(exc, ValueError) else "",
                        flush=True,
                    )
                poll = time.monotonic() + 12
            if time.monotonic() - last >= 10:
                check_ledger(roots)
                progress(db, len(active), waiting, old)
                last = time.monotonic()
            more = db.execute(
                "select uid from calls where state='queued' order by rowid limit ?",
                (WORKERS - len(active),),
            ).fetchall()
            for (uid,) in more:
                if (
                    stopped
                    or STOP.exists()
                    or not (OUT / "PAUSE").exists()
                    or time.monotonic() < cooldown
                ):
                    break
                if not claim(db, uid, byid[uid], token_base):
                    if not active:
                        stopped = True
                    break
                active[pool.submit(dispatch, api, uid, byid[uid])] = uid
            if not active:
                if stopped:
                    break
                if not more and not waiting:
                    durable(
                        D / "DRAINED",
                        b"All dispatchable requests settled. Check held rows.\n",
                    )
                    break
                time.sleep(2)
                continue
            done, _ = wait(active, timeout=1, return_when=FIRST_COMPLETED)
            for f in done:
                uid = active.pop(f)
                error = f.result()
                if not error:
                    consecutive_errors = 0
                    settle(db, uid, byid[uid])
                else:
                    with db:
                        db.execute(
                            "update calls set state='held',details=? where uid=?",
                            (error, uid),
                        )
                    print("held", uid, error, flush=True)
                    consecutive_errors += 1
                    if error.endswith(" 429"):
                        cooldown = time.monotonic() + 90
                    if consecutive_errors >= 64 or error.endswith(
                        (" 401", " 403", " 400", " 402", " 404")
                    ):
                        stopped = True
    progress(db, len(active), waiting, old)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument(
        "--run",
        action="store_true",
        help="send budgeted, unexecuted slots to the standard API",
    )
    run(p.parse_args().run)
