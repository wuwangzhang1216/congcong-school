"""Build a complete local, verified iOS resource candidate, never publish from this job."""

from collections import Counter, defaultdict
import argparse
import json
import os
import shutil
import subprocess
import tempfile
from types import SimpleNamespace
from pathlib import Path
from plan import ROOT, read, HERE
from reading_extra import extras
from reading_run import RUN, D, connect, lock, require, plan
from reading_edge import attach
from reading_content import norm
from companion import WORK, MEDIA, VOICE, valid, atomic
from ios_resources import build, seed, checksum
from check_ios_resources import audit
from release_ios import validate

BASE = "v1.9.4-ios-resources"
TARGET = "v1.9.5-ios-resources"


def previous():
    state = read(WORK / BASE / "pin.json")
    folder = D / "stems-v194/updates" / state["version"]
    require(
        checksum(folder / "packs/ios-manifest.json")
        == checksum(WORK / BASE / "packs/ios-manifest.json"),
        "base manifest",
    )
    return folder


def libraries(dest, *, preview=False):
    folder = previous()
    index = read(folder / "packs/seed-index.json")
    jobs = plan()
    entries = {j["slot"]: j for j in jobs}
    db = connect()
    entries.update(extras(db))
    jobs = list(entries.values())
    data = {
        slot: json.loads(raw)
        for slot, raw in db.execute("select slot,data from readings")
    }
    require(data.keys() <= entries.keys(), "unplanned content")
    if not preview:
        require(
            data.keys() == entries.keys() == set(read(RUN / "voiced.json")),
            "incomplete library",
        )
    planned = defaultdict(list)
    old = set()
    for j in jobs:
        planned[j["book"]].append(j)
    for file in (folder / "source/data/books").glob("*/stories.json"):
        for story in read(file)["stories"]:
            old.add(norm("".join(s["text"] for s in story["sentences"])))
    result = []
    scopes = Counter()
    unique = set()
    for b in index["books"]:
        bid = b["id"]
        outline = read(folder / "source/data/books" / bid / "outline.json")
        unit_order = {u["unit_number"]: k for k, u in enumerate(outline["units"])}
        group = sorted(planned[bid], key=lambda j: (unit_order[j["unit"]], j["rank"]))
        stories = []
        for j in group:
            if j["slot"] not in data:
                continue
            story = data[j["slot"]]
            story["subject"] = b["subject"]
            require(
                story["bookId"] == bid
                and story["lessonId"] == j["lesson"]
                and len(story["questions"]) == j["ref"]["count"]
                and story["unitTitle"]
                == outline["units"][unit_order[story["unitNumber"]]]["title"],
                "wrong edition",
            )
            require(
                norm("".join(s["text"] for s in story["sentences"])) not in old,
                "unchanged article",
            )
            refs = attach(story, j["ref"])
            unique.update(refs)
            stories.append(story)
            scopes[b["subject"]] += 1
        if not stories and preview:
            continue
        if not preview:
            require(
                len(stories) >= 32
                and all(
                    sum(s["unitNumber"] == u for s in stories) >= 4 for u in unit_order
                ),
                "unit gap",
            )
        b["hasStories"] = True
        b.pop("storySourceId", None)
        path = dest / "data/books" / bid / "stories.json"
        path.parent.mkdir(exist_ok=True, parents=True)
        library = dict(
            subject=b["subject"], bookId=bid, textbook=b["fullName"], stories=stories
        )
        atomic(path, library)
        result.append(path)
    require(sum(scopes.values()) == len(data) > 0, "missing stories")
    atomic(dest / "data/index.json", index)
    print("reading", dict(scopes), len(unique), "clips", flush=True)
    if not preview:
        for rel in sorted(unique):
            src = VOICE / rel if valid(VOICE / rel) else MEDIA / rel
            require(valid(src), rel)
            target = dest / "audio" / rel
            target.parent.mkdir(exist_ok=True, parents=True)
            os.link(src, target)
    return result


def swift_check(files):
    code = ROOT / "apps/mobile/ChinaTextbookStudy"
    binary = RUN / "audit"
    subprocess.run(
        [
            "swiftc",
            code / "Models/CoreTypes.swift",
            code / "Domain/Grade.swift",
            code / "Domain/StudyCoach.swift",
            HERE / "reading_audit.swift",
            "-o",
            binary,
        ],
        check=True,
    )
    subprocess.run([binary, *files], check=True)


def stage(*, preview=False):
    _guard = lock("reading-stage")
    os.environ["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + os.getenv("PATH", "")
    if preview:
        swift_check(libraries(RUN / "preview", preview=True))
        return
    if not __debug__:
        raise RuntimeError("ZIP audit requires Python assertions")
    base = previous()
    target = WORK / TARGET
    require(not target.exists(), "candidate path already exists")
    with tempfile.TemporaryDirectory(dir=RUN) as temp:
        root = Path(temp)
        out = root / "result"
        source = out / "source"
        prior = root / "prior"
        prior.mkdir()
        (prior / "online-manifest.json").symlink_to(base / "packs/ios-manifest.json")
        (prior / "packs").symlink_to(base / "packs")
        shutil.copytree(
            base / "source/data",
            source / "data",
            ignore=shutil.ignore_patterns("stories.json", "index.json"),
        )
        (source / "story-images").mkdir()
        for name in ["used.json", "held.json"]:
            shutil.copyfile(base / "source" / name, source / name)
        for name in ["number-workshop.json", "practice.json", "seed-data.zip"]:
            shutil.copyfile(base / name, out / name)
        files = libraries(source)
        swift_check(files)
        packs = out / "packs"
        build(
            SimpleNamespace(
                snapshot=source, out=packs, previous=prior, previous_tag=BASE, books=[]
            )
        )
        audit(source, packs, prior)
        seed(packs, prior, out / "seed-data.zip", ["g1up", "g1up-2026"])
        stats = read(source / "verification.json")
        counts = stats["totals"]
        info = read(RUN / "plan.json")
        require(
            counts["stories"] == info["stories"]
            and counts["story_questions"] == info["questions"]
            and counts["questions"] == counts["luna"] == 39560,
            "unexpected counts",
        )
        validate(out)
        receipt = dict(
            version="snapshot-" + stats["manifest"][:12],
            prior=BASE,
            totals=counts,
            plan=info["sha"],
        )
        atomic(out / "pin.json", receipt)
        out.rename(target)
        atomic(RUN / "STAGED", receipt)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--preview", action="store_true")
    stage(**vars(p.parse_args()))
