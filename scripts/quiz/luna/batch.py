"""Reserve before POST, never automatically resubmit missing, ambiguous or failed jobs."""

import argparse
from collections import Counter
import json
import sqlite3
from jsonschema import ValidationError
from client import client, APIError
from plan import OUT, ROOT, USD, LIMIT, digest, pack, read, request, reserve, HERE
from validate import audit
from expiry import poll, atomic, Hold


def ledger(path):
    db = sqlite3.connect(path, timeout=30)
    db.execute(
        "CREATE TABLE IF NOT EXISTS jobs (hash TEXT PRIMARY KEY, units INTEGER, id TEXT, state TEXT)"
    )
    db.execute("CREATE TABLE IF NOT EXISTS submitted (uid TEXT PRIMARY KEY)")
    return db


def load_batch(batch, *, for_submit=True):
    blob = (OUT / batch["file"]).read_bytes()
    if digest(blob) != batch["sha256"]:
        raise ValueError("File checksum changed")
    prompts = read(HERE / "subjects.json")
    template = (HERE / "instructions.md").read_text()
    from references import EXTRA

    suffix = EXTRA if batch.get("revision") == 3 else ""
    requests = {}
    for line in blob.splitlines():
        req = json.loads(line)
        ref = json.loads(req["body"]["input"])
        if for_submit and req != request(
            ref, template + "\n" + prompts[ref["book"]["subject"]] + suffix
        ):
            raise ValueError("Changed parameters or prompt")
        requests[req["custom_id"]] = req
    if (
        len(requests) != batch["requests"]
        or sum(map(reserve, requests.values())) != batch["units"]
    ):
        raise ValueError("Invalid batch cost or request count")
    return blob, requests


def claim(db, batch, requests):
    with db:
        db.execute("BEGIN IMMEDIATE")
        spent = db.execute("SELECT COALESCE(SUM(units),0) FROM jobs").fetchone()[0]
        db.execute(
            "CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, cap INTEGER)"
        )
        used = db.execute("SELECT COALESCE(SUM(cap),0) FROM tokens").fetchone()[0]
        cap = batch["units"] - 4 * batch.get("output_cap", 0)
        if cap < 0 or used + cap > 550_000_000:
            raise Hold("Cumulative token reservation exceeds 550M")
        if spent + batch["units"] > LIMIT:
            raise Hold("Cumulative Batch reservation exceeds $95")
        db.execute("INSERT INTO tokens VALUES (?,?)", (batch["sha256"], cap))
        db.execute(
            "INSERT INTO jobs VALUES (?,?,NULL,'pending')",
            (batch["sha256"], batch["units"]),
        )
        db.executemany("INSERT INTO submitted VALUES (?)", [(uid,) for uid in requests])


def dispatch(api, db, batch, blob, reqs, filename):
    """Record submission intent before the only potentially billable operation."""
    if (OUT / "PAUSE").exists():
        raise Hold("queue paused")
    if digest(blob) != batch["sha256"]:
        raise Hold("changed upload")
    uploaded = api.files.create(
        file=(filename, blob, "application/jsonl"), purpose="batch"
    )
    claim(db, batch, reqs)
    job = api.batches.create(
        input_file_id=uploaded.id,
        endpoint="/v1/responses",
        completion_window="24h",
        metadata={"sha256": batch["sha256"]},
    )
    with db:
        db.execute(
            "UPDATE jobs SET id=?,state=? WHERE hash=?",
            (job.id, job.status, batch["sha256"]),
        )
    return job


def reconcile(api, db):
    """Only adopt a unique original (never a retry with an identical body)."""
    missing = [row[0] for row in db.execute("SELECT hash FROM jobs WHERE id IS NULL")]
    if not missing:
        return
    try:
        jobs = list(api.batches.list(limit=100))
    except APIError:
        return
    for sha in missing:
        candidates = [
            j
            for j in jobs
            if j.metadata == {"sha256": sha} and j.endpoint == "/v1/responses"
        ]
        if len(candidates) == 1:
            with db:
                db.execute(
                    "UPDATE jobs SET id=?,state=? WHERE hash=? AND id IS NULL",
                    (candidates[0].id, candidates[0].status, sha),
                )
        else:
            print("unconfirmed receipt, no resubmission", sha[:16], flush=True)


def submit(api, db, batch):
    blob, reqs = load_batch(batch)
    job = dispatch(api, db, batch, blob, reqs, batch["file"])
    print(batch["file"], job.id, job.status, flush=True)


