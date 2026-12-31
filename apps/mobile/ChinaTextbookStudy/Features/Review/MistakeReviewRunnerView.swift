import SwiftUI

extension Notification.Name {
    static let reviewReturnToLearning = Notification.Name("reviewReturnToLearning")
}

/// Each retry is a subset of the last pass. Its questions have already
/// advanced today's review task unless the learner continued past midnight.
struct ReviewTaskCredit {
    private var lastDay: String?

    mutating func take(_ count: Int, now: Date) -> Int {
        let today = SRS.todayString(now: now)
        guard today != lastDay else { return 0 }
        lastDay = today
        return count
    }
}

/// Walks the SRS-due mistakes one at a time — same tactile feel as a lesson,
/// but no hearts are lost and finishing awards review XP.
struct MistakeReviewRunnerView: View {
    @ObservedObject var progressStore: ProgressStore
    @Binding var path: [AppRoute]
    var focus: [MistakeEntry]? = nil

    @ObservedObject private var downloader = AssetDownloader.shared
    @State private var preparing = true
    @State private var downloadEntry: ManifestEntry?
    @State private var preparationError: String?

    @State private var queue: [MistakeEntry] = []
    @State private var index: Int = 0
    @State private var phase: LessonRunnerView.QuestionPhase = .answering
    @State private var currentAnswer: String = ""
    @State private var isCorrect: Bool? = nil
    @State private var feedback = AnswerReaction()
    @State private var correcting = false
    @State private var correctCount: Int = 0
    @State private var missed: [MistakeEntry] = []
    @State private var taskCredit = ReviewTaskCredit()
    @State private var awarded = false
    @State private var nextLesson: PathLessonMeta?
    /// 本轮真的领到了那颗心（content-7 断心联动）；结算页展示用。
    /// 只由 `claimReviewHeartIfEligible` 的返回值决定 —— 领没领得成由 store
    /// 的按天账本说了算，这里的 @State 只负责显示（iosretention-4）。
    @State private var heartRewarded = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private let xpPerCorrect = 5

    /// A lesson result can enter review directly while the learning tab is
    /// underneath. "返回错题本" must still return to the actual review tab.
    private var completedLesson: LessonRunResult? {
        guard case let .lessonResult(result)? = path.dropLast().last else { return nil }
        return result
    }

    private var returnsToNotebook: Bool { focus == nil || completedLesson != nil }

    private func exitToReview() {
        path = returnsToNotebook ? [.review] : []
    }

    private func exitToLearning() {
        HapticEngine.shared.tap()
        if let completedLesson, let nextLesson, progressStore.hearts > 0 {
            path = [.lesson(bookId: completedLesson.bookId, lessonId: nextLesson.id)]
        } else {
            NotificationCenter.default.post(name: .reviewReturnToLearning, object: nil)
        }
    }

    private func loadNextLesson() {
        guard let result = completedLesson, progressStore.hearts > 0,
              let outline = try? DataLoader.shared.loadOutline(bookId: result.bookId) else { return }
        nextLesson = result.nextPlayableLesson(in: outline.pathLessonMetas(bookId: result.bookId), store: progressStore)
    }

