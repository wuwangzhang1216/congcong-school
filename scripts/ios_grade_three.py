"""Build the two grade-three parallel editions plus exact-revision errata.

Run at the repository root with the Issue 78 staging tree. No remote writes.
The original 95 release objects remain immutable and independently verifiable.
"""
import argparse
import collections
import json
import runpy
import re
import shutil
import zipfile
from pathlib import Path

from ios_resources import ROOT, BUNDLE, LICENSE, archive, seed, sha, checksum

BASE = ROOT / "dist/ios-sync/v1.9.5-ios-resources"
SOURCE = ROOT / "dist/issue78/ios/combined"
IDS = ("g3up-beishida-2026", "english-g3up-hujiao-2026")
AUDIO = re.compile(r"/audio/([a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+)\.(?:mp3|opus|m4a)")
def read(p):
    return json.loads(p.read_bytes())

def dump(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode()

def write(p, obj):
    p.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")

def references(doc):
    return {"audio/" + path + ".m4a" for path in AUDIO.findall(dump(doc).decode())}

def checked(fn, spec):
    if fn.stat().st_size != spec["bytes"] or checksum(fn) != spec["sha256"]:
        raise ValueError(f"Unverified archive: {fn}")
    return zipfile.ZipFile(fn)

def apply(doc, edits, clips):
    for row in edits:
        target = doc
        for k in row["path"][:-1]:
            target = target[k]
        k = row["path"][-1]
        prior = target[k]
        if "old" in row and row["old"] not in [None, prior] and prior != row["value"]:
            raise ValueError(("wrong audio slot", row["file"], row["path"], prior, row["old"]))
        target[k] = row["value"]
        media = next(iter(references(row["value"])))
        clips.add(media)
    return doc

def make(work, activate):
    out = work / "pack"
    packs = out / "packs"
    packs.mkdir(parents=True, exist_ok=True)
    original = read(BASE / "packs/ios-manifest.json")
    manifest = read(SOURCE / "ios-manifest.json")
    index = read(SOURCE / "seed-index.json")
    base = {row["bookId"]: row for row in original["books"]}
    entries = {row["bookId"]: row for row in manifest["books"]}
    assert len(base) == 95 and set(entries) == set(base) | set(IDS)
    assert len(index["books"]) == len(entries) == len(manifest["books"]) == 97
    assert {x["id"] for x in index["books"]} == set(entries)
    for b in index["books"]:
        if b["id"] not in IDS:
            continue
        b["fullName"] = b["publisherLabel"] + b["subjectName"] + " · 三年级上册"
        b["textbookName"] = "三年级上册"
        b["editionLabel"] = b["publisherLabel"]
        b["sourceEdition"] = ("北京师范大学出版社" if b["id"] == IDS[0] else "上海教育出版社")
    for key in base:
        for k in ["audio", "data"]:
            a = entries[key][k]
            s = base[key][k]
            assert all(a[n] == s[n] for n in s)
            assert a["release_tag"] == s.get("release_tag", "v1.9.5-ios-resources")
    content = work / "content/data"
    voice = work / "voice"
    updated = collections.defaultdict(list)
    for p in [voice / "patches.json", voice / "legacy.json"]:
        if not p.exists():
            if activate:
                raise FileNotFoundError(p)
            continue
        for row in read(p):
            assert row["file"].startswith("books/" + row["book"] + "/")
            updated[row["file"]].append(row)
    for p in content.rglob("*.json"):
        updated[p.relative_to(content).as_posix()]
    assert all(path.split("/")[1] in entries for path in updated)
    if activate:
        planned = read(voice / "legacy-plan.json")
        keys = {(r["file"], tuple(r["path"])) for r in read(voice / "legacy.json")}
        missing = [(r["file"], r["path"]) for r in planned if (r["file"], tuple(r["path"])) not in keys]
        if missing:
            raise ValueError(f"Unfinished corrections: {len(missing)}")
    # A speech key represents a script and voice, not the encoder output.
    # Reuse earlier encodes byte-for-byte, including between parallel books.
    requested = {ref for rows in updated.values() for row in rows for ref in references(row["value"])}
    known = {}
    for book, entry in list(base.items()) + [(b, entries[b]) for b in IDS]:
        source = SOURCE if book in IDS else BASE / "packs"
        with zipfile.ZipFile(source / entry["audio"]["name"]) as audio:
            for name in requested.intersection(audio.namelist()):
                if name not in known:
                    known[name] = audio.read(name)
    print("Reused encodes:", len(known), flush=True)

    def recording(path):
        return known[path] if path in known else (voice / path).read_bytes()

    stats = {}
    corrections = {}
    extra_audio = set()
    for book in sorted(base):
        paths = [p for p in updated if p.startswith("books/" + book + "/")]
        if not paths:
            continue
        with checked(BASE / "packs" / base[book]["data"]["name"], base[book]["data"]) as z:
            for path in paths:
                raw = z.read(path)
                doc = read(content / path) if (content / path).exists() else json.loads(raw)
                apply(doc, updated[path], extra_audio)
                if doc == json.loads(raw):
                    continue
                assert references(doc) - references(json.loads(raw)) <= extra_audio, path
                corrections["data/" + sha(raw) + ".json"] = dump(doc)
    def correction_files():
        yield LICENSE.name, LICENSE.read_bytes()
        yield from sorted(corrections.items())
        for media in sorted(extra_audio):
            if media[6] < "8":
                yield media, recording(media)
    extra = archive(out / "edition-corrections.zip", correction_files())
    voices = archive(out / "edition-voices.zip",
                     ((name, recording(name)) for name in sorted(extra_audio) if name[6] >= "8"))
    extra.update(files=len(corrections), audio=len(extra_audio), voices=voices)
    for book in IDS:
        entry = entries[book]
        package = {}
        tracks = set()
        new_media = set()
        records = collections.Counter()
        lessons = set()
        covered = set()
        with zipfile.ZipFile(SOURCE / entry["data"]["name"]) as z:
            for name in sorted(z.namelist()):
                if not name.endswith(".json"):
                    package[name] = z.read(name)
                    continue
                doc = read(content / name) if (content / name).exists() else json.loads(z.read(name))
                apply(doc, updated[name], new_media)
                if "/lessons/" in name:
                    records["lessons"] += 1
                    assert len(doc["questions"]) == 6
                    records["questions"] += len(doc["questions"])
                    if not doc["id"].endswith("-exam"):
                        lessons.add(doc["id"])
                for story in doc.get("stories", []):
                    records["stories"] += 1
                    covered.add(story["lessonId"])
                    assert len(story["questions"]) == 8
                    for q in story["questions"]:
                        assert q["evidence_sentence_indices"] and all(1 <= j <= len(story["sentences"]) for j in q["evidence_sentence_indices"])
                        assert q["audio"]["question"] and q["audio"]["explanation"]
                        assert all(q["audio"].get("options", []))
                    assert all(s["audio"] for s in story["sentences"])
                    records["story_questions"] += len(story["questions"])
                    image = "story-images/" + book + "/" + story["id"] + ".jpg"
                    f = work / "art" / image
                    if activate or f.exists():
                        package[image] = f.read_bytes()
                        story["image"] = "/" + image
                        records["covers"] += 1
                tracks |= references(doc)
                package[name] = dump(doc)
        assert lessons <= covered, lessons - covered
        assert new_media <= tracks
        with zipfile.ZipFile(SOURCE / entry["audio"]["name"]) as old:
            def recordings():
                yield LICENSE.name, LICENSE.read_bytes()
                for path in sorted(tracks):
                    yield path, recording(path) if path in new_media else old.read(path)
            entry["audio"] = archive(packs / entry["audio"]["name"], recordings())
        entry["data"] = archive(packs / entry["data"]["name"], sorted(package.items()))
        entry["audioRefCount"] = len(tracks)
        records["audio"] = len(tracks)
        stats[book] = dict(records)
    combined = sum((collections.Counter(r) for r in stats.values()), collections.Counter())
    assert (combined["questions"], combined["story_questions"], combined["lessons"], combined["stories"]) == (504, 640, 84, 80)
    write(packs / "seed-index.json", index)
    write(packs / "ios-manifest.json", manifest)
    shutil.copyfile(LICENSE, packs / LICENSE.name)
    seed_file = out / "grade-three.zip"
    # Never fold an intermediate local build into the permanent upgrade history.
    fresh = out / "new-grade-three.zip"
    fresh.unlink(missing_ok=True)
    if (BUNDLE / "grade-three.zip").exists() and activate:
        shutil.copyfile(BUNDLE / "grade-three.zip", fresh)
    seed(packs, BASE, fresh, list(IDS))
    fresh.replace(seed_file)
    receipt = dict(manifest=checksum(packs / "ios-manifest.json"), index=checksum(packs / "seed-index.json"),
                   catalogBooks=97, baseManifest=checksum(BASE / "packs/ios-manifest.json"), additions=stats,
                   totals=dict(combined), bundled=checksum(seed_file), corrections=extra)
    for name in ["ios-manifest.json", "seed-index.json"]:
        shutil.copyfile(packs / name, out / name)
    if activate:
        checks = runpy.run_path(str(ROOT / "scripts/checks/ios-distribution.py"))
        checks["verify_parallel_editions"](out)
    write(packs / "verification.json", receipt)
    print(json.dumps(receipt, indent=2))
    if activate:
        for f in [packs / "seed-index.json", packs / "ios-manifest.json", seed_file, out / "edition-corrections.zip", out / "edition-voices.zip"]:
            if f.stat().st_size >= 100 * 1024 * 1024:
                raise ValueError("Split the resource before check-in: " + f.name)
            tmp = BUNDLE / (f.name + ".tmp")
            shutil.copyfile(f, tmp)
            tmp.replace(BUNDLE / f.name)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, default=ROOT / "dist/issue78-fix")
    parser.add_argument("--activate", action="store_true")
    args = parser.parse_args()
    make(args.workspace, args.activate)
