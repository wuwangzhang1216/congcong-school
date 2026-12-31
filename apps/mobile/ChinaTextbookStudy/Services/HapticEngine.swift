import UIKit

/// The counter is the current uninterrupted run, not total correct answers.
/// Sound, touch and the visible celebration must agree on the same threshold.
enum AnswerMilestone: Int, CaseIterable, Sendable {
    case triple = 3, five = 5, big = 10

    static func at(_ count: Int) -> Self? {
        if count >= big.rawValue && count.isMultiple(of: five.rawValue) { return .big }
        return Self(rawValue: count)
    }
}

/// Resolve one committed action synchronously. A selection, verdict or reward
/// can replace either channel of the default click without adding a second one.
@MainActor
struct StudyActionFeedback {
    enum Pulse: Equatable {
        case tap, correct, corrected, milestone(AnswerMilestone), retry(guided: Bool), wrong, success, heartLoss
    }
    private enum Owner { case control, verdict, handled }
    private(set) var sound: SFXEngine.SFX = .tap
    private(set) var pitchStep = 0
    private(set) var praiseDelayMS: Int?
    private(set) var pulse: Pulse = .tap
    private var owner: Owner = .control
    private var onVerdict: ((Self) -> Void)?
    private static var pending: Self?

    static func perform(_ action: () -> Void) {
        collect(onVerdict: { $0.deliver() }, action)?.deliver()
    }

    var playbackSound: SFXEngine.SFX {
        pulse == .retry(guided: true) ? .guidedRetry : sound
    }

    private func deliver() {
        SFXEngine.shared.play(playbackSound, pitchStep: pitchStep, praiseDelayMS: praiseDelayMS)
        HapticEngine.shared.emit(pulse)
    }

    /// A final match may also select a tile, deduct a heart or grant XP.
    /// Commit both channels together so no later sub-action replaces half of them.
    static func verdict(_ correct: Bool, combo: Int, guided: Bool,
                        corrected: Bool = false, praiseDelayMS: Int? = nil) {
        var plan = Self()
        plan.owner = .verdict
        if correct {
            plan.pitchStep = min(8, max(1, combo) - 1)
            plan.praiseDelayMS = praiseDelayMS
            if let milestone = AnswerMilestone.at(combo) {
                plan.sound = .combo
                plan.pulse = .milestone(milestone)
            } else {
                plan.sound = .correct
                plan.pulse = corrected ? .corrected : .correct
            }
        } else {
            plan.sound = .wrong
            plan.pulse = .retry(guided: guided)
        }
        guard let action = pending else { plan.deliver(); return }
        guard action.owner == .control else { return }
        // The verdict is final. Fire before encoding a large progress snapshot.
        // Temporarily leave capture mode so both channels reach their drivers.
        if let send = action.onVerdict {
            pending = nil
            send(plan)
            plan.owner = .handled
        }
        pending = plan
    }

    static func collect(onVerdict: ((Self) -> Void)? = nil, _ action: () -> Void) -> Self? {
        guard pending == nil else { action(); return nil }
        pending = .init()
        pending?.onVerdict = onVerdict
        defer { pending = nil }
        action()
        return pending?.owner == .handled ? nil : pending
    }

    static func capture(_ sound: SFXEngine.SFX, pitchStep: Int) -> Bool {
        guard pending != nil else { return false }
        guard pending?.owner == .control else { return true }
        if sound != .tap || pending?.sound == .tap {
            pending?.sound = sound
            pending?.pitchStep = pitchStep
        }
        return true
    }

    static func capture(_ pulse: Pulse) -> Bool {
        guard pending != nil else { return false }
        guard pending?.owner == .control else { return true }
        if pulse != .tap || pending?.pulse == .tap { pending?.pulse = pulse }
        return true
    }

    static func deferToResult() { pending?.owner = .handled }
}

/// Keep the generators alive and ready across the question/feedback transition.
@MainActor
final class HapticEngine {
    static let shared = HapticEngine()

    /// Ignore secondary callbacks from the same tap. A real verdict always
    /// supersedes a nearby selection, even on a fast last-pair submission.
    struct Cadence {
        private var previous: (pulse: StudyActionFeedback.Pulse, time: ContinuousClock.Instant)?

