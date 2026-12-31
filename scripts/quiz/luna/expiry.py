"""Recover terminal, unexecuted Luna requests within the initial reservation.

One durable send fence per expired parent. A timeout during creation can only
lead to read-only reconciliation. Successful responses survive further expiry.
"""

import json
import os
from dataclasses import dataclass

from plan import OUT, MODEL, LIMIT, digest, pack, reserve


class Hold(ValueError):
    """Insufficient evidence to submit, or to release results downstream."""


def require(ok, reason):
    if not ok:
        raise Hold(reason)


def setup(db):
    db.execute("""CREATE TABLE IF NOT EXISTS expiry_attempts (
        parent TEXT PRIMARY KEY, root TEXT NOT NULL, proof TEXT NOT NULL,
        sha TEXT NOT NULL, count INTEGER NOT NULL, upload TEXT NOT NULL UNIQUE,
        child TEXT UNIQUE, state TEXT NOT NULL)""")


def atomic(path, blob):
    temp = path.with_suffix(f".{os.getpid()}.tmp")
    temp.write_bytes(blob)
    temp.replace(path)


def parse_requests(blob):
    lines = blob.splitlines(keepends=True)
    by_id = {json.loads(line)["custom_id"]: line for line in lines}
    require(len(by_id) == len(lines) and by_id, "duplicate or empty input")
    return by_id


def guard(db, root, blob):
    """An expired ID is still reserved in jobs, tokens and submitted."""
    rows = parse_requests(blob)
    requests = [json.loads(line) for line in rows.values()]
    for req in requests:
        require(
            req["body"]["model"] == MODEL
            and req["url"] == "/v1/responses"
            and req["method"] == "POST"
            and req["body"]["reasoning"]["effort"] == "high",
            "unexpected retry request",
        )
    units = sum(map(reserve, requests))
    cap = units - 4 * sum(r["body"]["max_output_tokens"] for r in requests)
    original = db.execute(
        "SELECT units,cap FROM jobs JOIN tokens USING(hash) WHERE hash=? AND id=?",
        (digest(blob), root),
    ).fetchone()
    require(original == (units, cap), "reservation mismatch")
    require(
        all(
            db.execute("SELECT 1 FROM submitted WHERE uid=?", (uid,)).fetchone()
            for uid in rows
        ),
        "unreserved request",
    )
    spent, unknown = db.execute(
        "SELECT sum(units),count(*)-count(id) FROM jobs"
    ).fetchone()
    missing, total = db.execute(
        "SELECT count(*)-count(cap),sum(cap) FROM jobs LEFT JOIN tokens USING(hash)"
    ).fetchone()
    require(
        not missing and not unknown and spent <= LIMIT and total <= 550_000_000,
        "budget or receipt hold",
    )
    require(not (OUT / "PAUSE").exists(), "queue paused")


@dataclass
class Result:
    status: dict
    output: bytes
    errors: bytes


def split(status, output, errors, expected):
    """Only explicit no-response expiry, or a completely unused empty batch."""
    counts = status["request_counts"]
    expired = status["status"] == "expired"
    require(counts["total"] == len(expected), "total mismatch")
    seen, retry, retained = set(), set(), []
    success = failed = 0
    consumed = {"input_tokens": 0, "output_tokens": 0}
    for bad, raw in [(False, output), (True, errors)]:
        for line in raw.splitlines():
            row = json.loads(line)
            uid = row["custom_id"]
            require(
                uid in expected and uid not in seen, "unknown or duplicate response"
            )
            seen.add(uid)
            response = (row.get("response") or {}).get("body") or {}
            usage = response.get("usage") or {}
            for key in consumed:
                consumed[key] += usage.get(key, 0)
            if (row.get("error") or {}).get("code") == "batch_expired":
                require(
                    expired
                    and bad
                    and "response" in row
                    and row["response"] is None
                    and not row.get("usage")
                    and not row["error"].get("usage"),
                    "ambiguous expiration",
                )
                retry.add(uid)
            elif bad:
                failed += 1
                retained.append(line + b"\n")
            else:
                require(
                    row.get("response") and not row.get("error"), "ambiguous output"
                )
                success += 1
    if (
        not seen
        and expired
        and not status.get("output_file_id")
        and not status.get("error_file_id")
    ):
        # A fully idle batch may carry counters only. Missing or partial evidence holds.
        u = status.get("usage") or {}
        require(
            not status.get("errors")
            and not counts["completed"]
            and not counts["failed"]
            and all(
                u.get(k) == 0 for k in ("input_tokens", "output_tokens", "total_tokens")
            ),
            "no proof of zero execution",
        )
        return set(expected), b""
    require(
        len(seen) == len(expected)
        and counts["completed"] == success
        and counts["failed"] in {failed, failed + len(retry)},
        "incomplete receipt",
    )
    if retry and status.get("usage"):
        consumed["total_tokens"] = sum(consumed.values())
        require(
            all(
                status["usage"].get(key, value) == value
                for key, value in consumed.items()
            ),
            "unexplained usage in expired batch",
        )
    return retry, b"".join(retained)


