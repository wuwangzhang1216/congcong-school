import SwiftUI

/// Both the end of a round and the notebook use the stored SRS outcome.
/// A graduated entry can still carry a future date, including in imported saves.
struct ReviewSchedule {
    enum Bucket: String, CaseIterable {
        case today = "今天", tomorrow = "明天", later = "之后", mastered = "已掌握"
    }

    private var groups: [Bucket: [MistakeEntry]] = [:]

    init(bank: [MistakeEntry], round: [MistakeEntry]? = nil, now: Date = Date()) {
        // A question ID is only unique inside its lesson. The round holds the
        // pre-review versions so look up their new dates in the live bank.
        let entries: [MistakeEntry]
        if let round {
            let ids = Dictionary(grouping: round, by: \.lessonId).mapValues { Set($0.map(\.question.id)) }
            entries = bank.filter { ids[$0.lessonId]?.contains($0.question.id) == true }
        } else {
            entries = bank
        }

        let due = SRS.dueEntries(entries, now: now)
        groups[.today] = round == nil ? ReviewContentResolver.currentEntries(due, preserveUnavailable: true) : due
        let tomorrow = SRS.dateString(daysFromNow: 1, now: now)
        for entry in SRS.distinctEntries(entries) {
            if SRS.isGraduated(entry) {
                groups[.mastered, default: []].append(entry)
            } else if let date = entry.nextReviewDate, date >= tomorrow {
                groups[date == tomorrow ? .tomorrow : .later, default: []].append(entry)
            }
        }
    }

    subscript(_ bucket: Bucket) -> [MistakeEntry] { groups[bucket] ?? [] }

    /// Keep the validated question content and order from this session.
    /// The live SRS dates exclude solved questions, even across a day change.
    func retryEntries(from missed: [MistakeEntry]) -> [MistakeEntry] {
        var due = Dictionary(grouping: self[.today], by: \.lessonId).mapValues { Set($0.map(\.question.id)) }
        return missed.filter { due[$0.lessonId]?.remove($0.question.id) != nil }
    }

    var defaultBucket: Bucket {
        Bucket.allCases.first { !self[$0].isEmpty } ?? .today
    }

    var nextPractice: String {
        let today = self[.today].count
        let tomorrow = self[.tomorrow].count
        let later = self[.later].count
        var lines: [String] = []
        if today > 0 { lines.append("今天还可以再试 \(today) 题。") }
        if tomorrow > 0 {
            let single = tomorrow == 1 && today + later == 0 && self[.mastered].isEmpty
            lines.append(single ? "这题明天再练。" : "明天再练 \(tomorrow) 题。")
        }
        if later > 0 { lines.append("还有 \(later) 题之后再练。") }
        return lines.joined()
    }

    static var masteryRule: String {
        "复习时连续答对 \(SRS.graduateMinCorrect) 次，就会收进「已掌握」。"
    }
}

