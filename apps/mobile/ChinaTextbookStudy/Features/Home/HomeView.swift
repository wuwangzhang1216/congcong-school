import Combine
import SwiftUI

/// Keep the current lesson in reach while browsing the map. On wide windows
/// the lesson moves to a separate column alongside today's goals.
struct HomeView: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    let siteIndex: SiteIndex
    @Binding var path: [AppRoute]

    @State private var showBookPicker = false
    @State private var outline: Outline?
    @State private var pathNodes: [PathMapNode] = []
    @State private var failedToLoad = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Lesson metas (incl. question counts) cached per book — peeking at every
    /// lesson file is too expensive to repeat on each appearance.
    @State private var pathMetas: [PathLessonMeta] = []
    @State private var metasBookId: String?
    /// 单元挑战槽位（outline 声明 + 本地 exam 课文件都齐才有），随 metas 缓存。
    @State private var examSlots: [ExamSlot] = []
    /// A path chest the learner tapped and is currently opening.
    @State private var activeChest: ActiveChest?
    /// 0 红心预拦截（ios-lesson-8）：没有红心时点课程节点弹红心详情而不是进课。
    @State private var showZeroHeartsSheet = false

    private struct ActiveChest: Identifiable { let id: String }

    private var activeBook: Book? {
        if let id = progressStore.activeBookId {
            return siteIndex.books.first(where: { $0.id == id })
        }
        // Default: first book of selected grade, or first book overall
        let grade = progressStore.selectedGrade
        if grade > 0 {
            return siteIndex.books.first(where: { $0.grade == grade && $0.supersededBy == nil })
                ?? siteIndex.books.first(where: { $0.supersededBy == nil })
        }
        return siteIndex.books.first(where: { $0.supersededBy == nil })
    }

    var body: some View {
        ZStack(alignment: .top) {
            DuoColors.darkBg.ignoresSafeArea()

            if let book = activeBook {
                pathContent(book: book)
            } else {
                emptyState
            }
        }
        // Chest open modal — full-screen cover so the tab bar can't be tapped
        // mid-claim; rolls the reward, then banks + marks it.
        .fullScreenCover(item: $activeChest) { chest in
            ChestModalView(
                onClaim: { gems in
                    progressStore.addGems(gems)
                    progressStore.claimChest(chest.id)
                },
                onDismiss: {
                    activeChest = nil
                    reloadOutline()   // refresh the claimed chest's node
                }
            )
            .presentationBackground(.clear)
        }
        .toolbar(.hidden, for: .navigationBar)
        // 联赛周一结算幕（Wave E1）：打开 app 落在首页时若上周结果没看，
        // 全屏弹出（宝石已入账，看完即清）。
        .fullScreenCover(item: Binding(
            get: { progressStore.pendingLeagueResult },
            set: { if $0 == nil { progressStore.clearPendingLeagueResult() } }
        )) { result in
            LeagueResultView(result: result) {
                progressStore.clearPendingLeagueResult()
            }
        }
        // Daily login reward — light celebration card the first time the app
        // is opened each day (gems were already banked by the store).
        .fullScreenCover(isPresented: Binding(
            get: { progressStore.hasCompletedOnboarding && progressStore.pendingDailyReward != nil && progressStore.pendingLeagueResult == nil && activeChest == nil },
            set: { if !$0 { progressStore.pendingDailyReward = nil } }
        )) {
            if let claim = progressStore.pendingDailyReward {
                DailyRewardCard(claim: claim) { progressStore.pendingDailyReward = nil }
                    .presentationBackground(.clear)
            }
        }
        // 0 心预拦截：先看倒计时/补心，别把孩子放进一节答不了错的课。
        .sheet(isPresented: $showZeroHeartsSheet) {
            HeartDetailSheet(progressStore: progressStore)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showBookPicker) {
            BookPickerSheet(
                siteIndex: siteIndex,
                progressStore: progressStore,
                downloader: downloader,
                isPresented: $showBookPicker,
                onPick: { bookId in
                    progressStore.setActiveBook(bookId)
                    reloadOutline()
                }
            )
            .presentationDetents([.large])
        }
        .onAppear {
            if let id = activeBook?.id, !downloader.hasBookData(id) { metasBookId = nil }
            reloadOutline()
        }
        .onChange(of: downloader.libraryRevision) { _, _ in
            metasBookId = nil
            reloadOutline()
        }
        .onChange(of: progressStore.activeBookId) { _, _ in reloadOutline() }
    }

    // MARK: - Main path layout

    @ViewBuilder
    private func pathContent(book: Book) -> some View {
        VStack(spacing: 0) {
            // Top stats strip
            HomeStatsStrip(
                book: book,
                progressStore: progressStore,
                onFlagTap: { showBookPicker = true }
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: 1000)
            Rectangle().fill(DuoColors.border).frame(height: 1)

            if outline != nil && !pathNodes.isEmpty {
                GeometryReader { geometry in
                    let wide = geometry.size.width >= 740 && !typeSize.isAccessibilitySize
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            if !wide { readingLinks(book: book) }
                            map(book: book, wide: wide)
                        }
                        if wide {
                            ScrollView {
                                VStack(spacing: 18) {
                                    currentLesson(book: book, wide: true).learningCard()
                                    readingLinks(book: book)
                                    DailyQuestsCard(progressStore: progressStore)
                                    WeeklyReportCard(progressStore: progressStore)
                                }
                                .padding(.top, 12)
                                .padding(.trailing, 16)
                                .padding(.bottom, 24)
                            }
                            .frame(width: min(380, geometry.size.width * 0.46))
                        }
                    }
                    .frame(maxWidth: 1000)
                    .frame(maxWidth: .infinity)
                }
            } else if failedToLoad || outline != nil {
                downloadView(book: book)
            } else {
                Spacer()
                ProgressView("正在打开课本").tint(DuoColors.primary)
                Spacer()
            }
        }
    }

    @ViewBuilder
    private func readingLinks(book: Book) -> some View {
        if book.hasPassages == true || book.hasStories == true {
            HStack(spacing: 10) {
                if book.hasPassages == true {
                    sideEntry("课文听读", icon: "text.book.closed.fill", tint: DuoColors.secondary) {
                        path.append(.reading(bookId: book.id))
                    }
                }
                if book.hasStories == true {
                    sideEntry("课外故事", icon: "book.closed.fill", tint: DuoColors.beetle) {
                        path.append(.stories(bookId: book.id))
                    }
                }
            }
            .frame(maxWidth: LearningLayout.contentWidth)
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }

    private func start(_ route: AppRoute) {
        progressStore.tickHeartRecharge()
        guard progressStore.hearts > 0 else {
            HapticEngine.shared.wrong()
            showZeroHeartsSheet = true
            return
        }
        path.append(route)
    }

    private func map(book: Book, wide: Bool) -> some View {
        let round = SRS.focusRound(progressStore.dueMistakes, lessons: Set(pathNodes.map(\.id)))
        return PathMapView(
            lessons: pathNodes,
            onTap: { node in
                if node.kind == .chest {
                    activeChest = ActiveChest(id: node.id)
                } else {
                    start(.lesson(bookId: book.id, lessonId: node.id))
                }
            },
            onGuideTap: { unit in path.append(.guide(bookId: book.id, unitNumber: unit)) },
            onJumpTap: { unit in start(.jumpTest(bookId: book.id, unitNumber: unit)) },
            focus: round,
            onFocus: { path.append(.focusReview(round)) },
            footer: wide ? nil : AnyView(currentLesson(book: book, wide: false))
        )
        .id(book.id)
    }

    @ViewBuilder
    private func currentLesson(book: Book, wide: Bool) -> some View {
        if let current = pathNodes.first(where: { $0.kind == .lesson && $0.status == .current }) {
            let resumable = progressStore.activeSession(for: current.id) != nil
            let details = VStack(alignment: .leading, spacing: 4) {
                Text(current.questionCount > 0 ? "\(current.displayLabel) · \(current.questionCount) 道题" : current.displayLabel)
                    .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.inkMuted)
                Text(current.title)
                    .duoFont(wide ? .heading : .button)
                    .foregroundStyle(DuoColors.ink)
                    .lineLimit(wide ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            let button = Button {
                HapticEngine.shared.tap()
                start(.lesson(bookId: book.id, lessonId: current.id))
            } label: {
                HStack(spacing: 6) {
                    Text(resumable ? "继续学习" : "开始学习")
                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .heavy))
                }
            }
            .buttonStyle(ChunkyButtonStyle(.primary))
            .accessibilityHint(current.title)
            .accessibilityIdentifier("home-continue")

            if wide || typeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 14) {
                    if wide {
                        Text(book.fullName).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                        Divider()
                    }
                    details
                    button
                }
            } else {
                HStack(spacing: 10) {
                    details
                    button.fixedSize(horizontal: true, vertical: true)
                }
            }
        } else {
            VStack(spacing: 10) {
                Label("本册小课已全部完成！", systemImage: "trophy.fill")
                    .duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Button("选下一本课本") { showBookPicker = true }
                    .buttonStyle(ChunkyButtonStyle(.primary))
            }
        }
    }

    /// A first launch offline may have no cached download catalogue. Offer an
    /// explicit retry and a route back to locally available books in both cases.
    private func downloadView(book: Book) -> some View {
        LearningCelebrationBody {
            VStack(spacing: 16) {
                MascotView(mood: .think, size: 112)
                Text(book.fullName).duoFont(.heading).foregroundStyle(DuoColors.ink)
                BookDownloadSection(bookId: book.id, downloader: downloader) { reloadOutline() }
                Button("换一本课本") { showBookPicker = true }
                    .buttonStyle(ChunkyButtonStyle(.ghost))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
        }
    }

    private func sideEntry(_ label: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(tint)
                Text(label).duoFont(.caption).foregroundStyle(DuoColors.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.control))
            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            MascotView(mood: .wave, size: 120)
            Text("挑一本书开始学习吧")
                .duoFont(.heading)
                .foregroundStyle(DuoColors.darkInk)
            Button("选择课本") { showBookPicker = true }
                .buttonStyle(ChunkyButtonStyle(.primary))
                .padding(.horizontal, 40)
            Spacer()
        }
    }

    // MARK: - Data loading

    private func reloadOutline() {
        guard let book = activeBook else {
            outline = nil
            pathNodes = []
            return
        }
        // Ensure active book id is persisted
        if progressStore.activeBookId != book.id {
            progressStore.setActiveBook(book.id)
        }
        do {
            // Loading metas peeks at every lesson file for its question count
            // (start-popup XP line) — do that once per book, not per appear.
            if metasBookId != book.id || outline == nil {
                let o = try DataLoader.shared.loadOutline(bookId: book.id)
                outline = o
                pathMetas = o.pathLessonMetas(bookId: book.id) { lessonId in
                    (try? DataLoader.shared.loadLesson(bookId: book.id, lessonId: lessonId).questions.count) ?? 0
                }
                // 单元挑战槽位也要读文件确认存在，随 metas 一起缓存。
                examSlots = o.examSlots(bookId: book.id)
                metasBookId = book.id
            }
            // Status/stars/chest state refresh is cheap and runs every time.
            pathNodes = PathNodeBuilder.nodes(
                bookId: book.id,
                lessons: pathMetas,
                progressStore: progressStore,
                examSlots: examSlots
            )
            failedToLoad = false
        } catch {
            outline = nil
            pathNodes = []
            metasBookId = nil
            failedToLoad = true
        }
    }
}

