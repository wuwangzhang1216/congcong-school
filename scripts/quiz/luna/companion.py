"""Post-screen Edge worker. Consume only the pinned plan, never submit model requests."""

import argparse, asyncio, fcntl, json, os, re, sqlite3, sys, time
from mutagen.mp3 import MP3
from plan import OUT, ROOT, digest, pack, read

sys.path.insert(0, str(ROOT / "scripts/tts"))
from edge_tts_batch import RequestLimiter, synth_one, DEFAULT_VOICE_ZH, DEFAULT_VOICE_EN
from math_speech import math_speech
from functools import lru_cache

sys.path.insert(0, str(ROOT / "scripts"))
from ios_resources import meter, check
from pinyin_speech import pinyin_speech

WORK = ROOT / "dist/ios-sync"
MEDIA = WORK / "edge"
VOICE = OUT / "edge"
RATE = "-5%"
LABELS = {
    ":": "冒号",
    "。”": "句号，后双引号",
    "：“": "冒号，前双引号",
    "（": "左括号",
    "）": "右括号",
    "－": "减号",
    "＋": "加号",
    "≈": "约等于",
    "(": "左括号",
    ")": "右括号",
    "，": "逗号",
    "、": "顿号",
    "。": "句号",
    "？": "问号",
    "！": "感叹号",
    "：": "冒号",
    "；": "分号",
    "——": "破折号",
    "“”": "双引号",
    "“": "前双引号",
    "”": "后双引号",
    "＝": "等号",
    "=": "等号",
    "−": "减号",
    "-": "减号",
    "÷": "除号",
    "×": "乘号",
    "+": "加号",
    "℃": "摄氏度",
    "<": "小于号",
    ">": "大于号",
    "《》": "书名号",
    "‘’": "单引号",
    "/ʌ/": "the vowel sound in cup",
    "/ŋ/": "the final sound in sing",
    "?": "问号",
    ".": "句号",
    ",": "逗号",
}


def atomic(path, obj):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(pack(obj))
    tmp.replace(path)


def speech(text, field, subject="", grade=0):
    text = text.strip()
    if field != "question":
        tight = re.sub(r"\s+", "", text)
        if tight in LABELS:
            text = LABELS[tight]
        elif tight and all(x in LABELS for x in tight):
            text = "，".join(LABELS[x] for x in tight)
        text = re.sub(r"_{2,}|[（(]\s*[)）]", "，空格，", text)
        if subject == "chinese" and grade == 1:
            text = pinyin_speech(text) or text
        text = math_speech(text)
        text = (
            text.replace(r"\times", "乘以")
            .replace(r"\div", "除以")
            .replace(r"\bigcirc", "圆圈")
        )
    english = not re.search("[一-鿿]", text) and bool(re.search("[a-zA-Z]", text))
    voice = DEFAULT_VOICE_EN if english else DEFAULT_VOICE_ZH
    key = digest(pack(["edge", voice, RATE, text]).encode())
    return dict(
        hash=key,
        audio_rel=f"{key[:2]}/{key}.mp3",
        text=text,
        language="English" if english else "Chinese",
        subject=subject,
        grade=grade,
        field=field,
    )


@lru_cache(maxsize=1)
def decoder():
    return meter()


@lru_cache(maxsize=300000)
def audible(path, mtime):
    try:
        if path.stat().st_size <= 1000 or not 0.25 < MP3(path).info.length < 120:
            return False
        check(decoder(), path, path.read_bytes())
        return True
    except (ValueError, OSError):
        return False


def valid(path):
    try:
        return audible(path, path.stat().st_mtime_ns)
    except Exception:
        return False


def approved_folders():
    plan = read(OUT / "plan.json")
    with sqlite3.connect(f"file:{ROOT}/.git/luna-usage.sqlite?mode=ro", uri=True) as db:
        ids = dict(db.execute("SELECT hash,id FROM jobs WHERE id IS NOT NULL"))
    for b in plan["batches"]:
        jid = ids.get(b["sha256"])
        if jid and (OUT / jid / "quality.json").exists():
            yield OUT / jid
    for b in sorted((OUT / "repairs").glob("*/quality.json")):
        yield b.parent


