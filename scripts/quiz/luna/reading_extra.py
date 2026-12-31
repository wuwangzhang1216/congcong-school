"""Quarantine lost responses. Never replay them or reclaim the reserved cost."""

import json
from plan import DATA, read, pack
from standard import RESP, require
from reading_plan import KIND


def extras(db):
    db.execute(
        "create table if not exists reading_extras(slot text primary key, data text, original text)"
    )
    return {
        slot: json.loads(data)
        for slot, data in db.execute("select slot,data from reading_extras")
    }


def substitute(item, prior, index):
    # Select another lesson in this unit. Never ask for the lost article.
    folder = DATA / "books" / prior["book"]
    unit = next(
        u
        for u in read(folder / "outline.json")["units"]
        if u["unit_number"] == prior["unit"]
    )
    lessons = [
        read(f) for f in sorted((folder / "lessons").glob("*.json")) if "-kp" in f.name
    ]
    options = [
        lesson
        for lesson in lessons
        if lesson["unitNumber"] == prior["unit"]
        and lesson.get("knowledge")
        and lesson["id"] != prior["lesson"]
    ]
    occupied = {j["lesson"] for j in item.values() if j["book"] == prior["book"]}
    options.sort(key=lambda lesson: (lesson["id"] in occupied, lesson["kpIndex"]))
    alt = json.loads(pack(prior))
    ref = alt["ref"]
    if options:
        lesson = options[0]
        alt["lesson"] = lesson["id"]
        ref["focus"] = unit["knowledge_points"][lesson["kpIndex"]]
        ref["concept"] = str(lesson["knowledge"].get("core_concept", ""))[:400]
        ref["misconceptions"] = str(lesson["knowledge"].get("common_mistakes", ""))[
            :220
        ]
    else:
        ref["extension"] = (
            "同一目标的新场景迁移任务。写成两名伙伴一问一答的课堂小剧场，结尾处理一个真正的反例。"
        )
    ref["style"] = "校园小记者的现场采访，分辨两种意见并用证据解决问题"
    ref["scene"] = "校园创意节的作品展台"
    ref["slot"] = prior["slot"] + "-extra" + str(index)
    ref["exclude"] = [prior["ref"]["scene"], prior["ref"]["style"]]
    require(
        ref["scene"] != prior["ref"]["scene"] or alt["lesson"] != prior["lesson"],
        "no alternative",
    )
    return alt


def quarantine(db, items):
    current = extras(db)
    items.update(current)
    pending = db.execute(
        """select uid,job,details from calls where state='held' and kind=?
        and uid not in (select uid from reading_bad)""",
        (KIND,),
    ).fetchall()
    for uid, job, detail in pending:
        slot = job.split("#")[0]
        require(
            detail == "InternalServerError 520"
            and not (RESP / (uid + ".json")).exists(),
            "ambiguous transport error",
        )
        require(slot not in current, "check multiple lost requests for one slot")
        alt = substitute(items, items[slot], 1)
        with db:
            db.execute(
                "insert into reading_extras values(?,?,?)", (slot, pack(alt), uid)
            )
            db.execute(
                "insert into reading_bad values(?,?,?)",
                (uid, slot, "另选本单元拓展主题，不能使用原场景"),
            )
        items[slot] = alt
        print("quarantined", job, alt["lesson"], flush=True)