// MARK: - Top stats strip (flag / streak / gems / hearts)

private struct HomeStatsStrip: View {
    let book: Book
    @ObservedObject var progressStore: ProgressStore
    let onFlagTap: () -> Void

    @State private var activeSheet: StatSheet?

    private enum StatSheet: Identifiable {
        case streak, gems, hearts
        var id: Int { hashValue }
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onFlagTap) {
                HStack(spacing: 6) {
                    let subject = Subjects.resolve(book: book)
                    Text(subject.label)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(height: 30)
                        .background(DuoColors.underWhite(subject.accent), in: .rect(cornerRadius: 9))
                        .background { RoundedRectangle(cornerRadius: 9).fill(DuoColors.underWhite(subject.accentDark, minimum: 6)).offset(y: 3) }
                        .fixedSize()
                    ViewThatFits(in: .horizontal) {
                        Text("\(book.gradeName)\(book.semesterName)").fixedSize()
                        Text("\(book.grade)\(book.semesterName.prefix(1))").fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .duoFont(.caption, weight: .bold)
                    .foregroundStyle(DuoColors.ink)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(DuoColors.inkMuted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换课本，当前\(book.fullName)")
            .accessibilityIdentifier("home-book-picker")

            Spacer(minLength: 0)
            Button { activeSheet = .streak } label: {
                // Three honest flame states: studied today = lit orange;
                // not yet but still savable = grey ("今天还没保住");
                // chain broken = grey with a truthful 0.
                statItem(
                    icon: .flame,
                    value: "\(progressStore.displayStreak)",
                    color: progressStore.studiedToday ? DuoColors.ink : DuoColors.inkMuted
                )
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel("连胜 \(progressStore.displayStreak) 天").accessibilityIdentifier("home-stat-streak")

            Spacer(minLength: 0)
            Button { activeSheet = .gems } label: {
                statItem(
                    icon: .gem,
                    value: "\(progressStore.gems)",
                    color: DuoColors.linkInk
                )
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel("宝石 \(progressStore.gems)").accessibilityIdentifier("home-stat-gems")

            Spacer(minLength: 0)
            Button { activeSheet = .hearts } label: {
                statItem(
                    icon: .heart,
                    value: "\(progressStore.hearts)",
                    color: DuoColors.errorInk
                )
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel("红心 \(progressStore.hearts)").accessibilityIdentifier("home-stat-hearts")

            Spacer(minLength: 0)

            // Daily-goal ring — today's XP toward the goal (tap to adjust).
            DailyGoalRingView(progressStore: progressStore, size: 44)
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .streak: StreakDetailSheet(progressStore: progressStore)
                case .gems:   GemShopSheet(progressStore: progressStore)
                case .hearts: HeartDetailSheet(progressStore: progressStore)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private func statItem(icon: StudyIcon.Kind, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            StudyIcon(icon, size: 26)
                .saturation(icon == .flame && !progressStore.studiedToday ? 0 : 1)
                .opacity(icon == .flame && !progressStore.studiedToday ? 0.62 : 1)
            Text(value)
                .duoNumeral(.button)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .layoutPriority(1)
    }
}

// MARK: - Daily login reward card

/// 聪聪递宝石：每天第一次打开应用时的轻量登录奖励卡。
/// 文案诚实：断签时按 0 档发放，不吹嘘一条已经断掉的连胜。
private struct DailyRewardCard: View {
    let claim: ProgressStore.DailyRewardClaim
    let onDismiss: () -> Void

    private var subtitle: String {
        claim.effectiveStreak > 0
            ? "已连续学习 \(claim.effectiveStreak) 天，继续加油！"
            : "今天也来学一点吧！"
    }

    var body: some View {
        LearningDialog(preferredHeight: 380, onDismiss: onDismiss) {
            VStack(spacing: 14) {
                MascotView(mood: .happy, size: 88, reactTo: .correct)
                Text("每日见面礼").duoFont(.heading).foregroundStyle(DuoColors.ink)
                HStack {
                    StudyIcon(.gem, size: 34)
                    Text("+\(claim.gems)").duoNumeral(.title).foregroundStyle(DuoColors.linkInk)
                }
                Text(subtitle).duoFont(.caption).foregroundStyle(DuoColors.inkMuted).multilineTextAlignment(.center)
            }
        } actions: {
            Button("收下啦", action: onDismiss).buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("daily-reward-claim")
        }
        .onAppear { SFXEngine.shared.play(.unlock) }
        .accessibilityIdentifier("daily-reward-card")
    }
}

// MARK: - Streak sheet

private struct StreakDetailSheet: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.dismiss) private var dismiss

    private let freezeCost = Economy.freezeCost
    private let makeupCost = Economy.streakMakeupCost

    /// Same tri-state as the HUD flame: studied today = lit, otherwise grey.
    private var flameColor: Color {
        progressStore.studiedToday ? DuoColors.fox : DuoColors.darkInkSofter
    }

    private var freezesFull: Bool { progressStore.streakFreezes >= Economy.maxFreezes }

    /// The broken-chain state where the 50-gem make-up can still revive it:
    /// nothing studied today, shields can't cover the gap, streak not yet
    /// overwritten by a new run.
    private var canOfferMakeup: Bool {
        !progressStore.studiedToday
            && progressStore.displayStreak == 0
            && progressStore.progress.streak > 0
            && SRS.daysBetween(progressStore.progress.lastActiveDate, SRS.todayString()) >= 2
    }

    /// Status line at the top: studied / still savable / already broken.
    private var statusText: String? {
        if progressStore.studiedToday { return "今日已打卡 ✓" }
        let display = progressStore.displayStreak
        if display > 0 { return "今天再学一节，保住 \(display) 天连胜" }
        if progressStore.progress.streak > 0 { return "连胜中断了，今天重新出发" }
        return nil   // brand-new learner: "开始你的连胜" below says it all
    }

    private var statusColor: Color {
        if progressStore.studiedToday { return DuoColors.primary }
        return progressStore.displayStreak > 0 ? DuoColors.fox : DuoColors.darkInkMuted
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    if let statusText {
                        Text(statusText)
                            .duoFont(.caption)
                            .foregroundStyle(statusColor)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(statusColor.opacity(0.14), in: .capsule)
                    }

                    ZStack {
                        Circle()
                            .fill(flameColor.opacity(0.18))
                            .frame(width: 112, height: 112)
                        Image(systemName: "flame.fill")
                            .font(.system(size: 66, weight: .heavy))
                            .foregroundStyle(flameColor)
                    }

                    Text("\(progressStore.displayStreak)")
                        .font(.system(size: 54, weight: .black))
                        .foregroundStyle(DuoColors.darkInk)
                        .monospacedDigit()

                    Text(progressStore.displayStreak > 0 ? "天连胜" : "开始你的连胜")
                        .duoFont(.body)
                        .foregroundStyle(DuoColors.darkInkMuted)
                }
                .padding(.top, 8)

                // 本周 7 格日历（ios-path-8）：哪天学了一眼看清。
                VStack(alignment: .leading, spacing: 10) {
                    Text("本周")
                        .duoFont(.caption)
                        .tracking(1.2)
                        .foregroundStyle(DuoColors.darkInkMuted)
                    StreakCalendarView(
                        entries: progressStore.weekXPEntries().map { (dateKey: $0.date, studied: $0.xp > 0) },
                        todayIndex: progressStore.todayIndexInWeek(),
                        todayStudied: progressStore.studiedToday
                    )
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DuoColors.darkSurface, in: .rect(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(DuoColors.darkSurfaceAlt, lineWidth: 2)
                }

                VStack(alignment: .leading, spacing: 14) {
                    // Broken chain + makeup still possible → the 50-gem revive.
                    if canOfferMakeup {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "bandage.fill")
                                    .font(.system(size: 24, weight: .heavy))
                                    .foregroundStyle(DuoColors.fox)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("补回 \(progressStore.progress.streak) 天连胜")
                                        .duoFont(.body)
                                        .foregroundStyle(DuoColors.darkInk)
                                    Text("用宝石补上昨天的卡，今天再学一节就接上啦")
                                        .duoFont(.caption)
                                        .foregroundStyle(DuoColors.darkInkMuted)
                                }
                                Spacer()
                            }
                            Button {
                                if progressStore.makeUpYesterdayStreak() {
                                    HapticEngine.shared.success()
                                    SFXEngine.shared.play(.purchase)
                                } else {
                                    HapticEngine.shared.wrong()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "diamond.fill").font(.system(size: 14, weight: .heavy))
                                    Text("连胜补卡  \(makeupCost)")
                                }
                            }
                            .buttonStyle(ChunkyButtonStyle(
                                progressStore.gems >= makeupCost ? .primary : .disabled
                            ))
                            .disabled(progressStore.gems < makeupCost)
                            .accessibilityIdentifier("streak-makeup")
                        }
                        .padding(14)
                        .background(DuoColors.fox.opacity(0.12), in: .rect(cornerRadius: 16))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(DuoColors.fox.opacity(0.4), lineWidth: 2)
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "snowflake")
                            .font(.system(size: 28, weight: .heavy))
                            .foregroundStyle(DuoColors.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连胜护盾 \(progressStore.streakFreezes)/\(Economy.maxFreezes)")
                                .duoFont(.subhead)
                                .foregroundStyle(DuoColors.darkInk)
                            Text("一天没学习时，自动顶替你的连胜 · 每周一自动补 1 个")
                                .duoFont(.caption)
                                .foregroundStyle(DuoColors.darkInkMuted)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(DuoColors.darkSurface, in: .rect(cornerRadius: 16))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(DuoColors.darkSurfaceAlt, lineWidth: 2)
                    }

                    Button {
                        if progressStore.buyStreakFreeze(cost: freezeCost) {
                            HapticEngine.shared.success()
                            SFXEngine.shared.play(.purchase)
                        } else {
                            HapticEngine.shared.wrong()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "diamond.fill").font(.system(size: 14, weight: .heavy))
                            Text(freezesFull
                                 ? "护盾已满 \(Economy.maxFreezes)/\(Economy.maxFreezes)"
                                 : "购买护盾  \(freezeCost)")
                        }
                    }
                    .buttonStyle(ChunkyButtonStyle(
                        (!freezesFull && progressStore.gems >= freezeCost) ? .secondary : .disabled
                    ))
                    .disabled(freezesFull || progressStore.gems < freezeCost)
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle("连胜")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("知道了") { dismiss() }.buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityIdentifier("dock-dismiss")
            }
        }
        .background(DuoColors.darkBg.ignoresSafeArea())
    }
}

