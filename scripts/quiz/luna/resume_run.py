"""Keep one already-submitted local run alive across macOS logins. No API calls."""

import argparse
import json
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from hashlib import sha256

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = ROOT / "dist/luna-high"
WORK = ROOT / "dist/ios-sync"
LAUNCH = "/bin/launchctl"


def read(path):
    return json.loads(path.read_bytes())


def check(plan_hash):
    if (OUT / "PAUSE").exists() or (WORK / "FINALIZED").exists():
        return False
    plan = OUT / "plan.json"
    if sha256(plan.read_bytes()).hexdigest() != plan_hash:
        raise SystemExit("Pinned Luna plan changed")
    with sqlite3.connect(f"file:{ROOT}/.git/luna-usage.sqlite?mode=ro", uri=True) as db:
        ids = dict(db.execute("SELECT hash,id FROM jobs"))
    if not all(ids.get(x["sha256"]) for x in read(plan)["batches"]):
        raise SystemExit("Original receipts missing")
    return True


def ensure(label, log, script, *args):
    name = "local.congcong." + label
    current = subprocess.check_output([LAUNCH, "list"], text=True).splitlines()
    for line in current:
        parts = line.split()
        if len(parts) != 3 or parts[2] != name:
            continue
        if parts[0] != "-":
            return
        subprocess.run([LAUNCH, "remove", name], check=True)
    print("starting", name, flush=True)
    subprocess.run(
        [
            LAUNCH,
            "submit",
            "-l",
            name,
            "-o",
            str(log) + ".log",
            "-e",
            str(log) + ".err",
            "--",
            "/usr/bin/env",
            "PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            sys.executable,
            "-u",
            str(HERE / script),
            *args,
        ],
        check=True,
    )


def tick(args):
    p = read(OUT / "progress.json")
    pilot = read(OUT / "plan.json")["batches"][0]["sha256"][:12]
    if p["active"] or p["verifying"] or p["pending"]:
        ensure(
            "luna." + pilot,
            OUT / "queue-expiry",
            "queue_run.py",
            "--reviewed",
            pilot,
            "--parallel",
            "32",
        )
    ensure("repair.v2.1226", WORK / "repair-expiry", "retry_screened.py", "--start")
    ensure(
        "narration.v5.1226",
        WORK / "narration-expiry",
        "companion.py",
        "--workers",
        "16",
        "--rps",
        "10",
    )
    ensure(
        "bundle.v2.1226",
        WORK / "bundle-expiry",
        "sync_ios.py",
        "--base",
        str(WORK / "resources"),
        "--tag",
        "v1.9.1-ios-resources",
        "--watch",
    )
    ensure(
        "finish." + pilot,
        WORK / "finish-expiry",
        "finish_ios.py",
        "--plan",
        args.plan,
        "--previous",
        args.previous,
        "--tag",
        args.tag,
        "--target",
        args.target,
        "--watch",
        "--activate",
    )


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    for name in ["plan", "target", "previous", "tag"]:
        p.add_argument("--" + name, required=True)
    p.add_argument("--once", action="store_true")
    args = p.parse_args()
    while check(args.plan):
        try:
            tick(args)
        except (subprocess.SubprocessError, OSError, json.JSONDecodeError) as e:
            print("retry supervisor check", type(e).__name__, flush=True)
        if args.once:
            break
        time.sleep(240)
