import SwiftUI
import Combine

/// User-facing appearance preference. `.system` follows the device setting;
/// `.light` / `.dark` pin the app to one theme (Duolingo-style opt-in dark).
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }

    /// Value to hand to `.preferredColorScheme` (nil = follow system).
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

/// Persistent user preferences (mute, autoplay narration, appearance, etc.).
/// State is mirrored to UserDefaults so the values are available
/// synchronously at app launch.
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var isMuted: Bool {
        didSet {
            destination?.set(isMuted, forKey: Keys.muted)
            if isMuted { AudioPlayer.shared.stop() }
        }
    }

    @Published var effectsEnabled: Bool {
        didSet {
            destination?.set(effectsEnabled, forKey: Keys.effects)
            if !effectsEnabled {
                SFXEngine.shared.cancelPendingVerdict()
                AudioPlayer.shared.cancelPraise()
            }
            if effectsEnabled && !oldValue { effectsRecovery?.set(true, forKey: Keys.effects) }
        }
    }

    @Published var autoNarrate: Bool {
        didSet {
            destination?.set(autoNarrate, forKey: Keys.autoNarrate)
            if !autoNarrate { AudioPlayer.shared.cancelPraise() }
        }
    }

    @Published var hapticEnabled: Bool {
        didSet { destination?.set(hapticEnabled, forKey: Keys.haptic) }
    }

    @Published var spokenFeedback: AnswerReaction.SpokenFeedback {
        didSet {
            destination?.set(spokenFeedback.rawValue, forKey: Keys.spokenFeedback)
            if spokenFeedback != oldValue { AudioPlayer.shared.cancelPraise() }
        }
    }

    @Published var appearance: AppAppearance {
        didSet { destination?.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// Opt-in local streak reminder. Off until the learner enables it.
    @Published var streakReminderEnabled: Bool {
        didSet { destination?.set(streakReminderEnabled, forKey: Keys.streakReminder) }
    }

    /// Reminder fire time (ios-retention-9). Default 20:00 — late enough to be
    /// a genuine "don't lose it" nudge; the learner can move it in Settings.
    @Published var reminderHour: Int {
        didSet { destination?.set(reminderHour, forKey: Keys.reminderHour) }
    }

    @Published var reminderMinute: Int {
        didSet { destination?.set(reminderMinute, forKey: Keys.reminderMinute) }
    }

    static let defaultReminderHour = 20
    static let defaultReminderMinute = 0

    private let destination: UserDefaults?
    private let effectsRecovery: UserDefaults?

    private enum Keys {
        static let effects = "cstf.effectsEnabled"
        static let muted = "cstf.muted"
        static let autoNarrate = "cstf.autoNarrate"
        static let haptic = "cstf.hapticEnabled"
        static let spokenFeedback = "cstf.spokenFeedback"
        static let appearance = "cstf.appearance"
        static let streakReminder = "cstf.streakReminder"
        static let reminderHour = "cstf.reminderHour"
        static let reminderMinute = "cstf.reminderMinute"
    }

    init(defaults: UserDefaults = .standard,
         arguments: [String] = ProcessInfo.processInfo.arguments,
         hostedTest: Bool = StudyAutomation.hosted,
         restoreEffects: Bool = ProcessInfo.processInfo.environment["CSTF_ENABLE_DEVICE_EFFECTS"] == "1") {
        // A temporary launch may supply strings through NSArgumentDomain. Never migrate
        // its mute override or write interactions back to the learner's settings.
        let temporary = StudyAutomation.isTemporary(arguments: arguments, hosted: hostedTest)
        destination = temporary ? nil : defaults
        // An expressly requested recovery may only turn on effects. Even in
        // that case the app runs with a temporary learner and no migration.
        effectsRecovery = restoreEffects && arguments.contains("-uitest")
            && arguments.contains("-uitest-restore-effects") && !arguments.contains(where: { $0.hasPrefix("-cstf.") })
            ? defaults : nil
        self.isMuted = defaults.bool(forKey: Keys.muted)
        // Migrate the former shared switch once. Later changes are independent.
        let hasEffects = defaults.object(forKey: Keys.effects) != nil
        self.effectsEnabled = hasEffects ? defaults.bool(forKey: Keys.effects) : !defaults.bool(forKey: Keys.muted)
        // Default ON — auto-narration is the whole point of the audio bundle.
        // Launch arguments also arrive as strings ("YES"/"NO"). Treat only
        // an absent key as the default, so manual playback stays manual.
        self.autoNarrate = defaults.object(forKey: Keys.autoNarrate) == nil || defaults.bool(forKey: Keys.autoNarrate)
        self.hapticEnabled = defaults.object(forKey: Keys.haptic) == nil || defaults.bool(forKey: Keys.haptic)
        // Preserve the previous cadence without writing a preference on launch.
        self.spokenFeedback = defaults.string(forKey: Keys.spokenFeedback)
            .flatMap(AnswerReaction.SpokenFeedback.init(rawValue:)) ?? .every
        // Default: light-first (Duolingo's identity), with opt-in dark.
        let raw = defaults.string(forKey: Keys.appearance) ?? AppAppearance.light.rawValue
        self.appearance = AppAppearance(rawValue: raw) ?? .light
        self.streakReminderEnabled = defaults.bool(forKey: Keys.streakReminder)
        let hour = defaults.object(forKey: Keys.reminderHour) as? Int ?? Self.defaultReminderHour
        self.reminderHour = (0...23).contains(hour) ? hour : Self.defaultReminderHour
        let minute = defaults.object(forKey: Keys.reminderMinute) as? Int ?? Self.defaultReminderMinute
        self.reminderMinute = (0...59).contains(minute) ? minute : Self.defaultReminderMinute
        if !hasEffects { destination?.set(effectsEnabled, forKey: Keys.effects) }
    }

    /// "20:00"-style label for the hint line under the reminder toggle.
    var reminderTimeLabel: String {
        String(format: "%02d:%02d", reminderHour, reminderMinute)
    }

    func toggleMute() {
        isMuted.toggle()
    }
}