        mutating func accepts(_ pulse: StudyActionFeedback.Pulse, at time: ContinuousClock.Instant) -> Bool {
            if let previous, previous.time.duration(to: time) < .milliseconds(35),
               pulse == .tap || pulse == previous.pulse { return false }
            previous = (pulse, time)
            return true
        }

        static func accentIsTimely(deadline: ContinuousClock.Instant, now: ContinuousClock.Instant) -> Bool {
            // Drop orphaned beats on resumption or after a blocked main thread.
            now >= deadline && deadline.duration(to: now) <= .milliseconds(45)
        }
    }

    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    private var cadence = Cadence()
    private var celebration: Task<Void, Never>?

    private init() {}

    /// Touch-down only warms the engine. A cancelled touch must be silent.
    func prepareForAction() {
        guard isEnabled else { return }
        lightImpact.prepare()
        softImpact.prepare()
        mediumImpact.prepare()
    }

    /// The result screen owns the completion pulse. Avoid stacking the
    /// last Continue tap and its sound on top of the result animation.
    func prepareForCompletion() {
        StudyActionFeedback.deferToResult()
        celebration?.cancel()
        guard isEnabled else { return }
        mediumImpact.prepare()
    }

    /// Light tap — option selection, button press.
    func tap() { emit(.tap) }
    func correct() { emit(.correct) }
    func wrong() { emit(.wrong) }
    func success() { emit(.success) }
    func heartLoss() { emit(.heartLoss) }

    func verdict(_ correct: Bool, combo: Int = 1, guided: Bool = false,
                 corrected: Bool = false, praiseDelayMS: Int? = nil) {
        StudyActionFeedback.verdict(correct, combo: combo, guided: guided,
                                    corrected: corrected, praiseDelayMS: praiseDelayMS)
    }

    fileprivate func emit(_ pulse: StudyActionFeedback.Pulse) {
        guard !StudyActionFeedback.capture(pulse) else { return }
        guard isEnabled else { celebration?.cancel(); return }
        guard cadence.accepts(pulse, at: .now) else { return }
        // Only a committed, distinct action replaces a pending accent. A press
        // that becomes a scroll or a duplicate tap cannot swallow the beat.
        celebration?.cancel()
        switch pulse {
        case .tap:
            lightImpact.impactOccurred(intensity: 0.56)
            lightImpact.prepare()
        case .correct: mediumImpact.impactOccurred(intensity: 0.76)
        case .corrected:
            softImpact.impactOccurred(intensity: 0.48)
            accent(lightImpact, intensity: 0.78)
        case .milestone(let tier): celebrate(tier)
        case .retry(let guided): softImpact.impactOccurred(intensity: guided ? 0.32 : 0.65)
        case .wrong: notificationFeedback.notificationOccurred(.error)
        case .success: celebrate()
        case .heartLoss: heavyImpact.impactOccurred()
        }
    }

    /// One rising pair aligned with the two strikes of the reward sound.
    /// An ordinary correct answer has just one impact, never a system success
    /// pattern followed by this pair.
    private func celebrate(_ milestone: AnswerMilestone? = nil) {
        switch milestone {
        case .triple:
            lightImpact.impactOccurred(intensity: 0.68)
            accent(mediumImpact, intensity: 0.78)
        case .five:
            mediumImpact.impactOccurred(intensity: 0.58)
            accent(mediumImpact, intensity: 0.95)
        case .big:
            mediumImpact.impactOccurred(intensity: 0.72)
            accent(heavyImpact, intensity: 0.95)
        case nil:
            mediumImpact.impactOccurred(intensity: 0.72)
            accent(mediumImpact, intensity: 0.95)
        }
    }

    private func accent(_ second: UIImpactFeedbackGenerator, intensity: CGFloat) {
        // Set the deadline at the first impact, before any synchronous save.
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(SFXEngine.rewardAccentMilliseconds))
        second.prepare()
        celebration = Task { [weak self] in
            do { try await Task.sleep(until: deadline, tolerance: .milliseconds(2), clock: .continuous) }
            catch { return }
            guard let self, !Task.isCancelled, isEnabled, UIApplication.shared.applicationState == .active,
                  Cadence.accentIsTimely(deadline: deadline, now: .now) else { return }
            second.impactOccurred(intensity: intensity)
        }
    }

    private var isEnabled: Bool {
        // Gate on the dedicated haptics toggle — muting *audio* should not
        // silently kill *haptics* (they're independent channels).
        SettingsStore.shared.hapticEnabled
    }
}
