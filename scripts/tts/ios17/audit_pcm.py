"""Confirm candidates against a decoded waveform; source labels alone are insufficient."""

import io
import json
import sys
import zipfile
from concurrent.futures import ProcessPoolExecutor
from audit_reuse import AUDIT, BASE, ROOT, emit

sys.path.insert(0, str(BASE / "py"))
import av  # noqa: E402
import numpy as np  # noqa: E402


def pcm(blob):
    with av.open(io.BytesIO(blob)) as codec:
        stream = codec.streams.audio[0]
        if stream.codec_context.channels != 1:
            return None
        return np.concatenate(
            [x.to_ndarray().reshape(-1) for x in codec.decode(audio=0)]
        ), stream.codec_context.sample_rate


def compare(job):
    p, refs = job
    rows = []
    with zipfile.ZipFile(p) as z:
        for url in refs:
            mp3 = ROOT / "apps/web/public" / url.lstrip("/")
            m4a = url.lstrip("/").rsplit(".", 1)[0] + ".m4a"
            try:
                a, sr = pcm(mp3.read_bytes())
                b, br = pcm(z.read(m4a))
                if sr != br:
                    rows.append([url, 0.0])
                    continue
                if a is None or b is None or abs(len(a) - len(b)) > 2048:
                    rows.append([url, 0.0])
                    continue
                n = min(len(a), len(b))
                a = a[:n]
                b = b[:n]
                denom = float(np.sqrt(np.dot(a, a) * np.dot(b, b)))
                score = float(np.dot(a, b) / denom) if denom else 0.0
                rows.append([url, round(score, 5)])
            except Exception:
                rows.append([url, 0.0])
    return rows


def main():
    packs = ROOT / "dist/ios-sync/v1.9.5-ios-resources/packs"
    manifest = json.loads((packs / "ios-manifest.json").read_bytes())
    index = {b["bookId"]: packs / b["audio"]["name"] for b in manifest["books"]}
    refs = {}
    for s in (AUDIT / "legacy.jsonl").open():
        entry = json.loads(s)
        if entry["voices"] and set(entry["voices"]) & {
            "zh-CN-XiaoxiaoNeural",
            "en-US-AnaNeural",
        }:
            refs[entry["ref"]] = True
    jobs = {}
    for row in (AUDIT / "fields.jsonl").open("rb"):
        b, sub, g, n, idx, sc, v, ref = json.loads(row)
        if refs.pop(ref, None):
            jobs.setdefault(index[b], []).append(ref)
    assert not refs
    print("jobs", len(jobs), sum(map(len, jobs.values())), flush=True)
    with (
        ProcessPoolExecutor(max_workers=4) as pool,
        (AUDIT / "pcm.jsonl").open("w") as out,
    ):
        for i, batch in enumerate(pool.map(compare, jobs.items()), 1):
            for row in batch:
                emit(out, row)
            out.flush()
            if i % 10 == 0:
                print("done", i, flush=True)


if __name__ == "__main__":
    main()
