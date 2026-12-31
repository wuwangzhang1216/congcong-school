"""Offline regression tests. No model endpoints, source lessons or system speech."""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import companion
import retry_screened as retry


class Narration(unittest.TestCase):
    def test_symbols_are_spoken_as_words(self):
        for symbol, name in [
            ("，！", "逗号，感叹号"),
            ("“ ”", "双引号"),
            ("÷", "除号"),
            ("（", "左括号"),
            ("）", "右括号"),
            ("＋", "加号"),
            ("－", "减号"),
            ("≈", "约等于"),
            ("，？", "逗号，问号"),
        ]:
            self.assertEqual(companion.speech(symbol, "options")["text"], name)

    def test_all_fields_stay_in_source_order(self):
        row = {
            "candidate": dict(
                spoken="Which?", explanation="先数一数。", options=["Dog", "Cat"]
            ),
            "subject": "english",
            "grade": 3,
        }
        clips = companion.jobs(row)
        self.assertEqual(
            [c["field"] for c in clips],
            ["question", "explanation", "options", "options"],
        )
        self.assertEqual([c["text"] for c in clips[2:]], ["Dog", "Cat"])
        self.assertEqual([c["language"] for c in clips[:2]], ["English", "Chinese"])

    def test_quarantine_is_fail_closed(self):
        with tempfile.TemporaryDirectory() as directory:
            d = Path(directory)
            (d / "quality.json").write_text('{"passed":1}')
            for risk, action, answer, errors in [
                ("uncertain", "rewrite", "B", []),
                ("ok", "review", "B", []),
                ("ok", "rewrite", "A", []),
                ("ok", "rewrite", "B", ["duplicate"]),
            ]:
                item = dict(
                    slot=1,
                    errors=errors,
                    verdict=dict(answer=answer, risk=risk),
                    candidate=dict(action=action, slot=1, answer="B"),
                )
                (d / "screened.jsonl").write_text(json.dumps(item))
                with self.assertRaises(ValueError):
                    list(companion.rows(d))

    def test_partial_repair_maps_back_to_original_slot(self):
        with tempfile.TemporaryDirectory() as directory:
            d = Path(directory)
            context = {
                "lesson": {"id": "lesson"},
                "original": [{"id": 7}],
                "repair": dict(
                    positions=[3],
                    locked={
                        "1": dict(question="one", options=[], type="choice"),
                        "2": dict(question="two", options=[], type="calculation"),
                    },
                ),
            }
            req = {"example": {"body": {"input": json.dumps(context)}}}
            candidate = dict(
                question="three",
                options=[],
                type="fill_blank",
                slot=1,
                action="rewrite",
                answer="6",
                id=7,
            )
            r = dict(
                lesson="lesson",
                slot=1,
                candidate=candidate,
                errors=["mix"],
                verdict=dict(answer="6", risk="ok"),
            )
            (d / "quarantine.jsonl").write_text(json.dumps(r))
            (d / "screened.jsonl").write_text("")
            with (
                patch.object(retry, "OUT", d),
                patch.object(retry, "load_batch", return_value=(None, req)),
            ):
                retry.publish(dict(sha256="repair", questions=1, file="fixture"), d)
            [passed] = list(companion.rows(d / "repairs/repair"))
            self.assertEqual(
                (
                    passed["slot"],
                    passed["candidate"]["slot"],
                    passed["candidate"]["id"],
                ),
                (3, 3, 7),
            )