def collect(api, db, batch, job_id, *, resubmit=False):
    try:
        result = poll(api, db, batch, job_id, OUT / batch["file"], resubmit=resubmit)
    except (APIError, Hold) as e:
        print(
            "collection held",
            job_id,
            str(e) if isinstance(e, Hold) else type(e).__name__,
            flush=True,
        )
        return
    if result is None:
        return
    _, reqs = load_batch(batch, for_submit=False)
    directory = OUT / job_id
    directory.mkdir(exist_ok=True)
    atomic(directory / "status.json", pack(result.status).encode())
    results, rejected, usage, kinds = {}, {}, Counter(), Counter()
    seen = set()
    for name, raw in [("output", result.output), ("errors", result.errors)]:
        atomic(directory / (name + ".jsonl"), raw)
        for line in raw.splitlines():
            row = json.loads(line)
            uid = row["custom_id"]
            if uid not in reqs or uid in seen:
                raise ValueError("Unknown or duplicate response ID")
            seen.add(uid)
            body = (row.get("response") or {}).get("body") or {}
            u = body.get("usage") or {}
            usage.update(
                input=u.get("input_tokens", 0),
                output=u.get("output_tokens", 0),
                reasoning=(u.get("output_tokens_details") or {}).get(
                    "reasoning_tokens", 0
                ),
            )
            try:
                checked = audit(json.loads(reqs[uid]["body"]["input"]), body)
                results[uid] = checked
                kinds.update(q["type"] for q in checked["questions"])
            except (ValueError, TypeError, KeyError, ValidationError) as e:
                rejected[uid] = str(e)[:200]
    for uid in reqs.keys() - seen:
        rejected[uid] = "missing response"
    flagged = [uid for uid, r in results.items() if r["issues"]]
    summary = dict(
        valid=len(results),
        flagged=flagged,
        rejected=rejected,
        types=kinds,
        usage=usage,
        usd=(usage["input"] + 5 * usage["output"]) / USD,
    )
    (directory / "candidates.jsonl").write_text(
        "".join(pack(v) + "\n" for v in results.values() if not v["issues"])
    )
    (directory / "review.jsonl").write_text(
        "".join(pack(results[k]) + "\n" for k in flagged)
    )
    (directory / "audit.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2)
    )
    state = "checked" if not rejected and not flagged else "review"
    with db:
        db.execute("UPDATE jobs SET state=? WHERE hash=?", (state, batch["sha256"]))
    print(state, len(results), len(flagged), len(rejected), summary["usd"])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["pilot", "submit", "collect", "status"])
    parser.add_argument("--count", type=int, default=1)
    parser.add_argument(
        "--reviewed-pilot", help="Pilot job ID after manually checking content"
    )
    args = parser.parse_args()
    batches = read(OUT / "plan.json")["batches"]
    db = ledger(ROOT / ".git" / "luna-usage.sqlite")
    jobs = {h: (i, s) for h, i, s in db.execute("SELECT hash,id,state FROM jobs")}
    if args.action == "status":
        print(
            jobs,
            "Reserved USD",
            (db.execute("SELECT SUM(units) FROM jobs").fetchone()[0] or 0) / USD,
        )
        return
    api = client()
    pilot = batches[0]
    if args.action == "pilot":
        if pilot["sha256"] not in jobs:
            submit(api, db, pilot)
        else:
            print("Already reserved", jobs[pilot["sha256"]])
    elif args.action == "collect":
        archived = [read(f)["batches"][0] for f in OUT.glob("v*/plan.json")]
        for batch in batches + archived:
            job_id, state = jobs.get(batch["sha256"], (None, None))
            if job_id and state not in ("checked", "review"):
                collect(api, db, batch, job_id)
    else:
        pid, state = jobs.get(pilot["sha256"], (None, None))
        if not pid or state not in ("checked", "review") or pid != args.reviewed_pilot:
            raise SystemExit("Collect and review the pilot first.")
        report = read(OUT / pid / "audit.json")
        if report["rejected"] or len(report["flagged"]) > pilot["requests"] // 4:
            raise SystemExit(
                "Pilot failed quality gate. Inspect the report before revising."
            )
        todo = [b for b in batches[1:] if b["sha256"] not in jobs]
        for batch in todo[: max(0, args.count)]:
            submit(api, db, batch)


if __name__ == "__main__":
    try:
        main()
    except APIError as exc:
        raise SystemExit(
            f"{type(exc).__name__} HTTP {getattr(exc, 'status_code', None)}. Check reservations before retry."
        )
