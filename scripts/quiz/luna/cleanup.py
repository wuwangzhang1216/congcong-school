"""Retire only replaced local recordings from verified corrections. Never touch API receipts."""

import json, re, shutil, hashlib, sys
from plan import ROOT, read

WORK = ROOT / "dist/ios-sync"
PUBLIC = ROOT / "apps/web/public"


def audio(path):
    return {
        s.split("?")[0].lstrip("/")
        for token in re.findall(
            r'"/audio/[\w.-]+/[\w.-]+\.(?:mp3|opus)"',
            path.read_text().replace("\\/", "/"),
        )
        for s in [token.strip('"')]
    }


def retire(apply=False):
    verified = read(WORK / "release-1/verification.json")
    seed = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
    if (
        hashlib.sha256((seed / "ios-manifest.json").read_bytes()).hexdigest()
        != verified["manifest"]
    ):
        raise ValueError("inactive release")
    previous = set()
    for path in (WORK / "baseline/data/books").rglob("*.json"):
        previous.update(audio(path))
    for base in (
        PUBLIC / "data",
        WORK / "release-1/data",
        seed,
        ROOT / "data/local-supplements",
    ):
        for path in base.rglob("*.json"):
            previous.difference_update(audio(path))
    archived = []
    for item in sorted(previous):
        origin = PUBLIC / item
        dest = WORK / "retired" / item
        if not origin.is_file() or origin.is_symlink():
            continue
        if dest.exists() or not origin.resolve().is_relative_to(PUBLIC / "audio"):
            raise ValueError(item)
        if apply:
            dest.parent.mkdir(parents=True, exist_ok=True)
            origin.replace(dest)
        archived.append(item)
    if archived and apply:
        (WORK / "retired.json").write_text(json.dumps(archived, indent=2))
    print("archived" if apply else "would retire", len(archived))
    for name in ["testpack", "preview"]:
        path = WORK / name
        if not path.is_dir() or path.is_symlink():
            continue
        if name == "testpack" and not (path / "ios-manifest.json").is_file():
            raise ValueError(path)
        if name == "preview" and not (path / "verification.json").is_file():
            raise ValueError(path)
        print("preview cache", name)
        if apply:
            shutil.rmtree(path)


if __name__ == "__main__":
    retire("--apply" in sys.argv)
