import SwiftUI

/// An opted-in reminder and an OS authorization are independent. Rechecking
/// after returning from Settings must never ask for permission a second time.
struct ReminderStatusView: View {
    let deniedHint: Bool
    @ObservedObject private var service = NotificationService.shared
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var confirmSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if settings.streakReminderEnabled || deniedHint {
                Text(message)
                    .duoFont(.body)
                    .foregroundStyle(blocked || service.schedulingFailed ? DuoColors.errorInk : DuoColors.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reminder-status")
                if blocked || service.status == .quiet {
                    Button("打开系统通知设置") { confirmSettings = true }
                        .buttonStyle(StudyPressStyle())
                        .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.linkInk)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("reminder-system-settings")
                }
            }
        }
        .padding(.bottom, settings.streakReminderEnabled || deniedHint ? 8 : 0)
        .task(id: phase) {
            if phase == .active { await service.refreshAuthorization() }
        }
        .parentalApproval(isPresented: $confirmSettings, reason: "请家长确认后前往系统设置，检查学习提醒权限。") {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
    }

    private var blocked: Bool { service.status == .blocked || service.status == .notAsked }

    private var message: String {
        if blocked { return "系统没有允许通知，暂时无法发送提醒。" }
        if !settings.streakReminderEnabled {
            return service.status.authorized ? "已允许通知，可重新开启连胜提醒。" : "暂时无法开启通知，请稍后重试。"
        }
        if service.schedulingFailed { return "部分提醒未能保存，请重新选择提醒时间。" }
        if service.status == .quiet { return "系统提示横幅未开启。今天学过就不再提醒。" }
        if let fire = service.nextReminder, fire > Date() {
            let day = Calendar.current.isDateInToday(fire) ? "今天" : Calendar.current.isDateInTomorrow(fire) ? "明天" : ""
            let clock = fire.formatted(date: .omitted, time: .shortened)
            return "下次提醒在\(day) \(clock)，学过就不再提醒。"
        }
        return "每天最多一次。当天已学习就不再提醒。"
    }
}
