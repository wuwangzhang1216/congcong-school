"""Regenerate the isolated iOS praise clips with the lesson pack's Edge speakers.

Run from the repository root with .venv-luna/bin/python -B scripts/tts/ios17/encouragement.py.
These interjections have their own pacing and gain, independent of lesson narration.
"""

import asyncio
import io

from plan import ROOT, VOICES
from synthesize import av, edge_tts, np, samples

FOLDER = ROOT / "apps/mobile/ChinaTextbookStudy/Resources/Encouragement"
SAMPLE_RATE = 24_000
RATES = {"zh": "+11%", "en": "+6%"}
LINES = {
    "zh-1": "答对了！",
    "zh-2": "漂亮！",
    "zh-3": "真棒！",
    "zh-4": "好样的！",
    "zh-5": "做得真好！",
    "zh-6": "没错！",
    "zh-7": "好极了！",
    "zh-8": "厉害！",
    "zh-9": "就是这样！",
    "zh-10": "太厉害了！",
    "zh-15": "干得漂亮！",
    "retry": "这次做对了！",
    "en-1": "You got it!",
    "en-2": "Nice!",
    "en-3": "Great job!",
    "en-4": "Perfect!",
    "en-5": "Unbelievable!",
    "en-6": "Well done!",
    "en-7": "Amazing!",
    "en-8": "Excellent!",
    "en-10": "Incredible!",
    "en-15": "Fantastic!",
    "en-retry": "You did it!",
}


def encode_praise(pcm):
    """Leave room for initial consonants and soften only the end of the quiet tail."""
    audible = np.flatnonzero(np.abs(pcm) > 0.003)
    if not audible.size or not np.isfinite(pcm).all():
        raise ValueError("Empty or invalid speech")
    part = pcm[max(0, audible[0] - 410) : audible[-1] + 1250].copy()
    if not 0.18 < len(part) / SAMPLE_RATE < 2.5 or np.std(part) == 0:
        raise ValueError("Unexpected praise length or level")
    part *= min(0.84 / np.max(np.abs(part)), 0.128 / np.std(part))
    part[-440:] *= np.linspace(1, 0, 440)

    output = io.BytesIO()
    with av.open(output, mode="w", format="mp4") as container:
        stream = container.add_stream("aac", rate=SAMPLE_RATE)
        stream.layout = "mono"
        stream.bit_rate = 84_000
        frame = av.AudioFrame.from_ndarray(part.reshape(1, -1), format="fltp", layout="mono")
        frame.sample_rate = SAMPLE_RATE
        for packet in stream.encode(frame):
            container.mux(packet)
        for packet in stream.encode(None):
            container.mux(packet)
    return output.getvalue()


def validate(data):
    with av.open(io.BytesIO(data)) as container:
        stream = container.streams.audio[0]
        if stream.name != "aac" or stream.rate != SAMPLE_RATE or stream.channels != 1:
            raise ValueError("Expected mono 24 kHz AAC")
    pcm = samples(data)
    duration = len(pcm) / SAMPLE_RATE
    if not 0.35 < duration < 2.5 or not np.isfinite(pcm).all():
        raise ValueError("Unexpected decoded speech")
    if not 0.05 < np.std(pcm) < 0.16 or np.max(np.abs(pcm)) >= 1:
        raise ValueError("Clipped or inaudible praise")
    if np.max(np.abs(pcm[-240:])) > 0.01:
        raise ValueError("Abrupt ending")
    return duration


async def synthesize(text, lang):
    for attempt in range(3):
        try:
            speech = edge_tts.Communicate(text, VOICES[lang], rate=RATES[lang], pitch="+0Hz")
            raw = bytearray()
            async for part in speech.stream():
                if part["type"] == "audio":
                    raw.extend(part["data"])
            data = encode_praise(samples(raw))
            validate(data)
            return data
        except Exception:
            if attempt == 2:
                raise
            await asyncio.sleep(1 + attempt)


async def generate():
    # Keep the existing set intact until every line decodes and passes inspection.
    recordings = {}
    for name, text in LINES.items():
        lang = "en" if name.startswith("en-") else "zh"
        recordings[name] = await synthesize(text, lang)
        print(name, VOICES[lang], RATES[lang], text, flush=True)
    if len(set(recordings.values())) != len(LINES):
        raise ValueError("Duplicate praise recordings")
    FOLDER.mkdir(parents=True, exist_ok=True)
    for name, data in recordings.items():
        (FOLDER / f"praise-{name}.m4a").write_bytes(data)


if __name__ == "__main__":
    asyncio.run(generate())
