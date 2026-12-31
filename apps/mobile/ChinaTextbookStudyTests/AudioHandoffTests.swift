import XCTest
import UIKit
@testable import ChinaTextbookStudy

final class AudioHandoffTests: XCTestCase {
    func testShortPraiseKeepsItsLastSyllableButExplanationsCanYieldEarlier() {
        let word = AudioPlayer.turnTail(remaining: 0.48, praise: true)
        XCTAssertNil(word.fade)
        XCTAssertEqual(word.wait, 0.51, accuracy: 0.001)
        let explanation = AudioPlayer.turnTail(remaining: 0.12, praise: false)
        XCTAssertNil(explanation.fade)
        XCTAssertEqual(explanation.wait, 0.15, accuracy: 0.001)
        XCTAssertNil(AudioPlayer.turnTail(remaining: 0.20, praise: true).fade)
        XCTAssertNotNil(AudioPlayer.turnTail(remaining: 0.20, praise: false).fade)
    }

    func testLongRecordingsFadeWithoutHoldingUpTheNextQuestion() throws {
        for praise in [false, true] {
            for remaining in [0.481, 1.8, 40.0] {
                let timing = AudioPlayer.turnTail(remaining: remaining, praise: praise)
                let fade = try XCTUnwrap(timing.fade)
                XCTAssertEqual(fade, praise ? 0.16 : 0.08, accuracy: 0.001)
                XCTAssertGreaterThan(timing.wait, fade)
                XCTAssertLessThan(timing.wait, 0.2)
            }
        }
    }

    func testUnavailablePlaybackClockNeverDelaysTheNextQuestion() {
        for value: Double in [0, -0.01, .infinity, -.infinity, .nan] {
            let timing = AudioPlayer.turnTail(remaining: value, praise: true)
            XCTAssertNil(timing.fade)
            XCTAssertEqual(timing.wait, 0)
        }
    }

