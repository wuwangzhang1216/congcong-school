import SwiftUI
import Combine

/// A single navigation stack survives rotation, Stage Manager resizing and
/// the transition between a sidebar and compact navigation.
struct MainShell: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    let siteIndex: SiteIndex?

    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [AppRoute] = []
    @State private var activeTab: AppTab = .learn
    @ObservedObject private var notices = NotificationService.shared
    @State private var showRelease = false
    #if DEBUG
    @State private var didPrepareUITestSurface = false
    #endif

    var body: some View {
        Group {
            if progressStore.hasCompletedOnboarding, let siteIndex {
                workspace(siteIndex)
                    .onReceive(NotificationCenter.default.publisher(for: .reviewReturnToLearning)) { _ in
                        selectTab(.learn)
                    }
            } else {
                OnboardingView(progressStore: progressStore, siteIndex: siteIndex,
                               onDone: prepareFirstLesson)
            }
        }
        .onChange(of: path) { _, routes in
            switch routes.last {
            case .quests: selectTab(.quests)
            case .shop: selectTab(.shop)
            case .review: selectTab(.review)
            default: break
            }
        }
        .task { prepareUITestSurface() }
        .task(id: requestedDestination) {
            guard let destination = requestedDestination else { return }
            notices.openLearningRequested = false
            notices.openUpdateRequested = false
            // A deep link must never discard a child's in-flight answer.
            guard !hideTabBar else { return }
            switch destination {
            case .update: showRelease = true
            case .learn:
                selectTab(.learn)
                guard let book = progressStore.activeBookId, downloader.hasBookData(book),
                      progressStore.hearts > 0, progressStore.pendingDailyReward == nil,
                      progressStore.pendingLeagueResult == nil,
                      let outline = try? DataLoader.shared.loadOutline(bookId: book) else { return }
                let nodes = PathNodeBuilder.nodes(bookId: book, lessons: outline.pathLessonMetas(bookId: book),
                                                 progressStore: progressStore, examSlots: outline.examSlots(bookId: book))
                guard let node = nodes.first(where: { $0.kind == .lesson && $0.status == .current }),
                      DataLoader.shared.lessonExists(bookId: book, lessonId: node.id) else { return }
                path = [progressStore.activeSession(for: node.id) != nil
                        ? .resumeLesson(bookId: book, lessonId: node.id)
                        : .lesson(bookId: book, lessonId: node.id)]
            }
        }
        .sheet(isPresented: $showRelease) { ReleaseNoticeSheet() }
        .task(id: iconMood) {
            guard let mood = iconMood else { return }
            // UIKit presents a system alert. Wait for navigation to settle
            // and cancel if a lesson or another modal opens in the meantime.
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            guard !Task.isCancelled, iconMood == mood else { return }
            await PandaIconController.shared.sync(mood)
        }
    }

    private var requestedDestination: LearningDestination? {
        guard scenePhase == .active, siteIndex != nil, progressStore.pendingCloudRestore == nil else { return nil }
        if notices.openUpdateRequested { return .update }
        guard progressStore.hasCompletedOnboarding else { return nil }
        return notices.openLearningRequested ? .learn : nil
    }

    private var iconMood: PandaMood? {
        guard !StudyAutomation.active || (StudyAutomation.canChangeIcon &&
            ProcessInfo.processInfo.arguments.contains("-uitest-auto-icon")) else { return nil }
        guard scenePhase == .active, siteIndex != nil, path.isEmpty, requestedDestination == nil, !showRelease,
              progressStore.hasCompletedOnboarding, progressStore.pendingCloudRestore == nil,
              progressStore.pendingDailyReward == nil, progressStore.pendingLeagueResult == nil else { return nil }
        return progressStore.pandaGreeting.mood
    }

    private func workspace(_ siteIndex: SiteIndex) -> some View {
        GeometryReader { window in
            let wide = window.size.width >= 850
            HStack(spacing: 0) {
                if wide && !hideTabBar {
                    sidebar
                        .frame(width: min(258, window.size.width * 0.23))
                    Rectangle().fill(DuoColors.border).frame(width: 1).ignoresSafeArea()
                }
                VStack(spacing: 0) {
                    NavigationStack(path: $path) {
                        tabRoot(siteIndex)
                            .navigationDestination(for: AppRoute.self) { route in
                                RouteView(route: route, progressStore: progressStore, downloader: downloader,
                                          siteIndex: siteIndex, path: $path)
                            }
                    }
                    if !wide && !hideTabBar {
                        BottomTabBar(activeTab: Binding(get: { activeTab }, set: selectTab),
                                     progressStore: progressStore)
                    }
                }
            }
            .background(DuoColors.bg.ignoresSafeArea())
        }
    }

    /// Resolve the initial route before mounting the navigation stack. A cloud
    /// restore bypasses onboarding and never invokes this callback. An offline
    /// book without lesson files opens on the home download card instead.
    private func prepareFirstLesson() {
        guard progressStore.pendingCloudRestore == nil,
              progressStore.totalCompletedLessons == 0, progressStore.progress.xp == 0,
              let bookId = progressStore.activeBookId, downloader.hasBookData(bookId),
              let outline = try? DataLoader.shared.loadOutline(bookId: bookId),
              let first = outline.pathLessonMetas(bookId: bookId).first,
              DataLoader.shared.lessonExists(bookId: bookId, lessonId: first.id)
        else { return }
        path = [.lesson(bookId: bookId, lessonId: first.id)]
    }

    /// Whether the tab bar should be hidden (immersive screens).
    private var hideTabBar: Bool {
        guard let last = path.last else { return false }
        switch last {
        case .lesson, .resumeLesson, .lessonResult, .reviewRunner, .focusReview, .storyReader, .passageReader,
             .guide, .jumpTest:
            return true
        default:
            return false
        }
    }

    private func selectTab(_ tab: AppTab) {
        path.removeAll()
        activeTab = tab
    }

    @ViewBuilder
    private func tabRoot(_ siteIndex: SiteIndex) -> some View {
        switch activeTab {
        case .learn:
            HomeView(
                progressStore: progressStore,
                downloader: downloader,
                siteIndex: siteIndex,
                path: $path
            )
        case .quests:
            DailyQuestsCard(progressStore: progressStore)
        case .league:
            LeagueView(progressStore: progressStore, onContinueLearning: { selectTab(.learn) })
        case .review:
            ReviewView(progressStore: progressStore, path: $path, onContinueLearning: { selectTab(.learn) })
        case .shop:
            ShopView(progressStore: progressStore)
        case .profile:
            ProfileView(progressStore: progressStore, path: $path)
        }
    }

    // MARK: - Wide window navigation

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                MascotView(mood: .wave, size: 52).accessibilityHidden(true)
                Text("聪聪学堂").duoFont(.heading, weight: .heavy)
                    .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
            }
            .padding(16)
            List {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    let selected = activeTab == tab && !isLibraryRoute
                    sidebarRow(tab.label, id: tab == .learn ? "home" : tab.rawValue,
                               icon: tab.icon, selected: selected,
                               badge: tab.badge(in: progressStore)) {
                        selectTab(tab)
                    }
                }
                sidebarRow("成就墙", id: "achievements", icon: .star,
                           selected: path.first == .achievements) {
                    activeTab = .profile
                    path = [.achievements]
                }
                Text("课本书架").duoFont(.caption, weight: .bold)
                    .foregroundStyle(DuoColors.inkMuted).accessibilityAddTraits(.isHeader)
                    .padding(.leading, 16).padding(.top, 18)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 10) {
                    ForEach(1...6, id: \.self) { grade in
                        gradeShortcut(grade)
                    }
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 16, trailing: 12))
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(DuoColors.bg)
    }

    private func gradeShortcut(_ grade: Int) -> some View {
        let selected = path.first == .bookList(grade: grade)
        return Button {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            activeTab = .learn
            path = [.bookList(grade: grade)]
        } label: {
            Text("\(grade) 年级")
                .duoFont(.body, weight: .bold)
                .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? DuoColors.selectedFill : DuoColors.surface, in: .rect(cornerRadius: Radius.control))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.control)
                        .strokeBorder(selected ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2)
                }
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityIdentifier("sidebar-grade-\(grade)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var isLibraryRoute: Bool {
        switch path.first {
        case .bookList, .achievements: return true
        default: return false
        }
    }

    private func sidebarRow(_ label: String, id: String, icon: StudyIcon.Kind,
                            selected: Bool, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            action()
        } label: {
            HStack(spacing: 14) {
                StudyIcon(icon, size: 33)
                    .frame(width: 34)
                Text(label).duoFont(.button)
                    .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
                Spacer(minLength: 0)
                if let badge { NavigationBadge(text: badge) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 52)
            .background(selected ? DuoColors.selectedFill : .clear, in: .rect(cornerRadius: Radius.card))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: Radius.card)
                        .strokeBorder(DuoColors.selectedBorder, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityIdentifier("sidebar-\(id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
        .listRowBackground(Color.clear)
    }

    /// Deterministic audit entry points reuse real bundled lessons and store
    /// operations. They are absent from release builds and never change an
    /// ordinary user's launch or saved progress.
    private func prepareUITestSurface() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uitest"), !didPrepareUITestSurface else { return }
        didPrepareUITestSurface = true
        let bookId = progressStore.activeBookId ?? "g1up"
        if args.contains("-uitest-earned"), let outline = try? DataLoader.shared.loadOutline(bookId: bookId) {
            // Twelve real lessons reach the first five-lesson chest slot in
            // the bundled edition, as well as unlocking the league.
            for meta in outline.pathLessonMetas(bookId: bookId).prefix(12) {
                if let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: meta.id) {
                    progressStore.completeLesson(lessonId: lesson.id, correctCount: lesson.questions.count, questionCount: lesson.questions.count)
                }
            }
        }
        guard let flag = args.firstIndex(of: "-uitest-route"), args.indices.contains(flag + 1) else { return }
        switch args[flag + 1] {
        case "ux-variant", "ux-report":
            guard let lesson = try? DataLoader.shared.loadLesson(bookId: "g1up-2026", lessonId: "g1up-2026-u3-kp2"),
                  let question = lesson.questions.first else { return }
            let report = args[flag + 1] == "ux-report"
            if report {
                progressStore.completeLesson(lessonId: lesson.id, correctCount: lesson.questions.count - 1,
                                             questionCount: lesson.questions.count, assessed: lesson.questions, missed: [question.id])
            }
            progressStore.recordMistake(lessonId: lesson.id, lessonTitle: lesson.title, question: question)
            activeTab = report ? .profile : .review
        case "ux-guided":
            path = [.lesson(bookId: "g1up-2026", lessonId: "g1up-2026-u3-kp2")]
        case "ux-challenge":
            path = [.lesson(bookId: "g1up-2026", lessonId: "g1up-2026-u1-exam")]
        case "ux-rhythm":
            path = [.lesson(bookId: "g1up-2026", lessonId: "uitest-rhythm")]
        case "ux-wall": path = [.achievements]
        case "ux-shop": activeTab = .shop
        case "math-floor", "math-split", "math-house", "math-count", "ux-direction", "ux-punctuation", "ux-tile", "ux-order", "ux-match", "ux-type", "ux-verdict", "ux-problem", "ux-number", "ux-place", "ux-spell", "ux-sums", "ux-listen", "ux-cloze", "ux-compare", "ux-recall":
            let example: (QuestionType, String, [String], String)
            switch args[flag + 1] {
            // Keep counting distinct from choosing a quantity. The counters
            // are an odd-ID practice mode and depend on numeric options.
            case "math-count": example = (.choice, "数一数：★ ★ ★，有几颗星星？", ["2", "3", "4"], "B")
            // The current starter books no longer include a four-floor choice
            // or a bead partition. Exercise both renderers with explicit UI
            // fixtures so a textbook revision cannot silently switch tools.
            case "math-floor": example = (.choice, "教学楼有四层。读书室在一层的上一层，它在第几层？", ["第2层", "第1层", "第3层", "第4层"], "A")
            case "math-split": example = (.calculation, "5 可以分成 1 和 □。", [], "4")
            // The new edition mentions a roof only in a true/false prompt.
            // Use an explicit four-piece puzzle for the drag and tap UI tests.
            case "math-house": example = (.choice, "给小房子拼一个三角形的屋顶。", ["蓝色正方形", "绿色圆形", "黄色长方形", "红色三角形"], "D")
            case "ux-direction": example = (.choice, "小安面向东方，他的右手指向哪边？", ["东", "西", "北", "南"], "南")
            case "ux-punctuation": example = (.choice, "“明天我们还要去公园吗（）”括号里应填什么标点？", ["。", "，", "？", "！"], "？")
            case "ux-tile": example = (.choice, "猜字谜：“两个月亮一起挂”。谜底是哪个字？", ["朋","明","月","星"], "朋")
            case "ux-recall": example = (.choice, "小林有 24 本书，又买了 8 本。一共有多少本书？", ["16", "30", "32", "34"], "C")
            case "ux-compare": example = (.choice, "在3○4中，○里填哪个符号，能正确表示大小关系？", ["=", "<", ">", "+"], "<")
            case "ux-place": example = (.calculation, "21 + 11 = □", [], "32")
            case "ux-sums": example = (.calculation, "3 + 4 = □", [], "7")
            case "ux-spell": example = (.fillBlankText, "用英语写出“苹果”。", [], "apple")
            case "ux-listen": example = (.matching, "给每个英文单词找到中文意思。", ["apple", "duck", "cat", "小猫", "苹果", "鸭子"], "A-2,B-3,C-1")
            case "ux-cloze": example = (.choice, "The birds ___ in the sky.", ["fly", "flies", "flying"], "fly")
            case "ux-order": example = (.wordOrder, "把词语排成一句通顺的话。", ["在", "小鸟", "唱歌", "树上"], "小鸟,在,树上,唱歌")
            case "ux-match": example = (.matching, "找出意思相反的词。", ["大", "长", "高", "矮", "小", "短"], "A-2,B-3,C-1")
            case "ux-type": example = (.fillBlankText, "春眠不觉晓，处处闻（ ）。", [], "啼鸟")
            case "ux-problem": example = (.wordProblem, "有 12 支铅笔，平均分给 3 人，每人几支？", [], "4")
            case "ux-number": example = (.fillBlank, "比 32 大 1 的数是（ ）。", [], "33")
            default: example = (.trueFalse, "三角形有三条边。", [], "对")
            }
            let q = Question(id: ["ux-number", "math-count"].contains(args[flag + 1]) ? 3 : 2, type: example.0, score: 1, difficulty: 1, knowledgePoint: "练习",
                             question: example.1, options: example.2, answer: example.3, explanation: "", audio: nil)
            path = [.focusReview([SRS.newEntry(lessonId: "ux-fixture", question: q)])]
        case "math-track":
            let unit = "u5-kp1"
            let book = "g1up-2026"
            guard let lesson = try? DataLoader.shared.loadLesson(bookId: book, lessonId: "\(book)-\(unit)"),
                  let question = lesson.questions.first(where: { $0.type == .calculation }) else { return }
            progressStore.recordMistake(lessonId: lesson.id, lessonTitle: lesson.title, question: question)
            path = [.focusReview([SRS.newEntry(lessonId: lesson.id, question: question)])]
        case "guide": path = [.guide(bookId: bookId, unitNumber: 1)]
        case "jump": path = [.jumpTest(bookId: bookId, unitNumber: 2)]
        case "books": path = [.bookList(grade: 1)]
        case "book": path = [.bookDetail(bookId: bookId)]
        case "league": activeTab = .league
        case "review", "review-direct", "review-map", "result", "result-unit-end", "result-book-end":
            guard let outline = try? DataLoader.shared.loadOutline(bookId: bookId) else { return }
            let rows = outline.pathLessonMetas(bookId: bookId)
            let route = args[flag + 1]
            let prefix = route == "result-book-end" ? rows[...] :
                route == "result-unit-end" ? rows.prefix(while: { $0.unitNumber == rows.first?.unitNumber }) :
                rows.prefix(1)
            for row in prefix.dropLast() {
                progressStore.completeLesson(lessonId: row.id, correctCount: 1, questionCount: 1)
            }
            guard let last = prefix.last,
                  let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: last.id) else { return }
            if args[flag + 1].hasPrefix("review"), let question = lesson.questions.first {
                progressStore.recordMistake(lessonId: lesson.id, lessonTitle: lesson.title, question: question)
                if args[flag + 1] == "review-direct" {
                    path = [.reviewRunner]
                } else if args[flag + 1] != "review-map" {
                    activeTab = .review
                }
            } else {
                let outcome = progressStore.completeLesson(lessonId: lesson.id, correctCount: lesson.questions.count, questionCount: lesson.questions.count)
                path = [.lessonResult(LessonRunResult(bookId: bookId, lessonId: lesson.id, lessonTitle: lesson.title,
                                                    questionCount: lesson.questions.count, correctCount: lesson.questions.count, outcome: outcome))]
            }
        default: break
        }
        #endif
    }
}

