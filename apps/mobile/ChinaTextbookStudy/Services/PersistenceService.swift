import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// One launch boundary for UI tests, hosted tests and temporary preview
/// arguments. It must be in force before a store migrates its first value.
enum StudyAutomation {
    static let hosted = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        || Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }

    static func isTemporary(arguments: [String], hosted: Bool) -> Bool {
        hosted || arguments.contains {
            $0.hasPrefix("-uitest") || $0.hasPrefix("-cstf.") || $0 == "-mockUpdate"
                || $0 == "-appUpdate.skipped" || $0 == "-UIPreferredContentSizeCategoryName"
        }
    }

    #if DEBUG
    // Exercise the no-network path while keeping the wireless XCTest link alive.
    static func checkNetwork() throws {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uitest") && args.contains("-uitest-offline") {
            throw URLError(.notConnectedToInternet)
        }
    }
    #endif

    static let active = isTemporary(arguments: ProcessInfo.processInfo.arguments, hosted: hosted)

    /// The runner issues one UUID for both launches of a resume test. Never
    /// accept paths or arbitrary defaults domains from launch arguments.
    static func sessionID(arguments: [String]) -> UUID? {
        guard arguments.contains("-uitest"),
              let index = arguments.firstIndex(of: "-uitest-session"),
              arguments.indices.contains(index + 1) else { return nil }
        return UUID(uuidString: arguments[index + 1])
    }

    static let session = sessionID(arguments: ProcessInfo.processInfo.arguments)
    // The icon test shares a preference suite across launches but deliberately
    // starts with fresh activity. Only the lesson journey reloads its progress.
    static let resumesLesson = session != nil && ProcessInfo.processInfo.arguments.contains("-uitest-resume")
    private static let identifier = (session ?? UUID()).uuidString
    static let preferences: UserDefaults = active
        ? UserDefaults(suiteName: "cstf.automation." + identifier)! : .standard
    static let directory: URL? = active
        ? FileManager.default.temporaryDirectory.appendingPathComponent("cstf-automation-" + identifier, isDirectory: true) : nil

    static var canChangeIcon: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uitest") { return true }
        #endif
        return !active
    }
}

/// Read/write JSON snapshots under `Application Support/cstf/`.
/// Used by ProgressStore (and any future per-user state).
enum PersistenceService {
    private static var root: URL {
        let fm = FileManager.default
        if let directory = StudyAutomation.directory {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        }
        let base = (try? fm.url(for: .applicationSupportDirectory,
                                in: .userDomainMask,
                                appropriateFor: nil,
                                create: true)) ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("cstf", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for filename: String) -> URL {
        root.appendingPathComponent(filename)
    }

    static func read<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = url(for: filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, to filename: String) throws {
        let url = url(for: filename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)

        // ios-retention-3: every progress save also refreshes the lightweight
        // home-screen-widget snapshot in the App Group container. Failures are
        // silent — the widget is a bonus surface, never a reason to fail a save.
        if let progress = value as? UserProgress {
            syncWidgetSnapshot(from: progress)
        }
    }

    // MARK: - Home-screen widget snapshot (ios-retention-3)

    /// App Group shared between the main app and the widget extension.
    /// Must match both targets' `com.apple.security.application-groups`.
    static let appGroupId = StreakSnapshot.appGroupId

    /// Filename of the snapshot JSON inside the App Group container.
    static let widgetSnapshotFilename = StreakSnapshot.filename

    /// Lightweight, denormalised state the widget needs. Raw date-keyed
    /// fields (`lastActiveDate` / `lastXpDate` / `streakFreezes`) are
    /// included so the widget can re-derive "today" values after midnight
    /// without the app running.
    typealias WidgetSnapshot = StreakSnapshot

    /// Last snapshot bytes written this process — skip redundant disk writes
    /// and (more importantly) redundant WidgetKit timeline reloads.
    private static var lastSnapshotData: Data?

    /// Pure mapping from the full progress blob to the widget snapshot.
    static func widgetSnapshot(from p: UserProgress, now: Date = Date()) -> WidgetSnapshot {
        let today = SRS.todayString(now: now)
        // Mirror of ProgressStore.salvageableStreak — computed here from the
        // raw blob so the write path never has to reach back into the store.
        let effective: Int
        if p.lastActiveDate == today {
            effective = p.streak
        } else {
            let adv = Streak.advance(
                streak: p.streak,
                streakFreezes: p.streakFreezes ?? 0,
                lastActiveDate: p.lastActiveDate,
                today: today
            )
            effective = adv.streak == p.streak + 1 ? p.streak : 0
        }
        return WidgetSnapshot(
            schema: 1,
            streak: p.streak,
            effectiveStreak: effective,
            streakFreezes: p.streakFreezes ?? 0,
            studiedToday: p.lastActiveDate == today,
            lastActiveDate: p.lastActiveDate,
            hearts: p.hearts ?? Economy.maxHearts,
            dailyGoal: p.dailyGoal ?? Economy.defaultDailyGoal,
            todayXp: p.lastXpDate == today ? (p.todayXp ?? 0) : 0,
            lastXpDate: p.lastXpDate ?? "",
            savedAtDay: today,
            pandaActivity: p.pandaActivity
        )
    }

    /// Write the snapshot into the App Group container and poke WidgetKit.
    /// Silently no-ops when the container is unavailable (e.g. entitlement
    /// missing on an ad-hoc build) — never affects the main save path.
    static func syncWidgetSnapshot(from p: UserProgress, now: Date = Date()) {
        guard !StudyAutomation.active else { return }
        guard let container = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupId)
        else { return }

        let snapshot = widgetSnapshot(from: p, now: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        guard data != lastSnapshotData else { return }

        let url = container.appendingPathComponent(widgetSnapshotFilename)
        do {
            try data.write(to: url, options: .atomic)
            lastSnapshotData = data
        } catch {
            return
        }

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
