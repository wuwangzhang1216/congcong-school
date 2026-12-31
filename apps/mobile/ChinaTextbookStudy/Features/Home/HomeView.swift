import Combine
import SwiftUI

/// Keep the current lesson in reach while browsing the map. On wide windows
/// the lesson moves to a separate column alongside today's goals.
struct HomeView: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    let siteIndex: SiteIndex
    @Binding var path: [AppRoute]

    @State private var workshop = false
    @State private var showBookPicker = false
    @State private var outline: Outline?
    @State private var pathNodes: [PathMapNode] = []
    @State private var failedToLoad = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    /// Cache the outline and the question counts encountered on the path.
    @State private var pathMetas: [PathLessonMeta] = []
    @State private var metasBookId: String?
    /// 单元挑战槽位（outline 声明 + 本地 exam 课文件都齐才有），随 metas 缓存。
    @State private var examSlots: [ExamSlot] = []
    /// A path chest the learner tapped and is currently opening.
    @State private var activeChest: ActiveChest?
    /// 0 红心预拦截（ios-lesson-8）：没有红心时点课程节点弹红心详情而不是进课。
    @State private var showZeroHeartsSheet = false

    private struct ActiveChest: Identifiable { let id: String }

    // NavigationStack retains this view underneath lessons. Keep the award
    // pending there, including when midnight passes during an answer.
    private var canPresentReward: Bool {
        path.isEmpty && scenePhase == .active && progressStore.hasCompletedOnboarding
            && progressStore.pendingCloudRestore == nil && !workshop && activeChest == nil
            && !showZeroHeartsSheet && !showBookPicker
    }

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
        .fullScreenCover(isPresented: $workshop) { NumberWorkshop() }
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
            get: { canPresentReward ? progressStore.pendingLeagueResult : nil },
            set: { if $0 == nil && canPresentReward { progressStore.clearPendingLeagueResult() } }
        )) { result in
            LeagueResultView(result: result) {
                progressStore.clearPendingLeagueResult()
            }
        }
        // Daily login reward — light celebration card the first time the app
        // is opened each day (gems were already banked by the store).
        .fullScreenCover(isPresented: Binding(
            get: { canPresentReward && progressStore.pendingDailyReward != nil && progressStore.pendingLeagueResult == nil },
            set: { if !$0 && canPresentReward && progressStore.pendingLeagueResult == nil {
                progressStore.pendingDailyReward = nil
            } }
        )) {
            if let claim = progressStore.pendingDailyReward {
                DailyRewardCard(claim: claim, greeting: progressStore.pandaGreeting) { progressStore.pendingDailyReward = nil }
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
            AppUpdateBanner()
            // Top stats strip
            HomeStatsStrip(
                book: book,
                progressStore: progressStore,
                onFlagTap: { showBookPicker = true }
            )
            .padding(.horizontal, 20)
            // Reserve more breathing room below the status bar. The strip
            // and the map header still share the same 16 pt of padding.
            .padding(.top, 15 - 1 / displayScale)
            .padding(.bottom, 1 + 1 / displayScale)
            .frame(maxWidth: 1000)

            if outline != nil && !pathNodes.isEmpty {
                if let entry = downloader.manifest?.books.first(where: { $0.bookId == book.id }),
                   downloader.hasBookData(book.id), !downloader.hasBookAudio(book.id) {
                    bookUpdate(entry)
                }
                GeometryReader { geometry in
                    let wide = geometry.size.width >= 740 && !typeSize.isAccessibilitySize
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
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

    /// Keep the old path usable offline while a replacement is available.
    private func bookUpdate(_ entry: ManifestEntry) -> some View {
        let bytes = ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
        let failure = downloader.bookErrors[entry.id]
        return VStack(spacing: 4) {
            if downloader.inFlight.contains(entry.id) {
                DownloadProgress(entry: entry, downloader: downloader)
            } else {
                if let failure {
                    Text(failure).duoFont(.caption).foregroundStyle(DuoColors.errorInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    downloader.start(entry)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 22, weight: .bold))
                            .accessibilityHidden(true)
                        Text(failure == nil ? "更新课本和音频" : "重新下载").duoFont(.subhead)
                        Spacer(minLength: 0)
                        Text(bytes).duoFont(.body, weight: .bold)
                    }
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("更新完成前仍可使用已下载的课本")
                .accessibilityIdentifier("book-update")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
        .frame(maxWidth: 1000)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book-update-banner")
    }

    /// Keep the same destinations on the wide shelf and the phone's trail.
    /// Each phone shortcut occupies its own row next to a stone.
    private func readingShortcuts(book: Book, compact: Bool) -> [AnyView] {
        var items = [AnyView]()
        if book.grade == 1 && (book.subject ?? .math) == .math {
            items.append(AnyView(
                sideEntry("动手数学", icon: .numbers, compact: compact) {
                    workshop = true
                }
                .accessibilityIdentifier("number-workshop")
            ))
        }
        if book.hasPassages == true {
            items.append(AnyView(
                sideEntry("课文听读", icon: .audio, compact: compact) {
                    path.append(.reading(bookId: book.id))
                }
            ))
        }
        let stories = book.storySourceId ?? book.id
        if book.hasStories == true || (book.storySourceId != nil && downloader.hasBookData(stories)) {
            items.append(AnyView(
                sideEntry("课外故事", icon: .story, compact: compact) {
                    path.append(.stories(bookId: stories))
                }
            ))
        }
        return items
    }

    @ViewBuilder
    private func readingLinks(book: Book) -> some View {
        let links = readingShortcuts(book: book, compact: false)
        if !links.isEmpty {
            HStack(spacing: Space.s) {
                ForEach(links.indices, id: \.self) { index in links[index] }
            }
        }
    }

    private func openCurrent(_ current: PathMapNode, book: Book) {
        HapticEngine.shared.tap()
        let saved = progressStore.activeSession(for: current.id) != nil
        start(saved ? .resumeLesson(bookId: book.id, lessonId: current.id)
                    : .lesson(bookId: book.id, lessonId: current.id))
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
            greeting: progressStore.pandaGreeting,
            bookId: book.id,
            lessons: pathNodes,
            onTap: { node in
                if node.kind == .chest {
                    activeChest = ActiveChest(id: node.id)
                } else {
                    start(.lesson(bookId: book.id, lessonId: node.id))
                }
            },
            stageLabel: book.pathStageLabel,
            onGuideTap: { unit in path.append(.guide(bookId: book.id, unitNumber: unit)) },
            onJumpTap: { unit in start(.jumpTest(bookId: book.id, unitNumber: unit)) },
            focus: round,
            onFocus: { path.append(.focusReview(round)) },
            footer: wide ? nil : { hidden in
                AnyView(currentLesson(book: book, wide: false, hidden: hidden))
            },
            shortcuts: wide ? [] : readingShortcuts(book: book, compact: !typeSize.isAccessibilitySize),
            directStart: wide ? nil : { current in openCurrent(current, book: book) }
        )
        .id(book.id)
    }

    @ViewBuilder
    private func currentLesson(book: Book, wide: Bool, hidden: Bool = false) -> some View {
        if let current = pathNodes.first(where: { $0.kind == .lesson && $0.status == .current }) {
            let session = progressStore.activeSession(for: current.id)
            let count = session.map { "已完成 \($0.solvedIds.count) 题，剩 \($0.queueIds.count) 题" } ?? "\(current.questionCount) 道题"
            let details = VStack(alignment: .leading, spacing: 4) {
                Text(current.questionCount > 0 || session != nil ? count : current.displayLabel)
                    .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.inkMuted)
                Text(current.title)
                    .duoFont(wide ? .heading : .button, weight: .heavy)
                    .foregroundStyle(DuoColors.ink)
                    .lineLimit(wide ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            let button = Button {
                openCurrent(current, book: book)
            } label: {
                HStack(spacing: 6) {
                    Text(session != nil ? "继续学习" : "开始学习")
                    if !wide && typeSize < .xxLarge {
                        Text("·").accessibilityHidden(true)
                        Text(hidden ? current.title : count)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .heavy))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(ChunkyButtonStyle(.primary))
            .accessibilityValue("\(current.title)，\(count)")
            .accessibilityHint(session == nil ? "进入本课" : "直接回到未完成的题目")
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
                button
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
                Button("离线体验动手数学") { workshop = true }
                    .buttonStyle(ChunkyButtonStyle(.ghost))
                    .accessibilityIdentifier("offline-workshop")
                Button("换一本课本") { showBookPicker = true }
                    .buttonStyle(ChunkyButtonStyle(.ghost))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
        }
    }

    @ViewBuilder
    private func sideEntry(_ label: String, icon: TrailActivityIcon.Kind, compact: Bool,
                           action: @escaping () -> Void) -> some View {
        let open = {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            action()
        }
        if compact {
            Button(action: open) {
                TrailActivityIcon(kind: icon)
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel(label)
            .accessibilityShowsLargeContentViewer { Text(label) }
        } else {
            BookShortcut(label: label, icon: icon, action: open)
        }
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
            // The outline is enough to draw the trail. Only the current
            // lesson needs a question count before a preview is opened.
            if metasBookId != book.id || outline == nil {
                let o = try DataLoader.shared.loadOutline(bookId: book.id)
                outline = o
                pathMetas = o.pathLessonMetas(bookId: book.id)
                // 单元挑战槽位也要读文件确认存在，随 metas 一起缓存。
                examSlots = o.examSlots(bookId: book.id)
                metasBookId = book.id
            }
            if let current = pathMetas.firstIndex(where: { !progressStore.isLessonCompleted($0.id) }),
               pathMetas[current].questionCount == 0 {
                let id = pathMetas[current].id
                pathMetas[current].questionCount = (try? DataLoader.shared.loadLesson(bookId: book.id, lessonId: id).questions.count) ?? 0
            }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum StatSheet: Identifiable {
        case streak, gems, hearts
        var id: Int { hashValue }
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onFlagTap) {
                HStack(spacing: 0) {
                    let subject = Subjects.resolve(book: book)
                    Text(subject.label)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(height: 30)
                        .background(DuoColors.underWhite(subject.accent), in: .rect(cornerRadius: 9))
                        .background { RoundedRectangle(cornerRadius: 9).fill(DuoColors.underWhite(subject.accentDark, minimum: 6)).offset(y: 3) }
                        .fixedSize()
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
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
            .buttonStyle(StudyPressStyle())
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
            .buttonStyle(StudyPressStyle())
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
            .buttonStyle(StudyPressStyle())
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
            StudyIcon(icon, size: 24)
                .saturation(icon == .flame && !progressStore.studiedToday ? 0 : 1)
                .opacity(icon == .flame && !progressStore.studiedToday ? 0.62 : 1)
            Text(value)
                .duoNumeral(.button)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value) ?? 0))
                .animation(reduceMotion ? nil : Motion.reveal, value: value)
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
    let greeting: PandaGreeting
    let onDismiss: () -> Void

    private var subtitle: String {
        claim.effectiveStreak > 0
            ? "已连续学习 \(claim.effectiveStreak) 天，继续加油！"
            : greeting.message
    }

    var body: some View {
        LearningDialog(preferredHeight: 380, onDismiss: onDismiss) {
            VStack(spacing: 14) {
                PandaPortrait(mood: greeting.mood, size: 88)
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
        if progressStore.studiedToday { return "今天已打卡" }
        let display = progressStore.displayStreak
        if display > 0 { return "今天学一课，保持连胜" }
        if progressStore.progress.streak > 0 { return "连胜中断，今天重新开始" }
        return nil   // brand-new learner: "开始你的连胜" below says it all
    }

    private var statusColor: Color {
        if progressStore.studiedToday { return DuoColors.successInk }
        return progressStore.displayStreak > 0 ? DuoColors.ink : DuoColors.darkInkMuted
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
                            .background((progressStore.studiedToday ? DuoColors.primary : DuoColors.fox).opacity(0.14), in: .capsule)
                    }

                    HStack(spacing: 12) {
                        StudyIcon(.flame, size: 66)
                            .saturation(progressStore.studiedToday ? 1 : 0)
                            .opacity(progressStore.studiedToday ? 1 : 0.62)
                        if progressStore.displayStreak > 0 {
                            Text("\(progressStore.displayStreak) 天连胜")
                                .duoFont(.title, weight: .heavy)
                                .foregroundStyle(DuoColors.ink)
                        } else {
                            Text("开始连胜")
                                .duoFont(.heading, weight: .heavy)
                                .foregroundStyle(DuoColors.ink)
                        }
                    }
                }
                .padding(.top, 18)

                PandaGreetingView(greeting: progressStore.pandaGreeting)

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
                                    Text("补签后，今天还要再学一课。")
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
                                    StudyIcon(.gem, size: 22)
                                    Text("补签  \(makeupCost)")
                                        .accessibilityLabel("补签，花费 \(makeupCost) 宝石")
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
                        StudyIcon(.shield, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连胜护盾 \(progressStore.streakFreezes)/\(Economy.maxFreezes)")
                                .duoFont(.subhead)
                                .foregroundStyle(DuoColors.darkInk)
                            Text("漏学一天自动使用，每周一补充 1 个。")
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

                    if !freezesFull {
                        Button {
                            if progressStore.buyStreakFreeze(cost: freezeCost) {
                                HapticEngine.shared.success()
                                SFXEngine.shared.play(.purchase)
                            } else {
                                HapticEngine.shared.wrong()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                StudyIcon(.gem, size: 22)
                                Text("购买护盾  \(freezeCost)")
                            }
                        }
                        .buttonStyle(ChunkyButtonStyle(progressStore.gems >= freezeCost ? .secondary : .disabled))
                        .disabled(progressStore.gems < freezeCost)
                        .accessibilityLabel("购买护盾，花费 \(freezeCost) 宝石")
                    }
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
                HStack(spacing: 8) {
                    Text("宝石商店")
                        .duoFont(.heading, weight: .heavy)
                        .foregroundStyle(DuoColors.ink)
                    Spacer()
                    StudyIcon(.gem, size: 32)
                    Text("\(progressStore.gems)")
                        .duoNumeral(.heading, weight: .heavy)
                        .foregroundStyle(DuoColors.linkInk)
                        .accessibilityLabel("余额 \(progressStore.gems) 宝石")
                }
                .padding(.top, 10)

                if let flash {
                    Text(flash)
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.successInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DuoColors.primary.opacity(0.15), in: .rect(cornerRadius: 10))
                }

                shopRow(
                    icon: .heart,
                    title: "补满红心",
                    value: "\(progressStore.hearts)/\(ProgressStore.maxHearts)",
                    full: progressStore.hearts >= ProgressStore.maxHearts,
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
                    icon: .shield,
                    title: "连胜护盾",
                    value: "\(progressStore.streakFreezes)/\(Economy.maxFreezes)",
                    full: progressStore.streakFreezes >= Economy.maxFreezes,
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
        icon: StudyIcon.Kind,
        title: String,
        value: String,
        full: Bool,
        cost: Int,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                StudyIcon(icon, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).duoFont(.body, weight: .bold).foregroundStyle(DuoColors.ink)
                    Text(value).duoNumeral(.body).foregroundStyle(DuoColors.inkMuted)
                }
                Spacer(minLength: 0)
                if full {
                    Text("已满").duoFont(.body, weight: .bold).foregroundStyle(DuoColors.inkMuted)
                } else {
                    let missing = cost - progressStore.gems
                    HStack(spacing: 4) {
                        StudyIcon(.gem, size: 20)
                        Text(missing > 0 ? "还差 \(missing)" : "\(cost)")
                            .duoNumeral(.body, weight: .bold)
                    }
                    .foregroundStyle(enabled ? DuoColors.linkInk : DuoColors.inkMuted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(missing > 0 ? "需要 \(cost) 宝石，还差 \(missing) 宝石" : "花费 \(cost) 宝石")
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(enabled ? DuoColors.selectedFill : DuoColors.surfaceAlt, in: .capsule)
                }
            }
            .padding(14)
            .background(DuoColors.darkSurface, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(DuoColors.darkSurfaceAlt, lineWidth: 2)
            }

        }
        .buttonStyle(StudyPressStyle())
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
                Text(progressStore.hearts >= ProgressStore.maxHearts ? "红心已满" : "红心")
                    .duoFont(.title, weight: .heavy)
                    .foregroundStyle(DuoColors.ink)
                    .padding(.top, 24)

                HStack(spacing: 10) {
                    ForEach(0..<ProgressStore.maxHearts, id: \.self) { i in
                        let filled = i < progressStore.hearts
                        StudyIcon(.heart, size: 40)
                            .saturation(filled ? 1 : 0)
                            .opacity(filled ? 1 : 0.32)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("红心")
                .accessibilityValue("剩余 \(progressStore.hearts) 颗，共 \(ProgressStore.maxHearts) 颗")
                .accessibilityIdentifier("heart-balance")

                if progressStore.hearts < ProgressStore.maxHearts, let next = progressStore.nextHeartAt {
                    VStack(spacing: 4) {
                        Text("下一颗红心还需")
                            .duoFont(.caption)
                            .foregroundStyle(DuoColors.darkInkMuted)
                        Text(formatCountdown(to: next, now: tick))
                            .font(.system(size: 40, weight: .black, design: .rounded))
                            .foregroundStyle(DuoColors.danger)
                            .monospacedDigit()
                        Text("每 \(Int(ProgressStore.heartRechargeSeconds / 60)) 分钟恢复 1 颗红心")
                            .duoFont(.body)
                            .foregroundStyle(DuoColors.inkMuted)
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
                                StudyIcon(.gem, size: 22)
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
                        .accessibilityLabel("补满红心，花费 \(Economy.heartRefillCost) 宝石")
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
    @State private var subject: SubjectId?
    @State private var downloadBook: Book?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(siteIndex: SiteIndex, progressStore: ProgressStore, downloader: AssetDownloader, isPresented: Binding<Bool>, onPick: @escaping (String) -> Void) {
        self.siteIndex = siteIndex
        self.progressStore = progressStore
        self.downloader = downloader
        self._isPresented = isPresented
        self.onPick = onPick
        let active = siteIndex.books.first { $0.id == progressStore.activeBookId }
        self._subject = State(initialValue: active?.subject)
        self._selectedGrade = State(initialValue: active?.grade ?? max(1, progressStore.selectedGrade))
        self._schoolSystem = State(initialValue: active?.schoolSystem ?? "6-3")
        self._includeLegacy = State(initialValue: active?.supersededBy != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            DuoColors.darkBg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                        .padding(.top, 8)

                    Picker("学制", selection: $schoolSystem.withStudyFeedback) {
                        Text("六三制").tag("6-3")
                        Text("五四制").tag("5-4")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: schoolSystem) { _, value in
                        if value == "5-4" && selectedGrade > 5 { selectedGrade = 5 }
                    }
                    GradeShelfGrid(schoolSystem: schoolSystem, grade: $selectedGrade)
                    SubjectShelfTabs(books: booksForGrade, selection: $subject)
                    VStack(spacing: 12) {
                        ForEach(SubjectShelfTabs.visibleBooks(booksForGrade, selection: subject)) { book in
                            Button {
                                HapticEngine.shared.tap()
                                progressStore.setSelectedGrade(selectedGrade)
                                onPick(book.id)
                                isPresented = false
                            } label: {
                                bookCard(book)
                            }
                            .buttonStyle(OptionCardButtonStyle(state: progressStore.activeBookId == book.id ? .selected : .default))
                            .accessibilityAddTraits(progressStore.activeBookId == book.id ? .isSelected : [])
                            .accessibilityIdentifier("picker-book-\(book.id)")
                            if downloader.hasBookData(book.id) && !downloader.hasBookAudio(book.id) {
                                Button {
                                    downloadBook = book
                                } label: {
                                    Text(downloader.inFlight.contains(book.id) ? "查看进度" : "更新课本和音频")
                                        .duoFont(.body, weight: .bold)
                                        .foregroundStyle(DuoColors.linkInk)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(StudyPressStyle())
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
                    if gradeEditions.contains(where: { $0.supersededBy != nil }) {
                        Toggle("显示旧版教材", isOn: $includeLegacy.withStudyFeedback)
                            .tint(DuoColors.primary).duoFont(.body)
                            .foregroundStyle(DuoColors.ink)
                            .accessibilityHint("隐藏旧版教材仍会保留学习进度")
                    }
                }
                .frame(maxWidth: LearningLayout.contentWidth)
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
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

    private var gradeEditions: [Book] {
        siteIndex.books.filter { $0.grade == selectedGrade && ($0.schoolSystem ?? "6-3") == schoolSystem }
    }

    private var booksForGrade: [Book] {
        gradeEditions.filter { includeLegacy || $0.supersededBy == nil }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("切换课本")
                .duoFont(.heading, weight: .heavy)
                .foregroundStyle(DuoColors.ink)
            Spacer()
            DownloadEntryButton(compact: true)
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
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("book-picker-close")
        }
    }

    @ViewBuilder
    private func downloadStatusBadge(_ book: Book) -> some View {
        if let phase = downloader.phases[book.id] {
            Text("\(phase.rawValue) · \(Int((downloader.bookProgress[book.id] ?? 0) * 100))%")
                .duoFont(.caption).foregroundStyle(DuoColors.linkInk)
        } else if downloader.bookErrors[book.id] != nil {
            Text("需要重试").duoFont(.caption).foregroundStyle(DuoColors.errorInk)
        } else if downloader.hasBookData(book.id) {
            Text(downloader.isBookDownloaded(book.id) ? "已下载" : "可离线练习")
                .duoFont(.caption, weight: .bold)
                .foregroundStyle(DuoColors.successInk)
        } else if let entry = downloader.manifest?.books.first(where: { $0.bookId == book.id }) {
            let size = ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
            Label(size, systemImage: "arrow.down.circle")
                .duoFont(.caption, weight: .bold)
                .foregroundStyle(DuoColors.linkInk)
                .accessibilityLabel("需下载 \(size)")
        }
    }

    private func bookCard(_ book: Book) -> some View {
        let active = progressStore.activeBookId == book.id
        return HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize { TextbookSpine(book: book) }
            VStack(alignment: .leading, spacing: 5) {
                Text(book.fullName)
                    .duoFont(.subhead, weight: .bold)
                    .foregroundStyle(active ? DuoColors.linkInk : DuoColors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let edition = book.sourceEdition, !edition.isEmpty, !book.fullName.contains(edition) {
                    Text(edition).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                let layout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text("\(book.unitsCount) 单元 · \(book.lessonsCount) 课")
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.inkMuted)
                    downloadStatusBadge(book)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: active ? "checkmark.circle.fill" : "chevron.right")
                .font(.system(size: active ? 24 : 16, weight: .bold))
                .foregroundStyle(active ? DuoColors.linkInk : DuoColors.inkMuted)
        }
        .optionCard(state: active ? .selected : .default)
    }
}

/// Side activities use the same large, flat silhouettes as the tab bar.
struct TrailActivityIcon: View {
    enum Kind {
        case numbers, audio, story
    }
    let kind: Kind
    var size: CGFloat = 38

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: size / 38, y: size / 38)
            func fill(_ shape: Path, _ rgb: UInt32) {
                context.fill(shape, with: .color(Color(hex: rgb)))
            }
            func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat, _ rgb: UInt32) {
                fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), rgb)
            }
            switch kind {
            case .numbers:
                // Two rows of counting beads in a wooden frame.
                block(1, 4, 36, 30, 6, 0xD67A20)
                block(1, 2, 36, 30, 6, 0xFFB51D)
                block(5, 6, 28, 22, 3, 0xFFF6D9)
                for (row, xPositions) in [[6, 13, 26], [6, 19, 26]].enumerated() {
                    let y = 8 + row * 10
                    block(5, y + 3, 28, 2, 1, 0xD9A04A)
                    for x in xPositions { block(x, y, 6, 8, 3, row == 0 ? 0xFF5968 : 0x1CB0F6) }
                }
            case .audio:
                var headband = Path()
                headband.addArc(center: CGPoint(x: 19, y: 18), radius: 14, startAngle: .degrees(180),
                                endAngle: .degrees(360), clockwise: false)
                context.stroke(headband, with: .color(Color(hex: 0x1971CD)), lineWidth: 5)
                for x in [1, 27] {
                    block(x, 16, 10, 17, 5, 0x167DD2)
                    block(x, 15, 10, 15, 5, 0x28C6FF)
                }
                for (x, h) in [(14, 8), (18, 16), (22, 10)] { block(x, 23 - h/2, 3, h, 1.5, 0x1CB0F6) }
            case .story:
                // Bookmark and star on a storybook.
                block(4, 2, 30, 34, 5, 0x8150CD)
                block(7, 26, 27, 7, 3, 0xF7EFFF)
                block(4, 1, 30, 27, 5, 0xB875F6)
                block(9, 2, 2, 25, 1, 0x935DE6)
                block(23, 29, 5, 9, 1, 0xFF6F89)
                var star = Path()
                let points = (0..<10).map { index -> CGPoint in
                    let angle = CGFloat(index) * .pi / 5
                    let r: CGFloat = index.isMultiple(of: 2) ? 9 : 4.8
                    return CGPoint(x: 22 + sin(angle)*r, y: 14 - cos(angle)*r)
                }
                star.addLines(points)
                star.closeSubpath()
                fill(star, 0xFFF490)
            }
        }
        .frame(width: size, height: size)
        .frame(width: size + 16, height: size + 16)
        .contentShape(Rectangle())
    }
}
