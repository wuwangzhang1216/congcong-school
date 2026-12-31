import SwiftUI

extension LessonRunResult {
    /// Both ways out of a lesson (with or without review) must point at the
    /// same playable lesson. Do not push an empty, unavailable or missing file.
    @MainActor
    func nextPlayableLesson(in lessons: [PathLessonMeta], store: ProgressStore) -> PathLessonMeta? {
        guard let next = lessons.first(where: { (store.stars(for: $0.id) ?? 0) == 0 }),
              next.id != lessonId,
              let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: next.id),
              !lesson.questions.isEmpty else { return nil }
        return next
    }
}

/// The lesson has already been committed. Keep the next learning action
/// available throughout, including while looking through optional rewards.
struct LessonResultView: View {
    let result: LessonRunResult
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    @State private var prepared = false
    @State private var nextLesson: PathLessonMeta?
    @State private var showEarnings = false
    @State private var chestSlotId: String?
    @State private var showChest = false
    @State private var showConfetti = false
    @State private var showsRewards = false

    private var conqueredUnit: Bool {
        Economy.isExamLessonId(result.lessonId) && result.accuracy >= 0.8
    }
    private var correctedCount: Int { max(0, result.questionCount - result.correctCount) }
    private var accuracy: Int { Int(round(result.accuracy * 100)) }
    private var lessonTitle: String {
        LessonPreview.title(lessonId: result.lessonId, fallback: result.lessonTitle)
    }
    private var hasChest: Bool {
        guard let chestSlotId else { return false }
        return !progressStore.isChestClaimed(chestSlotId)
    }
    private var canContinue: Bool { nextLesson != nil && progressStore.hearts > 0 }

    // Only repeat the cards that the learner actually corrected in this run.
    // Old due cards from earlier attempts stay in the notebook.
    private var recentCorrections: [MistakeEntry] {
        guard correctedCount > 0 else { return [] }
        let recent = progressStore.progress.mistakesBank.filter {
            $0.lessonId == result.lessonId && result.missedIDs.contains($0.question.id)
        }
        return StudyPlan.priority(SRS.dueEntries(recent), history: progressStore.progress.skillHistory ?? [:])
    }

    private var takeaway: String {
        guard let question = recentCorrections.first?.question else { return lessonTitle }
        if let scene = CampusScene(question: question) {
            return scene == .desks ? "你重新数对了课桌的张数" : "你找对了星星旗的位置"
        }
        let line = question.question
        if result.lessonId == "g1up-2026-u101-kp1", line.contains("左"), line.contains("右") {
            return "这次订正了左右方向题"
        }
        if question.numberTask?.visual.kind == "count" { return "这次订正了数数题" }
        let skill = StudyPlan.skill(question)
        guard skill.count <= 16, skill != "综合练习", LessonPreview.isLearnerFacing(skill)
        else { return lessonTitle }
        return "刚刚练习了「\(skill)」"
    }

