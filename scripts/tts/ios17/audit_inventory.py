"""Read the build 16 baseline and all 97 original pack snapshots without extracting them.
Use AUDIT_BASELINE_APP to point to a preserved build 16 package. This script checks
its embedded media against the resource archives, then overlays the hash-bound JSON.
"""

import os
import json
import zipfile
import plistlib
import hashlib
import time
import collections
import concurrent.futures
from pathlib import Path
from audit_reuse import ROOT as R, AUDIT as D

A = Path(
    os.environ.get(
        "AUDIT_BASELINE_APP",
        R
        / "dist/issue78-fix/build/phone/Build/Products/Debug-iphoneos/ChinaTextbookStudy.app",
    )
)
B = R / "apps/mobile/ChinaTextbookStudy/Resources"
SNAPSHOT = R / "dist/ios-sync/v1.9.5-ios-resources"
V = R / "dist/issue78-fix/voice"
Q = R / "dist/issue78"


def sha(v):
    return hashlib.sha256(v).hexdigest()


def doc(f):
    return json.loads(f.read_bytes())


def dump(f, v):
    (D / f).write_text(json.dumps(v, ensure_ascii=False, indent=2))


def zr(p):
    return zipfile.ZipFile(p)


def flat(obj, idx=()):
    if isinstance(obj, dict):
        for k, v in obj.items():
            yield from flat(v, idx + (k,))
    elif isinstance(obj, list):
        for k, v in enumerate(obj):
            yield from flat(v, idx + (k,))
    elif isinstance(obj, str) and obj.startswith("/audio/"):
        yield idx, obj


def val(obj, path):
    for k in path:
        obj = obj[k]
    return obj


def text4(obj, idx):
    i = idx.index("audio")
    src = val(obj, idx[:i])
    return val(src, idx[i + 1 :]) if i + 1 < len(idx) else src["text"]


def audio_path(x):
    return x.split("?")[0].lstrip("/").rsplit(".", 1)[0] + ".m4a"


def verify(path, spec):
    assert (
        path.stat().st_size == spec["bytes"]
        and sha(path.read_bytes()) == spec["sha256"]
    ), path


