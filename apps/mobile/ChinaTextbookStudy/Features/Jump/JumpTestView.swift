import SwiftUI

/// 跳级测试（Wave E2，jump ahead）—— 锁定单元 banner「⚡ 跳到这里」入口。
///
/// 口径（双端一致）：
///   - 从目标单元之前所有单元的课程题库均匀抽 15 题，无课前讲解、无跳过；
///   - 每题只答一次（答错不重练、不扣心、不进错题本 —— 合成会话）；
///   - 正确率 ≥ 0.80 通过：前置未完成课程批量 completed{stars:1, accuracy:0.8}，
///     不发 XP / 宝石，庆祝后回路径（视口自动落到新当前节点）；
///   - 失败：扣 1 颗红心，可换一套题重试（0 心时给补心入口）。
struct JumpTestView: View {
    let bookId: String
    let unitNumber: Int
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]

    private enum Stage {
        case briefing        // 规则说明
        case running         // 做题中
        case passed(Int)     // 通过（解锁课程数）
        case failed(Int)     // 未通过（答对题数）
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .briefing
    @State private var questions: [Jump.SampledQuestion] = []
    /// 前置未完成课程 id（通过时批量标记）。
    @State private var priorUncompletedIds: [String] = []
    @State private var loadError: String?
    @State private var targetUnitLabel: String?
    private var unitDisplayLabel: String { targetUnitLabel ?? "第 \(unitNumber) 单元" }
    @State private var attempt = 1

    // Runner state（轻量：一题一次，不重练）
    @State private var index = 0
    @State private var currentAnswer = ""
    @State private var phase: LessonRunnerView.QuestionPhase = .answering
    @State private var isCorrect: Bool?
    @State private var feedback = AnswerReaction()
    @State private var correctCount = 0
    @State private var showConfetti = false
    @State private var showQuitConfirm = false

    private var total: Int { questions.isEmpty ? Jump.testSize : questions.count }
    private var progress: Double { Double(index + (phase == .checked ? 1 : 0)) / Double(total) }
    private var accuracy: Double { Double(correctCount) / Double(total) }

    var body: some View {
        Group {
            switch stage {
            case .briefing:
                briefing
            case .running:
                if let loadError {
                    errorView(loadError)
                } else if index < questions.count {
                    runner(question: questions[index].question)
                } else {
                    ProgressView().tint(DuoColors.primary)
                }
            case .passed(let unlocked):
                passedView(unlocked: unlocked)
            case .failed(let correct):
                failedView(correct: correct)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DuoColors.bg.ignoresSafeArea())
        .navigationBarHidden(true)
        .task { prepare() }
        .onDisappear { AudioPlayer.shared.stop() }
    }

    // MARK: - Briefing

    private var briefing: some View {
        VStack(spacing: 0) {
            HStack { closeButton; Spacer() }.padding(.horizontal, 12)
            LearningCelebrationBody {
                VStack(spacing: 18) {
                    Spacer(minLength: 12)
                    MascotView(mood: .wave, size: 150)
                        .accessibilityHidden(true)
                    Text(questions.isEmpty ? "跳级测试" : "跳到\(unitDisplayLabel)？")
                        .duoFont(.title, weight: .heavy)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                    if !questions.isEmpty {
                        Text("共 \(total) 题，答对 \(Int(ceil(Double(total) * Jump.passAccuracy))) 题即可通过")
                            .duoFont(.subhead, weight: .bold).foregroundStyle(DuoColors.ink)
                            .multilineTextAlignment(.center)
                        Text("未通过扣 1 颗红心，可以重试。\n跳过的课不奖励经验和宝石。")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .multilineTextAlignment(.center).lineSpacing(5)
                    }
                    if let loadError { Text(loadError).duoFont(.caption).foregroundStyle(DuoColors.errorInk) }
                    Spacer(minLength: 12)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    if loadError != nil {
                        Button("重新载入") { prepare() }.buttonStyle(ChunkyButtonStyle(.secondary))
                    } else {
                        Button("开始测试") {
                            HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
                            withAnimation(reduceMotion ? nil : Motion.reveal) { stage = .running }
                        }
                        .buttonStyle(ChunkyButtonStyle(questions.isEmpty ? .disabled : .primary))
                        .disabled(questions.isEmpty).accessibilityIdentifier("jump-start")
                    }
                    Button("暂不跳级") { path.removeLast() }.buttonStyle(StudyTextActionStyle())
                }
            }
        }
    }

    // MARK: - Runner

    @ViewBuilder
    private func runner(question q: Question) -> some View {
        VStack(spacing: 0) {
            LearningActivityHeader(progress: progress, position: "第 \(index + 1) 题，共 \(total) 题", onClose: close)
            .frame(maxWidth: LearningLayout.contentWidth)

            let turn = index
            PracticeTurn(id: "jump-\(attempt)-\(turn)", verdict: isCorrect) {
                PracticeQuestionView(
                    question: q, context: "跳级测试 · 每题只有一次机会",
                    answer: currentAnswer, phase: phase, isCorrect: isCorrect,
                    onChange: { if turn == index && phase == .answering { currentAnswer = $0 } }
                )
                .task {
                    if turn == index && phase == .answering && SettingsStore.shared.autoNarrate { AudioPlayer.shared.narrate(q) }
                }
            } feedback: { ok in
                jumpFeedback(ok: ok, question: q)
            } check: {
                checkFooter(question: q)
            }
        }
        .answerMascotPlacement(turn: index, checked: phase == .checked, feedback: feedback)
        .overlay { if showQuitConfirm { quitConfirmOverlay } }
    }

    private func checkFooter(question: Question) -> some View {
        let empty = !question.canSubmit(currentAnswer)
        return LearningActionDock {
          Button {
            guard phase == .answering else { return }
            AudioPlayer.shared.stop()
            let ok = Grade.gradeAnswer(question: question, userAnswer: currentAnswer)
            withAnimation(reduceMotion ? nil : Motion.showVerdict) {
                phase = .checked
                isCorrect = ok
            }
            // Each jump question is graded once and cannot spend a heart.
            feedback.grade(ok, english: bookId.hasPrefix("english-"))
            feedback.play()
            if ok { correctCount += 1 }
        } label: { AnswerCheckLabel(question: question, ready: !empty) }
            .buttonStyle(ChunkyButtonStyle(empty ? .disabled : .primary))
            .disabled(empty)
            .accessibilityIdentifier("检查答案")
        }
    }

    private func jumpFeedback(ok: Bool, question: Question) -> some View {
        LearningFeedbackPanel(correct: ok, title: feedback.title, answer: question.feedbackAnswer,
                              explanation: question.explanation, audio: question.audio?.explanation,
                              buttonTitle: index + 1 >= total ? "看结果" : "继续",
                              reactionKey: index + 1, onContinue: { advance() })
    }

    private func advance() {
        guard phase == .checked else { return }
        AudioPlayer.shared.advanceTurn()
        if index + 1 >= total {
            finish()
        } else {
            if isCorrect == true { SFXEngine.shared.play(.progressTick) }
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.nextQuestion) {
                index += 1
                currentAnswer = ""
                isCorrect = nil
                phase = .answering
            }
        }
    }

    private func finish() {
        if accuracy >= Jump.passAccuracy {
            // 通过：前置未完成课程批量标记（无 XP / 宝石），庆祝。
            let unlocked = progressStore.applyJumpUnlock(lessonIds: priorUncompletedIds)
            SFXEngine.shared.play(.complete)
            HapticEngine.shared.success()
            withAnimation(reduceMotion ? nil : Motion.reveal) { stage = .passed(unlocked) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showConfetti = true }
        } else {
            // 失败：扣 1 颗红心，可重试。
            progressStore.loseHeart()
            SFXEngine.shared.play(.heartLoss)
            HapticEngine.shared.heartLoss()
            withAnimation(reduceMotion ? nil : Motion.reveal) { stage = .failed(correctCount) }
        }
    }

    // MARK: - Passed

    private func passedView(unlocked: Int) -> some View {
        LearningCelebrationBody {
            VStack(spacing: 18) {
                Spacer()
                MascotView(mood: .proud, size: 110, reactTo: .levelup)
                Text("跳级成功！").duoFont(.display).foregroundStyle(DuoColors.ink)
                Text("正确率 \(Int(round(accuracy * 100)))%，前面的 \(unlocked) 节课已解锁")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted).multilineTextAlignment(.center)
                Text("从\(unitDisplayLabel)继续探索吧！").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                Spacer()
            }
        }
        .overlay { ConfettiView(active: !reduceMotion && showConfetti).allowsHitTesting(false) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button("回到路线") { HapticEngine.shared.tap(); path.removeAll() }
                    .buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("jump-pass-continue")
            }
        }
    }

    // MARK: - Failed

    private func failedView(correct: Int) -> some View {
        let canRetry = progressStore.hearts > 0
        let canRefill = progressStore.gems >= Economy.heartRefillCost
        return LearningCelebrationBody {
            VStack(spacing: 18) {
                Spacer()
                MascotView(mood: .think, size: 110)
                Text("这次答对 \(correct) 题").duoFont(.title).foregroundStyle(DuoColors.ink)
                Text("再答对 \(max(1, Int(ceil(Double(total) * Jump.passAccuracy)) - correct)) 题就能通过。可以回到路线练一练，也可以再试一次。")
                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted).multilineTextAlignment(.center)
                Label("已扣 1 颗心 · 剩余 \(progressStore.hearts)", systemImage: "heart.fill")
                    .duoFont(.caption).foregroundStyle(DuoColors.errorInk)
                Spacer()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    if canRetry {
                        Button("换一套题再试") { HapticEngine.shared.tap(); retry() }
                            .buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("jump-retry")
                    } else {
                        Button("补满红心再试  \(Economy.heartRefillCost) 宝石") {
                            if progressStore.buyHeartRefill(cost: Economy.heartRefillCost) { HapticEngine.shared.success(); retry() }
                        }
                        .buttonStyle(ChunkyButtonStyle(canRefill ? .secondary : .disabled)).disabled(!canRefill)
                    }
                    Button("下次再来") { path.removeLast() }.buttonStyle(ChunkyButtonStyle(.ghost))
                }
            }
        }
    }

    /// 换一套题重试：新 seed 重抽，状态清零。
    private func retry() {
        attempt += 1
        index = 0
        correctCount = 0
        feedback = .init()
        currentAnswer = ""
        isCorrect = nil
        phase = .answering
        sampleQuestions()
        withAnimation(reduceMotion ? nil : Motion.reveal) { stage = .running }
    }

    // MARK: - Quit confirm

    private func close() {
        AudioPlayer.shared.stop()
        if case .running = stage, index > 0 || phase == .checked {
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showQuitConfirm = true }
        } else {
            path.removeLast()
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(DuoColors.inkMuted)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel("关闭")
    }

    private var quitConfirmOverlay: some View {
        LearningDialog(onDismiss: { showQuitConfirm = false }) {
            VStack(spacing: 16) {
                MascotView(mood: .think, size: 92)
                Text("退出跳级测试？").duoFont(.heading).foregroundStyle(DuoColors.ink)
                Text("退出不扣红心，下次从头开始。").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }.multilineTextAlignment(.center)
        } actions: {
            VStack(spacing: 10) {
                Button("继续测试") { showQuitConfirm = false }.buttonStyle(ChunkyButtonStyle(.primary))
                Button("退出") { path.removeLast() }.buttonStyle(ChunkyButtonStyle(.ghost)).accessibilityIdentifier("jump-quit")
            }
        }
    }

    // MARK: - Error

    private func errorView(_ message: String) -> some View {
        VStack(spacing: Space.m) {
            Text("加载失败").duoFont(.heading)
            Text(message).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            Button("返回") { path.removeLast() }
                .buttonStyle(ChunkyButtonStyle(.ghost))
                .padding(.horizontal, 40)
        }
        .padding()
    }

    // MARK: - Data

    /// 收集目标单元之前所有普通课（kp 课，不含单元挑战）的题库与
    /// 未完成课程清单，然后抽第一套题。
    private func prepare() {
        loadError = nil
        do {
            let outline = try DataLoader.shared.loadOutline(bookId: bookId)
            targetUnitLabel = outline.units.first(where: { $0.unitNumber == unitNumber })?.label
            let priorMetas = outline.priorLessonMetas(bookId: bookId, beforeUnit: unitNumber)
            guard !priorMetas.isEmpty else {
                loadError = "前面没有可以测试的课程"
                return
            }
            priorUncompletedIds = priorMetas
                .map(\.id)
                .filter { !progressStore.isLessonCompleted($0) }
            jumpSources = priorMetas.compactMap { meta in
                guard let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: meta.id),
                      !lesson.questions.isEmpty
                else { return nil }
                return Jump.QuestionSource(lessonId: meta.id, questions: lesson.questions)
            }
            guard !jumpSources.isEmpty else {
                loadError = "题库还没下载好，先回去下载课本吧"
                return
            }
            sampleQuestions()
        } catch {
            loadError = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
    }

    /// 前置课程题库缓存（重试重抽不用重读文件）。
    @State private var jumpSources: [Jump.QuestionSource] = []

    private func sampleQuestions() {
        questions = Jump.sampleQuestions(
            sources: jumpSources,
            seed: "jump-\(bookId)-u\(unitNumber)-\(attempt)-\(progressStore.leagueSalt ?? "local")"
        )
    }
}
