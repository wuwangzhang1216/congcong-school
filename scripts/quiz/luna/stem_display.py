"""Presentation fixes for certain literal blanks and the tap-to-pair board."""

import asyncio
import re
from companion import MEDIA, VOICE, RequestLimiter, create, jobs, valid
from standard import require
from plan import pack
from stem_plan import RUN
from standard_store import durable

# In a numeric expression, draw a blank while leaving the spoken cue alone.
GAP = re.compile(
    r"空格(?=[×÷＝＋－+\-*/=]|(?:颗|千克|厘米|小时|分钟|个|元|米|只|本|朵|支|张|块|人|辆|克|岁|条|根|升|分米|平方厘米|平方米|千米|袋|盒|瓶|天|页|角|倍|组|棵|次|套|枚|把|度|份|双)(?:[，。？！；、,.:?]|$))"
)


def adapt(q):
    q = dict(q)
    if q["type"] in {"calculation", "fill_blank"}:
        q["question"] = GAP.sub("____", q["question"])
    t = q.get("numberTask", {}).get("visual", {})
    if t.get("kind") == "compare":
        changes = [
            (
                "菜园管理员想给兔子每人发一根萝卜。看图把兔子和萝卜一个配一个，再选出两组的数量关系。",
                "每只兔子分一根萝卜。点一点，配成对。谁多，还是同样多？",
            ),
            (
                "把图中兔子和萝卜按一个对一个来连线，之后应给这张配对图贴上哪句说明？",
                "点一列，把一只兔子和一根萝卜配成对。配完后，你发现了什么？",
            ),
            (
                "每连好一对，就把这只兔子和这根萝卜都算作已经配好。",
                "点一列配一对，再看看有没有剩下的兔子或萝卜。",
            ),
        ]
        for field in ("question", "spoken", "hint", "explanation"):
            q[field] = dict(changes).get(q[field], q[field])
    return q


async def apply(rows, voices, keys):
    index = {(v["book"], v["lesson"], v["slot"]): v for v in voices}
    edits = []
    limiter = RequestLimiter(4)
    for k in sorted(keys):
        r = rows[k]
        old = r["candidate"]
        q = adapt(old)
        if q == old:
            continue
        changes = {f: q[f] for f in q if old[f] != q[f]}
        require(
            set(changes) <= {"question", "spoken", "hint", "explanation"},
            "changed exercise",
        )
        r["candidate"] = q
        v = index[k]
        clips = jobs(r)
        for item in clips[:2]:
            rel = item["audio_rel"]
            if not valid(VOICE / rel) and not valid(MEDIA / rel):
                require(await create(item, limiter), "new narration unavailable")
        v["question"], v["explanation"] = [item["audio_rel"] for item in clips[:2]]
        edits.append(dict(key=k, changes=changes))
    durable(RUN / "display-edits.json", pack(edits).encode())
    durable(RUN / "final-voices.json", pack([index[k] for k in sorted(keys)]).encode())


def polish(rows, voices, keys):
    asyncio.run(apply(rows, voices, keys))
