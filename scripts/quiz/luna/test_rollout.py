"""Regression cases using local fixtures. No API calls, downloads or real textbooks."""

import asyncio
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import companion as voice
import retire_audio
from check_ios_resources import check_recordings


class Rollout(unittest.TestCase):
    def test_warm_start_reuses_good_audio_and_replaces_broken_clips(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            source = root / "cache"
            source.mkdir()
            (source / "question").write_bytes(b"good")
            (source / "explanation").write_bytes(b"bad")
            fields = ["question", "explanation", "option1", "option2"]
            jobs = [dict(field=k, audio_rel=k) for k in fields]
            created = []

            async def synth(item, limiter):
                created.append(item["audio_rel"])
                return True

            def valid(path):
                return path.exists() and path.read_bytes() == b"good"

            with (
                patch.multiple(
                    voice,
                    WORK=root,
                    OUT=root,
                    MEDIA=source,
                    VOICE=root / "other",
                    approved_folders=lambda: [root / "batch"],
                    rows=lambda f: [dict(book="book", lesson="lesson", slot=3)],
                    jobs=lambda row: jobs,
                    valid=valid,
                ),
                patch.object(voice, "create", synth),
            ):
                asyncio.run(voice.run(SimpleNamespace(once=True, rps=1, workers=2)))
            self.assertCountEqual(created, fields[1:])
            self.assertEqual(voice.read(root / "voice-status.json")["complete"], 1)
            self.assertEqual(
                voice.read(root / "voice-ready.json")[0]["options"], fields[2:]
            )

    def test_pruning_keeps_companion_format_and_unknown_files(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            d = root / "audio/ab"
            d.mkdir(parents=True)
            kept = "ab" + "1" * 38
            lost = "ab" + "2" * 38 + ".edge-0123456789ab"
            for name in [kept + ".mp3", kept + ".opus", lost + ".mp3", "unrelated.mp3"]:
                (d / name).write_bytes(b"fixture")
            with patch.multiple(
                retire_audio,
                PUBLIC=root,
                WORK=root / "work",
                catalog=lambda: {("ab/" + kept, "opus")},
            ):
                retire_audio.clean("test", apply=True)
            self.assertTrue((d / (kept + ".mp3")).exists())
            self.assertTrue((d / (kept + ".opus")).exists())
            self.assertTrue((d / "unrelated.mp3").exists())
            self.assertFalse((d / (lost + ".mp3")).exists())
            self.assertTrue(
                (root / "work/retired/test/audio/ab" / (lost + ".mp3")).exists()
            )

    def test_option_count_and_in_book_paths(self):
        q = dict(
            options=["选项"],
            audio=dict(
                question="/audio/cc/q.mp3?v=2",
                explanation="/audio/cc/e.opus",
                options=["/audio/cc/o.mp3"],
            ),
        )
        paths = {"audio/cc/" + k + ".m4a" for k in "qeo"}
        check_recordings(q, paths, "fixture")
        with self.assertRaises(AssertionError):
            check_recordings(q, paths - {"audio/cc/o.m4a"}, "fixture")
        q["audio"]["options"] = []
        with self.assertRaises(AssertionError):
            check_recordings(q, paths, "fixture")
