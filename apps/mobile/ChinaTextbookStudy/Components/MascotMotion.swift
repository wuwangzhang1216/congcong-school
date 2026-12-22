import SwiftUI

/// Progress is local to one performance. A new question cancels the old performance.
enum MascotAction: CaseIterable {
    case idle, blink, wink, glance, wave, correct, wrong, levelup

    var seconds: Double {
        switch self {
        case .idle: 4
        case .blink: 0.26
        case .wink: 0.48
        case .glance: 1.45
        case .wave: 1.32
        case .correct: 1.07
        case .wrong: 1.42
        case .levelup: 1.72
        }
    }

    init(_ reaction: MascotReaction) {
        switch reaction {
        case .correct: self = .correct
        case .wrong: self = .wrong
        case .levelup: self = .levelup
        }
    }
}

struct MascotMotionSample {
    var action: MascotAction
    var progress: Double

    private var t: Double { min(1, max(0, progress)) }

    /// Fast anticipation, ballistic flight and a small settling hop.
    private func jump(_ start: Double, _ end: Double) -> Double {
        let x = (t - start) / (end - start)
        return max(0, 4 * x * (1 - x))
    }

    var lift: Double {
        switch action {
        case .idle: 0.015 * sin(2 * .pi * t)
        case .correct: -0.025 * jump(0, 0.12) + 0.105 * jump(0.12, 0.63) + 0.026 * jump(0.63, 0.85)
        case .levelup: -0.028 * jump(0, 0.10) + 0.14 * jump(0.10, 0.54) + 0.065 * jump(0.54, 0.80)
        case .wrong: -0.038 * jump(0, 0.55) + 0.009 * jump(0.55, 0.83)
        case .wave: 0.018 * jump(0, 1)
        case .blink, .wink, .glance: 0
        }
    }

    var tilt: Double {
        switch action {
        case .wave: -2.8 * jump(0, 1)
        case .wrong: -6 * jump(0, 0.4) + 4 * jump(0.40, 0.76)
        case .correct: -6 * jump(0.12, 0.63) + 3 * jump(0.63, 0.85)
        case .levelup: 9 * jump(0.10, 0.54) - 6 * jump(0.54, 0.80)
        case .glance: 2.6 * gaze
        case .wink: -5 * jump(0, 1)
        case .idle, .blink: 0
        }
    }

    var gaze: Double {
        guard action == .glance else { return 0 }
        let x = min(1, min(t / 0.21, (1 - t) / 0.27))
        return x * x * (3 - 2 * x)
    }

    var eyelid: Double {
        guard action == .blink || action == .wink else { return 0 }
        let x = min(1, min(t / 0.33, (1 - t) / 0.46))
        return x * x * (3 - 2 * x)
    }

    var armAngle: Double {
        guard action == .wave else { return 0 }
        // Three beats, eased into and out of the shoulder joint.
        let envelope = min(1, 5 * min(t, 1 - t))
        return -(16 - 13 * cos(6 * .pi * t)) * envelope
    }

    func pose(for resting: MascotPose) -> MascotPose {
        switch action {
        case .correct, .levelup: .cheer
        case .wrong: .oops
        case .wave: .wave
        case .idle, .blink, .wink, .glance: resting
        }
    }
}