    @MainActor
    func testContinueDuringTheBellCancelsPendingPraise() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        let before = player.feedbackRevision
        player.schedulePraise(try XCTUnwrap(AnswerReaction.Praise.allCases.first), after: .milliseconds(50))
        player.advanceTurn()
        try await Task.sleep(for: .milliseconds(125))
        XCTAssertNotEqual(player.feedbackRevision, before)
        XCTAssertEqual(player.currentRunId, 0)
        XCTAssertFalse(player.playingPraise)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.queueCompletionCount, 0)
    }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    private func workshopQuestion() async throws -> Question {
        try XCTSkipUnless(!SettingsStore.shared.isMuted && !UIAccessibility.isVoiceOverRunning &&
                          UIApplication.shared.applicationState == .active,
                          "Requires an active simulator with speech enabled.")
        await SeedInstaller.prepare()
        let q = try XCTUnwrap(NumberWorkshop.library.first { $0.id == 1001 })
        XCTAssertEqual(q.options, ["4", "2", "3"])
        return q
    }

    @MainActor
    private func waitForPlayback(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<140 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Expected audio handoff did not occur", file: file, line: line)
    }

    @MainActor
    func testWorkshopDigitsReleaseLongQuietTailsWithoutChangingTheirSources() async throws {
        let q = try await workshopQuestion()
        let player = AudioPlayer()
        for path in try XCTUnwrap(q.audio?.options) {
            let url = try XCTUnwrap(player.resolve(try XCTUnwrap(path)))
            let window = try XCTUnwrap(AudioPlayer.speechWindow(url))
            XCTAssertGreaterThan(window.lowerBound, 0.06)
            XCTAssertLessThan(window.lowerBound, 0.30)
            XCTAssertGreaterThan(window.upperBound, 0.55)
            XCTAssertLessThan(window.upperBound, 0.90)
        }
    }

    @MainActor
    func testLastSelectionWinsBothDuringPreparationAndDuringAnAudibleWord() async throws {
        let q = try await workshopQuestion()
        let player = AudioPlayer()
        defer { player.stop() }
        player.playOption(q, index: 0)
        player.playOption(q, index: 1)
        XCTAssertEqual(player.spokenQuestion, "2")
        XCTAssertTrue(player.playingOption)
        try await waitForPlayback { player.speechLevel > 0.02 }
        let run = player.currentRunId
        player.playOption(q, index: 0)
        player.playOption(q, index: 2)
        try await waitForPlayback { player.spokenQuestion == "3" && player.nowPlayingPath != nil }
        XCTAssertEqual(player.currentRunId, run + 1)
        try await waitForPlayback { !player.isPlaying }
        XCTAssertNil(player.failedSpeechRun)
    }

    @MainActor
    func testThreeRapidSelectionsPlayTheLastFileAndNeverResumeOlderWords() async throws {
        let q = try await workshopQuestion()
        let player = AudioPlayer()
        defer { player.stop() }
        let paths = try XCTUnwrap(q.audio?.options)
        let lastFile = try XCTUnwrap(player.resolve(try XCTUnwrap(paths[2]))).lastPathComponent
        player.playOption(q, index: 0)
        try await Task.sleep(for: .milliseconds(120))
        player.playOption(q, index: 1)
        try await Task.sleep(for: .milliseconds(120))
        player.playOption(q, index: 2)
        try await waitForPlayback {
            player.nowPlayingPath == lastFile && player.spokenQuestion == "3" && player.speechLevel > 0.02
        }
        let lastRun = player.currentRunId
        try await waitForPlayback { !player.isPlaying }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(player.currentRunId, lastRun)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.failedSpeechRun)
    }

    @MainActor
    func testRemovingAnOptionNeverSpeaksItOrCancelsAnUnrelatedSelection() async throws {
        let q = try await workshopQuestion()
        let player = AudioPlayer()
        defer { player.stop() }
        player.playOption(q, index: 0, deselecting: true)
        XCTAssertEqual(player.currentRunId, 0)
        player.playOption(q, index: 1)
        player.playOption(q, index: 0, deselecting: true)
        XCTAssertEqual(player.spokenQuestion, "2")
        player.playOption(q, index: 1, deselecting: true)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentRunId, 1)
    }

    @MainActor
    func testAnAutomaticStemYieldsToTheLatestChoiceButManualPlaybackIsProtected() async throws {
        var q = try await workshopQuestion()
        try XCTSkipUnless(SettingsStore.shared.autoNarrate)
        let player = AudioPlayer()
        defer { player.stop() }
        // Use a real short stem to exercise natural completion in this test.
        let paths = try XCTUnwrap(q.audio?.options)
        q.question = q.options[0]
        q.audio?.question = paths[0]
        player.narrate(q)
        player.playOption(q, index: 1)
        player.playOption(q, index: 2)
        XCTAssertEqual(player.spokenQuestion, "4")
        try await waitForPlayback { player.playingOption && player.spokenQuestion == "3" }
        player.narrate(text: q.question, path: paths[0], preview: true)
        let replay = player.currentRunId
        player.playOption(q, index: 1)
        XCTAssertEqual(player.currentRunId, replay)
        XCTAssertEqual(player.spokenQuestion, "4")
        player.stop()
        XCTAssertNil(player.spokenQuestion)
    }

    @MainActor
    func testCheckingImmediatelyReplacesTheOptionWithPraiseAndContinueDropsPendingWork() async throws {
        let q = try await workshopQuestion()
        try XCTSkipUnless(SettingsStore.shared.effectsEnabled && SettingsStore.shared.autoNarrate)
        let player = AudioPlayer()
        defer { player.stop() }
        player.playOption(q, index: 2)
        XCTAssertTrue(player.schedulePraise(.right, after: .zero))
        XCTAssertFalse(player.playingOption)
        try await waitForPlayback { player.playingPraise && player.nowPlayingPath != nil }
        player.advanceTurn()
        player.narrate(q)
        player.playOption(q, index: 1)
        player.stop()
        let run = player.currentRunId
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(player.currentRunId, run)
        XCTAssertFalse(player.isPlaying)
    }

    /// Use the actual single-player path. Never enable sound or change
    /// accessibility settings to make this fixture run.
    @MainActor
    private func beginReward(_ player: AudioPlayer) async throws -> Question {
        let settings = SettingsStore.shared
        try XCTSkipUnless(settings.effectsEnabled && settings.autoNarrate && !settings.isMuted &&
                          !UIAccessibility.isVoiceOverRunning && UIApplication.shared.applicationState == .active,
                          "This exercise requires automatic narration in an active simulator.")
        await SeedInstaller.prepare()
        let book = "g1up-2026"
        let lesson = try DataLoader.shared.loadLesson(bookId: book, lessonId: book + "-u101-kp1")
        let next = try XCTUnwrap(lesson.questions.first)
        let path = try XCTUnwrap(next.audio?.question)
        XCTAssertNotNil(player.resolve(path))
        let ready = await AudioSessionCoordinator.shared.ensureAmbient()
        XCTAssertTrue(ready)
        let reward = try XCTUnwrap(AnswerReaction.Praise.allCases.first)
        player.schedulePraise(reward, after: .zero)
        for _ in 0..<100 {
            if player.nowPlayingPath != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(player.playingPraise)
        XCTAssertEqual(player.nowPlayingPath, reward.fileURL?.lastPathComponent)
        return next
    }

    @MainActor
    func testResultReleasesAnAudibleRewardWithoutStartingAnotherTurn() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        _ = try await beginReward(player)
        try await waitForPlayback { player.speechLevel > 0.02 }
        let run = player.currentRunId
        player.advanceTurn(toResult: true)
        XCTAssertTrue(player.playingPraise)
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentRunId, run)
        XCTAssertEqual(player.queueCompletionCount, 0)
    }

    @MainActor
    func testResultFadeCanStillBeStoppedImmediately() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        _ = try await beginReward(player)
        player.advanceTurn(toResult: true)
        player.stop()
        XCTAssertFalse(player.playingPraise)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.speechLevel, 0)
    }

    @MainActor
    func testContinueHandsTheChannelToOnlyTheLatestQuestion() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        let next = try await beginReward(player)
        let run = player.currentRunId
        var stale = next
        stale.question = "不应播出的旧题"
        stale.audio = nil
        player.advanceTurn()
        player.narrate(stale)
        player.narrate(next)
        XCTAssertEqual(player.currentRunId, run)
        XCTAssertTrue(player.playingPraise)
        XCTAssertNil(player.spokenQuestion)
        for _ in 0..<100 {
            if player.currentRunId != run { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.currentRunId, run + 1)
        XCTAssertFalse(player.playingPraise)
        XCTAssertEqual(player.spokenQuestion, next.question)
        XCTAssertNil(player.failedSpeechRun)
        XCTAssertEqual(player.queueCompletionCount, 0)
    }

    @MainActor
    func testExplicitStopDropsTheDeferredQuestion() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        let next = try await beginReward(player)
        let run = player.currentRunId
        player.advanceTurn()
        player.narrate(next)
        player.stop()
        try await Task.sleep(for: .milliseconds(620))
        XCTAssertEqual(player.currentRunId, run)
        XCTAssertFalse(player.playingPraise)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.spokenQuestion)
        XCTAssertEqual(player.queueCompletionCount, 0)
    }

    @MainActor
    func testManualReplayOwnsTheChannelImmediatelyAndDiscardsThePendingPrompt() async throws {
        let player = AudioPlayer()
        defer { player.stop() }
        let next = try await beginReward(player)
        let run = player.currentRunId
        player.advanceTurn()
        player.narrate(next)
        player.narrate(text: next.question, path: next.audio?.question, slow: true, preview: true)
        XCTAssertEqual(player.currentRunId, run + 1)
        XCTAssertEqual(player.spokenQuestion, next.question)
        XCTAssertFalse(player.playingPraise)
        try await Task.sleep(for: .milliseconds(620))
        XCTAssertEqual(player.currentRunId, run + 1)
        XCTAssertNil(player.failedSpeechRun)
    }
    #endif
}

