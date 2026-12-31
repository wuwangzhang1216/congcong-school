"""Continuously stage verified iOS delta packs. Public distribution uses immutable releases."""

import json
from pathlib import Path
from types import SimpleNamespace
import sys
import os
import fcntl
import argparse
import shutil
import subprocess
import time
from companion import ROOT, OUT, WORK, read, atomic
from materialize import snapshot

sys.path.insert(0, str(ROOT / "scripts"))
from ios_resources import build, seed, BUNDLE
from check_ios_resources import audit


def stage_workshop(source, output, *, rewrite=False):
    # Copy may change on a full rewrite. All visual parameters, original
    # question IDs, options, solutions and their order must still match the bundle.
    original = read(BUNDLE / "number-workshop.json")
    updated = {}
    for doc in (source / "data/books/g1up/lessons").glob("*.json"):
        for q in read(doc)["questions"]:
            if "numberTask" in q:
                if q["id"] in updated:
                    raise ValueError("duplicate interactive ID")
                updated[q["id"]] = q
    if len(updated) != len(original) or len(original) != 18:
        raise ValueError("incomplete number workshop")

    def core(r):
        mutable = (
            ("hint", "audio", "question", "explanation")
            if rewrite
            else ("hint", "audio")
        )
        return {k: v for k, v in r.items() if k not in mutable}

    ordered = []
    for old in original:
        q = updated[old["id"]]
        if core(old) != core(q) or (rewrite and old["question"] == q["question"]):
            raise ValueError("number workshop content changed")
        ordered.append(q)
    output.write_text(json.dumps(ordered, ensure_ascii=False, indent=2) + "\n")


def stage(
    base,
    tag,
    ready,
    *,
    target=WORK / "updates",
    additional=(),
    voices=(),
    complete_bank=False,
):
    target.mkdir(parents=True, exist_ok=True)
    prior = target / "prior"
    prior.mkdir(exist_ok=True)
    for name, src in [
        ("online-manifest.json", base / "ios-manifest.json"),
        ("packs", base),
    ]:
        path = prior / name
        if path.is_symlink() and path.resolve() != src.resolve():
            path.unlink()
        if not path.exists():
            path.symlink_to(src.resolve())
    work = target / ("in-progress-" + str(os.getpid()))
    work.mkdir()
    try:
        data = work / "source"
        snapshot(
            data, additional=additional, voices=voices, complete_bank=complete_bank
        )
        actual = len(read(data / "used.json"))
        processed = actual + len(read(data / "held.json"))
        if processed < ready or (
            complete_bank and (processed != ready or actual != ready)
        ):
            raise ValueError("incomplete snapshot")
        packs = work / "packs"
        workshop = work / "number-workshop.json"
        stage_workshop(data, workshop, rewrite=complete_bank)
        subprocess.run(
            ["bash", "scripts/audit-ios-practice.sh"],
            cwd=ROOT,
            env={
                **os.environ,
                "CSTF_BOOKS": str(data / "data/books"),
                "CSTF_WORKSHOP": str(workshop),
            },
            stdout=(work / "practice.json").open("w"),
            check=True,
        )
        build(
            SimpleNamespace(
                snapshot=data, out=packs, previous=prior, previous_tag=tag, books=[]
            )
        )
        audit(data, packs, prior)
        shutil.copyfile(BUNDLE / "seed-data.zip", work / "seed-data.zip")
        seed(packs, prior, work / "seed-data.zip", ["g1up", "g1up-2026"])
        results = read(data / "verification.json")
        if (
            results["totals"]["questions"]
            != read(OUT / "plan.json")["total"]["questions"]
        ):
            raise ValueError("Unexpected loss of questions")
        version = "snapshot-" + results["manifest"][:12]
        work.replace(target / version)
        last = (
            read(target / "current.json") if (target / "current.json").exists() else {}
        )
        atomic(
            target / "current.json",
            dict(
                version=version,
                processed=processed,
                ready=actual,
                totals=results["totals"],
            ),
        )
        # Prune only the previous automatically created stage. Never remove the release.
        if (
            last.get("version", "").startswith("snapshot-")
            and last["version"] != version
        ):
            stale = target / last["version"]
            if stale.parent == target and stale.is_dir() and not stale.is_symlink():
                shutil.rmtree(stale)
        print("verified", version, results["totals"], flush=True)
    finally:
        if work.is_dir():
            shutil.rmtree(work)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", type=Path, required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args()
    lock = open(WORK / "sync.lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    state = WORK / "updates/current.json"
    while not (OUT / "PAUSE").exists():
        status = read(WORK / "voice-status.json")
        complete = status["complete"]
        prior = (
            read(state)["processed"]
            if state.exists()
            else len(read(WORK / "release-1/used.json"))
        )
        if (
            not args.watch
            or complete - prior >= 500
            or (complete > prior and status["pending"] == 0)
        ):
            try:
                stage(args.base, args.tag, complete)
            except Exception as error:
                if not args.watch:
                    raise
                print(
                    "staging held", type(error).__name__, str(error)[:180], flush=True
                )
                time.sleep(300)
        if not args.watch or (WORK / "FINALIZED").exists():
            break
        time.sleep(60)
