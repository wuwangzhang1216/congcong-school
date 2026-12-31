"""Read-only local snapshots for the unchanged-stem replacement."""

import json
import sqlite3
import re
import sys
from collections import Counter
from plan import read
from standard_store import D
from stem_plan import RUN, KIND
from stem_display import adapt

TYPES = dict(
    choice="选择",
    true_false="判断",
    word_order="排序",
    matching="配对",
    fill_blank_text="文字填空",
    fill_blank="数字填空",
    calculation="计算",
)
SUBJECTS = dict(math="数学", chinese="语文", english="英语", science="科学")


def db_open():
    return sqlite3.connect(f"file:{D / 'standard.sqlite'}?mode=ro", uri=True)


def status():
    with db_open() as db:
        db.execute("begin")
        calls = {
            state: dict(n=n, questions=q)
            for state, n, q in db.execute(
                "select state,count(*),sum(n) from calls where kind=? group by state",
                (KIND,),
            )
        }
        done = dict(
            db.execute(
                "select json_extract(data,'$.candidate.type'),count(*) from stem_slots group by 1"
            )
        )
        rejected = dict(
            db.execute("select reason,count(*) from stem_rejected group by reason")
        )
        estimate, cap = db.execute(
            "select coalesce(sum(usd_est_nano),0),coalesce(sum(cost),0) from calls where kind=?",
            (KIND,),
        ).fetchone()
        spent = db.execute("select sum(cost) from calls").fetchone()[0]
        end = read(RUN / "STAGED") if (RUN / "STAGED").exists() else None
    return dict(
        total=8278,
        accepted=sum(done.values()),
        outstanding=8278 - sum(done.values()),
        types=done,
        calls=calls,
        excluded_across_rounds=rejected,
        edge=read(RUN / "edge-progress.json")
        if (RUN / "edge-progress.json").exists()
        else None,
        estimated_usd=estimate / 1e9,
        bound_including_open_usd=cap / 1e9,
        standard_reserved_usd=spent / 1e9,
        ios_candidate=end,
    )


def show(q):
    text = q["question"].replace("\n", " ").replace("|", "｜")
    options = q.get("options", [])
    if options:
        labels = "ABCD1234"
        pieces = []
        for i, opt in enumerate(options):
            value = str(opt).replace("|", "｜").replace("\n", " ")
            if q["type"] != "word_order" and not re.match(
                labels[i] + r"[ .．、]", value
            ):
                value = labels[i] + "．" + value
            pieces.append(value)
        text += "<br>" + "　".join(pieces)
    ans = q["answer"].replace("|", "｜")
    return f"{TYPES[q['type']]} · {text}<br>答案 {ans}"


def sample():
    a = read(RUN / "sample.json")
    out = [
        "# 聪聪学堂 · 旧题与 Luna High 新题抽样对照",
        "",
        "从 v1.9.3 题干未变的 8,278 道题中选取 24 道。每科按题型、选项、答案和解析是否有变动分为两组。以册、课和题位的固定哈希排序，每组取 3 道。该样本用于定位问题，不能据此推算整库错误率。",
        "",
        "旧版中有 4,275 道标记为保留，4,003 道标记为改写但题干相同。无法仅凭题干判断最初使用了哪款模型。",
        "",
        "## 抽查发现",
        "",
        "- 五年级语文《闻官军收河南河北》一题把符合本课知识提纲、也符合自身解析的陈述判为错。",
        "- 二年级查字典题直接给出除去部首后的笔画数，又让学生填写同一数字，无法确认孩子是否掌握查字法。",
        "- 一年级数学有一道长句要求判断学习反思是否恰当。它对应单元学习评价，但阅读负担偏重。",
        "- 样本也有考点和解法都清楚的题。例如五个数的平均数为 18，已知四数之和为 70，第五个数应为 20。",
        "",
        "## 补题复查",
        "",
        "本轮第一稿也有偏差。查字典一题一度变成了四步做完两步还剩几步，平均数一题只需要把平均数乘天数。前者脱离查字法，后者省去了原本需要的反推步骤。复查时已将这两题连同其他问题题位交给 Luna 定向重写，表中展示最终结果。",
        "",
        "- 查字典题现在要求理解检字表里页码的作用。诗歌题换为同一单元内按诗句补写七个字，考查点从诗意辨析转向诗句积累。",
        "- 平均数题改为根据四天平均里程和前三天里程，求第四天里程。四天共 144 千米，前三天共 107 千米，还剩 37 千米。",
        "- 英语把口语场景中的四句话和答语配对。科学要求在相同时间条件下，比较两辆小车的行驶速度。",
        "",
        "## 同一题位对照",
        "",
        "新题列展示可用于 iOS 的题面和答案。配对题的字母指左列，数字指右列。完整性检查覆盖题位、判分格式和配音引用。内容仅作抽查。",
        "",
    ]
    if (RUN / "STAGED").exists():
        totals = read(RUN / "STAGED")
        info = read(RUN / "rewritten.json")
        before = Counter(
            q["type"]
            for line in (RUN / "requests.jsonl").read_text().splitlines()
            for q in json.loads(json.loads(line)["request"]["body"]["input"])[
                "original"
            ]
        )
        pos = out.index("## 抽查发现")
        out[pos:pos] = [
            "## 本地候选包验收",
            "",
            f"本次重写 {info['questions']:,} 道。全库 {totals['proof']['questions']:,} 道题均保留原题位和 ID，按对应题位与最初的输入比对，题干相同的有 0 道。以下题型数量仅统计本轮重写的部分。",
            "",
            "| 题型 | v1.9.3 | 本地候选包 |",
            "|---|---:|---:|",
            *(
                f"| {name} | {before[k]:,} | {info['types'][k]:,} |"
                for k, name in TYPES.items()
            ),
            "",
            f"全库练习引用 {totals['proof']['clips']:,} 段去重录音。资源验证覆盖题干、解析和选项的配音对应关系，以及转换后音频的解码和文件摘要。没有逐段人工试听，也没有对全库做教师审校。",
            "",
        ]
    counts = Counter()
    with db_open() as db:
        db.execute("begin")
        for s in SUBJECTS:
            out.extend(
                [
                    "### " + SUBJECTS[s],
                    "",
                    "| 年级与题号 | v1.9.3 | Luna High |",
                    "|---|---|---|",
                ]
            )
            for x in a:
                if x["subject"] != s:
                    continue
                r = db.execute(
                    "select data from stem_slots where book=? and lesson=? and slot=?",
                    (x["book"], x["lesson"], x["slot"]),
                ).fetchone()
                note = "待生成"
                if r:
                    q = adapt(json.loads(r[0])["candidate"])
                    note = show(q)
                    counts[s] += 1
                out.append(
                    f"""| {x["grade"]} 年级 · {x["id"]}<br>\x60{x["lesson"]}\x60<br>第 {x["slot"]} 题 | {show(x["current"])} | {note} |"""
                )
            out.append("")
    out.append(f"样本已配对 {sum(counts.values())} / {len(a)} 道。")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    print(
        sample()
        if sys.argv[1:] == ["--sample"]
        else json.dumps(status(), ensure_ascii=False, indent=2)
    )
