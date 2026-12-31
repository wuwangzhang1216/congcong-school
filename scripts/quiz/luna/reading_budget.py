"""Reconcile only zero-use cancellations, without mutating previous reservations."""

import sqlite3
from plan import USD, MODEL, read
from standard import NANO, MAX_TOKENS, LEGACY, envelope, require, check_ledger
from standard_store import D
from reading_plan import KIND


def budget(roots):
    booked, tokens = check_ledger(roots)
    released = 0
    with sqlite3.connect(f"file:{LEGACY}?mode=ro", uri=True) as db:
        for job, (sha, units) in {
            i: (h, u) for i, h, u in db.execute("select id,hash,units from jobs")
        }.items():
            p = D / job / "receipt.json"
            if not p.exists():
                continue
            r = read(p)
            if (
                r["status"] != "cancelled"
                or r["request_counts"]["completed"]
                or r["request_counts"]["failed"]
            ):
                continue
            if any(
                r["usage"].get(k) != 0
                for k in ("input_tokens", "output_tokens", "total_tokens")
            ):
                continue
            require(
                not r.get("errors")
                and not r.get("output_file_id")
                and r["id"] == job
                and r["model"] == MODEL
                and r["metadata"]["sha256"] == sha == roots[job]["sha"],
                "cancellation receipt mismatch",
            )
            require(
                not db.execute(
                    "select 1 from expiry_attempts where root=? or parent=?", (job, job)
                ).fetchone(),
                "resubmission",
            )
            released += units * (NANO // USD)
    require(0 <= released <= booked, "invalid release")
    return booked - released, tokens


def claim_reading(db, uid, req, legacy, tokens):
    cost, count = envelope(req)
    with db:
        db.execute("begin immediate")
        spent, used, reading = db.execute(
            "select sum(cost),sum(tokens),sum(case when kind=? then cost else 0 end) from calls",
            (KIND,),
        ).fetchone()
        if (
            spent + cost + legacy + 3 * NANO > 98 * NANO
            or tokens + used + count > MAX_TOKENS
            or reading + cost > 30 * NANO
        ):
            return False
        c = db.execute(
            "update calls set state='sent',cost=?,tokens=? where uid=? and kind=? and state='queued'",
            (cost, count, uid, KIND),
        )
        require(c.rowcount == 1, "replay refused")
    return True
