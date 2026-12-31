import XCTest

@testable import ChinaTextbookStudy

final class AdaptiveStudyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var learner: UserProgress {
        UserProgress(xp: 0, streak: 0, lastActiveDate: "", completedLessons: [:], mistakesBank: [])
    }

    private func sum(_ id: Int = 1, _ skill: String = "加法") -> Question {
        Question(
            id: id, type: .calculation, score: 1, difficulty: 2,
            knowledgePoint: skill, question: "8 + 3 = □", options: [],
            answer: "11", explanation: "8加3等于11。", audio: nil)
    }

    private func item(_ q: Question) -> MistakeEntry {
        MistakeEntry(lessonId: "a", question: q, addedAt: "2026-01-01", box: 1)
    }

    func testHintCanAskForVerificationWithoutGivingAwayTheAnswer() {
        var q = sum()
        for hint in ["检查答案是否符合题意。", "想想名称，答案是两个字。"] {
            q.hint = hint
            XCTAssertEqual(StudyCoach.authored(q), hint)
        }
        for hint in ["答案是11。", "检查答案是否符合题意。答案是11。", "答案是否。", "正确答案是两个字。"] {
            q.hint = hint
            XCTAssertNil(StudyCoach.authored(q))
        }
    }

    func testLegacyAndNewHintsAndScoring() throws {
        var q = sum()
        XCTAssertNil(try JSONDecoder().decode(Question.self, from: JSONEncoder().encode(q)).hint)
        for rejected in ["", "  ", "正确答案是11", q.explanation, q.answer] {
            q.hint = rejected
            XCTAssertNil(StudyCoach.authored(q))
        }
        q.hint = "先凑到十。"
        XCTAssertEqual(try JSONDecoder().decode(Question.self, from: JSONEncoder().encode(q)).hint, q.hint)
        XCTAssertTrue(StudyCoach.guide(q, repeated: false, exam: false, hearts: 2))
        XCTAssertFalse(StudyCoach.guide(q, repeated: true, exam: false, hearts: 2))
        XCTAssertFalse(StudyCoach.guide(q, repeated: false, exam: true, hearts: 2))
        XCTAssertFalse(StudyCoach.guide(q, repeated: false, exam: false, hearts: 0))
        XCTAssertTrue(StudyCoach.losesHeart(wrong: true, repeated: false))
        XCTAssertFalse(StudyCoach.losesHeart(wrong: true, repeated: true))
        XCTAssertFalse(StudyCoach.losesHeart(wrong: false, repeated: false))
    }

    func testBoundedHistoryAndReviewPriority() {
        var p = learner
        p.skillHistory = [SRS.dateString(daysFromNow: -28, now: now): ["旧": .init(seen: 3, right: 1)]]
        let a = sum()
        let b = sum(2, "减法")
        StudyPlan.record([a, b], missed: [2], in: &p, now: now)
        XCTAssertEqual(p.skillHistory?.count, 1)
        let day = SRS.todayString(now: now)
        XCTAssertEqual(p.skillHistory?[day]?["减法"], .init(seen: 1, right: 0))
        XCTAssertEqual(p.skillHistory?[day]?["加法"], .init(seen: 1, right: 1))
        XCTAssertEqual(
            StudyPlan.priority([item(a), item(b)], history: p.skillHistory ?? [:], now: now).first?.question.id, 2)
        XCTAssertEqual(StudyPlan.priority([item(a), item(b)], history: [:], now: now).first?.question.id, 1)
    }

    func testValidatedVariantsDoNotReuseAudio() throws {
        for (prompt, answer, expected) in [
            ("8 + 3 = □", "11", "12"), ("7−3", "4", "6"), ("2×5", "10", "15"), ("8÷2", "4", "5"),
        ] {
            var q = sum()
            q.question = prompt
            q.answer = answer
            q.hint = "旧题提示"
            let variant = try XCTUnwrap(StudyPlan.arithmetic(q, harder: true))
            XCTAssertNil(variant.audio)
            XCTAssertNil(variant.hint)
            XCTAssertEqual(variant.answer, expected)
            XCTAssertNotEqual(variant.question, q.question)
            q.answer = "777"
            XCTAssertNil(StudyPlan.arithmetic(q, harder: false))
        }
        var q = sum()
        q.question = "上文写的是哪一天？"
        XCTAssertNil(StudyPlan.alternate(item(q), pool: [q], scores: [:]))
    }

    func testDailyPlanFreezesAndResets() {
        var p = learner
        Quests.freeze(&p, now: now)
        let ids = p.planQuests
        XCTAssertEqual(ids?.count, 3)
        p.mistakesBank = [item(sum())]
        Quests.freeze(&p, now: now)
        XCTAssertEqual(Quests.personalized(p, now: now).map(\.id), ids)
        let tomorrow = now.addingTimeInterval(86400)
        Quests.freeze(&p, now: tomorrow)
        XCTAssertTrue(Quests.personalized(p, now: tomorrow).contains { $0.kind == .reviewMistakes })
    }

    func testAdaptiveOptionsRequireConsistentRecentStruggle() {
        let date = SRS.todayString(now: now)
        let q = sum()
        XCTAssertFalse(StudyPlan.needsSupport(q, history: [date: ["加法": .init(seen: 2, right: 0)]], now: now))
        XCTAssertTrue(StudyPlan.needsSupport(q, history: [date: ["加法": .init(seen: 4, right: 2)]], now: now))
        XCTAssertFalse(StudyPlan.needsSupport(q, history: [date: ["加法": .init(seen: 5, right: 4)]], now: now))
        XCTAssertFalse(StudyPlan.needsSupport(q, history: [date: ["减法": .init(seen: 4, right: 0)]], now: now))
    }

    func testOnlyFullyPlayedQueuesCountAsComplete() {
        XCTAssertFalse(AudioPlayer.completed(expected: 0, successful: 0))
        XCTAssertFalse(AudioPlayer.completed(expected: 3, successful: 0))
        XCTAssertFalse(AudioPlayer.completed(expected: 3, successful: 2))
        XCTAssertTrue(AudioPlayer.completed(expected: 3, successful: 3))
        XCTAssertFalse(AudioPlayer.completed(expected: 3, successful: 4))
    }

    func testMascotUsesRecordedAudioMeterAndRestsOnInvalidValues() {
        XCTAssertEqual(AudioPlayer.openness(decibels: .nan), 0)
        XCTAssertEqual(AudioPlayer.openness(decibels: -.infinity), 0)
        XCTAssertEqual(AudioPlayer.openness(decibels: -46), 0)
        XCTAssertGreaterThan(AudioPlayer.openness(decibels: -20), 0.8)
    }

    func testOfflineBookActions() {
        XCTAssertEqual(
            AssetDownloader.offlineState(data: false, installed: false, receipt: nil, expected: "b"), .newBook)
        XCTAssertEqual(
            AssetDownloader.offlineState(data: true, installed: false, receipt: nil, expected: "b"), .needsAudio)
        XCTAssertEqual(
            AssetDownloader.offlineState(data: true, installed: false, receipt: "a", expected: "b"), .needsUpdate)
        XCTAssertEqual(AssetDownloader.offlineState(data: true, installed: true, receipt: "b", expected: "b"), .ready)
    }
}
