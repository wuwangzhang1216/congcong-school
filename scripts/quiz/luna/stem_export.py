"""Export questions and run Swift grading independently of the slower media jobs."""

from collections import defaultdict
import json
import os
import subprocess
from tempfile import TemporaryDirectory
from pathlib import Path

from plan import pack, read, digest, DATA, ROOT
from standard import require
from standard_store import connect, durable, lock
from stem_plan import RUN
from stem_display import adapt
from stem_stage import key, preflight, previous, coverage
from sync_ios import stage_workshop


def export():
    _guard = lock("stem-export")
    db = connect()
    preflight(db)
    targets = set(map(key, read(RUN / "targets.json")))
    merged, _ = previous(db, targets)
    changed = []
    by_lesson = defaultdict(dict)
    for data, uid in db.execute(
        "select data,uid from stem_slots order by book,lesson,slot"
    ):
        r = json.loads(data)
        r["candidate"] = adapt(r["candidate"])
        require(key(r) in targets and key(r) not in merged, "question conflict")
        changed.append(dict(**r, request=uid))
        merged[key(r)] = r
        by_lesson[r["book"], r["lesson"]][r["slot"]] = r["candidate"]
    res = coverage(merged)
    payload = "".join(pack(q) + "\n" for q in changed).encode()
    with TemporaryDirectory(dir=RUN) as tmp:
        source = Path(tmp)
        books = source / "data/books"
        for path in (DATA / "books").glob("*/lessons/*.json"):
            dest = books / path.relative_to(DATA / "books")
            dest.parent.mkdir(parents=True, exist_ok=True)
            edited = by_lesson.get((path.parent.parent.name, path.stem))
            if not edited:
                os.link(path, dest)
                continue
            lesson = read(path)
            for s, q in edited.items():
                prev = lesson["questions"][s - 1]
                require(prev["id"] == q["id"], "shifted id")
                # Never inherit the old audio when testing unvoiced material.
                lesson["questions"][s - 1] = {
                    k: v
                    for k, v in q.items()
                    if k not in {"action", "reason", "spoken", "slot", "audio"}
                }
            dest.write_text(pack(lesson))
        workshop = source / "number-workshop.json"
        stage_workshop(source, workshop, rewrite=True)
        raw = subprocess.check_output(
            ["bash", "scripts/audit-ios-practice.sh"],
            cwd=ROOT,
            env={
                **os.environ,
                "CSTF_BOOKS": str(books),
                "CSTF_WORKSHOP": str(workshop),
            },
        )
        practice = json.loads(raw)
        require(
            practice["questions"] == res["total"]
            and practice["sourceTypes"] == res["types"]
            and practice["verifiedWorkshop"] == 18,
            "Swift coverage",
        )
    durable(RUN / "text-practice.json", raw)
    durable(RUN / "rewritten.jsonl", payload)
    durable(
        RUN / "bank-audit.json", pack(dict(**res, payload=digest(payload))).encode()
    )
    print(res, flush=True)


if __name__ == "__main__":
    export()
