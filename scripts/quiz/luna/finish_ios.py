"""Finish one pinned Luna plan. No new model calls. Never overwrite a release."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import re
import sqlite3
import subprocess
import time
from zipfile import ZipFile

from companion import (
    ROOT,
    OUT,
    WORK,
    VOICE,
    MEDIA,
    approved_folders,
    rows,
    jobs,
    read,
    atomic,
)
from expiry import require, Hold
from ios_resources import checksum, sha, CACHE, BUNDLE
from plan import LIMIT
from release_ios import TAG, RELEASES, SERVICE, pin, validate, activate, pack_root

REPO = "wuwangzhang1216/congcong-school"
API = "repos/" + REPO + "/releases"


def ready(plan, progress, repair, voice, stage, count):
    if (
        progress["complete"] != len(plan["batches"])
        or any(
            progress[k]
            for k in ("pending", "active", "verifying", "expiry_unconfirmed")
        )
        or not repair["primary_screened"]
        or repair["deferred"]
        or repair["verified"] != count
    ):
        return False
    if (
        voice["batches"] != len(plan["batches"]) + count
        or voice["failed"]
        or voice["pending"]
        or voice["unique"] != voice["ready"]
        or voice["complete"] != voice["approved"]
        or voice["complete"] != stage["processed"]
    ):
        return False
    require(
        stage["ready"] == stage["processed"] == stage["totals"]["luna"], "held slots"
    )
    require(
        stage["totals"]["questions"] == plan["total"]["questions"],
        "question count changed",
    )
    return True


def preflight(plan_hash):
    require(
        checksum(OUT / "plan.json") == plan_hash and not (OUT / "PAUSE").exists(),
        "paused or changed plan",
    )
    plan = read(OUT / "plan.json")
    stage = read(WORK / "updates/current.json")
    repairs = [read(f) for f in (OUT / "recover").glob("*.json")]
    if not ready(
        plan,
        read(OUT / "progress.json"),
        read(OUT / "repair-status.json"),
        read(WORK / "voice-status.json"),
        stage,
        len(repairs),
    ):
        return
    with sqlite3.connect(f"file:{ROOT}/.git/luna-usage.sqlite?mode=ro", uri=True) as db:
        ids = dict(db.execute("SELECT hash,id FROM jobs"))
        units, cap, n = db.execute(
            "SELECT sum(units),sum(cap),count(cap) FROM jobs LEFT JOIN tokens USING(hash)"
        ).fetchone()
        require(
            all(ids.values())
            and n == len(ids)
            and units <= LIMIT
            and cap <= 550_000_000,
            "budget or receipt mismatch",
        )
        require(
            not db.execute(
                "SELECT 1 FROM expiry_attempts WHERE child IS NULL"
            ).fetchone(),
            "unconfirmed resubmission",
        )
    folders = [OUT / ids[b["sha256"]] for b in plan["batches"]] + [
        OUT / "repairs" / b["sha256"] for b in repairs
    ]
    require(
        all(
            (f / "quality.json").exists() and not (f / "quality-hold.txt").exists()
            for f in folders
        ),
        "quality hold",
    )
    require(
        sum(read(f / "quality.json")["passed"] for f in folders) == stage["ready"],
        "incomplete voice or screening",
    )
    return stage


def prove(folder, *, additional=(), complete_bank=False):
    """Check every approved question, answer, explanation and converted audio file."""
    manifest = read(folder / "packs/ios-manifest.json")
    plan = {tuple(x[:3]): x[3:] for x in read(folder / "source/used.json")}
    approved = {}
    sources = [] if complete_bank else [rows(f) for f in approved_folders()]
    for group in [*sources, additional]:
        for r in group:
            key = r["book"], r["lesson"], r["slot"]
            require(key not in approved, "duplicate approved slot")
            approved[key] = r
    require(approved.keys() == plan.keys(), "approved set changed")
    found, clips = set(), set()
    for b in manifest["books"]:

        def locate(k):
            return pack_root(folder, b[k]) / b[k]["name"]

        with ZipFile(locate("data")) as data, ZipFile(locate("audio")) as audio:
            for name in data.namelist():
                if "/lessons/" not in name or not name.endswith(".json"):
                    continue
                lesson = json.loads(data.read(name))
                for i, q in enumerate(lesson["questions"], 1):
                    key = b["bookId"], lesson["id"], i
                    if key not in plan:
                        continue
                    r = approved[key]
                    require(
                        key not in found
                        and plan[key] == [q["id"], q["type"]]
                        and all(
                            v == r["candidate"][k] for k, v in q.items() if k != "audio"
                        ),
                        "question mismatch",
                    )
                    found.add(key)
                    a = q["audio"]
                    for url, j in zip(
                        [a["question"], a["explanation"], *a["options"]],
                        jobs(r),
                        strict=True,
                    ):
                        rel = j["audio_rel"]
                        require(
                            url.startswith("/audio/" + rel[:-4] + ".edge-")
                            and url.endswith(".mp3"),
                            "wrong voice reference",
                        )
                        member = url[1:-4] + ".m4a"
                        if member in clips:
                            continue
                        raw = next(
                            (
                                checksum(p / rel)
                                for p in (VOICE, MEDIA)
                                if (p / rel).is_file()
                                and url.endswith(
                                    ".edge-" + checksum(p / rel)[:12] + ".mp3"
                                )
                            ),
                            None,
                        )
                        require(
                            raw
                            and checksum(CACHE / (raw + ".m4a"))
                            == sha(audio.read(member)),
                            "wrong audio bytes",
                        )
                        clips.add(member)
    require(found == plan.keys(), "missing question")
    return dict(questions=len(found), clips=len(clips))


def github(*args):
    return json.loads(subprocess.check_output(["gh", "api", *args], timeout=100))


def verify_assets(paths, remote, *, partial=False):
    require(
        remote.keys() <= paths.keys() and (partial or remote.keys() == paths.keys()),
        "unexpected release files",
    )
    for name, a in remote.items():
        path = paths[name]
        require(
            a["state"] == "uploaded"
            and a["size"] == path.stat().st_size
            and a["digest"] == "sha256:" + checksum(path),
            "release asset mismatch",
        )


def publish(
    folder,
    tag,
    target,
    stage,
    plan_hash,
    *,
    check_stage=preflight,
    stop=OUT / "PAUSE",
    description="已复核并配音的课堂练习及分册资源包。",
):
    paths = validate(folder)
    title = tag.split("-")[0] + " · 聪聪学堂 iOS 题库与配音"
    receipt = folder / "draft.json"
    if not receipt.exists():
        releases = github(API + "?per_page=100", "--paginate", "--slurp")
        require(
            not any(x["tag_name"] == tag for page in releases for x in page),
            "release already exists",
        )
        require(not (folder / "creating").exists(), "ambiguous draft creation")
        require(
            github("repos/" + REPO + "/commits/main")["sha"] == target,
            "remote main changed",
        )
        require(check_stage(plan_hash) == stage, "snapshot changed")
        (folder / "creating").touch(exist_ok=False)
        result = github(
            "--method",
            "POST",
            API,
            "-f",
            "tag_name=" + tag,
            "-f",
            "name=" + title,
            "-f",
            "target_commitish=" + target,
            "-F",
            "draft=true",
            "-F",
            "prerelease=true",
            "-f",
            "make_latest=false",
            "-f",
            "body=" + description,
        )
        atomic(receipt, dict(id=result["id"]))
    url = API + "/" + str(int(read(receipt)["id"]))

    def current():
        rel = github(url)
        require(
            rel["tag_name"] == tag
            and rel["target_commitish"] == target
            and rel["name"] == title
            and rel["prerelease"],
            "release identity mismatch",
        )
        return rel

    def assets():
        files = [
            a
            for page in github(url + "/assets?per_page=100", "--paginate", "--slurp")
            for a in page
        ]
        by_name = {a["name"]: a for a in files}
        require(len(files) == len(by_name), "duplicate release asset")
        return by_name

    draft = current()["draft"]
    remote = assets()
    verify_assets(paths, remote, partial=draft)
    if draft:

        def upload(name):
            require(not stop.exists(), "paused")
            subprocess.run(
                ["gh", "release", "upload", tag, str(paths[name]), "--repo", REPO],
                check=True,
                timeout=900,
            )

        with ThreadPoolExecutor(max_workers=5) as pool:
            list(pool.map(upload, sorted(paths.keys() - remote.keys())))
        verify_assets(paths, assets())
        require(
            current()["draft"] and check_stage(plan_hash) == stage,
            "release or snapshot changed",
        )
        result = github(
            "--method",
            "PATCH",
            url,
            "-F",
            "draft=false",
            "-F",
            "prerelease=true",
            "-f",
            "make_latest=false",
        )
        require(not result["draft"] and result["prerelease"], "unconfirmed publication")


def finish(args):
    stage = preflight(args.plan)
    if not stage:
        print("waiting for screening, repairs, narration and iOS audit", flush=True)
        return False
    pub = read(WORK / "published.json")
    if not args.activate:
        print("ready for final verification", stage, flush=True)
        return True
    require(pub["tag"] in (args.previous, args.tag), "release changed")
    folder = WORK / args.tag
    if pub["tag"] != args.tag:
        require(
            stage["ready"] > pub["ready"]
            and SERVICE.read_text().count(RELEASES + args.previous) == 1,
            "no progress or iOS release changed",
        )
        old = WORK / args.previous
        for name in ["ios-manifest.json", "seed-index.json", "seed-data.zip"]:
            require(
                checksum(BUNDLE / name)
                == checksum((old if name == "seed-data.zip" else old / "packs") / name),
                "edited iOS bundle",
            )
        if not folder.exists():
            pin(args.tag, stage["ready"])
        require(read(folder / "pin.json") == stage, "stale snapshot")
        proof = prove(folder)
        require(
            proof["clips"] == read(WORK / "voice-status.json")["ready"],
            "incomplete audio",
        )
        atomic(folder / "verified-slots.json", proof)
        publish(folder, args.tag, args.target, stage, args.plan)
        require(preflight(args.plan) == stage, "snapshot changed")
        activate(args.tag)
    require(
        read(WORK / "published.json")["version"] == stage["version"]
        and checksum(BUNDLE / "ios-manifest.json")
        == checksum(folder / "packs/ios-manifest.json")
        and checksum(BUNDLE / "seed-data.zip") == checksum(folder / "seed-data.zip")
        and RELEASES + args.tag in SERVICE.read_text(),
        "activation mismatch",
    )
    atomic(WORK / "FINALIZED", dict(plan=args.plan, tag=args.tag, **stage))
    print("verified and activated", args.tag, stage["ready"], flush=True)
    return True


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--plan", required=True)
    p.add_argument("--watch", action="store_true")
    p.add_argument("--activate", action="store_true")
    p.add_argument("--tag")
    p.add_argument("--previous")
    p.add_argument("--target")
    args = p.parse_args()
    if args.activate:
        require(
            TAG.fullmatch(args.tag or "")
            and TAG.fullmatch(args.previous or "")
            and args.tag != args.previous
            and re.fullmatch("[a-f0-9]{40}", args.target or ""),
            "explicit release required",
        )
    lock = open(WORK / "finish.lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    while not (OUT / "PAUSE").exists() and not (WORK / "FINALIZED").exists():
        try:
            if finish(args):
                break
        except (Hold, subprocess.SubprocessError, OSError, ValueError) as exc:
            if not args.watch:
                raise
            print("held", type(exc).__name__, str(exc)[:180], flush=True)
        if not args.watch:
            break
        time.sleep(300)
