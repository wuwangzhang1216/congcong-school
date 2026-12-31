import SwiftUI

struct CloudSyncRow: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject private var service = CloudSyncService.shared
    @State private var conflict: CloudSyncService.Conflict?
    @State private var confirmAccount = false
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { title; Spacer(minLength: 0); action }
                VStack(alignment: .leading, spacing: 2) { title; action }
            }
            Text(message)
                .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("cloud-sync-status")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .confirmationDialog("两份学习记录不同", isPresented: Binding(
            get: { conflict != nil }, set: { if !$0 { conflict = nil } }
        ), titleVisibility: .visible, presenting: conflict) { snapshot in
            Button("用本机记录覆盖 iCloud 备份", role: .destructive) {
                StudyActionFeedback.perform { service.sync(progressStore, manual: true, replacing: snapshot) }
            }
            Button("取消", role: .cancel) {}
        } message: { snapshot in
            Text("本机完成 \(snapshot.localLessons) 节课，\(snapshot.localXP) XP。iCloud 备份有 \(snapshot.remoteLessons) 节课，\(snapshot.remoteXP) XP。覆盖后无法撤销。如要保留云端记录，请取消，先导出本机存档，再选“从 iCloud 恢复存档”。")
        }
        .parentalApproval(isPresented: $confirmAccount, reason: "iCloud 账号已切换。请家长确认是否要将本机的学习记录备份到当前账号。") {
            service.resumeAfterAccountChange(progressStore)
        }
    }

    private var title: some View {
        Text("iCloud 学习备份")
            .duoFont(.body, weight: .semibold)
            .foregroundStyle(DuoColors.ink)
            .fixedSize(horizontal: true, vertical: true)
    }

    private var action: some View {
        Button {
            switch service.status {
            case .accountChanged: confirmAccount = true
            case .conflict(let diff): conflict = diff
            default:
                working = true
                Task { @MainActor in
                    await Task.yield()
                    service.sync(progressStore, manual: true)
                    working = false
                }
            }
        } label: {
            Text(working ? "检查中…" : actionTitle)
                .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.linkInk)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .disabled(working)
        .accessibilityIdentifier("cloud-sync")
    }

    private var actionTitle: String {
        switch service.status {
        case .accountChanged: "确认账号"
        case .conflict: "查看差异"
        case .failed, .unavailable, .unreadable, .quota: "重试"
        case .noProgress, .checkedEmpty, .checkingCloud, .restoreAvailable, .isolated: "检查备份"
        default: "立即同步"
        }
    }

    private var message: String {
        switch service.status {
        case .idle: "有新的学习进度时自动备份。"
        case .noProgress: "学习后自动备份。"
        case .checkedEmpty: "暂未读到学习记录，学完后会自动备份。"
        case .checkingCloud: "正在等待 iCloud 更新，暂不覆盖已有备份。"
        case .restoreAvailable: "发现 iCloud 备份。可在下方确认恢复。"
        case .queued(let date): "\(time(date)) 已交给系统同步。其他设备可能稍后收到。"
        case .same(let date):
            if let date { "本机进度与 \(time(date)) 的备份一致。" }
            else { "本机进度与已读取的备份一致。" }
        case .conflict: "本机与已读取的备份不同，已暂停自动写入。"
        case .accountChanged: "iCloud 账号已切换。确认后才会继续备份。"
        case .quota: "备份空间不足。请先导出存档，保留本机进度。"
        case .unreadable: "无法读取该版本的备份，已保留原文件。"
        case .unavailable: "暂时无法连接 iCloud。请检查账号与网络后重试。"
        case .failed: "同步未完成。进度仍在本机，请重试。"
        case .isolated: "临时学习记录只保存在本次体验中。"
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
    }
}
