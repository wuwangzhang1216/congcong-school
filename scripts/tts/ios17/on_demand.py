"""Build immutable per-book data patches over the existing verified AAC downloads.

Run extract.sh first. No download or publication is performed by this command.
"""
import hashlib
import json
import re
import shutil
import sqlite3
import unicodedata
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[3]
RES = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
OUT = ROOT / "dist/ondemand/assets"
BASE = ROOT / "dist/ios-audio17"
TAG = "v1.9.7-ios-resources"
LICENSE = ROOT / "CONTENT-LICENSE.md"
SOURCES = {
    "v1.9.5-ios-resources": ROOT / "dist/ios-sync/v1.9.5-ios-resources/packs",
    "v1.9.6-ios-resources": ROOT / "dist/release196/assets",
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encode(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode()


def references(data):
    paths = re.findall(rb"/?audio/([a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+)\.(?:mp3|opus|m4a)", data.replace(b"\\/", b"/"))
    return {"audio/" + name.decode() + ".m4a" for name in paths}


def source(entry):
    path = SOURCES[entry.get("release_tag", "v1.9.6-ios-resources")] / entry["name"]
    if path.stat().st_size != entry["bytes"] or digest(path.read_bytes()) != entry["sha256"]:
        raise ValueError(f"Invalid source {path}")
    return ZipFile(path)


class Voices:
    def __init__(self):
        self.clips, self.prompts, self.edits = {}, {}, {}
        self.by_book = defaultdict(dict)
        self.starter = {}
        for name in ("SchoolVoices", "VoiceCorrections"):
            root = RES / name
            db = sqlite3.connect((root / "catalog.sqlite").as_uri() + "?mode=ro", uri=True)
            for key, part, start, length, sha in db.execute("SELECT * FROM clips"):
                self.clips[key] = root / f"voice-{part}.csta", start, length, sha
            self.prompts.update(db.execute("SELECT * FROM prompts"))
            self.edits.update(db.execute("SELECT * FROM revisions"))
            db.close()
        for line in (BASE / "by-book.jsonl").read_text().splitlines():
            row = json.loads(line)
            key = row["lang"] + "|" + " ".join(unicodedata.normalize("NFC", row["text"]).split())
            path = f"audio/prompts/{digest(key.encode())}.m4a"
            dest = self.starter if row["reason"].startswith("workshop.") else self.by_book[row["book"]]
            dest[path] = self.prompts[key]

    def read(self, key):
        path, start, length, sha = self.clips[key]
        with path.open("rb") as stream:
            stream.seek(start)
            data = stream.read(length)
        if digest(data) != sha:
            raise ValueError(f"Bad clip {key}")
        return data

    def revise(self, data):
        changes = self.edits.get(digest(data))
        if not changes:
            return data
        obj = json.loads(data)
        for edit in json.loads(changes):
            parent = obj
            for part in edit["path"][:-1]:
                owner = parent
                parent = parent[int(part)] if isinstance(parent, list) else parent[part]
            key = edit["path"][-1]
            if isinstance(parent, list):
                key = int(key)
            if parent[key] != edit["original"]:
                raise ValueError(edit["path"])
            if edit.get("explanation"):
                if edit["path"][-2:] != ["audio", "explanation"] or owner["explanation"] != edit["oldExplanation"]:
                    raise ValueError(edit["path"])
                owner["explanation"] = edit["explanation"]
            parent[key] = "/audio/edge17/" + edit["clip"] + ".m4a"
        return encode(obj)

    def audio(self, path, prompts, fallback):
        if path in prompts:
            return self.read(prompts[path])
        if path.startswith("audio/edge17/"):
            return self.read(Path(path).stem)
        for archive in fallback:
            if path in archive.NameToInfo:
                return archive.read(path)
        raise FileNotFoundError(path)


def write(archive, name, data):
    archive.writestr(ZipInfo(name), data, compress_type=ZIP_DEFLATED, compresslevel=6)


def package(book, voices, patches):
    book_id = book["bookId"]
    path = OUT / book["data"]["name"]
    prompts = voices.by_book[book_id]
    if not prompts:
        raise ValueError(book_id)
    refs = set(prompts)
    with source(book["data"]) as data, source(book["audio"]) as audio, ZipFile(path, "w") as out:
        write(out, "CONTENT-LICENSE.md", LICENSE.read_bytes())
        for name in sorted(data.namelist()):
            if name.endswith("/") or name == "CONTENT-LICENSE.md":
                continue
            raw = data.read(name)
            if name.startswith("books/") and name.endswith(".json"):
                key = f"data/{digest(raw)}.json"
                if key in patches[0].NameToInfo:
                    raw = patches[0].read(key)
                if "/lessons/" in name or name.endswith(("/stories.json", "/passages.json")):
                    if raw != (BASE / "input" / name).read_bytes():
                        raise ValueError(f"Re-run extract.sh for {name}")
                raw = voices.revise(raw)
                refs.update(references(raw))
            write(out, "data/" + name, raw)
        write(out, f"data/books/{book_id}/prompts.json", encode(["/" + p for p in sorted(prompts)]))
        for name in sorted(refs.difference(audio.NameToInfo)):
            write(out, name, voices.audio(name, prompts, patches))
    with ZipFile(path) as check:
        if check.testzip() or f"data/books/{book_id}/outline.json" not in check.NameToInfo:
            raise ValueError(path)
    book["data"].update(bytes=path.stat().st_size, sha256=digest(path.read_bytes()), release_tag=TAG)
    book["audio"].setdefault("release_tag", "v1.9.6-ios-resources")
    book["audioRefCount"] = len(refs)
    print(book_id, len(refs), path.stat().st_size, flush=True)


def main():
    OUT.mkdir(exist_ok=True, parents=True)
    manifest = json.loads((RES / "ios-manifest.json").read_bytes())
    manifest.update(generatedAt="2026-12-31T00:00:00Z", layout="on-demand-v1")
    voices = Voices()
    ids = {book["id"] for book in json.loads((RES / "seed-index.json").read_bytes())["books"]}
    if ids != set(voices.by_book) or ids != {book["bookId"] for book in manifest["books"]}:
        raise ValueError("Inconsistent book lists")
    with ZipFile(RES / "edition-corrections.zip") as edits, ZipFile(RES / "edition-voices.zip") as recordings:
        starter = OUT.parent / "Starter"
        if starter.exists():
            shutil.rmtree(starter)
        with ZipFile(RES / "seed-data.zip") as seed:
            for name in references((RES / "number-workshop.json").read_bytes()) | set(voices.starter):
                target = starter / name
                target.parent.mkdir(exist_ok=True, parents=True)
                target.write_bytes(voices.audio(name, voices.starter, [seed, edits, recordings]))
        # Never leave a previous generation of offline recordings in the app.
        target = RES / "Starter"
        for existing in target.rglob("*.m4a"):
            if not (starter / existing.relative_to(target)).exists():
                raise ValueError(f"Obsolete Starter file, inspect before rebuilding: {existing}")
        shutil.copytree(starter, target, dirs_exist_ok=True)
        for book in manifest["books"]:
            package(book, voices, [edits, recordings])
    content = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode()
    (OUT / "ios-manifest.json").write_bytes(content)
    (RES / "ondemand-manifest.json").write_bytes(content)
    shutil.copyfile(LICENSE, OUT / LICENSE.name)
    paths = [OUT / book["data"]["name"] for book in manifest["books"]] + [OUT / "ios-manifest.json", OUT / LICENSE.name]
    (OUT / "SHA256SUMS.txt").write_text("".join(f"{digest(p.read_bytes())}  {p.name}\n" for p in paths))


if __name__ == "__main__":
    main()
