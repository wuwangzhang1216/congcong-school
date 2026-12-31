"""Normalize ambiguous glyphs and single-letter blanks after verifying packaged readings."""

from collections import Counter
import json
import re

from audit_reuse import AUDIT, BASE, LANG, emit
from plan import normalize, rows


def blanks(value, lang):
    if lang == "zh":
        return (
            value.replace("a_e", "字母 A、中间隔一个辅音字母、末尾是字母 E")
            .replace("i_e", "字母 I、中间隔一个辅音字母、末尾是字母 E")
            .replace("/eɪ/", "字母 A 的名称音")
        )
    if re.fullmatch(r"[A-Z]\s*_", value):
        return "Capital " + value[0] + ", blank."
    if re.fullmatch(r"_\s*[a-z]", value):
        return "Blank, lowercase " + value[-1].upper() + "."

    def spell(m):
        before, after = m[0].split("_")
        return ", ".join([*before.upper(), "blank", *after.upper()])

    return re.sub("[a-z]+_[a-z]+", spell, value)


def symbols(b, value, speech):
    if re.fullmatch("●+(?: +●+)*", value) and not b.startswith("g1down"):
        # The original Edge planner reads every filled dot already.
        return speech
    if "△、□、○" in value:
        return value.replace("△", "三角形").replace("□", "正方形").replace("○", "圆形")
    if "长方形是▭" in value:
        return "先观察每个符号的外形，再和名称对应。长方形有四个直角，圆是圆形，三角形有三条边，平行四边形的两组对边分别平行。"
    if value.startswith("○里的数"):
        return speech.replace("○", "圆圈")
    if b.startswith("g1down"):
        labels = {"○": "白圆", "●": "黑圆"}
    elif "○" not in value and "表示1" in value:
        labels = {"●": "圆点"}
    else:
        labels = {"○": "空心圆", "●": "实心圆"}
    s = re.sub("[○●]+", lambda m: "，".join(labels[c] for c in m[0]), speech)
    return s.replace("＋", "，加，").replace("+", "，加，")


def fix(b, sub, text, spoken, lang):
    if sub == "english" and "_" in spoken:
        return blanks(spoken, lang), "单字母留空"
    if sub == "math":
        if "○" in spoken or "●" in spoken:
            return symbols(b, text, spoken), "逐个读图形"
        if "^n" in spoken:
            return spoken.replace("2分之1^n", "二的 n 次方分之一"), "乘方分母"
        if "_" in spoken:
            return spoken.replace("制作_与分析", "制作与分析").replace(
                "部分积_1", "第一个部分积"
            ).replace("部分积_2", "第二个部分积"), "下标与分隔"
    return spoken, ""


def main():
    edits = {
        (r["file"], tuple(r["idx"])): r
        for path in [
            BASE / "existing.jsonl",
            AUDIT / "extra.jsonl",
            AUDIT / "wording-fixes.jsonl",
        ]
        for r in rows(path)
    }
    data = []
    stats = Counter()
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
    ):
        for line, tag in zip(src, tags, strict=True):
            if b',"math",' not in line and b',"english",' not in line:
                continue
            b, sub, g, n, idx, sc, v, ref = json.loads(line)
            how, language, original = json.loads(tag)
            prev = edits.get((n, tuple(idx)))
            spoken = prev["spoken"] if prev else original or v
            lang = prev["lang"] if prev else LANG.get(language, "zh")
            target, reason = fix(b, sub, v, spoken, lang)
            if target == spoken:
                continue
            assert not re.search("[○●_^]", target), target
            data.append(
                dict(
                    book=b,
                    file=n,
                    idx=idx,
                    ref=ref,
                    text=v,
                    spoken=normalize(target),
                    lang=lang,
                    reason=reason,
                )
            )
            stats[reason] += 1
    out = AUDIT / "entities.jsonl"
    with out.with_suffix(".draft").open("w") as fp:
        for r in data:
            emit(fp, r)
    out.with_suffix(".draft").replace(out)
    print(len(data), len(set((r["spoken"], r["lang"]) for r in data)), stats)


if __name__ == "__main__":
    main()
