"""Pin a verified snapshot. Only activate after checking every public file."""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from companion import WORK, atomic, read
from ios_resources import BUNDLE, checksum

BASE = "v1.9.1-ios-resources"
RELEASES = "https://github.com/wuwangzhang1216/congcong-school/releases/download/"
MIRROR = "https://d3nmsqi4n72idj.cloudfront.net/ios/"
SERVICE = BUNDLE.parent / "Services/AssetDownloader.swift"
ROUTES = SERVICE.with_name("ManifestBundle.swift")
TAG = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+-ios-resources")
INFO = ("ios-manifest.json", "seed-index.json", "CONTENT-LICENSE.md")


def pack_root(folder, spec):
    prior = spec.get("release_tag")
    if prior is None:
        return folder / "packs"
    if not TAG.fullmatch(prior):
        raise ValueError("invalid asset tag")
    return WORK / "resources" if prior == BASE else WORK / prior / "packs"


def validate(folder):
    source = folder / "source"
    audit = read(source / "verification.json")
    practice = read(folder / "practice.json")
    packs = folder / "packs"
    manifest = read(packs / "ios-manifest.json")
    if checksum(packs / "ios-manifest.json") != audit["manifest"]:
        raise ValueError("unverified manifest")
    n = audit["totals"]
    previous = read(WORK / "release-1/verification.json")["totals"]
    if any(n[k] != previous[k] for k in ("books", "lessons", "questions")) or any(
        n[k] != practice[k] for k in ("lessons", "questions")
    ):
        raise ValueError("incomplete book or lesson set")
    used = read(source / "used.json")
    if n["luna"] != len(used) or len({tuple(x[:3]) for x in used}) != len(used):
        raise ValueError("question slot mismatch")
    if read(source / "held.json") or practice["currentChoiceRuns5Plus"]:
        raise ValueError("review held items before release")
    by_id = {b["bookId"]: b for b in manifest["books"]}
    if set(by_id) != set(audit["books"]) or len(by_id) != len(manifest["books"]):
        raise ValueError("book IDs changed")
    with zipfile.ZipFile(folder / "seed-data.zip") as z:
        books = json.loads(z.read("seed-upgrade.json"))["books"]
        if set(books) != {"g1up", "g1up-2026"}:
            raise ValueError("unexpected offline seed books")
        included = {"CONTENT-LICENSE.md", "seed-upgrade.json"}
        for b, data in books.items():
            fingerprint = "\n".join(by_id[b][k]["sha256"] for k in ("data", "audio"))
            if data["fingerprint"] != fingerprint:
                raise ValueError(b)
            for name, sha in data["files"].items():
                if hashlib.sha256(z.read(name)).hexdigest() != sha:
                    raise ValueError(name)
                included.add(name)
        if sorted(included) != sorted(z.namelist()):
            raise ValueError("unexpected seed files")
    paths = {name: packs / name for name in INFO}
    previous_books = {}
    for b, row in by_id.items():
        for k, prefix in [("data", "data-"), ("audio", "audio-ios-")]:
            x = row[k]
            name = x["name"]
            if name != prefix + b + ".zip" or not re.fullmatch("[a-z0-9-]+", b):
                raise ValueError(name)
            if "release_tag" in x:
                prior = pack_root(folder, x)
                if prior == packs:
                    raise ValueError("circular release reference")
                if prior not in previous_books:
                    previous_books[prior] = {
                        row["bookId"]: row
                        for row in read(prior / "ios-manifest.json")["books"]
                    }
                previous_item = previous_books[prior][b][k]
                if (
                    "release_tag" in previous_item
                    or x != {**previous_item, "release_tag": x["release_tag"]}
                    or checksum(prior / name) != x["sha256"]
                ):
                    raise ValueError("not the verified base asset " + name)
                continue
            path = packs / name
            if (
                path.is_symlink()
                or path.stat().st_size != x["bytes"]
                or checksum(path) != x["sha256"]
            ):
                raise ValueError(name)
            paths[name] = path
    if sorted(paths) != sorted(p.name for p in packs.iterdir()):
        raise ValueError("extraneous release assets")
    return paths


