"""Reject malformed results and route questionable content to human review."""
from collections import Counter
import json
import re
from jsonschema import Draft202012Validator
from plan import SCHEMA

validate = Draft202012Validator(SCHEMA).validate


def unique_object(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError("duplicate JSON key")
    return dict(pairs)


def parse(response):
    if response.get("status") != "completed":
        raise ValueError("incomplete response")
    parts = [p for item in response["output"] if item["type"] == "message" for p in item["content"]]
    if len(parts) != 1 or parts[0]["type"] != "output_text":
        raise ValueError("refused or ambiguous output")
    data = json.loads(parts[0]["text"], object_pairs_hook=unique_object)
    validate(data)
    return data["items"]


def check_answer(q):
    kind, opts, ans = q["type"], q["options"], q["answer"]
    if any(not v.strip() for v in opts) or len(set(v.strip().casefold() for v in opts)) != len(opts):
        return False
    if kind == "choice":
        return (3 <= len(opts) <= 4 and ans in list("ABCD"[:len(opts)])
                and all(v.strip().upper() not in list("ABCD") for v in opts))
    if kind == "matching":
        return (len(opts) == 8 and re.fullmatch(r"A-[1-4],B-[1-4],C-[1-4],D-[1-4]", ans)
                and len(set(re.findall("[1-4]", ans))) == 4 and not ans == "A-1,B-2,C-3,D-4")
    if kind == "word_order":
        words = ans.split(",")
        return 3 <= len(opts) <= 7 and Counter(words) == Counter(opts) and words != opts
    if opts:
        return False
    if kind == "true_false":
        return ans in ("对", "错")
    if kind in ("calculation", "fill_blank"):
        return bool(re.fullmatch(r"-?[0-9]+(?:\.[0-9]+)?", ans))
    return kind == "fill_blank_text" and any(c.isalnum() for c in ans)


def audit(ref, response):
    items = parse(response)
    originals = ref["original"]
    if [x["slot"] for x in items] != list(range(1, len(originals)+1)):
        raise ValueError("missing, extra or reordered slots")
    issues, result, seen = [], [], set()
    run = total = 0
    for old, new in zip(originals, items):
        i = new["slot"]
        if any(not new[k].strip() for k in ("spoken","hint","explanation","answer","question")):
            raise ValueError(f"{i}: blank field")
        if "numberTask" in old and new["action"] != "keep":
            raise ValueError(f"{i}: protected interaction")
        if new["action"] == "keep":
            if any(old[k] != new[k] for k in ("type","question","options","answer","explanation")):
                raise ValueError(f"{i}: modified keep")
        elif new["action"] == "review":
            issues.append(f"{i}: " + (new["reason"] or "needs review"))
        elif not check_answer(new):
            raise ValueError(f"{i}: invalid answer encoding")
        if ref["book"]["grade"] <= 2 and new["type"] == "fill_blank_text":
            issues.append(f"{i}: typing in early grades")
        if new["action"] != "review" and new["reason"]:
            issues.append(f"{i}: unexpected reason")
        identity = (new["question"].strip(), tuple(sorted(new["options"])))
        if identity in seen:
            issues.append(f"{i}: duplicate prompt")
        seen.add(identity)
        tap = new["type"] in ("choice", "true_false") and "numberTask" not in old
        total += int(tap)
        run = run + 1 if tap else 0
        if run == 3:
            issues.append(f"{i}: three consecutive taps")
        # No stale audio is attached to rewritten questions. Keep source metadata local.
        merged = {**old, **new}
        merged.pop("slot")
        result.append(merged)
    if total*2 > len(items) or len({q["type"] for q in items}) < 3:
        issues.append("check interaction mix")
    return dict(book=ref["book"]["id"], lesson=ref["lesson"]["id"], issues=issues, questions=result)