/// Extracted from RootView so both compact and regular layouts can reuse it.
struct RouteView: View {
    let route: AppRoute
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    let siteIndex: SiteIndex
    @Binding var path: [AppRoute]

    var body: some View {
        switch route {
        case .bookList(let grade):
            BookListView(grade: grade, siteIndex: siteIndex, path: $path)
        case .bookDetail(let bookId):
            BookDetailView(
                bookId: bookId,
                stageLabel: siteIndex.books.first(where: { $0.id == bookId })?.pathStageLabel,
                progressStore: progressStore,
                downloader: downloader,
                path: $path
            )
        case .lesson(let bookId, let lessonId), .resumeLesson(let bookId, let lessonId):
            LessonRunnerView(
                bookId: bookId,
                lessonId: lessonId,
                progressStore: progressStore,
                path: $path,
                resumesDirectly: route == .resumeLesson(bookId: bookId, lessonId: lessonId)
            )
        case .lessonResult(let result):
            LessonResultView(
                result: result,
                progressStore: progressStore,
                path: $path
            )
        case .review:
            ReviewView(progressStore: progressStore, path: $path)
        case .focusReview(let entries):
            MistakeReviewRunnerView(progressStore: progressStore, path: $path, focus: entries)
        case .reviewRunner:
            MistakeReviewRunnerView(progressStore: progressStore, path: $path)
        case .achievements:
            AchievementsView(progressStore: progressStore)
        case .stories(let bookId):
            StoryListView(bookId: bookId, path: $path)
        case .storyReader(let bookId, let storyId):
            StoryReaderView(bookId: bookId, storyId: storyId)
        case .reading(let bookId):
            PassageListView(bookId: bookId, path: $path)
        case .passageReader(let bookId, let passageId):
            PassageReaderView(bookId: bookId, passageId: passageId)
        case .shop:
            ShopView(progressStore: progressStore)
        case .quests:
            DailyQuestsCard(progressStore: progressStore)
        case .settings:
            SettingsView(progressStore: progressStore)
        case .guide(let bookId, let unitNumber):
            UnitGuideView(bookId: bookId, unitNumber: unitNumber)
        case .jumpTest(let bookId, let unitNumber):
            JumpTestView(
                bookId: bookId,
                unitNumber: unitNumber,
                progressStore: progressStore,
                path: $path
            )
        }
    }
}
