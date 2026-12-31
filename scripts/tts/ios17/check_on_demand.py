"""Validate final per-book references against both archives, independently of iOS."""
from collections import Counter
from zipfile import ZipFile
import json
from on_demand import RES, OUT, source, references, digest, TAG


def check():
    manifest = json.loads((RES / "ondemand-manifest.json").read_bytes())
    if (OUT / "ios-manifest.json").read_bytes() != (RES / "ondemand-manifest.json").read_bytes():
        raise ValueError("Stale bundled manifest")
    seen, sizes, stats = {}, [], Counter()
    for row in manifest["books"]:
        book = row["bookId"]
        entry = row["data"]
        path = OUT / entry["name"]
        if entry["release_tag"] != TAG or path.stat().st_size != entry["bytes"] or digest(path.read_bytes()) != entry["sha256"]:
            raise ValueError(book)
        sizes.append(entry["bytes"] + row["audio"]["bytes"])
        with ZipFile(path) as data, source(row["audio"]) as audio:
            names = set(data.namelist())
            refs = set()
            for name in names:
                if name.startswith("data/books/") and name.endswith(".json"):
                    if not name.startswith(f"data/books/{book}/"):
                        raise ValueError(name)
                    raw = data.read(name)
                    json.loads(raw)
                    refs.update(references(raw))
            if len(refs) != row["audioRefCount"] or not refs:
                raise ValueError((book, len(refs), row["audioRefCount"]))
            if set(n for n in names if n.startswith("audio/")) - refs:
                raise ValueError(f"Unreferenced supplement {book}")
            for name in refs:
                raw = (audio if name in audio.NameToInfo else data).read(name)
                if raw[4:8] != b"ftyp":
                    raise ValueError((book, name))
                sha = digest(raw)
                if seen.setdefault(name, sha) != sha:
                    raise ValueError(f"Conflicting shared clip {book} {name}")
                stats[name.split("/")[1] if name.startswith(("audio/prompts/", "audio/edge17/")) else "base"] += 1
            stats["books"] += 1
            print(book, sizes[-1], len(refs), flush=True)
    print(stats, len(seen), min(sizes), sorted(sizes)[len(sizes)//2], max(sizes))


if __name__ == "__main__":
    check()
