import UIKit
import BackgroundTasks
import UserNotifications

enum LearningDestination: Equatable {
    case learn, update

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "cstf", parts.host?.lowercased() == "streak",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil else { return nil }
        self = .learn
    }
}

@MainActor
final class LearningAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationService.shared.installDelegate()
        guard !ReleaseRefresh.isIsolated else { return true }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: ReleaseRefresh.identifier, using: .main) { task in
            let work = Task { @MainActor in
                let ok = await ReleaseRefresh.shared.refresh()
                task.setTaskCompleted(success: ok && !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        ReleaseRefresh.shared.plan()
    }
}

/// Only a parent-enabled version notice uses background refresh. WidgetKit
/// timelines and learning reminders keep working if iOS never runs this task.
@MainActor
final class ReleaseRefresh: ObservableObject {
    static let shared = ReleaseRefresh()
    static let identifier = "com.wuwangzhang1216.congcongschool.refresh"
    static let notice = "cstf.update.available"
    private let enabledKey = "appUpdate.notify"
    private let sentKey = "appUpdate.notified"
    @Published private(set) var enabled: Bool
    @Published private(set) var unavailable = false
    private let center = UNUserNotificationCenter.current()
    private let defaults = StudyAutomation.preferences

    static var isIsolated: Bool {
        StudyAutomation.active
    }

    private init() {
        enabled = !Self.isIsolated && StudyAutomation.preferences.bool(forKey: enabledKey)
    }

    func setEnabled(_ value: Bool) {
        guard !Self.isIsolated else { return }
        enabled = value
        defaults.set(value, forKey: enabledKey)
        if value {
            plan()
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
            clearNotice()
            unavailable = false
        }
    }

    func clearNotice() {
        guard !Self.isIsolated else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Self.notice])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notice])
    }

    func plan() {
        guard !Self.isIsolated, enabled else { return }
        guard UIApplication.shared.backgroundRefreshStatus == .available else {
            unavailable = true
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        let previous = AppUpdateStore.shared.lastChecked ?? .distantPast
        request.earliestBeginDate = max(Date().addingTimeInterval(3600), previous.addingTimeInterval(86400))
        do {
            try BGTaskScheduler.shared.submit(request)
            unavailable = false
        } catch {
            unavailable = true
        }
    }

    static func shouldNotify(version: String?, previous: String?, enabled: Bool, active: Bool) -> Bool {
        enabled && !active && version != nil && version != previous
    }

    func refresh() async -> Bool {
        guard !Self.isIsolated, enabled else { return true }
        defer { plan() }
        guard !Task.isCancelled, await NotificationService.shared.isAuthorized() else { return false }
        let store = AppUpdateStore.shared
        await store.check()
        guard !Task.isCancelled, let stamp = store.lastChecked,
              (0..<86400).contains(-stamp.timeIntervalSinceNow) else { return false }
        guard let version = store.bannerVersion,
              Self.shouldNotify(version: version, previous: defaults.string(forKey: sentKey),
                                enabled: enabled, active: UIApplication.shared.applicationState != .background)
        else { return true }
        let message = UNMutableNotificationContent()
        message.title = "聪聪学堂有新版本"
        message.body = "版本 \(version) 已可用，点开查看更新。"
        message.interruptionLevel = .passive
        do {
            try await center.add(UNNotificationRequest(identifier: Self.notice, content: message, trigger: nil))
            if enabled && store.bannerVersion == version {
                defaults.set(version, forKey: sentKey)
            } else { clearNotice() }
            return true
        } catch { return false }
    }
}
