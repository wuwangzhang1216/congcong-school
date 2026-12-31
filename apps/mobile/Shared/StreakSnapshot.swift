import Foundation

/// App Group JSON contract. Keep additions optional for existing installations.
struct StreakSnapshot: Codable, Equatable {
    static let appGroupId = "group.com.wuwangzhang1216.congcongschool"
    static let filename = "widget-snapshot.json"

    var schema: Int
    /// Raw stored streak (chain length as of `lastActiveDate`).
    var streak: Int
    /// `displayStreak` semantics at save time: the streak studying today
    /// could still continue (shield coverage included), else 0.
    var effectiveStreak: Int
    var streakFreezes: Int
    var studiedToday: Bool
    var lastActiveDate: String   // yyyy-MM-dd, "" = never studied
    var hearts: Int
    var dailyGoal: Int
    var todayXp: Int             // already zeroed when lastXpDate != savedAtDay
    var lastXpDate: String       // yyyy-MM-dd, "" = never earned XP
    var savedAtDay: String       // yyyy-MM-dd the snapshot was computed for
    var pandaActivity: PandaActivity?
}

struct StreakDisplay {
    let streak: Int
    let studiedToday: Bool
    let greeting: PandaGreeting
    let todayXp: Int
    let dailyGoal: Int

    init(snapshot: StreakSnapshot?, date: Date) {
        let today = PandaActivity.dayString(date)
        let last = snapshot?.lastActiveDate ?? ""
        let gap = PandaActivity.gap(from: last, to: date)
        let canContinue = gap.map { $0 >= 0 && $0 - 1 <= (snapshot?.streakFreezes ?? 0) } ?? false
        streak = canContinue ? (snapshot?.streak ?? 0) : 0
        studiedToday = last == today
        todayXp = snapshot?.lastXpDate == today ? (snapshot?.todayXp ?? 0) : 0
        dailyGoal = max(1, snapshot?.dailyGoal ?? 50)
        let activity = snapshot?.pandaActivity ?? PandaActivity(day: last)
        greeting = activity.greeting(streak: streak, at: date)
    }

    /// Precompute through the sleeping state even if the app stays closed.
    static func timelineDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: now)
        return [now] + (1...8).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}
