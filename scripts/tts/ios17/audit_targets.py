"""Resolve each reference in context. Write changes by field, never a global path substitution."""

from collections import Counter, defaultdict
from functools import lru_cache
import json
import re
from audit_reuse import AUDIT, BASE, LANG, PINYIN, HAN, emit
from plan import normalize, prepare, VOICES
from audit_pinyin import pronounce

PHONES = {
    "/æ/": "The short a sound in cat.",
    "/ð/": "The voiced th sound in this.",
    "/ɑː/": "The ah sound in father.",
    "/ɔː/": "The aw sound in saw.",
    "/ɪ/": "The short i sound in sit.",
    "/ʊ/": "The short oo sound in book.",
    "/θ/": "The th sound in thin.",
}
UNITS = {
    "cm": "厘米",
    "dm": "分米",
    "mm": "毫米",
    "km": "千米",
    "m": "米",
    "g": "克",
    "kg": "千克",
    "t": "吨",
    "m²": "平方米",
    "dm²": "平方分米",
    "cm²": "平方厘米",
    "L": "升",
    "h": "小时",
    "s": "秒",
}


@lru_cache(maxsize=4)
def document(name):
    return json.loads((BASE / "input" / name).read_bytes())


def question(n, idx):
    doc = document(n)
    for k in idx[: idx.index("audio")]:
        doc = doc[k]
    return doc.get("question", "")


def phonetic(v):
    return pronounce(v).replace("+", "加").replace("＋", "加")


def english(v):
    if v in PHONES:
        return PHONES[v]
    if re.fullmatch(r"[12]-[12]", v):
        return v.replace("-", " dash ")
    return prepare(v, "en", "english").replace("−", " minus ").replace("+", " plus ")


def math_symbol(v, stem):
    if v in UNITS and (
        len(v) > 1
        or re.search("单位|符号|米|克|升|吨|秒|小时|长度|质量|重量|时间|面积", stem)
    ):
        return UNITS[v]
    if re.fullmatch(r"\d+\s*ml", v):
        return re.sub(r"\s*ml", "毫升", v)
    if re.fullmatch("[A-Z](-[A-Z])+", v):
        return v.replace("-", "，")
    if re.fullmatch("[A-Z]+", v):
        return "，".join(v)
    if v == "M+":
        return "M 加"
    if v == "a/b":
        return "b 分之 a"
    v = (
        v.replace("∠", "角")
        .replace("△", "三角形")
        .replace("′", "撇")
        .replace("²", "的平方")
        .replace("³", "的立方")
    )
    v = re.sub("[A-Z]{2,}", lambda m: "，".join(m.group()), v)
    v = re.sub(r"(?<=[a-z])(?=[a-z])", "乘以", v)
    return prepare(v, "zh", "math")


def revised(b, sub, n, idx, sc, v, spoken, lang):
    if sub == "chinese" and (lang == "en" or PINYIN.search(spoken)):
        s = phonetic(spoken)
        if lang == "en" and re.fullmatch("[A-Z]+", spoken):
            return "zh", "，".join(spoken), "语文音序或字形模式"
        if lang == "en" or s != spoken:
            return "zh", s, "语文拼音"
    if sub == "english" and lang == "zh" and not HAN.search(spoken):
        if spoken in PHONES:
            return "en", PHONES[spoken], "英语音标"
        stem = question(n, idx)
        if (
            re.fullmatch("[1-4]", spoken)
            and HAN.search(stem)
            and re.search("编号|序号|中文|位置|右列|右边|顺序|足球|游泳", stem)
        ):
            return None
        return "en", english(spoken), "英语数字、时间或运算"
    if sub in ("math", "science") and lang == "en":
        return "zh", math_symbol(v, question(n, idx)), "数学科学符号或单位"
    return None


def legacy_language(sub, v):
    if sub == "english" and not HAN.search(v):
        return "en"
    return "zh"


def legacy_spoken(b, sub, v, lang):
    v = v.replace("㘗", "区")
    if v.startswith("3 " + chr(92) + "text{"):
        return "三的倍数，意味着各位数字之和除以三，结果是整数"
    if chr(92) in v:
        v = (
            v.replace("$", "")
            .replace(r"\times", "乘以")
            .replace(r"\pm", "加或减")
            .replace(r"\%", "%")
        )
        v = re.sub(r"\\frac\{([^}]+)\}\{([^}]+)\}", r"，\2分之\1，", v)
        v = re.sub(r"(?<=[abc])(?=[bd])", "乘以", v)
    if sub == "chinese" and PINYIN.search(v):
        v = phonetic(v)
    if lang == "en":
        return english(v)
    if sub == "math":
        return prepare(v, lang, b)
    v = re.sub("_{2,}", "，空格，", v)
    return normalize(
        v.translate(
            str.maketrans(
                {
                    "+": "加",
                    "＋": "加",
                    "＝": "等于",
                    "=": "等于",
                    "×": "乘以",
                    "÷": "除以",
                }
            )
        )
    )


