"""Single repair pass on quarantined slots only. Share the original cost ledger and blind grader."""

import argparse, fcntl, json, time
from batch import ledger, dispatch, load_batch, collect, reconcile
from expiry import Hold
from client import client, APIError
from plan import ROOT, OUT, USD, LIMIT, DATA, digest, request, pack, read, reserve
from references import enrich
from review_queue import advance
from companion import atomic

BASE = OUT / "recover"
EXTRA = """
本次只补做未通过的题位。original 是需要输出的子集，严格按子集中的 slot 和顺序返回。
repair 里有原位置、上次失败原因和已通过题目的简要信息。不得复用失败答案或与已通过题重复。
整课的题型比例按已通过题和补题合起来算，不能要求只有一两题的子集包含三种题型。
优先用容易判定的连线、排序、数字填空，连线恰好四对，左右各自无重复且无近义歧义，每个词块不超过18字。
拼句明确约束顺序，不出现重复词块或逗号。调整前后必须保持同一课的能力目标。即使参考不足也要优先设计同考点、自含材料的新问题。
"""


def lines(f):
    return [json.loads(x) for x in f.read_text().splitlines()]


def prepare(b, src):
    _, reqs = load_batch(b, for_submit=False)
    accepted = {
        (r["lesson"], r["slot"]): r["candidate"] for r in lines(src / "screened.jsonl")
    }
    failed = {(r["lesson"], r["slot"]): r for r in lines(src / "quarantine.jsonl")}
    group = []
    for req in reqs.values():
        ref = json.loads(req["body"]["input"])
        l = ref["lesson"]["id"]
        for q in ref["original"]:
            if "numberTask" in q:
                accepted[l, q["slot"]] = q
        subset = [q["slot"] for q in ref["original"] if (l, q["slot"]) not in accepted]
        if not subset:
            continue
        if b.get("revision") != 3:
            ref = enrich(ref)
        original = read(DATA / "books" / ref["book"]["id"] / "lessons" / (l + ".json"))[
            "questions"
        ]
        if [q["id"] for q in original] != [q["id"] for q in ref["original"]]:
            raise ValueError(l)
        locked = {
            str(k): {s: v[s] for s in ("question", "type", "options")}
            for (lesson, k), v in accepted.items()
            if lesson == l
        }
        reasons = []
        for n in subset:
            r = failed.get((l, n), {})
            reasons.append(
                dict(
                    errors=r.get("errors", ["missing"]),
                    note=r.get("verdict", {}).get("reason", "")[:130],
                )
            )
        ref["repair"] = dict(positions=subset, locked=locked, reasons=reasons)
        ref["original"] = [
            dict(slot=j, **{k: v for k, v in original[i - 1].items() if k != "audio"})
            for j, i in enumerate(subset, 1)
        ]
        group.append(request(ref, req["body"]["instructions"] + EXTRA))
    if not group:
        return None
    blob = "".join(pack(r) + "\n" for r in group).encode()
    sha = digest(blob)
    file = "repair-" + sha[:16] + ".jsonl"
    info = dict(
        file=file,
        sha256=sha,
        revision=3,
        source=b["sha256"],
        units=sum(map(reserve, group)),
        questions=sum(len(json.loads(x["body"]["input"])["original"]) for x in group),
        requests=len(group),
        output_cap=sum(r["body"]["max_output_tokens"] for r in group),
    )
    (OUT / file).write_bytes(blob)
    return info


def publish(batch, folder):
    _, reqs = load_batch(batch, for_submit=False)
    refs = {
        r["lesson"]["id"]: r
        for r in (json.loads(x["body"]["input"]) for x in reqs.values())
    }
    answers = lines(folder / "screened.jsonl") + lines(folder / "quarantine.jsonl")
    accepted = []
    for l, ref in refs.items():
        rows = [x for x in answers if x["lesson"] == l]
        if len(rows) != len(ref["original"]):
            continue
        ctx = ref["repair"]
        combined = {int(k): v for k, v in ctx["locked"].items()}
        for r in rows:
            k = ctx["positions"][r["slot"] - 1]
            r["slot"] = r["candidate"]["slot"] = k
            combined[k] = r["candidate"]
        run = 0
        seen = set()
        invalid = set()
        tap = 0
        for k, q in sorted(combined.items()):
            key = (q["question"].strip(), tuple(sorted(q["options"])))
            if key in seen:
                invalid.update(
                    i
                    for i, v in combined.items()
                    if (v["question"].strip(), tuple(sorted(v["options"]))) == key
                )
            seen.add(key)
            run = (
                run + 1
                if q["type"] in ("choice", "true_false") and "numberTask" not in q
                else 0
            )
            tap += int(run > 0)
            if run > 2:
                invalid.update([k - 2, k - 1, k])
        if tap * 2 > len(combined) or len({q["type"] for q in combined.values()}) < 3:
            continue
        for r in rows:
            r["errors"] = [
                err for err in r["errors"] if err not in ["mix", "consecutive"]
            ]
            if r["slot"] not in invalid and not r["errors"]:
                accepted.append(r)
    target = OUT / "repairs" / batch["sha256"]
    target.mkdir(parents=True, exist_ok=True)
    (target / "screened.jsonl").write_text("".join(pack(r) + "\n" for r in accepted))
    atomic(
        target / "quality.json",
        dict(passed=len(accepted), screened=len(answers), requested=batch["questions"]),
    )
    print(
        "verified", batch["file"], len(accepted), "of", batch["questions"], flush=True
    )


