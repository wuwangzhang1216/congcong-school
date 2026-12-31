import SwiftUI

struct AppUpdateBanner: View {
    @ObservedObject private var store = AppUpdateStore.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            if let version = store.bannerVersion {
                HStack {
                    StoreUpdateButton(title: "聪聪学堂 \(version) 可更新")
                    Button { store.skip(version); ReleaseRefresh.shared.clearNotice() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }
                    .buttonStyle(StudyPressStyle())
                    .foregroundStyle(DuoColors.inkMuted)
                    .accessibilityLabel("跳过此版本")
                    .accessibilityIdentifier("skip-app-update")
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 740)
                .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.control))
            }
        }
        .task(id: phase) {
            if phase == .active {
                await store.check()
                if store.status == .current { ReleaseRefresh.shared.clearNotice() }
                ReleaseRefresh.shared.plan()
            }
        }
    }
}

struct AppUpdateRow: View {
    @ObservedObject private var store = AppUpdateStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { Task { await store.check(manual: true) } } label: {
                Label(store.checking ? "正在检查…" : "检查更新", systemImage: "arrow.triangle.2.circlepath")
                    .duoFont(.body).foregroundStyle(DuoColors.linkInk)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
            .disabled(store.checking)
            .accessibilityIdentifier("check-app-update")
            if !store.checking {
                if let date = store.lastChecked, store.status != .failed {
                    Text("上次检查 · \(date.formatted(.relative(presentation: .named)))")
                        .accessibilityIdentifier("app-update-time")
                }
                switch store.status {
                case .available(let version):
                    StoreUpdateButton(title: "前往 App Store 更新至 \(version)")
                case .current:
                    Label("已是最新版本", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(DuoColors.successInk)
                case .requiresSystem(let os): Text("新版本需要 iOS 或 iPadOS \(os) 及以上，可继续使用当前版本。")
                case .failed:
                    Label("暂时无法检查更新，请检查网络后重试。", systemImage: "exclamationmark.circle")
                        .foregroundStyle(DuoColors.errorInk)
                case nil: EmptyView()
                }
            }
        }
        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
    }
}

private struct StoreUpdateButton: View {
    let title: String
    @Environment(\.openURL) private var openURL
    @State private var approval = false
    @State private var failed = false

    var body: some View {
        Button { approval = true } label: {
            Label(title, systemImage: "arrow.up.circle.fill")
                .duoFont(.body).foregroundStyle(DuoColors.linkInk)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityIdentifier("open-app-update")
        .parentalApproval(isPresented: $approval, reason: "请家长确认后前往 App Store 更新聪聪学堂。") {
            openURL(AppRelease.storeURL) { accepted in failed = !accepted }
        }
        .alert("无法打开 App Store", isPresented: $failed) {
            Button("知道了", role: .cancel) {}
        } message: { Text("请在 App Store 中搜索“聪聪学堂”。") }
    }
}

struct ReleaseNotificationSetting: View {
    @ObservedObject private var updates = ReleaseRefresh.shared
    @ObservedObject private var notifications = NotificationService.shared
    @Environment(\.scenePhase) private var phase
    @State private var approval = false
    @State private var denied = false
    @State private var requesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("新版本提醒", isOn: Binding(get: { updates.enabled }, set: { wants in
                if wants { approval = true }
                else { updates.setEnabled(false); denied = false }
            }).withStudyFeedback)
            .duoFont(.body, weight: .semibold).foregroundStyle(DuoColors.ink)
            .tint(DuoColors.actionFace).disabled(requesting)
            .accessibilityIdentifier("notify-app-update")
            if denied || (updates.enabled && !notifications.status.authorized) {
                Text("通知未开启，仍可在应用内检查更新。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            } else if updates.enabled {
                Text(updates.unavailable ? "后台刷新暂不可用，打开应用时仍会检查。" : "系统允许后台刷新时，每个新版本只提醒一次。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            }
        }
        .padding(.vertical, 9)
        .parentalApproval(isPresented: $approval, reason: "请家长确认是否开启新版本通知。应用会向 Apple 查询版本，不发送学习记录。") {
            guard !ReleaseRefresh.isIsolated else { return }
            requesting = true
            Task {
                let granted = await notifications.requestAuthorization()
                denied = !granted
                updates.setEnabled(granted)
                requesting = false
            }
        }
        .task(id: phase) {
            guard phase == .active, !ReleaseRefresh.isIsolated else { return }
            await notifications.refreshAuthorization()
            if notifications.status.authorized { denied = false }
            if updates.enabled { updates.plan() }
        }
    }
}

struct ReleaseNoticeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AppUpdateRow()
                    Text("版本安装由 App Store 管理。可在系统的 App Store 设置中开启自动更新。")
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                }
                .padding(20)
            }
            .background(DuoColors.bg.ignoresSafeArea())
            .navigationTitle("版本更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { StudyActionFeedback.perform { dismiss() } }
                }
            }
            .task { await AppUpdateStore.shared.check() }
        }
    }
}
