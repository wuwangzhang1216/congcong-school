import Combine
import SwiftUI

/// Duolingo-faithful lesson runner:
///
/// - **Top**: [X] [green progress bar] [❤️ N]
/// - **Instruction**: bold text like "判断对错" / "选择正确答案"
/// - **Question**: text + TTS button
/// - **Options**: Duolingo option cards
/// - **Bottom**: green chunky "检查" button → colored feedback panel with mascot
///
/// The progress bar advances **only on correct answers**, and wrong questions are
/// re-queued to the end so the bar always completes and mistakes get re-practiced.
struct LessonRunnerView: View {
    let bookId: String
    let lessonId: String
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]

    @State private var lesson: Lesson?
    @State private var loadError: String?

    // Runner state — `queue` grows when a wrong answer is re-queued.
    @State private var queue: [Question] = []
    @State private var index: Int = 0
    @State private var phase: QuestionPhase = .answering
    @State private var currentAnswer: String = ""
    @State private var isCorrect: Bool? = nil
    @State private var solvedIDs: Set<Int> = []
    @State private var missedIDs: Set<Int> = []
    @State private var combo: Int = 0
    @State private var maxCombo: Int = 0

    // Session persistence (ios-lesson-3 / parity-13)
    /// 本会话内累计展示过的 XP（恢复时接着累计；结算以 store 计算为准）。
    @State private var sessionXp = 0
    /// ISO8601 开始时间 —— 恢复会话时沿用原会话的时间。
    @State private var sessionStartedAt = ISO8601DateFormatter().string(from: Date())
    /// 检测到可恢复的挂起会话时弹「继续上次 / 重新开始」。
    @State private var pendingResume: ActiveLessonSession?

    // Feedback presentation
    @State private var mascotMood: MascotMood = .happy
    @State private var feedbackBubble: String = ""
    @State private var feedbackTitleText: String = ""
    @State private var showCombo = false
    @State private var comboDisplayValue = 0
    @State private var xpFloaters: [XPFloatItem] = []

    // Gates & effects
    @State private var showQuitConfirm = false
    @State private var showOutOfHearts = false
    @State private var showLessonSettings = false
    /// 课前知识讲解（content-2）：该课未完成且没看过讲解时先进分步讲解。
    @State private var showIntro = false
    /// 题目报错小旗子（Wave E2）：反馈面板 → 三选弹层。
    @State private var showReportSheet = false
    /// 报错弹层里已提交的类型（打勾反馈）。
    @State private var reportedKind: QuestionReport.Kind?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var audioPlayer = AudioPlayer.shared

    private struct XPFloatItem: Identifiable { let id = UUID(); let amount: Int }
    enum QuestionPhase { case answering, checked }

    private var originalTotal: Int { max(1, lesson?.questions.count ?? 1) }
    private var progress: Double { Double(solvedIDs.count) / Double(originalTotal) }

    /// 单元挑战课（"{bookId}-u{n}-exam"）：XP ×2，头部亮「⚔️ 单元挑战」徽章。
    private var isExamLesson: Bool { Economy.isExamLessonId(lessonId) }

    /// The equipped lesson backdrop, laid over the neutral surface at a reduced
    /// strength so question text keeps its contrast on every backdrop.
    @ViewBuilder
    private var lessonBackground: some View {
        ZStack {
            DuoColors.bg
            if let b = progressStore.equippedBackdropData, !b.stops.isEmpty {
                LinearGradient(colors: b.stops, startPoint: .top, endPoint: .bottom)
                    .opacity(b.needsOverlay ? 0.26 : 0.55)
            }
        }
    }

    var body: some View {
        Group {
            if showIntro, let lesson, let knowledge = lesson.knowledge {
                // 课前知识讲解（content-2）：先学一步步的小讲解，再进题目。
                IntroCardView(
                    lesson: lesson,
                    knowledge: knowledge,
                    onStart: {
                        progressStore.markIntroSeen(lessonId)
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { showIntro = false }
                    },
                    onExit: { path.removeLast() }
                )
            } else if lesson != nil, index < queue.count {
                runner(question: queue[index])
            } else if let loadError {
                VStack(spacing: Space.m) {
                    Text("加载失败").duoFont(.heading)
                    Text(loadError).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    Button("重试") { self.loadError = nil; load() }
                        .buttonStyle(ChunkyButtonStyle(.primary))
                    Button("返回") { path.removeLast() }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                }
                .padding()
            } else {
                ProgressView().tint(DuoColors.primary)
            }
        }
        .navigationBarHidden(true)
        .task { load() }
        .onDisappear { audioPlayer.stop() }
    }

    @ViewBuilder
    private func runner(question q: Question) -> some View {
        VStack(spacing: 0) {
            header.frame(maxWidth: LearningLayout.contentWidth)
            content(q: q)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(lessonBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if phase == .checked, let ok = isCorrect {
                feedbackPanel(ok: ok, question: q)
            } else {
                checkFooter(question: q)
            }
        }
        .answerMascotPlacement(turn: index, checked: phase == .checked)
        .overlay { floaters }
        .overlay { comboOverlay }
        .overlay { if showOutOfHearts { outOfHeartsGate } }
        .overlay { if showQuitConfirm { quitConfirmOverlay } }
        .overlay { if pendingResume != nil { resumePromptOverlay } }
        .sheet(isPresented: $showLessonSettings) { lessonSettingsSheet }
        .sheet(isPresented: $showReportSheet, onDismiss: { reportedKind = nil }) {
            reportSheet(question: q)
        }
    }

    // MARK: - Header: [X] [progress] [❤️]

    private var header: some View {
        HStack(spacing: 9) {
            Button {
                // 零进度（一道题都没答过）直接退出不弹挽留 —— 对齐 web。
                if phase == .checked || !solvedIDs.isEmpty || !missedIDs.isEmpty {
                    HapticEngine.shared.tap()
                    withAnimation(.easeOut(duration: 0.2)) { showQuitConfirm = true }
                } else {
                    path.removeLast()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(DuoColors.inkMuted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("关闭")

            StyledProgressBar(progress: progress, height: 16, sweepTrigger: solvedIDs.count, comboLevel: combo)
                .accessibilityLabel("本课进度")
                .accessibilityValue("已掌握 \(solvedIDs.count) 题，共 \(originalTotal) 题")

            if isExamLesson || Economy.isWeekend() {
                let multiplier = (isExamLesson ? Economy.examXpMultiplier : 1)
                    * (Economy.isWeekend() ? Economy.weekendXpMultiplier : 1)
                HStack(spacing: 1) {
                    StudyIcon(isExamLesson ? .trophy : .bolt, size: 24)
                    Text("×\(multiplier)").duoNumeral(.caption)
                }
                .foregroundStyle(DuoColors.ink)
                .padding(.trailing, 8).padding(.leading, 3).padding(.vertical, 3)
                .background(DuoColors.bee.opacity(0.18), in: Capsule())
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(isExamLesson ? "单元挑战" : "周末")，经验值乘 \(multiplier)")
                .accessibilityIdentifier(isExamLesson ? "exam-badge" : "weekend-badge")
            }

            HStack(spacing: 3) {
                StudyIcon(.heart, size: 26)
                    .saturation(progressStore.hearts > 0 ? 1 : 0)
                Text("\(progressStore.hearts)")
                    .duoNumeral(.body)
                    .foregroundStyle(progressStore.hearts > 0 ? DuoColors.errorInk : DuoColors.inkMuted)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Motion.bounce, value: progressStore.hearts)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("剩余 \(progressStore.hearts) 颗红心")
            .accessibilityIdentifier("lesson-hearts")

            // 课内快捷设置：音效 / 触感 / 自动朗读（ios-lesson-14）。
            Button {
                HapticEngine.shared.tap()
                showLessonSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(DuoColors.inkMuted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("课堂设置")
            .accessibilityIdentifier("lesson-settings")
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    // MARK: - In-lesson settings sheet (ios-lesson-14)

    private var lessonSettingsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("课堂设置")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)
                    .padding(.top, 18)

                settingToggle(
                    icon: "speaker.wave.2.fill",
                    title: "音效",
                    subtitle: "答题反馈与庆祝的声音",
                    isOn: $settings.effectsEnabled
                )
                settingToggle(
                    icon: "waveform",
                    title: "语音朗读",
                    subtitle: "题干、选项和解析的声音",
                    isOn: Binding(get: { !settings.isMuted }, set: { settings.isMuted = !$0 })
                )
                settingToggle(
                    icon: "iphone.radiowaves.left.and.right",
                    title: "触感振动",
                    subtitle: "答对答错时的轻微振动",
                    isOn: $settings.hapticEnabled
                )
                settingToggle(
                    icon: "text.bubble.fill",
                    title: "自动朗读",
                    subtitle: "进入新题目时自动朗读题干",
                    isOn: $settings.autoNarrate
                )

            }
            .learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("好了") { showLessonSettings = false }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityIdentifier("lesson-settings-done")
            }
        }
        .background(DuoColors.bg)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func settingToggle(icon: String, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(DuoColors.secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Text(subtitle).duoFont(.micro).foregroundStyle(DuoColors.inkMuted)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .accessibilityLabel(title)
                .tint(DuoColors.primary)
        }
        .padding(12)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(DuoColors.border, lineWidth: 2)
        }
    }

    // MARK: - Question content

    private func content(q: Question) -> some View {
        let retry = missedIDs.contains(q.id) && phase == .answering
        return PracticeQuestionView(
            question: q,
            context: retry ? "再练一次 · \(lesson?.title ?? "课堂练习")" : lesson?.title ?? "课堂练习",
            progressText: "已掌握 \(solvedIDs.count) / \(originalTotal)",
            retry: retry,
            answer: currentAnswer, phase: phase, isCorrect: isCorrect,
            onChange: { currentAnswer = $0 }
        )
        .id(index)
        .task(id: pendingResume != nil) {
            guard pendingResume == nil else { return }
            autoNarrate(q)
        }
    }

    // MARK: - Overlays

    @ViewBuilder private var floaters: some View {
        ForEach(xpFloaters) { f in
            XPFloaterView(amount: f.amount) { xpFloaters.removeAll { $0.id == f.id } }
        }
    }

    @ViewBuilder private var comboOverlay: some View {
        if showCombo {
            ComboOverlayView(combo: comboDisplayValue)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { showCombo = false }
                }
        }
    }

    // MARK: - Feedback panel (mascot + accent title + big CTA)

    private func feedbackPanel(ok: Bool, question: Question) -> some View {
        LearningFeedbackPanel(
            correct: ok, title: feedbackTitleText.isEmpty ? (ok ? "正确" : "再学会一点") : feedbackTitleText,
            answer: question.feedbackAnswer, message: feedbackBubble,
            explanation: question.explanation, audio: question.audio?.explanation,
            buttonTitle: ok ? "继续" : "知道了", mood: mascotMood,
            reactionKey: index + 1,
            onReport: { HapticEngine.shared.tap(); showReportSheet = true },
            onContinue: { proceed(question: question) }
        )
    }

    // MARK: - Report sheet (Wave E2 小旗子)

    /// 三选报错弹层。选中即写入本地 reports 列表（不上传），打勾致谢后自动收起。
    private func reportSheet(question: Question) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(DuoColors.fox)
                    Text("这道题怎么了？")
                        .duoFont(.heading)
                        .foregroundStyle(DuoColors.ink)
                }
                .padding(.top, 18)

                Text("你的反馈只保存在这台设备上，可在「设置」里查看。")
                    .duoFont(.micro)
                    .foregroundStyle(DuoColors.inkSofter)

                ForEach(QuestionReport.Kind.allCases, id: \.self) { kind in
                    Button {
                        submitReport(kind: kind, question: question)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 18, weight: .heavy))
                                .foregroundStyle(reportedKind == kind ? DuoColors.primary : DuoColors.secondary)
                                .frame(width: 28)
                            Text(kind.label)
                                .duoFont(.subhead)
                                .foregroundStyle(DuoColors.ink)
                            Spacer()
                            if reportedKind == kind {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 20, weight: .heavy))
                                    .foregroundStyle(DuoColors.primary)
                            }
                        }
                        .padding(14)
                        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.card)
                                .strokeBorder(
                                    reportedKind == kind ? DuoColors.primary : DuoColors.border,
                                    lineWidth: 2
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(reportedKind != nil)
                    .accessibilityIdentifier("report-\(kind.rawValue)")
                }

                if reportedKind != nil {
                    Text("已记录，谢谢小侦探！🕵️")
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.primary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .transition(.scale.combined(with: .opacity))
                }

            }
            .learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("取消") { showReportSheet = false }
                    .buttonStyle(ChunkyButtonStyle(.ghost))
                    .accessibilityIdentifier("report-dismiss")
            }
        }
        .background(DuoColors.bg)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submitReport(kind: QuestionReport.Kind, question: Question) {
        _ = progressStore.addReport(
            lessonId: lessonId,
            questionId: question.id,
            kind: kind,
            userAnswer: currentAnswer,
            questionText: question.question
        )
        HapticEngine.shared.success()
        SFXEngine.shared.play(.tap)
        withAnimation(Motion.bounce) { reportedKind = kind }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            showReportSheet = false
        }
    }

    // MARK: - Check footer

    private func checkFooter(question: Question) -> some View {
        let empty = currentAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return LearningActionDock {
            Button("检查答案") { check(question: question) }
                .buttonStyle(ChunkyButtonStyle(empty ? .disabled : .primary))
                .disabled(empty).accessibilityIdentifier("检查答案")
        }
    }

    // MARK: - Out-of-hearts gate

    private var outOfHeartsGate: some View {
        OutOfHeartsGate(
            progressStore: progressStore,
            onRefill: {
                if progressStore.buyHeartRefill(cost: Economy.heartRefillCost) {
                    HapticEngine.shared.success()
                    SFXEngine.shared.play(.purchase)   // 宝石消费统一走收银双音(ios-feel-12)
                    showOutOfHearts = false
                    advance()
                } else {
                    HapticEngine.shared.wrong()
                }
            },
            // 断心闭环（ios-lesson-7）：去错题本做一组复习赚回 1 颗心。
            // 会话已持久化 —— 复习完回到这节课会从当前题目继续。
            onReview: {
                HapticEngine.shared.tap()
                path.removeLast()
                path.append(.reviewRunner)
            },
            onQuit: { path.removeLast() }   // 被迫退出：保留会话，回来可续
        )
        .transition(.opacity)
    }

    // MARK: - Quit confirm overlay (ios-lesson-13 / ios-feel-7)

    /// 自绘退出挽留：难过的聪聪 + 主按钮「继续学习」置顶。零进度时根本
    /// 不会走到这里（header 直接退出）。
    private var quitConfirmOverlay: some View {
        LearningDialog(onDismiss: { showQuitConfirm = false }) {
            VStack(spacing: 16) {
                MascotView(mood: .think, size: 92)
                Text("先休息一下？").duoFont(.heading).foregroundStyle(DuoColors.ink)
                Text("已答对 \(solvedIDs.count) / \(originalTotal) 题。退出会清除本次进度。")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }.multilineTextAlignment(.center)
        } actions: {
            VStack(spacing: 10) {
                Button("继续学习") { HapticEngine.shared.tap(); showQuitConfirm = false }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                Button("退出") { progressStore.clearLessonSession(); path.removeLast() }
                    .buttonStyle(ChunkyButtonStyle(.ghost)).accessibilityIdentifier("lesson-quit")
            }
        }
    }

    // MARK: - Resume prompt overlay (ios-lesson-3)

    /// 进入同一课检测到挂起会话时的选择层：继续上次 or 重新开始。
    private var resumePromptOverlay: some View {
        LearningDialog {
            VStack(spacing: 16) {
                MascotView(mood: .wave, size: 92)
                Text("上次学到一半哦").duoFont(.heading).foregroundStyle(DuoColors.ink)
                Text("已答对 \(pendingResume?.solvedIds.count ?? 0) / \(originalTotal) 题，接着做还是重新来？")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }.multilineTextAlignment(.center)
        } actions: {
            VStack(spacing: 10) {
                Button("继续上次（第 \((pendingResume?.solvedIds.count ?? 0) + 1) 题）") {
                    HapticEngine.shared.tap()
                    if let session = pendingResume { applyResume(session) }
                    pendingResume = nil
                }
                .buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("lesson-resume")
                Button("重新开始") { progressStore.clearLessonSession(); pendingResume = nil }
                    .buttonStyle(ChunkyButtonStyle(.ghost)).accessibilityIdentifier("lesson-restart")
            }
        }
    }

    private func autoNarrate(_ q: Question) {
        guard settings.autoNarrate, !settings.isMuted else { return }
        guard let path = q.audio?.question else { return }
        audioPlayer.play(path: path, settings: settings)
    }

    // MARK: - Actions

    private func check(question: Question) {
        guard phase == .answering, queue.indices.contains(index), queue[index].id == question.id else { return }
        audioPlayer.stop()
        let ok = Grade.gradeAnswer(question: question, userAnswer: currentAnswer)
        let repeated = missedIDs.contains(question.id)
        feedbackTitleText = pickTitle(ok: ok)

        withAnimation(reduceMotion ? nil : Motion.reveal) {
            phase = .checked
            isCorrect = ok
        }

        if ok {
            solvedIDs.insert(question.id)
            combo += 1; maxCombo = max(maxCombo, combo)
            // 连对升调(ios-lesson-12):第 1 连对是基准音,之后每级约 +1 半音,
            // 引擎内封顶 8 级 —— 连对越长音越亮。correct 即刻播,不错峰。
            HapticEngine.shared.verdict(true, combo: combo)
            // Per-correct XP floater — mirrors the real per-question rate,
            // doubled on weekends / in unit challenges so the promise matches
            // the payout (both stack, same as the settlement formula).
            let floatXp = Economy.xpPerCorrect
                * (isExamLesson ? Economy.examXpMultiplier : 1)
                * (Economy.isWeekend() ? Economy.weekendXpMultiplier : 1)
            // Re-answered mistakes count toward mastery, not first-try XP.
            if !missedIDs.contains(question.id) {
                sessionXp += floatXp
                if !reduceMotion { xpFloaters.append(XPFloatItem(amount: floatXp)) }
            }
            if !reduceMotion, [3, 5, 10].contains(combo) {
                // 反馈错峰(ios-feel-17):让 correct 音先落定,0.32s 后连击横幅
                // 带着自己的音效(ComboOverlayView.onAppear 播 .combo)再登场。
                let turn = index
                let milestone = combo
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                    guard turn == index, phase == .checked else { return }
                    comboDisplayValue = milestone
                    showCombo = true
                }
            }
        } else {
            missedIDs.insert(question.id)
            combo = 0
            queue.append(question)                       // re-practice later
            HapticEngine.shared.verdict(false)
            progressStore.loseHeart()
            progressStore.recordMistake(lessonId: lessonId, lessonTitle: lesson?.title, question: question)
        }

        let remainingHearts = progressStore.hearts
        let ctx = MascotTriggerContext(
            isCorrect: ok,
            isPerfectSession: missedIDs.isEmpty,
            attemptCount: repeated ? 2 : 1,
            remainingHearts: remainingHearts, combo: combo, maxCombo: maxCombo,
            index: max(0, solvedIDs.count - (ok ? 1 : 0)), total: originalTotal, totalCorrectInSession: solvedIDs.count
        )
        mascotMood = MascotTriggers.decideMood(ctx)
        if ok {
            feedbackBubble = missedIDs.contains(question.id) ? "这道题学会了！" : (combo > 1 ? "连续答对 \(combo) 题" : "")
        } else {
            feedbackBubble = ""
        }

        if !ok, settings.autoNarrate, let audio = question.audio?.explanation {
            audioPlayer.play(path: audio)
        }

        // 每次判定后立即落盘会话（ios-lesson-3）：App 被杀 / 断心退出后，
        // 下次进入同一课可从下一题无缝恢复。
        persistSession()
    }

    /// Persist the in-flight session. `queue[(index+1)...]` is the remaining
    /// queue as of "after this question" — a wrong answer already re-appended
    /// the question to the tail, so resuming never re-asks the front card.
    private func persistSession() {
        guard let lesson, index + 1 <= queue.count else { return }
        let remaining = queue[(index + 1)...].map(\.id)
        // 全部答完（结算在即）就没有可恢复的会话了。
        guard solvedIDs.count < originalTotal, !remaining.isEmpty else { return }
        progressStore.upsertLessonSession(ActiveLessonSession(
            bookId: bookId,
            lessonId: lessonId,
            queueIds: Array(remaining),
            solvedIds: Array(solvedIDs).sorted(),
            missedIds: Array(missedIDs).sorted(),
            combo: combo,
            maxCombo: maxCombo,
            sessionXp: sessionXp,
            startedAt: sessionStartedAt,
            contentKey: LessonSessionCompatibility.contentKey(lesson)
        ))
    }

    /// Restore runner state from a persisted session (resume path).
    private func applyResume(_ session: ActiveLessonSession) {
        guard let lesson else { return }
        let byId = Dictionary(uniqueKeysWithValues: lesson.questions.map { ($0.id, $0) })
        let restoredQueue = session.queueIds.compactMap { byId[$0] }
        // 课程内容更新导致队列失效 → 放弃恢复，从头来。
        guard !restoredQueue.isEmpty, LessonSessionCompatibility.canResume(session, lesson: lesson) else {
            progressStore.clearLessonSession()
            return
        }
        queue = restoredQueue
        index = 0
        solvedIDs = Set(session.solvedIds).intersection(byId.keys)
        missedIDs = Set(session.missedIds).intersection(byId.keys)
        combo = session.combo
        maxCombo = session.maxCombo
        sessionXp = session.sessionXp
        sessionStartedAt = session.startedAt
        currentAnswer = ""
        isCorrect = nil
        phase = .answering
    }

    /// Called by the feedback panel's continue button. Gates on hearts.
    private func proceed(question: Question) {
        guard phase == .checked, queue.indices.contains(index), queue[index].id == question.id else { return }
        audioPlayer.stop()
        if !isCorrectValue && progressStore.hearts <= 0 {
            withAnimation(.easeOut(duration: 0.2)) { showOutOfHearts = true }
            return
        }
        advance()
    }

    private var isCorrectValue: Bool { isCorrect ?? false }

    private func advance() {
        // progressTick 只在进度条真正前进(答对后的「继续」)时播(ios-lesson-20);
        // 答错后的「知道了」进度没动,只给轻触感。
        if isCorrectValue { SFXEngine.shared.play(.progressTick) }
        HapticEngine.shared.tap()
        guard let lesson else { return }
        if solvedIDs.count >= originalTotal || index + 1 >= queue.count {
            finish(lesson: lesson)
        } else {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                index += 1
                currentAnswer = ""
                isCorrect = nil
                phase = .answering
            }
        }
    }

    private func finish(lesson: Lesson) {
        // 首答口径：missedIDs 记录的是「首答就错过」的题，correctCount = 首答答对数。
        let correctCount = originalTotal - missedIDs.count
        let outcome = progressStore.completeLesson(lessonId: lessonId, correctCount: correctCount, questionCount: originalTotal)
        let result = LessonRunResult(
            bookId: bookId, lessonId: lessonId, lessonTitle: lesson.title,
            questionCount: originalTotal, correctCount: correctCount, outcome: outcome
        )
        path.removeLast(); path.append(.lessonResult(result))
    }

    private func pickTitle(ok: Bool) -> String {
        let pool = ok
            ? ["答对了！", "做得好！", "继续保持！"]
            : ["再想一想", "看看答案"]
        return pool.randomElement() ?? (ok ? "正确" : "答错了")
    }

    private func load() {
        do {
            let l = try DataLoader.shared.loadLesson(bookId: bookId, lessonId: lessonId)
            guard !l.questions.isEmpty else {
                loadError = "这节课还没有题目，请返回课本检查下载。"
                return
            }
            self.lesson = l
            self.queue = l.questions
            // 检测挂起会话（ios-lesson-3）：有实际进度才值得弹恢复层。
            if let session = progressStore.activeSession(for: lessonId),
               !session.solvedIds.isEmpty || !session.missedIds.isEmpty {
                if LessonSessionCompatibility.canResume(session, lesson: l) {
                    self.pendingResume = session
                } else {
                    progressStore.clearLessonSession()
                }
            }
            // 课前知识讲解（content-2）：该课未完成、没看过讲解、也没有挂起
            // 会话（恢复优先）时，先进分步讲解再做题。
            if pendingResume == nil,
               l.knowledge != nil,
               !progressStore.isLessonCompleted(lessonId),
               !progressStore.hasSeenIntro(lessonId) {
                self.showIntro = true
            }
        } catch {
            self.loadError = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
    }
}