def rows(folder):
    count = 0
    with open(folder / "screened.jsonl") as handle:
        for line in handle:
            entry = json.loads(line)
            q = entry["candidate"]
            if (
                entry["errors"]
                or q["action"] == "review"
                or entry["verdict"]["risk"] != "ok"
            ):
                raise ValueError(f"unscreened row in {folder.name}")
            if (
                entry["slot"] != q["slot"]
                or q["answer"].strip() != entry["verdict"]["answer"].strip()
            ):
                raise ValueError("slot/answer mismatch")
            yield entry
            count += 1
    if read(folder / "quality.json")["passed"] != count:
        raise ValueError("screened total mismatch")


SHAPES = {
    "▱":"上边和下边一样长，左右两条边朝同一个方向倾斜。",
    "▭":"有四个直角，横边比竖边长。",
    "△":"三条直边围成，能看到三个角。",
    "○":"一条弯线围成，没有直边，也没有角。",
}


def jobs(row):
    q = row["candidate"]
    text = [("question", q["spoken"]), ("explanation", q["explanation"])]
    # Name-to-picture matching needs a description, not a spoken copy of the left label.
    if q.get("type") == "matching" and set(q["options"]) == set(SHAPES) | {"长方形", "圆", "三角形", "平行四边形"}:
        text.extend(("options",SHAPES.get(o,o)) for o in q["options"])
        spoken = q["explanation"]
        for glyph, description in SHAPES.items():
            spoken = spoken.replace(glyph, "图中" + description.rstrip("。") + "的那个")
        text[1] = ("explanation", spoken)
    else:
        text.extend(("options", o) for o in q["options"])
    return [speech(v, k, row["subject"], row["grade"]) for k, v in text]


async def create(item, limiter, target=MEDIA):
    """Validate temporary MP3s before exposing them to any packager."""
    rel = item["audio_rel"]
    dst = target / rel
    if valid(dst):
        return True
    tmp = target / ".pending" / str(os.getpid())
    path = tmp / rel
    path.unlink(missing_ok=True)
    ok, _ = await synth_one(
        item,
        tmp,
        RATE,
        "+0%",
        "+0Hz",
        DEFAULT_VOICE_ZH,
        DEFAULT_VOICE_EN,
        max_retries=3,
        limiter=limiter,
    )
    if ok and valid(path):
        dst.parent.mkdir(parents=True, exist_ok=True)
        path.replace(dst)
        return True
    path.unlink(missing_ok=True)
    return False


