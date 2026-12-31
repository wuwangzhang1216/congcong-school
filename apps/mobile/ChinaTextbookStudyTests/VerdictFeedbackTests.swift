import Combine
import XCTest
@testable import ChinaTextbookStudy

final class VerdictFeedbackTests: XCTestCase {
    func testMilestonesRepeatAtFiveAnswerIntervals() {
        XCTAssertEqual((0...26).filter { AnswerMilestone.at($0) != nil }, [3, 5, 10, 15, 20, 25])
        XCTAssertNil(AnswerMilestone.at(-5))
        XCTAssertEqual(AnswerMilestone.at(3), .triple)
        XCTAssertEqual(AnswerMilestone.at(5), .five)
        XCTAssertEqual(AnswerMilestone.at(15), .big)
    }

    @MainActor func testMilestonesReplaceBothSelectionAndRewardInTheSameAction() throws {
        for count in [1, 2, 3, 4, 5, 9, 10, 11, 15, 101] {
            let plan = try XCTUnwrap(StudyActionFeedback.collect {
                SFXEngine.shared.play(.place)
                HapticEngine.shared.tap()
                StudyActionFeedback.perform {
                    HapticEngine.shared.verdict(true, combo: count)
                }
                SFXEngine.shared.play(.pairMatch)
                HapticEngine.shared.correct()
            })
            XCTAssertEqual(plan.pitchStep, min(8, count - 1))
            if let tier = AnswerMilestone.at(count) {
                XCTAssertEqual(plan.playbackSound, .combo)
                XCTAssertEqual(plan.pulse, .milestone(tier))
            } else {
                XCTAssertEqual(plan.playbackSound, .correct)
                XCTAssertEqual(plan.pulse, .correct)
            }
        }
        let next = try XCTUnwrap(StudyActionFeedback.collect {})
        XCTAssertEqual(next.playbackSound, .tap)
        XCTAssertEqual(next.pulse, .tap)
    }

    @MainActor func testRetryReplacesHeartLossAndIgnoresTheOldRun() throws {
        for guided in [true, false] {
            let plan = try XCTUnwrap(StudyActionFeedback.collect {
                HapticEngine.shared.verdict(false, combo: 10, guided: guided)
                HapticEngine.shared.heartLoss()
                SFXEngine.shared.play(.heartLoss)
            })
            XCTAssertEqual(plan.playbackSound, guided ? .guidedRetry : .wrong)
            XCTAssertEqual(plan.pulse, .retry(guided: guided))
            XCTAssertEqual(plan.pitchStep, 0)
        }
    }

    func testMilestoneAccentsCarryAQuietTailUnderTheVoice() throws {
        let accent = 44_100 * SFXEngine.rewardAccentMilliseconds / 1_000
        var previous: [Float] = []
        for step in [2, 4, 8] {
            let pcm = try XCTUnwrap(SFXEngine.verdictSamples(for: .combo, pitchStep: step))
            XCTAssertNotEqual(pcm, previous)
            previous = pcm
            XCTAssertTrue((44_100...88_200).contains(pcm.count))
            XCTAssertGreaterThan(rms(pcm.prefix(1_500)), 0.075)
            let strike = rms(pcm[accent..<(accent + 1_500)])
            XCTAssertGreaterThan(strike, rms(pcm[(accent - 800)..<accent]) * 1.5)
            XCTAssertLessThan(rms(pcm[13_671..<22_050]), strike * 0.67)
            XCTAssertGreaterThan(rms(pcm[22_050..<28_000]), 0.002)
            XCTAssertLessThan(rms(pcm.suffix(2205)), 0.005)
            XCTAssertLessThan(pcm.map(abs).max() ?? 1, 0.65)
            XCTAssertEqual(pcm.last, 0)
        }
    }

    func testOrdinaryAnswersChangeSubtlyWithoutDroppingAnyAudioFiles() throws {
        var previous: [Float] = []
        for step in 0...8 {
            let pcm = try XCTUnwrap(SFXEngine.verdictSamples(for: .correct, pitchStep: step))
            XCTAssertNotEqual(pcm, previous)
            previous = pcm
            XCTAssertGreaterThan(pcm.count, 44_100)
            XCTAssertLessThan(rms(pcm.suffix(4410)), 0.01)
        }
        for sound: SFXEngine.SFX in [.wrong, .guidedRetry] {
            XCTAssertNotNil(SFXEngine.verdictSamples(for: sound, pitchStep: 0))
        }
    }

    func testGuidedRetryIsShorterAndQuieterThanWrongAnswer() {
        let retry = SFXEngine.samples(for: .guidedRetry)
        let wrong = SFXEngine.samples(for: .wrong)
        XCTAssertLessThan(retry.count, wrong.count)
        XCTAssertLessThan(rms(retry[...]), 0.8 * rms(wrong[...]))
        XCTAssertGreaterThan(rms(retry[...]), 0.025)
        XCTAssertEqual(retry.last, 0)
        XCTAssertEqual(wrong.last, 0)
    }

