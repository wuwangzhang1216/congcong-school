"""Move orphaned generated speech out of the public tree, keeping a rollback copy."""

import argparse, os, re
from collections import Counter
from companion import ROOT, WORK, atomic
from ios_resources import PUBLIC

REF = re.compile(r"/audio/([a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+)\.(mp3|opus|m4a)\b")
GENERATED = re.compile(
    r"([0-9a-f]{40}|[0-9a-f]{64})(?:\.edge-[a-f0-9]{12})?\.(opus|mp3)"
)


def catalog():
    refs = set()
    docs = []
    for directory in (
        PUBLIC / "data",
        ROOT / "data/local-supplements",
        ROOT / "data/stories",
        ROOT / "data/passages",
        ROOT / "apps/mobile/ChinaTextbookStudy/Resources",
    ):
        docs.extend(directory.rglob("*.json"))
    docs.extend(
        f
        for f in (ROOT / "apps/web/src").rglob("*")
        if f.suffix in [".ts", ".tsx", ".js"]
    )
    for f in docs:
        for stem, ext in REF.findall(f.read_text().replace("\\/", "/")):
            refs.add((stem, ext))
    if len(refs) < 100000 or not any(
        stem.startswith("supplement/") for stem, ext in refs
    ):
        raise ValueError("incomplete audio inventory")
    return refs


def clean(label, apply=False):
    folder = WORK / "retired" / label
    if not re.fullmatch("[a-z0-9][a-z0-9.-]+", label) or folder.exists():
        raise ValueError(label)
    refs = catalog()
    protected = {k for k, ext in refs}
    seen = set()
    inactive = []
    for d in sorted((PUBLIC / "audio").iterdir()):
        if d.is_symlink() or not d.is_dir():
            continue
        with os.scandir(d) as directory:
            for f in directory:
                if not f.is_file(follow_symlinks=False):
                    continue
                key, _, ext = f.name.rpartition(".")
                if ext not in ("mp3", "opus"):
                    continue
                stem = d.name + "/" + key
                seen.add((stem, ext))
                if (
                    stem not in protected
                    and GENERATED.fullmatch(f.name)
                    and re.fullmatch("[a-f0-9]{2}", d.name)
                    and key.startswith(d.name)
                ):
                    inactive.append(stem + "." + ext)
    missing = [r for r in refs - seen if r[1] != "m4a"]
    if missing:
        raise ValueError(("unresolved references", len(missing), missing[:4]))
    report = dict(
        refs=len(refs),
        protected=len(protected),
        audio=len(seen),
        stale=len(inactive),
        formats=dict(Counter(k.split(".")[-1] for k in inactive)),
    )
    print(report, flush=True)
    if not apply or not inactive:
        return
    folder.mkdir(parents=True)
    atomic(folder / "files.json", sorted(inactive))
    if catalog() != refs:
        raise ValueError("source changed during cleanup")
    for i, rel in enumerate(inactive):
        src = PUBLIC / "audio" / rel
        dest = folder / "audio" / rel
        if src.is_symlink() or dest.exists():
            raise ValueError(rel)
        dest.parent.mkdir(parents=True, exist_ok=True)
        src.rename(dest)
        if (i + 1) % 25000 == 0:
            print("archived", i + 1, flush=True)
    atomic(folder / "done.json", report)
    print("archived", len(inactive), flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("label")
    p.add_argument("--apply", action="store_true")
    args = p.parse_args()
    clean(args.label, args.apply)
