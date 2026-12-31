"""Last field-specific fixes. No course text, answer or study record is changed."""

import json
import re
from collections import Counter
from audit_reuse import AUDIT, BASE, LANG, emit
from audit_targets import PHONES, legacy_language
from audit_pinyin import pronounce, TOKEN
from plan import prepare, normalize

IPA = {
    **PHONES,
    "/taɪm/": "time",
    "/wɪn/": "win",
    "/raɪd/": "ride",
    "/pɪn/": "pin",
    "/aɪs/": "ice",
    "/sɪks/": "six",
    "/kaɪt/": "kite",
    "/mɪlk/": "milk",
    "/ef/": "F",
    "/ɡʌm/": "gum",
    "/kjuːb/": "cube",
    "/fluːt/": "flute",
    "/mjuːl/": "mule",
    "/təˈdeɪ/": "today",
    "/steɪ/": "stay",
    "/meɪl/": "mail",
    "/peɪd/": "paid",
    "/eɪ/": "The vowel in say.",
    "/aɪ/": "The vowel in my.",
    "/uː/": "The vowel in moon.",
    "/juː/": "The sound of you.",
    "/aʊ/": "The vowel in now.",
    "/iː/": "The vowel in see.",
    "/e/": "The vowel in bed.",
}
for letter, word in zip(
    "f s p h g m b l z pl fl kl br gr fr dr k".split(),
    "fan sun pen hat go milk bed lamp zoo play fly clock brown green frog drum kite".split(),
    strict=True,
):
    IPA["/" + letter + "/"] = (
        ("The first sound in " if len(letter) == 1 else "The first two sounds in ")
        + word
        + "."
    )

ORIGINALS = {
    "价值 w 的": ("价值的", "apps/web/public/textbook-pages/chinese-g3down/p24.jpg"),
    "引人注意 killed 的": (
        "引人注意的",
        "apps/web/public/textbook-pages/chinese-g4up/p41.jpg",
    ),
    "喝的Everything用的 一切": (
        "喝的用的一切",
        "https://hanchacha.com/yuwen/16978583483787.html",
    ),
}
NEUTRAL = {
    "zǎo shang": "早上",
    "yī shang": "衣裳",
    "zhǒng zi": "种子",
    "yàn zi": "燕子",
    "pián yi": "便宜",
    "suō zi": "梭子",
    "shāi zi": "筛子",
    "chéng zi": "橙子",
}


def math(s):
    s = (
        s.replace(r"\b乘以div", "除以")
        .replace(r"\bdiv", "除以")
        .replace(r"\Box", "方框")
    )
    s = (
        s.replace(r"\dots", "省略号")
        .replace(r"\Rightarrow", "，因此，")
        .replace(r"\neq", "不等于")
    )
    s = s.replace(r"\xrightarrow{方向加距离}", "沿指定方向走相应距离，到达")
    s = s.replace(r"\pi", "派").replace("派 r", "派乘以r").replace("派 d", "派乘以d")
    s = (
        s.replace("3^{k减1}", "三的，k 减一次方")
        .replace("3^{k}", "三的 k 次方")
        .replace("3^k", "三的 k 次方")
    )
    s = (
        s.replace("10^{减1}", "十的负一次方")
        .replace("^2", "的平方")
        .replace("^3", "的立方")
    )
    s = (
        s.replace("S_{表面}", "表面积")
        .replace("S_{三角}", "三角形面积")
        .replace("S_{梯}", "梯形面积")
    )
    s = s.replace("2(ab加bc加ac)", "二乘以，左括号，a乘以b加b乘以c加a乘以c，右括号")
    s = (
        s.replace("Sh;", "S 乘以 h；")
        .replace("等于 ah", "等于 a 乘以 h")
        .replace("右括号h", "右括号乘以h")
    )
    s = s.replace("m左括号", "m乘以左括号").replace(
        "(u乘以v)w等于u(v乘以w)",
        "左括号 u 乘以 v 右括号乘以 w，等于 u 乘以左括号 v 乘以 w 右括号",
    )
    if s.startswith("总长等于每段长度乘段数：$"):
        s = (
            "总长等于每段长度乘段数：七分之二乘以二十一，等于七分之二乘二十一的积，也就是六米。"
            + s.split("米。", 1)[1]
        )
    if re.search("[−－＜＞]", s):
        s = prepare(s, "zh", "math")
    return normalize(s)