    @MainActor func testVerdictIsDeliveredOnceBeforeTheActionFinishes() {
        var fired: [StudyActionFeedback.Pulse] = []
        let tail = StudyActionFeedback.collect(onVerdict: { plan in
            fired.append(plan.pulse)
            XCTAssertEqual(plan.praiseDelayMS, 310)
        }) {
            StudyActionFeedback.perform {
                HapticEngine.shared.verdict(true, combo: 3, praiseDelayMS: 310)
            }
            XCTAssertEqual(fired, [.milestone(.triple)])
            HapticEngine.shared.verdict(false)
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.heartLoss)
        }
        XCTAssertNil(tail)
        XCTAssertEqual(fired, [.milestone(.triple)])
        XCTAssertEqual(StudyActionFeedback.collect {}?.pulse, .tap)
    }

    @MainActor func testCorrectedAnswerAndMilestoneShareOneReaction() throws {
        let correction = try XCTUnwrap(StudyActionFeedback.collect {
            HapticEngine.shared.verdict(true, corrected: true, praiseDelayMS: 235)
        })
        XCTAssertEqual(correction.pulse, .corrected)
        XCTAssertEqual(correction.playbackSound, .correct)
        XCTAssertEqual(correction.praiseDelayMS, 235)
        let milestone = try XCTUnwrap(StudyActionFeedback.collect {
            HapticEngine.shared.verdict(true, combo: 10, corrected: true, praiseDelayMS: 310)
        })
        XCTAssertEqual(milestone.pulse, .milestone(.big))
        XCTAssertEqual(milestone.playbackSound, .combo)
        XCTAssertEqual(milestone.praiseDelayMS, 310)
        let retry = try XCTUnwrap(StudyActionFeedback.collect {
            HapticEngine.shared.verdict(false, guided: true, corrected: true, praiseDelayMS: 235)
        })
        XCTAssertEqual(retry.pulse, .retry(guided: true))
        XCTAssertNil(retry.praiseDelayMS)
    }

    @MainActor func testNewVerdictWinsOverTapAndDuplicatesDoNotCancelItsAccent() {
        var cadence = HapticEngine.Cadence()
        let start = ContinuousClock.now
        XCTAssertTrue(cadence.accepts(.tap, at: start))
        XCTAssertTrue(cadence.accepts(.milestone(.five), at: start.advanced(by: .milliseconds(2))))
        XCTAssertFalse(cadence.accepts(.tap, at: start.advanced(by: .milliseconds(8))))
        XCTAssertFalse(cadence.accepts(.milestone(.five), at: start.advanced(by: .milliseconds(11))))
        XCTAssertTrue(cadence.accepts(.tap, at: start.advanced(by: .milliseconds(50))))
        let deadline = start.advanced(by: .milliseconds(SFXEngine.rewardAccentMilliseconds))
        XCTAssertTrue(HapticEngine.Cadence.accentIsTimely(deadline: deadline, now: deadline))
        XCTAssertFalse(HapticEngine.Cadence.accentIsTimely(
            deadline: deadline, now: deadline.advanced(by: .milliseconds(55))))
    }

    @MainActor func testFirstMissPublishesOneCompleteCheckpointAndRetryDoesNotChargeAgain() throws {
        guard StudyAutomation.directory != nil else { throw XCTSkip("Requires isolated test storage") }
        let url = PersistenceService.url(for: "progress.json")
        let original = try? Data(contentsOf: url)
        defer {
            if let original { try? original.write(to: url, options: .atomic) }
            else { try? FileManager.default.removeItem(at: url) }
        }
        let now = Date(timeIntervalSince1970: 1_762_000_000)
        var fixture = UserProgress(xp: 0, streak: 0, lastActiveDate: "", completedLessons: [:], mistakesBank: [])
        fixture.hearts = 2
        fixture.nextHeartAt = (now.timeIntervalSince1970 - 1) * 1000
        try PersistenceService.write(fixture, to: "progress.json")
        let store = ProgressStore()
        let question = Question(id: 7, type: .choice, score: 1, difficulty: 1, knowledgePoint: "kp",
                                question: "q", options: ["A", "B"], answer: "A", explanation: "", audio: nil)
        var session = ActiveLessonSession(bookId: "g1up", lessonId: "g1up-u1-kp1", queueIds: [7, 8],
                                          solvedIds: [1], missedIds: [7], combo: 0, maxCombo: 1,
                                          sessionXp: 10, startedAt: "2025-11-01T08:00:00Z")
        var publishes = 0
        let observation = store.$progress.dropFirst().sink { _ in publishes += 1 }
        defer { observation.cancel() }
        XCTAssertTrue(store.recordLessonMiss(lessonId: session.lessonId, lessonTitle: nil, question: question,
                                             repeated: false, now: now) { remaining in
            XCTAssertEqual(remaining, 2) // One due recharge followed by one debit.
            XCTAssertEqual(publishes, 0)
            return session
        })
        XCTAssertEqual(publishes, 1)
        let first = try XCTUnwrap(PersistenceService.read(UserProgress.self, from: "progress.json"))
        XCTAssertEqual(first.hearts, 2)
        XCTAssertEqual(first.activeLesson, session)
        XCTAssertEqual(first.mistakesBank.count, 1)
        let later = now.addingTimeInterval(1)
        store.tickHeartRecharge(now: later)
        XCTAssertEqual(publishes, 1)
        session.queueIds = [8, 7]
        XCTAssertTrue(store.recordLessonMiss(lessonId: session.lessonId, lessonTitle: nil, question: question,
                                             repeated: true, now: later) { _ in session })
        XCTAssertEqual(publishes, 2)
        let retry = try XCTUnwrap(PersistenceService.read(UserProgress.self, from: "progress.json"))
        XCTAssertEqual(retry.activeLesson, session)
        XCTAssertEqual(retry.hearts, first.hearts)
        XCTAssertEqual(retry.nextHeartAt, first.nextHeartAt)
        XCTAssertEqual(retry.mistakesBank, first.mistakesBank)
    }

    private func rms(_ pcm: ArraySlice<Float>) -> Float {
        sqrt(pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count))
    }
}
