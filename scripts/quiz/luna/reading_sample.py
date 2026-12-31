"""Self-contained offline family preview: one narrated article per subject and grade."""

from base64 import b64encode
from collections import defaultdict
from html import escape as esc
from plan import read
from reading_run import RUN, plan, connect, require
from reading_edge import attach
from companion import VOICE, MEDIA, valid
import json

NAMES = {"chinese": "语文", "english": "英语", "math": "数学", "science": "科学"}
KINDS = dict(
    choice="选择",
    matching="配对",
    word_order="排序",
    true_false="判断",
    fill_blank="填数字",
    fill_blank_text="填词",
)
PICKS = set(
    "藏在大盒后面的糖包 邮袋边的一针蓝线 巷口信箱里的回信 清晨，火车挪了半掌 月牙梭织出的蓝布 校门口那盏空白灯 玩具柜角的小鱼 集市摊前的旗子队伍 育苗棚里少掉的一层 三张观察卡拼回积木摆件 五只没装满的小壶 果园木牌上的等号谜题 风吹乱的四张展品卡 给空气留个位置 云遮住太阳，气温还在升 纸旗为什么在尺边跳舞 阳台日晷的两道影子 后台转弯处的三十八秒".split()
) | {
    "The Mix-Up at Sports Day",
    "A Star for English",
    "The Stream Under the Bridge",
    "The Last Card for Town Day",
}
HEADER = (
    """<!doctype html><html lang="zh-CN"><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<title>聪聪学堂 · 四科分级阅读试听</title><style>
:root{font:17px/1.7 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;color:#193550;background:#f3f8fb}
*{box-sizing:border-box}body{margin:auto;max-width:840px;padding:clamp(12px,3vw,30px)}h1,h2,h3{line-height:1.35;letter-spacing:-.03em}
h1{font-size:clamp(25px,5vw,36px);margin:12px 0}header{padding:16px 4px}small{color:#506b81}
nav{display:flex;gap:8px;flex-wrap:wrap;padding:10px 0;background:#f3f8fb;position:sticky;top:0;z-index:2}
select{padding:9px;font:inherit;min-width:110px;border:2px solid #c9dce7;background:white;border-radius:12px;color:inherit;font-weight:600}
article{--accent:#8052cc;background:white;padding:clamp(18px,4vw,38px);border-radius:22px;border:1px solid #dbe6ee;border-top:6px solid var(--accent);box-shadow:0 4px #dfebf2}
.math{--accent:#0275a9}.english{--accent:#bb520a}.science{--accent:#11725f}
h2{font-size:1.65rem;margin:6px 0}b{color:var(--accent)}.story{font:1.14rem/1.92 "Songti SC",Georgia,serif}
p{margin:12px 0}audio{width:100%;margin:18px 0 4px}.exercise{border-top:1px solid #deebef;padding:15px 0}
summary{color:var(--accent);cursor:pointer;padding:9px 0;font-weight:650}details{margin-top:8px}
.answer{background:#f3f8fb;padding:16px;border-radius:14px}blockquote{font-size:.94em;margin:12px 0 0;padding-left:14px;border-left:3px solid var(--accent);color:#38576f}
ol{margin-top:6px}li{padding:3px 0}footer{padding:20px 0;color:#567085;font-size:.88em}
</style>
<header><small>聪聪学堂　/　课外阅读样稿</small><h1>一课之外，再读一篇</h1>按学科和年级选读。听完正文，试着回答问题，再展开解析找依据。</header>
<nav><select aria-label="学科" id="subject"><option value="chinese">语文</option><option value="math">数学</option><option value="english">英语</option><option value="science">科学</option></select>
<select aria-label="年级" id="grade">"""
    + "".join(
        f'<option value="{i}">{name}年级</option>'
        for i, name in enumerate("一二三四五六", 1)
    )
    + """</select></nav>"""
)
END = """<footer>根据本册课程知识点创作的原创拓展阅读。文本由 GPT-6 Luna High 生成，朗读使用 Microsoft Edge。样稿供试听与内容检查，尚未逐篇人工审校。</footer>
<script>
const s=document.getElementById('subject'),g=document.getElementById('grade');
function show(){
 for(const opt of g.options) opt.disabled=s.value==='english' && +opt.value<3;
 if(s.value==='english' && +g.value<3)g.value='3';
 for(const a of document.querySelectorAll('article')){
 a.hidden=!(a.className===s.value&&a.dataset.grade===g.value);
 if(a.hidden)a.querySelector('audio').pause();
 }
 window.scrollTo(0,0)
}
s.onchange=g.onchange=show;show();
</script></html>"""


