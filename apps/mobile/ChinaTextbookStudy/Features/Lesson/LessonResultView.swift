import SwiftUI

/// Duolingo-style multi-act lesson completion celebration (ios-lesson-5 /
/// ios-retention-4 / ios-economy-6).
///
/// Acts, in order (absent acts are skipped):
///   1. `stars`     — mascot, star reveal, accuracy and rewards
///   2. `shield`    — ❄️ 护盾保住了连胜（+「再备一个护盾」入口）
///   3. `streak`    — 当日首次学习：全屏大火焰 + 本周 7 格日历
///   4. `milestone` — 连胜里程碑宝石（B 波的幕并入本序列，不再重复弹）
///   5. `stats`     — 有新奖励才显示，成就横幅 + 宝箱
///   6. `quests`    — 今日任务进度从旧值动画推进到新值，可跳去领取
///
/// 幕间由「继续」推进，每幕入场音效错峰。
struct LessonResultView: View {
    let result: LessonRunResult
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]

    private enum Act: Hashable {
        case stars, conquest, shield, streak, milestone, stats, quests
    }

    /// 本课是否单元挑战（"{bookId}-u{n}-exam"）。
    private var isExamLesson: Bool { Economy.isExamLessonId(result.lessonId) }
    /// 挑战正确率 ≥ 0.8 = 单元征服（金色奖杯幕）。
    private var conqueredUnit: Bool { isExamLesson && result.accuracy >= 0.8 }

    /// Reduce Motion (Wave F): skip confetti entirely when the user asked the
    /// system to calm animations down.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var acts: [Act] = []
    @State private var actIndex = 0
    @State private var showConfetti = false
    @State private var showChest = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The chest slot this lesson just filled (every 5th lesson of a unit).
    @State private var chestSlotId: String?
    /// Frozen after-state of today's quests, captured once on appear so the
    /// quest act animates against a stable target.
    @State private var questsAfter: [ProgressStore.QuestSnapshot] = []
    /// Drives the quest bars: false = show pre-lesson values, true = animate
    /// to the post-lesson values.
    @State private var nextLessonID: String?
    @State private var questsAnimated = false
    /// 分享卡（Wave E2）：三星幕的成就卡 / 里程碑幕的连胜卡，进幕时渲染。
    @State private var threeStarShareImage: UIImage?
    @State private var streakShareImage: UIImage?

    private var currentAct: Act { acts.indices.contains(actIndex) ? acts[actIndex] : .stars }

    var body: some View {
        ZStack {
            DuoColors.bg
                .ignoresSafeArea()

            // Confetti behind the first act and the stats act.
            ConfettiView(active: showConfetti)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            Group {
                switch currentAct {
                case .stars:     starsAct
                case .conquest:  conquestAct
                case .shield:    shieldAct
                case .streak:    streakAct
                case .milestone: milestoneAct
                case .stats:     statsAct
                case .quests:    questsAct
                }
            }
            .id(actIndex)
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .opacity
            ))

        }
        .animation(reduceMotion ? nil : Motion.reveal, value: actIndex)
        .safeAreaInset(edge: .bottom, spacing: 0) { resultActions }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                Text("这次进步 · \(min(actIndex + 1, max(1, acts.count)))/\(max(1, acts.count))")
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)
                Spacer()
                Button("回到路线") { exitToPath() }
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("result-back-to-path")
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: LearningLayout.contentWidth)
            .frame(maxWidth: .infinity)
            .background(DuoColors.bg)
        }
        // ios-lesson-22: the celebration owns the whole screen — no system
        // 「结算」 title bar poking through any act.
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { setUp() }
        // Cover the action dock as well as the body: a reward dialog must not
        // leave the result's continue action tappable behind it.
        .fullScreenCover(isPresented: $showChest) {
            if let chestSlotId {
                ChestModalView(
                    onClaim: { gems in
                        progressStore.addGems(gems)
                        progressStore.claimChest(chestSlotId)
                    },
                    onDismiss: { showChest = false }
                )
                .presentationBackground(.clear)
            }
        }
    }

    // MARK: - Setup

    private func setUp() {
        guard acts.isEmpty else { return }
        if let outline = try? DataLoader.shared.loadOutline(bookId: result.bookId) {
            let metas = outline.pathLessonMetas(bookId: result.bookId)
            if let next = metas.first(where: { (progressStore.stars(for: $0.id) ?? 0) == 0 }),
               next.id != result.lessonId,
               (try? DataLoader.shared.loadLesson(bookId: result.bookId, lessonId: next.id)) != nil {
                nextLessonID = next.id
            }
        }
        if let slot = chestSlotAfterThisLesson(), !progressStore.isChestClaimed(slot.id) {
            chestSlotId = slot.id
        }
        var sequence: [Act] = [.stars]
        if conqueredUnit { sequence.append(.conquest) }
        if result.outcome.freezesConsumed > 0 { sequence.append(.shield) }
        // streakIncreased ⟺ 今天的第一次学习活动推进了连胜（当日首课）。
        if result.outcome.streakIncreased { sequence.append(.streak) }
        if result.outcome.milestoneGems > 0 { sequence.append(.milestone) }
        // The first screen already shows the result, so keep a separate
        // rewards step only when something new was actually unlocked.
        if result.outcome.dailyGoalReachedNow || !result.outcome.newAchievements.isEmpty || chestSlotId != nil {
            sequence.append(.stats)
        }
        sequence.append(.quests)
        acts = sequence

        // 结算已经提交（completeLesson 在进入本页前完成），这里读到的就是
        // 「课后」的任务状态；「课前」值由本课贡献量反推。
        questsAfter = progressStore.questsSnapshot()

        SFXEngine.shared.play(.complete)
        HapticEngine.shared.success()
        if !reduceMotion && result.stars >= 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showConfetti = true }
        }

        // 分享卡（Wave E2）：三星幕的卡在首幕就要用，先渲染好。
        if result.stars == 3 {
            threeStarShareImage = ShareCard.renderBadge(ShareCard.BadgeData(
                icon: "star.fill",
                tint: DuoColors.bee,
                headline: "三星通关！",
                title: result.lessonTitle,
                subtitle: "正确率 \(Int(round(result.accuracy * 100)))% · \(result.correctCount)/\(result.questionCount) 题"
            ))
        }
    }

    /// 连胜分享卡：进连胜 / 里程碑幕时才渲染（懒加载，只渲染一次）。
    private func prepareStreakShareImage() {
        guard streakShareImage == nil else { return }
        streakShareImage = ShareCard.renderStreak(ShareCard.StreakData(
            streak: result.outcome.streakAfter,
            week: progressStore.weekXPEntries().map { (dateKey: $0.date, studied: $0.xp > 0) },
            todayIndex: progressStore.todayIndexInWeek()
        ))
    }

    /// Advance to the next act, with per-act entry SFX (错峰).
    private func advanceAct() {
        guard actIndex + 1 < acts.count else { return }
        // critic-8: closing the 7-day streak milestone celebration is a真正的
        // 高光时刻 — the one moment worth (rarely) asking for a rating.
        if acts.indices.contains(actIndex), acts[actIndex] == .milestone,
           result.outcome.streakAfter == 7 {
            ReviewPrompter.requestAtHighlight()
        }
        HapticEngine.shared.tap()
        actIndex += 1
        switch acts[actIndex] {
        case .conquest:  SFXEngine.shared.play(.star); HapticEngine.shared.success()
        case .shield:    SFXEngine.shared.play(.unlock)
        case .streak:    SFXEngine.shared.play(.star); HapticEngine.shared.success()
        case .milestone: SFXEngine.shared.play(.complete); HapticEngine.shared.success()
        case .stats:
            SFXEngine.shared.play(.progressTick)
            // ios-lesson-22: 连胜/成就 banner 入场时补一记轻快的领奖双音，
            // 与 progressTick 错峰 0.15s。
            if result.outcome.dailyGoalReachedNow || !result.outcome.newAchievements.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    SFXEngine.shared.play(.questClaim)
                }
            }
            if chestSlotId != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    guard currentAct == .stats, let chestSlotId, !progressStore.isChestClaimed(chestSlotId) else { return }
                    showChest = true
                }
            }
        case .quests:
            SFXEngine.shared.play(.tap)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { questsAnimated = true }
                SFXEngine.shared.play(.progressTick)
            }
        case .stars: break
        }
    }

    /// Pop back to the path (or book detail) — shared by the final act.
    private func exitToPath() {
        // critic-8: the FIRST three-star lesson ever is a proud moment — worth
        // (rarely) asking for a rating on the way out. Never on a weak result.
        if result.stars == 3 && progressStore.perfectedLessonCount == 1 {
            ReviewPrompter.requestAtHighlight()
        }
        while path.count > 1 { path.removeLast() }
        if path.last.map({ if case .bookDetail = $0 { return false } else { return true } }) ?? true {
            path.removeAll()
        }
    }

    /// 本课答错的题数（非满分时结算页提供「复习本课错题」直达入口）。
    private var wrongCount: Int { max(0, result.questionCount - result.correctCount) }

    /// 直达错题复习 — 本课的错题刚入错题本、当天即到期，复习队列里一定有它们。
    private func jumpToMistakeReview() {
        HapticEngine.shared.tap()
        path.removeAll()
        path.append(.reviewRunner)
    }

    private func continueButton(_ title: String = "继续", action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(ChunkyButtonStyle(.primary))
            .accessibilityIdentifier("result-continue")
    }

    private var resultActions: some View {
        LearningActionDock {
            VStack(spacing: 10) {
                if currentAct == .shield {
                    let canBuy = progressStore.streakFreezes < Economy.maxFreezes && progressStore.gems >= Economy.freezeCost
                    Button(progressStore.streakFreezes >= Economy.maxFreezes ? "护盾已满" : "再备一个护盾  \(Economy.freezeCost)") {
                        if progressStore.buyStreakFreeze(cost: Economy.freezeCost) {
                            HapticEngine.shared.success(); SFXEngine.shared.play(.purchase)
                        }
                    }
                    .buttonStyle(ChunkyButtonStyle(canBuy ? .secondary : .disabled))
                    .disabled(!canBuy).accessibilityIdentifier("shield-rebuy")
                }
                if currentAct == .quests {
                    if hasClaimableQuest {
                        Button("去领取奖励") {
                            HapticEngine.shared.tap(); path.removeAll(); path.append(.profile)
                        }
                        .buttonStyle(ChunkyButtonStyle(.secondary))
                        .accessibilityIdentifier("quests-claim-jump")
                    }
                    if wrongCount > 0 && !progressStore.dueMistakes.isEmpty {
                        Button("复习今日错题 (\(progressStore.dueMistakes.count))") { jumpToMistakeReview() }
                            .buttonStyle(ChunkyButtonStyle(.ghost))
                            .accessibilityIdentifier("result-review-mistakes")
                    }
                    if let nextLessonID, progressStore.hearts > 0 {
                        continueButton("开始下一课") {
                            HapticEngine.shared.tap()
                            path = [.lesson(bookId: result.bookId, lessonId: nextLessonID)]
                        }
                    } else {
                        continueButton("回到路线") { exitToPath() }
                    }
                } else {
                    continueButton(currentAct == .conquest || currentAct == .milestone ? "太棒了！" : "继续") { advanceAct() }
                }
            }
        }
    }

    // MARK: - Act 1: stars

    @Environment(\.horizontalSizeClass) private var hSize

    private var starsAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 18) {
                Spacer(minLength: 12)
                MascotView(
                    mood: result.stars >= 3 ? .proud : (result.stars >= 2 ? .happy : .think),
                    size: hSize == .regular ? 196 : 128, reactTo: result.stars >= 2 ? .levelup : nil
                )
                .accessibilityHidden(true)
                StarRevealView(earnedStars: result.stars)
                VStack(spacing: 8) {
                    Text(wrongCount == 0 ? "满分通关！" : "本课完成！")
                        .duoFont(.display, weight: .heavy)
                        .foregroundStyle(DuoColors.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(result.lessonTitle)
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                    Text("首次答对 \(result.correctCount) / \(result.questionCount) 题")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                .multilineTextAlignment(.center)

                let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                                    count: typeSize.isAccessibilitySize ? 1 : 3)
                LazyVGrid(columns: columns, spacing: 10) {
                    statCard(icon: .bolt, value: "+\(result.outcome.xpGained)", label: "经验值", tint: DuoColors.bee)
                    statCard(icon: .star, value: "\(Int(round(result.accuracy * 100)))%", label: "正确率", tint: DuoColors.primary)
                    statCard(icon: .gem, value: "+\(result.outcome.gemsGained)", label: "宝石", tint: DuoColors.secondary)
                }

                if result.outcome.examDoubled || result.outcome.weekendDoubled {
                    let both = result.outcome.examDoubled && result.outcome.weekendDoubled
                    Label(both ? "周末单元挑战 · 经验 ×4" : (result.outcome.examDoubled ? "单元挑战 · 经验 ×2" : "周末 · 经验 ×2"),
                          systemImage: "bolt.fill")
                        .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.ink)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(DuoColors.bee.opacity(0.18), in: Capsule())
                }
                if let image = threeStarShareImage {
                    ShareCardLink(image: image, filename: "三星通关-\(result.lessonId).png",
                                  previewTitle: "三星通关", label: "分享三星成绩")
                }
                Spacer(minLength: 12)
            }
        }
    }

    // MARK: - Act 1.5: unit conquered (Wave E1, accuracy ≥ 0.8 on the exam)

    private var conquestAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 18) {
                Spacer()

                StudyIcon(.trophy, size: 132)

                Text("单元征服！")
                    .duoFont(.title)
                    .foregroundStyle(DuoColors.ink)

                Text("正确率 \(Int(round(result.accuracy * 100)))%，这个单元被你拿下啦")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Text("路径上的奖杯换上金色，快去看看吧")
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)

                Spacer()
            }
        }
    }

    // MARK: - Act 2: shield saved the streak (ios-economy-6)

    private var shieldAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 20) {
                Spacer()

                StudyIcon(.shield, size: 108)

                Text("❄️ 护盾保住了你 \(result.outcome.streakAfter) 天连胜")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Text(
                    "错过学习的那\(result.outcome.freezesConsumed > 1 ? " \(result.outcome.freezesConsumed) " : "")天，护盾自动帮你顶上了"
                )
                .duoFont(.body)
                .foregroundStyle(DuoColors.inkMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

                HStack(spacing: 8) {
                    StudyIcon(.shield, size: 24)
                    Text("剩余护盾 \(progressStore.streakFreezes)/\(Economy.maxFreezes)")
                        .duoFont(.caption)
                }
                .foregroundStyle(DuoColors.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(DuoColors.secondary.opacity(0.14), in: .capsule)

                Spacer()

            }
        }
    }

    // MARK: - Act 3: full-screen streak (当日首课)

    private var streakAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 18) {
                Spacer()

                StudyIcon(.flame, size: 132)

                Text("\(result.outcome.streakAfter)")
                    .font(.system(size: 76, weight: .black))
                    .foregroundStyle(DuoColors.ink)
                    .monospacedDigit()

                Text("天连胜！")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)

                // 本周 7 格日历（周一 → 周日；今天那一格必已点亮）。
                StreakCalendarView(
                    entries: progressStore.weekXPEntries().map { (dateKey: $0.date, studied: $0.xp > 0) },
                    todayIndex: progressStore.todayIndexInWeek(),
                    todayStudied: true
                )
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(DuoColors.surfaceAlt, in: .rect(cornerRadius: Radius.card))
                .padding(.horizontal, 24)

                Text("每天学一点，火焰不熄灭")
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)

                // 连胜分享卡（Wave E2）。
                if let image = streakShareImage {
                    ShareCardLink(
                        image: image,
                        filename: "连胜\(result.outcome.streakAfter)天.png",
                        previewTitle: "\(result.outcome.streakAfter) 天连胜",
                        label: "分享连胜卡"
                    )
                }

                Spacer()
            }
            .onAppear { prepareStreakShareImage() }
        }
    }

    // MARK: - Act 4: streak milestone (B 波的幕并入序列)

    private var milestoneAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 18) {
                Spacer()

                StudyIcon(.flame, size: 132)

                Text("\(result.outcome.streakAfter)")
                    .font(.system(size: 72, weight: .black))
                    .foregroundStyle(DuoColors.ink)
                    .monospacedDigit()

                Text("天连胜里程碑！")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)

                HStack(spacing: 6) {
                    StudyIcon(.gem, size: 30)
                    Text("+\(result.outcome.milestoneGems)")
                        .duoNumeral(.heading, weight: .black)
                }
                .foregroundStyle(DuoColors.linkInk)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(DuoColors.selectedFill, in: .capsule)

                // 里程碑时刻的连胜分享卡（Wave E2）。
                if let image = streakShareImage {
                    ShareCardLink(
                        image: image,
                        filename: "连胜\(result.outcome.streakAfter)天.png",
                        previewTitle: "\(result.outcome.streakAfter) 天连胜",
                        label: "分享连胜卡"
                    )
                }

                Spacer()

            }
            .onAppear { prepareStreakShareImage() }
        }
    }

    // MARK: - Act 5: unlocked rewards

    private var statsAct: some View {
        LearningCelebrationBody {
            VStack(spacing: 20) {
                Spacer(minLength: 16)

                StudyIcon(chestSlotId == nil ? .trophy : .chest, size: 106)
                Text("新奖励")
                    .duoFont(.title)
                    .foregroundStyle(DuoColors.ink)

                if result.outcome.dailyGoalReachedNow {
                    celebrationBanner(icon: "target", tint: DuoColors.primary, text: "今日目标达成 🎉")
                }
                ForEach(result.outcome.newAchievements) { achievement in
                    celebrationBanner(
                        icon: "rosette",
                        tint: Color(hex: achievement.colorHex),
                        text: "解锁成就「\(achievement.name)」快去领取吧"
                    )
                }

                if let chestSlotId, !progressStore.isChestClaimed(chestSlotId) {
                    Button("打开宝箱") { showChest = true }
                        .buttonStyle(ChunkyButtonStyle(.secondary))
                }

                Spacer(minLength: 16)
            }
            .frame(maxWidth: LearningLayout.contentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Act 6: daily quest progress (ios-retention-4)

    /// 本课开始前的任务进度：从「课后」快照反推本课贡献。
    private func questProgressBefore(_ snap: ProgressStore.QuestSnapshot) -> Int {
        switch snap.quest.kind {
        case .earnXP:        return max(0, snap.progress - result.outcome.xpGained)
        case .finishLessons: return max(0, snap.progress - 1)
        case .reviewMistakes, .readTexts: return snap.progress
        }
    }

    private var hasClaimableQuest: Bool {
        questsAfter.contains { $0.isComplete && !$0.claimed }
    }

    private var questsAct: some View {
        LearningCelebrationBody {

            VStack(spacing: 18) {
                Spacer(minLength: 12)

                StudyIcon(.trophy, size: 80)

                Text("今日任务")
                    .duoFont(.title)
                    .foregroundStyle(DuoColors.ink)

                VStack(spacing: 12) {
                    ForEach(questsAfter) { snap in
                        questRow(snap)
                    }
                }
                .padding(.horizontal, 20)

                Spacer()

            }
        }
    }

    @ViewBuilder
    private func questRow(_ snap: ProgressStore.QuestSnapshot) -> some View {
        let before = questProgressBefore(snap)
        let shown = questsAnimated ? snap.progress : before
        let clamped = min(shown, snap.quest.target)
        let fraction = Double(clamped) / Double(max(1, snap.quest.target))

        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((snap.isComplete ? DuoColors.primary : DuoColors.bee).opacity(0.18))
                    .frame(width: 42, height: 42)
                Image(systemName: snap.isComplete && questsAnimated
                      ? "checkmark"
                      : snap.quest.kind.symbol)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(snap.isComplete ? DuoColors.primary : DuoColors.bee)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(snap.quest.title)
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.ink)
                    Spacer()
                    Text("\(clamped)/\(snap.quest.target)")
                        .duoNumeral(.caption)
                        .foregroundStyle(snap.isComplete ? DuoColors.primary : DuoColors.inkMuted)
                        .contentTransition(.numericText())
                }
                StyledProgressBar(
                    progress: fraction,
                    height: 12,
                    trackColor: DuoColors.surfaceAlt
                )
            }
        }
        .padding(12)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(
                    snap.isComplete && questsAnimated ? DuoColors.primary.opacity(0.5) : DuoColors.border,
                    lineWidth: 2
                )
        }
    }

    // MARK: - Shared bits

    /// The chest slot immediately following this lesson, if any.
    private func chestSlotAfterThisLesson() -> ChestSlot? {
        guard let outline = try? DataLoader.shared.loadOutline(bookId: result.bookId) else { return nil }
        return Chest.chestAfter(
            bookId: result.bookId,
            lessons: outline.pathLessonMetas(bookId: result.bookId),
            lessonId: result.lessonId
        )
    }

    private func celebrationBanner(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 18, weight: .heavy)).foregroundStyle(tint)
            Text(text).duoFont(.button)
        }
        .foregroundStyle(DuoColors.ink)
        .padding(.horizontal, 18).padding(.vertical, 11)
        .background(tint.opacity(0.14), in: .rect(cornerRadius: Radius.control))
        .transition(.scale.combined(with: .opacity))
    }

    private func statCard(icon: StudyIcon.Kind, value: String, label: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            StudyIcon(icon, size: 38)
            Text(value)
                .duoNumeral(.heading)
                .foregroundStyle(DuoColors.ink)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
            Text(label)
                .duoFont(.caption)
                .foregroundStyle(DuoColors.inkLight)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(tint.opacity(0.1), in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(tint.opacity(0.48), lineWidth: 2) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}
