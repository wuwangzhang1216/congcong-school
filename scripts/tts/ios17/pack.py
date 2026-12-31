"""Build a closed iOS catalog. A partial catalog is allowed only in the throwaway device harness."""

import argparse
import json
import sqlite3
import tempfile
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path

from plan import RATE, ROOT, VOICES, WORK, key, normalize, rows

BLOCK = 88 * 1024**2
DEST = ROOT / "apps/mobile/ChinaTextbookStudy/Resources/SchoolVoices"


def media(k):
    return WORK / "live" / k[:2] / (k + ".m4a")


def relative(ref):
    return str(
        Path(ref.split("?", 1)[0].lstrip("/").removeprefix("audio/")).with_suffix(
            ".m4a"
        )
    )


def signature(data):
    return sha256(data).hexdigest()


def document(r):
    return r["file"], tuple(r["idx"])


def inventory():
    changes = {
        document(r): r
        for name in ("existing", "extra")
        for r in rows(WORK / (name + ".plan"))
    }
    for name in ("fixes", "entities", "mixed"):
        f = WORK / (name + ".plan")
        if f.exists():
            for r in rows(f):
                changes[document(r)] = r
    return changes


def retirements(changes):
    """A mixed-use path cannot be reclaimed, even if most uses were replaced."""
    by_path = defaultdict(set)
    for r in changes.values():
        by_path[relative(r["ref"])].add(r["id"])
    for _, _, _, file, idx, _, _, ref in rows(WORK / "audit/fields.jsonl"):
        if (file, tuple(idx)) not in changes:
            by_path.pop(relative(ref), None)
    for r in json.loads((WORK / "audit/workshop.json").read_bytes()):
        by_path.pop(relative(r["ref"]), None)
    hashes = defaultdict(set)
    with open(WORK / "audit/bytes.tsv") as f:
        for line in f:
            name, digest = line.strip().split("\t")
            name = name.removeprefix("audio/")
            if name in by_path:
                hashes[name].add(digest)
    for name, clips in sorted(by_path.items()):
        if len(clips) == 1 and len(hashes[name]) == 1:
            yield name, next(iter(clips)), next(iter(hashes[name]))


def compile_db(folder, partial=False):
    db = sqlite3.connect(folder / "catalog.sqlite")
    db.executescript("""
        PRAGMA journal_mode=OFF;
        PRAGMA synchronous=OFF;
        CREATE TABLE clips(id TEXT PRIMARY KEY, part INTEGER, start INTEGER, size INTEGER, sha TEXT) WITHOUT ROWID;
        CREATE TABLE prompts(label TEXT PRIMARY KEY, clip TEXT) WITHOUT ROWID;
        CREATE TABLE revisions(id TEXT PRIMARY KEY, changes BLOB) WITHOUT ROWID;
        CREATE TABLE retired(path TEXT PRIMARY KEY, clip TEXT, sha TEXT) WITHOUT ROWID;
    """)
    uses = inventory()
    labels, records, revisions = {}, {}, {}
    by_file = defaultdict(list)
    missing = set()

    def collect(r):
        assert r["id"] == key(r["lang"], r["spoken"]), r
        if not media(r["id"]).is_file():
            missing.add(r["id"])
            return False
        records[r["id"]] = r["lang"]
        return True

    for r in rows(WORK / "generated.plan"):
        if collect(r):
            label = r["lang"] + "|" + normalize(r["text"])
            assert labels.setdefault(label, r["id"]) == r["id"], r
    for r in uses.values():
        if collect(r):
            by_file[r["file"]].append(r)
    if missing and not partial:
        (WORK / "missing.json").write_text(json.dumps(sorted(missing)))
        raise ValueError(f"{len(missing)} missing clips")
    for name, items in sorted(by_file.items()):
        raw = (WORK / "input" / name).read_bytes()
        obj = json.loads(raw)
        patch = []
        for r in items:
            cur = obj
            assert "audio" in r["idx"]
            for field in r["idx"]:
                cur = cur[field]
            assert cur == r["ref"], r
            patch.append(
                dict(path=list(map(str, r["idx"])), original=cur, clip=r["id"])
            )
        payload = json.dumps(patch, separators=(",", ":"), sort_keys=True).encode()
        assert revisions.setdefault(signature(raw), payload) == payload
    if not partial:
        db.executemany("INSERT INTO retired VALUES (?,?,?)", retirements(uses))
    db.executemany("INSERT INTO prompts VALUES (?,?)", sorted(labels.items()))
    db.executemany("INSERT INTO revisions VALUES (?,?)", sorted(revisions.items()))
    part = -1
    out = None
    try:
        for k in sorted(records):
            raw = media(k).read_bytes()
            if not (970 < len(raw) <= 8388608 and raw[4:8] == b"ftyp"):
                raise ValueError(k)
            if not out or out.tell() + len(raw) > BLOCK:
                if out:
                    out.close()
                part += 1
                out = (folder / f"voice-{part}.csta").open("wb")
            db.execute(
                "INSERT INTO clips VALUES (?,?,?,?,?)",
                (k, part, out.tell(), len(raw), signature(raw)),
            )
            out.write(raw)
    finally:
        if out:
            out.close()
    db.commit()
    assert db.execute("PRAGMA integrity_check").fetchall() == [("ok",)]
    stats = dict(
        voices=VOICES,
        rate=RATE,
        clips=len(records),
        uniqueByLanguage=Counter(records.values()),
        prompts=len(labels),
        replacements=sum(map(len, by_file.values())),
        documents=len(revisions),
        parts=part + 1,
        retired=db.execute("SELECT count(*) FROM retired").fetchone()[0],
        incomplete=len(missing),
        partial=partial,
    )
    db.close()
    stats["artifacts"] = {
        p.name: signature(p.read_bytes()) for p in sorted(folder.iterdir())
    }
    stats["bytes"] = sum(p.stat().st_size for p in folder.iterdir())
    return stats


def build(partial):
    dest = WORK / "preview" if partial else DEST
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        staged = Path(tmp)
        stats = compile_db(staged, partial)
        if not partial:
            # Do not ship a preview, an outdated plan or a partial curriculum.
            audit = json.loads((WORK / "audit/coverage.json").read_bytes())
            generated = json.loads((WORK / "generated-stats.json").read_bytes())
            assert audit["books"] == generated["books"] == 97
            assert (
                audit["plansChecked"]
                == stats["replacements"]
                == audit["proof"]["scheduled"]
            )
            assert generated["distinct"] == stats["prompts"]
            assert stats["incomplete"] == 0
            stats["books"] = audit["books"]
            stats["fields"] = audit["fields"]
            (staged / "manifest.json").write_text(json.dumps(stats, indent=2))
        dest.mkdir(exist_ok=True)
        for f in sorted(staged.iterdir(), key=lambda x: x.name == "catalog.sqlite"):
            f.replace(dest / f.name)
        for old in dest.glob("voice-*.csta"):
            if old.name not in stats["artifacts"]:
                old.unlink()
        (WORK / ("preview.json" if partial else "catalog.json")).write_text(
            json.dumps(stats, indent=2)
        )
        print({k: v for k, v in stats.items() if k != "artifacts"}, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", action="store_true")
    build(parser.parse_args().preview)