final class RewardSessionTests: XCTestCase {
    @MainActor func testVerdictSharesItsChannelAndYieldsToTheNextNarration() async {
        let first = expectation(description: "Audible verdict")
        let second = expectation(description: "Next prompt")
        let ambient = expectation(description: "Prompt ended")
        let session = AudioSessionCoordinator { mode in
            switch mode {
            case .narratedReward: first.fulfill()
            case .spokenAudio: second.fulfill()
            case .ambient: ambient.fulfill()
            case .record: XCTFail("Unexpected recording route")
            }
            return true
        }
        _ = await session.rewardActivation().value
        _ = await session.ensureAmbient()
        _ = await session.beginSpokenAudio()
        _ = await session.rewardActivation().value
        session.endSpokenAudio()
        _ = await session.ensureAmbient()
        await fulfillment(of: [first, second, ambient], timeout: 2, enforceOrder: true)
    }

    @MainActor func testRewardNeverDisplacesARecording() async {
        let record = expectation(description: "Recording")
        let released = expectation(description: "Recording released")
        let session = AudioSessionCoordinator { mode in
            switch mode {
            case .record: record.fulfill()
            case .ambient: released.fulfill()
            default: XCTFail("Feedback should borrow the recording session")
            }
            return true
        }
        _ = await session.beginRecording()
        _ = await session.rewardActivation().value
        session.endRecording()
        _ = await session.ensureAmbient()
        await fulfillment(of: [record, released], timeout: 2, enforceOrder: true)
    }
}
