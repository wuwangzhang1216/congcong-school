import AVFoundation
import XCTest
@testable import ChinaTextbookStudy

final class AnswerReactionTests: XCTestCase {
    func testActualStreakAndCorrectionTakePriority() {
        var run = AnswerReaction()
        run.grade(true, english: false)
        XCTAssertEqual(run.title, "答对了！")
        XCTAssertEqual(run.praise, .right)
        run.grade(false, english: false)
        XCTAssertEqual(run.combo, 0)
        XCTAssertNil(run.praise)
        XCTAssertEqual(run.title, "这次没答对")
        for _ in 0..<2 { run.grade(true, english: false) }
        run.grade(true, english: false, corrected: true)
        XCTAssertEqual(run.combo, 3)
        XCTAssertEqual(run.praise, .correction)
        XCTAssertEqual(run.title, "这次做对了！")
        run.grade(true, english: false)
        XCTAssertEqual(run.praise, .bravo)
        run.grade(true, english: false)
        XCTAssertEqual(run.praise, .five)
    }

    func testBothLanguagesAndResumeDoNotReplayRewards() {
        for english in [false, true] {
            var run = AnswerReaction(combo: 3)
            XCTAssertNil(run.praise)
            run.grade(true, english: english)
            XCTAssertEqual(run.praise, english ? .perfect : .bravo)
            run.grade(false, english: english)
            for i in 1...16 {
                run.grade(true, english: english)
                XCTAssertEqual(run.combo, i)
                XCTAssertEqual(run.celebrates, [3, 5, 10, 15].contains(i))
                switch i {
                case 3: XCTAssertEqual(run.title, english ? "Great job!" : "真棒！")
                case 5: XCTAssertEqual(run.title, english ? "Unbelievable!" : "做得真好！")
                case 10: XCTAssertEqual(run.title, english ? "Incredible!" : "太厉害了！")
                case 15: XCTAssertEqual(run.title, english ? "Fantastic!" : "干得漂亮！")
                default: XCTAssertNotNil(run.praise)
                }
            }
        }
    }

    func testPraiseStaysInTheLessonLanguageAndRotatesBetweenTurns() throws {
        var reached = Set<AnswerReaction.Praise>()
        for english in [true, false] {
            var run = AnswerReaction()
            for _ in 1...35 {
                let previous = run.title
                run.grade(true, english: english)
                let line = try XCTUnwrap(run.praise)
                XCTAssertEqual(line.rawValue.hasPrefix("en-"), english)
                XCTAssertEqual(run.title, line.words)
                XCTAssertNotEqual(run.title, previous)
                reached.insert(line)
            }
            run.grade(false, english: english)
            XCTAssertNil(run.praise)
            run.grade(true, english: english, corrected: true)
            let correction = try XCTUnwrap(run.praise)
            XCTAssertEqual(correction, english ? .didIt : .correction)
            reached.insert(correction)
        }
        XCTAssertEqual(reached, Set(AnswerReaction.Praise.allCases))
    }

    @MainActor
    func testStoppingDuringFeedbackDelayInvalidatesOnlyThePendingNarration() async throws {
        let player = AudioPlayer()
        let run = player.currentRunId
        let initial = player.feedbackRevision
        let pending = Task {
            await player.narrateFeedback("再试一次", path: nil, after: .milliseconds(120))
        }
        await Task.yield()
        player.stop()
        await pending.value
        XCTAssertNotEqual(player.feedbackRevision, initial)
        XCTAssertEqual(player.currentRunId, run)
        XCTAssertNil(player.failedPrompt)
        XCTAssertFalse(player.isPlaying)
    }

    func testEverySpokenReactionShippedAndPlayable() throws {
        var seen = Set<URL>()
        for line in AnswerReaction.Praise.allCases {
            let url = try XCTUnwrap(line.fileURL, line.words)
            XCTAssertTrue(seen.insert(url).inserted)
            let clip = try AVAudioFile(forReading: url)
            let duration = Double(clip.length) / clip.processingFormat.sampleRate
            XCTAssertTrue((0.35...2.5).contains(duration), line.words)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: clip.processingFormat,
                                                       frameCapacity: AVAudioFrameCount(clip.length)))
            try clip.read(into: buffer)
            XCTAssertGreaterThan(buffer.frameLength, 6000)
        }
    }

    func testMilestoneOnlyReactsInTheVisibleMascot() {
        let owner = AnswerMascot(turn: 2, promptVisible: true, combo: 3, earned: true, celebrates: true)
        XCTAssertEqual(owner.reaction(correct: true, inPrompt: true), .levelup)
        XCTAssertNil(owner.reaction(correct: true, inPrompt: false))
        XCTAssertEqual(owner.reaction(correct: false, inPrompt: true), .wrong)
    }
}

final class AnswerMixTests: XCTestCase {
    func testSpeechPolicyDoesNotChangeTheVisualReward() {
        var run = AnswerReaction()
        for turn in 1...20 {
            run.grade(true, english: turn.isMultiple(of: 2))
            let special = [3, 5, 10, 15, 20].contains(turn)
            XCTAssertEqual(run.speechDelay(for: .every), special ? 310 : 235)
            XCTAssertEqual(run.speechDelay(for: .highlights), special ? 310 : nil)
            XCTAssertNil(run.speechDelay(for: .off))
            XCTAssertFalse(run.title.isEmpty)
        }
        run.grade(false, english: false)
        XCTAssertNil(run.speechDelay(for: .every))
        run.grade(true, english: true, corrected: true)
        XCTAssertTrue(run.corrected)
        XCTAssertEqual(run.speechDelay(for: .highlights), 310)
    }

    func testDuckingPreservesBothAttacksAndMakesRoomForTheFirstSyllable() {
        for (sound, step, delay) in [(SFXEngine.SFX.correct, 0, 235), (.correct, 8, 235),
                                     (.correct, 0, 310), (.combo, 2, 310), (.combo, 4, 310), (.combo, 8, 310)] {
            let dry = SFXEngine.samples(for: sound, pitchStep: step)
            let wet = SFXEngine.samples(for: sound, pitchStep: step, praiseDelayMS: delay)
            XCTAssertEqual(wet.count, dry.count)
            XCTAssertEqual(wet.prefix(9_000), dry.prefix(9_000))
            let voiced = (delay + 60) * 441 / 10
            for index in voiced..<(voiced + 5_292) where abs(dry[index]) > 0.001 {
                XCTAssertEqual(wet[index], dry[index] * 0.501187, accuracy: 0.000002)
            }
            XCTAssertEqual(wet.last, 0)
            XCTAssertEqual(SFXEngine.samples(for: sound, pitchStep: step), dry)
        }
        XCTAssertEqual(SFXEngine.samples(for: .wrong), SFXEngine.samples(for: .wrong, praiseDelayMS: 235))
    }

    @MainActor func testTemporaryVoicePreferenceCannotEscapeItsSession() throws {
        let name = "feedback-" + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        let regular = SettingsStore(defaults: prefs, arguments: [], hostedTest: false)
        XCTAssertEqual(regular.spokenFeedback, .every)
        XCTAssertNil(prefs.object(forKey: "cstf.spokenFeedback"))
        regular.spokenFeedback = .highlights
        let preview = SettingsStore(defaults: prefs, arguments: ["-uitest"], hostedTest: false)
        preview.spokenFeedback = .off
        XCTAssertEqual(SettingsStore(defaults: prefs, arguments: [], hostedTest: false).spokenFeedback, .highlights)
    }
}
