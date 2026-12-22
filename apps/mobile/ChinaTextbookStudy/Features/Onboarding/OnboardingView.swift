import SwiftUI

/// Four small decisions, one stable action area, and an explicit opt-in to reminders.
struct OnboardingView: View {
    @ObservedObject var progressStore: ProgressStore
    let siteIndex: SiteIndex
    let onDone: () -> Void

    @State private var step = 0
    @State private var selectedGrade = 1
    @State private var selectedBookId: String?
    @State private var schoolSystem = "6-3"
    @State private var selectedGoal = 50
    @State private var requestingAuth = false
    @State private var showReminderApproval = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var downloader = AssetDownloader.shared
    private let goals: [(label: String, xp: Int, icon: StudyIcon.Kind)] = [
        ("轻松起步", 20, .star), ("每天进步", 50, .bolt),
        ("多学一点", 100, .flame), ("挑战自己", 200, .trophy)
    ]

    private var booksForGrade: [Book] {
        siteIndex.books.filter { $0.grade == selectedGrade && ($0.schoolSystem ?? "6-3") == schoolSystem && $0.supersededBy == nil }
    }
    private var stepLabel: String { ["认识聪聪", "选择课本", "每日目标", "学习提醒"][step] }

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
                    .foregroundStyle(DuoColors.inkMuted)
                    .disabled(requestingAuth)
                    .accessibilityLabel("上一步")
                    StyledProgressBar(progress: Double(step) / 3, height: 14)
                        .accessibilityLabel("学习设置进度")
                    Text("\(step)/3").duoNumeral(.caption).foregroundStyle(DuoColors.inkMuted)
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
                        case 1: bookSelection
                        case 2: goalSelection
                        default: notificationPrimer
                        }
                    }
                    .frame(maxWidth: wide && step == 1 ? 820 : 600)
                    .frame(minHeight: max(0, window.size.height - 40), alignment: step == 1 ? .top : .center)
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
        .onChange(of: selectedGrade) { _, _ in selectedBookId = nil }
        .parentalApproval(isPresented: $showReminderApproval, reason: "开启学习提醒前，请家长确认。提醒只由这台设备发送，可以随时关闭。", onApprove: requestReminder)
    }

    private func greeting(size: CGSize) -> some View {
        let side = min(388, size.width * 0.82, size.height * 0.54)
        return VStack(spacing: size.height < 610 ? 14 : 24) {
            Text("聪聪学堂").duoFont(.heading, weight: .heavy)
                .tracking(3).foregroundStyle(DuoColors.successInk)
            ZStack {
                Circle().fill(LinearGradient(colors: [DuoColors.secondary.opacity(0.16), .clear],
                                             startPoint: .top, endPoint: .bottom))
                BambooIsland()
                StudyIcon(.star, size: side * 0.11).rotationEffect(.degrees(-15))
                    .offset(x: -side * 0.34, y: -side * 0.30)
                StudyIcon(.bolt, size: side * 0.09).rotationEffect(.degrees(14))
                    .offset(x: side * 0.24, y: -side * 0.39)
                MascotView(mood: .wave, size: side * 0.76, allowsTap: true).offset(y: -side * 0.08)
            }
            .frame(width: side, height: side)
            VStack(spacing: 12) {
                Text("你好，我是聪聪！").duoFont(.title, weight: .heavy)
                    .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                Text("挑一本课本，和我一起闯关吧。")
                    .duoFont(.subhead).foregroundStyle(DuoColors.inkMuted)
            }
            Text("无需注册  ·  免费学习  ·  无广告")
                .duoFont(.caption, weight: .semibold).foregroundStyle(DuoColors.inkMuted)
        }
        .multilineTextAlignment(.center)
    }

    private var bookSelection: some View {
        VStack(alignment: .leading, spacing: 20) {
            LearningPageHeader(eyebrow: stepLabel, title: "从你的课本开始", subtitle: "先选年级，再选课本。随时可以换。")
            Picker("学制", selection: $schoolSystem) {
                Text("六三制").tag("6-3")
                Text("五四制").tag("5-4")
            }
            .pickerStyle(.segmented)
            .onChange(of: schoolSystem) { _, system in
                selectedBookId = nil
                if system == "5-4" { selectedGrade = min(selectedGrade, 5) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 10) {
                ForEach(1...(schoolSystem == "5-4" ? 5 : 6), id: \.self) { grade in
                    Button {
                        HapticEngine.shared.tap()
                        selectedGrade = grade
                    } label: {
                        Text("\(grade) 年级").duoFont(.button)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(selectedGrade == grade ? .white : DuoColors.inkMuted)
                            .background(selectedGrade == grade ? DuoColors.underWhite(DuoColors.primary) : DuoColors.surface,
                                        in: RoundedRectangle(cornerRadius: Radius.control))
                            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(selectedGrade == grade ? DuoColors.underWhite(DuoColors.primary) : DuoColors.border, lineWidth: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedGrade == grade ? [.isSelected] : [])
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 324), spacing: 14)], spacing: 14) {
                ForEach(booksForGrade, id: \.id) { book in
                    bookRow(book)
                }
            }
            if booksForGrade.isEmpty {
                Text("这个年级暂无课本，可以先选其他年级。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            }
        }
    }

    private func bookRow(_ book: Book) -> some View {
        let selected = selectedBookId == book.id
        let subject = Subjects.resolve(book: book)
        return Button {
            HapticEngine.shared.tap()
            selectedBookId = book.id
        } label: {
            HStack(spacing: 12) {
                Text(subject.label).duoFont(.caption, weight: .heavy)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(DuoColors.underWhite(subject.accent), in: RoundedRectangle(cornerRadius: 14))
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(DuoColors.underWhite(subject.accentDark, minimum: 6)).offset(y: 3))
                VStack(alignment: .leading, spacing: 5) {
                    Text(book.fullName).duoFont(.subhead).foregroundStyle(DuoColors.ink)
                        .multilineTextAlignment(.leading)
                    if let edition = book.sourceEdition {
                        Text(edition).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    Text(availability(book))
                        .duoFont(.caption, weight: .semibold)
                        .foregroundStyle(downloader.hasBookData(book.id) ? DuoColors.successInk : DuoColors.inkMuted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(selected ? DuoColors.successInk : DuoColors.border)
            }
            .learningCard(tint: selected ? DuoColors.primary : nil)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("onboarding-book-\(book.id)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func availability(_ book: Book) -> String {
        let count = "\(book.lessonsCount) 节小课"
        if downloader.hasBookData(book.id) { return count + " · 可以直接学" }
        guard let entry = downloader.manifest?.books.first(where: { $0.bookId == book.id }) else {
            return count + " · 需要联网下载"
        }
        let size = ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
        return count + " · 需下载 " + size
    }

    private var goalSelection: some View {
        VStack(spacing: 16) {
            LearningPageHeader(eyebrow: stepLabel, title: "每天，进步一点点",
                               subtitle: "每道题首次答对可得 \(Economy.xpPerCorrect) XP。点首页的闪电就能调整目标。", mood: .proud)
            ForEach(goals, id: \.xp) { goal in
                let selected = goal.xp == selectedGoal
                Button {
                    HapticEngine.shared.tap()
                    selectedGoal = goal.xp
                } label: {
                    HStack(spacing: 12) {
                        StudyIcon(goal.icon, size: 36)
                        Text(goal.label).duoFont(.button)
                            .foregroundStyle(DuoColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(goal.xp) XP").duoNumeral(.caption).foregroundStyle(DuoColors.linkInk)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(selected ? DuoColors.successInk : DuoColors.border)
                    }
                    .padding(16)
                    .background(selected ? DuoColors.correctFill : DuoColors.surface, in: .rect(cornerRadius: Radius.card))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.card)
                            .strokeBorder(selected ? DuoColors.primary : DuoColors.border, lineWidth: 2)
                    }
                }
                .buttonStyle(OptionCardButtonStyle(state: selected ? .correct : .default))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }

    private var notificationPrimer: some View {
        VStack(spacing: 20) {
            MascotView(mood: .think, size: 160)
            Text("要我提醒你学习吗？").duoFont(.title, weight: .heavy)
                .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill").foregroundStyle(DuoColors.fox)
                Text(SettingsStore.shared.reminderTimeLabel)
                    .duoNumeral(.heading).foregroundStyle(DuoColors.ink)
            }
            Text("每天最多提醒一次，学过就不打扰。\n在设置里可以改时间或关闭提醒。")
                .duoFont(.body).foregroundStyle(DuoColors.inkMuted).lineSpacing(6)
        }
        .multilineTextAlignment(.center)
    }

    private var footer: some View {
        LearningActionDock(showsDivider: step != 0) {
            VStack(spacing: 10) {
                if step == 3 {
                    Button(requestingAuth ? "正在开启…" : "开启学习提醒") { showReminderApproval = true }
                        .buttonStyle(ChunkyButtonStyle(.primary))
                        .disabled(requestingAuth)
                        .accessibilityIdentifier("onboarding-notify-yes")
                    Button("暂时不用，开始学习") { finish() }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                        .disabled(requestingAuth)
                        .accessibilityIdentifier("onboarding-notify-later")
                } else {
                    Button(step == 0 ? "和聪聪一起出发" : "继续") { advance() }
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
        guard let id = selectedBookId, booksForGrade.contains(where: { $0.id == id }) else { return }
        progressStore.setSelectedGrade(selectedGrade)
        progressStore.setActiveBook(id)
        progressStore.setDailyGoal(selectedGoal)
        progressStore.completeOnboarding()
        onDone()
    }
}
