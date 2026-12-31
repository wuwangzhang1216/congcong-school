"""Build the additive correction catalog against immutable iOS release resources."""

import json
import sqlite3
import sys
from collections import defaultdict
from pathlib import Path

from pack import inventory, signature, media, DEST, BLOCK
from plan import WORK, key, rows, normalize, create
from reading_rules import PROOFREAD, revise
from audit_reuse import LANG

OUT = DEST.parent / "VoiceCorrections"
AUDIT = WORK / "audit"


def candidates():
    edits = inventory()
    legacy = {r["ref"]: r["spoken"] for r in rows(AUDIT / "legacy.jsonl")}
    books, flags = set(), set()
    for row, (how, label, spoken) in zip(
        rows(AUDIT / "fields.jsonl"), rows(AUDIT / "expanded.jsonl"), strict=True
    ):
        book, _, _, file, idx, _, text, ref = row
        books.add(book)
        old = edits.get((file, tuple(idx)))
        if old:
            assert old["ref"] == ref and old["text"] == text
            lang, spoken = old["lang"], old["spoken"]
        elif how:
            lang = LANG[label]
        else:
            lang, spoken = "zh", legacy[ref] or text
        if lang != "zh":
            continue
        change = dict(book=book, lang=lang, file=file, idx=idx, text=text, ref=ref)
        if text in PROOFREAD:
            assert idx[-2:] == ["audio", "explanation"]
            flags.add(text)
            change["display"], updated = PROOFREAD[text]
        else:
            updated = revise(book, spoken, text)
        if updated != spoken:
            yield dict(change, spoken=updated, before=spoken)
    assert len(books) == 97 and flags == PROOFREAD.keys()
    for row in rows(WORK / "generated.plan"):
        if row["lang"] != "zh":
            continue
        updated = revise(row["book"], row["spoken"], row["text"])
        if updated != row["spoken"]:
            yield dict(row, before=row["spoken"], spoken=updated)


if __name__ == "__main__" and sys.argv[1] == "plan":
    create("reading", candidates())


def build(folder):
    """Copy the complete set of edits for each affected digest, never a partial lesson."""

    from synthesize import samples
    import numpy as np

    base = sqlite3.connect(f"file:{DEST}/catalog.sqlite?mode=ro", uri=True)
    db = sqlite3.connect(folder / "catalog.sqlite")
    for table in ("clips", "prompts", "revisions"):
        db.execute(
            base.execute(
                "select sql from sqlite_master where name=?", (table,)
            ).fetchone()[0]
        )
    docs, prompts, clips = defaultdict(list), {}, set()
    for row in rows(WORK / "reading.plan"):
        clip = row["id"]
        assert clip == key("zh", row["spoken"])
        clips.add(clip)
        if "idx" in row:
            docs[row["file"]].append(row)
        else:
            label = "zh|" + normalize(row["text"])
            assert prompts.setdefault(label, clip) == clip
    db.executemany("insert into prompts values(?,?)", sorted(prompts.items()))
    extra = 0
    checks = []
    for file, edits in sorted(docs.items()):
        raw = (WORK / "input" / file).read_bytes()
        doc = json.loads(raw)
        digest = signature(raw)
        orig = base.execute(
            "select changes from revisions where id=?", (digest,)
        ).fetchone()
        patches = (
            {tuple(item["path"]): item for item in json.loads(orig[0])} if orig else {}
        )
        for e in edits:
            path = tuple(map(str, e["idx"]))
            value = doc
            for k in e["idx"]:
                value = value[k]
            assert value == e["ref"] and "audio" in path
            if path not in patches:
                extra += 1
            patches[path] = dict(path=path, original=value, clip=e["id"])
            if "display" in e:
                assert path[-2:] == ("audio", "explanation")
                q = doc
                for k in e["idx"][:-2]:
                    q = q[k]
                assert q["explanation"] == e["text"]
                patches[path]["oldExplanation"] = e["text"]
                patches[path]["explanation"] = e["display"]
            checks.append(
                dict(file=file, idx=path, clip=e["id"], display=e.get("display"))
            )
        payload = json.dumps(
            list(patches.values()), ensure_ascii=False, separators=(",", ":")
        ).encode()
        db.execute("insert into revisions values(?,?)", (digest, payload))
    # Decode and check each individual recording before activating the supplement.
    with (folder / "voice-0.csta").open("wb") as out:
        for k in sorted(clips):
            data = media(k).read_bytes()
            pcm = samples(data)
            if not (
                970 < len(data) <= 8388608
                and len(pcm) > 2400
                and np.isfinite(pcm).all()
                and np.max(np.abs(pcm)) > 0.003
            ):
                raise ValueError(k)
            db.execute(
                "insert into clips values(?,?,?,?,?)",
                (k, 0, out.tell(), len(data), signature(data)),
            )
            out.write(data)
        assert out.tell() <= BLOCK
    assert db.execute("pragma integrity_check").fetchone() == ("ok",)
    db.commit()
    db.close()
    base.close()
    (WORK / "reading-checks.json").write_text(
        json.dumps(dict(paths=checks, prompts=prompts, extra=extra), ensure_ascii=False)
    )
    print(
        {
            "files": len(docs),
            "paths": len(checks),
            "prompts": len(prompts),
            "clips": len(clips),
            "texts": sum(bool(c["display"]) for c in checks),
        }
    )


if __name__ == "__main__" and sys.argv[1] == "build":
    import tempfile

    sys.path.insert(0, str(WORK / "py"))
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        build(Path(tmp))
        OUT.mkdir(exist_ok=True)
        for name in ("voice-0.csta", "catalog.sqlite"):
            (Path(tmp) / name).replace(OUT / name)