def render(q, s):
    opts = q["options"]
    key = q["answer"]
    kind = q["type"]
    result = f'<section class="exercise"><b>{q["id"]:02}　{KINDS[kind]}</b><p>{esc(q["question"])}</p>'

    def display(choices, style):
        return (
            f'<ol type="{style}">'
            + "".join(f"<li>{esc(o)}</li>" for o in choices)
            + "</ol>"
        )

    if kind == "choice":
        result += display(opts, "A")
        key += "　" + opts[ord(key) - 65]
    elif kind == "matching":
        result += display(opts[:4], "A") + display(opts[4:], "1")
        key = "　".join(key.split(","))
    elif kind == "word_order":
        result += display(opts, "1")
        key = " → ".join(key.split(","))
    evidence = " ".join(
        s["sentences"][n - 1]["text"] for n in q["evidence_sentence_indices"]
    )
    return (
        result
        + f'<details><summary>答案与依据</summary><div class="answer"><b>{esc(key)}</b><p>{esc(q["explanation"])}</p><blockquote>{esc(evidence)}</blockquote></div></details></section>'
    )


def article(row, j):
    ref = j["ref"]
    attach(row, ref)
    subject = ref["subject"]
    size = str(row["readingLength"]) + (" 词" if subject == "english" else " 字")
    html = f'<article class="{subject}" data-grade="{ref["grade"]}" hidden><small>{esc(ref["book"])} · {size} · {len(row["questions"])} 题</small><h2>{esc(row["title"])}</h2><b>{esc(row["focus"])}</b>'
    blocks = []
    for s in row["sentences"]:
        rel = s["audio"].removeprefix("/audio/")
        f = VOICE / rel if valid(VOICE / rel) else MEDIA / rel
        require(valid(f), rel)
        blocks.append(f.read_bytes())
    voice = b64encode(b"".join(blocks)).decode("ascii")
    html += f'<audio aria-label="听正文" controls preload="none" src="data:audio/mpeg;base64,{voice}"></audio><div class="story">'
    sentences = [esc(s["text"]) for s in row["sentences"]]
    joiner = " " if subject == "english" else ""
    html += "".join(
        "<p>" + joiner.join(sentences[i : i + 3]) + "</p>"
        for i in range(0, len(sentences), 3)
    )
    return (
        html
        + "</div><h3>读后练习</h3>"
        + "".join(render(q, row) for q in row["questions"])
        + "</article>"
    )


def main():
    jobs = {j["slot"]: j for j in plan()}
    voiced = set(read(RUN / "voiced.json"))
    sections = defaultdict(list)
    for slot, data in connect().execute(
        "select slot,data from readings order by rowid"
    ):
        if slot in voiced:
            j = jobs[slot]
            ref = j["ref"]
            sections[ref["subject"], ref["grade"]].append((json.loads(data), j))
    required = {(s, g) for s in NAMES for g in range(3 if s == "english" else 1, 7)}
    if not required <= sections.keys():
        raise SystemExit(f"Waiting for {required - sections.keys()}")
    samples = [
        max(sections[k], key=lambda x: x[0]["title"] in PICKS) for k in sorted(required)
    ]
    out = RUN / "四科分级阅读试听.html"
    temp = out.with_suffix(".tmp")
    temp.write_text(HEADER + "".join(article(row, j) for row, j in samples) + END)
    temp.replace(out)
    print(out, len(samples), sum(len(row["questions"]) for row, j in samples))


if __name__ == "__main__":
    main()
