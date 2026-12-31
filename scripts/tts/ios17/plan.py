"""Build the iOS offline voice inventory from the effective curriculum and UI texts."""

import hashlib
import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
WORK = ROOT / "dist/ios-audio17"
sys.path.insert(0, str(ROOT / "scripts/tts"))
from math_speech import math_speech
from pinyin_speech import pinyin_speech
from spoken_overrides import chinese_hint

VOICES = {"zh": "zh-CN-XiaoxiaoNeural", "en": "en-US-AnaNeural"}
RATE = "-5%"


def key(lang, spoken):
    return hashlib.sha256(
        json.dumps(
            ["edge", VOICES[lang], RATE, spoken],
            ensure_ascii=False,
            separators=(",", ":"),
        ).encode()
    ).hexdigest()


def normalize(text):
    return " ".join(unicodedata.normalize("NFC", text).split())


def prepare(text, lang, book):
    value = normalize(text)
    if book.startswith("chinese") and (override := chinese_hint(value)):
        return override
    if lang == "en":
        return re.sub(r"_{2,}|[（(]\s*[)）]|□", ", blank, ", value).strip()
    if book.startswith("chinese") and re.search(
        "[a-zāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüɑɡ]", value
    ):
        value = pinyin_speech(value) or value
    value = math_speech(value)
    value = re.sub(r"_{2,}|[（(]\s*[)）]|□", "，空格，", value)
    value = value.translate(str.maketrans("＋－−＝＞＜", "+--=><"))
    value = re.sub(r"(\d+)\s*/\s*(\d+)(?!\s*/\d)", r"\2分之\1", value)
    value = re.sub(r"(\d+(?:\.\d+)?)%", r"百分之\1", value)
    value = re.sub(r"(^|[，,：:=(><])\s*-(?=\d)", r"\1负", value)
    value = re.sub(
        r"[（(]([^()（）]*[+\-×÷=][^()（）]*)[）)]", r"左括号\1右括号", value
    )
    value = value.translate(
        str.maketrans(
            {
                "+": "加",
                "-": "减",
                "×": "乘以",
                "÷": "除以",
                "=": "等于",
                "≠": "不等于",
                "≈": "约等于",
                ">": "大于",
                "<": "小于",
                "≤": "小于或等于",
                "≥": "大于或等于",
                "π": "派",
            }
        )
    )
    return value.replace("，，", "，").strip(" ，")


def rows(file):
    with open(file) as f:
        for line in f:
            yield json.loads(line)


def classroom():
    for f in sorted((WORK / "input/books").glob("*/lessons/*.json")):
        b = f.parents[1].name
        for q in json.loads(f.read_bytes()).get("questions", []):
            if text := q.get("hint"):
                lang = (
                    "zh"
                    if re.search("[一-鿿]", text) or not re.search("[A-Za-z]", text)
                    else "en"
                )
                yield dict(text=text, book=b, reason="hint", lang=lang)


def create(name, source):
    jobs = {}
    with open(WORK / (name + ".plan"), "w") as fp:
        for r in source:
            lang = r["lang"]
            speech = r.get("spoken") or prepare(r["text"], lang, r["book"])
            if not speech:
                raise ValueError(r)
            k = key(lang, speech)
            jobs[k] = {"id": k, "lang": lang, "spoken": speech, "book": r["book"]}
            fp.write(
                json.dumps(dict(r, spoken=speech, id=k), ensure_ascii=False) + "\n"
            )
    with open(WORK / (name + ".jobs"), "w") as fp:

        def rank(x):
            return (
                x["book"]
                not in [
                    "g1up-2026",
                    "g1up",
                    "english-g3up-hujiao-2026",
                    "g3up-beishida-2026",
                ],
                x["book"],
            )

        for r in sorted(jobs.values(), key=rank):
            fp.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(name, len(jobs), sum(len(r["spoken"]) for r in jobs.values()))


if __name__ == "__main__":
    for name in sys.argv[1:]:
        create(name, classroom() if name == "hints" else rows(WORK / (name + ".jsonl")))