// MARK: - Gem shop sheet

private struct GemShopSheet: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.dismiss) private var dismiss

    private let refillCost = Economy.heartRefillCost
    private let freezeCost = Economy.freezeCost

    @State private var flash: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Balance banner
                HStack(spacing: 10) {
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(DuoColors.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(progressStore.gems)")
                            .duoNumeral(.title, weight: .black)
                            .foregroundStyle(DuoColors.darkInk)
                        Text("我的宝石")
                            .duoFont(.micro)
                            .foregroundStyle(DuoColors.darkInkMuted)
                    }
                    Spacer()
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(DuoColors.secondary.opacity(0.14), in: .rect(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(DuoColors.secondary.opacity(0.4), lineWidth: 2)
                }

                if let flash {
                    Text(flash)
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DuoColors.primary.opacity(0.15), in: .rect(cornerRadius: 10))
                }

                Text("宝石商店")
                    .duoFont(.caption)
                    .tracking(1.2)
                    .foregroundStyle(DuoColors.darkInkMuted)

                shopRow(
                    icon: "heart.fill",
                    iconColor: DuoColors.danger,
                    title: "补满红心",
                    subtitle: progressStore.hearts >= ProgressStore.maxHearts ? "红心已满" : "立即补满 5 颗红心",
                    cost: refillCost,
                    enabled: progressStore.hearts < ProgressStore.maxHearts && progressStore.gems >= refillCost
                ) {
                    if progressStore.buyHeartRefill(cost: refillCost) {
                        HapticEngine.shared.success()
                        SFXEngine.shared.play(.purchase)
                        flash = "红心已补满！"
                    } else {
                        HapticEngine.shared.wrong()
                    }
                }

                shopRow(
                    icon: "snowflake",
                    iconColor: DuoColors.secondary,
                    title: "连胜护盾",
                    subtitle: progressStore.streakFreezes >= Economy.maxFreezes
                        ? "护盾已满 \(Economy.maxFreezes)/\(Economy.maxFreezes)"
                        : "当前拥有 \(progressStore.streakFreezes)/\(Economy.maxFreezes) 个",
                    cost: freezeCost,
                    enabled: progressStore.streakFreezes < Economy.maxFreezes && progressStore.gems >= freezeCost
                ) {
                    if progressStore.buyStreakFreeze(cost: freezeCost) {
                        HapticEngine.shared.success()
                        SFXEngine.shared.play(.purchase)
                        flash = "已购买连胜护盾！"
                    } else {
                        HapticEngine.shared.wrong()
                    }
                }

                Text("完成课程可获得更多宝石")
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.darkInkMuted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)

            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("关闭") { dismiss() }.buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("dock-dismiss")
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
    }

    @ViewBuilder
    private func shopRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        cost: Int,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(iconColor.opacity(0.22)).frame(width: 44, height: 44)
                    Image(systemName: icon).font(.system(size: 22, weight: .heavy)).foregroundStyle(iconColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).duoFont(.body).foregroundStyle(DuoColors.darkInk)
                    Text(subtitle).duoFont(.caption).foregroundStyle(DuoColors.darkInkMuted)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "diamond.fill").font(.system(size: 13, weight: .heavy))
                    Text("\(cost)").duoNumeral(.caption, weight: .black)
                }
                .foregroundStyle(enabled ? DuoColors.secondary : DuoColors.darkInkSofter)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    (enabled ? DuoColors.secondary.opacity(0.18) : DuoColors.darkSurfaceAlt.opacity(0.4)),
                    in: .capsule
                )
            }
            .padding(14)
            .background(DuoColors.darkSurface, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(DuoColors.darkSurfaceAlt, lineWidth: 2)
            }

        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Heart detail sheet