def recover(api, db, root, parent, sha, upload):
    matches = [
        j
        for j in api.batches.list(limit=100)
        if j.input_file_id == upload
        and (j.metadata or {}).get("parent") == parent
        and j.metadata.get("root") == root
        and j.metadata.get("sha256") == sha
    ]
    require(len(matches) == 1, "awaiting unique provider receipt, resend blocked")
    attach(db, parent, matches[0])
    return matches[0].id


def attach(db, parent, child):
    with db:
        db.execute(
            "UPDATE expiry_attempts SET child=?, state=? WHERE parent=? AND child IS NULL",
            (child.id, child.status, parent),
        )
        require(
            db.execute(
                "SELECT child FROM expiry_attempts WHERE parent=?", (parent,)
            ).fetchone()
            == (child.id,),
            "conflicting provider receipts",
        )


def send(api, db, root, parent, original, blob, proof, n):
    # Uploading JSONL alone does not schedule inference. Commit the fence before
    # the one billable POST, even with other workers polling concurrently.
    guard(db, root, original)
    sha = digest(blob)
    upload = api.files.create(
        file=("expiry-" + sha[:16] + ".jsonl", blob, "application/jsonl"),
        purpose="batch",
    )
    with db:
        db.execute("BEGIN IMMEDIATE")
        guard(db, root, original)
        claimed = db.execute(
            "INSERT OR IGNORE INTO expiry_attempts VALUES (?,?,?,?,?,?,NULL,'pending')",
            (parent, root, proof, sha, n, upload.id),
        ).rowcount
    if not claimed:
        return
    child = api.batches.create(
        input_file_id=upload.id,
        endpoint="/v1/responses",
        completion_window="24h",
        metadata={"root": root, "parent": parent, "sha256": sha},
    )
    attach(db, parent, child)
    print("expiry submitted", parent, child.id, n, flush=True)


def poll(api, db, receipt, root, path, *, resubmit):
    """Follow an expired chain and merge once under the original job ID."""
    setup(db)
    jid = root
    chain = []
    while True:
        attempt = db.execute(
            "SELECT proof,sha,upload,child FROM expiry_attempts WHERE root=? AND parent=?",
            (root, jid),
        ).fetchone()
        if not attempt:
            break
        proof, sha, upload, child = attempt
        if not child:
            child = recover(api, db, root, jid, sha, upload)
        chain.append((jid, proof, sha, upload))
        jid = child
    job = api.batches.retrieve(jid)
    print(path.name, jid, job.status, job.request_counts, flush=True)
    with db:
        if chain:
            db.execute(
                "UPDATE expiry_attempts SET state=? WHERE child=?", (job.status, jid)
            )
        elif job.status != "completed":
            db.execute(
                "UPDATE jobs SET state=? WHERE id=? AND state NOT IN ('checked','review','verified')",
                (job.status, root),
            )
    if job.status not in ("completed", "expired"):
        return
    original = blob = path.read_bytes()
    require(digest(original) == receipt["sha256"], "changed input")
    success, failed = [], []
    directory = OUT / root / "expiry"
    for parent, proof, sha, upload in chain:
        record = (directory / (parent + ".json")).read_bytes()
        require(digest(record) == proof, "changed expiry proof")
        data = json.loads(record)
        success.append(data["output"].encode())
        failed.append(data["errors"].encode())
        rows = parse_requests(blob)
        blob = b"".join(rows[i] for i in data["retry"])
        require(digest(blob) == sha, "changed retry body")
    status = job.model_dump(mode="json")
    meta = status.get("metadata") or {}
    require(
        job.id == jid
        and meta.get("sha256") == digest(blob)
        and status.get("endpoint") == "/v1/responses",
        "batch identity mismatch",
    )
    if chain:
        require(
            meta.get("root") == root
            and meta.get("parent") == parent
            and job.input_file_id == upload,
            "retry identity mismatch",
        )

    def fetch(fid):
        return api.files.content(fid).content if fid else b""

    output, errors = fetch(job.output_file_id), fetch(job.error_file_id)
    rows = parse_requests(blob)
    retry, retained = split(status, output, errors, rows)
    output = output.rstrip(b"\n") + b"\n" if output else b""
    if retry:
        if not resubmit:
            return
        ids = [uid for uid in rows if uid in retry]
        record = pack(
            dict(
                status=status,
                output=output.decode(),
                errors=retained.decode(),
                raw_errors=errors.decode(),
                retry=ids,
            )
        ).encode()
        directory.mkdir(parents=True, exist_ok=True)
        atomic(directory / (jid + ".json"), record)
        send(
            api,
            db,
            root,
            jid,
            original,
            b"".join(rows[u] for u in ids),
            digest(record),
            len(ids),
        )
        return
    return Result(status, b"".join(success + [output]), b"".join(failed + [retained]))
