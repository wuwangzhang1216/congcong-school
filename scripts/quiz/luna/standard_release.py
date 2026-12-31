"""Pin, verify and optionally activate an immutable, fully narrated Standard release."""

import argparse
import json
import re
import sqlite3
from companion import WORK, read, atomic, OUT
from finish_ios import prove, publish, require
from release_ios import (
    BUNDLE,
    RELEASES,
    SERVICE,
    TAG,
    activate,
    checksum,
    pin,
    validate,
)
from standard import check_ledger, LIMIT, MAX_TOKENS, STOP
from standard_store import D, lock


def check_stage(plan_hash):
    require(
        checksum(OUT / "plan.json") == plan_hash and not STOP.exists(),
        "paused or plan changed",
    )
    require((D / "DRAINED").is_file() and (D / "STAGED").is_file(), "not staged")
    _, base = check_ledger(read(D / "roots.json"))
    stage = read(D / "updates/current.json")
    n = read(OUT / "plan.json")["total"]["questions"]
    audio = read(D / "edge-progress.json")
    require(
        audio["complete"] == audio["questions"]
        and audio["pending"] == audio["retrying"] == 0
        and audio["unique"] == audio["ready"],
        "missing clips",
    )
    with sqlite3.connect(f"file:{D / 'standard.sqlite'}?mode=ro", uri=True) as db:
        cost, tok = db.execute("select sum(cost),sum(tokens) from calls").fetchone()
        require(cost <= LIMIT and tok + base <= MAX_TOKENS, "budget")
        require(
            not db.execute("select 1 from calls where state!='received'").fetchone(),
            "open generation",
        )
        require(not db.execute("select 1 from skipped").fetchone(), "missing slots")
        require(
            db.execute("select count(*) from slots").fetchone()[0] == audio["complete"],
            "missing narration",
        )
    require(
        len(read(WORK / "voice-ready.json")) + audio["complete"]
        == n
        == stage["processed"]
        == stage["ready"]
        == stage["totals"]["questions"]
        == stage["totals"]["luna"],
        "coverage",
    )
    return stage


def exact_rows():
    with sqlite3.connect(f"file:{D / 'standard.sqlite'}?mode=ro", uri=True) as db:
        for (data,) in db.execute("select data from slots"):
            yield json.loads(data)


def run(args):
    _guard = lock("release")
    require(
        TAG.fullmatch(args.tag)
        and TAG.fullmatch(args.previous)
        and args.tag != args.previous
        and re.fullmatch("[0-9a-f]{40}", args.target),
        "release identities",
    )
    stage = check_stage(args.plan)
    folder = WORK / args.tag
    previous = WORK / args.previous
    require(
        read(WORK / "published.json")["tag"] == args.previous, "current version changed"
    )
    require(
        SERVICE.read_text().count(RELEASES + args.previous) == 1, "iOS version changed"
    )
    for name in ("ios-manifest.json", "seed-data.zip", "seed-index.json"):
        source = previous if name == "seed-data.zip" else previous / "packs"
        require(
            checksum(BUNDLE / name) == checksum(source / name), "iOS bundle changed"
        )
    if not folder.exists():
        pin(args.tag, stage["ready"], updates=D / "updates")
    require(read(folder / "pin.json") == stage, "stale pin")
    validate(folder)
    require(
        checksum(folder / "number-workshop.json")
        == checksum(D / "updates" / stage["version"] / "number-workshop.json"),
        "number workshop changed",
    )
    verified = prove(folder, additional=exact_rows())
    clips = {
        rel
        for path in (D / "voice-ready.json", WORK / "voice-ready.json")
        for v in read(path)
        for rel in (v["question"], v["explanation"], *v["options"])
    }
    require(
        verified == dict(questions=stage["ready"], clips=len(clips)),
        "incorrect slot or clip count",
    )
    print("verified", verified, flush=True)
    atomic(folder / "verified-slots.json", verified)
    if not args.activate:
        return
    publish(
        folder,
        args.tag,
        args.target,
        stage,
        args.plan,
        check_stage=check_stage,
        stop=STOP,
        description="聪聪学堂 iOS 分册资源包。包含 95 册教材、39,560 道练习及题干、选项和解析配音。",
    )
    require(check_stage(args.plan) == stage, "stale snapshot")
    activate(args.tag)
    require(
        read(WORK / "published.json")["version"] == stage["version"]
        and checksum(BUNDLE / "ios-manifest.json")
        == checksum(folder / "packs/ios-manifest.json")
        and checksum(BUNDLE / "seed-data.zip") == checksum(folder / "seed-data.zip")
        and checksum(BUNDLE / "number-workshop.json")
        == checksum(folder / "number-workshop.json")
        and RELEASES + args.tag in SERVICE.read_text(),
        "iOS activation failed",
    )
    atomic(D / "ACTIVATED.json", dict(plan=args.plan, tag=args.tag, **stage))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for k in ("tag", "plan", "previous", "target"):
        parser.add_argument("--" + k, required=True)
    parser.add_argument("--activate", action="store_true")
    run(parser.parse_args())
