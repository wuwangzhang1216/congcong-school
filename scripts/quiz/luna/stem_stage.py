"""Build a complete local iOS candidate, without changing the live release."""

import json
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
from plan import read, OUT, DATA, pack
from standard import require, check_ledger, LIMIT, MAX_TOKENS, STOP
from standard_store import D, lock, durable, connect, manifest
from stem_plan import RUN, KIND, BASE
from stem_finish import verify
from stem_display import polish
from companion import WORK, approved_folders, rows, VOICE, MEDIA, decoder, valid, jobs
from standard_ios import base_release, predecode
from sync_ios import stage
from finish_ios import prove
from release_ios import validate
from ios_resources import to_aac

TARGET = RUN / "updates"


def key(r):
    return r["book"], r["lesson"], r["slot"]


def previous(db, targets):
    def scan():
        for f in approved_folders():
            yield from rows(f)
        for (text,) in db.execute("select data from slots"):
            yield json.loads(text)

    kept = {}
    for r in scan():
        k = key(r)
        if k not in targets:
            require(
                k not in kept and r["candidate"]["action"] == "rewrite", "old fallback"
            )
            kept[k] = r
    voices = [
        v
        for p in (WORK, D)
        for v in read(p / "voice-ready.json")
        if key(v) not in targets
    ]
    require(
        set(map(key, voices)) == kept.keys() and len(kept) == len(voices) == 31282,
        "v1.9.3 rows",
    )
    return kept, voices


def coverage(merged):
    unchanged = []
    seen = set()
    types = Counter()
    for batch in read(OUT / "plan.json")["batches"]:
        for req in manifest(dict(file=batch["file"], sha=batch["sha256"])).values():
            ref = json.loads(req["body"]["input"])
            b, lesson = ref["book"]["id"], ref["lesson"]["id"]
            current = read(DATA / "books" / b / "lessons" / (lesson + ".json"))[
                "questions"
            ]
            for s, (old, live) in enumerate(
                zip(ref["original"], current, strict=True), 1
            ):
                k = b, lesson, s
                q = merged[k]["candidate"]
                require(
                    k not in seen
                    and old["id"] == q["id"] == live["id"]
                    and q["action"] == "rewrite",
                    "duplicate or old question",
                )
                if q["question"] == old["question"]:
                    unchanged.append(k)
                if old["question"] != live["question"]:
                    require(
                        all(
                            q[field] == v
                            for field, v in live.items()
                            if field != "audio"
                        ),
                        "unrelated edit " + str(k),
                    )
                seen.add(k)
                types[q["type"]] += 1
    require(
        not unchanged and len(seen) == 39560 and seen == merged.keys(),
        "all stems must differ",
    )
    return dict(total=len(seen), unchanged=0, types=types)


def preflight(db):
    _, base = check_ledger(read(D / "roots.json"))
    cost, tokens = db.execute("select sum(cost),sum(tokens) from calls").fetchone()
    require(cost <= LIMIT and tokens + base <= MAX_TOKENS, "budget")
    require(
        not db.execute(
            "select uid from calls where kind=? and not (state='received' or (state='declined' and details='BadRequestError 400' and cost>0))",
            (KIND,),
        ).fetchone(),
        "unsettled",
    )
    require(read(WORK / "published.json")["tag"] == BASE, "source version")
    require(not STOP.exists() and not (RUN / "STOP").exists(), "paused")
    verify(db)


def transform(rel):
    src = VOICE / rel if valid(VOICE / rel) else MEDIA / rel
    to_aac(src, decoder())


def audio_watch():
    seen = set()
    decoder()
    with ThreadPoolExecutor(max_workers=5) as pool:
        while not STOP.exists() and not (RUN / "STOP").exists():
            if (RUN / "voice-ready.json").exists():
                ready = read(RUN / "voice-ready.json")
                rels = {
                    rel
                    for v in ready
                    for rel in (v["question"], v["explanation"], *v["options"])
                }
                if rels - seen:
                    for _ in pool.map(transform, sorted(rels - seen)):
                        pass
                    seen.update(rels)
                    print(
                        "AAC verified",
                        len(seen),
                        "clips from",
                        len(ready),
                        "questions",
                        flush=True,
                    )
                if (RUN / "rewritten.json").exists() and len(ready) == 8278:
                    status = read(RUN / "edge-progress.json")
                    if (
                        status["complete"] == 8278
                        and status["unique"] == status["ready"] == len(rels)
                        and status["pending"] == status["retrying"] == 0
                    ):
                        return ready
            time.sleep(15)
    raise SystemExit("paused")


def assemble(follow):
    _guard = lock("stem-stage")
    db = connect()
    targets = set(map(key, read(RUN / "targets.json")))
    merged, voices = previous(db, targets)
    if not follow:
        print(
            len(merged),
            "unchanged from v1.9.3",
            len(voices),
            "matched narration",
            len(targets),
            "new",
        )
        return
    predecode(voices)
    fresh = audio_watch()
    preflight(db)
    for (data,) in db.execute("select data from stem_slots order by book,lesson,slot"):
        r = json.loads(data)
        k = key(r)
        require(k in targets and k not in merged, "invalid replacement")
        merged[k] = r
    require(set(map(key, fresh)) == targets, "missing audio")
    polish(merged, fresh, targets)
    voices.extend(fresh)
    audit = coverage(merged)
    rels = set()
    for v in voices:
        paths = [v["question"], v["explanation"], *v["options"]]
        require(
            paths == [item["audio_rel"] for item in jobs(merged[key(v)])],
            "narration mismatch",
        )
        rels.update(paths)
    durable(RUN / "coverage.json", pack(audit).encode())
    print(audit, flush=True)
    base, tag = base_release()
    require(tag == BASE, "changed base")
    if not (TARGET / "current.json").exists():
        stage(
            base,
            tag,
            39560,
            target=TARGET,
            additional=merged.values(),
            voices=voices,
            complete_bank=True,
        )
    state = read(TARGET / "current.json")
    folder = TARGET / state["version"]
    paths = validate(folder)
    result = prove(folder, additional=merged.values(), complete_bank=True)
    require(
        result == dict(questions=39560, clips=len(rels)),
        "incorrect voice or question counts",
    )
    preflight(db)
    status = dict(**state, proof=result, assets=len(paths), prior=tag)
    durable(RUN / "STAGED", pack(status).encode())
    print("Verified local iOS candidate", status, flush=True)


if __name__ == "__main__":
    assemble(sys.argv[1:] == ["--follow"])
