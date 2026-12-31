"""Recover provenance of pre-Luna names without treating text hashes as proof of voice."""

from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from audit_reuse import AUDIT, ROOT, emit


def dig(p):
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None


def main():
    legacy = {}
    with (
        (AUDIT / "fields.jsonl").open("rb") as rows,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
    ):
        for row, tag in zip(rows, tags, strict=True):
            if not tag.startswith(b'[""'):
                continue
            b, sub, g, n, idx, sc, v, m = json.loads(row)
            if len(m.split("/")[-1].split(".")[0]) < 64:
                legacy[m] = (b, v)
    print("legacy", len(legacy), flush=True)
    audio = {
        p: h
        for p, h in (line.rstrip().split("\t") for line in (AUDIT / "bytes.tsv").open())
    }
    plan = json.loads((ROOT / "release/audio-version-map.json").read_bytes())
    block = {
        b: row["voices"]
        for k in ("book_voice_refresh", "five_four_voice_import")
        for b, row in plan[k]["books"].items()
    }
    ledger = {}
    for f in [
        "edge-tts-migration-20261020/installed.jsonl",
        "edge-audio-online-20261021/extra-installed.jsonl",
    ]:
        p = ROOT / "deploy-output" / f
        if p.exists():
            for line in p.open():
                z = json.loads(line)
                if z["fully_decoded"]:
                    ledger[z["sha256"]] = [z["voice"]]
    for b, mm in plan["book_mapping"].items():
        for o, v in mm.items():
            if b in block:
                ledger[v["sha256"]] = block[b]
    pin = {
        r["mp3_sha256"]: r
        for r in json.loads((ROOT / "release/pinyin-audio-manifest.json").read_bytes())[
            "items"
        ]
    }

    def task(ref):
        b, v = legacy[ref]
        sha = dig(ROOT / "apps/web/public" / ref.lstrip("/"))
        key = ref.split("/")[-1].split(".")[0]
        audio_hash = audio[ref.lstrip("/").rsplit(".", 1)[0] + ".m4a"]
        cached = dig(ROOT / "dist/m4a-cache/24k" / (str(sha) + ".m4a"))
        matches = sha and (sha[:12] in ref)
        if sha in pin:
            voices = [pin[sha]["voice"]]
        else:
            voices = ledger.get(sha, [])
        return dict(
            ref=ref,
            sha=sha,
            bytesMatch=cached == audio_hash,
            uncached=cached is None,
            sourceHashMatches=key == hashlib.sha1(v.encode()).hexdigest(),
            suffixMatch=matches,
            voices=voices,
            spoken=pin.get(sha, {}).get("spoken_text"),
        )

    counts = Counter()
    with (
        (AUDIT / "legacy.jsonl").open("w") as out,
        ThreadPoolExecutor(max_workers=5) as pool,
    ):
        for r in pool.map(task, legacy):
            emit(out, r)
            counts[
                (
                    r["bytesMatch"],
                    r["uncached"],
                    bool(r["sha"]),
                    r["suffixMatch"],
                    ",".join(r["voices"]),
                )
            ] += 1
    print(counts, flush=True)


if __name__ == "__main__":
    main()
