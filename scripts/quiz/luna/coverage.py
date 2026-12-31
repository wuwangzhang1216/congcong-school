"""Produce a point-in-time, per-book report, without querying or submitting model jobs."""

import csv
import json
import time
from collections import Counter
from companion import WORK, OUT, read, atomic, approved_folders, rows


def main():
    publication = WORK / "published.json"
    if publication.exists():
        tag = read(publication)["tag"]
        source = WORK / tag / "source"
        manifest = WORK / tag / "packs/ios-manifest.json"
    else:
        tag = "v1.9.1-ios-resources"
        source = WORK / "release-1"
        manifest = WORK / "live.json"
    verification = read(source / "verification.json")
    approved = set()
    rewritten = set()
    review = set()
    for folder in approved_folders():
        for r in rows(folder):
            key = (r["book"], r["lesson"], r["slot"])
            if key in approved:
                raise ValueError(key)
            approved.add(key)
            if r["candidate"]["action"] == "rewrite":
                rewritten.add(key)
        if folder.parent == OUT:
            for line in (folder / "quarantine.jsonl").read_text().splitlines():
                r = json.loads(line)
                review.add((r["book"], r["lesson"], r["slot"]))
    review -= approved
    voiced = {
        (v["book"], v["lesson"], v["slot"]) for v in read(WORK / "voice-ready.json")
    }
    released = {tuple(r[:3]) for r in read(source / "used.json")}
    next_stage = WORK / "updates/current.json"
    staged = set()
    if next_stage.exists():
        latest = next_stage.parent / read(next_stage)["version"]
        staged = {tuple(r[:3]) for r in read(latest / "source/used.json")}
    if not voiced <= approved or not released <= approved or not staged <= approved:
        raise ValueError("snapshot has unexpected slots")
    cols = [
        "教材 ID",
        "总题位",
        "已通过复核",
        "新题配音齐全",
        "已发布新版题",
        "当前增量包新版题",
        "复核隔离待修",
        "尚无复核结果",
        "已发布中改写原题",
        "已发布中保留原题",
        "仍用已纠错底本",
        "分册音频条目（跨册复用分开计）",
    ]
    counts = [
        Counter(k[0] for k in group)
        for group in (approved, voiced, released, staged, review)
    ]
    audio = {b["bookId"]: b["audioRefCount"] for b in read(manifest)["books"]}
    edits = Counter(k[0] for k in released & rewritten)
    output = []
    for book, details in sorted(verification["books"].items()):
        fields = [col[book] for col in counts]
        remaining = details["questions"] - fields[0] - fields[4]
        if remaining < 0:
            raise ValueError(book)
        output.append(
            [
                book,
                details["questions"],
                *fields,
                remaining,
                edits[book],
                fields[2] - edits[book],
                details["questions"] - fields[2],
                audio[book],
            ]
        )
    totals = [sum(r[i] for r in output) for i in range(1, len(cols))]
    with (WORK / "coverage.tmp").open("w", encoding="utf-8-sig", newline="") as fd:
        writer = csv.writer(fd)
        writer.writerows([cols, *output, ["总计", *totals]])
    (WORK / "coverage.tmp").replace(WORK / "coverage.csv")
    summary = dict(zip(cols[1:], totals))
    summary["资源版本"] = tag
    summary["更新时间"] = time.strftime("%Y-%m-%d %H:%M:%S %Z")
    atomic(WORK / "coverage.json", summary)
    print(summary)


if __name__ == "__main__":
    main()
