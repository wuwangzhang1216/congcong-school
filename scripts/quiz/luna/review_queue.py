"""One bounded, independently billed blind-solve Batch per generation shard."""

import json
from jsonschema import ValidationError
from batch import dispatch, load_batch
from client import APIError
from expiry import Hold, poll, atomic
from plan import OUT, digest, pack, reserve, read, USD
from second_pass import body
from quality import grade_batch
from references import enrich
from validate import parse


def schedule(api, db, batch, folder, reqs):
    lines = []
    for line in (folder / "output.jsonl").read_text().splitlines():
        row = json.loads(line)
        uid = row["custom_id"]
        ref = json.loads(reqs[uid]["body"]["input"])
        if batch.get("revision") != 3:
            ref = enrich(ref)
        try:
            items = parse(row["response"]["body"])
        except (TypeError, ValueError, KeyError, ValidationError):
            continue
        if [q["slot"] for q in items] != list(range(1, len(ref["original"]) + 1)):
            continue
        payload = body(ref, items)
        payload["max_output_tokens"] = 1800 + 1500 * len(items)
        payload["instructions"] += (
            " 低年级仅指一二年级。三年级以上可输入短词。资料为同册课文或OCR，若原文已给出证据必须据此核实。"
        )
        lines.append(
            dict(
                custom_id="solve-" + uid,
                method="POST",
                url="/v1/responses",
                body=payload,
            )
        )
    if not lines:
        raise Hold("No complete generations to verify")
    blob = ("".join(pack(x) + "\n" for x in lines)).encode()
    if len(blob) > 180_000_000:
        raise ValueError("Oversize verifier")
    receipt = dict(
        sha256=digest(blob),
        units=sum(map(reserve, lines)),
        questions=batch["questions"],
        requests=len(lines),
        output_cap=sum(x["body"]["max_output_tokens"] for x in lines),
    )
    atomic(folder / "verify.jsonl", blob)
    atomic(folder / "verify.json", pack(receipt).encode())
    return submit_verifier(api, db, batch, receipt, blob)


def submit_verifier(api, db, batch, receipt, blob):
    from expiry import parse_requests

    lines = parse_requests(blob)
    reqs = [json.loads(line) for line in lines.values()]
    if (
        sum(map(reserve, reqs)) != receipt["units"]
        or sum(x["body"]["max_output_tokens"] for x in reqs) != receipt["output_cap"]
    ):
        raise Hold("invalid verification cost")
    job = dispatch(api, db, receipt, blob, lines, "verify-" + batch["file"])
    print("verify", job.id, receipt["requests"], flush=True)


def advance(api, db, batch, folder):
    try:
        return _advance(api, db, batch, folder)
    except (APIError, Hold) as e:
        print(
            "verification held",
            folder.name,
            str(e) if isinstance(e, Hold) else type(e).__name__,
            flush=True,
        )


def _advance(api, db, batch, folder):
    if (folder / "quality.json").exists():
        return read(folder / "quality.json")
    _, reqs = load_batch(batch, for_submit=False)
    path = folder / "verify.json"
    if not path.exists():
        if (OUT / "PAUSE").exists() or db.execute(
            "SELECT 1 FROM jobs WHERE id IS NULL"
        ).fetchone():
            return
        schedule(api, db, batch, folder, reqs)
        return
    receipt = read(path)
    row = db.execute(
        "SELECT id FROM jobs WHERE hash=?", (receipt["sha256"],)
    ).fetchone()
    if not row:
        if db.execute("SELECT 1 FROM jobs WHERE id IS NULL").fetchone():
            return
        schedule(api, db, batch, folder, reqs)
        return
    jid = row[0]
    if not jid:
        raise Hold("Unconfirmed review submission")
    result = poll(api, db, receipt, jid, folder / "verify.jsonl", resubmit=True)
    if not result:
        return
    raw = result.output
    atomic(folder / "verify-output.jsonl", raw)
    atomic(folder / "verify-errors.jsonl", result.errors)
    if not raw:
        raise Hold("No completed verification output")
    answers = {}
    bill = 0
    for line in raw.splitlines():
        r = json.loads(line)
        uid = r["custom_id"].removeprefix("solve-")
        if uid not in reqs or uid in answers:
            raise ValueError("Bad verification id")
        response = (r.get("response") or {}).get("body") or {}
        u = response.get("usage") or {}
        bill += u.get("input_tokens", 0) + 5 * u.get("output_tokens", 0)
        answers[uid] = response
    (folder / "verify-cost.json").write_text(pack(dict(usd=bill / USD)))
    with db:
        db.execute(
            "UPDATE jobs SET state=? WHERE hash=?", ("verified", receipt["sha256"])
        )
    return grade_batch(folder, reqs, answers)
