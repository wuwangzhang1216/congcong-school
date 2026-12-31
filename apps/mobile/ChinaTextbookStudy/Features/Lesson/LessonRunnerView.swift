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
/// revisited after two intervening questions, or at the end of an exam.
struct LessonRunnerView: View {
    let bookId: String
    let lessonId: String
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]
    var resumesDirectly = false

    @State private var lesson: Lesson?
    @State private var loadError: String?

    // Runner state — `queue` grows when a wrong answer is re-queued.
    @State private var queue: [Question] = []
    @State private var eliminationIDs = Set<Int>()
    @State private var index: Int = 0
    @State private var phase: QuestionPhase = .answering
    @State private var currentAnswer: String = ""
    @State private var isCorrect: Bool? = nil
    @State private var solvedIDs: Set<Int> = []
    @State private var missedIDs: Set<Int> = []
    @State private var feedback = AnswerReaction()
    private var combo: Int { feedback.combo }
    @State private var maxCombo: Int = 0

    // Session persistence (ios-lesson-3 / parity-13)
    /// 本会话内累计展示过的 XP（恢复时接着累计；结算以 store 计算为准）。
    @State private var sessionXp = 0
    /// ISO8601 开始时间 —— 恢复会话时沿用原会话的时间。
    @State private var sessionStartedAt = ISO8601DateFormatter().string(from: Date())
    /// 检测到可恢复的挂起会话时弹「继续上次 / 重新开始」。
    @State private var pendingResume: ActiveLessonSession?
    @State private var sessionKey: String?
    @State private var saveFailed = false
    @State private var completedResult: LessonRunResult?

    private var displayTitle: String {
        LessonPreview.title(lessonId: lessonId, fallback: lesson?.title ?? "课堂练习")
    }

    // Feedback presentation
    @State private var mascotMood: MascotMood = .happy
    @State private var guidedHint: String?
    @State private var feedbackBubble: String = ""
    @State private var heartHint: String?
    @State private var lastAward = 0

    // Gates & effects
    @State private var showQuitConfirm = false
    @State private var showOutOfHearts = false
    @State private var showLessonSettings = false
    /// 首次进课时展示单页提示。
    @State private var showIntro = false
    /// 题目报错小旗子（Wave E2）：反馈面板 → 三选弹层。
    @State private var showReportSheet = false
    /// 报错弹层里已提交的类型（打勾反馈）。
    @State private var reportedKind: QuestionReport.Kind?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var audioPlayer = AudioPlayer.shared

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
                IntroCardView(
                    lesson: lesson,
                    knowledge: knowledge,
                    onStart: {
                        progressStore.markIntroSeen(lessonId)
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { showIntro = false }
                    },
                    onExit: { path.removeLast() }
                )
            } else if pendingResume != nil {
                lessonBackground.ignoresSafeArea().overlay { resumePromptOverlay }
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
        .task { if lesson == nil { load() } }
        .onDisappear {
            // Continue already released this turn. Leave its brief fade and
            // any new playback owned by the destination alone.
            if let completedResult, path.last == .lessonResult(completedResult) { return }
            audioPlayer.stop()
        }
    }

    @ViewBuilder
    private func runner(question q: Question) -> some View {
        // Capture the outgoing hint. Clearing it on Continue must not briefly
        // draw the solution underneath a child who is about to try again.
        let hint = guidedHint
        let repeated = index > 0 && queue[index - 1].id == q.id
        VStack(spacing: 0) {
            header.frame(maxWidth: LearningLayout.contentWidth)
            PracticeTurn(id: index, verdict: isCorrect, samePrompt: repeated) {
                content(q: q)
            } feedback: { ok in
                if let hint {
                    GuidedRetry(text: hint, reveal: { guidedHint = nil },
                                retry: { proceed(question: q) })
                } else {
                    feedbackPanel(ok: ok, question: q)
                }
            } check: {
                checkFooter(question: q)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(lessonBackground.ignoresSafeArea())
        .answerMascotPlacement(turn: index, checked: phase == .checked, feedback: feedback)
        .accessibilityHidden(showOutOfHearts || showQuitConfirm)
        .allowsHitTesting(!showOutOfHearts && !showQuitConfirm)
        .overlay { if showOutOfHearts { outOfHeartsGate } }
        .overlay { if showQuitConfirm { quitConfirmOverlay } }
        .sheet(isPresented: $showLessonSettings) { lessonSettingsSheet }
        .sheet(isPresented: $showReportSheet, onDismiss: { reportedKind = nil }) {
            reportSheet(question: q)
        }
    }

    // MARK: - Header: [X] [progress] [❤️]

    private var headerIconInk: Color {
        if contrast == .increased { return DuoColors.ink }
        return scheme == .light ? DuoColors.inkSofter : DuoColors.inkMuted
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                // 零进度（一道题都没答过）直接退出不弹挽留 —— 对齐 web。
                if let completedResult {
                    audioPlayer.stop()
                    openResult(completedResult)
                } else if phase == .checked || !solvedIDs.isEmpty || !missedIDs.isEmpty {
                    saveFailed = false
                    audioPlayer.stop()
                    HapticEngine.shared.tap()
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showQuitConfirm = true }
                } else {
                    path.removeLast()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(headerIconInk)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel("关闭")

            AnswerProgressTrack(progress: progress, position: "已完成 \(solvedIDs.count) 题，共 \(originalTotal) 题",
                                label: "本课进度", sweep: solvedIDs.count, xp: lastAward)
                .padding(.leading, 14)
                .padding(.trailing, 6)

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
                .padding(.trailing, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(isExamLesson ? "单元挑战" : "周末")，经验值乘 \(multiplier)")
                .accessibilityIdentifier(isExamLesson ? "exam-badge" : "weekend-badge")
            }

            HStack(spacing: 4) {
                StudyIcon(.heart, size: 24)
                    .keyframeAnimator(initialValue: CGFloat(1), trigger: progressStore.hearts) { [reduceMotion] heart, scale in
                        heart.scaleEffect(reduceMotion ? 1 : scale)
                    } keyframes: { _ in
                        LinearKeyframe(CGFloat(0.84), duration: 0.08)
                        CubicKeyframe(CGFloat(1.1), duration: 0.13)
                        CubicKeyframe(CGFloat(1), duration: 0.12)
                    }
                    .saturation(progressStore.hearts > 0 ? 1 : 0)
                Text("\(progressStore.hearts)")
                    .duoNumeral(.body)
                    .foregroundStyle(progressStore.hearts > 0 ? DuoColors.errorInk : DuoColors.inkMuted)
                    .contentTransition(.numericText())
                    .frame(minWidth: 12)
                    .fixedSize()
                    .animation(reduceMotion ? nil : Motion.bounce, value: progressStore.hearts)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("剩余 \(progressStore.hearts) 颗红心")
            .accessibilityIdentifier("lesson-hearts")

            // 课内快捷设置：音效 / 触感 / 自动朗读（ios-lesson-14）。
            Button {
                HapticEngine.shared.tap()
                audioPlayer.stop()
                showLessonSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(headerIconInk)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel("课堂设置")
            .accessibilityIdentifier("lesson-settings")
        }
        // Keep the header height fixed so the prompt and the scroll viewport
        // stay put as rewards appear above the track.
        .padding(.leading, 6)
        .padding(.trailing, 2)
        .padding(.top, 15)
    }

    // MARK: - In-lesson settings sheet (ios-lesson-14)

    private var lessonSettingsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("课堂设置")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)
                    .padding(.top, 18)

                SoundSettingsGroup(settings: settings)
            }
            .learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("完成") { showLessonSettings = false }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityIdentifier("lesson-settings-done")
            }
        }
        .background(DuoColors.bg)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Question content

    private func content(q: Question) -> some View {
        let retry = missedIDs.contains(q.id) && (phase == .answering || isCorrect == true)
        let turn = index
        return PracticeQuestionView(
            question: q,
            context: retry ? "再练一次" : nil,
            retry: retry, eliminating: eliminationIDs.contains(q.id), showTools: !isExamLesson, mathDesk: bookId.hasPrefix("g"),
            guidance: guidedHint, heartHint: heartHint, answer: currentAnswer,
            phase: guidedHint == nil ? phase : .answering, isCorrect: guidedHint == nil ? isCorrect : nil,
            onCompletePairs: { pairs in
                // A stale board must never award a second turn. A regular
                // lesson can skip confirmation only for a full, valid match.
                guard turn == index, !isExamLesson, !showQuitConfirm,
                      phase == .answering, queue.indices.contains(turn), queue[turn].id == q.id,
                      q.isCompletePairing(pairs) else { return false }
                check(question: q, completedPairs: pairs)
                return true
            },
            onChange: { response in
                guard turn == index, phase == .answering else { return }
                currentAnswer = response
            }
        )
        .task {
            guard turn == index, phase == .answering else { return }
            autoNarrate(q)
        }
    }

    // MARK: - Feedback panel (mascot + accent title + big CTA)

    private func feedbackPanel(ok: Bool, question: Question) -> some View {
        LearningFeedbackPanel(
            correct: ok, title: feedback.title,
            answer: question.feedbackAnswer, message: feedbackBubble, heartHint: heartHint,
            explanation: question.explanation, audio: question.audio?.explanation,
            buttonTitle: ok ? "继续" : "知道了", mood: mascotMood,
            reactionKey: index + 1,
            onReport: { audioPlayer.stop(); HapticEngine.shared.tap(); showReportSheet = true },
            onContinue: { proceed(question: question) }
        )
    }

    // MARK: - Report sheet (Wave E2 小旗子)

    /// 三选报错弹层。选中即写入本地 reports 列表（不上传），打勾致谢后自动收起。
    private func reportSheet(question: Question) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("这道题怎么了？")
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 18)

                Text("反馈仅保存在本机，可在「设置」中查看。")
                    .duoFont(.body)
                    .foregroundStyle(DuoColors.inkMuted)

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
                    .buttonStyle(StudyPressStyle())
                    .disabled(reportedKind != nil)
                    .accessibilityIdentifier("report-\(kind.rawValue)")
                }

                if reportedKind != nil {
                    Text("已记录，谢谢！")
                        .duoFont(.body, weight: .bold)
                        .foregroundStyle(DuoColors.successInk)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .transition(.scale.combined(with: .opacity))
                }

            }
            .learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button(reportedKind == nil ? "取消" : "完成") { showReportSheet = false }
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
        withAnimation(reduceMotion ? nil : Motion.bounce) { reportedKind = kind }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            showReportSheet = false
        }
    }

    // MARK: - Check footer

    private func checkFooter(question: Question) -> some View {
        let empty = !question.canSubmit(currentAnswer)
        return LearningActionDock(showsDivider: false) {
            if question.type == .matching && !isExamLesson && empty {
                Text("配齐后自动检查")
                    .duoFont(.body, weight: .semibold)
                    .foregroundStyle(DuoColors.inkMuted)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("pair-completion-hint")
            } else {
                Button { check(question: question) } label: {
                    AnswerCheckLabel(question: question, ready: !empty, eliminating: eliminationIDs.contains(question.id))
                }
                .buttonStyle(ChunkyButtonStyle(.primary))
                .disabled(empty)
                // A selection animation belongs to its tile. Keep the new
                // enabled state immediately reachable, even at larger text sizes.
                .transaction(value: empty) { change in
                    change.animation = nil
                    change.disablesAnimations = true
                }
                .accessibilityIdentifier("检查答案")
            }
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

    private var pauseSummary: String {
        if saveFailed { return "进度没能保存，请再试一次。" }
        let retries = missedIDs.subtracting(solvedIDs).count
        if retries > 0 {
            return "做过 \(solvedIDs.count + retries) 道题，其中 \(retries) 道还要再试。下次可以接着做。"
        }
        return "已完成 \(solvedIDs.count) / \(originalTotal) 题。下次回来可以接着做。"
    }

    private var quitConfirmOverlay: some View {
        LearningDialog(onDismiss: { showQuitConfirm = false }) {
            VStack(spacing: 16) {
                MascotView(mood: .think, size: 92)
                Text("先休息一下？").duoFont(.heading).foregroundStyle(DuoColors.ink)
                Text(pauseSummary)
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            }.multilineTextAlignment(.center)
        } actions: {
            VStack(spacing: 10) {
                Button("继续做题") { HapticEngine.shared.tap(); showQuitConfirm = false }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                Button("保存并退出") {
                    guard isCurrentLesson else { return }
                    guard persistSession() else { saveFailed = true; return }
                    path.removeLast()
                }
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
                Text(displayTitle).duoFont(.heading).foregroundStyle(DuoColors.ink)
                Text("还剩 \(pendingResume?.queueIds.count ?? 0) 道题。重新开始会清除本课进度。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            }.multilineTextAlignment(.center)
        } actions: {
            VStack(spacing: 10) {
                Button("继续上次") {
                    HapticEngine.shared.tap()
                    if let session = pendingResume { applyResume(session) }
                    pendingResume = nil
                }
                .buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("lesson-resume")
                Button("重新开始") {
                    progressStore.clearLessonSession(for: lessonId)
                    pendingResume = nil
                    load()
                }
                    .buttonStyle(ChunkyButtonStyle(.ghost)).accessibilityIdentifier("lesson-restart")
            }
        }
    }

    private func autoNarrate(_ q: Question) {
        guard settings.autoNarrate, !settings.isMuted else { return }
        audioPlayer.narrate(q)
    }

    // MARK: - Actions

    private func check(question: Question, completedPairs: String? = nil) {
        guard phase == .answering, queue.indices.contains(index), queue[index].id == question.id else { return }
        let submitted = completedPairs ?? currentAnswer
        guard question.canSubmit(submitted) else { return }
        if let completedPairs { currentAnswer = completedPairs }
        // When the last tap is a listening tile, its word has only just
        // started. Let the learner hear it, with a quieter verdict underneath.
        let finishingWord = completedPairs != nil && question.practiceMode == .listenPairs
            && audioPlayer.isPlaying && audioPlayer.spokenQuestion.map(question.options.contains) == true
        if !finishingWord { audioPlayer.stop() }
        let ok = Grade.gradeAnswer(question: question, userAnswer: submitted)
        let repeated = missedIDs.contains(question.id)
        feedback.grade(ok, english: bookId.hasPrefix("english-"), corrected: repeated)
        heartHint = nil
        guidedHint = nil

        withAnimation(reduceMotion ? nil : Motion.showVerdict) {
            phase = .checked
            isCorrect = ok
        }

        if ok {
            solvedIDs.insert(question.id)
            maxCombo = max(maxCombo, combo)
            feedback.play()
            // Per-correct XP floater — mirrors the real per-question rate,
            // doubled on weekends / in unit challenges so the promise matches
            // the payout (both stack, same as the settlement formula).
            let floatXp = Economy.xpPerCorrect
                * (isExamLesson ? Economy.examXpMultiplier : 1)
                * (Economy.isWeekend() ? Economy.weekendXpMultiplier : 1)
            // Re-answered mistakes count toward mastery, not first-try XP.
            if !missedIDs.contains(question.id) {
                sessionXp += floatXp
                lastAward = floatXp
            }
        } else {
            let firstHeartLoss = missedIDs.isEmpty && progressStore.hearts > 0
            missedIDs.insert(question.id)
            progressStore.recordLessonMiss(lessonId: lessonId, lessonTitle: displayTitle,
                                           question: question, repeated: repeated) { remaining in
                if StudyCoach.guide(question, repeated: repeated, exam: isExamLesson, hearts: remaining) {
                    guidedHint = StudyCoach.authored(question)
                }
                feedback.play(guided: guidedHint != nil)
                let slot = guidedHint != nil ? index + 1 : LessonRhythm.retryPosition(
                    after: index, count: queue.count, exam: isExamLesson
                )
                queue.insert(question, at: slot)
                let gap = slot - index - 1
                feedbackBubble = gap == 0 ? "" : "再练 \(gap) 题后回来试试"
                if repeated { heartHint = "订正不扣心，放心再试" }
                if firstHeartLoss { heartHint = "这次用掉 1 颗心，还剩 \(remaining) 颗" }
                return sessionSnapshot()
            }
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
        if ok { feedbackBubble = "" }

        // Commit on the final check so leaving from feedback cannot replay it.
        if solvedIDs.count == originalTotal {
            commitResult()
        } else if ok {
            // A miss already saved its retry queue with the heart and SRS entry.
            persistSession()
        }
    }

    /// Before submission keep the current turn. On feedback only keep the
    /// unplayed tail, including any scheduled retries in their exact positions.
    private func sessionSnapshot() -> ActiveLessonSession? {
        let start = phase == .checked ? index + 1 : index
        guard let sessionKey, queue.indices.contains(start), completedResult == nil else { return nil }
        return ActiveLessonSession(
            bookId: bookId,
            lessonId: lessonId,
            queueIds: queue[start...].map(\.id),
            solvedIds: Array(solvedIDs).sorted(),
            missedIds: Array(missedIDs).sorted(),
            combo: combo,
            maxCombo: maxCombo,
            sessionXp: sessionXp,
            startedAt: sessionStartedAt,
            contentKey: sessionKey
        )
    }

    @discardableResult
    private func persistSession() -> Bool {
        guard let session = sessionSnapshot() else { return false }
        return progressStore.upsertLessonSession(session)
    }

    /// Restore runner state from a persisted session (resume path).
    private func applyResume(_ session: ActiveLessonSession) {
        guard let lesson else { return }
        let byId = Dictionary(uniqueKeysWithValues: lesson.questions.map { ($0.id, $0) })
        queue = session.queueIds.compactMap { byId[$0] }
        index = 0
        solvedIDs = Set(session.solvedIds).intersection(byId.keys)
        missedIDs = Set(session.missedIds).intersection(byId.keys)
        feedback = AnswerReaction(combo: session.combo)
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
        if !isCorrectValue && progressStore.hearts <= 0 && queue.dropFirst(index + 1).contains(where: { !missedIDs.contains($0.id) }) {
            audioPlayer.stop()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showOutOfHearts = true }
            return
        }
        audioPlayer.advanceTurn(toResult: completedResult != nil)
        advance()
    }

    private var isCorrectValue: Bool { isCorrect ?? false }

    private func advance() {
        // progressTick 只在进度条真正前进(答对后的「继续」)时播(ios-lesson-20);
        // 答错后的「知道了」不推进进度，沿用普通按钮的短音和轻触感。
        if let completedResult {
            openResult(completedResult)
        } else {
            if isCorrectValue { SFXEngine.shared.play(.progressTick) }
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.nextQuestion) {
                guidedHint = nil
                lastAward = 0
                index += 1
                currentAnswer = ""
                isCorrect = nil
                phase = .answering
            }
        }
    }

    private func commitResult() {
        guard completedResult == nil else { return }
        // 首答口径：missedIDs 记录的是「首答就错过」的题，correctCount = 首答答对数。
        let correctCount = originalTotal - missedIDs.count
        let outcome = progressStore.completeLesson(lessonId: lessonId, correctCount: correctCount, questionCount: originalTotal, assessed: lesson?.questions ?? [], missed: missedIDs)
        completedResult = LessonRunResult(
            bookId: bookId, lessonId: lessonId, lessonTitle: displayTitle,
            questionCount: originalTotal, correctCount: correctCount, outcome: outcome, missedIDs: missedIDs
        )
    }

    private var isCurrentLesson: Bool {
        path.last == .lesson(bookId: bookId, lessonId: lessonId)
            || path.last == .resumeLesson(bookId: bookId, lessonId: lessonId)
    }

    private func openResult(_ result: LessonRunResult) {
        guard isCurrentLesson else { return }
        HapticEngine.shared.prepareForCompletion()
        path[path.count - 1] = .lessonResult(result)
    }

    private func load() {
        do {
            let source = try DataLoader.shared.loadLesson(bookId: bookId, lessonId: lessonId)
            let l = CampusScene.lesson(source, resuming: progressStore.activeSession(for: lessonId))
            guard !l.questions.isEmpty else {
                loadError = "这节课还没有题目，请返回课本检查下载。"
                return
            }
            self.lesson = l
            sessionKey = LessonSessionCompatibility.contentKey(l)
            self.queue = l.questions
            eliminationIDs = LessonRhythm.eliminationIDs(l.questions, exam: isExamLesson)
            // 检测挂起会话（ios-lesson-3）：有实际进度才值得弹恢复层。
            if let session = progressStore.activeSession(for: lessonId),
               !session.solvedIds.isEmpty || !session.missedIds.isEmpty {
                if LessonSessionCompatibility.canResume(session, lesson: l),
                   LessonSessionCompatibility.hasValidQueue(session, lesson: l) {
                    if resumesDirectly {
                        applyResume(session)
                        return
                    }
                    self.pendingResume = session
                } else {
                    progressStore.clearLessonSession(for: lessonId)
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