/// Mistake bank hub — a hero card that launches review, plus the due list.
struct ReviewView: View {
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]
    var onContinueLearning: (() -> Void)? = nil
    @State private var selectedBucket: ReviewSchedule.Bucket?
    @State private var practice: Question?
    @State private var alternate: Question?
    @State private var alternateIsEnglish = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var activeSelection

    var body: some View {
        let schedule = ReviewSchedule(bank: progressStore.progress.mistakesBank)
        let bucket = selectedBucket ?? schedule.defaultBucket
        let visible = schedule[bucket]

        Group {
            if progressStore.progress.mistakesBank.isEmpty {
                LearningCelebrationBody {
                    VStack(spacing: 20) {
                        ZStack {
                            Circle().fill(DuoColors.primary.opacity(0.1)).frame(width: 180, height: 180)
                            MascotView(mood: .wave, size: 150, allowsTap: true)
                            Group {
                                StudyIcon(.book, size: 58).rotationEffect(.degrees(12)).offset(x: 61, y: 55)
                                StudyIcon(.star, size: 30).rotationEffect(.degrees(-10)).offset(x: -80, y: -40)
                                StudyIcon(.star, size: 22).rotationEffect(.degrees(12)).offset(x: 74, y: -58)
                            }
                            .accessibilityHidden(true).allowsHitTesting(false)
                        }
                        .padding(.bottom, 12)
                        Text("还没有错题").duoFont(.title, weight: .heavy)
                            .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                        Text("答错的题会自动收进这里。")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .lineSpacing(5).multilineTextAlignment(.center)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if progressStore.activeBookId != nil {
                        LearningActionDock(showsDivider: false) { continueLearning }
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        hero(schedule: schedule)
                        if let alternate {
                            alternateButton(alternate)
                        }
                        bucketsBar(schedule: schedule, selected: bucket)
                        if visible.isEmpty {
                            bucketEmpty(bucket)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(visible, id: \.self) { entry in
                                    ReviewQuestionRow(entry: entry)
                                }
                            }
                            .id(bucket)
                            .transition(reduceMotion ? .identity : .opacity)
                        }
                    }
                    .learningContent()
                }
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .task(id: progressStore.progress.mistakesBank) {
            alternate = nil
            let scores = StudyPlan.totals(progressStore.progress.skillHistory ?? [:],
                from:SRS.dateString(daysFromNow:-13),to:SRS.todayString())
            let due = progressStore.dueMistakes
            let candidates = due.isEmpty ? progressStore.progress.mistakesBank.filter { !SRS.isGraduated($0) } : due
            for entry in candidates.prefix(12) {
                guard !Task.isCancelled else { return }
                guard let book = Backup.bookId(fromLessonId:entry.lessonId),
                      !ReviewContentResolver.isPinyinBook(book),
                      let lesson = try? DataLoader.shared.loadLesson(bookId:book,lessonId:entry.lessonId),
                      let current = lesson.questions.first(where: { $0.id == entry.question.id }) else { continue }
                var fresh = entry
                fresh.question = current
                if let q = StudyPlan.alternate(fresh, pool: lesson.questions, scores: scores) {
                    alternateIsEnglish = book.hasPrefix("english-")
                    alternate = q
                    return
                }
                await Task.yield()
            }
        }
        .fullScreenCover(item:$practice) { q in VariantPractice(question:q, english: alternateIsEnglish) }
        .navigationTitle("错题本")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func alternateButton(_ question: Question) -> some View {
        Button {
            HapticEngine.shared.tap()
            practice = question
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title3.bold())
                    .frame(width: 38, height: 38)
                    .background(DuoColors.selectedFill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("换一道同类题").duoFont(.body, weight: .bold)
                    Text(StudyPlan.skill(question) + " · 不扣心")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .heavy)).accessibilityHidden(true)
            }
            .foregroundStyle(DuoColors.linkInk)
            .multilineTextAlignment(.leading)
            .padding(12)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: DuoColors.border, isCapsule: false))
        .accessibilityIdentifier("alternate-practice")
    }

    private func bucketEmpty(_ bucket: ReviewSchedule.Bucket) -> some View {
        let text = switch bucket {
        case .today: "今天的错题都复习完啦！"
        case .tomorrow: "明天暂时没有要复习的题。"
        case .later: "之后暂时没有安排。"
        case .mastered: ReviewSchedule.masteryRule
        }
        return Label(text, systemImage: bucket == .mastered ? "checkmark.seal" : "calendar")
            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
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

    private func hero(schedule: ReviewSchedule) -> some View {
        let due = schedule[.today].count
        let idle = due == 0
        let title = idle ? "今天复习完了！" : "今日复习"
        let detail: String
        if !idle {
            detail = "不扣红心，答对每题得 5 XP。"
        } else if !schedule.nextPractice.isEmpty {
            detail = schedule.nextPractice
        } else if schedule[.mastered].count == progressStore.progress.mistakesBank.count {
            detail = "错题都收进「已掌握」了，继续学新课吧！"
        } else {
            detail = "今天没有要复习的题，继续学新课吧！"
        }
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
                Button("开始复习") {
                    HapticEngine.shared.tap()
                    selectedBucket = nil
                    path.append(.reviewRunner)
                }
                .buttonStyle(ChunkyButtonStyle(.primary))
                .accessibilityIdentifier("review-start")
            } else {
                continueLearning
            }
        }
        .padding(Space.l)
        .background(idle ? DuoColors.correctFill : DuoColors.selectedFill,
                    in: .rect(cornerRadius: Radius.large))
    }

    private func bucketsBar(schedule: ReviewSchedule, selected: ReviewSchedule.Bucket) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8),
                            count: typeSize >= .xxxLarge ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(ReviewSchedule.Bucket.allCases, id: \.self) { bucket in
                srsBucket(bucket, count: schedule[bucket].count, active: bucket == selected)
            }
        }
    }

    private func srsBucket(_ bucket: ReviewSchedule.Bucket, count: Int, active: Bool) -> some View {
        let label = bucket.rawValue
        let tint = DuoColors.selectedBorder
        return Button {
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.17)) {
                selectedBucket = bucket
            }
        } label: {
            VStack(spacing: 3) {
                Text("\(count)").duoNumeral(.heading, weight: .heavy)
                    .foregroundStyle(active ? DuoColors.linkInk : DuoColors.ink)
                    .contentTransition(.numericText())
                    .scaleEffect(!reduceMotion && active ? 1.08 : 1)
                Text(label).duoFont(.body, weight: active ? .heavy : .medium)
                    .foregroundStyle(active ? DuoColors.linkInk : DuoColors.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: Radius.card).fill(DuoColors.surface)
                    .strokeBorder(DuoColors.border, lineWidth: 2)
                if active {
                    RoundedRectangle(cornerRadius: Radius.card).fill(DuoColors.selectedFill)
                        .strokeBorder(tint, lineWidth: 2)
                        .matchedGeometryEffect(id: "bucket", in: activeSelection)
                }
            }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: active ? tint : DuoColors.border, isCapsule: false))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(count) 道题")
        .accessibilityIdentifier("review-bucket-\(label)")
        .accessibilityAddTraits(active ? [.isSelected] : [])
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
                    Text(MathText.render(question.explanation))
                        .duoFont(.body).foregroundStyle(DuoColors.ink)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                    if expanded {
                        SectionNarrationMenu(
                            title: "听解析", id: "review-audio-\(entry.lessonId)-\(question.id)",
                            clips: [NarrationClip(label: "解析", path: question.audio?.explanation)]
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(LessonPreview.title(lessonId: entry.lessonId, fallback: entry.lessonTitle ?? question.instruction))
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                Text(MathText.render(question.question))
                    .duoFont(.body, weight: .semibold)
                    .foregroundStyle(DuoColors.ink).lineLimit(expanded ? nil : 2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .tint(DuoColors.linkInk)
        .learningCard()
        .onChange(of: expanded) { _, _ in HapticEngine.shared.tap() }
    }
}
