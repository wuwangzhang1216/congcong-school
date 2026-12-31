import unittest
from reading_rules import PROOFREAD, revise, speak_math


class ReadingRulesTests(unittest.TestCase):
    def test_operators_and_variables(self):
        for mark in "-－−﹣":
            self.assertEqual(
                speak_math(f"35{mark}x，35{mark}x=21"), "35减艾克斯，35减艾克斯等于21"
            )
            self.assertEqual(speak_math(f"x{mark}21=35"), "艾克斯减21等于35")
        self.assertEqual(speak_math("2x−5=29"), "2乘以艾克斯减5等于29")
        self.assertEqual(speak_math("□+3=8"), "空格加3等于8")
        self.assertEqual(speak_math("52-(16+9)"), "52减左括号16加9右括号")
        self.assertEqual(speak_math("-3/5，-4米，3-1"), "负5分之3，负4米，3减1")
        self.assertEqual(speak_math("35-x<21"), "35减艾克斯小于21")

    def test_x_in_legacy_audio_is_not_the_character_for_a_cross(self):
        self.assertEqual(revise("g4down", "求叉的值", "求x的值"), "求艾克斯的值")
        self.assertEqual(revise("g4down", "交叉相乘", "x用交叉相乘求"), "交叉相乘")
        self.assertEqual(revise("g4down", "交叉路口", "交叉路口"), "交叉路口")

    def test_prose_is_not_a_subtraction(self):
        for t in [
            "A-2、B-3",
            "2026-12-31",
            "上车—到站—下车",
            "https://example.org/35-5",
            "year-end",
        ]:
            self.assertEqual(speak_math(t), t)
        self.assertEqual(
            revise("english-g3up", "Read x-ray and a-b."), "Read x-ray and a-b."
        )

    def test_readings_need_context(self):
        def say(t):
            return revise("chinese-g2up-2026", t)

        self.assertEqual(say("先长后腿，再长前腿"), "先长出后腿，再长出前腿")
        self.assertEqual(
            say("长度，细长叶，长叶柄，长毛象。"), "长度，细长叶，长叶柄，长毛象。"
        )
        self.assertEqual(say("只看最后一行"), "只看最后一航")
        self.assertEqual(say("下一行动、同一行业"), "下一行动、同一行业")
        self.assertEqual(say("银行（行）"), "银行")
        self.assertEqual(say("长大（长）"), "长大")
        self.assertEqual(say("“银行”的“行”读 航"), "“银行”里，第二个字读，航")
        self.assertEqual(say("“看守”中的“看”读 刊"), "“看守”里，第一个字读，刊")

    def test_music_and_happiness_are_distinct(self):
        text = "“快乐”的“乐”读 乐，“音乐”的“乐”读 月。"
        spoken = revise("chinese-g3up", text)
        self.assertIn("第二个字读，仂", spoken)
        self.assertIn("第二个字读，月", spoken)

    def test_explanation_and_speech_are_paired(self):
        self.assertEqual(len(PROOFREAD), 2)
        for screen, speech in PROOFREAD.values():
            self.assertNotRegex(screen + speech, "更正：|？不对|重新设定")
            self.assertTrue(
                ("4/9" in screen and "九分之四" in speech)
                or ("180 克" in screen and "一百八十克" in speech)
            )
