import XCTest
@testable import ChinaTextbookStudy

final class LiveIntegrationTests: XCTestCase {
    func testEveryTemporaryLaunchActivatesTheSameIsolationBoundary() {
        XCTAssertFalse(StudyAutomation.isTemporary(arguments: ["Study"], hosted: false))
        XCTAssertTrue(StudyAutomation.isTemporary(arguments: ["Study"], hosted: true))
        for flag in ["-uitest", "-uitest-route", "-uitest-earned", "-uitest-restore-effects",
                     "-cstf.muted", "-cstf.appearance", "-cstf.effectsEnabled", "-mockUpdate",
                     "-appUpdate.skipped", "-UIPreferredContentSizeCategoryName"] {
            XCTAssertTrue(StudyAutomation.isTemporary(arguments: ["Study", flag, "YES"], hosted: false), flag)
        }
    }

    func testOnlyExplicitUUIDSessionsCanReconnectToAnIsolatedLearner() {
        let id = UUID()
        XCTAssertEqual(StudyAutomation.sessionID(arguments: ["-uitest", "-uitest-session", id.uuidString]), id)
        XCTAssertNil(StudyAutomation.sessionID(arguments: ["-uitest-session", id.uuidString]))
        XCTAssertNil(StudyAutomation.sessionID(arguments: ["-uitest", "-uitest-session"]))
        XCTAssertNil(StudyAutomation.sessionID(arguments: ["-uitest", "-uitest-session", "../cstf"]))
    }

    @MainActor func testHostedProgressCanBeReloadedWithoutConnectingToCloudOrBackgroundTasks() throws {
        let directory = try XCTUnwrap(StudyAutomation.directory)
        XCTAssertTrue(directory.lastPathComponent.hasPrefix("cstf-automation-"))
        XCTAssertTrue(StudyAutomation.preferences !== UserDefaults.standard)
        XCTAssertTrue(ReleaseRefresh.isIsolated)
        let name = UUID().uuidString + ".json"
        let file = PersistenceService.url(for: name)
        XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL, directory.standardizedFileURL)
        defer { try? FileManager.default.removeItem(at: file) }
        try PersistenceService.write(["question": 3], to: name)
        XCTAssertEqual(PersistenceService.read([String: Int].self, from: name), ["question": 3])
        let sync = CloudSyncService()
        sync.sync(ProgressStore(), manual: true)
        XCTAssertEqual(sync.status, .isolated)
    }

    func testWidgetOpensOnlyTheStudyRoute() throws {
        XCTAssertEqual(LearningDestination(url: try XCTUnwrap(PandaWidgetMoment.learningURL)), .learn)
        for url in ["cstf://unknown", "cstf://streak/restore", "cstf://streak?reset=1",
                    "https://streak", "cstf://streak#delete", "cstf://user@streak", "cstf://streak:12"] {
            XCTAssertNil(LearningDestination(url: try XCTUnwrap(URL(string: url))), url)
        }
    }

    @MainActor func testBackgroundVersionOnlyOnceAndOptIn() {
        XCTAssertTrue(ReleaseRefresh.shouldNotify(version: "2", previous: "1", enabled: true, active: false))
        XCTAssertFalse(ReleaseRefresh.shouldNotify(version: nil, previous: "1", enabled: true, active: false))
        XCTAssertFalse(ReleaseRefresh.shouldNotify(version: "2", previous: "2", enabled: true, active: false))
        XCTAssertFalse(ReleaseRefresh.shouldNotify(version: "2", previous: "1", enabled: false, active: false))
        XCTAssertFalse(ReleaseRefresh.shouldNotify(version: "2", previous: nil, enabled: true, active: true))
    }

    @MainActor func testDistributionCapabilities() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertEqual(info["BGTaskSchedulerPermittedIdentifiers"] as? [String], [ReleaseRefresh.identifier])
        XCTAssertEqual(info["UIBackgroundModes"] as? [String], ["fetch"])
        let types = try XCTUnwrap(info["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.first?["CFBundleURLSchemes"] as? [String], ["cstf"])
    }
}

