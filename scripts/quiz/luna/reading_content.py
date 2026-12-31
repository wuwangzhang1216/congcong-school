"""Turn structured model output into child-facing, gradeable iOS reading tasks."""

import json
import random
import re
import unicodedata
from collections import Counter
from jsonschema import Draft202012Validator, ValidationError
from plan import MODEL, pack, read
from standard import require, RESP
from reading_plan import SCHEMA, KIND
from reading_extra import extras
from validate import check_answer, unique_object

PILOT_NOTES = {
    "science-g2up-54-qingdao-r3-u1-1": {
        "小院里的眼睛观察卡": "正文地点为公园，与标题小院不符。短句提问，简化低年级选项。"
    },
    "english-g6up-r3-u4-1": {
        "The Hobby Card Under the Bench": "标题出现的长凳无正文依据，需改用关键事件拟题。"
    },
}
validate = Draft202012Validator(SCHEMA).validate


def norm(text):
    return "".join(
        c for c in unicodedata.normalize("NFKC", text).casefold() if c.isalnum()
    )


def extract(raw):
    require(raw["model"] == MODEL and raw["status"] == "completed", "incomplete")
    parts = [p for x in raw["output"] if x["type"] == "message" for p in x["content"]]
    require(len(parts) == 1 and parts[0]["type"] == "output_text", "refused")
    x = json.loads(parts[0]["text"], object_pairs_hook=unique_object)
    validate(x)
    return x


def question(q, i, job, sentences):
    rng = random.Random(job["slot"] + f"/{i}")
    options = [x.strip() for x in q["parts"]]
    kind = q["kind"]
    answer = q["answer"].strip()
    ev = sorted(set(q["evidence"]))
    stem = q["stem"].strip()
    grade = job["ref"]["grade"]
    require(ev and all(1 <= e <= len(sentences) for e in ev), "evidence")
    require(
        stem and q["why"].strip() and len(stem) < 250, "empty or oversized question"
    )
    require(
        not any(re.search(r"https?://|<[^>]+>", s) for s in (stem, *options, q["why"])),
        "markup",
    )
    # Reading uppercase and lowercase is the lesson in these passages.
    # Avoid ambiguity with the app's A-D option labels and give Edge a vocal cue.
    if (
        kind in {"choice", "pairs"}
        and job["ref"]["subject"] == "english"
        and (
            any(o.upper() in list("ABCD") for o in options)
            or len({o.casefold() for o in options}) != len(options)
        )
    ):

        def label(v):
            if not re.fullmatch("[A-Za-z]", v):
                return v
            return ("Capital " if v.isupper() else "Small ") + v

        require(len(set(options)) == len(options), "repeated option")
        options = [label(v) for v in options]
        if kind == "choice":
            answer = label(answer)
    if kind == "true_false":
        answer = {"true": "对", "false": "错"}.get(answer.casefold(), answer)
    if kind == "choice":
        require(3 <= len(options) <= 4 and options.count(answer) == 1, "choice key")
        rng.shuffle(options)
        answer = "ABCD"[options.index(answer)]
    elif kind == "pairs":
        require(len(options) == 8, "pair count")
        kind = "matching"
        left, right = options[::2], options[1::2]
        permutation = list(range(4))
        rng.shuffle(permutation)
        if permutation == list(range(4)):
            permutation = [1, 2, 3, 0]
        options = left + [right[k] for k in permutation]
        answer = ",".join(
            f"{c}-{1 + permutation.index(k)}" for k, c in enumerate("ABCD")
        )
    elif kind == "order":
        kind = "word_order"
        require(
            len(options) >= 3 and all("," not in v for v in options), "order delimiters"
        )
        answer = ",".join(options)
        rng.shuffle(options)
        if answer == ",".join(options):
            options = options[1:] + options[:1]
    elif kind == "cloze":
        kind = "fill_blank_text"
        require(grade > 2 and re.findall("_+", stem) == ["___"], "blank")
        require(
            0 < len(answer) <= 24
            and any(answer.casefold() in x.casefold() for x in sentences),
            "cloze not verbatim",
        )
    elif kind == "number":
        kind = "fill_blank"
    if grade <= 2:
        require(
            max([len(x) for x in options] + [0]) <= 24 and len(stem) <= 60,
            "early reading load",
        )
    result = dict(
        id=i,
        type=kind,
        question=stem,
        options=options,
        answer=answer,
        skill=q["skill"],
        explanation=q["why"].strip(),
        evidence_sentence_indices=ev,
    )
    require(check_answer(result), "answer format " + kind)
    return result