def main():
    D.mkdir(exist_ok=True, parents=True)
    start = time.time()
    p = plistlib.loads((A / "Info.plist").read_bytes())
    r = {
        "build": p["CFBundleVersion"],
        "version": p["CFBundleShortVersionString"],
        "app_equal": {},
    }
    assert r["build"] == "16"
    for f in [
        "seed-index.json",
        "ios-manifest.json",
        "seed-data.zip",
        "grade-three.zip",
        "edition-corrections.zip",
        "edition-voices.zip",
    ]:
        payload = (A / f).read_bytes()
        assert payload == (B / f).read_bytes()
        r["app_equal"][f] = sha(payload)
    manifest = doc(A / "ios-manifest.json")
    ids = {b["id"]: b for b in doc(A / "seed-index.json")["books"]}
    books = {b["bookId"]: b for b in manifest["books"]}
    assert len(ids) == len(books) == 97 and set(ids) == set(books)
    v195 = {b["bookId"]: b for b in doc(SNAPSHOT / "packs/ios-manifest.json")["books"]}
    rows = collections.Counter()
    errors = []
    collisions = []
    outputs = []
    fixed = zr(A / "edition-corrections.zip")
    corrections = {
        nm.split("/")[1][:-5]: nm for nm in fixed.namelist() if nm.endswith(".json")
    }
    match = set()

    def contents(archive):
        return {
            x: sha(archive.read(x)) for x in archive.namelist() if x.endswith(".m4a")
        }

    overlays = contents(fixed)
    overlays.update(contents(zr(A / "edition-voices.zip")))
    seed = zr(A / "seed-data.zip")
    recent = zr(A / "grade-three.zip")
    common = contents(seed)
    common.update(contents(recent))
    allfiles = dict(common)
    allfiles.update(overlays)
    for a in [seed, recent]:
        for nm in a.namelist():
            if nm.endswith(".m4a") and sha(a.read(nm)) != allfiles[nm]:
                collisions.append([nm, "seed-and-overlays"])
    print(
        "signed archive",
        r["build"],
        len(common),
        len(overlays),
        len(corrections),
        flush=True,
    )

    def packcheck(item):
        b, spec = item
        old = b in v195
        droot = SNAPSHOT / "packs" if old else R / "dist/issue78-fix/pack/packs"
        if old:
            for k in ["audio", "data"]:
                assert spec[k]["sha256"] == v195[b][k]["sha256"], b
        for k in ["audio", "data"]:
            p = droot / spec[k]["name"]
            verify(p, spec[k])
        with zr(droot / spec["audio"]["name"]) as voice:
            names = [x for x in voice.namelist() if x.endswith(".m4a")]
            assert len(set(names)) == len(names) == spec["audioRefCount"]
            files = contents(voice)
        if old:
            prior = {
                row.split("\t")[0]: row.split("\t")[1]
                for row in (V / "metrics" / (b + ".tsv")).read_text().splitlines()
            }
            assert files == prior, b
        return b, droot / spec["data"]["name"], files

    subjects = collections.Counter()
    with (
        (D / "fields.jsonl").open("w") as dst,
        concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor,
    ):
        for b, p, files in executor.map(packcheck, books.items()):
            new = b not in v195
            origin = recent if new else seed if b in ("g1up", "g1up-2026") else None
            for f, h in files.items():
                if f in allfiles and allfiles[f] != h:
                    collisions.append([b, f, allfiles[f], h])
                allfiles[f] = h
                if origin and f not in common:
                    errors.append([b, f, "missing from seed"])
            origref = collections.Counter()
            effective = collections.Counter()
            mini = collections.Counter()
            with zr(p) as z:
                for name in z.namelist():
                    if not name.startswith("books/") or not name.endswith(".json"):
                        continue
                    data = z.read(name)
                    if origin and origin.read("data/" + name) != data:
                        errors.append([b, name, "seed data mismatch"])
                    orig = json.loads(data)
                    origref.update(audio_path(f) for _, f in flat(orig))
                    key = sha(data)
                    if key in corrections:
                        match.add(key)
                        mini["overlay"] += 1
                        data = fixed.read(corrections[key])
                    obj = json.loads(data)
                    if "bookId" in obj and obj["bookId"] != b:
                        errors.append([b, name, "bookId mismatch"])
                    scene = (
                        "stories"
                        if name.endswith("/stories.json")
                        else "passages"
                        if name.endswith("/passages.json")
                        else "lesson"
                    )
                    for leaf in [obj] if scene == "lesson" else obj[scene]:
                        for q in leaf.get("questions", []):
                            mini["nq"] += 1
                            sound = q.get("audio") or {}
                            for f in ["question", "explanation"]:
                                if q.get(f) and not sound.get(f):
                                    mini["missing_" + f] += 1
                            if len(q.get("options", [])) != len(
                                sound.get("options", [])
                            ):
                                mini["missing_option"] += 1
                            if len(q.get("options", [])) != len(
                                set(q.get("options", []))
                            ):
                                mini["dupopt"] += 1
                        for sentence in leaf.get("sentences", []):
                            mini["ns"] += 1
                            if not sentence.get("audio"):
                                mini["missing_sentence"] += 1
                    for idx, ref in flat(obj):
                        effective[audio_path(ref)] += 1
                        try:
                            txt = text4(obj, idx)
                        except Exception as e:
                            errors.append([b, name, idx, str(e)])
                            txt = ""
                        flag = scene
                        if "knowledge" in idx:
                            flag = "knowledge"
                        if not txt:
                            mini["emptyText"] += 1
                        subjects[flag] += 1
                        dst.write(
                            json.dumps(
                                [
                                    b,
                                    ids[b]["subject"],
                                    ids[b]["grade"],
                                    name,
                                    list(idx),
                                    flag,
                                    txt,
                                    ref,
                                ],
                                ensure_ascii=False,
                                separators=(",", ":"),
                            )
                            + "\n"
                        )
            if set(origref) != set(files):
                errors.append(
                    [
                        b,
                        "missing/extraneous original",
                        len(set(origref) - files.keys()),
                        len(files.keys() - set(origref)),
                    ]
                )
            if set(effective) - (set(files) | set(overlays)):
                errors.append(
                    [
                        b,
                        "missing effective",
                        list(set(effective) - files.keys() - overlays.keys())[:10],
                    ]
                )
            mini["refs"] = sum(effective.values())
            mini["count"] = len(files)
            mini["old_ref_count"] = sum(origref.values())
            mini["unneeded"] = len(set(files) - effective.keys())
            outputs.append(dict(book=b, **mini))
            rows.update(mini)
            if len(outputs) % 15 == 0:
                print("done", len(outputs), "secs", time.time() - start, flush=True)
    r.update(
        summary=dict(rows),
        stats=dict(subjects),
        books=outputs,
        errors=errors,
        diffHashSamePath=collisions,
        totalPaths=len(allfiles),
        differentBytes=len(set(allfiles.values())),
        overlayMatches=len(match),
        unusedOverlays=len(set(corrections) - match),
    )
    dump("pack.json", r)
    with (D / "bytes.tsv").open("w") as f:
        for path, h in allfiles.items():
            print(path, h, file=f, sep="\t")
    print(
        "done",
        rows,
        subjects,
        "errors",
        len(errors),
        "collisions",
        len(collisions),
        len(allfiles),
        "elapsed",
        time.time() - start,
    )


if __name__ == "__main__":
    main()
