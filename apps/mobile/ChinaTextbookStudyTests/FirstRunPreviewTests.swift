import XCTest
@testable import ChinaTextbookStudy

final class FirstRunPreviewTests: XCTestCase {
    func testGuideClipsKeepTheCorrectMistakeWhenRecordingsAreMissing() {
        var item = KnowledgeSummary(
            point: "数一数", coreConcept: "每个只数一次", keyFormula: " ", commonMistakes: ["甲", "乙", "丙"],
            tips: "从左往右", audio: KnowledgeAudio(point: "/title", keyFormula: "/unused",
                                                   tips: "/tips", commonMistakes: [nil, "/second"]))
        XCTAssertEqual(item.guideClips.map(\.label), ["课题", "易错点 2", "小提示"])
        XCTAssertEqual(item.guideClips.compactMap(\.path), ["/title", "/second", "/tips"])
        item.audio = nil
        XCTAssertTrue(item.guideClips.isEmpty)
    }

    @MainActor
    func testAnAudioDirectoryIsNotAPlayableClip() {
        for path in ["", " ", "/", "/audio/", "/audio/?v=2"] {
            XCTAssertNil(AudioPlayer.shared.resolve(path))
        }
    }

    func testUnitDisplayUsesTheOutlineLabelAndHidesSyntheticNumbers() {
        XCTAssertEqual(LessonPreview.unitName(number: 101, label: "起始活动", title: "数学游戏"), "起始活动 · 数学游戏")
        XCTAssertEqual(LessonPreview.unitName(number: 101, label: nil, title: "数学游戏"), "数学游戏")
        XCTAssertEqual(LessonPreview.unitName(number: 2, label: nil, title: "图形"), "第 2 单元 · 图形")
        XCTAssertEqual(LessonPreview.unitName(number: 4, label: "总复习", title: "总复习"), "总复习")
        XCTAssertEqual(LessonPreview.unitName(number: 1, label: nil, title: "第一单元 空气"), "第一单元 空气")
    }

    func testSpecialOpeningMatchesTheFirstTaskWithoutPlayingUnrelatedText() {
        let math = lesson(id: "g1up-2026-u101-kp1", first: "教室在哪一层？")
        let hint = LessonPreview.hint(for: math, knowledge: knowledge)
        XCTAssertTrue(hint.text.contains("从下往上数"))
        XCTAssertNil(hint.audio)
        let chinese = lesson(id: "chinese-g1up-u1-kp1", first: "升国旗的时候，我们应该立正。")
        XCTAssertEqual(LessonPreview.title(lessonId: chinese.id, fallback: "身份认同与角色定位"), "我是小学生")
        let opening = LessonPreview.hint(for: chinese, knowledge: knowledge)
        XCTAssertTrue(opening.text.contains("升国旗"))
        XCTAssertFalse(opening.text.contains("学生通过"))
        XCTAssertNil(opening.audio)
    }

    func testDownloadedRevisionReordersQuestionsAndKeepsMatchingRecordedTip() {
        let updated = lesson(id: "chinese-g1up-u1-kp1", first: "书要拿稳。")
        let opening = LessonPreview.hint(for: updated, knowledge: knowledge)
        XCTAssertEqual(opening.text, knowledge.tips)
        XCTAssertEqual(opening.audio, "/audio/tips.opus")
        XCTAssertEqual(LessonPreview.title(lessonId: "other", fallback: "看图写话"), "看图写话")
    }

    func testTeacherDirectionsAndMistakesAreNotTheFirstInstruction() {
        var script = knowledge
        script.tips = "辅助身份认同的内化。"
        let fallback = LessonPreview.hint(for: lesson(id: "other", first: "书要拿稳。"), knowledge: script)
        XCTAssertTrue(fallback.text.contains("对"))
        XCTAssertTrue(fallback.text.contains("错"))
        XCTAssertNil(fallback.audio)
    }

    func testDailyTargetEstimatesRoundUpAtTheWeekendRate() {
        for (goal, weekday, weekend) in [(20, 2, 1), (50, 5, 3), (100, 10, 5), (200, 20, 10)] {
            let estimate = DailyGoalEstimate(goal: goal)
            XCTAssertEqual(estimate.questions(weekend: false), weekday)
            XCTAssertEqual(estimate.questions(weekend: true), weekend)
        }
        XCTAssertEqual(DailyGoalEstimate(goal: 50).summary(weekend: true), "今天约答对 3 题 · 平日 5 题")
    }

    private var knowledge: KnowledgeSummary {
        KnowledgeSummary(point: "测试", coreConcept: "学生通过活动建立身份认同。", keyFormula: "",
                         commonMistakes: ["一开始就显示错题。"], tips: "看一看，想一想。",
                         audio: KnowledgeAudio(coreConcept: "/audio/concept.opus", tips: "/audio/tips.opus"))
    }

    private func lesson(id: String, first: String) -> Lesson {
        let question = Question(id: 1, type: .trueFalse, score: 1, difficulty: 1, knowledgePoint: "测试",
                                question: first, options: [], answer: "对", explanation: "", audio: nil)
        return Lesson(id: id, title: "测试", bookId: "sample", unitNumber: 1, unitTitle: "第一课",
                      kpIndex: 1, kpTotal: 2, questions: [question], knowledge: knowledge)
    }

    @MainActor
    func testRevisedCampusKeepsSourceAndResumesExistingTasks() async throws {
        await SeedInstaller.prepare()
        try await BookFixture.install("g1up-2026")
        let source = try DataLoader.shared.loadLesson(bookId: "g1up-2026", lessonId: "g1up-2026-u101-kp1")
        let visual = CampusScene.lesson(source, resuming: nil)
        XCTAssertEqual(visual.questions.map(\.id), source.questions.map(\.id))
        XCTAssertEqual(visual.questions.map(\.score), source.questions.map(\.score))
        guard source.questions.first?.question == "把每处物品情况和对应的总数连起来。" else {
            XCTAssertEqual(visual, source)
            return
        }
        XCTAssertEqual(visual.questions.compactMap(CampusScene.init(question:)), [.desks, .flags])
        XCTAssertNil(visual.questions[0].audio)
        XCTAssertEqual(visual.questions[0].practiceMode, .original)
        XCTAssertTrue(Grade.gradeAnswer(question: visual.questions[0], userAnswer: "B"))
        XCTAssertFalse(Grade.gradeAnswer(question: visual.questions[0], userAnswer: "A"))
        XCTAssertTrue(Grade.gradeAnswer(question: visual.questions[1], userAnswer: "C"))
        XCTAssertEqual(visual.questions[4].answer, source.questions[4].answer)
        let oldKey = LessonSessionCompatibility.contentKey(source)
        var session = ActiveLessonSession(bookId: source.bookId, lessonId: source.id,
            queueIds: source.questions.dropFirst().map(\.id), solvedIds: [source.questions[0].id],
            missedIds: [], combo: 1, maxCombo: 1, sessionXp: 10, startedAt: "", contentKey: oldKey)
        XCTAssertEqual(CampusScene.lesson(source, resuming: session), source)
        session.contentKey = LessonSessionCompatibility.contentKey(visual)
        XCTAssertEqual(CampusScene.lesson(source, resuming: session), visual)
        var other = source
        other.questions[0].question = "另一版教材"
        XCTAssertEqual(CampusScene.lesson(other, resuming: nil), other)
    }
}
