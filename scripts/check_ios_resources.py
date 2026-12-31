"""Reopen the exact distributable ZIPs, prove lesson and audio closure, verify hashes and CRCs."""

import json, sys, re, zipfile
from collections import Counter
from pathlib import Path
from ios_resources import AUDIO, checksum, inventory, write, LICENSE


def check_recordings(q, voices, key):
    audio = q["audio"]
    options = audio.get("options") or []
    assert len(options) == len(q.get("options") or []), key
    for url in [audio["question"], audio["explanation"], *options]:
        match = AUDIO.fullmatch(url or "")
        assert match and f"audio/{match[1]}.m4a" in voices, (key, url)


def audit(snapshot, pack, previous=None):
    index = json.loads((pack / "seed-index.json").read_bytes())
    manifest = json.loads((pack / "ios-manifest.json").read_bytes())
    assert [x["bookId"] for x in manifest["books"]] == sorted(
        {b["id"] for b in index["books"]}
    )
    totals = Counter()
    media = set()
    questions = set()
    counts = {}
    for book in manifest["books"]:
        b = book["bookId"]
        files, voices = inventory(snapshot, b)
        totals["books"] += 1
        totals["audio_entries"] += len(voices)
        media.update(voices)
        assert book["audioRefCount"] == len(voices)
        subtotal = Counter()
        for kind in ("data", "audio"):
            spec = book[kind]
            f = pack / spec["name"]
            if "release_tag" in spec:
                f = previous / "packs" / spec["name"]
            assert (
                f.stat().st_size == spec["bytes"] and checksum(f) == spec["sha256"]
            ), f
            with zipfile.ZipFile(f) as z:
                names = [n for n in z.namelist() if not n.endswith("/")]
                assert len(names) == len(set(names))
                assert set(names) == (
                    set(files) if kind == "data" else set(voices) | {LICENSE.name}
                ), b
                if kind == "audio":
                    assert z.testzip() is None
                    continue
                for name in names:
                    raw = z.read(name)
                    assert files[name].read_bytes() == raw
                    if name.endswith("/stories.json"):
                        for i, story in enumerate(json.loads(raw)["stories"]):
                            subtotal["stories"] += 1
                            for j, q in enumerate(story["questions"]):
                                check_recordings(q, voices, (name, i, j))
                                subtotal["story_questions"] += 1
                                subtotal["story_options"] += len(q.get("options") or [])
                        continue
                    if "/lessons/" not in name:
                        continue
                    lesson = json.loads(raw)
                    assert (
                        lesson["bookId"] == b
                        and lesson["id"] == Path(name).stem
                        and lesson["questions"]
                    ), name
                    intervals = set()
                    subtotal["lessons"] += 1
                    for n, q in enumerate(lesson["questions"], 1):
                        k = (b, lesson["id"], n, q["id"])
                        assert k not in questions and q["id"] not in intervals, k
                        intervals.add(q["id"])
                        questions.add(k)
                        assert (
                            q["question"].strip()
                            and q["answer"].strip()
                            and q["explanation"].strip()
                        ), k
                        options = q.get("options") or []
                        check_recordings(q, voices, k)
                        if q["type"] == "choice":
                            stripped = [
                                re.sub(r"^[A-D][.、]\s*", "", o).strip()
                                for o in options
                            ]
                            assert len(stripped) == len(set(stripped)), k
                        subtotal["questions"] += 1
                        subtotal["options"] += len(options)
        counts[b] = dict(subtotal)
        totals.update(subtotal)
        print(b, subtotal["questions"], flush=True)
    assert totals["lessons"] == sum(
        len(list((snapshot / "data/books" / b / "lessons").glob("*.json")))
        for b in counts
    )
    if (snapshot / "used.json").exists():
        used = json.loads((snapshot / "used.json").read_bytes())
        assert all(tuple(x[:4]) in questions for x in used)
        totals["luna"] = len(used)
    totals["audio_unique"] = len(media)
    write(
        snapshot / "verification.json",
        dict(
            totals=dict(totals),
            books=counts,
            manifest=checksum(pack / "ios-manifest.json"),
        ),
    )
    print(totals)


if __name__ == "__main__":
    audit(*map(Path, sys.argv[1:]))