// MARK: - Out-of-hearts gate

/// Blocking modal shown when the learner runs out of hearts mid-lesson.
/// Offers a gem refill, a review path that earns back one heart
/// (ios-lesson-7), or an exit, plus a live recharge countdown.
private struct OutOfHeartsGate: View {
    @ObservedObject var progressStore: ProgressStore
    let onRefill: () -> Void
    let onReview: () -> Void
    let onQuit: () -> Void

    private let refillCost = Economy.heartRefillCost
    @State private var tick = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var hasDueMistakes: Bool { !progressStore.dueMistakes.isEmpty }
    private var canEarnHeart: Bool {
        progressStore.canClaimReviewHeart() && progressStore.dueMistakes.count >= Economy.reviewHeartMinCorrect
    }

    var body: some View {
        LearningDialog(preferredHeight: 480) {
            VStack(spacing: 16) {
                StudyIcon(.heart, size: 72).saturation(0.45)
                Text("红心用完了").duoFont(.title).foregroundStyle(DuoColors.ink)
                if let next = progressStore.nextHeartAt {
                    Text("下一颗红心还需").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    Text(countdown(to: next)).duoNumeral(.title).foregroundStyle(DuoColors.danger)
                }
                if hasDueMistakes {
                    Text("这节课已帮你记住进度，复习完回来接着学")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted).multilineTextAlignment(.center)
                }
            }
        } actions: {
            VStack(spacing: 10) {
                Button("用宝石补满  \(refillCost)", action: onRefill)
                    .buttonStyle(ChunkyButtonStyle(progressStore.gems >= refillCost ? .secondary : .disabled))
                    .disabled(progressStore.gems < refillCost)
                if hasDueMistakes {
                    Button(canEarnHeart ? "复习答对 \(Economy.reviewHeartMinCorrect) 题补 1 颗心" : "去复习错题", action: onReview).buttonStyle(ChunkyButtonStyle(.primary))
                        .accessibilityIdentifier("hearts-review-earnback")
                }
                Button("退出练习", action: onQuit).buttonStyle(ChunkyButtonStyle(.ghost))
            }
        }
        .onReceive(timer) { _ in tick = Date(); progressStore.tickHeartRecharge() }
    }

    private func countdown(to date: Date) -> String {
        let remaining = max(0, date.timeIntervalSince(tick))
        return String(format: "%d:%02d", Int(remaining) / 60, Int(remaining) % 60)
    }
}
