#!/usr/bin/env python3
"""Measure paired iPhone 14 Pro Max PNGs with Pillow. Values are native pixels.

The sample lines are specific to the archived screens and default text size.
A matching measurement says nothing about unsampled pixels or motion.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageChops


PAIRS = {
    "home": ("01-home-path", "entry"),
    "preview": ("02-start-popup", "card"),
    "question": ("03-lesson-question", "q01"),
    "selected": ("03b-selected", "picked01"),
    "correct": ("04-lesson-feedback", "right08"),
    "retry": ("feedback-first-miss", "mistake02"),
}


# Use native captures of matching states. The dark course card was recorded
# with an extra notification banner, and no dark near-miss is available.
DARK_PAIRS = {
    "home": ("01-home-path", "darkLanding"),
    "question": ("03-lesson-question", "q1"),
    "selected": ("03b-selected", "picked"),
    "correct": ("04-lesson-feedback", "wordcorrect"),
    "error": ("feedback-retry", "error"),
}


def measure(image, scene, dark=False):
    pixels = image.load()
    values = {}

    def rgb(x, y):
        return "#" + bytes(pixels[x, y]).hex().upper()

    def span(name, start, end, test):
        indices = [i for i in range(start, end) if test(i)]
        if not indices:
            raise ValueError(f"Cannot locate {scene} {name}")
        values[name] = [indices[0], indices[-1] + 1]

    def near(x, y, color, threshold=5):
        return max(abs(a - b) for a, b in zip(pixels[x, y], color)) <= threshold

    def green(x, y):
        red, g, blue = pixels[x, y]
        return g > 130 and g - red > 60 and blue < 60

    if scene == "home":
        span("单元条横向范围", 20, 1270, lambda x: green(x, 522))
        values["单元条底座颜色"] = rgb(118, 614)
        values["单元条主色"] = rgb(150, 587)
        span("底栏分割线纵向范围", 2480, 2545, lambda y: not near(550, y, pixels[550, 2480]) if dark else max(pixels[550, y]) < 240)
        values["底栏分割线颜色"] = rgb(550, values["底栏分割线纵向范围"][0] + 2)
    elif scene == "preview":
        span("课卡横向范围", 88, 1205, lambda x: green(x, 1091))
        span("课卡主体纵向范围", 905, 1440, lambda y: green(484, y))
        values["课卡主体颜色"] = rgb(1072, 1134)
        span("卡内按钮横向范围", 150, 1140, lambda x: pixels[x, 1279][2] > 110)
        span("卡内按钮面纵向范围", 1160, 1382, lambda y: pixels[313, y][2] > 160)
    elif scene == "question":
        # A heart or energy icon can intrude from the right on narrower tracks.
        def track(x):
            if dark:
                return not near(x, 288, pixels[170, 288])
            red, green, blue = pixels[x, 288]
            return min(red, green, blue) < 242 and red <= green + 5

        span("进度条横向范围", 170, 1034, track)
        span("进度条纵向范围", 236, 340, lambda y: not near(891, y, pixels[891, 236]) if dark else min(pixels[891, y]) < 242)
        values["进度槽颜色"] = rgb(891, 288)

    if scene in ("question", "selected", "correct", "retry", "error"):
        # Derive the fill and ledge from each image separately. Test geometry and RGB independently.
        face = pixels[450, 2580]
        base = pixels[450, 2641]
        values["按钮面颜色"] = rgb(450, 2580)
        span("按钮面横向范围", 0, 1290, lambda x: near(x, 2580, face))
        span("按钮面纵向范围", 2490, 2676, lambda y: near(450, y, face))
        if scene != "question":
            values["底座颜色"] = rgb(450, 2641)
            span("按钮底座纵向范围", 2600, 2676, lambda y: near(450, y, base))

    if scene in ("correct", "retry", "error"):
        shade = pixels[4, 2450]
        values["反馈区颜色"] = rgb(4, 2450)
        span("反馈区纵向范围", 1850, 2796, lambda y: near(4, y, shade))
    if scene == "correct":
        span("解析键外框横向范围", 0, 1290, lambda x: not near(x, 2380, shade, 15))
        span("解析键外框纵向范围", 2310, 2490, lambda y: not near(347, y, shade, 15))
        values["解析键描边颜色"] = rgb(347, 2336)
    return values


def compare(reference, screens, dark=False):
    report = []
    for key, (app, ref) in (DARK_PAIRS if dark else PAIRS).items():
        with Image.open(reference / (ref + ".png")) as f, Image.open(screens / (app + ".png")) as g:
            if f.size != (1290, 2796) or f.size != g.size:
                raise ValueError(f"{key} requires two native 1290 × 2796 PNGs")
            a, b = f.convert("RGB"), g.convert("RGB")
        target = measure(a, key, dark)
        actual = measure(b, key, dark)
        # Separate whole-image comparison, including text, artwork and the status bar.
        report.append({
            "key": key, "app": app, "ref": ref,
            "whole_image_equal": ImageChops.difference(a, b).getbbox() is None,
            "metrics": [{"name": k, "reference": v, "actual": actual[k], "equal": v == actual[k]}
                        for k, v in target.items()],
        })
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("screens", type=Path)
    parser.add_argument("--dark", action="store_true", help="Use the five archived dark states")
    parser.add_argument("--strict", action="store_true", help="Exit 1 on any measured geometry or RGB mismatch")
    args = parser.parse_args()
    results = compare(args.reference, args.screens, args.dark)
    print(json.dumps(results, ensure_ascii=False, indent=2))
    if args.strict and any(not m["equal"] for scene in results for m in scene["metrics"]):
        raise SystemExit(1)
