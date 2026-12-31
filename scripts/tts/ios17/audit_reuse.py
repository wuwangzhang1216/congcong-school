"""Export stable (voice, utterance) candidates. A ref is only usable if its exact bytes can be copied."""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BASE = ROOT / "dist/ios-audio17"
AUDIT = BASE / "audit"
LANG = {"Chinese": "zh", "English": "en", "zh": "zh", "en": "en"}
PINYIN = re.compile("[āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüɑɡ]")
HAN = re.compile("[一-鿿]")


def rows():
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as hint,
    ):
        for line, tag in zip(src, hint, strict=True):
            yield json.loads(line), json.loads(tag)


def emit(f, row):
    f.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def reusable(subject, spoken, lang):
    if not spoken or lang not in LANG or not re.search("[一-鿿0-9A-Za-z]", spoken):
        return False
    if lang in ("en", "English"):
        return not (
            HAN.search(spoken) or (subject == "chinese" and PINYIN.search(spoken))
        )
    if subject == "english" and not HAN.search(spoken):
        return False
    return True


def main():
    seen = set()
    dest = BASE / "reusable.jsonl"
    with dest.with_suffix(".tmp").open("w") as out:
        for (b, sub, g, n, idx, sc, v, ref), (how, lang, spoken) in rows():
            if (spoken, lang) in seen or not reusable(sub, spoken, lang):
                continue
            seen.add((spoken, lang))
            emit(out, dict(ref=ref, spoken=spoken, lang=LANG[lang], book=b))
    dest.with_suffix(".tmp").replace(dest)
    print("reusable:", len(seen))


if __name__ == "__main__":
    main()
