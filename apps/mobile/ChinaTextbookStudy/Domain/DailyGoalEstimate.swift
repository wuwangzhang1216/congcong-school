import Foundation

/// An estimate for regular lessons. Bonuses (e.g. a perfect lesson) and review
/// XP may reach the target earlier. Always round a partial question up.
struct DailyGoalEstimate {
    let goal: Int

    static func xpPerAnswer(weekend: Bool) -> Int {
        Economy.xpPerCorrect * (weekend ? Economy.weekendXpMultiplier : 1)
    }

    func questions(weekend: Bool) -> Int {
        let xp = Self.xpPerAnswer(weekend: weekend)
        return (max(0, goal) + xp - 1) / xp
    }

    func summary(weekend: Bool) -> String {
        let regular = questions(weekend: false)
        let double = questions(weekend: true)
        return weekend
            ? "今天约答对 \(double) 题 · 平日 \(regular) 题"
            : "平日约答对 \(regular) 题 · 周末 \(double) 题"
    }
}
