"""Run approved candidate generation in bounded waves, with verified expiry recovery."""

import argparse
import json
import time

from expiry import setup
from batch import collect, ledger, load_batch, submit, reconcile
from client import client, APIError
from plan import OUT, ROOT, read, USD, digest
from validate import audit


def benchmark_gate(pilot):
    # Require the same reviewed prompts and the actual completed raw response files.
    _, requests = load_batch(pilot, for_submit=False)
    rows = read(OUT / "benchmark.json")
    subjects, flagged = set(), 0
    for row in rows:
        uid = row["request"]
        ref = json.loads(requests[uid]["body"]["input"])
        response = read(OUT / f"bench-{uid}.json")
        result = audit(ref, response)
        subjects.add(ref["book"]["subject"])
        flagged += bool(result["issues"])
    if len(rows) != 4 or len(subjects) != 4 or flagged > 1:
        raise SystemExit("Benchmark gate failed")


def run(args):
    plan = read(OUT / "plan.json")
    pilot = plan["batches"][0]
    plan_hash = digest((OUT / "plan.json").read_bytes())
    if args.reviewed != pilot["sha256"][:12]:
        raise SystemExit("Review the current benchmark before starting")
    benchmark_gate(pilot)
    api = client()
    db = ledger(ROOT / ".git" / "luna-usage.sqlite")
    setup(db)
    archived = [read(f)["batches"][0] for f in OUT.glob("v*/plan.json")]
    batches = plan["batches"]
    from review_queue import advance
    from concurrent.futures import ThreadPoolExecutor
    from voice import produce

    voice_pool = ThreadPoolExecutor(max_workers=1)
    voices = {}
    with db:
        db.execute(
            "CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, cap INTEGER)"
        )
        for b in batches + archived:
            if db.execute(
                "SELECT id FROM jobs WHERE hash=?", (b["sha256"],)
            ).fetchone():
                db.execute(
                    "INSERT OR IGNORE INTO tokens VALUES (?,?)",
                    (b["sha256"], b["units"] - 4 * b["output_cap"]),
                )
    while True:
        if (
            digest((OUT / "plan.json").read_bytes()) != plan_hash
            or (OUT / "PAUSE").exists()
        ):
            return
        reconcile(api, db)
        jobs = {h: (i, s) for h, i, s in db.execute("SELECT hash,id,state FROM jobs")}
        unconfirmed = any(not i for i, s in jobs.values())
        for b in archived:
            jid, state = jobs.get(b["sha256"], (None, None))
            if jid and state not in (
                "checked",
                "review",
                "expired",
                "failed",
                "cancelled",
            ):
                collect(api, db, b, jid)
        todo = []
        active = complete = reviewing = screened = passed = submitted = audio = 0
        bill = 0
        for b in batches:
            jid, state = jobs.get(b["sha256"], (None, None))
            if not jid:
                todo.append(b)
                continue
            submitted += b["questions"]
            folder = OUT / jid
            if state not in ("checked", "review"):
                collect(api, db, b, jid, resubmit=True)
                active += 1
                continue
            complete += 1
            bill += read(folder / "audit.json")["usd"]
            result = advance(api, db, b, folder)
            if result is None:
                reviewing += 1
                continue
            if (folder / "verify-cost.json").exists():
                bill += read(folder / "verify-cost.json")["usd"]
            screened += result["screened"]
            passed += result["passed"]
            # Structural failures are now isolated by slot. Only independent
            # agreement, full rows and a healthy pass rate allow further work.
            if (
                len(result["missing_lessons"]) > b["requests"] * 0.10
                or result["passed"] < 0.70 * b["questions"]
            ):
                (folder / "quality-hold.txt").write_text(
                    "Low verified yield. Audio held for review."
                )
                print("Low verified yield, isolating shard:", jid, flush=True)
                continue
            if (folder / "voice-status.json").exists():
                audio += read(folder / "voice-status.json")["mapped"]
            elif jid not in voices and not (folder / "speech.json").exists():
                voices[jid] = voice_pool.submit(produce, folder)
            elif jid in voices and voices[jid].done():
                voices[jid].result()
        count = (
            0
            if unconfirmed
            else min(len(todo), max(0, args.parallel - active - reviewing))
        )
        for b in todo[:count]:
            if (OUT / "PAUSE").exists():
                return
            submit(api, db, b)
            submitted += b["questions"]
            active += 1
        progress = dict(
            complete=complete,
            pending=len(todo) - count,
            active=active,
            verifying=reviewing,
            submitted_questions=submitted,
            screened=screened,
            passed=passed,
            voice_mapped=audio,
            collected_usd=bill,
            reserved_usd=db.execute("SELECT SUM(units) FROM jobs").fetchone()[0] / USD,
            reserved_tokens=db.execute("SELECT SUM(cap) FROM tokens").fetchone()[0],
            expiry_attempts=db.execute(
                "SELECT COUNT(*) FROM expiry_attempts"
            ).fetchone()[0],
            expiry_unconfirmed=db.execute(
                "SELECT COUNT(*) FROM expiry_attempts WHERE child IS NULL"
            ).fetchone()[0],
            updated=time.strftime("%Y-%m-%d %H:%M:%S %Z"),
        )
        print(progress, flush=True)
        (OUT / "next-progress.json").write_text(json.dumps(progress, indent=2))
        (OUT / "next-progress.json").replace(OUT / "progress.json")
        if args.once or (
            not active
            and not reviewing
            and not todo
            and all(v.done() for v in voices.values())
        ):
            return
        time.sleep(90)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--reviewed", required=True)
    p.add_argument("--parallel", type=int, choices=range(1, 33), default=32)
    p.add_argument("--once", action="store_true")
    try:
        run(p.parse_args())
    except APIError as exc:
        raise SystemExit(
            f"{type(exc).__name__} HTTP {getattr(exc, 'status_code', None)}. Check job status before retry."
        )