def pin(tag, expected, *, updates=WORK / "updates"):
    state = read(updates / "current.json")
    if (
        not re.fullmatch(r"snapshot-[a-f0-9]{12}", state["version"])
        or state["ready"] != expected
    ):
        raise ValueError("unexpected snapshot")
    stage = updates / state["version"]
    pinned = WORK / tag
    if pinned.exists():
        raise FileExistsError(pinned)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        target = Path(tmp) / "pinned"
        (target / "source").mkdir(parents=True)
        for f in [
            "practice.json",
            "seed-data.zip",
            "source/used.json",
            "source/held.json",
            "source/verification.json",
        ]:
            os.link(stage / f, target / f)
        if (stage / "number-workshop.json").exists():
            os.link(stage / "number-workshop.json", target / "number-workshop.json")
        shutil.copytree(stage / "packs", target / "packs", copy_function=os.link)
        paths = validate(target)
        if read(target / "source/verification.json")["totals"] != state["totals"]:
            raise ValueError("stage changed during pin")
        print("verified assets", len(paths), flush=True)
        atomic(target / "pin.json", state)
        target.rename(pinned)


def publish_mirror(folder, tag):
    """Add missing immutable files only. Never replace a published object or sync the site root."""
    paths = validate(folder)
    aws = ["aws", "--region", "ap-northeast-1", "--no-cli-pager", "--output", "json"]
    result = subprocess.check_output(aws + ["cloudformation", "describe-stacks", "--stack-name", "china-textbook-web"])
    outputs = {x["OutputKey"]: x["OutputValue"] for x in json.loads(result)["Stacks"][0]["Outputs"]}
    if outputs["WebsiteUrl"].rstrip("/") + "/ios/" != MIRROR:
        raise ValueError("unexpected CloudFront origin")
    bucket = outputs["BucketName"]
    prefix = f"ios/{tag}/"
    existing = json.loads(subprocess.check_output(aws + [
        "s3api", "list-objects-v2", "--bucket", bucket, "--prefix", prefix,
    ]))
    sizes = {x["Key"][len(prefix):]: x["Size"] for x in existing.get("Contents", [])}
    if any(n not in paths or paths[n].stat().st_size != size for n, size in sizes.items()):
        raise ValueError("immutable mirror prefix conflict")

    def upload(name):
        path = paths[name]
        if path.is_symlink() or not path.is_file():
            raise ValueError(name)
        subprocess.run(aws + [
            "s3api", "put-object", "--bucket", bucket, "--key", prefix + name,
            "--body", str(path), "--if-none-match", "*", "--checksum-algorithm", "SHA256",
            "--cache-control", "public,max-age=31536000,immutable",
            "--content-type", {".json": "application/json", ".md": "text/markdown"}.get(path.suffix, "application/zip"),
        ], stdout=subprocess.DEVNULL, check=True)

    with ThreadPoolExecutor(max_workers=5) as pool:
        list(pool.map(upload, paths.keys() - sizes.keys()))


