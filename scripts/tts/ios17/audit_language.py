"""Use the exact Luna preprocessing functions. Run in the repository's .venv-luna."""

import collections
import json
import re
import sqlite3
import sys
import time
from audit_inventory import D, R, Q, V, doc, dump


def pack(v):
    return json.dumps(v, ensure_ascii=False, separators=(",", ":"))


# This script is a CLI. Load Luna's own plan.py ahead of ios17/plan.py.
sys.path.insert(0, str(R / "scripts/quiz/luna"))
from companion import speech, SHAPES  # noqa: E402
from reading_edge import read_grid  # noqa: E402


def main():
    st = time.time()
    texts = {}

    def add(j):
        q = j.get("candidate") or {}
        if q.get("spoken") and q.get("question"):
            item = speech(q["spoken"], "question")
            cur = texts.setdefault(
                item["hash"], [item["text"], item["language"], set()]
            )
            cur[2].add(q["question"])

    luna = R / "dist/luna-high"
    db = sqlite3.connect(
        "file:" + str(luna / "standard/standard.sqlite") + "?mode=ro&immutable=1",
        uri=True,
    )
    for r in db.execute("SELECT data from slots"):
        add(json.loads(r[0]))
    db.close()
    for d in [luna, luna / "standard"]:
        for p in d.glob("*/screened.jsonl"):
            for s in p.open():
                add(json.loads(s))
    for line in (luna / "standard/stems-v194/rewritten.jsonl").open():
        add(json.loads(line))
    for row in doc(luna / "standard/stems-v194/display-edits.json"):
        if row["changes"].get("spoken"):
            add(dict(candidate=row["changes"]))
    for row in doc(R / "dist/ios-sync/fix-speech.json"):
        texts.setdefault(row["hash"], [row["text"], row["language"], set()])[2].add(
            row["text"]
        )
    print("loaded", len(texts), time.time() - st, flush=True)
    patch = {
        z["value"]: (z["spoken"], z["language"])
        for f in ["patches", "legacy"]
        for z in doc(V / (f + ".json"))
    }
    isu = {
        "/audio/" + z["audio_rel"]: (z["text"], z["language"])
        for z in doc(Q / "voices.json").values()
    }
    print("patch", len(patch), len(isu), flush=True)
    cnt = collections.Counter()
    missing = collections.Counter()
    examples = {}
    diff = []
    lang = collections.Counter()
    with (D / "fields.jsonl").open() as stream, (D / "expanded.jsonl").open("w") as out:
        for s in stream:
            b, sub, g, n, idx, sc, v, m = json.loads(s)
            h = m.split("/")[-1].split(".")[0]
            i = idx.index("audio")
            f = idx[i + 1] if len(idx) > i + 1 else "sentence"
            key = sub + "/" + sc + "/" + f + "/" + str(len(h))
            method = ""
            spoken = ""
            language = ""
            if m in patch:
                spoken, language = patch[m]
                method = "patch"
            elif m in isu:
                spoken, language = isu[m]
                method = "issue78"
            elif h in texts:
                spoken, language, qs = texts[h]
                method = "luna"
                if v not in qs and sc == "lesson" and f == "question":
                    diff.append([b, n, idx, v, spoken, list(qs)[:2]])
            elif len(h) == 64:
                w = v
                if sc == "stories":
                    if sub == "math":
                        w = read_grid(v)
                    if sub == "english" and not re.search("[一-鿿]", w):
                        w = re.sub(r"_{2,}", ", blank, ", w)
                for t, a in [
                    (
                        SHAPES.get(w, w),
                        "stem" if f == "question" and sc == "stories" else f,
                    ),
                    (v, "question"),
                ]:
                    j = speech(t, a, sub, g)
                    if j["hash"] == h:
                        spoken, language, method = j["text"], j["language"], "computed"
                        break
            if not method:
                missing[key] += 1
                arr = examples.setdefault(key, [])
                if len(arr) < 2:
                    arr.append([v[:145], m])
            cnt[method] += 1
            lang[sub + "/" + sc + "/" + language] += 1
            out.write(pack([method, language, spoken]) + "\n")
    print("done", cnt, "elapsed", time.time() - st, "diff", len(diff), flush=True)
    dump(
        "expanded.json",
        dict(methods=cnt, missing=missing, examples=examples, diff=diff, language=lang),
    )


if __name__ == "__main__":
    main()
