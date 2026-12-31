"""Reconcile retained sources, per-field replacements and packaged assets without changing them.

Run the audit CLIs in this order in the checkout with the historical manifests:
inventory, language, reuse, legacy, pcm, targets, proof, extra, entities, wording,
symbols, coverage. Run language in .venv-luna and install PyAV/NumPy for pcm. Targets
uses the mirrored curriculum produced by prepare_input. Coverage checks plans
and provenance, independently of whether the new synthesis has finished.
"""

from collections import Counter, defaultdict
import json
from audit_reuse import AUDIT, BASE, LANG, ROOT
from audit_inventory import B, flat, sha, audio_path, zr
from plan import VOICES, key, rows


def document(row):
    return row["file"], tuple(row["idx"])


def main():
    edits = {
        document(r): r
        for path in [
            BASE / "existing.jsonl",
            AUDIT / "extra.jsonl",
            AUDIT / "wording-fixes.jsonl",
            AUDIT / "entities.jsonl",
        ]
        for r in rows(path)
    }
    plans = {
        document(r): r
        for name in ("existing", "extra", "fixes", "entities", "mixed")
        if (BASE / (name + ".plan")).exists()
        for r in rows(BASE / (name + ".plan"))
    }
    if plans:
        assert plans.keys() == edits.keys(), (
            "Plan does not cover the expected field revisions"
        )
        for loc, edit in edits.items():
            r = plans[loc]
            assert (
                r["id"] == key(edit["lang"], edit["spoken"]) and r["ref"] == edit["ref"]
            ), loc
    legacy = {r["ref"]: r for r in rows(AUDIT / "legacy.jsonl")}
    single = defaultdict(set)
    for sub in [
        "edge-tts-migration-20261020/installed.jsonl",
        "edge-audio-online-20261021/extra-installed.jsonl",
    ]:
        for src in rows(ROOT / "deploy-output" / sub):
            if src["fully_decoded"]:
                single[src["sha256"]].add(src["voice"])
    all_maps = json.loads((ROOT / "release/audio-version-map.json").read_bytes())
    for k in ("book_voice_refresh", "five_four_voice_import"):
        for b, group in all_maps[k]["books"].items():
            if len(group["voices"]) != 1:
                continue
            for r in all_maps["book_mapping"][b].values():
                single[r["sha256"]].update(group["voices"])
    for src in json.loads((ROOT / "release/pinyin-audio-manifest.json").read_bytes())[
        "items"
    ]:
        single[src["mp3_sha256"]].add(src["voice"])
    pcm = dict(rows(AUDIT / "pcm.jsonl"))
    physical = {
        url
        for url, mp3, aac, ct, state in rows(AUDIT / "physical.jsonl")
        if state == "matched"
    }
    bylang = Counter()
    byproof = Counter()
    books = set()
    patched = set()
    requested = set()
    old = set()
    identities = defaultdict(set)
    newpaths = set()
    for src, tag in zip(
        rows(AUDIT / "fields.jsonl"), rows(AUDIT / "expanded.jsonl"), strict=True
    ):
        b, sub, g, n, idx, sc, v, ref = src
        how, label, spoken = tag
        loc = n, tuple(idx)
        books.add(b)
        if loc in edits:
            row = edits[loc]
            assert (b, v, ref) == (row["book"], row["text"], row["ref"]), loc
            byproof["scheduled"] += 1
            newpaths.add(ref)
            patched.add(b)
            lang = row["lang"]
            spoken = row["spoken"]
            requested.add((spoken, lang))
        elif how:
            lang = LANG[label]
            assert (
                ref in physical
                and key(lang, spoken) == ref.split("/")[-1].split(".")[0]
            )
            byproof["exact_key_and_payload"] += 1
        else:
            r = legacy[ref]
            assert (
                single[r["sha"]] == {VOICES["zh"]}
                and pcm[ref] >= 0.85
                and r["sourceHashMatches"]
            ), r
            lang = "zh"
            spoken = r.get("spoken") or v
            old.add(ref)
            byproof["legacy_single_voice_and_waveform"] += 1
        bylang[lang] += 1
        identities[ref].add((lang, spoken))
    with zr(B / "seed-data.zip") as z, zr(B / "edition-corrections.zip") as patch:
        formerly = set()
        effective = set()
        for n in z.namelist():
            if not n.startswith("data/books/") or not n.endswith(".json"):
                continue
            src = z.read(n)
            formerly.update(audio_path(v) for _, v in flat(json.loads(src)))
            digest = "data/" + sha(src) + ".json"
            updated = patch.read(digest) if digest in patch.NameToInfo else src
            effective.update(audio_path(v) for _, v in flat(json.loads(updated)))
        unused = set(
            json.loads((AUDIT / "unreferenced.json").read_bytes())["seed-data.zip"]
        )
        assert unused <= (formerly - effective)
    assert byproof["scheduled"] == len(edits)
    jobs = {
        q["id"]
        for n in ["existing", "extra", "fixes", "entities", "mixed"]
        if (BASE / (n + ".plan")).exists()
        for q in rows(BASE / (n + ".plan"))
    }
    summary = dict(
        books=len(books),
        fields=sum(byproof.values()),
        voices=bylang,
        proof=byproof,
        revisedBooks=len(patched),
        revisedPaths=len(newpaths),
        distinctRequests=len(requested),
        retainedLegacyPaths=len(old),
        lowestWaveformCorrelation=min(pcm[x] for x in old),
        multilingualPaths=sum(
            len(set(x[0] for x in v)) > 1 for v in identities.values()
        ),
        unusedSeedPathsCoveredByEdits=len(unused),
        plansChecked=len(plans),
        plannedJobs=len(jobs),
    )
    workshop = json.loads((AUDIT / "workshop.json").read_bytes())
    summary.update(
        workshop=len(workshop), distinctWorkshop=len({r["ref"] for r in workshop})
    )
    assert len(books) == 97 and sum(byproof.values()) == 441743 and len(workshop) == 90
    print(summary, flush=True)
    (AUDIT / "coverage.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False)
    )


if __name__ == "__main__":
    main()