def verify_live(folder, tag, *, mirror=False):
    paths = validate(folder)
    manifest = read(paths["ios-manifest.json"])
    urls = [
        (x.get("release_tag", tag), x["name"], x["sha256"], x["bytes"])
        for b in manifest["books"]
        for x in [b["audio"], b["data"]]
    ]
    urls.extend((tag, k, checksum(paths[k]), paths[k].stat().st_size) for k in INFO)
    report = folder / ("verified-mirror" if mirror else "verified-live")
    base = MIRROR if mirror else RELEASES
    report.mkdir(exist_ok=True)

    def test(item):
        version, name, sha, size = item
        ok = report / (name + ".ok")
        if ok.exists() and ok.read_text() == version + " " + sha:
            return
        with tempfile.NamedTemporaryFile(dir=report) as fd:
            subprocess.run(
                [
                    "curl",
                    "-fsSL",
                    "--proto",
                    "=https",
                    "--retry",
                    "4",
                    "--retry-all-errors",
                    "--connect-timeout",
                    "10",
                    "--max-time",
                    "240",
                    base + version + "/" + name,
                    "-o",
                    fd.name,
                ],
                check=True,
            )
            if (
                os.fstat(fd.fileno()).st_size != size
                or hashlib.file_digest(fd, "sha256").hexdigest() != sha
            ):
                raise ValueError(name)
        ok.write_text(version + " " + sha)

    with ThreadPoolExecutor(max_workers=5) as pool:
        for i, _ in enumerate(pool.map(test, urls), 1):
            if i % 10 == 0 or i == len(urls):
                print("verified mirror" if mirror else "verified live", i, "of", len(urls), flush=True)


def activate(tag):
    folder = WORK / tag
    verify_live(folder, tag)
    status = WORK / "published.json"
    previous = read(status)["tag"] if status.exists() else BASE
    if previous == tag:
        return
    # Retain the GitHub-only workflow for releases with no mirror. A separate
    # verification receipt prevents accidentally enabling an unpublished prefix.
    mirrored = (folder / "verified-mirror").is_dir()
    if mirrored:
        verify_live(folder, tag, mirror=True)
        routes, changed = re.subn(
            r'static let mirroredTag = "' + TAG.pattern + '"',
            f'static let mirroredTag = "{tag}"', ROUTES.read_text()
        )
        if changed != 1:
            raise ValueError("could not locate the iOS mirror tag")
    else:
        print("No mirror verified for this tag. Using GitHub only.", flush=True)
    old = WORK / "resources" if previous == BASE else WORK / previous / "packs"
    if checksum(BUNDLE / "ios-manifest.json") != checksum(old / "ios-manifest.json"):
        raise ValueError("current app manifest changed")
    service = SERVICE.read_text()
    if service.count(RELEASES + previous) != 1:
        raise ValueError("current app release changed")
    with tempfile.TemporaryDirectory(dir=BUNDLE.parent) as tmp:
        tmp = Path(tmp)
        files = {
            BUNDLE / "seed-data.zip": folder / "seed-data.zip",
            **{BUNDLE / k: folder / "packs" / k for k in INFO[:2]},
        }
        if (folder / "number-workshop.json").exists():
            files[BUNDLE / "number-workshop.json"] = folder / "number-workshop.json"
        for dest, src in files.items():
            shutil.copyfile(src, tmp / dest.name)
        (tmp / SERVICE.name).write_text(
            service.replace(RELEASES + previous, RELEASES + tag)
        )
        if mirrored:
            (tmp / ROUTES.name).write_text(routes)
        for dest in [*files, SERVICE] + ([ROUTES] if mirrored else []):
            (tmp / dest.name).replace(dest)
    atomic(status, dict(tag=tag, previous=previous, **read(folder / "pin.json")))
    print("activated", tag, flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("tag")
    mode = p.add_mutually_exclusive_group(required=True)
    mode.add_argument("--pin", type=int)
    mode.add_argument("--verify-live", action="store_true")
    mode.add_argument("--publish-mirror", action="store_true", help="Upload missing Tokyo S3 assets and verify via CloudFront")
    mode.add_argument("--verify-mirror", action="store_true", help="Verify CloudFront without writing to S3")
    mode.add_argument("--activate", action="store_true")
    args = p.parse_args()
    if not TAG.fullmatch(args.tag) or args.tag == BASE:
        raise SystemExit("specify a new resource tag")
    if args.pin is not None:
        pin(args.tag, args.pin)
    elif args.activate:
        activate(args.tag)
    elif args.verify_mirror or args.publish_mirror:
        if args.publish_mirror:
            publish_mirror(WORK / args.tag, args.tag)
        verify_live(WORK / args.tag, args.tag, mirror=True)
    else:
        verify_live(WORK / args.tag, args.tag)