    var body: some View {
        Group {
            if let entry = downloadEntry {
                VStack(spacing: 16) {
                    Text("先更新语文教材，再复习拼音").duoFont(.heading)
                    BookDownloadCard(entry: entry, downloader: downloader) { Task { await prepareReview() } }
                }.padding(20)
            } else if let error = preparationError {
                VStack(spacing: 16) {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .duoFont(.body).foregroundStyle(DuoColors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("重试") { Task { await prepareReview() } }.buttonStyle(ChunkyButtonStyle(.secondary))
                }.padding(20)
            } else if preparing {
                VStack(spacing: Space.l) {
                    StudyIcon(.book, size: 54).accessibilityHidden(true)
                    ProgressView("正在准备错题…")
                        .duoFont(.body).tint(DuoColors.linkInk)
                        .foregroundStyle(DuoColors.ink)
                }
            } else if queue.isEmpty {
                emptyState
            } else if index >= queue.count {
                summary
            } else {
                runner
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .toolbar(preparing || preparationError != nil || downloadEntry != nil ? .visible : .hidden, for: .navigationBar)
        .task { if queue.isEmpty { await prepareReview() } }
        .onDisappear { AudioPlayer.shared.stop() }
    }

    @MainActor
    private func prepareReview() async {
        preparing = true
        preparationError = nil
        downloadEntry = nil
        defer { preparing = false }
        let due = focus.map(SRS.distinctEntries) ?? progressStore.dueMistakes
        let books = Set(due.compactMap { Backup.bookId(fromLessonId: $0.lessonId) }.filter(ReviewContentResolver.isPinyinBook))
        func ready(_ book: String) -> Bool {
            let directory = DataLoader.shared.sandboxDataRoot.appendingPathComponent("books/\(book)")
            return downloader.isBookDownloaded(book) && ReviewContentResolver.hasPinyinReferences(in: directory)
        }
        if !books.isEmpty && !books.allSatisfy(ready) {
            // Old cached manifests cannot authorize old letter audio. Updated
            // local books remain reviewable offline without a network wait.
            let fetched: Bool
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    defer { group.cancelAll() }
                    group.addTask { @MainActor in _ = try await downloader.loadManifest() }
                    group.addTask { try await Task.sleep(nanoseconds: 10_000_000_000); throw URLError(.timedOut) }
                    _ = try await group.next()
                }
                fetched = true
            } catch { fetched = false }
            for book in books.sorted() {
                if !ready(book) {
                    guard fetched, let entry = downloader.manifest?.books.first(where: { $0.bookId == book }) else {
                        preparationError = "请联网更新语文教材资源后，再复习拼音。原错题和成绩已保留。"
                        return
                    }
                    downloadEntry = entry
                    return
                }
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uitest"), focus?.first?.lessonId == "ux-fixture" {
            queue = due
            return
        }
        #endif
        queue = ReviewContentResolver.currentEntries(due)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            MascotView(mood: .proud, size: 96)
            Text("没有要复习的错题").duoFont(.heading).foregroundStyle(DuoColors.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                Button(returnsToNotebook ? "返回错题本" : "回到路线", action: exitToReview).buttonStyle(ChunkyButtonStyle(.primary))
            }
        }
    }

    private func summaryIllustration(strongResult: Bool) -> some View {
        let stars: [(size: CGFloat, x: CGFloat, y: CGFloat)] = [(32, -77, -22), (18, 77, -55), (24, 88, 23)]
        let ready = awarded || reduceMotion
        return ZStack {
            Circle().fill(strongResult ? DuoColors.bee.opacity(0.12) : DuoColors.selectedFill)
                .frame(width: 154, height: 154)
            MascotView(mood: strongResult ? .proud : .think, size: 154, reactTo: strongResult ? .levelup : nil)
            if strongResult {
                ForEach(stars.indices, id: \.self) { index in
                    let star = stars[index]
                    StudyIcon(.star, size: star.size)
                        .rotationEffect(.degrees(index == 0 ? -20 : 18))
                        .scaleEffect(ready ? 1 : 0.35)
                        .offset(x: star.x, y: ready ? star.y : 0)
                        .animation(reduceMotion ? nil : Motion.bounce.delay(Double(index) * 0.1), value: awarded)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var summary: some View {
        let strongResult = Double(correctCount) / Double(max(1, queue.count)) >= Economy.twoStarAccuracy
        let schedule = ReviewSchedule(bank: progressStore.progress.mistakesBank, round: queue)
        let graduatedCount = schedule[.mastered].count
        let retry = schedule.retryEntries(from: missed)
        let rewards = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return LearningCelebrationBody {
            VStack(spacing: 20) {
                summaryIllustration(strongResult: strongResult)
                Text("复习完成！").duoFont(.title, weight: .heavy).foregroundStyle(DuoColors.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("答对 \(correctCount) / \(queue.count)").duoFont(.subhead, weight: .bold)
                    .foregroundStyle(strongResult ? DuoColors.successInk : DuoColors.inkMuted)
                    .accessibilityLabel("共 \(queue.count) 题，答对 \(correctCount) 题")

                if !schedule.nextPractice.isEmpty {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "calendar.badge.clock")
                                .foregroundStyle(DuoColors.linkInk).accessibilityHidden(true)
                            Text(schedule.nextPractice)
                                .duoFont(.subhead, weight: .bold).foregroundStyle(DuoColors.ink)
                                .accessibilityIdentifier("review-next-practice")
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                    .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
                }

                if correctCount > 0 || heartRewarded {
                    rewards {
                        HStack(spacing: 6) {
                            StudyIcon(.bolt, size: 28)
                            Text("+\(correctCount * xpPerCorrect) XP").duoNumeral(.subhead)
                        }
                        .foregroundStyle(DuoColors.linkInk)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(DuoColors.surface, in: .capsule)
                        .overlay { Capsule().strokeBorder(DuoColors.bee, lineWidth: 2) }
                        .scaleEffect(awarded || reduceMotion ? 1 : 0.78)
                        .animation(reduceMotion ? nil : Motion.reveal.delay(0.24), value: awarded)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("获得 \(correctCount * xpPerCorrect) 点经验")

                        if heartRewarded {
                            HStack(spacing: 6) {
                                StudyIcon(.heart, size: 28)
                                Text("+1").duoNumeral(.subhead)
                            }
                            .foregroundStyle(DuoColors.errorInk)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(DuoColors.danger.opacity(0.12), in: .capsule)
                            .accessibilityLabel("恢复一颗红心")
                        }
                    }
                }

                if graduatedCount > 0 {
                    Label("已掌握 \(graduatedCount) 题", systemImage: "checkmark.seal.fill")
                        .duoFont(.subhead).foregroundStyle(DuoColors.successInk)
                        .accessibilityIdentifier("review-mastered")
                }

            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    if !retry.isEmpty {
                        Button(retry.count == 1 ? "再练这题" : "再练这 \(retry.count) 题") {
                            retryMisses(retry)
                        }
                        .buttonStyle(ChunkyButtonStyle(.primary))
                        .accessibilityIdentifier("review-result-retry")
                    }
                    if returnsToNotebook {
                        Button("返回错题本", action: exitToReview)
                            .buttonStyle(StudyTextActionStyle())
                            .accessibilityIdentifier("review-result-done")
                    }
                    Button(action: exitToLearning) {
                        if let nextLesson, progressStore.hearts > 0 {
                            let label = nextLesson.title
                            Text(typeSize.isAccessibilitySize || !(1...12).contains(label.count)
                                 ? "开始下一课" : "下一课 · \(label)")
                        } else {
                            Text("回到路线")
                        }
                    }
                    .buttonStyle(ChunkyButtonStyle(retry.isEmpty ? .primary : .ghost))
                    .accessibilityIdentifier(returnsToNotebook ? "review-result-continue" : "review-result-done")
                }
            }
        }
        .onAppear {
            guard !awarded else { return }
            awarded = true
            // Retries contain only unsolved questions, so each correct answer
            // earns XP once. Settle XP, task progress and hearts on the same day.
            let now = Date()
            let reviewed = taskCredit.take(queue.count, now: now)
            progressStore.awardReviewXP(correctCount * xpPerCorrect, reviewedCount: reviewed, now: now)
            // content-7 断心联动：走完一整轮到期错题，缺心时补 1 颗。
            // 领取资格（最低答对数 + 按天账本）全在 store 里判，@State 挡不住
            // 「答错→立刻到期→再刷一轮」的循环（iosretention-4）。
            heartRewarded = progressStore.claimReviewHeartIfEligible(
                correctCount: correctCount,
                now: now
            )
            loadNextLesson()
            if correctCount > 0 {
                SFXEngine.shared.play(.complete)
                HapticEngine.shared.success()
            } else {
                HapticEngine.shared.tap()
            }
        }
    }

    private var runner: some View {
        let entry = queue[index]
        let q = entry.question
        return VStack(spacing: 0) {
            LearningActivityHeader(progress: Double(index + (phase == .checked ? 1 : 0)) / Double(max(queue.count, 1)),
                                   position: "\(index + 1)/\(queue.count)", showsMute: true,
                                   onClose: exitToReview)
                .frame(maxWidth: LearningLayout.contentWidth)
            let turn = index
            PracticeTurn(id: turn, verdict: isCorrect) {
                PracticeQuestionView(
                    question: q, context: completedLesson != nil ? "本课订正 · 不扣红心" : (focus == nil ? "复习错题 · 不扣红心" : "专项练习 · 不扣红心"),
                    mathDesk: entry.lessonId.hasPrefix("g"), answer: currentAnswer, phase: phase, isCorrect: isCorrect,
                    onChange: { if turn == index && phase == .answering { currentAnswer = $0 } }
                )
                .task {
                    if turn == index && phase == .answering && SettingsStore.shared.autoNarrate { AudioPlayer.shared.narrate(q) }
                }
            } feedback: { ok in
                LearningFeedbackPanel(correct: ok, title: feedback.title, answer: q.feedbackAnswer,
                                      explanation: q.explanation, audio: q.audio?.explanation,
                                      buttonTitle: index + 1 >= queue.count ? "完成复习" : "继续",
                                      reactionKey: index + 1, onContinue: { advance() })
            } check: {
                LearningActionDock {
                    Button { check(entry: entry) } label: { AnswerCheckLabel(question: q, ready: q.canSubmit(currentAnswer)) }
                        .buttonStyle(ChunkyButtonStyle(!q.canSubmit(currentAnswer) ? .disabled : .primary))
                        .disabled(!q.canSubmit(currentAnswer))
                        .accessibilityIdentifier("检查答案")
                }
            }
        }
        .answerMascotPlacement(turn: index, checked: phase == .checked, feedback: feedback)
    }

    private func check(entry: MistakeEntry) {
        guard phase == .answering else { return }
        AudioPlayer.shared.stop()
        let ok = Grade.gradeAnswer(question: entry.question, userAnswer: currentAnswer)
        withAnimation(reduceMotion ? nil : Motion.showVerdict) { phase = .checked; isCorrect = ok }
        feedback.grade(ok, english: entry.lessonId.hasPrefix("english-"),
                       corrected: correcting || completedLesson != nil)
        feedback.play()
        if ok { correctCount += 1 }
        else { missed.append(entry) }
        progressStore.reviewMistake(lessonId: entry.lessonId, questionId: entry.question.id, isCorrect: ok)
    }

    private func retryMisses(_ retry: [MistakeEntry]) {
        guard awarded, index >= queue.count, !retry.isEmpty else { return }
        HapticEngine.shared.tap()
        queue = retry
        correcting = true
        index = 0
        missed = []
        correctCount = 0
        feedback = .init()
        awarded = false
        heartRewarded = false
    }

    private func advance() {
        guard phase == .checked else { return }
        AudioPlayer.shared.advanceTurn()
        let completesRound = index + 1 == queue.count
        if completesRound {
            HapticEngine.shared.prepareForCompletion()
        } else {
            if isCorrect == true { SFXEngine.shared.play(.progressTick) }
            HapticEngine.shared.tap()
        }
        // Never render an intermediate empty card when entering the receipt.
        withAnimation(reduceMotion || completesRound ? nil : Motion.nextQuestion) {
            index += 1
            currentAnswer = ""
            isCorrect = nil
            phase = .answering
        }
    }
}
