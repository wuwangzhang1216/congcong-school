"""Join actual iOS AAC bytes to cached transcodes by the source MP3 SHA-256."""

import hashlib
import json
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from audit_reuse import AUDIT, BASE, LANG, ROOT, emit
from audit_inventory import audio_path
from plan import key

EDGE = ROOT / "dist/ios-sync/edge"
LUNA = ROOT / "dist/luna-high/edge"
FIX = ROOT / "dist/issue78-fix/voice"
CACHE = ROOT / "dist/m4a-cache/24k"
WEB = ROOT / "apps/web/public"


def digest(path):
    try:
        return hashlib.sha256(path.read_bytes()).hexdigest()
    except FileNotFoundError:
        return None


def proof(row):
    ref, mode, expected, multiplicity = row
    base = ref.split("/")[-1]
    h = base.split(".")[0]
    rel = h[:2] + "/" + h + ".mp3"
    version = base.split(".edge-")[-1].split(".")[0] if ".edge-" in ref else None
    roots = [EDGE / rel, LUNA / rel, FIX / "audio" / rel]
    stores = [CACHE, FIX / "cache"]
    if mode == "patch":
        roots = roots[-1:] + roots[:-1]
        stores.reverse()
    roots.extend(
        [
            WEB / ref.lstrip("/"),
            ROOT / "dist/ios-sync/v1.9.5-ios-resources/source" / ref.lstrip("/"),
            ROOT / "dist/issue78/source" / ref.lstrip("/"),
        ]
    )
    failed = "missing_mp3"
    for p in roots:
        mp3 = digest(p)
        if not mp3:
            continue
        if version and not mp3.startswith(version):
            failed = "wrong_mp3_suffix"
            continue
        failed = "missing_aac_cache"
        for store in stores:
            actual = digest(store / (mp3 + ".m4a"))
            if not actual:
                continue
            if actual == expected:
                return [ref, mp3, expected, multiplicity, "matched"]
            failed = "aac_bytes_differ"
    return [ref, "", expected, multiplicity, failed]


def main():
    start = time.time()
    changes = {
        (x["file"], tuple(x["idx"]))
        for x in map(json.loads, (BASE / "existing.jsonl").open())
    }
    files = {
        p: s
        for p, s in (line.rstrip().split("\t") for line in (AUDIT / "bytes.tsv").open())
    }
    jobs = {}
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
    ):
        for line, tag in zip(src, tags, strict=True):
            if tag.startswith(b'[""'):
                continue
            how, language, t = json.loads(tag)
            b, sub, g, n, idx, sc, v, ref = json.loads(line)
            if (n, tuple(idx)) in changes:
                continue
            h = ref.split("/")[-1].split(".")[0]
            assert key(LANG[language], t) == h
            job = jobs.setdefault(ref, [ref, how, files[audio_path(ref)], 0])
            job[-1] += 1
    print(
        "references", sum(r[3] for r in jobs.values()), "paths", len(jobs), flush=True
    )
    status = Counter()
    refs = Counter()
    pending = []
    with (
        ThreadPoolExecutor(max_workers=4) as pool,
        (AUDIT / "physical.jsonl").open("w") as f,
    ):
        for i, result in enumerate(pool.map(proof, jobs.values(), buffersize=60), 1):
            emit(f, result)
            ref, mp3, aac, ct, state = result
            status[state] += 1
            refs[state] += ct
            if state != "matched":
                pending.append(result)
            if i % 25000 == 0:
                print("processed", i, status, round(time.time() - start, 1), flush=True)
                f.flush()
    result = dict(references=refs, paths=status, unconfirmed=pending)
    (AUDIT / "physical.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2)
    )
    print("done", refs, status, round(time.time() - start, 1))


if __name__ == "__main__":
    main()
