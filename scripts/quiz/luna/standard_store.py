"""Durable, per-slot handoff for direct Luna generation. No semantic review."""

import fcntl
import re
import json
import os
import sqlite3
from collections import Counter
from jsonschema import ValidationError
from plan import OUT, DATA, MODEL, SCHEMA, pack, read, digest, reserve
from quality import fix_mapping
from corrections import FIXES
from validate import parse, check_answer

D = OUT / "standard"


def lock(name):
    D.mkdir(exist_ok=True)
    handle = (D / (name + ".lock")).open("a")
    fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    return handle


def durable(path, data):
    tmp = path.with_suffix(".partial")
    with tmp.open("wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    tmp.replace(path)


def connect(path=D / "standard.sqlite"):
    db = sqlite3.connect(path, timeout=60)
    db.executescript("""
    PRAGMA journal_mode=WAL;
    PRAGMA synchronous=FULL;
    CREATE TABLE IF NOT EXISTS calls(
      uid TEXT PRIMARY KEY, job TEXT, kind TEXT, state TEXT, n INTEGER,
      cost INTEGER DEFAULT 0, tokens INTEGER DEFAULT 0, details TEXT, usd_est_nano INTEGER DEFAULT 0);
    CREATE TABLE IF NOT EXISTS slots(
      book TEXT,lesson TEXT,slot INTEGER, uid TEXT, data TEXT,
      PRIMARY KEY(book,lesson,slot));
    CREATE TABLE IF NOT EXISTS skipped(uid TEXT, slot INTEGER, reason TEXT, PRIMARY KEY(uid,slot));
    """)
    return db


def manifest(x):
    path = OUT / x["file"]
    raw = path.read_bytes()
    if digest(raw) != x["sha"] or path.parent != OUT:
        raise ValueError("changed manifest")
    all_reqs = {}
    for line in raw.splitlines():
        req = json.loads(line)
        b = req["body"]
        uid = req["custom_id"]
        if not (
            uid == digest(pack(b).encode())[:32]
            and uid not in all_reqs
            and req["method"] == "POST"
            and req["url"] == "/v1/responses"
            and b["model"] == MODEL == "gpt-6-luna"
            and b["store"] is False
            and b["reasoning"] == {"effort": "high"}
            and b["text"]["format"]
            == dict(type="json_schema", name="lesson", strict=True, schema=SCHEMA)
            and set(b)
            == {
                "model",
                "store",
                "reasoning",
                "input",
                "text",
                "instructions",
                "max_output_tokens",
            }
        ):
            raise ValueError("request guard " + uid)
        reserve(req)
        all_reqs[uid] = req
    return all_reqs


def outputs(path):
    rows = {}
    with path.open() as f:
        for line in f:
            item = json.loads(line)
            if item["custom_id"] in rows:
                raise ValueError("duplicate response")
            rows[item["custom_id"]] = item
    return rows


def mapping(req):
    ref = json.loads(req["body"]["input"])
    book = ref["book"]["id"]
    lesson = ref["lesson"]["id"]
    src = ref["original"]
    positions = ref.get("repair", {}).get("positions", list(range(1, len(src) + 1)))
    doc = read(DATA / "books" / book / "lessons" / (lesson + ".json"))
    if (
        doc["bookId"] != book
        or doc["id"] != lesson
        or len(positions) != len(src)
        or len(set(positions)) != len(src)
        or any(
            s < 1 or doc["questions"][s - 1]["id"] != q["id"]
            for s, q in zip(positions, src)
        )
    ):
        raise ValueError("slot mismatch " + lesson)
    return ref, book, lesson, positions


def normalize(q):
    """Preserve answer identity when converting equivalent wire representations."""
    opt = q["options"]
    ans = q["answer"]
    if (
        q["type"] == "choice"
        and ans not in ("A", "B", "C", "D")
        and 3 <= len(opt) <= 4
        and opt.count(ans) == 1
    ):
        q["answer"] = "ABCD"[opt.index(ans)]
    if q["type"] in ("fill_blank", "calculation") and re.fullmatch(
        r"\+[0-9]+(?:\.[0-9]+)?", ans
    ):
        q["answer"] = ans[1:]
    if q["action"] == "rewrite":
        fix_mapping(q)
        if (
            q["type"] == "matching"
            and len(opt) == 8
            and q["answer"] == "A-1,B-2,C-3,D-4"
        ):
            q["options"] = opt[:4] + opt[5:] + opt[4:5]
            q["answer"] = "A-4,B-1,C-2,D-3"
        if q["type"] == "word_order" and ans.split(",") == opt:
            q["options"] = opt[1:] + opt[:1]


def playable(q):
    """Use the same case-sensitive option identity and label precedence as iOS."""
    if check_answer(q):
        return True
    opts = q["options"]
    if not all(o.strip() for o in opts) or len(set(o.strip() for o in opts)) != len(
        opts
    ):
        return False
    if (
        q["type"] == "choice"
        and 3 <= len(opts) <= 4
        and q["answer"] in list("ABCD"[: len(opts)])
    ):
        # iOS matches the option text before looking up a letter. The wire
        # schema uses labels, so convert a colliding label to the exact answer.
        if any(o.strip().upper() == q["answer"] for o in opts):
            q["answer"] = opts["ABCD".index(q["answer"])]
        return True
    if q["type"] == "word_order" and 3 <= len(opts) <= 7:
        words = q["answer"].split(",")
        return words != opts and Counter(words) == Counter(opts)
    return False


def slot_map(items, positions, repair):
    counts = Counter(q["slot"] for q in items)
    by_slot = {q["slot"]: q for q in items if counts[q["slot"]] == 1}
    if not repair:
        return by_slot
    # Use one coordinate system for the entire response. Never infer it per item.
    if counts == Counter(positions):
        return {i: by_slot[s] for i, s in enumerate(positions, 1)}
    if counts == Counter(range(1, len(positions) + 1)):
        return by_slot
    return {}


def accept(db, req, raw, only=None):
    uid = req["custom_id"]
    ref, b, lesson_id, positions = mapping(req)
    try:
        items = parse(raw)
    except (ValidationError, ValueError, KeyError, TypeError):
        items = []
    by_slot = slot_map(items, positions, "repair" in ref)
    for i, (s, old) in enumerate(zip(positions, ref["original"]), 1):
        if only is not None and s not in only:
            continue
        q = by_slot.get(i)
        if q:
            normalize(q)
        reason = None
        if not q:
            reason = "missing or ambiguous slot"
        elif q["action"] == "review" or not all(
            q[k].strip() for k in ("question", "answer", "spoken", "explanation")
        ):
            reason = "no usable question"
        elif "numberTask" in old or (
            (lesson_id, old["id"]) in FIXES and q["action"] == "keep"
        ):
            reason = "protected original"
        elif q["action"] == "keep" and any(
            q[k] != old[k]
            for k in ("question", "type", "options", "answer", "explanation")
        ):
            if playable(q):
                q["action"] = "rewrite"
            else:
                reason = "inconsistent keep"
        elif q["action"] != "keep" and not playable(q):
            reason = "unplayable answer"
        if reason:
            db.execute("INSERT INTO skipped VALUES (?,?,?)", (uid, s, reason))
            continue
        row = dict(
            book=b,
            lesson=lesson_id,
            slot=s,
            grade=ref["book"]["grade"],
            subject=ref["book"]["subject"],
            candidate={**old, **q, "slot": s},
        )
        db.execute(
            "INSERT INTO slots VALUES(?,?,?,?,?)", (b, lesson_id, s, uid, pack(row))
        )


def import_paid(db):
    for job, x in read(D / "roots.json").items():
        if (
            "/" in x["file"]
            or x["file"].startswith("repair-")
            or (OUT / job / "quality.json").exists()
        ):
            continue
        if db.execute("SELECT 1 FROM calls WHERE job=?", (job,)).fetchone():
            continue
        path = OUT / job / "output.jsonl"
        if not path.is_file() or read(D / job / "status.json")["status"] != "completed":
            continue
        reqs = manifest(x)
        results = outputs(path)
        if results.keys() != reqs.keys():
            raise ValueError("inconsistent batch " + job)
        with db:
            for uid, r in reqs.items():
                n = len(json.loads(r["body"]["input"])["original"])
                db.execute(
                    "INSERT INTO calls(uid,job,kind,state,n) VALUES(?,?,?,?,?)",
                    (uid, job, "batch", "received", n),
                )
                accept(db, r, results[uid]["response"]["body"])
        print(
            x["file"],
            db.execute("select count(*) from slots").fetchone()[0],
            flush=True,
        )


if __name__ == "__main__":
    _guard = lock("standard")
    import_paid(connect())
