"""Independent check of field pronunciations, source voice hashes, and all embedded workshop clips."""

import json
from collections import Counter, defaultdict
import zipfile
from audit_reuse import AUDIT, BASE, LANG, emit
from audit_inventory import A, B, SNAPSHOT, sha, audio_path
from plan import key, VOICES


def main():
    changed = {
        (x["file"], tuple(x["idx"]))
        for x in map(json.loads, (BASE / "existing.jsonl").open())
    }
    legacy = {r["ref"]: r for r in map(json.loads, (AUDIT / "legacy.jsonl").open())}
    pcm = dict(map(json.loads, (AUDIT / "pcm.jsonl").open()))
    files = {
        path: h
        for path, h in (ln.strip().split("\t") for ln in (AUDIT / "bytes.tsv").open())
    }
    p = B / "number-workshop.json"
    assert (
        p.read_bytes() == (A / p.name).read_bytes() == (SNAPSHOT / p.name).read_bytes()
    )
    workshop = []
    seen = defaultdict(set)
    voiceByBytes = defaultdict(set)
    bad = []
    old = []
    uncertain = Counter()
    stats = Counter()
    langs = Counter()
    assessed = set()
    with zipfile.ZipFile(B / "seed-data.zip") as z:
        for i, q in enumerate(json.loads(p.read_bytes())):
            for k in ["question", "explanation", "options"]:
                values, refs = (
                    (q[k], q["audio"][k])
                    if k == "options"
                    else ([q[k]], [q["audio"][k]])
                )
                for j, (v, m) in enumerate(zip(values, refs, strict=True)):
                    idx = [i, "audio", k] + ([j] if k == "options" else [])
                    arch = audio_path(m)
                    assert sha(z.read(arch)) == files[arch]
                    workshop.append((idx, v, m))
    targets = {(v, m) for idx, v, m in workshop}
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
    ):
        for line, tag in zip(src, tags, strict=True):
            b, sub, g, n, idx, sc, v, ref = json.loads(line)
            how, language, spoken = json.loads(tag)
            assessed.add(audio_path(ref))
            if (v, ref) in targets:
                seen[(v, ref)].add((language, spoken))
            if (n, tuple(idx)) in changed:
                stats["existing"] += 1
                continue
            if how:
                lang = LANG[language]
                if key(lang, spoken) != ref.split("/")[-1].split(".")[0]:
                    bad.append([b, sub, n, idx, v, ref, how, language, spoken])
                else:
                    stats["hash"] += 1
                    langs[lang] += 1
                    voiceByBytes[files[audio_path(ref)]].add(lang)
            else:
                r = legacy[ref]
                assert pcm[ref] >= 0.85 and r["sourceHashMatches"]
                voices = r["voices"]
                uncertain[",".join(voices)] += 1
                old.append([b, sub, n, idx, v, ref, voices])
                if len(voices) == 1:
                    assert voices[0] in VOICES.values()
                    voiceByBytes[files[audio_path(ref)]].add(
                        "zh" if "zh-" in voices[0] else "en"
                    )
                    stats["legacy_single"] += 1
                else:
                    stats["legacy_multiple"] += 1
    reports = []
    for idx, v, m in workshop:
        options = list(seen[(v, m)])
        assert len(options) == 1
        language, spoken = options[0]
        assert (
            language == "Chinese"
            and key("zh", spoken) == m.split("/")[-1].split(".")[0]
        )
        reports.append(dict(idx=idx, text=v, ref=m, spoken=spoken, lang="zh"))
    bundle = {}
    orphan = {}
    for name in (
        "seed-data.zip",
        "grade-three.zip",
        "edition-voices.zip",
        "edition-corrections.zip",
    ):
        with zipfile.ZipFile(B / name) as z:
            names = {n for n in z.namelist() if n.endswith(".m4a")}
            bundle[name] = dict(
                names=len(names),
                used=len(names & assessed),
                unused=len(names - assessed),
            )
            orphan[name] = sorted(names - assessed)
    result = dict(
        workshop=len(workshop),
        distinctWorkshop=len(set(r[2] for r in workshop)),
        stats=stats,
        byVoice=uncertain,
        badHash=len(bad),
        crossByte=len([h for h, s in voiceByBytes.items() if len(s) > 1]),
        bundle=bundle,
    )
    print(result, flush=True)
    (AUDIT / "proof.json").write_text(json.dumps(result, ensure_ascii=False, indent=2))
    (AUDIT / "workshop.json").write_text(
        json.dumps(reports, ensure_ascii=False, indent=2)
    )
    (AUDIT / "unreferenced.json").write_text(json.dumps(orphan, indent=2))
    (AUDIT / "bad-hash.json").write_text(json.dumps(bad, ensure_ascii=False))
    with (AUDIT / "retained-legacy.jsonl").open("w") as f:
        for row in old:
            emit(f, row)


if __name__ == "__main__":
    main()
