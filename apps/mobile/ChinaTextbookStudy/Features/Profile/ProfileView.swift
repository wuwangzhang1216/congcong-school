import SwiftUI

/// The learner's identity screen — avatar, stats, streak, achievements, settings.
struct ProfileView: View {
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]

    @State private var editingName = false
    @State private var nameDraft = ""

    @Environment(\.dynamicTypeSize) private var typeSize
    private var unlockedCount: Int { progressStore.unlockedAchievementIds.count }

    /// "加入于 2026年8月" from the D0 joinedDate (YYYY-MM-DD).
    private var joinedLabel: String? {
        let parts = progressStore.joinedDate.split(separator: "-")
        guard parts.count >= 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return nil }
        return "加入于 \(year)年\(month)月"
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 700 && typeSize <= .xxLarge
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Space.xl))
                : AnyLayout(VStackLayout(spacing: Space.l))
            ScrollView {
                layout {
                    VStack(spacing: Space.l) {
                        header
                        DownloadEntryButton().learningCard()
                        statGrid
                        if wide { streakCalendar }
                        achievementsCard
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: Space.l) {
                        dailyGoalCard
                        DailyQuestsCard(progressStore: progressStore)
                        WeeklyReportCard(progressStore: progressStore)
                        settingsRow
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: wide ? 960 : LearningLayout.contentWidth)
                .padding(LearningLayout.pagePadding)
                .frame(maxWidth: .infinity)
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { path.append(.settings) } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(DuoColors.inkMuted)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("学习设置")
                .accessibilityIdentifier("profile-settings")
            }
        }
        // ios-feel-20: 改名从系统 alert 换成品牌 sheet（圆角输入 + Chunky 保存）。
        .sheet(isPresented: $editingName) {
            RenameSheet(
                draft: $nameDraft,
                onSave: {
                    progressStore.displayName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    HapticEngine.shared.success()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 0) {
            ZStack {
                BambooLookout()
                    .accessibilityHidden(true)
                MascotView(mood: .wave, size: 148, allowsTap: true)
                    .accessibilityLabel("和聪聪打招呼")
                    .offset(y: -3)
            }
            .frame(height: 174)
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(progressStore.displayName)
                        .duoFont(.heading, weight: .heavy).foregroundStyle(DuoColors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let joinedLabel {
                        Text(joinedLabel)
                            .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                            .accessibilityIdentifier("profile-joined-date")
                    }
                }
                Spacer(minLength: 0)
                Button {
                    nameDraft = progressStore.displayName
                    editingName = true
                } label: {
                    Label("改名", systemImage: "pencil")
                        .duoFont(.caption, weight: .bold)
                        .foregroundStyle(DuoColors.linkInk)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: 44)
                        .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.control))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("修改昵称")
            }
            .padding(Space.l)
        }
        .background(DuoColors.surface)
        .clipShape(.rect(cornerRadius: Radius.large))
        .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(DuoColors.border, lineWidth: 2) }
        .background(RoundedRectangle(cornerRadius: Radius.large).fill(DuoColors.border).offset(y: 3))
    }

    // MARK: - Stat grid

    private var statGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.m),
                            count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: Space.m) {
            statCard(icon: .flame, value: "\(progressStore.displayStreak)", label: "连胜天数", tint: DuoColors.fox)
            statCard(icon: .bolt, value: "\(progressStore.progress.xp)", label: "总经验值", tint: DuoColors.secondary)
            statCard(icon: .book, value: "\(progressStore.totalCompletedLessons)", label: "完成课程", tint: DuoColors.primary)
            statCard(icon: .star, value: "\(progressStore.perfectedLessonCount)", label: "完美通关", tint: DuoColors.bee)
        }
    }

    private func statCard(icon: StudyIcon.Kind, value: String, label: String, tint: Color) -> some View {
        HStack(spacing: Space.s) {
            StudyIcon(icon, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).duoNumeral(.heading).foregroundStyle(DuoColors.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(label).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .background(tint.opacity(0.085), in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(tint.opacity(0.19), lineWidth: 2) }
    }

    /// Wide windows can show the same weekly rhythm as the streak sheet
    /// alongside the XP report without adding another row to a small phone.
    private var streakCalendar: some View {
        let days = progressStore.weekXPEntries()
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                StudyIcon(.flame, size: 24)
                Text("本周打卡").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Spacer()
                Text("已学习 \(days.filter { $0.xp > 0 }.count) 天")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
            StreakCalendarView(entries: days.map { (dateKey: $0.date, studied: $0.xp > 0) },
                               todayIndex: progressStore.todayIndexInWeek(),
                               todayStudied: progressStore.studiedToday)
        }
        .padding(Space.l)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
    }

    // MARK: - Daily goal

    private var dailyGoalCard: some View {
        HStack(spacing: 16) {
            DailyGoalRingView(progressStore: progressStore, size: 60)
                .accessibilityHint("调整每日经验目标")
            VStack(alignment: .leading, spacing: 4) {
                Text("今日目标").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Text(progressStore.dailyGoalReached
                     ? "已达成 \(progressStore.dailyGoal) XP 目标"
                     : "再赚 \(max(0, progressStore.dailyGoal - progressStore.todayXp)) XP 达成目标")
                    .duoFont(.caption).foregroundStyle(DuoColors.ink)
                Text("点圆环调整每日目标")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
            Spacer()
        }
        .padding(16)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
    }

    // MARK: - Achievements preview

    private var achievementsCard: some View {
        Button { path.append(.achievements) } label: {
            HStack(spacing: 14) {
                StudyIcon(.trophy, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("成就墙").duoFont(.subhead, weight: .bold).foregroundStyle(DuoColors.ink)
                    Text("已解锁 \(unlockedCount) / \(Achievements.all.count)").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                Spacer(minLength: 0)
                if progressStore.claimableAchievementCount > 0 {
                    Text("\(progressStore.claimableAchievementCount) 个可领取")
                        .duoFont(.micro)
                        .foregroundStyle(DuoColors.errorInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(DuoColors.wrongFill, in: .capsule)
                        .accessibilityIdentifier("achievements-claimable-pill")
                }
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy)).foregroundStyle(DuoColors.inkSofter)
            }
            .padding(16)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var settingsRow: some View {
        Button { path.append(.settings) } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(DuoColors.inkSofter.opacity(0.16)).frame(width: 46, height: 46)
                    Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .heavy)).foregroundStyle(DuoColors.inkMuted)
                }
                Text("设置").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy)).foregroundStyle(DuoColors.inkSofter)
            }
            .padding(16)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(.plain)
    }
}

