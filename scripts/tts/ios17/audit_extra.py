"""Tighten provenance to a single voice per retained legacy file."""

from collections import Counter
import json
from audit_reuse import AUDIT, emit
from audit_targets import legacy_language, legacy_spoken


def main():
    targets = set()
    count = Counter()
    with (AUDIT / "extra.jsonl").open("w") as fp:
        for b, sub, n, idx, v, ref, voices in map(
            json.loads, (AUDIT / "retained-legacy.jsonl").open()
        ):
            if len(voices) == 1:
                continue
            lang = legacy_language(sub, v)
            spoken = legacy_spoken(b, sub, v, lang)
            # The reader exposes standalone punctuation as an individually playable line.
            if spoken == "……":
                spoken = "省略号"
            emit(
                fp,
                dict(
                    book=b,
                    file=n,
                    idx=idx,
                    ref=ref,
                    text=v,
                    spoken=spoken,
                    lang=lang,
                    reason="旧版含多个候选音色",
                ),
            )
            count[lang] += 1
            targets.add((lang, spoken))
    print(count, len(targets))


if __name__ == "__main__":
    main()
