"""Mandarin speech-only edits. Keep the learner's text, answer and option IDs intact."""

import re

# An explicit phrase is safer than changing every 长, e.g. 长度、细长叶、长毛象.
GROWTH = {
    "成长顺序：长后腿→长前腿→尾巴变短→尾巴消失。": "成长顺序。先长出后腿，再长出前腿，尾巴变短，最后尾巴消失。",
    "长后腿": "长出后腿",
    "长前腿": "长出前腿",
    "小蝌蚪长腿的先后顺序": "小蝌蚪长出腿的先后顺序",
    "也许在长根": "也许正在长出根来",
    "先出芽，后长叶": "先发芽，再长出叶子",
    "发芽，长叶，开花": "发芽，长出叶子，开花",
    "新枝长叶": "新枝长出叶子",
    "植物长高长叶": "植物长高，长出叶子",
}
# The display correction and its voice are applied together at an exact field.
PROOFREAD = {
    "x乘以四分之三等于1，所以x等于1除以四分之三，也就是四分之三的倒数四分之三？更正：其倒数是4/3。再用x除以3，得到4/9。检查：3乘4/9等于4/3。": (
        "x 乘以四分之三等于 1，所以 x 是四分之三的倒数，即 4/3。求 x 是 3 的多少倍，用 4/3 ÷ 3，得到 4/9。",
        "已知艾克斯乘以四分之三等于1，所以艾克斯等于1除以四分之三，得到三分之四。求它是3的多少倍，用三分之四除以3，得到九分之四。",
    ),
    "一千克等于一千克？不对，应换算为一千克等于一千克对应一千克的克数，即一千克等于一千克？": (
        "宁宁估计是 1 千克，也就是 1000 克。实测是 1 千克 180 克，也就是 1180 克。1180 − 1000 = 180，所以实测比宁宁的估计多 180 克。",
        "宁宁估计的是一公斤，也就是一千克。实测的质量是一千一百八十克。一千一百八十减一千，等于一百八十，所以实测多了一百八十克。",
    ),
}

# Preceding digits and algebraic symbols distinguish subtraction from a sign.
# Don't reinterpret ranges, calendar dates, pairing labels or narrative punctuation.
PROTECTED = re.compile(
    r"https?://\S+|\d{4}-\d{1,2}-\d{1,2}|[A-H]-[1-9](?!\d)|[a-zA-Z]{2,}-[a-zA-Z]+"
)
X = re.compile(r"(?<![a-zA-Z])x(?![a-zA-Z])")
RISK = re.compile(
    r"[-－−﹣<>＜＞≠≈≤≥]|[+＋×÷=＝].*[()（）□\[\]]|[()（）□\[\]].*[+＋×÷=＝]"
)
OPS = str.maketrans(
    {
        "＋": "加",
        "+": "加",
        "×": "乘以",
        "÷": "除以",
        "=": "等于",
        "＝": "等于",
        "＜": "小于",
        "<": "小于",
        "＞": "大于",
        ">": "大于",
        "≤": "小于或等于",
        "≥": "大于或等于",
        "≠": "不等于",
        "≈": "约等于",
        "□": "空格",
    }
)


def speak_math(text):
    if not (X.search(text) or RISK.search(text)):
        return text
    if "一根长29米的绳子" in text:
        text = text.replace("设短段长x米", "设较短的一段为x米")

    def speak(part):
        part = re.sub(
            r"(?<=[0-9a-z□)）\]])\s*[-－−﹣]\s*(?=[0-9a-z□(（\[])", "减", part
        )
        part = re.sub(r"[-－−﹣](?=\d)", "负", part)
        part = re.sub(
            r"(^|[、，：“写记为和]|方向：|得分变化 |楼层 )\+(?=\d)", r"\1正", part
        )
        part = part.replace("M-", "M减").replace("负数前的“-”", "负数前的负号")
        part = re.sub(r"(?<![\d.])(\d+)\s*/\s*(\d+)(?![\d./])", r"\2分之\1", part)
        part = re.sub(r"([0-9]+(?:\.\d+)?)%", r"百分之\1", part)
        part = re.sub(r"(?<=\d)x(?![a-zA-Z])", "乘以艾克斯", part)
        part = X.sub("艾克斯", part)
        part = re.sub(
            r"[（(]([^()（）]*?(?:[+＋×÷=＝]|减)[^()（）]*?)[）)]",
            r"左括号\1右括号",
            part,
        )
        return part.replace("[", "左中括号").replace("]", "右中括号").translate(OPS)

    out, pos = [], 0
    for match in PROTECTED.finditer(text):
        out.extend([speak(text[pos : match.start()]), match[0]])
        pos = match.end()
    return "".join(out) + speak(text[pos:])


# The character in parentheses is a highlight on screen, not a second utterance.
POLYPHONES = set(
    "长处 长大 看守 看见 假期 中间 中奖 到处 快乐 音乐 行走 银行 模型 模样 尽力 尽管 重叠 庄重 降低 朝气".split()
)
AMBIGUOUS = "长看假中处乐行模尽重降朝好数种量倒发教扇奔盛铺转称缝兴只钻号还弹得背薄为读散和便折拗"


def contextual_reading(spoken):
    marked = re.fullmatch(r"([一-龥]{2})[（(]([一-龥])[）)]", spoken)
    if marked and marked[1] in POLYPHONES and marked[2] in marked[1]:
        return marked[1]

    def explain(m):
        word, character = m.groups()
        if character not in AMBIGUOUS or word.count(character) != 1:
            return m[0]
        position = "一二三四"[word.index(character)]
        return f"“{word}”里，第{position}个字读，"

    spoken = re.sub(r"“([一-龥]{2,4})”(?:中|里)?的“([一-龥])”读\s*", explain, spoken)

    # When the compound and its meaning already identify the character, do
    # not pronounce that character again in isolation with a conflicting tone.
    def explained(m):
        word, meaning, char = m.groups()
        if char not in AMBIGUOUS or word.count(char) != 1:
            return m[0]
        position = "一二三四"[word.index(char)]
        return f"“{word}”{meaning}，第{position}个字读，"

    spoken = re.sub(
        r"“([一-龥]{2,4})”((?:表示|指|说的是|说他|是指)[^，。；“”]{1,20})，(?:其中)?“([一-龥])”读\s*",
        explained,
        spoken,
    )
    spoken = spoken.replace("模样的模", "毪").replace("个字读，，", "个字读，")
    # A standalone 乐 in a sentence mentioning 音乐 can switch to yuè.
    spoken = re.sub(r"(读，|读成|读 )乐(?=[，。；、！]|$)", r"\1仂", spoken)
    # Homophones are only present in the Mandarin recording script.
    spoken = re.sub(
        r"(另起|最后|第|下|同|上)一行(?!动|为|人|业|程|走|政|李|星|驶|使|车|列|踪)",
        r"\1一航",
        spoken,
    )
    return re.sub(r"个字读，(?=成|音|什|第|作|哪)", "个字读", spoken)


def revise(book, spoken, text=""):
    if book.startswith("chinese-"):
        spoken = contextual_reading(spoken)
    if book.startswith(("chinese-", "science-")):
        for old, new in GROWTH.items():
            spoken = spoken.replace(old, new)
    elif re.match(r"g[1-6](?:up|down)", book):
        if "x" in text and "叉" in spoken:
            spoken = spoken.replace("设短段长叉米", "设较短的一段为艾克斯米")
            spoken = spoken.replace("三叉加二十", "三乘以艾克斯加二十")
            spoken = re.sub(r"(?<!交)叉", "艾克斯", spoken)
        spoken = speak_math(spoken)
    return spoken