/// A fixed-height scene. The stage and panda stay centered as the window
/// resizes, while the grove and sky extend to both edges.
private struct BambooLookout: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, center = w / 2
            let dark = scheme == .dark
            func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: Color) {
                ctx.fill(Path(ellipseIn: CGRect(x: x-rx, y: y-ry, width: 2*rx, height: 2*ry)), with: .color(color))
            }
            let sky = Gradient(colors: dark
                               ? [Color(hex: 0x143353), Color(hex: 0x327995)]
                               : [Color(hex: 0x73D6FF), Color(hex: 0xE3F9FF)])
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            let sun = dark ? Color(hex: 0xFBF5CC) : Color(hex: 0xFFDF57)
            oval(0.76*w, 40, 33, 33, sun.opacity(0.28))
            oval(0.76*w, 40, 23, 23, sun)
            for (x, y) in [(0.19*w, CGFloat(48)), (0.84*w, CGFloat(69))] {
                let cloud = Color.white.opacity(dark ? 0.16 : 0.84)
                var shape = Path(roundedRect: CGRect(x: x-40, y: y, width: 80, height: 13), cornerRadius: 7)
                shape.addEllipse(in: CGRect(x: x-24, y: y-15, width: 27, height: 27))
                shape.addEllipse(in: CGRect(x: x-3, y: y-9, width: 20, height: 20))
                ctx.fill(shape, with: .color(cloud))
            }
            let hills = dark ? Color(hex: 0x1D6159) : Color(hex: 0x66DAB5)
            oval(0, h, 0.70*w, 97, hills)
            oval(w, h, 0.60*w, 90, hills)
            oval(w*0.6, h, w, 55, dark ? Color(hex: 0x134D40) : Color(hex: 0x22B98D))
            for side: CGFloat in [-1, 1] {
                var grove = ctx
                grove.translateBy(x: side < 0 ? w : 0, y: 0)
                grove.scaleBy(x: side, y: 1)
                for i in 0..<2 {
                    var stalk = grove
                    stalk.translateBy(x: i == 0 ? 12 : 43, y: h)
                    stalk.rotate(by: .degrees(i == 0 ? 4 : 11))
                    let shade = i == 0 ? Color(hex: 0x148960) : Color(hex: 0x35B168)
                    let length = i == 0 ? 5 : 3
                    for n in 0..<length {
                        let y = -CGFloat(n + 1)*41
                        stalk.fill(Path(roundedRect: CGRect(x: -7, y: y, width: 14, height: 40), cornerRadius: 4),
                                   with: .color(shade))
                        stalk.fill(Path(roundedRect: CGRect(x: 0, y: y+2, width: 4, height: 36), cornerRadius: 2),
                                   with: .color(.white.opacity(0.30)))
                    }
                    for angle: Double in [-35, 18, 57] {
                        var leaf = stalk
                        leaf.translateBy(x: 0, y: -CGFloat(length-1)*41)
                        leaf.rotate(by: .degrees(angle))
                        var path = Path()
                        path.move(to: .zero)
                        path.addQuadCurve(to: CGPoint(x: 34, y: 0), control: CGPoint(x: 21, y: -16))
                        path.addQuadCurve(to: .zero, control: CGPoint(x: 19, y: 10))
                        leaf.fill(path, with: .color(angle > 45 ? shade : Color(hex: 0x78D848)))
                    }
                }
            }
            oval(center, h+7, 131, 44, dark ? Color(hex: 0x10664C) : Color(hex: 0x44B853))
            oval(center, h, 127, 40, dark ? Color(hex: 0x288A60) : Color(hex: 0xA2ED61))
            oval(center, h-26, 54, 9, Color(hex: 0x145B38).opacity(0.25))
        }
        .clipped()
    }
}

