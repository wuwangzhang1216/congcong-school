import SwiftUI

/// Mistake bank hub — a hero card that launches review, plus the due list.
struct ReviewView: View {
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]
    var onContinueLearning: (() -> Void)? = nil
    @State private var selectedBucket: ReviewBucket = .today
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum ReviewBucket: String, CaseIterable {
        case today = "今天", tomorrow = "明天", later = "之后", mastered = "已掌握"
    }

    private func entries(in bucket: ReviewBucket) -> [MistakeEntry] {
        let bank = progressStore.progress.mistakesBank
        let today = SRS.todayString()
        let tomorrow = SRS.dateString(daysFromNow: 1)
        switch bucket {
        case .today: return progressStore.dueMistakes
        case .tomorrow: return bank.filter { !SRS.isGraduated($0) && $0.nextReviewDate == tomorrow }
        case .later: return bank.filter { !SRS.isGraduated($0) && ($0.nextReviewDate ?? today) > tomorrow }
        case .mastered: return bank.filter { SRS.isGraduated($0) }
        }
    }

    var body: some View {
        let due = ReviewContentResolver.currentEntries(progressStore.dueMistakes, preserveUnavailable: true)
        let all = progressStore.progress.mistakesBank
        let visible = entries(in: selectedBucket)

        Group {
            if all.isEmpty {
                LearningCelebrationBody {
                    VStack(spacing: 20) {
                        ZStack {
                            Circle().fill(DuoColors.primary.opacity(0.1)).frame(width: 162, height: 162)
                            MascotView(mood: .wave, size: 150, allowsTap: true)
                            StudyIcon(.book, size: 58).rotationEffect(.degrees(12)).offset(x: 61, y: 55)
                            StudyIcon(.star, size: 30).rotationEffect(.degrees(-10)).offset(x: -80, y: -40)
                            StudyIcon(.star, size: 22).rotationEffect(.degrees(12)).offset(x: 74, y: -58)
                        }
                        .padding(.bottom, 12)
                        Text("还没有错题").duoFont(.title, weight: .heavy)
                            .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                        Text("答错的题会自动收进这里。\n下次复习时，聪聪陪你一起想。")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .lineSpacing(5).multilineTextAlignment(.center)
                        continueLearning.frame(maxWidth: 400).padding(.top, 12)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        hero(due: due.count)
                        bucketsBar
                        LearningSectionTitle(title: "\(selectedBucket.rawValue) · \(visible.count) 道题")
                        if visible.isEmpty {
                            Text("这里暂时没有题目")
                                .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(visible, id: \.self) { entry in
                                    ReviewQuestionRow(entry: entry)
                                }
                            }
                        }
                    }
                    .learningContent()
                }
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .navigationTitle("错题本")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var continueLearning: some View {
        if let bookId = progressStore.activeBookId {
            Button("继续学习") {
                if let onContinueLearning { onContinueLearning() }
                else { path.append(.bookDetail(bookId: bookId)) }
            }
            .buttonStyle(ChunkyButtonStyle(.primary))
            .accessibilityIdentifier("review-continue-learning")
        }
    }

    private func hero(due: Int) -> some View {
        let idle = due == 0
        let title = idle ? "今天的复习完成啦！" : "今天复习 \(due) 道题"
        let detail = idle
            ? "答对的题会隔几天再出现，熟练后就收进「已掌握」。"
            : "复习不扣红心，每答对一题得 5 XP。"
        return VStack(spacing: 18) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    MascotView(mood: idle ? .proud : .think, size: 88)
                        .background((idle ? DuoColors.primary : DuoColors.fox).opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).duoFont(.heading, weight: .heavy)
                        .accessibilityAddTraits(.isHeader)
                        .foregroundStyle(DuoColors.ink)
                    Text(detail).duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    if due >= Economy.reviewHeartMinCorrect && progressStore.canClaimReviewHeart() {
                        Label { Text("本轮答对 \(Economy.reviewHeartMinCorrect) 题可补 1 颗心") } icon: { StudyIcon(.heart, size: 20) }
                            .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.errorInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if due > 0 {
                Button("开始复习") { path.append(.reviewRunner) }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityIdentifier("review-start")
            } else {
                continueLearning
            }
        }
        .padding(.bottom, 12)
    }

    /// SRS 四桶概览：今天 / 明天 / 之后 / 已掌握（对照 web ReviewClient）。
    /// 已毕业的条目只进「已掌握」，其余按 nextReviewDate 分桶。
    ///
    /// ⚠️ 毕业判定必须走 `SRS.isGraduated`（派生语义），不能手抄
    /// `graduated != true`：老档 / 从 web 导入的条目常常只有 box + correctCount，
    /// 手抄判定会把它们算进「今天要复习」，而 hero 用的 `dueMistakes` 又不算 ——
    /// 同一屏给出两个互相打架的数字（core-2）。
    private var bucketsBar: some View {
        let bank = progressStore.progress.mistakesBank
        let active = bank.filter { !SRS.isGraduated($0) }
        let today = SRS.todayString()
        let tomorrow = SRS.dateString(daysFromNow: 1)
        let todayCount = active.filter { ($0.nextReviewDate ?? today) <= today }.count
        let tomorrowCount = active.filter { $0.nextReviewDate == tomorrow }.count
        let laterCount = active.filter { ($0.nextReviewDate ?? "") > tomorrow }.count
        let graduatedCount = bank.count - active.count

        let columns = Array(repeating: GridItem(.flexible(), spacing: 8),
                            count: typeSize.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 8) {
            srsBucket(label: "今天", count: todayCount, tint: DuoColors.danger)
            srsBucket(label: "明天", count: tomorrowCount, tint: DuoColors.fox)
            srsBucket(label: "之后", count: laterCount, tint: DuoColors.secondary)
            srsBucket(label: "已掌握", count: graduatedCount, tint: DuoColors.primary)
        }
    }

    private func srsBucket(label: String, count: Int, tint: Color) -> some View {
        let active = selectedBucket.rawValue == label
        return Button {
            HapticEngine.shared.tap()
            selectedBucket = ReviewBucket(rawValue: label) ?? .today
        } label: {
            VStack(spacing: 3) {
                Text("\(count)").duoNumeral(.heading).foregroundStyle(DuoColors.ink)
                Text(label).duoFont(.caption, weight: .semibold).foregroundStyle(DuoColors.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .fill(active ? tint.opacity(0.08) : .clear)
                    .strokeBorder(active ? tint : DuoColors.border, lineWidth: 2)
            }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: active ? tint : DuoColors.border, isCapsule: false))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(count) 道题")
        .accessibilityIdentifier("review-bucket-\(label)")
        .accessibilityAddTraits(selectedBucket.rawValue == label ? [.isSelected] : [])
    }

}

/// An explanation can be revisited without changing the scheduled review.
private struct ReviewQuestionRow: View {
    let entry: MistakeEntry
    @State private var expanded = false

    var body: some View {
        let question = entry.question
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                Divider()
                Text("正确答案　\(MathText.render(question.feedbackAnswer))")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.successInk)
                if !question.explanation.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Text(MathText.render(question.explanation))
                            .duoFont(.body).foregroundStyle(DuoColors.ink)
                            .lineSpacing(4)
                        TTSButton(path: question.audio?.explanation, size: 16)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.lessonTitle ?? question.instruction)
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                Text(MathText.render(question.question))
                    .duoFont(.body, weight: .semibold)
                    .foregroundStyle(DuoColors.ink).lineLimit(expanded ? nil : 2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .tint(DuoColors.linkInk)
        .learningCard()
        .onDisappear {
            if expanded { AudioPlayer.shared.stop() }
        }
    }
}
