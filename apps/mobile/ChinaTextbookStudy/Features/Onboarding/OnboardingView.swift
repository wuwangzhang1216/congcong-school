import SwiftUI

/// Four small decisions, one stable action area, and an explicit opt-in to reminders.
struct OnboardingView: View {
    @ObservedObject var progressStore: ProgressStore
    let siteIndex: SiteIndex?
    let onDone: () -> Void

    @State private var step = 0
    @Namespace private var mascotJourney
    @State private var welcomed = false
    @State private var selectedGrade = 1
    @State private var subject: SubjectId?
    @State private var showGoalDetails = false
    @State private var selectedBookId: String?
    @State private var schoolSystem = "6-3"
    @State private var selectedGoal = 50
    @State private var requestingAuth = false
    @State private var showReminderApproval = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var downloader = AssetDownloader.shared
    private let goals: [(xp: Int, icon: StudyIcon.Kind)] = [
        (20, .star), (50, .bolt), (100, .flame), (200, .trophy)
    ]

    private var booksForGrade: [Book] {
        (siteIndex?.books ?? []).filter { $0.grade == selectedGrade && ($0.schoolSystem ?? "6-3") == schoolSystem && $0.supersededBy == nil }
    }
    private var needsDownload: Bool {
        guard let id = selectedBookId else { return false }
        return !downloader.hasBookData(id)
    }

