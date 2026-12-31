"""Offline, read-only snapshot of generation, acceptance, and narration."""

from collections import Counter, defaultdict
from statistics import median
import sqlite3
import time
from reading_run import RUN, KIND, plan, D
from reading_sample import NAMES
from standard_store import durable
from plan import read


def snapshot():
    jobs = {j["slot"]: j["ref"] for j in plan()}
    with sqlite3.connect(f"file:{D / 'standard.sqlite'}?mode=ro", uri=True) as db:
        db.execute("begin")
        rows = db.execute(
            "select slot,json_extract(data,'$.readingLength'),json_array_length(data,'$.questions') from readings"
        ).fetchall()
        issues = db.execute(
            "select count(distinct slot) from reading_bad where slot not in (select slot from readings)"
        ).fetchone()[0]
        estimate, bound = db.execute(
            "select sum(usd_est_nano)/1e9,sum(cost)/1e9 from calls where kind=?",
            (KIND,),
        ).fetchone()
        states = dict(
            db.execute(
                "select state,count(*) from calls where kind=? group by state", (KIND,)
            )
        )
    voiced = set(read(RUN / "voiced.json"))
    audio = read(RUN / "edge-progress.json")
    groups = defaultdict(list)
    for slot, size, n in rows:
        groups[jobs[slot]["subject"], jobs[slot]["grade"]].append(
            (size, n, slot in voiced)
        )
    total = Counter((r["subject"], r["grade"]) for r in jobs.values())
    out = [
        "# 聪聪学堂 · 四科分级阅读",
        time.strftime("%F %T %Z"),
        "",
        f"已通过结构检查 {len(rows):,} / {len(jobs):,} 篇，共 {sum(n for _, _, n in rows):,} / {sum(r['count'] for r in jobs.values()):,} 题。整篇配音完成 {len(voiced):,} 篇。待补 {issues} 篇。",
        "",
        f"本轮 Luna High 的用量估算为 ${estimate:.2f}，含在途和状态未明请求的保守预留为 ${bound:.2f}。项目累计上限 $98。以上为本地记录，官方余额以账单为准。",
        "",
        f"排队 {states.get('queued', 0):,} 次，处理中 {states.get('sent', 0)} 次，已返回 {states.get('received', 0):,} 次，隔离 {states.get('held', 0)} 次。请求次数包含补写。",
        "",
        f"Edge 已完成 {audio['ready']:,} 段，目前已入队的去重片段共 {audio['unique']:,} 段。新稿通过后会增加。",
        "",
        "| 学科 | 年级 | 已验格式 / 计划 | 题数 | 完成配音的篇数 | 篇幅中位数 |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for k, n in sorted(total.items()):
        s, g = k
        a = groups[k]
        size = (
            (f"{median(x[0] for x in a):g} " + ("词" if s == "english" else "汉字"))
            if a
            else "—"
        )
        out.append(
            f"| {NAMES[s]} | {g} | {len(a)} / {n} | {sum(x[1] for x in a)} | {sum(x[2] for x in a)} | {size} |"
        )
    out += [
        "",
        "统计含当前教材与历史版本。自动检查覆盖正文篇幅、题型、答案格式、证据索引和重复内容。语义与事实采用抽查，未逐篇人工审校。",
    ]
    if (RUN / "STAGED").exists():
        out += ["", "本地 iOS 候选包已生成。"]
    if (RUN / "qa-bundle.json").exists():
        result = read(RUN / "qa-bundle.json")
        out += [
            "",
            f"候选包测试通过 {result['passedTests']} 项，失败 {result['failedTests']} 项。",
        ]
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    report = snapshot()
    durable(RUN / "阅读进度.md", report.encode())
    print(report)