// MARK: - 改名品牌 sheet（ios-feel-20）

private struct RenameSheet: View {
    @Binding var draft: String
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave()
        dismiss()
    }

    private var trimmed: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
          VStack(spacing: 18) {
            MascotView(mood: .happy, size: 72)
                .padding(.top, 20)

            Text("给自己起个名字")
                .duoFont(.heading)
                .foregroundStyle(DuoColors.ink)

            TextField("昵称", text: $draft)
                .duoFont(.subhead)
                .foregroundStyle(DuoColors.ink)
                .multilineTextAlignment(.center)
                .submitLabel(.done)
                .onSubmit { save() }
                .focused($focused)
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background(DuoColors.surfaceAlt, in: .rect(cornerRadius: Radius.card))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card)
                        .strokeBorder(focused ? DuoColors.primary : DuoColors.border, lineWidth: 2)
                }
                .padding(.horizontal, 24)
                .accessibilityIdentifier("rename-field")

            Text("\(draft.count) / 12 个字，随时可以再改")
                .duoFont(.micro)
                .foregroundStyle(DuoColors.inkMuted)


          }.learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
            VStack(spacing: 10) {
                Button("保存", action: save)
                .buttonStyle(ChunkyButtonStyle(trimmed.isEmpty ? .disabled : .primary))
                .disabled(trimmed.isEmpty)
                .accessibilityIdentifier("rename-save")

                Button("取消") { dismiss() }
                    .buttonStyle(ChunkyButtonStyle(.ghost))
            }
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .onAppear { focused = true }
        .onChange(of: draft) { _, newValue in
            if newValue.count > 12 { draft = String(newValue.prefix(12)) }
        }
    }
}