def letters(v, spoken, idx):
    if idx[-1] == "question":
        v = spoken

    def uppercase(m):
        last = v[max(0, m.start() - 8) : m.start()].strip("“ ")
        return (
            (
                " "
                if last.endswith(
                    (
                        "小写",
                        "小写字母",
                        "小写卡是",
                        "小写卡就是",
                        "小写字母是",
                        "小写是",
                        "小写写成",
                    )
                )
                else "小写字母 "
            )
            + m[0].upper()
            + " "
        )

    v = re.sub(r"(?<![a-zA-Z])[a-z](?![a-zA-Z])", uppercase, v)
    return normalize(v.replace("hang", "夯").replace("huā", "花").replace("mǐ", "米"))


def adjust(b, sub, n, idx, v, lang, s):
    if sub == "chinese":
        for stray, (clean, source) in ORIGINALS.items():
            if stray in v:
                return "zh", v.replace(stray, clean), "原文对照去除识别杂词"
        if v in NEUTRAL:
            return "zh", NEUTRAL[v], "拼音轻声"
        if (
            re.search("小写|大小写|字母表|对应的字母", v)
            and re.search("[a-z]", v)
            and "讷" not in s
        ):
            return "zh", letters(v, s, idx), "字母大小写"
        if "韵母部分是 阿、讷、哥" in s:
            return "zh", s.replace("阿、讷、哥", "字母 A、N、G"), "韵尾"
        if (
            "讷" in s
            and re.search("韵母|前鼻音|后鼻音|收尾|结尾|末尾", s)
            and ("ng" in v or re.search(r"讷\s*(结尾|收尾)", s))
        ):
            return "zh", s.replace("讷", "前鼻音"), "韵尾"
        if v.startswith("音序 L 对应小写字母 l"):
            return (
                "zh",
                "音序 L 对应小写字母 L。拉以小写字母 L 开头。喝、么、呢的首字母分别是小写字母 H、M、N。",
                "字母大小写",
            )
        if "整体认读音节有zhi" in s:
            s = (
                s.split("整体认读音节有zhi")[0]
                + "整体认读音节有知、吃、诗、日、资、雌、思、衣、乌、迂、椰、约、冤、因、晕、英。注意，迂里面的乌上面不写两点。"
            )
            return "zh", s, "拼音音节"
        if re.search("[a-z]", s) and not re.search("lively|The wind", s):
            if "查云字" in s:
                s = s.replace("yun", "云")
            if "汉字 木" in s:
                s = s.replace("mu", "木")
            if "“海”" in s:
                s = s.replace("hai", "海")
            if "请把C小写c" in s:
                return (
                    "zh",
                    re.sub(r"小写([a-z])", lambda m: "小写字母 " + m[1].upper(), s),
                    "字母大小写",
                )
            words = {
                "mē": "摸，婀",
                "nē": "讷，婀",
                "shuī": "水的第一声",
                "bū": "布的第一声",
                "shui": "水",
                "yue": "约",
                "chen": "陈",
                "lu": "勒，乌",
                "ye": "椰",
                "ue": "约",
                "yun": "晕",
                "hai": "嗨",
                "mi": "咪",
                "mu": "木的第一声",
                "la": "拉",
                "mei": "妹的第一声",
                "cao": "草",
                "ju": "居",
                "zi": "资",
                "zhi": "知",
                "shi": "诗",
                "chi": "吃",
                "yu": "迂",
                "ma": "妈",
                "gang": "刚",
                "eng": "鞥",
                "ong": "后鼻韵母，翁",
                "n": "前鼻音",
                "ng": "后鼻音",
            }
            return (
                "zh",
                TOKEN.sub(lambda m: words.get(m[0], pronounce(m[0])), s),
                "拼音音节",
            )
    if sub == "english" and v in IPA:
        return "en", IPA[v], "英语音标示例"
    if sub == "math" and (
        re.search(r"[\\^{}$−－＜＞]", s) or "m左括号" in s or "(u乘以v)w" in s
    ):
        return "zh", math(s), "符号口播"
    if "__" in s:
        return (
            lang,
            re.sub("_{2,}", "，空格，" if lang == "zh" else ", blank, ", s),
            "读出留空",
        )
    return None


