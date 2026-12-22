import SwiftUI

/// A single navigation stack survives rotation, Stage Manager resizing and
/// the transition between a sidebar and compact navigation.
struct MainShell: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    let siteIndex: SiteIndex

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [AppRoute] = []
    @State private var activeTab: AppTab = .learn
    /// 聪聪's "我们马上开始第一课！" toast shown right after onboarding.
    @State private var showFirstLessonToast = false
    /// 自动进第一课只允许发生一次（iosretention-3），避免任何重复推进。
    @State private var didAutoStartFirstLesson = false
    #if DEBUG
    @State private var didPrepareUITestSurface = false
    #endif

    var body: some View {
        Group {
            if progressStore.hasCompletedOnboarding {
                workspace
            } else {
                // Avoid mounting an accessible UIKit list or presenting a
                // daily reward behind the first-run experience on iPad.
                DuoColors.bg.ignoresSafeArea()
            }
        }
        .onChange(of: path) { _, routes in
            switch routes.last {
            case .profile: selectTab(.profile)
            case .shop: selectTab(.shop)
            case .review: selectTab(.review)
            default: break
            }
        }
        .task { prepareUITestSurface() }
        // 立刻进第一课 (ios-retention-11): the moment onboarding completes,
        // push the learner straight into lesson one — no empty home screen
        // between "I committed to a goal" and "I'm learning".
        .onChange(of: progressStore.hasCompletedOnboarding) { _, done in
            if done, isBrandNewLearner { startFirstLessonAfterOnboarding() }
        }
        .overlay(alignment: .top) {
            if showFirstLessonToast {
                firstLessonToast
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
    }

    private var workspace: some View {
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
                        tabRoot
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

    // MARK: - Post-onboarding first lesson (ios-retention-11)

    /// `hasCompletedOnboarding` 变真有两条路：真的走完新手引导，以及
    /// `acceptCloudRestore()` 里「恢复存档的老学员不用再走引导」（iosretention-3）。
    /// 只有前者该被推进第一课 —— 带着一身进度回来的孩子被塞进第一课，
    /// 既莫名其妙又会盖掉他真正的进度页。
    ///
    /// 判据用「一点进度都没有」：云端恢复提示本身就要求备份里
    /// `completedLessons` 非空或 `xp > 0`（见 `checkCloudRestoreOffer`），
    /// 所以恢复完成时这两项必有其一不为零，恒被挡在门外。
    private var isBrandNewLearner: Bool {
        progressStore.totalCompletedLessons == 0 && progressStore.progress.xp == 0
    }

    /// Resolve the active book's very first path lesson and push it. If the
    /// book isn't downloaded yet (outline load throws) we simply stay on the
    /// home screen, where the download card takes over.
    private func startFirstLessonAfterOnboarding() {
        guard !didAutoStartFirstLesson else { return }
        guard
            let bookId = progressStore.activeBookId,
            let outline = try? DataLoader.shared.loadOutline(bookId: bookId),
            let first = outline.pathLessonMetas(bookId: bookId).first
        else { return }

        didAutoStartFirstLesson = true
        activeTab = .learn
        withAnimation(reduceMotion ? nil : Motion.bounce) { showFirstLessonToast = true }
        // Let the onboarding fade + toast land, then push the lesson.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard activeTab == .learn, path.isEmpty, progressStore.activeBookId == bookId,
                  progressStore.hasCompletedOnboarding, isBrandNewLearner else { return }
            showFirstLessonToast = false
            path.append(.lesson(bookId: bookId, lessonId: first.id))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { showFirstLessonToast = false }
        }
    }

    private var firstLessonToast: some View {
        HStack(spacing: 10) {
            MascotView(mood: .cheer, size: 52, reactTo: .correct)
            Text("我们马上开始第一课！")
                .duoFont(.subhead)
                .foregroundStyle(DuoColors.ink)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(DuoColors.surface, in: .capsule)
        .overlay { Capsule().strokeBorder(DuoColors.border, lineWidth: 2) }
        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
        .padding(.top, 8)
        .allowsHitTesting(false)
        .accessibilityIdentifier("first-lesson-toast")
    }

    /// Whether the tab bar should be hidden (immersive screens).
    private var hideTabBar: Bool {
        guard let last = path.last else { return false }
        switch last {
        case .lesson, .lessonResult, .reviewRunner, .focusReview, .storyReader, .passageReader,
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
    private var tabRoot: some View {
        switch activeTab {
        case .learn:
            HomeView(
                progressStore: progressStore,
                downloader: downloader,
                siteIndex: siteIndex,
                path: $path
            )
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
                ForEach(1...6, id: \.self) { grade in
                    sidebarRow("\(grade) 年级", id: "grade-\(grade)", icon: .book, grade: grade,
                               selected: path.first == .bookList(grade: grade)) {
                        activeTab = .learn
                        path = [.bookList(grade: grade)]
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(DuoColors.bg)
    }

    private var isLibraryRoute: Bool {
        switch path.first {
        case .bookList, .achievements: return true
        default: return false
        }
    }

    private func sidebarRow(_ label: String, id: String, icon: StudyIcon.Kind, grade: Int? = nil,
                            selected: Bool, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                StudyIcon(icon, size: grade == nil ? 33 : 26)
                    .hueRotation(.degrees(Double(grade ?? 1) * 45 - 45))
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
        .buttonStyle(.plain)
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
        case "math-split", "math-track", "math-house", "math-count":
            let target = args[flag + 1]
            let unit = target == "math-count" ? "u1-kp1" : target == "math-split" ? "u1-kp4" : target == "math-track" ? "u5-kp1" : "u101-kp2"
            let book = "g1up-2026"
            guard let lesson = try? DataLoader.shared.loadLesson(bookId: book, lessonId: "\(book)-\(unit)"),
                  let question = lesson.questions.first(where: {
                      target == "math-count" ? CountingBoard.parse($0.question) != nil :
                      target == "math-house" ? $0.question.contains("屋顶") : $0.type == .calculation
                  }) else { return }
            progressStore.recordMistake(lessonId: lesson.id, lessonTitle: lesson.title, question: question)
            path = [.focusReview([SRS.newEntry(lessonId: lesson.id, question: question)])]
        case "guide": path = [.guide(bookId: bookId, unitNumber: 1)]
        case "jump": path = [.jumpTest(bookId: bookId, unitNumber: 2)]
        case "books": path = [.bookList(grade: 1)]
        case "book": path = [.bookDetail(bookId: bookId)]
        case "league": activeTab = .league
        case "review", "review-direct", "review-map", "result":
            guard let outline = try? DataLoader.shared.loadOutline(bookId: bookId),
                  let first = outline.pathLessonMetas(bookId: bookId).first,
                  let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: first.id) else { return }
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
                progressStore: progressStore,
                downloader: downloader,
                path: $path
            )
        case .lesson(let bookId, let lessonId):
            LessonRunnerView(
                bookId: bookId,
                lessonId: lessonId,
                progressStore: progressStore,
                path: $path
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
        case .profile:
            ProfileView(progressStore: progressStore, path: $path)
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