    var body: some View {
        ZStack {
            DuoColors.bg.ignoresSafeArea()
            ConfettiView(active: showConfetti)
                .mask {
                    // Let the celebration frame the character. The text and
                    // controls remain readable even at peak particle density.
                    LinearGradient(stops: [
                        .init(color: .white, location: 0.20),
                        .init(color: .white.opacity(0.76), location: 0.34),
                        .init(color: .clear, location: 0.48)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)

            VStack(spacing: 0) {
                if canContinue {
                    Button(action: exitToPath) {
                        Image(systemName: "xmark")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(DuoColors.inkMuted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityLabel("回到路线")
                    .accessibilityIdentifier("result-back-to-path")
                    .frame(maxWidth: LearningLayout.contentWidth, alignment: .leading)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity)
                    .background(DuoColors.bg)
                }
                GeometryReader { viewport in
                    ScrollView {
                        VStack(spacing: 14) {
                            // Center only the receipt, reserving a row for the two
                            // destinations. Expanding never re-centers the score.
                            VStack(spacing: 18) {
                                score(compact: viewport.size.height < 540 && viewport.size.width >= 340,
                                      roomy: viewport.size.height >= 585 && typeSize <= .large)
                                rewardsButton
                            }
                            .frame(minHeight: max(0, viewport.size.height - 96))
                            if showsRewards {
                                rewardDetails.transition(.opacity)
                            }
                        }
                        .frame(width: min(LearningLayout.contentWidth - 40, max(0, viewport.size.width - 40)))
                        .padding(20)
                        .frame(maxWidth: .infinity)
                    }
                }
                resultActions
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { setUp() }
        .task {
            guard !showEarnings else { return }
            guard !reduceMotion else { showEarnings = true; return }
            // The stars land first, then the totals resolve together. The dock
            // is live from frame one, even when celebrations are interrupted.
            do {
                try await Task.sleep(for: .milliseconds(160 + result.stars * 155))
                showConfetti = result.stars >= 2
                withAnimation(Motion.reveal) { showEarnings = true }
            } catch { return }
        }
        .fullScreenCover(isPresented: $showChest) {
            if let chestSlotId {
                ChestModalView(
                    onClaim: { gems in
                        guard !progressStore.isChestClaimed(chestSlotId) else { return }
                        progressStore.addGems(gems)
                        progressStore.claimChest(chestSlotId)
                    },
                    onDismiss: { showChest = false }
                )
                .presentationBackground(.clear)
            }
        }
    }

    private func setUp() {
        guard !prepared else { return }
        prepared = true
        if let outline = try? DataLoader.shared.loadOutline(bookId: result.bookId) {
            let lessons = outline.pathLessonMetas(bookId: result.bookId)
            nextLesson = result.nextPlayableLesson(in: lessons, store: progressStore)
            chestSlotId = Chest.chestAfter(bookId: result.bookId, lessons: lessons, lessonId: result.lessonId)?.id
        }
        SFXEngine.shared.play(.complete)
        HapticEngine.shared.success()
    }

    private func exitToPath() {
        if (result.stars == 3 && progressStore.perfectedLessonCount == 1) ||
            (result.outcome.milestoneGems > 0 && result.outcome.streakAfter == 7) {
            ReviewPrompter.requestAtHighlight()
        }
        if let first = path.first, case .bookDetail = first {
            path = [first]
        } else {
            path.removeAll()
        }
    }

    private var resultActions: some View {
        let due = recentCorrections
        let title = nextLesson?.title ?? ""
        let nextLabel = canContinue ? "开始下一课" : "回到路线"
        return LearningActionDock(showsDivider: false) {
            VStack(spacing: 8) {
                Button {
                    HapticEngine.shared.tap()
                    if canContinue, let nextLesson {
                        path = [.lesson(bookId: result.bookId, lessonId: nextLesson.id)]
                    } else {
                        exitToPath()
                    }
                } label: {
                    Text(nextLabel)
                }
                .buttonStyle(ChunkyButtonStyle(due.isEmpty ? .secondary : .ghost))
                .accessibilityLabel(nextLabel)
                .accessibilityHint(canContinue ? title : "")
                .accessibilityIdentifier("result-continue")

                if !due.isEmpty {
                    Button("再练这 \(due.count) 题") {
                        HapticEngine.shared.tap()
                        path.append(.focusReview(due))
                    }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityHint("复习本课错题，不扣红心")
                    .accessibilityIdentifier("result-review-mistakes")
                }
            }
        }
    }

    // MARK: - Score

    private func score(compact: Bool, roomy: Bool) -> some View {
        let illustration = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 6))
        return VStack(spacing: compact ? 10 : 14) {
            illustration {
                if !typeSize.isAccessibilitySize {
                    MascotView(
                        mood: progressStore.pandaGreeting.mood.pose,
                        size: compact ? 92 : (hSize == .regular ? 180 : roomy ? 174 : 120),
                        reactTo: result.stars >= 2 ? .levelup : nil
                    )
                    .accessibilityHidden(true)
                }
                StarRevealView(earnedStars: result.stars)
            }
            Text(conqueredUnit ? "单元挑战成功！" : correctedCount == 0 ? "满分通关！" : "本课完成！")
                .duoFont(typeSize.isAccessibilitySize ? .title : .display, weight: .heavy)
                .foregroundStyle(contrast == .increased || scheme == .dark ? DuoColors.linkInk : DuoColors.macaw)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 6) {
                if progressStore.progress.studyActivity.reunion && progressStore.studiedToday {
                    Text(progressStore.pandaGreeting.message)
                        .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.successInk)
                }
                Text(takeaway)
                    .duoFont(.subhead, weight: .bold).foregroundStyle(DuoColors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("result-learning")
                if correctedCount > 0 {
                    Text("首次答对 \(result.correctCount) 题，订正 \(correctedCount) 题")
                        .duoFont(.body, weight: .medium)
                        .foregroundStyle(DuoColors.inkMuted)
                        .accessibilityIdentifier("result-score")
                }
            }
            let layout = typeSize >= .xxxLarge
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                metric("经验", value: "+\(result.outcome.xpGained)", icon: .bolt, tint: DuoColors.bee,
                       description: "获得 \(result.outcome.xpGained) 点经验", order: 0)
                metric("首答正确率", value: "\(accuracy)%", icon: .star, tint: DuoColors.macaw,
                       description: "首次答对 \(result.correctCount) 题，共 \(result.questionCount) 题，正确率 \(accuracy)%", order: 1)
                let gems = result.outcome.gemsGained + result.outcome.milestoneGems
                metric("宝石", value: "+\(gems)", icon: .gem, tint: Color(hex: 0x00C68D),
                       description: "获得 \(gems) 颗宝石", order: 2)
            }
            .padding(.top, roomy ? 10 : 4)

            if result.outcome.examDoubled || result.outcome.weekendDoubled {
                let both = result.outcome.examDoubled && result.outcome.weekendDoubled
                Text(both ? "周末单元挑战 · 经验 ×4" : (result.outcome.examDoubled ? "单元挑战 · 经验 ×2" : "周末 · 经验 ×2"))
                    .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.inkMuted)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func metric(_ label: String, value: String, icon: StudyIcon.Kind, tint: Color,
                        description: String, order: Int) -> some View {
        let stacked = typeSize < .xxxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 8))
        let column = stacked && typeSize <= .large
        let values = column ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 4))
        let settled = reduceMotion || showEarnings
        return layout {
            Text(label).duoFont(.caption, weight: .heavy)
                .foregroundStyle(Color(hex: 0x142E43))
                .fixedSize(horizontal: false, vertical: true)
            if !stacked { Spacer(minLength: 0) }
            values {
                StudyIcon(icon, size: 24)
                    .scaleEffect(settled ? 1 : 0.58)
                    .rotationEffect(.degrees(settled ? 0 : -22))
                Text(settled ? value : (order == 1 ? "0%" : "+0"))
                    .duoNumeral(.heading, weight: .heavy)
                    .contentTransition(.numericText(countsDown: false))
                    .foregroundStyle(DuoColors.ink)
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .padding(.horizontal, 5).padding(.vertical, 10)
            .frame(maxWidth: stacked ? .infinity : nil)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.control))
        }
        .padding(.horizontal, stacked ? 3 : 12)
        .padding(.top, stacked ? 6 : 4).padding(.bottom, 3)
        .frame(maxWidth: .infinity)
        .background(tint, in: .rect(cornerRadius: Radius.card))
        .scaleEffect(settled ? 1 : 0.94, anchor: .bottom)
        .animation(reduceMotion ? nil : Motion.reveal.delay(0.1 * Double(order)), value: showEarnings)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    // MARK: - Optional rewards

    private var rewardSummary: String? {
        if hasChest { return "有新宝箱" }
        let pending = progressStore.claimableQuestCount + progressStore.claimableAchievementCount
        if pending > 0 { return "\(pending) 份奖励待领" }
        if result.outcome.streakAfter > 0 { return "连胜 \(result.outcome.streakAfter) 天" }
        return nil
    }

    private var rewardsButton: some View {
        Button {
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.reveal) { showsRewards.toggle() }
        } label: {
            HStack(spacing: 12) {
                StudyIcon(hasChest ? .chest : .trophy, size: 40).accessibilityHidden(true)
                let label = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                label {
                    Text("奖励与任务").duoFont(.body, weight: .heavy).foregroundStyle(DuoColors.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let rewardSummary {
                        Text(rewardSummary)
                            .duoFont(.body, weight: .semibold)
                            .foregroundStyle(DuoColors.linkInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .heavy))
                    .rotationEffect(.degrees(showsRewards ? 180 : 0))
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: DuoColors.border, isCapsule: false))
        .accessibilityValue(showsRewards ? "已展开" : "已收起")
        .accessibilityIdentifier("result-show-rewards")
    }

    private var rewardDetails: some View {
        VStack(spacing: 16) {
            PandaGreetingView(greeting: progressStore.pandaGreeting)
            let tasks = progressStore.claimableQuestCount
            let badges = progressStore.claimableAchievementCount
            if tasks > 0 || badges > 0 {
                let layout = typeSize >= .xxxLarge
                    ? AnyLayout(VStackLayout(spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    if tasks > 0 {
                        Button("领任务奖励 · \(tasks)") {
                            HapticEngine.shared.tap()
                            path = [.quests]
                        }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                        .accessibilityIdentifier("quests-claim-jump")
                    }
                    if badges > 0 {
                        Button("领成就奖励 · \(badges)") {
                            HapticEngine.shared.tap()
                            path.append(.achievements)
                        }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                        .accessibilityIdentifier("result-claim-achievements")
                    }
                }
            }
            if hasChest {
                Button("打开宝箱") { showChest = true }
                    .buttonStyle(ChunkyButtonStyle(.secondary))
                    .accessibilityIdentifier("result-open-chest")
            }
            if conqueredUnit {
                celebrationBanner(icon: "trophy.fill", tint: DuoColors.bee, text: "学习路线上的奖杯变成金色了！")
            }
            if result.outcome.dailyGoalReachedNow {
                celebrationBanner(icon: "target", tint: DuoColors.primary, text: "今日目标达成！")
            }
            ForEach(result.outcome.newAchievements) { achievement in
                celebrationBanner(icon: "rosette", tint: Color(hex: achievement.colorHex),
                                  text: "解锁成就「\(achievement.name)」")
            }
            questDetails
            if result.outcome.freezesConsumed > 0 { shieldDetails }
            if result.outcome.streakIncreased || result.outcome.milestoneGems > 0 { streakDetails }
            if result.stars == 3 {
                shareButton("分享三星成绩", filename: "三星通关-\(result.lessonId).png") {
                    ShareCard.renderBadge(ShareCard.BadgeData(
                        icon: .star, tint: DuoColors.bee, headline: "三星通关！", title: lessonTitle,
                        subtitle: "首次正确率 \(accuracy)% · \(result.correctCount)/\(result.questionCount) 题"
                    ))
                }
            }
        }
        .foregroundStyle(DuoColors.ink)
    }

    private var questDetails: some View {
        VStack(spacing: 12) {
            Text("每日任务").duoFont(.heading).accessibilityAddTraits(.isHeader)
            ForEach(progressStore.questsSnapshot()) { snap in
                let progress = min(snap.progress, snap.quest.target)
                HStack(spacing: 12) {
                    Image(systemName: snap.isComplete ? "checkmark.circle.fill" : snap.quest.kind.symbol)
                        .foregroundStyle(snap.isComplete ? DuoColors.successInk : DuoColors.inkMuted)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(snap.quest.title).duoFont(.body)
                        HStack(spacing: 8) {
                            StyledProgressBar(
                                progress: Double(progress) / Double(max(1, snap.quest.target)),
                                height: 10
                            )
                            Text("\(progress)/\(snap.quest.target)")
                                .duoNumeral(.caption).foregroundStyle(DuoColors.inkMuted)
                                .fixedSize()
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(snap.quest.title)
                .accessibilityValue("已完成 \(progress) / \(snap.quest.target)")
            }
        }
    }

    private var shieldDetails: some View {
        VStack(spacing: 12) {
            Label { Text("用了 \(result.outcome.freezesConsumed) 个护盾，保住了连胜！") }
                icon: { StudyIcon(.shield, size: 28) }
                .duoFont(.subhead)
            Text("还剩 \(progressStore.streakFreezes) 个护盾")
                .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            let full = progressStore.streakFreezes >= Economy.maxFreezes
            Button(full ? "护盾已满" : "再备一个护盾（\(Economy.freezeCost) 宝石）") {
                if progressStore.buyStreakFreeze(cost: Economy.freezeCost) {
                    HapticEngine.shared.success()
                    SFXEngine.shared.play(.purchase)
                }
            }
            .buttonStyle(ChunkyButtonStyle(.ghost))
            .disabled(full || progressStore.gems < Economy.freezeCost)
            .accessibilityIdentifier("shield-rebuy")
        }
    }

    private var streakDetails: some View {
        VStack(spacing: 12) {
            Label { Text("连胜 \(result.outcome.streakAfter) 天！") } icon: { StudyIcon(.flame, size: 32) }
                .duoFont(.heading).accessibilityAddTraits(.isHeader)
            if result.outcome.milestoneGems > 0 {
                Text("本次宝石中有 \(result.outcome.milestoneGems) 颗是连胜奖励")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            }
            StreakCalendarView(
                entries: progressStore.weekXPEntries().map { (dateKey: $0.date, studied: $0.xp > 0) },
                todayIndex: progressStore.todayIndexInWeek(),
                todayStudied: true
            )
            .frame(maxWidth: 318)
            shareButton("分享连胜卡", filename: "连胜\(result.outcome.streakAfter)天.png") {
                ShareCard.renderStreak(ShareCard.StreakData(
                    streak: result.outcome.streakAfter,
                    week: progressStore.weekXPEntries().map { (dateKey: $0.date, studied: $0.xp > 0) },
                    todayIndex: progressStore.todayIndexInWeek()
                ))
            }
        }
    }

    /// Only render the 3x image when the parent has approved sharing it.
    private func shareButton(_ title: String, filename: String, render: @escaping () -> UIImage?) -> some View {
        ParentalShareButton(identifier: "share-card-link", makeFile: {
            guard let data = render()?.pngData() else { throw CocoaError(.fileWriteUnknown) }
            return try ParentalShareFile.write(data, filename: filename)
        }) {
            Label(title, systemImage: "square.and.arrow.up")
        }
        .buttonStyle(ChunkyButtonStyle(.ghost))
    }

    private func celebrationBanner(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 18, weight: .heavy)).foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text).duoFont(.button)
        }
        .padding(.horizontal, 18).padding(.vertical, 11)
        .background(tint.opacity(0.14), in: .rect(cornerRadius: Radius.control))
    }
}
