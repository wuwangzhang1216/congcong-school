"""Local iOS snapshots. Only combine immutable rows with complete, matched voices."""

import json
import os
import time
from companion import WORK, read, decoder, MEDIA, VOICE, valid
from concurrent.futures import ThreadPoolExecutor
from standard_store import D, connect, lock, durable
from sync_ios import stage

TARGET = D / "updates"


def base_release():
    pub = read(WORK / "published.json")
    tag = pub["tag"]
    main = WORK / tag / "packs"
    base = D / tag
    base.mkdir(exist_ok=True)
    index = main / "ios-manifest.json"
    for book in read(index)["books"]:
        for k in ("data", "audio"):
            item = book[k]
            src = main / item["name"]
            if item.get("release_tag") == "v1.9.1-ios-resources":
                src = WORK / "resources" / item["name"]
            if not (base / src.name).exists():
                os.link(src, base / src.name)
    if not (base / index.name).exists():
        os.link(index, base / index.name)
    return base, tag


def current(db, voices):
    ready = {(r["book"], r["lesson"], r["slot"]) for r in voices}
    if len(ready) != len(voices):
        raise ValueError("repeated voice")
    for book, lesson, slot, data in db.execute(
        "select book,lesson,slot,data from slots order by rowid"
    ):
        if (book, lesson, slot) in ready:
            yield json.loads(data)


def predecode(voices):
    # Parallel decode primes the same mtime-sensitive cache the packager uses.
    decoder()
    unique = {
        rel for v in voices for rel in (v["question"], v["explanation"], *v["options"])
    }

    def verify(rel):
        if not (valid(VOICE / rel) or valid(MEDIA / rel)):
            raise ValueError("invalid audio " + rel)

    with ThreadPoolExecutor(max_workers=10) as pool:
        for i, _ in enumerate(pool.map(verify, sorted(unique)), 1):
            if i % 25000 == 0:
                print("decoded", i, "of", len(unique), flush=True)


def main():
    _guard = lock("stage")
    db = connect()
    base, tag = base_release()
    old = len(read(WORK / "voice-ready.json"))
    while not (D / "STOP").exists():
        voices = read(D / "voice-ready.json")
        state = TARGET / "current.json"
        prior = read(state)["processed"] if state.exists() else old
        expected = old + len(voices)
        done = (D / "DRAINED").exists() and db.execute(
            "select count(*) from slots"
        ).fetchone()[0] == len(voices)
        if expected - prior >= (4000 if state.exists() else 500) or (
            done and expected > prior
        ):
            predecode([*read(WORK / "voice-ready.json"), *voices])
            stage(
                base,
                tag,
                expected,
                target=TARGET,
                additional=current(db, voices),
                voices=voices,
            )
            prior = read(state)["processed"]
        if done and prior == expected:
            durable(
                D / "STAGED",
                b"Local snapshots complete. See held.json and skipped slots before release.\n",
            )
            break
        time.sleep(30)


if __name__ == "__main__":
    main()