final class InteractionFeedbackTests: XCTestCase {
    #if DEBUG && targetEnvironment(simulator)
    @MainActor func testColdStartRendersATapOnlyWithEffectsEnabled() async throws {
        let engine = SFXEngine.isolatedForTests()
        let settings = SettingsStore.shared
        let old = (settings.effectsEnabled, settings.hapticEnabled)
        defer { (settings.effectsEnabled, settings.hapticEnabled) = old }
        settings.effectsEnabled = false
        settings.hapticEnabled = true
        engine.play(.tap)
        try await Task.sleep(for: .milliseconds(120))
        let mutedFrames = await engine.renderedFrames
        XCTAssertEqual(mutedFrames, 0)
        settings.hapticEnabled = false
        settings.effectsEnabled = true
        engine.play(.tap)
        for _ in 0..<80 {
            if await engine.renderedFrames > 0 { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("The first tap never advanced the player node's render clock")
    }
    #endif

    func testEveryEffectProducesFiniteAudiblePCM() {
        for effect in SFXEngine.SFX.allCases {
            let samples = SFXEngine.samples(for: effect)
            XCTAssertTrue(samples.allSatisfy(\.isFinite), effect.rawValue)
            let peak = samples.map(abs).max() ?? 0
            XCTAssertGreaterThan(peak, 0.03, effect.rawValue)
            XCTAssertLessThan(peak, 1, effect.rawValue)
        }
        let click = SFXEngine.samples(for: .tap)
        XCTAssertEqual(click.count, 4_410)
        XCTAssertGreaterThan(click.prefix(441).map(abs).max() ?? 0, 0.13)
        XCTAssertEqual(click, SFXEngine.samples(for: .tap, pitchStep: -1))
        XCTAssertEqual(SFXEngine.samples(for: .tap, pitchStep: 8), SFXEngine.samples(for: .tap, pitchStep: 9))
    }

    func testBothVerdictsHaveTwoDistinctAttacksWithoutOverpoweringSpeech() {
        func rms(_ pcm: ArraySlice<Float>) -> Float {
            sqrt(pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count))
        }
        for sound: SFXEngine.SFX in [.correct, .combo, .wrong, .guidedRetry] {
            for step in 0...8 {
                let samples = SFXEngine.samples(for: sound, pitchStep: step)
                let first = rms(samples[0..<1500])
                // Center each measurement on its actual attack. The positive
                // cue leaves an extra 18 ms between its two strikes.
                let ms = sound == .correct || sound == .combo ? SFXEngine.rewardAccentMilliseconds : 101
                let accent = 44_100 * ms / 1_000
                let gap = rms(samples[(accent - 1050)..<accent])
                let second = rms(samples[accent..<(accent + 1200)])
                XCTAssertGreaterThan(first, 0.075)
                XCTAssertGreaterThan(second, gap * 1.6)
                XCTAssertLessThan(second, rms(samples[0..<1200]) * 1.5)
                XCTAssertLessThan(samples.map(abs).max() ?? 1, 0.85)
                XCTAssertLessThan(rms(samples.suffix(440)), 0.015)
            }
        }
    }

    private func isolatedDefaults() throws -> UserDefaults {
        let name = "StudyFeedbackTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor func testOrdinaryLaunchRespectsLegacyMuteAndIndependentEffectsPreference() throws {
        let defaults = try isolatedDefaults()
        defaults.set(true, forKey: "cstf.muted")
        let first = SettingsStore(defaults: defaults, arguments: [], hostedTest: false)
        XCTAssertFalse(first.effectsEnabled)
        XCTAssertFalse(defaults.bool(forKey: "cstf.effectsEnabled"))
        first.isMuted = false
        let next = SettingsStore(defaults: defaults, arguments: [], hostedTest: false)
        XCTAssertFalse(next.effectsEnabled)
        next.effectsEnabled = true
        next.hapticEnabled = false
        XCTAssertTrue(defaults.bool(forKey: "cstf.effectsEnabled"))
        XCTAssertFalse(defaults.bool(forKey: "cstf.hapticEnabled"))
    }

    @MainActor func testTemporaryLaunchNeverMigratesOrPersistsEdits() throws {
        for options in [["-uitest"], ["-uitest-book", "test"], ["-cstf.muted", "YES"], ["-mockUpdate"], []] {
            let defaults = try isolatedDefaults()
            defaults.set("YES", forKey: "cstf.muted")
            let before = defaults.dictionaryRepresentation() as NSDictionary
            let launch = SettingsStore(defaults: defaults, arguments: options, hostedTest: options.isEmpty)
            XCTAssertNil(defaults.object(forKey: "cstf.effectsEnabled"))
            launch.isMuted = false
            launch.effectsEnabled = true
            launch.hapticEnabled = false
            launch.autoNarrate = false
            launch.appearance = .dark
            launch.streakReminderEnabled = true
            launch.reminderHour = 12
            launch.reminderMinute = 37
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
        }
    }

    @MainActor func testExplicitRecoveryCanOnlyTurnEffectsOn() throws {
        let defaults = try isolatedDefaults()
        defaults.set(false, forKey: "cstf.effectsEnabled")
        defaults.set(true, forKey: "cstf.muted")
        let before = defaults.dictionaryRepresentation() as NSDictionary
        let args = ["-uitest", "-uitest-restore-effects"]
        for (options, consent) in [(args, false), (["-uitest"], true), (["-uitest-restore-effects"], true),
                                   (args + ["-cstf.muted", "YES"], true)] {
            let launch = SettingsStore(defaults: defaults, arguments: options, hostedTest: false, restoreEffects: consent)
            launch.effectsEnabled = true
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
        }
        let recovery = SettingsStore(defaults: defaults, arguments: args, hostedTest: false, restoreEffects: true)
        recovery.isMuted = false
        recovery.streakReminderEnabled = true
        recovery.hapticEnabled = false
        recovery.autoNarrate = false
        recovery.appearance = .dark
        XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
        recovery.effectsEnabled = true
        XCTAssertTrue(defaults.bool(forKey: "cstf.effectsEnabled"))
        recovery.effectsEnabled = false
        XCTAssertTrue(defaults.bool(forKey: "cstf.effectsEnabled"))
        defaults.set(false, forKey: "cstf.effectsEnabled")
        XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
    }

    @MainActor func testStringOverridesDoNotReverseIndependentSwitches() throws {
        let defaults = try isolatedDefaults()
        defaults.set("YES", forKey: "cstf.muted")
        defaults.set("YES", forKey: "cstf.effectsEnabled")
        defaults.set("NO", forKey: "cstf.hapticEnabled")
        let launch = SettingsStore(defaults: defaults, arguments: ["-uitest"], hostedTest: false)
        XCTAssertTrue(launch.isMuted)
        XCTAssertTrue(launch.effectsEnabled)
        XCTAssertFalse(launch.hapticEnabled)
    }

    @MainActor func testCommittedActionUsesOnePlanEvenWithNestedActions() throws {
        var calls = 0
        let click = try XCTUnwrap(StudyActionFeedback.collect {
            StudyActionFeedback.perform { calls += 1 }
        })
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(click.sound, .tap)
        XCTAssertEqual(click.pulse, .tap)
        let verdict = try XCTUnwrap(StudyActionFeedback.collect {
            HapticEngine.shared.verdict(true, combo: 4)
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
        })
        XCTAssertEqual(verdict.sound, .correct)
        XCTAssertEqual(verdict.pitchStep, 3)
        XCTAssertEqual(verdict.pulse, .correct)
        let retry = try XCTUnwrap(StudyActionFeedback.collect { HapticEngine.shared.verdict(false, guided: true) })
        XCTAssertEqual(retry.sound, .wrong)
        XCTAssertEqual(retry.pulse, .retry(guided: true))
    }

    @MainActor func testCompletionOwnsFeedbackAndNextTapStillWorks() {
        let last = StudyActionFeedback.collect {
            SFXEngine.shared.play(.progressTick)
            HapticEngine.shared.prepareForCompletion()
        }
        XCTAssertNil(last)
        XCTAssertEqual(StudyActionFeedback.collect {}?.sound, .tap)
    }
}
