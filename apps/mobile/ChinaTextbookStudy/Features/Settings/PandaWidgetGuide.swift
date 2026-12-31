import SwiftUI
import WidgetKit

private func configuredPandaWidgets() async -> Int? {
    let result: Result<[WidgetInfo], Error> = await withCheckedContinuation { continuation in
        WidgetCenter.shared.getCurrentConfigurations { continuation.resume(returning: $0) }
    }
    guard case let .success(all) = result else { return nil }
    return all.filter { $0.kind == PandaWidgetMoment.progressKind || $0.kind == PandaWidgetMoment.portraitKind }.count
}

struct PandaWidgetSetting: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.scenePhase) private var phase
    @State private var count: Int?
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.grid.2x2.fill")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(width: 46, height: 46)
                    .background(DuoColors.selectedFill, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                Text("小组件").duoFont(.body, weight: .bold).foregroundStyle(DuoColors.ink)
                Spacer(minLength: 0)
                Text((count ?? 0) > 0 ? "已添加" : "添加指南")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                Image(systemName: "chevron.right").foregroundStyle(DuoColors.inkMuted)
            }.contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .learningCard()
        .accessibilityIdentifier("settings-panda-widget")
        .task(id: phase) {
            if phase == .active { count = await configuredPandaWidgets() }
        }
        .sheet(isPresented: $presented) { PandaWidgetGuide(progressStore: progressStore) }
    }
}

struct PandaWidgetGuide: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var count: Int?
    @State private var style = PandaWidgetFace.Style.portrait

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("小组件样式", selection: $style.withStudyFeedback) {
                        Text("大头照").tag(PandaWidgetFace.Style.portrait)
                        Text("小号").tag(PandaWidgetFace.Style.small)
                        Text("中号").tag(PandaWidgetFace.Style.medium)
                        Text("大号").tag(PandaWidgetFace.Style.large)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("widget-preview-style")

                    TimelineView(.everyMinute) { clock in
                        let snapshot = PersistenceService.widgetSnapshot(from: progressStore.progress, now: clock.date)
                        let moment = PandaWidgetMoment(snapshot: snapshot, date: clock.date)
                        PandaWidgetFace(moment: moment, style: style)
                            .frame(width: style == .portrait || style == .small ? 162 : nil,
                                   height: style == .large ? 320 : 162)
                            .frame(maxWidth: style == .portrait || style == .small ? 162 : 338)
                            .background(Color(uiColor: .systemBackground))
                            .clipShape(.rect(cornerRadius: 26, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 26, style: .continuous)
                                    .strokeBorder(DuoColors.border, lineWidth: 1)
                            }
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("widget-preview")

                    VStack(alignment: .leading, spacing: 8) {
                        Text(style == .portrait ? "聪聪大头照" : "聪聪的心情")
                            .duoFont(.heading, weight: .heavy).foregroundStyle(DuoColors.ink)
                        Text(style == .portrait
                             ? "左上角火焰旁是连胜天数。今天学过后，右上角会亮起绿勾。背景随学习状态变色，轻点就能继续学习。"
                             : "不用打开 App，聪聪也会在桌面换表情。今天学过了，聪聪就不再催你。轻点小组件就能继续学习。")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                        if let count, count > 0 {
                            Label("已添加 \(count) 个小组件", systemImage: "checkmark.circle.fill")
                                .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.linkInk)
                                .accessibilityIdentifier("widget-configured-count")
                        }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Text("添加到主屏幕").duoFont(.subhead, weight: .heavy)
                        step(1, "长按主屏幕空白处，轻点左上角「编辑」，再点「添加小组件」。")
                        step(2, "搜索并轻点「聪聪学堂」。")
                        step(3, style == .portrait
                             ? "向左轻扫到第 4 页「聪聪大头照」，轻点「添加小组件」。"
                             : "在「聪聪的心情」中左右轻扫选择尺寸，再轻点「添加小组件」。")
                        step(4, "拖到合适的位置，轻点「完成」或对勾。")
                    }
                    .foregroundStyle(DuoColors.ink)
                    .learningCard()
                    Text("锁定屏幕也能添加「聪聪的心情」。长按锁定屏幕，打开「自定」，轻点时间上方或下方的小组件区域。")
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(DuoColors.bg.ignoresSafeArea())
            .navigationTitle("小组件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { StudyActionFeedback.perform { dismiss() } } }
            }
            .task(id: phase) {
                if phase == .active { count = await configuredPandaWidgets() }
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text("\(number)").duoFont(.body, weight: .heavy)
                .foregroundStyle(DuoColors.linkInk).frame(minWidth: 26, minHeight: 26)
                .background(DuoColors.selectedFill, in: Circle())
            Text(text).duoFont(.body)
        }
    }
}
