import Foundation

/// Pick the line once at grading time so the label, clip and expression agree
/// even when SwiftUI redraws or a saved lesson is reopened.
struct AnswerReaction: Equatable {
    static let ordinaryDelayMS = 235
    static let celebrationDelayMS = 310

    enum SpokenFeedback: String, CaseIterable {
        case every, highlights, off

        var label: String {
            switch self {
            case .every: "每次答对"
            case .highlights: "连击和订正"
            case .off: "关闭"
            }
        }
    }

    enum Praise: String, CaseIterable {
        case right = "zh-1", neat = "zh-2", triple = "zh-3", bravo = "zh-4", five = "zh-5"
        case yes = "zh-6", superJob = "zh-7", strong = "zh-8", exactly = "zh-9"
        case big = "zh-10", terrific = "zh-15", correction = "retry"
        case gotIt = "en-1", nice = "en-2", great = "en-3", perfect = "en-4"
        case unbelievable = "en-5", wellDone = "en-6", amazing = "en-7", excellent = "en-8"
        case incredible = "en-10", fantastic = "en-15", didIt = "en-retry"

        var words: String {
            switch self {
            case .right: "答对了！"
            case .neat: "漂亮！"
            case .triple: "真棒！"
            case .bravo: "好样的！"
            case .five: "做得真好！"
            case .yes: "没错！"
            case .superJob: "好极了！"
            case .strong: "厉害！"
            case .exactly: "就是这样！"
            case .big: "太厉害了！"
            case .terrific: "干得漂亮！"
            case .correction: "这次做对了！"
            case .gotIt: "You got it!"
            case .nice: "Nice!"
            case .great: "Great job!"
            case .perfect: "Perfect!"
            case .unbelievable: "Unbelievable!"
            case .wellDone: "Well done!"
            case .amazing: "Amazing!"
            case .excellent: "Excellent!"
            case .incredible: "Incredible!"
            case .fantastic: "Fantastic!"
            case .didIt: "You did it!"
            }
        }

        var fileURL: URL? {
            Bundle.main.url(forResource: "praise-" + rawValue, withExtension: "m4a")
        }

        static func line(combo: Int, english: Bool, corrected: Bool) -> Praise {
            if corrected { return english ? .didIt : .correction }
            switch AnswerMilestone.at(combo) {
            case .triple: return english ? .great : .triple
            case .five: return english ? .unbelievable : .five
            case .big:
                if combo.isMultiple(of: 10) { return english ? .incredible : .big }
                return english ? .fantastic : .terrific
            case nil:
                let lines: [Praise] = english
                    ? [.gotIt, .nice, .perfect, .wellDone, .amazing, .excellent]
                    : [.right, .neat, .bravo, .yes, .superJob, .strong, .exactly]
                // Skip the reserved milestone slots in the ordinary rotation.
                let ordinary = combo - combo / 5 - (combo > 3 ? 1 : 0)
                return lines[(ordinary - 1) % lines.count]
            }
        }
    }

    private(set) var combo: Int
    private(set) var praise: Praise?
    private(set) var title = ""
    var corrected: Bool { praise == .correction || praise == .didIt }
    var celebrates: Bool {
        praise != nil && (corrected || AnswerMilestone.at(combo) != nil)
    }

    init(combo: Int = 0) {
        self.combo = max(0, combo)
    }

    mutating func grade(_ correct: Bool, english: Bool, corrected: Bool = false) {
        guard correct else {
            combo = 0
            praise = nil
            title = "这次没答对"
            return
        }
        combo += 1
        let reward = Praise.line(combo: combo, english: english, corrected: corrected)
        praise = reward
        title = reward.words
    }

    func speechDelay(for mode: SpokenFeedback) -> Int? {
        guard praise != nil, mode == .every || (mode == .highlights && celebrates) else { return nil }
        return celebrates ? Self.celebrationDelayMS : Self.ordinaryDelayMS
    }

    @MainActor func play(guided: Bool = false) {
        var plannedDelay: Int?
        if let praise, let ms = speechDelay(for: SettingsStore.shared.spokenFeedback),
           AudioPlayer.shared.schedulePraise(praise, after: .milliseconds(ms)) {
            plannedDelay = ms
        }
        HapticEngine.shared.verdict(combo > 0, combo: combo, guided: guided,
                                    corrected: corrected, praiseDelayMS: plannedDelay)
    }
}