def old(b, sub, v, ref, rec, score):
    lang = legacy_language(sub, v)
    s = legacy_spoken(b, sub, v, lang)
    if rec is None:
        return lang, s, "缺少原口播记录"
    voices = rec["voices"]
    if VOICES[lang] not in voices:
        return lang, s, "旧音色不同" if voices else "无可核实的音色凭据"
    if not rec["sourceHashMatches"]:
        return lang, s, "原文哈希不同"
    if score < 0.85:
        return lang, s, "原始音频波形待核"
    if ".pinyin-" in ref and rec["spoken"]:
        return None
    if len(voices) > 1 and lang == "zh" and re.search("[A-Za-z]", v):
        return lang, s, "混合语言音色待核"
    if sub == "chinese" and PINYIN.search(v):
        return lang, s, "旧语文拼音"
    if sub == "math" and re.search(r"[÷×+＋－−=＝><≥≤≠π$\\㎝_□]|\d\s*[-/]", v):
        return lang, s, "旧数学符号"
    return None


def main():
    legacy = {x["ref"]: x for x in map(json.loads, (AUDIT / "legacy.jsonl").open())}
    pcm = dict(map(json.loads, (AUDIT / "pcm.jsonl").open()))
    assert len(legacy) == 49511 and len(pcm) == 27789
    dest = BASE / "existing.jsonl"
    totals = Counter()
    jobs = set()
    books = set()
    samples = defaultdict(list)
    candidates = {}
    source = Counter()
    byref = defaultdict(set)
    unresolved = 0
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
        dest.with_suffix(".tmp").open("w") as fp,
    ):
        for line, tag in zip(src, tags, strict=True):
            b, sub, g, n, idx, sc, v, ref = json.loads(line)
            how, language, spoken = json.loads(tag)
            source[how] += 1
            if how:
                lang = LANG[language]
                choice = revised(b, sub, n, idx, sc, v, spoken, lang)
            else:
                lang = legacy_language(sub, v)
                spoken = legacy_spoken(b, sub, v, lang)
                choice = old(b, sub, v, ref, legacy.get(ref), pcm.get(ref, 0))
            if not choice:
                byref[ref].add((lang, spoken))
                if not how and ".pinyin-" not in ref and spoken == normalize(v):
                    candidates.setdefault(
                        (lang, spoken), dict(ref=ref, book=b, lang=lang, spoken=spoken)
                    )
                continue
            lang, s, reason = choice
            s = normalize(s)
            if not s or not re.search("[一-鿿0-9A-Za-z]", s):
                if s in ("（ ）", "（）"):
                    s = "左括号，右括号"
                else:
                    unresolved += 1
                    print("symbol", ref, v, repr(s))
                    continue
            row = dict(
                book=b,
                file=n,
                idx=idx,
                ref=ref,
                text=v,
                spoken=s,
                lang=lang,
                reason=reason,
            )
            emit(fp, row)
            byref[ref].add((lang, s))
            books.add(b)
            totals[reason] += 1
            jobs.add((lang, s))
            if len(samples[reason]) < 3:
                samples[reason].append(row)
    conflicts = {r: sorted(vals) for r, vals in byref.items() if len(vals) > 1}
    summary = dict(
        rows=sum(totals.values()),
        books=len(books),
        jobs=len(jobs),
        source=source,
        reasons=totals,
        conflicts=len(conflicts),
        unresolved=unresolved,
    )
    print(summary, flush=True)
    (AUDIT / "targets.json").write_text(
        json.dumps(dict(summary=summary, samples=samples), ensure_ascii=False, indent=2)
    )
    (AUDIT / "conflicts.json").write_text(
        json.dumps(conflicts, ensure_ascii=False, indent=2)
    )
    with (AUDIT / "legacy-reusable.jsonl").open("w") as f:
        for row in candidates.values():
            emit(f, row)
    if not unresolved:
        dest.with_suffix(".tmp").replace(dest)


if __name__ == "__main__":
    main()
