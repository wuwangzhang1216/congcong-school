"""Read the same released data and SHA-scoped overlays that iOS loads.

Write only lesson, story and passage documents, retaining exact bytes for
subsequent revision-aware indexing. Pass the release pack directory as the
first argument or use the default v1.9.5 checkout under dist/ios-sync.
"""
from collections import Counter
from hashlib import sha256
from pathlib import Path
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[3]
INPUT = ROOT / "dist/ios-audio17/input"
RESOURCES = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
PACKS = ROOT / "dist/ios-sync/v1.9.5-ios-resources/packs"


def prepare(packs=PACKS):
    counts = Counter()
    published = set()

    def load(archive, bundled=False):
        with zipfile.ZipFile(archive) as books:
            for path in books.namelist():
                relative = path.removeprefix("data/")
                if not relative.startswith("books/") or not relative.endswith(".json"):
                    continue
                if "/lessons/" not in relative and not relative.endswith(("/stories.json", "/passages.json")):
                    continue
                target = INPUT / relative
                if ".." in target.parts or not target.resolve().is_relative_to(INPUT / "books"):
                    raise ValueError(path)
                raw = books.read(path)
                key = f"data/{sha256(raw).hexdigest()}.json"
                corrected = key in corrections.NameToInfo
                if corrected:
                    raw = corrections.read(key)
                if bundled and target in published:
                    if target.read_bytes() == raw:
                        continue
                    # Include openings from both revisions if a downloaded
                    # book and the bundled edition share a lesson ID.
                    target = target.with_name("bundled-" + target.name)
                    counts["alternates"] += 1
                published.add(target)
                if corrected:
                    counts["corrections"] += 1
                if not target.exists() or target.read_bytes() != raw:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(raw)
                    counts["written"] += 1

    releases = sorted(packs.glob("data-*.zip"))
    if len(releases) != 95:
        raise ValueError(f"Expected 95 data packs under {packs}, found {len(releases)}")
    with zipfile.ZipFile(RESOURCES / "edition-corrections.zip") as corrections:
        for source in releases:
            load(source)
        load(RESOURCES / "grade-three.zip")
        load(RESOURCES / "seed-data.zip", bundled=True)
    unexpected = set((INPUT / "books").rglob("*.json")) - published
    if unexpected:
        raise RuntimeError(f"Unexpected files under {INPUT}: {sorted(unexpected)[:5]}")
    print(f"Prepared {len(published)} documents. {dict(counts)}")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]) if len(sys.argv) > 1 else PACKS)
