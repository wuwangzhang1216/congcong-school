"""Bounded Edge speech production, with explicit language and validated paragraph alignment."""

import asyncio
import collections
import io
import json
import os
import random
import re
import sys
import time

from plan import RATE, VOICES, WORK, rows

sys.path.insert(0, str(WORK / "py"))
import av
import edge_tts
import numpy as np

OUT = WORK / "live"


def path(k):
    return OUT / k[:2] / (k + ".m4a")


def samples(data):
    with av.open(io.BytesIO(data)) as cont:
        frames = [
            fr.to_ndarray().reshape(-1).astype("float32") for fr in cont.decode(audio=0)
        ]
    if not frames:
        raise ValueError("empty")
    return np.concatenate(frames)


def encode(part):
    assert len(part) > 4200 and np.isfinite(part).all() and np.max(np.abs(part)) > 0.003
    # Keep attack and release, even on isolated phonemes and English endings.
    audible = np.flatnonzero(np.abs(part) > 0.002)
    part = part[max(0, audible[0] - 2160) : audible[-1] + 4800]
    peak = np.max(np.abs(part))
    if peak > 0.93:
        part *= 0.93 / peak
    buf = io.BytesIO()
    with av.open(buf, mode="w", format="mp4") as c:
        s = c.add_stream("aac", rate=24000)
        s.layout = "mono"
        s.bit_rate = 24000
        f = av.AudioFrame.from_ndarray(
            part.reshape(1, -1), format="fltp", layout="mono"
        )
        f.sample_rate = 24000
        for packet in s.encode(f):
            c.mux(packet)
        for packet in s.encode(None):
            c.mux(packet)
    data = buf.getvalue()
    if len(data) < 970:
        raise ValueError("empty encoded")
    return data


def divide(jobs, scripts, data, marks):
    pcm = samples(data)
    cuts = [0]
    if len(jobs) > 1:
        cursor = 0

        # Edge omits opening/closing quotation marks and normalizes spaces on
        # sentence boundaries. Match every pronounced letter/digit in order.
        def words(s):
            return re.sub(r"""[\s。，,.?!！？“”‘’"'…:：;；、]""", "", s)

        for source in scripts:
            line = words(source)
            if not line:
                raise ValueError("empty paragraph")
            acc = ""
            while len(acc) < len(line) and cursor < len(marks):
                acc += words(marks[cursor]["text"])
                cursor += 1
            if acc != line:
                raise ValueError("alignment")
            if cursor == len(marks):
                break
            t = round(marks[cursor]["offset"] * 0.0024)
            # A paragraph must end in a clearly silent gap before the next attack.
            lo = max(0, t - 13000)
            hi = min(len(pcm), t + 6500)
            area = np.abs(pcm[lo:hi])
            mask = np.where(area > 0.005)[0]
            gaps = np.diff(np.r_[-1, mask, len(area)])
            i = gaps.argmax()
            l = lo + (mask[i - 1] if i else 0)
            h = l + gaps[i]
            if gaps[i] < 4800 or l > t + 2400 or h < t - 3200:
                raise ValueError("inexact split")
            cuts.append((l + h) // 2)
        if len(cuts) != len(jobs) or cursor != len(marks):
            raise ValueError("alignment count")
    cuts.append(len(pcm))
    for r, a, b in zip(jobs, cuts, cuts[1:]):
        dst = path(r["id"])
        if dst.exists():
            continue
        packet = encode(pcm[int(a) : int(b)])
        dst.parent.mkdir(parents=True, exist_ok=True)
        tmp = dst.with_suffix(".temp" + str(os.getpid()))
        tmp.write_bytes(packet)
        tmp.replace(dst)


class Batch:
    def __init__(self):
        self.next = 0
        self.counts = collections.Counter()
        self.started = time.monotonic()

    async def request(self, jobs):
        delay = self.next - time.monotonic()
        self.next = max(self.next, time.monotonic()) + 1 / float(
            os.getenv("EDGE_RPS", "8")
        )
        if delay > 0:
            await asyncio.sleep(delay)
        lang = jobs[0]["lang"]
        scripts = [j["spoken"].strip() for j in jobs]
        if len(jobs) > 1:
            scripts = [
                s
                if s.rstrip('”’"').endswith(tuple("。！？.!?"))
                else s + ("。" if lang == "zh" else ".")
                for s in scripts
            ]
        audio = bytearray()
        marks = []
        self.counts["requests"] += 1
        async for part in edge_tts.Communicate(
            "\n".join(scripts),
            VOICES[lang],
            rate=RATE,
            boundary="SentenceBoundary",
            max_retries=1,
        ).stream():
            if part["type"] == "audio":
                audio.extend(part["data"])
            if part["type"] == "SentenceBoundary":
                marks.append(part)
        # Edge should echo exactly the text for every paragraph before we split it.
        await asyncio.to_thread(divide, jobs, scripts, audio, marks)

    async def run(self, base):
        names = {}
        for name in base:
            for j in rows(WORK / (name + ".jobs")):
                names[j["id"]] = j
        q = asyncio.Queue()
        inputs = {}
        for k, r in names.items():
            if path(k).exists():
                continue
            group = (r["lang"], len(r["spoken"]) > 7)
            inputs.setdefault(group, []).append(r)
        for (lang, long), lst in inputs.items():
            batch = []
            for j in lst:
                if (
                    len(batch) >= int(os.getenv("EDGE_BATCH", "9"))
                    or sum(len(i["spoken"]) for i in batch) + len(j["spoken"]) > 275
                ):
                    if batch:
                        q.put_nowait((batch, 0))
                    batch = []
                batch.append(j)
            if batch:
                q.put_nowait((batch, 0))
        total = sum(len(v) for v in inputs.values())

        def stat():
            print(
                time.strftime("%H:%M:%S"),
                dict(self.counts),
                "of",
                total,
                "q",
                q.qsize(),
                "s",
                round(time.monotonic() - self.started),
                flush=True,
            )

        async def worker():
            while True:
                jobs, n = await q.get()
                jobs = [r for r in jobs if not path(r["id"]).exists()]
                try:
                    if not jobs:
                        continue
                    await self.request(jobs)
                    self.counts["done"] += len(jobs)
                except Exception as e:
                    reason = type(e).__name__ + (
                        " " + str(e)[:24] if isinstance(e, ValueError) else ""
                    )
                    self.counts[reason] += 1
                    if self.counts[reason] < 3:
                        print("Retry", reason, repr(e)[:158], len(jobs), flush=True)
                    if len(jobs) > 1 and (isinstance(e, ValueError) or n >= 1):
                        mid = len(jobs) // 2
                        for chunk in [jobs[:mid], jobs[mid:]]:
                            q.put_nowait((chunk, 0))
                    elif n < 3:
                        await asyncio.sleep((1.6**n) + random.random())
                        q.put_nowait((jobs, n + 1))
                    else:
                        self.counts["failed"] += 1
                        with open(WORK / "retry.jsonl", "a") as f:
                            f.write(json.dumps(jobs[0], ensure_ascii=False) + "\n")
                finally:
                    q.task_done()

        tasks = [
            asyncio.create_task(worker())
            for _ in range(int(os.getenv("EDGE_WORKERS", "24")))
        ]
        stat()
        while True:
            try:
                await asyncio.wait_for(q.join(), timeout=12)
                break
            except TimeoutError:
                stat()
        stat()
        for t in tasks:
            t.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


if __name__ == "__main__":
    asyncio.run(Batch().run(sys.argv[1:]))