def convert(job, raw):
    obj = extract(raw)
    ref = job["ref"]
    title = obj["title"].strip()
    en = ref["subject"] == "english"
    sentences = [v.strip() for v in obj["sentences"]]
    require(
        3 <= len(sentences) <= 100 and all(sentences) and norm(title), "title/sentences"
    )
    body = " ".join(sentences)
    require(not re.search("https?://|<[^>]+>|___", body + title), "article markup")
    if en:
        require(not re.search("[一-鿿]", body + title), "English language")
    size = len(re.findall(r"[A-Za-z]+(?:[’'-][A-Za-z]+)*" if en else r"[一-鿿]", body))
    lo, hi = job["bounds"]
    require(0.88 * lo <= size <= 1.13 * hi, f"length {size} expected {lo}-{hi}")
    # The second draft contains an extra recall task about the worker's duties.
    # Keep the ten that include the twist, its evidence, and transfer.
    if (
        job["slot"] == "chinese-g6up-r3-u4-3"
        and title == "终点线外的灰手套"
        and len(obj["questions"]) == 11
        and "主要负责" in obj["questions"][7]["stem"]
    ):
        del obj["questions"][7]
    require(len(obj["questions"]) == ref["count"], "question count")
    questions = [
        question(q, i, job, sentences) for i, q in enumerate(obj["questions"], 1)
    ]
    kinds = Counter(q["type"] for q in questions)
    require(
        set(kinds) >= {"word_order", "matching", "choice"} and kinds["true_false"] <= 1,
        "variety",
    )
    require(len(set(q["skill"] for q in questions)) >= 3, "skills")
    require(
        len(set(norm(q["question"]) for q in questions)) == len(questions),
        "duplicate task",
    )
    if title in PILOT_NOTES.get(job["slot"], {}):
        raise ValueError(PILOT_NOTES[job["slot"]][title])
    return dict(
        id=job["slot"],
        bookId=job["book"],
        unitNumber=job["unit"],
        unitTitle=ref["unit"],
        storyIndex=job["rank"],
        title=title,
        language="English" if en else "Chinese",
        lessonId=job["lesson"],
        focus=ref["focus"]["name"],
        readingLength=size,
        sentences=[dict(text=s) for s in sentences],
        questions=questions,
    )


def init(db):
    db.executescript("""
    CREATE TABLE IF NOT EXISTS readings(slot TEXT PRIMARY KEY,uid TEXT UNIQUE,book TEXT,
         body TEXT UNIQUE, title TEXT UNIQUE, data TEXT);
    CREATE TABLE IF NOT EXISTS reading_bad(uid TEXT PRIMARY KEY,slot TEXT,reason TEXT);
    """)


def collect(db, items):
    calls = db.execute(
        """select uid,job from calls where kind=? and state='received'
       and uid not in (select uid from readings) and uid not in (select uid from reading_bad)
       order by rowid""",
        (KIND,),
    ).fetchall()
    if any("#" in job for _, job in calls):
        items.update(extras(db))
    for uid, job in calls:
        slot = job.split("#")[0]
        try:
            row = convert(items[slot], read(RESP / (uid + ".json")))
            title = norm(row["title"])
            body = norm("".join(s["text"] for s in row["sentences"]))
            require(
                not db.execute(
                    "select 1 from readings where title=?", (title,)
                ).fetchone(),
                "duplicate title " + row["title"],
            )
            require(
                not db.execute(
                    "select 1 from readings where body=?", (body,)
                ).fetchone(),
                "duplicate story",
            )
            with db:
                db.execute(
                    "insert into readings values(?,?,?,?,?,?)",
                    (slot, uid, row["bookId"], body, title, pack(row)),
                )
        except (ValueError, ValidationError) as e:
            with db:
                db.execute(
                    "insert into reading_bad values(?,?,?)", (uid, slot, str(e)[:180])
                )
    return len(calls)


def stats(db):
    return dict(
        stories=db.execute("select count(*) from readings").fetchone()[0],
        questions=db.execute(
            "select ifnull(sum(json_array_length(data,'$.questions')),0) from readings"
        ).fetchone()[0],
        unresolved=db.execute(
            "select count(distinct slot) from reading_bad where slot not in(select slot from readings)"
        ).fetchone()[0],
        issues=dict(
            db.execute(
                "select reason,count(*) from reading_bad group by reason order by 2 desc limit 10"
            )
        ),
    )


if __name__ == "__main__":
    from reading_run import plan, connect, lock

    _guard = lock("reading-content")
    db = connect()
    init(db)
    collect(db, {j["slot"]: j for j in plan()})
    print(stats(db))
