"""Verify every indexed AAC payload and check that every expected utterance is addressable."""

import ctypes
import json
import os
import re
import sqlite3
import sys
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack

from pack import DEST, ROOT, WORK, inventory, normalize, rows, signature

sys.path.insert(0, str(ROOT / "scripts"))
from ios_resources import meter


def verify(folder, preview=False):
    conn = sqlite3.connect(
        f"file:{folder}/catalog.sqlite?mode=ro&immutable=1", uri=True
    )
    assert conn.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    prompts = dict(conn.execute("SELECT label, clip FROM prompts"))
    patches = {
        k: json.loads(payload)
        for k, payload in conn.execute("SELECT id,changes FROM revisions")
    }
    ids = set(prompts.values())
    ids.update(change["clip"] for values in patches.values() for change in values)
    assert set(r[0] for r in conn.execute("SELECT clip FROM retired")) <= ids
    if not preview:
        assert prompts == {
            r["lang"] + "|" + normalize(r["text"]): r["id"]
            for r in rows(WORK / "generated.plan")
        }
        fields = inventory()
        assert sum(map(len, patches.values())) == len(fields)
        index = {}
        for (name, idx), r in fields.items():
            if name not in index:
                raw = (WORK / "input" / name).read_bytes()
                index[name] = {
                    tuple(c["path"]): (c["original"], c["clip"])
                    for c in patches[signature(raw)]
                }
            assert index[name][tuple(map(str, idx))] == (r["ref"], r["id"])
    clips = list(
        conn.execute("SELECT id,part,start,size,sha FROM clips ORDER BY part,start")
    )
    assert ids == {c[0] for c in clips}
    stats = json.loads(
        (WORK / ("preview.json" if preview else "catalog.json")).read_bytes()
    )
    if not preview:
        assert json.loads((folder / "manifest.json").read_bytes()) == stats
    artifacts = stats["artifacts"]
    assert set(
        f.name
        for f in folder.iterdir()
        if not f.name.startswith(".") and f.name != "manifest.json"
    ) == set(artifacts)
    measure = meter()
    st = time.time()
    ends = Counter()
    for k, part, offset, size, digest in clips:
        assert ends[part] == offset and 970 < size <= 8388608
        ends[part] += size
    for name, sha in artifacts.items():
        assert signature((folder / name).read_bytes()) == sha, name
    with ExitStack() as ctx:
        sources = {
            n: ctx.enter_context((folder / f"voice-{n}.csta").open("rb")) for n in ends
        }
        assert all(
            os.fstat(src.fileno()).st_size == ends[n] for n, src in sources.items()
        )

        def test(c):
            k, part, offset, size, digest = c
            raw = os.pread(sources[part].fileno(), size, offset)
            assert signature(raw) == digest, k
            peak = ctypes.c_int()
            ms = measure(raw, size, ctypes.byref(peak))
            return k, ms, peak.value

        results = {}
        with ThreadPoolExecutor(max_workers=5) as pool:
            for k, ms, peak in pool.map(test, clips):
                results[k] = [ms, peak]
                if len(results) % 10000 == 0:
                    print(
                        len(results), "decoded", round(time.time() - st, 1), flush=True
                    )
    errors = {i: data for i, data in results.items() if data[0] < 250 or data[1] < 50}
    words = {
        r["id"]: r
        for r in list(rows(WORK / "generated.plan")) + list(inventory().values())
    }
    suspicious = []
    for i, (ms, peak) in results.items():
        r = words[i]
        count = len(
            re.findall("[一-鿿]" if r["lang"] == "zh" else r"[a-zA-Z0-9]+", r["spoken"])
        )
        if ms < max(250, count * (105 if r["lang"] == "zh" else 165)):
            suspicious.append([i, ms, peak, r["spoken"]])
    report = dict(
        checked=len(results),
        missing=len(ids - set(results)),
        errors=errors,
        durationReview=suspicious,
        orphans=len(results.keys() - ids),
        hours=round(sum(v[0] for v in results.values()) / 3600000, 3),
    )
    prefix = "preview" if preview else "catalog"
    (WORK / f"{prefix}-levels.json").write_text(json.dumps(results))
    (WORK / f"{prefix}-check.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2)
    )
    print(
        report["checked"],
        "error",
        len(errors),
        "duration review",
        len(suspicious),
        "hours",
        report["hours"],
    )
    assert not errors and not report["missing"] and not report["orphans"]


if __name__ == "__main__":
    trial = "--preview" in sys.argv
    verify(WORK / "preview" if trial else DEST, trial)
