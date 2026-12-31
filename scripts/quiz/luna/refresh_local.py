"""Refresh generated local lessons from the verified, published iOS resource set."""

import argparse
import re
import tempfile
import shutil
import zipfile
import json
from pathlib import Path
from companion import WORK, VOICE, MEDIA, read, atomic
from release_ios import validate, TAG, pack_root
from ios_resources import PUBLIC, checksum, sha, strings
from retire_audio import clean

EDGE = re.compile(r"audio/([0-9a-f]{2})/([0-9a-f]{64})\.edge-([a-f0-9]{12})\.mp3")


def local_state():
    data = PUBLIC / "data"
    return {f.relative_to(data).as_posix(): checksum(f) for f in data.rglob("*.json")}


def update(tag, previous, apply):
    pub = read(WORK / "published.json")
    if not TAG.fullmatch(tag) or pub["tag"] != tag:
        raise ValueError("inactive resource version")
    pinned = WORK / tag
    if read(pinned / "source/verification.json")["manifest"] != checksum(
        pinned / "packs/ios-manifest.json"
    ):
        raise ValueError("unverified manifest")
    validate(pinned)
    data = PUBLIC / "data"
    used = read(pinned / "source/used.json")
    keys = {tuple(row[:4]) for row in used}
    changes = {}
    clips = {}
    found = set()
    books = read(pinned / "packs/ios-manifest.json")["books"]
    for b in books:
        book = b["bookId"]
        d = b["data"]
        f = pack_root(pinned, d) / d["name"]
        if checksum(f) != d["sha256"]:
            raise ValueError(f)
        with zipfile.ZipFile(f) as z:
            for name in z.namelist():
                if not name.startswith(
                    "books/" + book + "/lessons/"
                ) or not name.endswith(".json"):
                    continue
                if ".." in name or Path(name).is_absolute():
                    raise ValueError(name)
                raw = z.read(name)
                new = json.loads(raw)
                path = data / name
                old = read(path)
                if (
                    len(old["questions"]) != len(new["questions"])
                    or old["id"] != new["id"]
                ):
                    raise ValueError(name)
                for i, (before, after) in enumerate(
                    zip(old["questions"], new["questions"]), 1
                ):
                    k = (book, new["id"], i, after["id"])
                    if before["id"] != after["id"] or (
                        k not in keys and before != after
                    ):
                        raise ValueError(k)
                    if k not in keys:
                        continue
                    found.add(k)
                    for url in strings(after["audio"]):
                        if not url.startswith("/audio/"):
                            raise ValueError(k)
                        rel = url[1:]
                        if rel in clips:
                            continue
                        match = EDGE.fullmatch(rel)
                        if not match:
                            raise ValueError(rel)
                        sub, key, expected = match.groups()
                        src = next(
                            (
                                root / sub / (key + ".mp3")
                                for root in [VOICE, MEDIA]
                                if (root / sub / (key + ".mp3")).is_file()
                                and checksum(root / sub / (key + ".mp3"))[:12]
                                == expected
                            ),
                            None,
                        )
                        if not src:
                            raise ValueError(rel)
                        clips[rel] = src
                if sha(raw) != checksum(path):
                    changes[name] = raw
    if keys != found:
        raise ValueError("not all released slots were present")
    report = dict(tag=tag, slots=len(found), lessons=len(changes), clips=len(clips))
    print(report, flush=True)
    if not apply:
        return
    baseline = read(previous)
    if baseline != local_state():
        raise ValueError("concurrent edits to generated data")
    backup = WORK / "retired" / tag / "data"
    backup.mkdir(parents=True)
    for name in changes:
        path = backup / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(data / name, path)
    # Publish media first. Each replaced lesson can immediately play all its clips.
    with tempfile.TemporaryDirectory(dir=WORK) as td:
        tmp = Path(td) / "next"
        for rel, src in clips.items():
            dest = PUBLIC / rel
            if dest.exists():
                if checksum(dest) != checksum(src):
                    raise ValueError(dest)
                continue
            dest.parent.mkdir(exist_ok=True)
            shutil.copyfile(src, tmp)
            if checksum(tmp) != checksum(src):
                raise ValueError(rel)
            tmp.replace(dest)
        for name, raw in changes.items():
            if checksum(data / name) != baseline[name]:
                raise ValueError("concurrent edit to " + name)
            tmp.write_bytes(raw)
            tmp.replace(data / name)
    if local_state() != {**baseline, **{k: sha(v) for k, v in changes.items()}}:
        raise ValueError("lesson drift")
    atomic(pinned / "local.json", report)
    clean("after-" + tag, apply=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("tag")
    p.add_argument("previous", type=Path)
    p.add_argument("--apply", action="store_true")
    a = p.parse_args()
    update(a.tag, a.previous, a.apply)
