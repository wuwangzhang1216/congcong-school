import XCTest
import UIKit
@testable import ChinaTextbookStudy

final class PandaMoodTests: XCTestCase {
    private let day = SRS.dateFormatter.date(from: "2026-03-07")!

    func testFullDaysAwayAndWidgetTimeline() {
        let activity = PandaActivity(day: "2026-03-07")
        let dates = StreakDisplay.timelineDates(from: day.addingTimeInterval(43_200))
        let expected: [PandaMood] = [.excited, .happy, .tired, .longing, .pout, .pout, .sad, .sad, .sleeping]
        XCTAssertEqual(dates.map { activity.greeting(streak: 1, at: $0).mood }, expected)
        XCTAssertTrue(dates.dropFirst().allSatisfy { Calendar.current.startOfDay(for: $0) == $0 })
        XCTAssertEqual(activity.greeting(streak: 7, at: day).mood, .proud)
        XCTAssertEqual(activity.greeting(streak: 6, at: day).mood, .excited)
        for key in ["", "bad", "2030-01-01"] {
            XCTAssertEqual(PandaActivity(day: key).greeting(streak: 9, at: day).mood, .happy)
        }
        XCTAssertEqual(StreakDisplay(snapshot: nil, date: day).greeting.mood, .happy)
    }

    func testLegacySnapshotAndShieldExpiry() throws {
        var p = UserProgress(xp: 30, streak: 8, lastActiveDate: "2026-03-07",
                             completedLessons: [:], mistakesBank: [])
        p.streakFreezes = 1
        p.lastXpDate = p.lastActiveDate
        p.todayXp = 30
        let data = try JSONEncoder().encode(PersistenceService.widgetSnapshot(from: p, now: day))
        let saved = try JSONDecoder().decode(StreakSnapshot.self, from: data)
        XCTAssertNil(saved.pandaActivity)
        let states = StreakDisplay.timelineDates(from: day).map { StreakDisplay(snapshot: saved, date: $0) }
        XCTAssertEqual(states.map(\.streak), [8, 8, 8, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(states[0].todayXp, 30)
        XCTAssertTrue(states.dropFirst().allSatisfy { !$0.studiedToday && $0.todayXp == 0 })
        XCTAssertEqual(states[0].greeting.mood, .proud)
        XCTAssertEqual(states[2].greeting.mood, .tired)
        XCTAssertEqual(states.last?.greeting.mood, .sleeping)
    }

    func testReunionAndBackup() throws {
        let activity = PandaActivity(day: "2026-03-03").studying(on: day)
        XCTAssertTrue(activity.reunion)
        XCTAssertEqual(activity.studying(on: day), activity)
        XCTAssertFalse(PandaActivity(day: "").studying(on: day).reunion)
        XCTAssertFalse(PandaActivity(day: "2026-03-04").studying(on: day).reunion)
        var p = UserProgress(xp: 10, streak: 1, lastActiveDate: "2026-03-07",
                             completedLessons: [:], mistakesBank: [])
        p.pandaActivity = activity
        let envelope = try Backup.validate(Backup.encode(Backup.makeEnvelope(from: p))).get()
        let restored = Backup.userProgress(from: envelope)
        XCTAssertEqual(restored.studyActivity, activity)
        let snapshot = PersistenceService.widgetSnapshot(from: restored, now: day)
        let display = StreakDisplay(snapshot: snapshot, date: day)
        XCTAssertEqual(display.greeting.mood, .excited)
        XCTAssertTrue(display.greeting.message.contains("欢迎回来"))
        XCTAssertEqual(display.greeting, activity.greeting(streak: 1, at: day))
    }

    @MainActor
    func testBundledArtworkAndAlternateIcons() throws {
        let names = Set(PandaMood.allCases.compactMap(\.alternateIconName))
        XCTAssertEqual(names.count, 7)
        XCTAssertNil(PandaMood.happy.alternateIconName)
        // Bundle.infoDictionary resolves device-specific keys for the running device.
        let data = try Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            let icons = try XCTUnwrap(plist?[key] as? [String: Any])
            let alternate = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
            XCTAssertEqual(Set(alternate.keys), names)
        }
        for mood in PandaMood.allCases {
            XCTAssertNotNil(UIImage(named: mood.imageName), mood.rawValue)
        }
    }
}

// Simulate the current SpringBoard icon across controller lifetimes without
// ever changing the test host's icon or writing to its standard defaults.
@MainActor
private final class IconHarness {
    let defaults: UserDefaults
    var icon: String?
    var supported = true
    var fails = false
    var requests: [String?] = []

