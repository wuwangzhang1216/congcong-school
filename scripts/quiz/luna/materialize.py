"""Overlay screened, fully narrated rows on immutable lesson slots, never append."""

import shutil, sys, os
from collections import Counter
from pathlib import Path
from companion import (
    WORK,
    MEDIA,
    VOICE,
    ROOT,
    read,
    atomic,
    digest,
    jobs,
    rows,
    approved_folders,
    valid,
)
from corrections import FIXES


def same_exercise(first, second):
    return (
        first["question"].strip() == second["question"].strip()
        and sorted(first["options"]) == sorted(second["options"])
        and first.get("numberTask", {}).get("visual")
        == second.get("numberTask", {}).get("visual")
    )


def snapshot(stage, *, additional=(), voices=(), complete_bank=False):
    source = ROOT / "apps/web/public/data"
    stage = Path(stage)
    stage.mkdir(parents=True, exist_ok=True)
    if (stage / "data").exists():
        raise ValueError("Use a fresh snapshot directory")
    target = stage / "data/books"
    shutil.copytree(
        source / "books", target, ignore=shutil.ignore_patterns(".DS_Store")
    )
    shutil.copy2(source / "index.json", stage / "data/index.json")
    ready = {
        (r["book"], r["lesson"], r["slot"]): r
        for r in ([] if complete_bank else read(WORK / "voice-ready.json"))
    }
    for r in voices:
        key = (r["book"], r["lesson"], r["slot"])
        if key in ready:
            raise ValueError("overlapping narration " + str(key))
        ready[key] = r
    processed = set()
    # Compare against the final occupants, independent of incoming slot order.
    replaced = set(ready)
    changed = {}
    used = []
    held = []
    sources = [] if complete_bank else [rows(folder) for folder in approved_folders()]
    for source_rows in [*sources, additional]:
        for r in source_rows:
            b, l, s = r["book"], r["lesson"], r["slot"]
            key = (b, l, s)
            if key not in ready:
                continue
            if key in processed:
                raise ValueError(key)
            processed.add(key)
            file = target / b / "lessons" / (l + ".json")
            if file not in changed:
                changed[file] = read(file)
            doc = changed[file]
            old = doc["questions"][s - 1]
            new = r["candidate"]
            if old["id"] != new["id"] or doc["id"] != l or doc["bookId"] != b:
                raise ValueError(key)
            dedicated = "numberTask" in old
            if complete_bank and (
                new["action"] != "rewrite"
                or any(
                    new.get(k) != old.get(k)
                    for k in ("numberTask", "knowledge_point", "difficulty", "score")
                )
            ):
                raise ValueError("changed question metadata " + l)
            if dedicated:
                frozen = ("numberTask", "options", "answer", "type")
                if not complete_bank:
                    frozen += ("question", "explanation")
                if (not complete_bank and new["action"] != "keep") or any(
                    new.get(k) != old[k] for k in frozen
                ):
                    raise ValueError("interactive task changed " + l)
            if (l, old["id"]) in FIXES and new["action"] == "keep":
                held.append([*key, "interactive or corrected original"])
                continue
            voice = ready[key]
            paths = [voice["question"], voice["explanation"], *voice["options"]]
            if paths != [j["audio_rel"] for j in jobs(r)]:
                raise ValueError("audio mismatch " + l)
            public = []
            for rel in paths:
                src = VOICE / rel if valid(VOICE / rel) else MEDIA / rel
                if not valid(src):
                    raise ValueError(rel)
                filekey = (
                    "audio/"
                    + rel[:-4]
                    + ".edge-"
                    + digest(src.read_bytes())[:12]
                    + ".mp3"
                )
                dest = stage / filekey
                if not dest.exists():
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    os.link(src, dest)
                public.append("/" + filekey)
            q = {
                k: new[k]
                for k in (
                    "type",
                    "question",
                    "answer",
                    "options",
                    "explanation",
                    "hint",
                    "knowledge_point",
                    "difficulty",
                    "id",
                    "score",
                )
                if k in new
            }
            if dedicated:
                q["numberTask"] = old["numberTask"]
            q["audio"] = dict(
                question=public[0], explanation=public[1], options=public[2:]
            )
            if any(
                p is not old
                and ((b, l, index) not in replaced or (b, l, index) in processed)
                and same_exercise(p, q)
                for index, p in enumerate(doc["questions"], 1)
            ):
                held.append([*key, "duplicate"])
                continue
            doc["questions"][s - 1] = q
            used.append([*key, q["id"], q["type"]])
    if processed != ready.keys():
        raise ValueError("unmatched voice")
    for file, doc in changed.items():
        atomic(file, doc)
    atomic(stage / "used.json", used)
    atomic(stage / "held.json", held)
    print(
        "Luna", len(used), Counter(q[-1] for q in used), "held", len(held), flush=True
    )


if __name__ == "__main__":
    snapshot(sys.argv[1])
