"""Wait for committed calls, fix rejected slots only, then stage a local iOS build."""

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from statistics import median
from pathlib import Path
from reading_extra import quarantine
from reading_run import RUN, KIND, STOP, connect, lock, plan, require
from plan import ROOT, HERE
from reading_stage import stage, TARGET
from companion import WORK, atomic
from ios_resources import checksum


def wait():
    if any(p.exists() for p in [STOP, RUN / "STOP", RUN / "STOP-EDGE"]):
        raise SystemExit("paused")
    time.sleep(12)


def quality(db, jobs):
    groups = {}
    kinds = Counter()
    books = Counter()
    for slot, data in db.execute("select slot,data from readings"):
        j = jobs[slot]
        row = json.loads(data)
        ref = j["ref"]
        groups.setdefault((ref["subject"], ref["grade"]), []).append(
            row["readingLength"]
        )
        kinds.update(q["type"] for q in row["questions"])
        books[j["book"]] += 1
    grade_summary = {}
    for (subject, grade), lengths in sorted(groups.items()):
        rec = grade_summary.setdefault(subject, {})
        rec[str(grade)] = dict(
            n=len(lengths),
            median=median(lengths),
            shortest=min(lengths),
            longest=max(lengths),
        )
    result = dict(grades=grade_summary, questions=kinds, books=books)
    atomic(RUN / "coverage.json", result)
    for s, grades in grade_summary.items():
        sizes = [x["median"] for x in grades.values()]
        require(
            all(a < b for a, b in zip(sizes, sizes[1:])), "check grade progression " + s
        )
    return result


def qa(stage_dir, devices):
    with tempfile.TemporaryDirectory(dir=RUN) as tmp:
        base = Path(tmp)
        spec = Path("packages/core/spec/golden-vectors.json")
        (base / spec).parent.mkdir(parents=True)
        shutil.copyfile(ROOT / spec, base / spec)
        mobile = base / "apps/mobile"
        mobile.mkdir(parents=True)
        for folder in (ROOT / "apps/mobile").glob("ChinaTextbookStudy*"):
            if folder.is_dir():
                shutil.copytree(
                    folder,
                    mobile / folder.name,
                    ignore=shutil.ignore_patterns("xcuserdata", ".DS_Store"),
                )
        files = [
            stage_dir / "number-workshop.json",
            stage_dir / "seed-data.zip",
            stage_dir / "packs/ios-manifest.json",
            stage_dir / "packs/seed-index.json",
        ]
        for f in files:
            shutil.copyfile(f, mobile / "ChinaTextbookStudy/Resources" / f.name)
        dd = base / "Derived"
        cmd = [
            "xcodebuild",
            "test",
            "-project",
            "ChinaTextbookStudy.xcodeproj",
            "-scheme",
            "ChinaTextbookStudy",
            "-derivedDataPath",
            str(dd),
            "-jobs",
            "5",
            "-parallel-testing-enabled",
            "NO",
            "-only-testing:ChinaTextbookStudyTests",
            "CODE_SIGNING_ALLOWED=NO",
        ]
        for device in devices:
            cmd.extend(["-destination", "platform=iOS Simulator,id=" + device])
        with (RUN / "qa-bundle.log").open("w") as f:
            subprocess.run(
                cmd, cwd=mobile, stdout=f, stderr=subprocess.STDOUT, check=True
            )
        app = dd / "Build/Products/Debug-iphonesimulator/ChinaTextbookStudy.app"
        for f in files:
            require(checksum(f) == checksum(app / f.name), "bundle mismatch " + f.name)
        results = next((dd / "Logs/Test").glob("*.xcresult"))
        summary = json.loads(
            subprocess.check_output(
                [
                    "xcrun",
                    "xcresulttool",
                    "get",
                    "test-results",
                    "summary",
                    "--path",
                    results,
                ]
            )
        )
        atomic(RUN / "qa-bundle.json", summary)
        require(summary["passedTests"] > 0 and not summary["failedTests"], "iOS tests")


def main(devices):
    _guard = lock("reading-finish")
    db = connect()
    jobs = {j["slot"]: j for j in plan()}
    if not (RUN / "STAGED").exists():
        while True:
            states = dict(
                db.execute(
                    "select state,count(*) from calls where kind=? group by state",
                    (KIND,),
                )
            )
            if states.get("held"):
                quarantine(db, jobs)
            if states.get("queued") and not states.get("sent") and states.get("held"):
                wait()
                try:
                    guard = lock("standard")
                except BlockingIOError:
                    continue
                del guard
                if db.execute(
                    "select count(*) from calls where kind=? and state='queued' and instr(job,'#')=0",
                    (KIND,),
                ).fetchone()[0]:
                    subprocess.run(
                        [sys.executable, HERE / "reading_run.py", "all"], check=True
                    )
                else:
                    subprocess.run(
                        [sys.executable, HERE / "reading_run.py", "repair"], check=True
                    )
                continue
            if (
                states.get("queued")
                or states.get("sent")
                or sum(states.values()) < len(jobs)
            ):
                wait()
                continue
            processed = db.execute(
                "select (select count(*) from readings)+(select count(*) from reading_bad)"
            ).fetchone()[0]
            if processed < sum(states.values()):
                wait()
                continue
            n = db.execute("select count(*) from readings").fetchone()[0]
            if n == len(jobs):
                break
            print("repair pending", len(jobs) - n, flush=True)
            wait()
            subprocess.run(
                [sys.executable, HERE / "reading_run.py", "repair"], check=True
            )
            total = db.execute(
                "select count(*) from calls where kind=?", (KIND,)
            ).fetchone()[0]
            require(total > processed, "no eligible repair, inspect reading_bad")
        quality(db, jobs)
        stage(preview=True)
        print("all text ready", flush=True)
        while not (RUN / "VOICED").exists():
            wait()
        stage()
    if devices:
        qa(WORK / TARGET, devices)
    print("verified local candidate", TARGET, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--devices", nargs="+")
    main(parser.parse_args().devices)
