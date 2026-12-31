"""Stage reviewed fixes and Edge recordings. Commit only after validating all audio."""

import asyncio, json, re, shutil, sys
from pathlib import Path
from companion import (
    ROOT,
    MEDIA,
    WORK,
    speech,
    create,
    RequestLimiter,
    digest,
    math_speech,
)
from corrections import FIXES

PUBLIC = ROOT / "apps/web/public"
EXTRA = {
    (lesson, i): field
    for lesson, i, field in [
        ("english-g5down-u4-kp2", 33, "explanation"),
        ("g3up-54-qingdao-u104-kp13", 1040073, "question"),
        ("science-g5up-u3-kp2", 25, "question"),
    ]
}
MARKS = {
    "=": "等于号",
    "≠": "不等于号",
    "≥": "大于或等于号",
    ">": "大于号",
    "<": "小于号",
}


def spoken(s):
    s = re.sub(r"^[A-D][.、]\s*", "", s)
    s = MARKS.get(s, s).replace("It's on March 3rd.", "It's on March third.")
    s = re.sub(r"_{2,}", "空格", s)
    s = math_speech(s)
    for a, b in [
        (r"\times", "乘以"),
        (r"\div", "除以"),
        ("○", "圆圈"),
        ("□", "方框"),
        ("×", "乘以"),
        ("÷", "除以"),
        ("＝", "等于"),
        ("＋", "加"),
        ("－", "减"),
        ("=", "等于"),
        ("+", "加"),
    ]:
        s = s.replace(a, b)
    if "\\" in s:
        raise ValueError(s)
    return s


async def main():
    queue, changes, docs, touched = {}, [], {}, set()
    identities = json.loads(
        Path(__file__).with_name("correction-keys.json").read_bytes()
    )
    WORK.mkdir(parents=True, exist_ok=True)
    for path in sorted((PUBLIC / "data/books").glob("*/lessons/*.json")):
        if path.stem not in identities:
            continue
        doc = json.loads(path.read_bytes())
        items = [{k: v for k, v in q.items() if k != "audio"} for q in doc["questions"]]
        key = digest(json.dumps(items, sort_keys=True, ensure_ascii=False).encode())
        if key not in identities[path.stem]:
            raise ValueError(f"Unrecognized lesson revision: {path.stem}")
        for n, q in enumerate(doc["questions"]):
            key = (path.stem, q["id"])
            edits = FIXES.get(key, {})
            for field, value in edits.items():
                if field == "options":
                    for i, v in value.items():
                        q["options"][i] = v
                else:
                    q[field] = value
            if key in FIXES or key in EXTRA:
                touched.add(key)
            fields = [("question", None), ("explanation", None)] + [
                ("options", j) for j in range(len(q["options"]))
            ]
            for field, j in fields:
                val = q[field] if j is None else q[field][j]
                affected = (
                    field in edits and (j is None or j in edits[field])
                ) or EXTRA.get(key) == field
                if not affected and not (
                    path.stem.startswith("g")
                    and field != "explanation"
                    and r"\times" in val
                    and "$" not in val
                    and r"\(" not in val
                ):
                    continue
                t = spoken(val)
                if t == "5 乘以 9 等于 ?":
                    t = "五乘以九等于多少？"
                item = speech(t, "question")
                queue[item["hash"]] = item
                changes.append((q, field, j, item, key))
                docs[path] = doc
            if "options" in edits and (
                len(set(q["options"])) != len(q["options"])
                or (
                    q["answer"] not in q["options"]
                    and q["answer"] not in ["A", "B", "C", "D"]
                )
            ):
                raise ValueError(key)
    if touched != FIXES.keys() | EXTRA.keys():
        raise ValueError((FIXES.keys() | EXTRA.keys()) - touched)
    print(len(docs), len(touched), len(changes), len(queue), flush=True)
    backup = WORK / "baseline"
    (WORK / "fix-speech.json").write_text(
        json.dumps(list(queue.values()), ensure_ascii=False, indent=1)
    )
    if "--apply" not in sys.argv:
        return
    limiter = RequestLimiter(2)
    sem = asyncio.Semaphore(4)

    async def synth(item):
        async with sem:
            if not await create(item, limiter):
                raise ValueError(item["text"])

    await asyncio.gather(*(synth(i) for i in queue.values()))
    for q, field, j, item, key in changes:
        file = MEDIA / item["audio_rel"]
        rel = (
            "audio/"
            + item["audio_rel"][:-4]
            + ".edge-"
            + digest(file.read_bytes())[:12]
            + ".mp3"
        )
        dest = PUBLIC / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        if not dest.exists():
            shutil.copyfile(file, dest)
        if file.read_bytes() != dest.read_bytes():
            raise ValueError(rel)
        if j is None:
            q["audio"][field] = "/" + rel
        else:
            q["audio"][field][j] = "/" + rel
    for path, doc in docs.items():
        original = backup / path.relative_to(PUBLIC)
        original.parent.mkdir(parents=True, exist_ok=True)
        if not original.exists():
            shutil.copyfile(path, original)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        tmp.replace(path)
    print(
        "corrected",
        len(FIXES),
        "questions, revoiced",
        len(set(k for *_, k in changes)),
        "questions",
    )


if __name__ == "__main__":
    asyncio.run(main())
