import SwiftUI

/// Standalone task tab. One snapshot keeps the progress bars, claims and
/// congratulatory message on the same set of daily objectives.
struct DailyQuestsCard: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 20

    private var purple: Color {
        contrast == .increased ? Color(hex: 0x694399) : Color(hex: 0x9069CD)
    }

    var body: some View {
        let tasks = progressStore.questsSnapshot()
        ScrollView {
            VStack(spacing: 0) {
                header(tasks)
                VStack(spacing: 0) {
                    let heading = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(spacing: 12))
                    heading {
                        Text("每日任务")
                            .accessibilityAddTraits(.isHeader)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        balance
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .duoFont(.body, weight: .heavy)
                    .foregroundStyle(DuoColors.inkMuted)
                    .padding(.top, 22)

                    ForEach(tasks) { task in
                        questRow(task)
                        if task.id != tasks.last?.id {
                            Rectangle().fill(DuoColors.border.opacity(0.5)).frame(height: 2)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: LearningLayout.contentWidth)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(DuoColors.bg, ignoresSafeAreaEdges: [])
        .background(purple, ignoresSafeAreaEdges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(_ tasks: [ProgressStore.QuestSnapshot]) -> some View {
        let ready = tasks.filter { $0.isComplete && !$0.claimed }.count
        let collected = tasks.allSatisfy(\.claimed)
        let message = collected ? "今天的奖励都领到啦！" :
            ready > 0 ? "有 \(ready) 份奖励等你领！" : "完成任务，赢取宝石！"
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Text("任务")
                    .font(.system(size: titleSize, weight: .heavy, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .duoFont(.subhead, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)

            if !typeSize.isAccessibilitySize {
                MascotView(mood: ready > 0 || collected ? .cheer : .wave, size: 96)
                    .background(alignment: .bottom) {
                        Ellipse().fill(.black.opacity(0.15)).frame(width: 68, height: 19)
                    }
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: LearningLayout.contentWidth)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(purple)
    }

    private var balance: some View {
        HStack(spacing: 5) {
            StudyIcon(.gem, size: 24)
            Text("\(progressStore.gems)").duoNumeral(.subhead)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : Motion.reveal, value: progressStore.gems)
        }
        .foregroundStyle(DuoColors.linkInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("现有 \(progressStore.gems) 颗宝石")
        .accessibilityIdentifier("quest-balance")
    }

    private func questRow(_ task: ProgressStore.QuestSnapshot) -> some View {
        let quest = task.quest
        let current = min(task.progress, quest.target)
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 20))

        return VStack(spacing: 16) {
            row {
                VStack(alignment: .leading, spacing: 12) {
                    Text(quest.title)
                        .duoFont(.subhead, weight: .bold)
                        .foregroundStyle(DuoColors.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("\(current) / \(quest.target)")
                        .duoNumeral(.body)
                        .foregroundStyle(task.isComplete ? Color(hex: 0x714200) : DuoColors.ink)
                        .frame(maxWidth: .infinity, minHeight: barHeight)
                        .background {
                            StyledProgressBar(
                                progress: Double(current) / Double(max(1, quest.target)),
                                height: barHeight, fillColor: Color(hex: 0xFFC700)
                            )
                        }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(quest.title)
                .accessibilityValue(task.isComplete ? "进度 \(current) / \(quest.target)"
                                    : "进度 \(current) / \(quest.target)，完成后可领 \(quest.reward) 颗宝石")

                QuestChest(collected: task.claimed)
            }
            if task.claimed {
                Label("已领取 \(quest.reward) 颗宝石", systemImage: "checkmark.circle.fill")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.successInk)
                    .frame(minHeight: 48)
            } else if task.isComplete {
                Button("领取 \(quest.reward) 颗宝石") {
                    guard progressStore.claimQuest(quest) else { return }
                    HapticEngine.shared.success()
                    SFXEngine.shared.play(.unlock)
                    AccessibilityNotification.Announcement("已领取 \(quest.reward) 颗宝石，现有 \(progressStore.gems) 颗").post()
                }
                .buttonStyle(ChunkyButtonStyle(.ghost))
                .accessibilityIdentifier("quest-claim-\(quest.id)")
            }
        }
        .padding(.vertical, 24)
        .animation(reduceMotion ? nil : Motion.reveal, value: task.claimed)
    }
}

/// Closed violet reward chest, then an open blue chest once the gems are collected.
private struct QuestChest: View {
    let collected: Bool

    var body: some View {
        Canvas { context, _ in
            func panel(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: UInt32) {
                let box = CGRect(x: x, y: y, width: w, height: h)
                context.fill(Path(roundedRect: box, cornerRadius: r), with: .color(Color(hex: color)))
            }
            let face: UInt32 = collected ? 0x1CB0F6 : 0xCE82FF
            let shade: UInt32 = collected ? 0x0A7099 : 0x9848D4
            panel(3, 4, 46, 35, 8, face)
            panel(4, 12, 44, 20, 2, shade)
            if !collected { panel(4, 14, 44, 16, 2, face) }
            for x: CGFloat in [2, 40] {
                panel(x, 2, 10, 38, 4, 0xFFC700)
                panel(x, 2, 10, 17, 4, 0xFFE66D)
                panel(x, 8, 10, 4, 0, 0xFFF7AB)
            }
            let hinge: CGFloat = collected ? 12 : 23
            panel(0, hinge - 3, 52, 7, 2, 0xFFC700)
            panel(16, hinge - 6, 20, 13, 6, 0xFFE66D)
            panel(18, hinge - 4, 16, 9, 5, face)
            panel(24, hinge - 2, 4, 4, 2, shade)
            panel(25, hinge, 2, 4, 1, shade)
        }
        .frame(width: 52, height: 40)
        .accessibilityHidden(true)
    }
}
