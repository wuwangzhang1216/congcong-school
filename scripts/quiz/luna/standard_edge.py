"""Follow committed Luna slots and render Edge audio as each response arrives."""

import asyncio
import sys
from collections import deque
import json
import time
from companion import MEDIA, VOICE, RequestLimiter, atomic, create, jobs, valid, decoder
from standard_store import D, connect, lock


async def main(*, directory=D, table="slots"):
    if table not in {"slots", "stem_slots"}:
        raise ValueError("unknown audio input")
    _guard = lock("edge" if table == "slots" else "stem-edge")
    db = connect()
    decoder()
    rate = 10
    checkpoint_rate = directory / "edge-progress.json"
    if table == "stem_slots" and checkpoint_rate.exists():
        rate = max(3, min(16, json.loads(checkpoint_rate.read_bytes())["rps"]))
    limiter = RequestLimiter(rate)
    # Alternate previous batches with newly arriving live questions.
    old, fresh = deque(), deque()
    pending = asyncio.Semaphore(0)
    alternate = False

    def enqueue(rel, live):
        (fresh if live else old).append(rel)
        pending.release()

    needed = {}
    known = {}
    ok = set()
    failed = {}
    cursor = 0
    # Resume only previously decoded clips. The iOS assembler decodes all clips again.
    checkpoint_file = directory / "voice-ready.json"
    cached = set()
    if checkpoint_file.is_file():
        for entry in json.loads(checkpoint_file.read_bytes()):
            cached.update([entry["question"], entry["explanation"], *entry["options"]])
        checkpoint_time = checkpoint_file.stat().st_mtime_ns

    def unmodified(rel):
        if rel not in cached:
            return False
        for root in (VOICE, MEDIA):
            p = root / rel
            try:
                stat = p.stat()
                if stat.st_size > 1000 and stat.st_mtime_ns <= checkpoint_time:
                    return True
            except FileNotFoundError:
                continue
        return False

    async def worker():
        nonlocal alternate
        while True:
            await pending.acquire()
            alternate = not alternate
            rel = (fresh if fresh and (alternate or not old) else old).popleft()
            try:
                if (
                    unmodified(rel)
                    or valid(VOICE / rel)
                    or valid(MEDIA / rel)
                    or await create(needed[rel], limiter)
                ):
                    ok.add(rel)
                else:
                    failed[rel] = time.time()
            except Exception as exc:
                print("retry", rel, type(exc).__name__)
                failed[rel] = time.time()

    def report():
        ready = [
            dict(
                book=b,
                lesson=lesson_id,
                slot=s,
                question=p[0],
                explanation=p[1],
                options=p[2:],
            )
            for (b, lesson_id, s), p in known.items()
            if all(k in ok for k in p)
        ]
        atomic(directory / "voice-ready.json", ready)
        info = dict(
            questions=len(known),
            complete=len(ready),
            unique=len(needed),
            ready=len(ok),
            pending=len(needed) - len(ok),
            retrying=len(failed),
            attempts=limiter.requests,
            retries=limiter.retries,
            rps=round(1 / limiter.interval, 2),
            updated=time.strftime("%F %T %Z"),
        )
        atomic(directory / "edge-progress.json", info)
        print(info, flush=True)

    workers = [asyncio.create_task(worker()) for _ in range(24)]
    last = 0
    checkpoint = time.monotonic()
    last_retry = 0
    while not (directory / "STOP").exists() and not (D / "STOP").exists():
        more = db.execute(
            f"select {table}.rowid,data,kind from {table} join calls using(uid) where {table}.rowid>? order by {table}.rowid limit 250",
            (cursor,),
        ).fetchall()
        for cursor, text, kind in more:
            row = json.loads(text)
            items = jobs(row)
            known[row["book"], row["lesson"], row["slot"]] = [
                i["audio_rel"] for i in items
            ]
            for item in items:
                rel = item["audio_rel"]
                if rel not in needed:
                    needed[rel] = item
                    enqueue(rel, kind == "standard")
        for rel, t in list(failed.items()):
            if time.time() - t > 180:
                del failed[rel]
                enqueue(rel, True)
        if time.monotonic() - checkpoint > 30:
            rate = 1 / limiter.interval
            if limiter.retries > last_retry:
                rate = max(3, rate * 0.65)
            elif not failed:
                rate = min(16, rate + 1)
            limiter.interval = 1 / rate
            last_retry = limiter.retries
            checkpoint = time.monotonic()
        if time.time() - last > 12 and not more:
            report()
            last = time.time()
        if not more and len(ok) == len(needed) and (directory / "DRAINED").exists():
            if not db.execute(
                f"select 1 from {table} where rowid>?", (cursor,)
            ).fetchone():
                report()
                break
        await asyncio.sleep(0.015 if more else 1)
    for task in workers:
        task.cancel()
    await asyncio.gather(*workers, return_exceptions=True)


if __name__ == "__main__":
    if "--stems" in sys.argv:
        from stem_plan import RUN

        asyncio.run(main(directory=RUN, table="stem_slots"))
    else:
        asyncio.run(main())