    var body: some View {
        VStack(spacing: 0) {
            if step > 0 {
                HStack(spacing: 14) {
                    Button {
                        withAnimation(reduceMotion ? nil : Motion.press) { step = max(0, step - 1) }
                    } label: {
                        Image(systemName: "arrow.left").font(.system(size: 20, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(StudyPressStyle())
                    .foregroundStyle(DuoColors.inkMuted)
                    .disabled(requestingAuth)
                    .accessibilityLabel("上一步")
                    StyledProgressBar(progress: Double(step) / 3, height: 14)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("学习设置，共 3 步，第 \(step) 步")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: LearningLayout.contentWidth)
            }
            GeometryReader { window in
                let wide = window.size.width > 760 && !typeSize.isAccessibilitySize
                ScrollView {
                    Group {
                        switch step {
                        case 0: greeting(size: window.size)
                        case 1: bookSelection(wide: wide)
                        case 2: goalSelection(roomy: window.size.height > 640)
                        default: notificationPrimer
                        }
                    }
                    .frame(maxWidth: wide && step == 1 ? 820 : 600)
                    .frame(minHeight: max(0, window.size.height - 40), alignment: step == 1 || step == 2 ? .top : .center)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(step)
                .transition(.opacity)
            }
            footer
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .onChange(of: selectedGrade) { _, _ in selectedBookId = nil; subject = nil }
        .parentalApproval(isPresented: $showReminderApproval, reason: "开启学习提醒前，请家长确认。提醒只由这台设备发送，可以随时关闭。", onApprove: requestReminder)
    }

    private func greeting(size: CGSize) -> some View {
        let side = min(388, size.width * 0.82, size.height * 0.54)
        // Start at the launch storyboard’s 132 pt size. Only the first
        // entrance moves. Back navigation keeps its own shared transition.
        let arrived = welcomed || reduceMotion
        return VStack(spacing: size.height < 610 ? 14 : 24) {
            Text("聪聪学堂").duoFont(.heading, weight: .heavy)
                .tracking(3).foregroundStyle(DuoColors.successInk)
                .opacity(arrived ? 1 : 0)
                .offset(y: arrived ? 0 : 10)
                .animation(reduceMotion ? nil : Motion.reveal.delay(0.10), value: arrived)
            ZStack {
                ZStack {
                    Circle().fill(LinearGradient(colors: [DuoColors.secondary.opacity(0.16), .clear],
                                                 startPoint: .top, endPoint: .bottom))
                    BambooIsland()
                }
                .opacity(arrived ? 1 : 0)
                .scaleEffect(arrived ? 1 : 0.82)
                MascotView(mood: .wave, size: side * 0.76, allowsTap: true)
                    .matchedGeometryEffect(id: "host", in: mascotJourney)
                    .scaleEffect(arrived ? 1 : 132 / max(1, side * 0.76))
                    .offset(y: arrived ? -side * 0.08 : side * 0.27)
            }
            .frame(width: side, height: side)
            Text("你好，我是聪聪！").duoFont(.title, weight: .heavy)
                .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                .opacity(arrived ? 1 : 0)
                .offset(y: arrived ? 0 : 14)
                .animation(reduceMotion ? nil : Motion.reveal.delay(0.16), value: arrived)
        }
        .multilineTextAlignment(.center)
        .onAppear {
            guard !welcomed else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.82)) {
                welcomed = true
            }
        }
    }

    private func setupHeading(_ title: String, mood: MascotMood) -> some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                MascotView(mood: mood, size: 78, focus: step == 1 && selectedBookId != nil ? 0.6 : nil)
                    .matchedGeometryEffect(id: "host", in: mascotJourney)
                    .accessibilityHidden(true)
            }
            Text(title).duoFont(.heading, weight: .heavy)
                .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background {
                    if !typeSize.isAccessibilitySize {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(DuoColors.surface)
                            .overlay { RoundedRectangle(cornerRadius: 3).stroke(DuoColors.border, lineWidth: 2) }
                            .frame(width: 15, height: 15).rotationEffect(.degrees(45))
                            .offset(x: -7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card)
                        .strokeBorder(DuoColors.border, lineWidth: 2)
                        .overlay(alignment: .leading) {
                            if !typeSize.isAccessibilitySize {
                                Rectangle().fill(DuoColors.surface).frame(width: 5, height: 16)
                            }
                        }
                }
        }
    }

    private func bookSelection(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            setupHeading("你用哪本课本？", mood: .wave)
            // The common school system is already selected. Keep switching
            // available without presenting a second row of competing choices.
            HStack {
                Text("年级")
                    .duoFont(.body, weight: .heavy)
                    .foregroundStyle(DuoColors.ink)
                Spacer(minLength: 4)
                Menu {
                    Picker("小学学制", selection: $schoolSystem.withStudyFeedback) {
                        Text("小学 6 年 · 六三制").tag("6-3")
                        Text("小学 5 年 · 五四制").tag("5-4")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(schoolSystem == "6-3" ? "六三制" : "五四制")
                            .duoFont(.body, weight: .bold)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("onboarding-school-system")
                .onChange(of: schoolSystem) { _, system in
                    selectedBookId = nil
                    subject = nil
                    if system == "5-4" { selectedGrade = min(selectedGrade, 5) }
                }
            }
            GradeShelfGrid(schoolSystem: schoolSystem, grade: $selectedGrade)
            if siteIndex == nil {
                HStack(spacing: 10) {
                    ProgressView().tint(DuoColors.secondary)
                    Text("正在准备课本和语音").duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else if booksForGrade.isEmpty {
                Text("这个年级暂无课本，可以先选其他年级。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            } else {
                SubjectShelfTabs(books: booksForGrade, selection: $subject)
                    .onChange(of: subject) { _, _ in selectedBookId = nil }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: wide ? 2 : 1), spacing: 12) {
                    ForEach(SubjectShelfTabs.visibleBooks(booksForGrade, selection: subject)) { book in
                        bookRow(book)
                    }
                }
            }
        }
    }

    private func bookRow(_ book: Book) -> some View {
        let selected = selectedBookId == book.id
        let state: OptionCardState = selected ? .selected : .default
        return Button {
            HapticEngine.shared.tap()
            selectedBookId = book.id
        } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize { TextbookSpine(book: book) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(book.fullName).duoFont(.body, weight: .bold)
                        .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
                        .multilineTextAlignment(.leading)
                    if let edition = book.sourceEdition, !edition.isEmpty, !book.fullName.contains(edition) {
                        Text(edition).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    Text(availability(book))
                        .duoFont(.caption, weight: .semibold)
                        .foregroundStyle(downloader.hasBookData(book.id) ? DuoColors.successInk : DuoColors.inkMuted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                selectionMark(selected)
            }
            .optionCard(state: state)
        }
        .buttonStyle(OptionCardButtonStyle(state: state))
        .accessibilityIdentifier("onboarding-book-\(book.id)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func selectionMark(_ selected: Bool) -> some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.border)
            .scaleEffect(selected ? 1.05 : 0.90)
            .animation(reduceMotion ? nil : Motion.bounce, value: selected)
            .accessibilityHidden(true)
    }

    private func availability(_ book: Book) -> String {
        if downloader.isBookDownloaded(book.id) { return "可离线学习" }
        if downloader.hasBookData(book.id) { return "可离线练习 · 待更新" }
        guard let entry = downloader.manifest?.books.first(where: { $0.bookId == book.id }) else {
            return "需联网下载"
        }
        let size = ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
        return "需下载 " + size
    }

    private func goalSelection(roomy: Bool) -> some View {
        let weekend = Economy.isWeekend()
        let base = DailyGoalEstimate.xpPerAnswer(weekend: false)
        let bonus = DailyGoalEstimate.xpPerAnswer(weekend: true)
        return VStack(spacing: roomy ? 20 : 12) {
            setupHeading("每天想练多少题？", mood: .proud)
            ForEach(goals, id: \.xp) { goal in
                let selected = goal.xp == selectedGoal
                Button {
                    HapticEngine.shared.tap()
                    selectedGoal = goal.xp
                } label: {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize { StudyIcon(goal.icon, size: 34) }
                        let goalLayout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        goalLayout {
                            Text("约答对 \(DailyGoalEstimate(goal: goal.xp).questions(weekend: weekend)) 题")
                                .duoFont(.subhead, weight: .heavy)
                                .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(goal.xp) XP").duoNumeral(.body)
                                .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.inkMuted)
                                .accessibilityHidden(true)
                        }
                        selectionMark(selected)
                    }
                    .padding(.vertical, roomy ? 7 : 0)
                    .optionCard(state: selected ? .selected : .default)
                }
                .buttonStyle(OptionCardButtonStyle(state: selected ? .selected : .default))
                .accessibilityIdentifier("onboarding-goal-\(goal.xp)")
                .accessibilityValue("\(goal.xp) XP")
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            DisclosureGroup(isExpanded: $showGoalDetails) {
                Text("你选的目标是每天 \(selectedGoal) XP。首次答对一题平日得 \(base) XP，周末得 \(bonus) XP。点首页的闪电可以改目标。")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 6)
            } label: {
                Text("每日目标怎么算？")
                    .duoFont(.body, weight: .bold).frame(minHeight: 44)
            }
            .foregroundStyle(DuoColors.linkInk)
            .tint(DuoColors.linkInk)
        }
    }

    private var notificationPrimer: some View {
        VStack(spacing: 20) {
            MascotView(mood: .think, size: 164)
                .matchedGeometryEffect(id: "host", in: mascotJourney)
                .background {
                    Circle().fill(DuoColors.selectedFill)
                        .frame(width: 158, height: 158)
                }
            Text("每天 \(SettingsStore.shared.reminderTimeLabel) 提醒你学习吗？")
                .duoFont(.title, weight: .heavy)
                .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
            Text("当天学过就不提醒。可在设置里改时间或关闭。")
                .duoFont(.body).foregroundStyle(DuoColors.inkMuted).lineSpacing(5)
            if needsDownload {
                Text("下一步先联网下载课本，下载好就能学。")
                    .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
            }
        }
        .multilineTextAlignment(.center)
    }

    private var footer: some View {
        LearningActionDock(showsDivider: step != 0) {
            VStack(spacing: 10) {
                if step == 3 {
                    Button(needsDownload ? "暂时不用，去下载课本" : "暂时不用，开始学习") { finish() }
                        .buttonStyle(ChunkyButtonStyle(.primary))
                        .disabled(requestingAuth)
                        .accessibilityIdentifier("onboarding-notify-later")
                    Button(requestingAuth ? "正在开启…" : "开启学习提醒") { showReminderApproval = true }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                        .disabled(requestingAuth)
                        .accessibilityIdentifier("onboarding-notify-yes")
                } else {
                    Button(step == 0 ? "开始学习" : "继续") { advance() }
                        .buttonStyle(ChunkyButtonStyle(step == 1 && selectedBookId == nil ? .disabled : .primary))
                        .disabled(step == 1 && selectedBookId == nil)
                        .accessibilityIdentifier("onboarding-continue")
                }
            }
        }
    }

    private func advance() {
        if step == 1 && !booksForGrade.contains(where: { $0.id == selectedBookId }) { return }
        HapticEngine.shared.tap()
        withAnimation(reduceMotion ? nil : Motion.reveal) { step = min(3, step + 1) }
    }

    private func requestReminder() {
        guard !requestingAuth else { return }
        requestingAuth = true
        Task {
            if await NotificationService.shared.requestAuthorization() {
                SettingsStore.shared.streakReminderEnabled = true
                NotificationService.shared.rescheduleStreakReminder(streak: progressStore.reminderStreak, studiedToday: progressStore.studiedToday)
            }
            finish()
        }
    }

    private func finish() {
        guard !progressStore.hasCompletedOnboarding, progressStore.pendingCloudRestore == nil,
              let id = selectedBookId, booksForGrade.contains(where: { $0.id == id }) else { return }
        progressStore.setSelectedGrade(selectedGrade)
        progressStore.setActiveBook(id)
        progressStore.setDailyGoal(selectedGoal)
        // Install the initial destination before showing the stack. There is
        // no intermediate frame where the map can accept a second start.
        onDone()
        progressStore.completeOnboarding()
    }
}
