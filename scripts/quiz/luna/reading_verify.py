"""Independently check staged text against classroom originals and reading speech identities."""

import csv
import json
import zipfile
from collections import Counter
from companion import WORK, atomic
from plan import read
from ios_resources import checksum
from standard_store import connect
from reading_stage import BASE, TARGET
from reading_run import plan, RUN
from reading_edge import attach


def verify():
    if not __debug__:
        raise RuntimeError("verification requires assertions")
    out = WORK / TARGET
    prior = WORK / BASE / "packs"
    pack = out / "packs"
    books = read(pack / "seed-index.json")["books"]
    assert len(books) == 95 and all(
        b["hasStories"] and not b.get("storySourceId") for b in books
    )
    expected = {
        slot: json.loads(raw)
        for slot, raw in connect().execute("select slot,data from readings")
    }
    jobs = {j["slot"]: j for j in plan()}
    summary = Counter()
    refs = set()
    ids = set()
    table = []
    active = Counter()
    for b in books:
        bid = b["id"]
        info = Counter()
        with (
            zipfile.ZipFile(pack / f"data-{bid}.zip") as data,
            zipfile.ZipFile(prior / f"data-{bid}.zip") as old,
            zipfile.ZipFile(pack / f"audio-ios-{bid}.zip") as media,
        ):
            files = {
                n
                for n in data.namelist()
                if n.endswith(".json") and not n.endswith("/stories.json")
            }
            assert files == {
                n
                for n in old.namelist()
                if n.endswith(".json") and not n.endswith("/stories.json")
            }
            assert not any(n.startswith("story-images/") for n in data.namelist())
            for name in files:
                raw = data.read(name)
                assert old.read(name) == raw, (name, "old material changed")
                if "/lessons/" in name:
                    info["classroom"] += len(json.loads(raw)["questions"])
            narrations = {i.filename for i in media.infolist() if i.file_size > 0}
            rows = json.loads(data.read(f"books/{bid}/stories.json"))["stories"]
            for row in rows:
                k = row["id"]
                assert k not in ids
                ids.add(k)
                template = expected.pop(k)
                template["subject"] = b["subject"]
                clips = attach(template, jobs[k]["ref"])
                assert template == row, k
                assert all(
                    "audio/" + rel[:-4] + ".m4a" in narrations for rel in clips
                ), k
                refs.update(clips)
                info["sentences"] += len(row["sentences"])
                info["stories"] += 1
                info["questions"] += len(row["questions"])
                info["options"] += sum(len(q["options"]) for q in row["questions"])
            summary.update(info)
            if not b.get("supersededBy"):
                active.update(info)
            table.append(
                [
                    bid,
                    b["fullName"],
                    "历史版" if b.get("supersededBy") else "在用",
                    info["stories"],
                    info["sentences"],
                    info["questions"],
                    info["classroom"],
                ]
            )
    assert (
        not expected
        and len(refs) == 165163
        and summary["questions"] == 26408
        and summary["classroom"] == 39560
    )
    print(summary, active, len(refs))
    with (RUN / "逐册验收.csv").open("w", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(
            [
                "教材编号",
                "教材名称",
                "版本",
                "新文章",
                "正文句子",
                "配套题",
                "原有课堂题",
            ]
        )
        w.writerows(table)
    atomic(
        RUN / "delivery.json",
        dict(
            totals=summary,
            current=active,
            audio=len(refs),
            manifest=checksum(pack / "ios-manifest.json"),
        ),
    )


if __name__ == "__main__":
    verify()
