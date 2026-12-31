"""Quarantine uncertain questions. Never overwrite the textbook or release candidates."""

import json
import re
from collections import Counter, defaultdict
from plan import OUT, read, pack, DATA
from corrections import FIXES
from validate import parse, audit
from second_pass import decode
from jsonschema import ValidationError


def fix_mapping(q):
    if (
        q["type"] == "matching"
        and q["action"] == "rewrite"
        and re.fullmatch(r"A-[5-8],B-[5-8],C-[5-8],D-[5-8]", q["answer"])
    ):
        if len(set(re.findall("[5-8]", q["answer"]))) == 4:
            q["answer"] = re.sub("[5-8]", lambda m: str(int(m[0]) - 4), q["answer"])


def check_lesson(ref, raw, blind):
    items = parse(raw)
    answers = decode(blind)
    expected = list(range(1, len(ref["original"]) + 1))
    if [i["slot"] for i in items] != expected or [
        a["slot"] for a in answers
    ] != expected:
        raise ValueError("missing or reordered question")
    out = []
    for q, old, a in zip(items, ref["original"], answers):
        previous = q["answer"]
        fix_mapping(q)
        errors = []
        if a["risk"] != "ok":
            errors.append(a["risk"])
        if q["answer"].strip() != a["answer"].strip():
            errors.append("disagree")
        if q["action"] == "review":
            errors.append("source_review")
        # These slots cannot be overlaid by materialize.snapshot. Isolate them
        # before speech or repair so a protected slot cannot hold an entire pack.
        if "numberTask" in old:
            errors.append("protected_interaction")
        if q["action"] == "keep" and (ref["lesson"]["id"], old.get("id")) in FIXES:
            errors.append("corrected_original")
        # Normalize the slot only for reusing the structural check on one question.
        single = dict(ref, original=[old])
        message = {
            "status": "completed",
            "output": [
                {
                    "type": "message",
                    "content": [
                        {
                            "type": "output_text",
                            "text": pack({"items": [dict(q, slot=1)]}),
                        }
                    ],
                }
            ],
        }
        try:
            audit(single, message)
        except ValueError as exc:
            errors.append(str(exc))
        if ref["book"]["grade"] <= 2 and q["type"] == "fill_blank_text":
            errors.append("early_typing")
        if q["type"] == "word_order" and any("," in t for t in q["options"]):
            errors.append("delimiter")
        if q["type"] == "matching" and any(len(t) > 18 for t in q["options"]):
            errors.append("long_tiles")
        if (
            q["type"] == "fill_blank_text"
            and re.search(r"[（(]只填一个字[）)]|只填一个字[。；]", q["question"])
            and len(q["answer"]) != 1
        ):
            errors.append("length")
        if q["type"] == "matching" and set(t.lower() for t in q["options"]) >= {
            "hello",
            "hi",
        }:
            errors.append("synonyms")
        if q["type"] == "choice" and q["answer"] in q["options"]:
            errors.append("ambiguous_label")
        out.append(
            dict(
                slot=q["slot"],
                original_answer=previous,
                verdict=a,
                errors=errors,
                candidate={**old, **q},
            )
        )
    seen = set()
    run = 0
    for entry in out:
        q = entry["candidate"]
        identity = (q["question"].strip(), tuple(sorted(q["options"])))
        if identity in seen:
            entry["errors"].append("duplicate")
        seen.add(identity)
        run = (
            run + 1
            if q["type"] in ["choice", "true_false"] and "numberTask" not in q
            else 0
        )
        if run > 2:
            entry["errors"].append("consecutive")
    if len({x["type"] for x in items}) < 3 or sum(
        x["type"] in ("choice", "true_false") and "numberTask" not in y
        for x, y in zip(items, ref["original"])
    ) * 2 > len(items):
        for entry in out:
            entry["errors"].append("mix")
    return out


def grade_batch(folder, reqs, checks):
    kinds = defaultdict(Counter)
    issues = Counter()
    records = []
    missing = {}
    completed = set()
    for line in (folder / "output.jsonl").read_text().splitlines():
        r = json.loads(line)
        uid = r["custom_id"]
        if uid in completed or uid not in reqs:
            raise ValueError("Unexpected or duplicate ID")
        completed.add(uid)
        ref = json.loads(reqs[uid]["body"]["input"])
        try:
            rows = check_lesson(ref, r["response"]["body"], checks[uid])
        except (ValueError, KeyError, TypeError, ValidationError) as e:
            missing[uid] = type(e).__name__
            continue
        lesson = ref["lesson"]["id"]
        baseline = read(
            DATA / "books" / ref["book"]["id"] / "lessons" / (lesson + ".json")
        )["questions"]
        for row in rows:
            q = row["candidate"]
            if any(
                old["id"] != q["id"]
                and (q["question"], q["options"]) == (old["question"], old["options"])
                for old in baseline
            ):
                row["errors"].append("duplicate_baseline")
            row.update(
                book=ref["book"]["id"],
                lesson=ref["lesson"]["id"],
                subject=ref["book"]["subject"],
                grade=ref["book"]["grade"],
            )
            issues.update(row["errors"])
            q = row["candidate"]
            c = kinds[q["type"]]
            c["n"] += 1
            c["raw_agreement"] += int(
                row["original_answer"] == row["verdict"]["answer"]
            )
            c["pass"] += int(not row["errors"])
            records.append(row)
    for uid in reqs.keys() - completed:
        missing[uid] = "missing"
    total = sum(c["n"] for c in kinds.values())
    ok = sum(c["pass"] for c in kinds.values())
    summary = dict(
        screened=total, passed=ok, missing_lessons=missing, issues=issues, types=kinds
    )
    for name, keep in [("screened", True), ("quarantine", False)]:
        (folder / (name + ".jsonl")).write_text(
            "".join(pack(r) + "\n" for r in records if bool(r["errors"]) != keep)
        )
    temp = folder / "quality.tmp"
    temp.write_text(json.dumps(summary, ensure_ascii=False, indent=2))
    temp.replace(folder / "quality.json")
    return summary


if __name__ == "__main__":
    from batch import load_batch, ledger, ROOT

    db = ledger(ROOT / ".git" / "luna-usage.sqlite")
    b = read(OUT / "plan.json")["batches"][0]
    _, reqs = load_batch(b, for_submit=False)
    folder = (
        OUT
        / db.execute("SELECT id FROM jobs WHERE hash=?", (b["sha256"],)).fetchone()[0]
    )
    checks = {uid: read(folder / ("blind-" + uid + ".json")) for uid in reqs}
    print(grade_batch(folder, reqs, checks))
