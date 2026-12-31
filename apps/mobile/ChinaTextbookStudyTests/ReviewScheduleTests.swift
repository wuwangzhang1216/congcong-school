import XCTest
@testable import ChinaTextbookStudy

final class ReviewScheduleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_272_000)

    private func mistake(_ lesson: String) -> MistakeEntry {
        let question = Question(id: 1, type: .choice, score: 1, difficulty: 1,
                                knowledgePoint: "数一数", question: "有几个苹果？",
                                options: ["1", "2"], answer: "1", explanation: "")
        return SRS.newEntry(lessonId: lesson, question: question, now: now)
    }

    func testFirstReviewSchedulesTomorrowAndSecondGraduatesEvenWithFutureDate() {
        let original = mistake("first")
        let first = SRS.review(entry: original, isCorrect: true, now: now)
        let summary = ReviewSchedule(bank: [first], round: [original], now: now)
        let notebook = ReviewSchedule(bank: [first], now: now)
        XCTAssertEqual(summary.nextPractice, "这题明天再练。")
        XCTAssertEqual(summary.nextPractice, notebook.nextPractice)
        XCTAssertEqual(notebook.defaultBucket, .tomorrow)
        XCTAssertEqual(notebook[.tomorrow], [first])
        XCTAssertTrue(notebook[.today].isEmpty)
        XCTAssertTrue(notebook[.mastered].isEmpty)

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let second = SRS.review(entry: first, isCorrect: true, now: tomorrow)
        let mastered = ReviewSchedule(bank: [second], now: tomorrow)
        XCTAssertNotNil(second.nextReviewDate)
        XCTAssertEqual(mastered[.mastered], [second])
        XCTAssertTrue(mastered[.later].isEmpty)
        XCTAssertTrue(mastered.nextPractice.isEmpty)
        XCTAssertEqual(mastered.defaultBucket, .mastered)
    }

    func testRoundUsesBothLessonAndQuestionIDsAndKeepsOtherLessonsOut() {
        let first = mistake("first")
        let second = mistake("second")
        let other = mistake("other")
        let bank = [SRS.review(entry: first, isCorrect: true, now: now),
                    SRS.review(entry: second, isCorrect: false, now: now),
                    other]
        let summary = ReviewSchedule(bank: bank, round: [first, second], now: now)
        XCTAssertEqual(summary[.today].map(\.lessonId), ["second"])
        XCTAssertEqual(summary[.tomorrow].map(\.lessonId), ["first"])
        XCTAssertEqual(summary.nextPractice, "今天还可以再试 1 题。明天再练 1 题。")
        XCTAssertEqual(ReviewSchedule(bank: bank, now: now)[.today].count, 2)
    }

    func testDuplicateImportUsesFirstSnapshotBeforeCheckingDueDate() {
        let original = mistake("first"), other = mistake("second")
        let bank = [original, original, other]
        XCTAssertEqual(SRS.distinctEntries(bank), [original, other])
        XCTAssertEqual(SRS.dueEntries(bank, now: now).count, 2)
        let solved = SRS.review(entry: original, isCorrect: true, now: now)
        let after = [solved, original, other]
        XCTAssertEqual(SRS.dueEntries(after, now: now), [other])
        let schedule = ReviewSchedule(bank: after, round: [original], now: now)
        XCTAssertEqual(schedule[.tomorrow], [solved])
        XCTAssertTrue(schedule[.today].isEmpty)
        XCTAssertTrue(schedule.retryEntries(from: [original]).isEmpty)
        XCTAssertEqual(after[1], original)
    }

    func testRetrySharesTaskCreditUntilNextDay() {
        var credit = ReviewTaskCredit()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        XCTAssertEqual(credit.take(5, now: now), 5)
        XCTAssertEqual(credit.take(3, now: now), 0)
        XCTAssertEqual(credit.take(2, now: tomorrow), 2)
        XCTAssertEqual(credit.take(1, now: tomorrow), 0)
    }

    func testImmediateRetryKeepsOnlyDistinctMissesInOriginalOrder() {
        let a = mistake("a"), b = mistake("b"), c = mistake("c"), other = mistake("other")
        let first = ReviewSchedule(bank: [SRS.review(entry: a, isCorrect: true, now: now), b, c, other],
                                   round: [a, b, c], now: now)
        XCTAssertEqual(first.retryEntries(from: [c, b, a, c, other]), [c, b])
        let retry = ReviewSchedule(bank: [SRS.review(entry: c, isCorrect: true, now: now), b, other],
                                   round: [c, b], now: now)
        XCTAssertEqual(retry.retryEntries(from: [b]), [b])
        let complete = ReviewSchedule(bank: [SRS.review(entry: b, isCorrect: true, now: now)],
                                      round: [b], now: now)
        XCTAssertTrue(complete.retryEntries(from: [b]).isEmpty)
    }

    func testLaterAndGraduatedEntriesCannotPromiseTomorrow() {
        var later = mistake("later")
        later.nextReviewDate = SRS.dateString(daysFromNow: 3, now: now)
        var mastered = mistake("mastered")
        mastered.graduated = true
        let notebook = ReviewSchedule(bank: [later, mastered], now: now)
        XCTAssertEqual(notebook.defaultBucket, .later)
        XCTAssertEqual(notebook[.mastered], [mastered])
        XCTAssertEqual(notebook[.later], [later])
        XCTAssertFalse(notebook.nextPractice.contains("明天"))
        XCTAssertTrue(ReviewSchedule(bank: [], round: [later], now: now).nextPractice.isEmpty)
    }
}
