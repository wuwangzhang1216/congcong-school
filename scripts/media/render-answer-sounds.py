"""Reproduce the 14 original iOS answer effects with NumPy.

Calibration offsets are the measured 400 ms peak momentary loudness (LUFS,
EBU R128) of each unscaled render. They keep the approved mix reproducible
without a runtime loudness meter. Re-measure after edits to the resonators.
"""

from pathlib import Path
import wave
import numpy as np

FOLDER = (
    Path(__file__).resolve().parents[2]
    / "apps/mobile/ChinaTextbookStudy/Resources/AnswerSounds"
)
sr = 44100
ACCENT = 0.119
ORDINARY = (-3.9, -4.1, -3.9, -3.9, -4.4, -4.6, -4.4, -4.0, -4.2)
MILESTONES = {3: -4.0, 5: -4.5, 10: -4.0}


def env(t, rise, fall):
    x = np.maximum(t, 0)
    return -np.expm1(-x / rise) * np.exp(-x / fall)


def body(t, f, life, rise=0.002, p=0, tension=0):
    x = np.maximum(t, 0)
    return env(t, rise, life) * np.sin(
        2 * np.pi * (x * f + tension * (-np.expm1(-x / 0.006))) + p
    )


def haze(x, depth):
    rng = np.random.default_rng(5951)
    rev = x.copy()
    for i in range(117):
        d = rng.uniform(0.013, 0.36)
        k = int(d * sr)
        rev[k:] += x[:-k] * depth * rng.uniform(-1, 1) * np.exp(-d * 8.0)
    return rev


def chime(step=0, tier=0):
    # Dimensional scale varies subtly between answers, without an end-of-run pitch spiral.
    t = np.arange(round((1.35 + (0.42 if tier else 0)) * sr)) / sr
    n = np.random.default_rng(182 + step)
    level = {0: 0, 3: 0.24, 5: 0.62, 10: 1}[tier]
    x = np.zeros_like(t)
    for i, dt in enumerate([0.0, ACCENT]):
        z = t - dt
        f = [394, 488][i] * (1 + (0.0025 * step))
        shell = [1576, 1952][i] * (1 + 0.004 * step)
        # Hollow ceramic touches. Short, high partials carry the attack.
        a = (
            0.8 * body(z, shell, [0.095, 0.102][i], 0.0011, p=0.7, tension=0.05)
            + 0.37 * body(z, shell * 0.752, 0.047, 0.0016, p=-1.2)
            + (0.34 - 0.015 * level)
            * body(z, shell * 1.50, 0.054, 0.0007, p=0.9, tension=-0.11)
            + (0.214 + 0.007 * level) * body(z, shell * 2.02, 0.049, 0.0006, p=-0.31)
            + 0.18 * body(z, 1.98 * f, 0.058, 0.0022, p=0.3)
        )
        a += 0.32 * body(z, shell - 3.4, 0.086, 0.006, p=0.2)
        # Round early body, then a short crossfade to diffuse, lower energy resonance.
        a += (0.81 - 0.16 * level) * body(z, f, 0.139, 0.0038, p=-0.2, tension=0.04)
        a += 0.30 * body(z, f * 0.996, 0.214, 0.025, p=1.08)
        noise = n.standard_normal(len(z))
        grain = np.convolve(noise, np.hanning(9) / 4, mode="same")
        a += 0.14 * grain * env(z, 0.00035, 0.006)
        x += a * [0.865, 1.101 - 0.089 * level][i]
        for k in [-1, 1]:
            x += 0.118 * body(z, f + k * 1.29, 0.28, 0.084, p=k * 0.86)
    b = t - ACCENT
    if tier:
        # Unpitched spray and high, scattered resonances, different emphasis per milestone.
        for i in range(61):
            pos = n.uniform(0, 0.19 + 0.17 * level)
            freq = n.uniform(1250, 4800)
            x += (
                level
                * 0.065
                * body(
                    b - pos,
                    freq,
                    n.uniform(0.04, 0.154),
                    n.uniform(0.002, 0.012),
                    p=n.uniform(0, 6),
                    tension=n.uniform(-0.3, 0.1),
                )
            )
        for d, f in zip([0, 0.024, 0.073, 0.11], [2341, 3102, 3318, 2756]):
            x += level * 0.12 * body(b - d, f, 0.086, 0.007, p=1.4, tension=0.34)
        for f in [1034, 1280, 1598, 2261]:
            for c in [-3.4, 3.4]:
                x += (
                    level
                    * 0.068
                    * body(b - 0.015, f + c, 0.295, 0.054, p=n.uniform(0, 6))
                )
    for k in range(19):
        dt = n.uniform(0.00, 0.027) + (ACCENT if k % 2 else 0)
        x += (0.036 + 0.065 * level) * body(
            t - dt, n.uniform(5120, 7540), 0.049, 0.003, p=n.uniform(0, 6), tension=0.48
        )
    x = haze(x, 0.144 + level * 0.068)
    # Gentle upper-band duck after touch, without dropping the lower tail.
    soft = np.convolve(x, np.hanning(79) / 39, mode="same")
    u = np.clip((t - 0.198) / 0.112, 0, 1)
    x = x + (0.50 - 0.22 * level) * (soft - x) * (u * u * (3 - 2 * u))
    # A low room response that carries the body past the crisp upper attack.
    for k, detune in enumerate([-0.11, 0.158]):
        x += (0.287 - 0.033 * level) * body(
            b,
            394 * (1 + 0.0025 * step) + detune,
            0.293 + 0.088 * level,
            0.111,
            p=-0.6 + 0.13 * k,
        )
        x += (0.332 - 0.042 * level) * body(
            b,
            488 * (1 + 0.0025 * step) + detune,
            0.305 + 0.088 * level,
            0.127,
            p=0.33 + 0.08 * k,
        )
    for i, q in enumerate([394, 488]):
        for off in [-2, 1.8]:
            x += 0.103 * body(
                t - i * ACCENT,
                3 * q * (1 + 0.0025 * step) + off,
                0.28,
                0.03,
                p=off * 0.31,
            )
    if tier:
        # An airy release, with a soft lower wash that diffuses instead of whistling.
        cloud = t * 0
        for i in range(36):
            hz = n.uniform(973, 4360)
            cloud += body(
                b - n.uniform(0.01, 0.12),
                hz,
                0.25,
                0.066,
                p=n.uniform(0, 6),
                tension=0.19,
            )
        x += 0.065 * level * cloud
        for j in range(22):
            k = n.uniform(0.008, 0.23)
            g = n.choice([2850, 3340, 3950, 4260]) + n.uniform(-30, 30)
            x += (
                level
                * 0.099
                * body(b - k, g, 0.046, 0.003, p=n.uniform(0, 6), tension=-0.3)
            )
        for hz in [797, 1198, 1594]:
            x += level * 0.168 * body(b, hz, 0.493, 0.195, p=0.64)
            x += level * 0.139 * body(b, hz + 3.5, 0.41, 0.155, p=-1.14)
    tlate = np.maximum(0, t - (0.59 + level * 0.235))
    x *= np.exp(-((tlate / 0.25) ** 2))
    x[-3000:] *= np.linspace(1, 0, 3000) ** 2
    target = {0: -19.9, 3: -20.3, 5: -20.6, 10: -21.3}[tier]
    measured = MILESTONES[tier] if tier else ORDINARY[step]
    x = x * 10 ** ((target - measured) / 20)
    return x