def tick(db, api):
    if api:
        reconcile(api, db)
    submitted = {h: (i, s) for h, i, s in db.execute("SELECT hash,id,state FROM jobs")}
    if any(not i for i, s in submitted.values()):
        print("Waiting for a confirmed receipt. No duplicate submissions.", flush=True)
    planned = [read(f) for f in sorted(BASE.glob("*.json"))]
    scheduled = {b["source"] for b in planned}
    units = sum(x["units"] for x in planned)
    original = read(OUT / "plan.json")["batches"]
    screened = all(
        (
            OUT
            / (submitted.get(b["sha256"], (None, None))[0] or "unconfirmed")
            / "quality.json"
        ).exists()
        for b in original
    )
    deferred = []
    for b in original:
        if b["sha256"] in scheduled:
            continue
        jid = submitted.get(b["sha256"], (None, None))[0]
        if not jid or not (OUT / jid / "quality.json").exists():
            continue
        retry = prepare(b, OUT / jid)
        if not retry:
            continue
        # Leave substantial room for all original verification batches and retry checks.
        if not screened and units + retry["units"] > 6 * USD:
            deferred.append(
                dict(
                    source=b["sha256"],
                    questions=retry["questions"],
                    reason="waiting for primary reviews",
                )
            )
            continue
        planned.append(retry)
        units += retry["units"]
        atomic(BASE / (b["sha256"] + ".json"), retry)
    print(
        "repair plan",
        sum(b["questions"] for b in planned),
        len(planned),
        "reservations USD",
        units / USD,
        flush=True,
    )
    if not api:
        return
    for b in planned:
        if (OUT / "PAUSE").exists():
            return
        if (OUT / "repairs" / b["sha256"] / "quality.json").exists():
            continue
        jid, state = submitted.get(b["sha256"], (None, None))
        if not jid:
            if any(not i for i, _ in submitted.values()):
                continue
            # After the main run, admit further repairs only with room for a
            # second (blind) pass. Exact submitted costs remain guarded by claim.
            if screened:
                outstanding = [
                    x
                    for x in planned
                    if x["sha256"] in submitted
                    and not (OUT / submitted[x["sha256"]][0] / "verify.json").exists()
                ]
                dollars = db.execute("SELECT SUM(units) FROM jobs").fetchone()[0]
                tokens = db.execute("SELECT SUM(cap) FROM tokens").fetchone()[0]
                headroom = sum(x["units"] for x in outstanding + [b])
                token_room = sum(
                    x["units"] - 4 * x["output_cap"] for x in outstanding + [b]
                )
                if (
                    dollars + b["units"] + headroom > LIMIT
                    or tokens + b["units"] - 4 * b["output_cap"] + token_room
                    > 550_000_000
                ):
                    deferred.append(
                        dict(
                            source=b["source"],
                            questions=b["questions"],
                            reason="reservation limit",
                        )
                    )
                    continue
            blob, reqs = load_batch(b, for_submit=False)
            if any(
                r != request(json.loads(r["body"]["input"]), r["body"]["instructions"])
                or not r["body"]["instructions"].endswith(EXTRA)
                for r in reqs.values()
            ):
                raise ValueError("Unexpected repair parameters")
            try:
                job = dispatch(api, db, b, blob, reqs, b["file"])
            except (APIError, Hold) as exc:
                print("repair held", b["file"], type(exc).__name__, flush=True)
                break
            submitted[b["sha256"]] = (job.id, job.status)
            print("queued", b["file"], job.id, flush=True)
        elif state not in ("checked", "review"):
            collect(api, db, b, jid, resubmit=True)
        elif advance(api, db, b, OUT / jid) is not None:
            publish(b, OUT / jid)
    atomic(
        OUT / "repair-status.json",
        dict(
            primary_screened=screened,
            planned=sum(b["questions"] for b in planned),
            deferred=deferred,
            verified=sum(
                (OUT / "repairs" / b["sha256"] / "quality.json").exists()
                for b in planned
            ),
            updated=time.strftime("%Y-%m-%d %H:%M:%S %Z"),
        ),
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--start", action="store_true")
    args = parser.parse_args()
    BASE.mkdir(exist_ok=True)
    lock = open(BASE / "retry.lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    db = ledger(ROOT / ".git/luna-usage.sqlite")
    api = client() if args.start else None
    while (
        not (OUT / "PAUSE").exists() and not (ROOT / "dist/ios-sync/FINALIZED").exists()
    ):
        try:
            tick(db, api)
        except APIError as exc:
            print(
                "API error",
                type(exc).__name__,
                getattr(exc, "status_code", None),
                flush=True,
            )
        if not args.start:
            break
        time.sleep(180)
