"""Continuously validate committed readings and synthesize only distinct required speech."""

import asyncio
import json
import re
import time
import os
from companion import (
    speech,
    valid,
    create,
    RequestLimiter,
    MEDIA,
    VOICE,
    decoder,
    atomic,
)
from reading_content import init, collect, stats
from reading_run import RUN, lock, plan, connect, STOP
from ios_resources import to_aac
from plan import pack
from standard_store import durable


def read_grid(text):
    """Preserve the diagram on screen and give each row a distinct spoken name."""
    if re.fullmatch(r"[■□]+(?:／[■□]+)+", text):
        labels = {"■": "实格", "□": "空格"}
        return (
            "。".join(
                f"第{i}行，" + "，".join(labels[cell] for cell in row)
                for i, row in enumerate(text.split("／"), 1)
            )
            + "。"
        )
    if "■" in text and "□" in text:
        return (
            text.replace("■", "实心方格").replace("□", "空心方格").replace("／", "斜线")
        )
    return text


def attach(story, ref):
    clips = {}

    def audio(text, field):
        if ref["subject"] == "math":
            text = read_grid(text)
        if ref["subject"] == "english" and not re.search("[一-鿿]", text):
            text = re.sub(r"_{2,}", ", blank, ", text)
        item = speech(text, field, ref["subject"], ref["grade"])
        rel = item["audio_rel"]
        clips[rel] = item
        return "/audio/" + rel

    for sentence in story["sentences"]:
        sentence["audio"] = audio(sentence["text"], "sentence")
    for q in story["questions"]:
        q["audio"] = dict(
            question=audio(q["question"], "stem"),
            explanation=audio(q["explanation"], "explanation"),
            options=[audio(v, "options") for v in q["options"]],
        )
    return clips


async def main():
    _guard = lock("reading-content")
    db = connect()
    init(db)
    items = {j["slot"]: j for j in plan()}
    os.environ["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + os.getenv("PATH", "")
    decoder()
    limiter = RequestLimiter(14)
    needed, failed, stories = {}, {}, {}
    ok = set()
    queue = asyncio.Queue()
    cursor = 0

    async def worker():
        while True:
            rel = await queue.get()
            try:
                p = VOICE / rel if valid(VOICE / rel) else MEDIA / rel
                if valid(p) or await create(needed[rel], limiter):
                    await asyncio.to_thread(to_aac, p, decoder())
                    ok.add(rel)
                else:
                    raise ValueError("speech unavailable")
            except Exception as e:
                print(rel, type(e).__name__, str(e)[:120], flush=True)
                failed[rel] = time.monotonic()
            finally:
                queue.task_done()

    tasks = [asyncio.create_task(worker()) for _ in range(32)]
    last = 0
    retries = 0
    start = time.monotonic()
    while not STOP.exists() and not (RUN / "STOP-EDGE").exists():
        collect(db, items)
        for rowid, slot, data in db.execute(
            "select rowid,slot,data from readings where rowid>? order by rowid",
            (cursor,),
        ):
            cursor = rowid
            story = json.loads(data)
            refs = attach(story, items[slot]["ref"])
            stories[slot] = set(refs)
            for rel in refs:
                if rel in needed:
                    continue
                needed[rel] = refs[rel]
                queue.put_nowait(rel)
        now = time.monotonic()
        for rel, t in list(failed.items()):
            if now - t > 90:
                del failed[rel]
                queue.put_nowait(rel)
        if now - last > 12 or len(ok) == len(needed):
            complete = [slot for slot, paths in stories.items() if paths <= ok]
            progress = dict(
                **stats(db),
                voiced=len(complete),
                unique=len(needed),
                ready=len(ok),
                pending=len(needed) - len(ok),
                failed=len(failed),
                attempts=limiter.requests,
                retries=limiter.retries,
                rps=round(1 / limiter.interval, 1),
                updated=time.strftime("%F %T %Z"),
            )
            atomic(RUN / "edge-progress.json", progress)
            atomic(RUN / "voiced.json", complete)
            print(progress, flush=True)
            if len(complete) == len(items):
                durable(RUN / "VOICED", pack(progress).encode())
                break
            if now - start > 30:
                rate = 1 / limiter.interval
                limiter.interval = 1 / (
                    max(3, rate * 0.75)
                    if limiter.retries > retries + 1
                    else min(16, rate + 1)
                )
                start = now
                retries = limiter.retries
            last = now
        await asyncio.sleep(3)
    for task in tasks:
        task.cancel()
    await asyncio.gather(*tasks, return_exceptions=True)


if __name__ == "__main__":
    asyncio.run(main())
