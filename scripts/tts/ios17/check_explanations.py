"""Flag editorial residue in question sources and in the effective iOS distribution."""

import argparse
import json
import re
import sqlite3
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
RES = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
RISK = re.compile(
    r"更正[:：]|修正(?:计算|题意|题目|选项|逻辑|数据|答案|提示|后[：:]|[：:])|重新(?:设定|命题|出题)"
    r"|[？?]不对|由于系统JSON限制|逻辑已调整|更新答案|[原本]题答案应为|此处按口诀出题"
    r"|换一题[:：]|选项中不存在|选项中没有正确|题目出现笔误|对不起计算错误|修正后的题干"
)


def explanations(obj):
    if isinstance(obj, list):
        for item in obj:
            yield from explanations(item)
    elif isinstance(obj, dict):
        if isinstance(obj.get("explanation"), str):
            yield obj.get("id"), obj["explanation"]
        for key, value in obj.items():
            if key != "audio":
                yield from explanations(value)


def apply_text(raw, obj, db):
    row = db.execute(
        "SELECT changes FROM revisions WHERE id=?", (sha256(raw).hexdigest(),)
    ).fetchone()
    if row:
        for change in json.loads(row[0]):
            if "explanation" not in change:
                continue
            parent = obj
            assert change["path"][-2:] == ["audio", "explanation"]
            for part in change["path"][:-2]:
                parent = parent[int(part)] if isinstance(parent, list) else parent[part]
            assert parent["explanation"] == change["oldExplanation"]
            assert parent["audio"]["explanation"] == change["original"]
            parent["explanation"] = change["explanation"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--ios",
        action="store_true",
        help="Also check prepared iOS lessons and reading material",
    )
    args = parser.parse_args()
    errors = 0
    sets = [("output", sorted((ROOT / "output").glob("*/quizzes/*.json")), None)]
    if args.ios:
        files = sorted((ROOT / "dist/ios-audio17/input/books").rglob("*.json"))
        db = sqlite3.connect(
            f"file:{RES}/VoiceCorrections/catalog.sqlite?mode=ro", uri=True
        )
        sets.append(("iOS", files, db))
    for source, files, db in sets:
        if not files:
            raise RuntimeError(f"Missing {source} inputs")
        count = 0
        for file in files:
            raw = file.read_bytes()
            obj = json.loads(raw)
            if db is not None:
                apply_text(raw, obj, db)
            for qid, text in explanations(obj):
                count += 1
                if RISK.search(text):
                    errors += 1
                    print(file.name, qid, text[:140])
        print(f"{source} checked {len(files)} documents and {count} explanations")
        if db is not None:
            db.close()
    if errors:
        raise SystemExit(f"{errors} explanations need review")


if __name__ == "__main__":
    main()