def hint(guided):
    t = np.arange(round(sr * (0.44 if guided else 0.55))) / sr
    n = np.random.default_rng(485)
    x = t * 0
    for i, d in enumerate((0, 0.101)):
        z = t - d
        f = ([603, 496] if guided else [521, 363])[i]
        x += body(z, f, 0.067, 0.0031, p=0, tension=0.13) + 0.27 * body(
            z, 2.16 * f, 0.055, 0.002, p=1.3, tension=0.12
        )
        x += 0.325 * body(
            z, 3.077 * f, 0.029, 0.0014, p=0.67, tension=0.16
        ) + 0.119 * body(z, 5.03 * f, 0.018, 0.002, p=0.44)
        x += 0.32 * body(z, 0.984 * f, 0.091, 0.005, p=0.68)
    x = haze(x, 0.075)
    x[-2100:] *= np.linspace(1, 0, 2100) ** 2
    return x * 10 ** (
        ((-25.8 if guided else -22.5) - (-10.6 if guided else -10.4)) / 20
    )


def write(name, data):
    assert np.max(np.abs(data)) < 0.8 and data[-1] == 0
    with wave.open(str(FOLDER / ("cc-" + name + ".wav")), "wb") as out:
        out.setparams((1, 2, sr, 0, "NONE", "NONE"))
        out.writeframes(np.rint(data * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    FOLDER.mkdir(exist_ok=True, parents=True)
    for step in range(9):
        write(f"correct-{step}", chime(step))
    for step, tier in ((2, 3), (4, 5), (8, 10)):
        write(f"combo-{step}", chime(step, tier))
    write("wrong", hint(False))
    write("guidedRetry", hint(True))