async def run(args):
    WORK.mkdir(parents=True, exist_ok=True)
    with open(WORK / "companion.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        await process(args)


async def process(args):
    checked, requested, failures, processed = set(), {}, {}, {}
    known = {}
    external = {}
    limiter = RequestLimiter(min(args.rps, 4))
    last_retries = 0
    queue = asyncio.Queue()
    local = asyncio.Queue()

    def scan():
        for folder in approved_folders():
            if folder in processed:
                continue
            group = list(rows(folder))
            processed[folder] = group
            for row in group:
                clips = jobs(row)
                identity = (row["book"], row["lesson"], row["slot"])
                if identity in known:
                    raise ValueError("duplicate approved slot")
                known[identity] = [c["audio_rel"] for c in clips]
                for c in clips:
                    rel = c["audio_rel"]
                    if rel in requested:
                        continue
                    requested[rel] = c
                    if (VOICE / rel).is_file() or (MEDIA / rel).is_file():
                        local.put_nowait(rel)
                    elif (
                        c["field"] == "question"
                        and folder.parent == OUT
                        and not args.once
                        and not (folder / "voice-status.json").exists()
                        and not (folder / "quality-hold.txt").exists()
                    ):
                        # Let the original stem generator finish first.
                        external[rel] = (folder, time.monotonic())
                    else:
                        queue.put_nowait(rel)
            print("queued", folder.name, len(group), len(requested), flush=True)
        for rel, (folder, start) in list(external.items()):
            if valid(VOICE / rel):
                checked.add(rel)
            elif (
                (folder / "voice-status.json").exists()
                or (folder / "quality-hold.txt").exists()
                or time.monotonic() - start > 21600
            ):
                queue.put_nowait(rel)
            else:
                continue
            del external[rel]

    def snapshot():
        full = [
            dict(
                book=b,
                lesson=l,
                slot=s,
                question=clips[0],
                explanation=clips[1],
                options=clips[2:],
            )
            for (b, l, s), clips in known.items()
            if all(c in checked for c in clips)
        ]
        atomic(WORK / "voice-ready.json", full)
        status = dict(
            approved=len(known),
            complete=len(full),
            unique=len(requested),
            ready=len(checked),
            pending=len(requested) - len(checked),
            failed=len(failures),
            rps=round(1 / limiter.interval, 2),
            retries=limiter.retries,
            batches=len(processed),
            updated=time.strftime("%Y-%m-%d %H:%M:%S %Z"),
        )
        atomic(WORK / "voice-status.json", status)
        atomic(WORK / "voice-retry.json", [requested[k] for k in failures])
        print(status, flush=True)

    async def verify_cached():
        while True:
            rel = await local.get()
            try:
                if await asyncio.to_thread(
                    lambda: valid(VOICE / rel) or valid(MEDIA / rel)
                ):
                    checked.add(rel)
                else:
                    queue.put_nowait(rel)
            finally:
                local.task_done()

    async def worker():
        while True:
            rel = await queue.get()
            try:
                # Reuse any stem just produced by the primary generation queue.
                if valid(VOICE / rel) or await create(requested[rel], limiter):
                    checked.add(rel)
                    failures.pop(rel, None)
                else:
                    failures[rel] = time.time()
            except Exception as exc:
                print("retry", rel, type(exc).__name__, flush=True)
                failures[rel] = time.time()
            finally:
                queue.task_done()

    workers = [asyncio.create_task(worker()) for _ in range(args.workers)]
    workers += [asyncio.create_task(verify_cached()) for _ in range(5)]

    async def drain():
        await local.join()
        await queue.join()

    finished = None
    while not (OUT / "PAUSE").exists():
        try:
            scan()
        except (FileNotFoundError, json.JSONDecodeError):
            if args.once:
                raise
            await asyncio.sleep(5)
            continue
        # Keep the last complete startup checkpoint until cached clips have
        # been revalidated. Network synthesis runs while the cache is checked.
        if local.empty():
            snapshot()
        if args.once:
            if finished is None:
                finished = asyncio.create_task(drain())
            done, _ = await asyncio.wait([finished], timeout=20)
            if done:
                finished.result()
                snapshot()
                break
        elif len(checked) == len(requested) and (WORK / "FINALIZED").exists():
            break
        else:
            await asyncio.sleep(20)
        # Respect the shared cooldown and reduce throughput on any retry.
        rate = 1 / limiter.interval
        if limiter.retries > last_retries:
            rate = max(min(1, args.rps), rate / 2)
        elif not queue.empty():
            rate = min(args.rps, rate + 2)
        else:
            rate = min(args.rps, 4)
        limiter.interval = 1 / rate
        last_retries = limiter.retries
        for rel, t in list(failures.items()):
            if time.time() - t > 300:
                del failures[rel]
                queue.put_nowait(rel)
    for task in workers:
        task.cancel()
    await asyncio.gather(*workers, return_exceptions=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--once", action="store_true")
    p.add_argument("--workers", type=int, default=5)
    p.add_argument("--rps", type=float, default=3)
    asyncio.run(run(p.parse_args()))