    init(defaults: UserDefaults, icon: String?) {
        self.defaults = defaults
        self.icon = icon
    }

    func launch() -> PandaIconController {
        PandaIconController(defaults: defaults, readIcon: { self.icon },
                            canChange: { self.supported }, setIcon: { name in
            self.requests.append(name)
            if self.fails { throw CocoaError(.userCancelled) }
            self.icon = name
        })
    }
}

extension PandaMoodTests {
    @MainActor
    private func iconHarness(_ mood: PandaMood = .happy) throws -> IconHarness {
        let suite = "PandaMoodTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return IconHarness(defaults: defaults, icon: mood.alternateIconName)
    }

    @MainActor
    func testAutomaticIconSurvivesRelaunchWithAnAlternateIcon() async throws {
        let system = try iconHarness()
        let controller = system.launch()
        XCTAssertTrue(controller.automatic)
        await controller.sync(.happy)
        await controller.sync(.proud)
        await controller.sync(.proud)
        XCTAssertEqual(system.requests, [PandaMood.proud.alternateIconName])
        let restored = system.launch()
        XCTAssertTrue(restored.automatic)
        await restored.sync(.happy)
        XCTAssertNil(restored.current)
        XCTAssertEqual(system.requests, [PandaMood.proud.alternateIconName, nil])
    }

    @MainActor
    func testLegacyManuallySelectedIconStaysFixedUntilAutomaticIsChosen() async throws {
        let system = try iconHarness(.tired)
        let controller = system.launch()
        XCTAssertFalse(controller.automatic)
        await controller.sync(.excited)
        XCTAssertEqual(controller.current, PandaMood.tired.alternateIconName)
        let enabled = await controller.apply(.tired, automatic: true)
        XCTAssertTrue(enabled)
        XCTAssertTrue(system.requests.isEmpty)
        let restored = system.launch()
        XCTAssertTrue(restored.automatic)
        await restored.sync(.excited)
        XCTAssertEqual(system.requests, [PandaMood.excited.alternateIconName])
    }

    @MainActor
    func testPrimaryIconCanBePinnedWithoutChangingTheSystemIcon() async throws {
        let system = try iconHarness()
        let pinned = await system.launch().apply(.happy, automatic: false)
        XCTAssertTrue(pinned)
        let restored = system.launch()
        XCTAssertFalse(restored.automatic)
        await restored.sync(.sleeping)
        XCTAssertNil(restored.current)
        XCTAssertTrue(system.requests.isEmpty)
    }

    @MainActor
    func testUnsupportedIconChangeSkipsAutomaticRequest() async throws {
        let system = try iconHarness()
        system.supported = false
        let controller = system.launch()
        await controller.sync(.longing)
        XCTAssertTrue(system.requests.isEmpty)
        XCTAssertFalse(controller.applying)
        XCTAssertNil(controller.current)
    }

    @MainActor
    func testFailedManualChangeKeepsAutomaticSelectionAndAllowsRetry() async throws {
        let system = try iconHarness()
        let controller = system.launch()
        system.fails = true
        let applied = await controller.apply(.sad, automatic: false)
        XCTAssertFalse(applied)
        XCTAssertFalse(controller.applying)
        XCTAssertNil(controller.current)
        XCTAssertTrue(controller.automatic)
        XCTAssertTrue(system.launch().automatic)
        system.fails = false
        let retried = await controller.apply(.sad, automatic: false)
        XCTAssertTrue(retried)
        XCTAssertEqual(controller.current, PandaMood.sad.alternateIconName)
        XCTAssertFalse(controller.automatic)
        XCTAssertFalse(system.launch().automatic)
    }

    @MainActor
    func testFailedAutomaticOptInKeepsThePinnedIcon() async throws {
        let system = try iconHarness(.pout)
        let controller = system.launch()
        system.fails = true
        let enabled = await controller.apply(.proud, automatic: true)
        XCTAssertFalse(enabled)
        XCTAssertFalse(controller.applying)
        XCTAssertFalse(controller.automatic)
        XCTAssertEqual(controller.current, PandaMood.pout.alternateIconName)
        XCTAssertFalse(system.launch().automatic)
    }
}
