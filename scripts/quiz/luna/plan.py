"""Offline compiler. No credentials, uploads or mutations of the source lessons."""
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
import json
import re
import tiktoken

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
DATA = ROOT / "apps/web/public/data"
OUT = ROOT / "dist/luna-high"
MODEL = "gpt-6-luna"
EFFORT = "high"
# Integer units: one unit = $0.00000005. One output token costs five units.
USD = 20_000_000
LIMIT = 95 * USD
# Keep the four benchmark lessons stable when instructions change.
BENCH = {"g1up-54-qingdao-u2-kp3", "chinese-g1down-u5-kp2", "english-g3up-u1-kp14", "science-g1up-u2-kp9"}
TYPES = "choice true_false calculation fill_blank fill_blank_text matching word_order".split()
TEXT = {"type": "string"}
FIELDS = {
    "slot": {"type": "integer"},
    "action": {"type": "string", "enum": ["rewrite", "keep", "review"]},
    "type": {"type": "string", "enum": TYPES},
    "options": {"type": "array", "items": TEXT},
    **dict.fromkeys("question answer explanation hint spoken reason".split(), TEXT),
}


def obj(props):
    return dict(type="object", properties=props, required=list(props), additionalProperties=False)


SCHEMA = obj({"items": {"type": "array", "items": obj(FIELDS)}})


def pack(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def digest(data):
    return sha256(data).hexdigest()


def evidence(passages, lesson):
    # Strict, same-book references only. Never attach images, URLs or whole books.
    context = pack([lesson["title"], lesson["knowledge"] and lesson["knowledge"].get("point"),
                    *[q["question"] for q in lesson["questions"]]])
    titles = set(re.findall(r"《([^》]+)》", context)) | {lesson["title"]}
    matched = []
    for item in passages:
        if item["title"] not in titles:
            continue
        lines = [row["text"] for row in item.get("sentences", []) if row.get("text")]
        if lines:
            matched.append(dict(title=item["title"], source_id=item["id"],
                                excerpt=" ".join(lines)[:700]))
    return matched[:3]


def source(book, outline, lesson, passages):
    unit = next((u for u in outline["units"] if u["unit_number"] == lesson["unitNumber"]), {})
    points = unit.get("knowledge_points", [])
    idx = lesson["kpIndex"]
    refs = points[idx:idx+1] if isinstance(idx, int) and 0 <= idx < len(points) else points
    return {
        "book": {k: book[k] for k in ("id", "fullName", "subject", "grade", "semester",
                                     "schoolSystem", "editionLabel", "publisherLabel") if k in book},
        "lesson": {k: lesson[k] for k in ("id", "unitTitle", "title", "unitNumber")},
        "outline": refs,
        "passages": evidence(passages, lesson),
        "knowledge": {k: v for k, v in (lesson["knowledge"] or {}).items() if k != "audio"},
        "original": [dict(slot=i, **{k: v for k, v in q.items() if k != "audio"})
                     for i, q in enumerate(lesson["questions"], 1)],
    }


def request(ref, instruction):
    body = dict(model=MODEL, store=False, reasoning={"effort": EFFORT},
                instructions=instruction, input=pack(ref),
                max_output_tokens=5000 + 3000 * len(ref["original"]),
                text={"format": dict(type="json_schema", name="lesson", strict=True, schema=SCHEMA)})
    return dict(custom_id=digest(pack(body).encode())[:32], method="POST", url="/v1/responses", body=body)


def reserve(req):
    # Conservative envelope for input including instructions/schema and framing.
    size = len(pack(req).encode()) + 4096
    cap = req["body"]["max_output_tokens"]
    if size + cap > 200_000 or not 0 < cap <= 128_000:
        raise ValueError("Request exceeds short-context guard")
    return size + 5 * cap


def compile_plan():
    enc = tiktoken.get_encoding("o200k_base")  # proxy only, actual usage comes from Responses
    instructions = (HERE / "instructions.md").read_text()
    by_subject = read(HERE / "subjects.json")
    groups, counts, seen = defaultdict(list), Counter(), set()
    for book in read(DATA / "index.json")["books"]:
        folder = DATA / "books" / book["id"]
        outline = read(folder / "outline.json")
        subject = book["subject"]
        path = folder / "passages.json"
        passages = read(path)["passages"] if path.exists() else []
        files = sorted((folder / "lessons").glob("*.json"))
        if not files:
            raise ValueError(folder)
        for file in files:
            lesson = read(file)
            if lesson["bookId"] != book["id"] or not lesson["questions"]:
                raise ValueError(file)
            ref = source(book, outline, lesson, passages)
            req = request(ref, instructions + "\n" + by_subject[subject])
            uid = req["custom_id"]
            if uid in seen:
                raise ValueError("Duplicate lesson " + uid)
            seen.add(uid)
            groups[subject].append((book["grade"], lesson["knowledge"] is None, req))
            counts.update(q["type"] for q in ref["original"])
    pilot, rest = [], []
    for group in groups.values():
        group.sort(key=lambda row: digest(pack(json.loads(row[2]["body"]["input"])["lesson"]).encode()))
        index = next(i for i, row in enumerate(group)
                     if json.loads(row[2]["body"]["input"])["lesson"]["id"] in BENCH)
        pilot.append(group.pop(index)[2])
        for grade, exam in [(3, False), (5, False), (6, True)]:
            i = min(range(len(group)), key=lambda j: (group[j][1] != exam, abs(group[j][0]-grade)))
            pilot.append(group.pop(i)[2])
        rest.extend(row[2] for row in group)
    OUT.mkdir(parents=True, exist_ok=True)
    batches = []
    for n, chunk in enumerate([pilot] + [rest[i:i+200] for i in range(0, len(rest), 200)]):
        lines = [pack(r) for r in chunk]
        blob = ("\n".join(lines) + "\n").encode()
        fingerprint = digest(blob)
        name = ("pilot" if not n else f"part-{n:03}") + "-" + fingerprint[:12] + ".jsonl"
        tokens = sum(len(enc.encode_ordinary(line)) for line in lines)
        batches.append(dict(file=name, sha256=fingerprint, requests=len(chunk),
                            questions=sum(len(json.loads(r["body"]["input"])["original"]) for r in chunk),
                            input_est=tokens, output_cap=sum(r["body"]["max_output_tokens"] for r in chunk),
                            units=sum(map(reserve, chunk))))
        if len(blob) > 180_000_000:
            raise ValueError("Oversize shard")
        (OUT / name).write_bytes(blob)
    total = {k: sum(b[k] for b in batches) for k in ("requests","questions","input_est","output_cap","units")}
    if total["units"] > LIMIT:
        raise ValueError("Over budget. No submission plan issued.")
    plan = dict(model=MODEL, effort=EFFORT, source_types=counts, total=total, batches=batches)
    (OUT / "plan.json").write_text(json.dumps(plan, indent=2))
    sample = next(r["body"] for r in pilot if json.loads(r["body"]["input"])["book"]["subject"] == "math")
    sample["input"] = json.loads(sample["input"])
    (OUT / "preview.json").write_text(json.dumps(sample, ensure_ascii=False, indent=2))
    print(total, "USD reserved", total["units"]/USD, "pilot", batches[0])


if __name__ == "__main__":
    compile_plan()
