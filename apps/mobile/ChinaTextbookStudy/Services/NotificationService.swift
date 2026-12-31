import Foundation
import UserNotifications
import Combine

/// Parent-approved local reminders. No remote token or background polling.
@MainActor
final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private static let previousID = "cstf.streak.reminder"
    private static let identifiers = (0..<7).map { "cstf.streak.reminder.\($0)" }
    private static var allIdentifiers: [String] { identifiers + [previousID] }
    private var center: UNUserNotificationCenter { .current() }
    private var revision = 0
    @Published var openLearningRequested = false
    @Published var openUpdateRequested = false
    @Published private(set) var status = ReminderStatus.unknown
    @Published private(set) var nextReminder: Date?
    @Published private(set) var schedulingFailed = false

    enum ReminderStatus {
        case unknown, notAsked, blocked, quiet, allowed

        var authorized: Bool { self == .quiet || self == .allowed }

        init(authorization: UNAuthorizationStatus, alerts: UNNotificationSetting) {
            switch authorization {
            case .authorized, .ephemeral: self = alerts == .enabled ? .allowed : .quiet
            case .provisional: self = .quiet
            case .notDetermined: self = .notAsked
            case .denied: self = .blocked
            @unknown default: self = .unknown
            }
        }
    }

    private override init() { super.init() }

    func installDelegate() {
        guard !isolatedTest else { return }
        center.delegate = self
    }

    static func opensLearning(identifier: String, action: String) -> Bool {
        action == UNNotificationDefaultActionIdentifier && allIdentifiers.contains(identifier)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        await MainActor.run {
            if Self.opensLearning(identifier: id, action: action) {
                openLearningRequested = true
            } else if id == "cstf.update.available", action == UNNotificationDefaultActionIdentifier {
                openUpdateRequested = true
            }
        }
    }

    /// Reading the current authorization state never raises a permission sheet.
    func refreshAuthorization() async {
        let settings = await center.notificationSettings()
        status = ReminderStatus(authorization: settings.authorizationStatus, alerts: settings.alertSetting)
    }

    func isAuthorized() async -> Bool {
        await refreshAuthorization()
        return status.authorized
    }

    func requestAuthorization() async -> Bool {
        guard !isolatedTest else { return false }
        do {
            let accepted = try await center.requestAuthorization(options: [.alert, .sound])
            await refreshAuthorization()
            return accepted && status.authorized
        } catch {
            await refreshAuthorization()
            return false
        }
    }

    struct Slot {
        let id: String
        let date: Date
        let title: String
        let body: String
    }

    /// Calculate each local date independently. If a time is skipped on the day
    /// clocks change, use the next valid time that day without shifting the week.
    static func fireDates(studiedToday: Bool, now: Date, hour: Int, minute: Int,
                          calendar: Calendar = .current) -> [Date] {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return [] }
        let today = calendar.startOfDay(for: now)
        var result = [Date]()
        for offset in (studiedToday ? 1 : 0)...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  calendar.isDate(day, inSameDayAs: fire), fire > now.addingTimeInterval(60) else { continue }
            result.append(fire)
            if result.count == identifiers.count { break }
        }
        return result
    }

    /// Evaluate each reminder against its *delivery day*. A live streak at
    /// scheduling time can have expired before the first available evening.
    static func plan(snapshot: StreakSnapshot, dueMistakes: Int, now: Date, hour: Int, minute: Int) -> [Slot] {
        let dates = fireDates(studiedToday: snapshot.studiedToday, now: now, hour: hour, minute: minute)
        return dates.enumerated().map { index, date in
            let moment = PandaWidgetMoment(snapshot: snapshot, date: date)
            let streak = moment.state.streak
            let copy: (String, String)
            switch index {
            case 0 where streak > 0:
                copy = (moment.greeting.message, "已经连胜 \(streak) 天，学一节就能继续。")
            case 0:
                copy = ("今天学一点吧", "还有几分钟吗？一起来做一道题。")
            case 1 where dueMistakes > 0:
                copy = ("一起复习吧", "错题本里有 \(dueMistakes) 道题可以练习。")
            case 1:
                copy = ("温故而知新", "复习一节小课，让学过的知识记得更牢。")
            case 2:
                copy = ("聪聪想你了", "一起读一篇小故事吧。")
            case 3:
                copy = ("今天想学什么？", "打开学习路线，选一节喜欢的课吧。")
            case 4:
                copy = ("小步也是前进", "几分钟也可以学到新知识。")
            case 5:
                copy = ("明天是最后一条提醒", "如果你想继续，随时可以回来一起学。")
            default:
                copy = ("聪聪先不打扰啦", "提醒会暂停，下次打开聪聪学堂再见。")
            }
            return Slot(id: identifiers[index], date: date, title: copy.0, body: copy.1)
        }
    }

    private var isolatedTest: Bool {
        StudyAutomation.active
    }

    func rescheduleStreakReminder(streak: Int, studiedToday: Bool, now: Date = Date()) {
        guard !isolatedTest else { return }
        guard SettingsStore.shared.streakReminderEnabled else { cancel(); return }
        revision &+= 1
        let ticket = revision
        let store = ProgressStore.shared
        guard store.pendingCloudRestore == nil else { cancel(); return }
        var snapshot = PersistenceService.widgetSnapshot(from: store.progress, now: now)
        snapshot.studiedToday = studiedToday
        snapshot.streak = streak
        let pending = Self.plan(snapshot: snapshot, dueMistakes: store.dueMistakes.count, now: now,
                                hour: SettingsStore.shared.reminderHour, minute: SettingsStore.shared.reminderMinute)
        if studiedToday { center.removeDeliveredNotifications(withIdentifiers: Self.allIdentifiers) }
        Task {
            await refreshAuthorization()
            guard ticket == revision, SettingsStore.shared.streakReminderEnabled else { return }
            guard status.authorized else { cancel(); return }
            submit(pending, ticket: ticket)
        }
    }

    private func submit(_ pending: [Slot], ticket: Int) {
        // Submit one ordered batch with no actor suspension between its
        // removal and additions. A later time change supersedes this batch.
        center.removePendingNotificationRequests(withIdentifiers: Self.allIdentifiers)
        schedulingFailed = false
        nextReminder = pending.first?.date
        for item in pending {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.threadIdentifier = "cstf.study"
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)) { [weak self] error in
                guard error != nil else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.revision == ticket else { return }
                    self.schedulingFailed = true
                    if self.nextReminder == item.date { self.nextReminder = nil }
                }
            }
        }
    }

    func cancel() {
        guard !isolatedTest else { return }
        revision &+= 1
        nextReminder = nil
        schedulingFailed = false
        center.removePendingNotificationRequests(withIdentifiers: Self.allIdentifiers)
        center.removeDeliveredNotifications(withIdentifiers: Self.allIdentifiers)
    }
}