struct HeartDetailSheet: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.dismiss) private var dismiss

    @State private var tick = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("红心")
                    .duoFont(.title)
                    .foregroundStyle(DuoColors.darkInk)
                    .padding(.top, 6)

                HStack(spacing: 10) {
                    ForEach(0..<ProgressStore.maxHearts, id: \.self) { i in
                        Image(systemName: "heart.fill")
                            .font(.system(size: 32, weight: .heavy))
                            .foregroundStyle(i < progressStore.hearts ? DuoColors.danger : DuoColors.darkSurfaceAlt)
                    }
                }

                if progressStore.hearts >= ProgressStore.maxHearts {
                    Text("你的红心已满！")
                        .duoFont(.body)
                        .foregroundStyle(DuoColors.darkInkMuted)
                } else if let next = progressStore.nextHeartAt {
                    VStack(spacing: 4) {
                        Text("下一颗红心还需")
                            .duoFont(.caption)
                            .foregroundStyle(DuoColors.darkInkMuted)
                        Text(formatCountdown(to: next, now: tick))
                            .font(.system(size: 40, weight: .black, design: .rounded))
                            .foregroundStyle(DuoColors.danger)
                            .monospacedDigit()
                        Text("每 5 分钟恢复 1 颗红心")
                            .duoFont(.micro)
                            .foregroundStyle(DuoColors.darkInkMuted)
                    }
                }

                if progressStore.streakFreezes > 0 {
                    HStack(spacing: 8) {
                        Image(systemName: "snowflake").foregroundStyle(DuoColors.secondary)
                        Text("连胜护盾 × \(progressStore.streakFreezes)")
                            .duoFont(.caption)
                            .foregroundStyle(DuoColors.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(DuoColors.secondary.opacity(0.14), in: .rect(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(DuoColors.secondary.opacity(0.35), lineWidth: 2)
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    if progressStore.hearts < ProgressStore.maxHearts {
                        Button {
                            if progressStore.buyHeartRefill(cost: Economy.heartRefillCost) {
                                HapticEngine.shared.success()
                                SFXEngine.shared.play(.purchase)
                            } else {
                                HapticEngine.shared.wrong()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "diamond.fill").font(.system(size: 13, weight: .heavy))
                                Text("补满红心  \(Economy.heartRefillCost)")
                            }
                        }
                        .buttonStyle(
                            ChunkyButtonStyle(
                                (progressStore.hearts < ProgressStore.maxHearts
                                    && progressStore.gems >= Economy.heartRefillCost) ? .secondary : .disabled
                            )
                        )
                        .disabled(
                            progressStore.hearts >= ProgressStore.maxHearts
                                || progressStore.gems < Economy.heartRefillCost
                        )
                        .accessibilityIdentifier("heart-refill")
                    }
                    Button("知道了") { dismiss() }.buttonStyle(ChunkyButtonStyle(.primary))
                        .accessibilityIdentifier("dock-dismiss")
                }
            }
        }
        .background(DuoColors.darkBg.ignoresSafeArea())
        .onReceive(timer) { _ in
            tick = Date()
            progressStore.tickHeartRecharge()
        }
    }

    private func formatCountdown(to date: Date, now: Date) -> String {
        let remaining = max(0, date.timeIntervalSince(now))
        let minutes = Int(remaining) / 60
        let seconds = Int(remaining) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Book picker sheet (unified with home-page chunky sticker language)

private struct BookPickerSheet: View {
    let siteIndex: SiteIndex
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    @Binding var isPresented: Bool
    let onPick: (String) -> Void

    @State private var selectedGrade: Int
    @State private var schoolSystem: String
    @State private var includeLegacy: Bool
    @State private var downloadBook: Book?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(siteIndex: SiteIndex, progressStore: ProgressStore, downloader: AssetDownloader, isPresented: Binding<Bool>, onPick: @escaping (String) -> Void) {
        self.siteIndex = siteIndex
        self.progressStore = progressStore
        self.downloader = downloader
        self._isPresented = isPresented
        self.onPick = onPick
        let active = siteIndex.books.first { $0.id == progressStore.activeBookId }
        self._selectedGrade = State(initialValue: active?.grade ?? max(1, progressStore.selectedGrade))
        self._schoolSystem = State(initialValue: active?.schoolSystem ?? "6-3")
        self._includeLegacy = State(initialValue: active?.supersededBy != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            DuoColors.darkBg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                        .padding(.top, 8)

                    DownloadEntryButton().learningCard()
                    sectionLabel("选择年级")
                    gradeChips

                    sectionLabel("选择课本")
                    Picker("学制", selection: $schoolSystem) {
                        Text("六三制").tag("6-3")
                        Text("五四制").tag("5-4")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: schoolSystem) { _, value in
                        if value == "5-4" && selectedGrade > 5 { selectedGrade = 5 }
                    }
                    Toggle("显示旧版教材", isOn: $includeLegacy)
                        .tint(DuoColors.primary)
                        .foregroundStyle(DuoColors.darkInk)
                    VStack(spacing: 12) {
                        ForEach(booksForGrade, id: \.id) { book in
                            Button {
                                HapticEngine.shared.tap()
                                progressStore.setSelectedGrade(selectedGrade)
                                onPick(book.id)
                                isPresented = false
                            } label: {
                                bookCard(book)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("picker-book-\(book.id)")
                            if downloader.hasBookData(book.id) && !downloader.hasBookAudio(book.id) {
                                Button {
                                    downloadBook = book
                                } label: {
                                    Label(downloader.inFlight.contains(book.id) ? "查看下载进度" : "下载完整课本和音频",
                                          systemImage: "arrow.down.circle")
                                        .duoFont(.caption, weight: .bold)
                                        .foregroundStyle(DuoColors.linkInk)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(book.fullName)
                                .accessibilityIdentifier("picker-download-\(book.id)")
                            }
                        }
                        if booksForGrade.isEmpty {
                            Text("这个年级暂无课本")
                                .duoFont(.body, weight: .bold)
                                .foregroundStyle(DuoColors.darkInkMuted)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 20)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .sheet(item: $downloadBook) { book in
            ScrollView {
                VStack(spacing: 16) {
                    Text(book.fullName).duoFont(.heading).foregroundStyle(DuoColors.ink)
                    BookDownloadSection(bookId: book.id, downloader: downloader) { downloadBook = nil }
                }.learningContent()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LearningActionDock {
                    Button("关闭") { downloadBook = nil }.buttonStyle(ChunkyButtonStyle(.ghost))
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .background(DuoColors.bg)
        }
    }

    private var booksForGrade: [Book] {
        siteIndex.books.filter { $0.grade == selectedGrade && ($0.schoolSystem ?? "6-3") == schoolSystem && (includeLegacy || $0.supersededBy == nil) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("课本库")
                    .duoFont(.caption)
                    .tracking(1.5)
                    .foregroundStyle(DuoColors.darkInkMuted)
                Text("切换课本")
                    .duoFont(.title)
                    .foregroundStyle(DuoColors.darkInk)
            }
            Spacer()
            Button {
                isPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(DuoColors.darkInkMuted)
                    .frame(width: 40, height: 40)
                    .background(DuoColors.darkSurface, in: .circle)
                    .overlay(Circle().strokeBorder(DuoColors.darkSurfaceAlt, lineWidth: 2))
                    // ≥44pt hit target (ios-feel-18) — visual stays 40pt.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("book-picker-close")
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .duoFont(.caption)
            .tracking(1.2)
            .foregroundStyle(DuoColors.darkInkMuted)
    }

    // MARK: Grade chips — chunky 3D pills

    private var gradeChips: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 86))], spacing: 10) {
            ForEach(1...(schoolSystem == "5-4" ? 5 : 6), id: \.self) { grade in
                let selected = selectedGrade == grade
                Button {
                    withAnimation(reduceMotion ? nil : Motion.press) { selectedGrade = grade }
                    HapticEngine.shared.tap()
                } label: {
                    Text("\(grade)年级")
                        .duoFont(.body, weight: .bold)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(selected ? .white : DuoColors.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? DuoColors.underWhite(DuoColors.primary) : DuoColors.surface, in: .capsule)
                        .overlay { Capsule().strokeBorder(selected ? DuoColors.underWhite(DuoColors.primary) : DuoColors.border, lineWidth: 2) }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func downloadStatusBadge(_ book: Book) -> some View {
        if let phase = downloader.phases[book.id] {
            Text("\(phase.rawValue) · \(Int((downloader.bookProgress[book.id] ?? 0) * 100))%")
                .duoFont(.caption).foregroundStyle(DuoColors.linkInk)
        } else if downloader.bookErrors[book.id] != nil {
            Text("需要重试").duoFont(.caption).foregroundStyle(DuoColors.errorInk)
        } else if downloader.isBookDownloaded(book.id) {
            Label("已下载", systemImage: "checkmark.circle.fill")
                .duoFont(.micro)
                .foregroundStyle(DuoColors.successInk)
        } else if downloader.hasBookData(book.id) {
            Label("可离线练习 · 部分音频需下载", systemImage: "speaker.wave.2")
                .duoFont(.micro)
                .foregroundStyle(DuoColors.inkMuted)
        } else if let entry = downloader.manifest?.books.first(where: { $0.bookId == book.id }) {
            let size = ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
            Label("需下载 · \(size)", systemImage: "arrow.down.circle")
                .duoFont(.micro)
                .foregroundStyle(DuoColors.linkInk)
        }
    }

    // MARK: Book card — 3D chunky card with sticker badge

    @ViewBuilder
    private func bookCard(_ book: Book) -> some View {
        let cfg = Subjects.resolve(book: book)
        let isActive = progressStore.activeBookId == book.id

        let borderColor: Color = isActive ? DuoColors.primary : DuoColors.darkSurfaceAlt
        let shadowColor: Color = isActive ? DuoColors.primaryDark : DuoColors.darkSurface.opacity(0.8)

        ZStack {
            // Bottom depth layer (3D shadow peek)
            RoundedRectangle(cornerRadius: 18)
                .fill(shadowColor)
                .offset(y: 4)

            // Top card surface
            HStack(spacing: 14) {
                SubjectStickerBadge(label: cfg.label, color: cfg.accent)
                    .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(book.fullName)
                        .duoFont(.subhead)
                        .foregroundStyle(DuoColors.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let edition = book.sourceEdition {
                        Text(edition).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    HStack(spacing: 4) {
                        Text("\(book.unitsCount) 单元")
                        Text("·").foregroundStyle(DuoColors.inkSofter)
                        Text("\(book.lessonsCount) 节小课")
                    }
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)
                    downloadStatusBadge(book)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isActive {
                    ZStack {
                        Circle().fill(DuoColors.primary).frame(width: 28, height: 28)
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .black))
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(14)
            .background(DuoColors.darkSurface, in: .rect(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(borderColor, lineWidth: 2)
            }
        }
        .frame(minHeight: 80)
    }
}

// MARK: - Subject sticker badge (matches tab-bar icon language)

private struct SubjectStickerBadge: View {
    let label: String
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 56
            ZStack {
                // Bottom depth layer
                RoundedRectangle(cornerRadius: 12 * s)
                    .fill(DuoColors.underWhite(color, minimum: 6))
                    .offset(y: 3 * s)
                // Top surface
                RoundedRectangle(cornerRadius: 12 * s)
                    .fill(DuoColors.underWhite(color))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12 * s)
                            .stroke(Color.white.opacity(0.35), lineWidth: 2 * s)
                    }
                Text(label)
                    .font(.system(size: 18 * s, weight: .black))
                    .foregroundStyle(.white)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