def main():
    changes = {
        (x["file"], tuple(x["idx"])): x
        for path in (BASE / "existing.jsonl", AUDIT / "extra.jsonl")
        for x in map(json.loads, path.open())
    }
    out = []
    ocr = []
    count = Counter()
    jobs = set()
    with (
        (AUDIT / "fields.jsonl").open("rb") as src,
        (AUDIT / "expanded.jsonl").open("rb") as tags,
    ):
        for line, tag in zip(src, tags, strict=True):
            b, sub, g, n, idx, sc, v, ref = json.loads(line)
            how, language, t = json.loads(tag)
            original = (n, tuple(idx))
            prev = changes.get(original)
            lang, s = (
                (prev["lang"], prev["spoken"])
                if prev
                else (LANG.get(language, legacy_language(sub, v)), t or v)
            )
            if (
                not prev
                and ".pinyin-" in ref
                and not re.search("小写|大小写|字母表|整体认读音节有zhi", v)
            ):
                continue
            result = adjust(b, sub, n, idx, v, lang, s)
            if not result:
                continue
            ll, ss, reason = result
            ss = normalize(ss)
            if ll == lang and ss == s:
                continue
            assert ss and not re.search(r"[\\^{}]|__", ss), (ss, reason)
            row = dict(
                book=b,
                file=n,
                idx=idx,
                ref=ref,
                text=v,
                spoken=ss,
                lang=ll,
                reason=reason,
            )
            if reason == "原文对照去除识别杂词":
                source = next(
                    source for stray, (_, source) in ORIGINALS.items() if stray in v
                )
                ocr.append(dict(row, source=source))
            jobs.add((ll, ss))
            count[(reason, prev is not None)] += 1
            out.append(row)
    reviewed = {(r["file"], tuple(r["idx"])): r for r in out}
    previous = BASE / "fixes.plan"
    if previous.exists():
        past = {
            (r["file"], tuple(r["idx"])): r for r in map(json.loads, previous.open())
        }
        for old in past.keys() - reviewed.keys():
            row = past[old]
            reviewed[old] = {
                field: row[field]
                for field in [
                    "book",
                    "file",
                    "idx",
                    "ref",
                    "text",
                    "spoken",
                    "lang",
                    "reason",
                ]
            }
        with (AUDIT / "wording-delta.jsonl").open("w") as f:
            for doc, entry in reviewed.items():
                if (
                    doc not in past
                    or entry["spoken"] != past[doc]["spoken"]
                    or entry["lang"] != past[doc]["lang"]
                ):
                    emit(f, entry)
    with (AUDIT / "wording-fixes.draft").open("w") as f:
        for r in reviewed.values():
            emit(f, r)
    (AUDIT / "wording-fixes.draft").replace(AUDIT / "wording-fixes.jsonl")
    (AUDIT / "ocr.json").write_text(json.dumps(ocr, ensure_ascii=False, indent=2))
    print("fields", len(out), "jobs", len(jobs), "ocr", len(ocr), count)


if __name__ == "__main__":
    main()
