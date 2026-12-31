import SwiftUI

private extension Story {
    // Pick a concrete object from the title before falling back to the unit.
    // The same motif follows the child from the library to the open story.
    var cover: ReadingMotif {
        let base: ReadingMotif = switch subject {
        case .math: .init("number.square.fill", DuoColors.whale)
        case .science: .init("flask.fill", DuoColors.treeFrog)
        case .english: .init("bubble.left.and.bubble.right.fill", DuoColors.fox)
        default: .init("book.pages.fill", DuoColors.beetle)
        }
        return ReadingMotif.match(title) ?? ReadingMotif.match(focus ?? unitTitle) ?? base
    }
}

/// Per-book story list — illustrated cards with completion crowns.
struct StoryListView: View {
    let bookId: String
    @Binding var path: [AppRoute]
    @ObservedObject private var progressStore = ProgressStore.shared

    @State private var stories: [Story] = []
    @State private var loadError: String?

    var body: some View {
        ScrollView {
            if !stories.isEmpty {
                ReadingLibrary(items: stories, reward: "每篇最高 \(Economy.ReadingXP.storyGood) XP", matches: { story, term in
                    story.title.localizedStandardContains(term)
                        || story.unitTitle.localizedStandardContains(term)
                        || story.focus?.localizedStandardContains(term) == true
                        || story.sentences.contains { $0.text.localizedStandardContains(term) }
                }, completed: { story in
                    progressStore.isReadingCompleted(Reading.id(.story, story.id))
                }) { s, done in
                    let motif = s.cover
                    Button { path.append(.storyReader(bookId: bookId, storyId: s.id)) } label: {
                        ReadingCard(
                            title: s.title,
                            subtitle: [s.focus ?? "第 \(s.unitNumber) 单元", s.questions.isEmpty ? nil : "\(s.questions.count) 题"].compactMap { $0 }.joined(separator: " · "),
                            symbol: motif.symbol,
                            tint: motif.tint,
                            done: done,
                            imageURL: AssetDownloader.storyImageURL(bookId: bookId, storyId: s.id, imagePath: s.image)
                        )
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityIdentifier("story-\(s.id)")
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "book.closed").font(.system(size: 44)).foregroundStyle(DuoColors.inkSofter)
                    Text(loadError ?? "这本书还没有课外故事").duoFont(.subhead).foregroundStyle(DuoColors.inkMuted)
                }
                .padding(40)
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("课外故事")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
    }

    private func load() {
        do { stories = (try DataLoader.shared.loadStories(bookId: bookId))?.stories ?? [] }
        catch { loadError = (error as? LocalizedError)?.errorDescription ?? String(describing: error) }
    }
}

/// Story reader — three phases like the web client (content-14):
///   1. 阅读：插画 + karaoke 逐句
///   2. 答题：逐题流（进度条 + 检查/下一题 footer）
///   3. 结果：三星 + 正确率 + XP（accuracy ≥ 0.8 → 15，否则 5）
struct StoryReaderView: View {
    let bookId: String
    let storyId: String

    private enum Phase: Equatable { case reading, quiz, result }

    @State private var story: Story?
    @State private var readerError: String?
    @State private var phase: Phase = .reading
    /// Gate for questionless stories: whole-story listen unlocks completion.
    @State private var listenedWholeThing = false

    // ---- Quiz state ----
    @State private var feedback = AnswerReaction()
    @State private var qIndex = 0
    @State private var qPhase: LessonRunnerView.QuestionPhase = .answering
    @State private var currentAnswer = ""
    @State private var isCorrect: Bool? = nil
    @State private var correctCount = 0
    @State private var awarded = false
    @State private var presentedResult = false
    @State private var showingSource = false
    @State private var leavingQuiz = false
    @State private var firstMiss: Int?
    @State private var returnSentence: Int?

    @ObservedObject private var audioPlayer = AudioPlayer.shared
    @ObservedObject private var progressStore = ProgressStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// XP 记账 id —— 规范键 `reading:story:{storyId}`(parity-1)。
    /// 不要再直接拿 `story.id` 当 key:那是 iOS 私有键空间,与 web 的
    /// `story-{id}` 对不上,备份互通后进度会全部失配。
    private var storyRewardId: String { Reading.id(.story, storyId) }

    var body: some View {
        Group {
            if let story {
                switch phase {
                case .reading: readingPhase(story)
                case .quiz:    quizPhase(story)
                case .result:  resultPhase(story)
                }
            } else if let readerError {
                ContentUnavailableView("暂时无法打开故事", systemImage: "book.closed", description: Text(readerError))
            } else {
                ProgressView().tint(DuoColors.primary)
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .navigationTitle(story?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { MuteToggle() } }
        .toolbar(phase == .quiz || phase == .result ? .hidden : .visible, for: .navigationBar)
        .task {
            do {
                story = try DataLoader.shared.loadStories(bookId: bookId)?.stories.first { $0.id == storyId }
                if story == nil { readerError = "返回故事列表，确认这本课本的资源已经下载。" }
            } catch { readerError = error.localizedDescription }
        }
        .onDisappear { AudioPlayer.shared.stop() }
    }

    // ============================================================
    // Phase 1 — 阅读
    // ============================================================

    private func readingPhase(_ story: Story) -> some View {
        let hasAudio = audioPlayer.hasAnyResolvable(story.sentences.map(\.audio))
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    illustrationHeader(story)
                    if hasAudio {
                        Text(ReadingSentenceRow.playHint).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }

                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(story.sentences.enumerated()), id: \.offset) { idx, s in
                            sentenceRow(s, index: idx).id(idx)
                        }
                    }

                }
                .learningContent()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                ReaderControlBar {
                    HStack(spacing: Space.m) {
                        MascotView(mood: .think, size: 50, narrates: true)
                        ReadAllButton(sentences: story.sentences, isPlaying: audioPlayer.isPlaying,
                                      onCompleted: { listenedWholeThing = true })
                        if hasAudio { SlowModeBadge() }
                    }
                    ReadingPosition(index: audioPlayer.nowPlayingIndex, total: story.sentences.count, finished: listenedWholeThing)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LearningActionDock { bottomAction(story) }
            }
            .task {
                guard let returnSentence else { return }
                await Task.yield()
                proxy.scrollTo(returnSentence, anchor: .center)
            }
            .onChange(of: audioPlayer.nowPlayingIndex) { _, idx in
                if let idx, idx < story.sentences.count {
                    withAnimation(reduceMotion ? nil : Motion.reveal) { proxy.scrollTo(idx, anchor: .center) }
                }
            }
        }
    }

    /// Avoid repeating the quiz count under a placeholder cover.
    @ViewBuilder
    private func illustrationHeader(_ story: Story) -> some View {
        if let url = AssetDownloader.storyImageURL(bookId: bookId, storyId: story.id, imagePath: story.image),
           let ui = UIImage(contentsOfFile: url.path) {
            Image(uiImage: ui)
                .resizable().aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity).frame(height: 180)
                .clipShape(.rect(cornerRadius: Radius.card))
        } else if let focus = story.focus, !focus.isEmpty, focus != story.title {
            Text(focus).duoFont(.subhead, weight: .bold)
                .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
        }
    }

    private func sentenceRow(_ s: PassageSentence, index: Int) -> some View {
        ReadingSentenceRow(sentence: s, index: index, active: audioPlayer.nowPlayingIndex == index,
                           evidence: returnSentence == index && phase == .reading)
    }

    /// Bottom of the reading phase: quiz entry, or a listen-gated completion
    /// button for the rare story without questions (content-5).
    private func startQuiz() {
        audioPlayer.stop()
        HapticEngine.shared.tap()
        qIndex = 0
        feedback = .init()
        currentAnswer = ""
        qPhase = .answering
        isCorrect = nil
        correctCount = 0
        firstMiss = nil
        returnSentence = nil
        awarded = false
        presentedResult = false
        withAnimation(reduceMotion ? nil : Motion.reveal) { phase = .quiz }
    }

    @ViewBuilder
    private func bottomAction(_ story: Story) -> some View {
        let done = progressStore.isReadingCompleted(storyRewardId)
        if !story.questions.isEmpty {
            VStack(spacing: 8) {
                Button(action: startQuiz) {
                    Text(done ? "再答一次" : "开始答题  \(story.questions.count) 道题")
                }
                .buttonStyle(ChunkyButtonStyle(.primary))
                .accessibilityIdentifier("story-quiz-start")
                if done {
                    Text("本篇奖励已领取").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
        } else {
            // 没有音频包时「听完整个故事」永远解不开(iosretention-6):
            // 给一条不依赖音频的出路,自己读一遍也算读完。
            let audioReady = AudioPlayer.shared.hasAllResolvable(story.sentences.map(\.audio))
            let eligible = done || listenedWholeThing || !audioReady
            VStack(spacing: 8) {
                Button {
                    if done { dismiss(); return }
                    guard eligible else { return }
                    progressStore.completeReading(id: storyRewardId, xp: Economy.ReadingXP.storyGood)
                    HapticEngine.shared.success(); SFXEngine.shared.play(.complete)
                } label: {
                    Text(done ? "返回故事列表" : "读完了  +\(Economy.ReadingXP.storyGood) XP")
                }
                .buttonStyle(ChunkyButtonStyle(!eligible ? .disabled : .primary))
                .disabled(!eligible)
                if !done && !eligible {
                    Text("听完故事就可以完成。").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                        .frame(maxWidth: .infinity)
                } else if !done && !audioReady {
                    Text("录音不完整，可以自己读。稍后可在课本页补音频。")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
        }
    }

    // ============================================================
    // Phase 2 — 答题
    // ============================================================

    private func quizPhase(_ story: Story) -> some View {
        let item = story.questions[qIndex]
        let q = item.practiceQuestion
        let hasEvidence = qPhase == .checked && item.evidenceSentenceIndices?.isEmpty == false
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                LearningActivityHeader(progress: Double(qIndex + (qPhase == .checked ? 1 : 0)) / Double(max(story.questions.count, 1)),
                                       position: "\(qIndex + 1)/\(story.questions.count)", closeLabel: "退出练习",
                                       onClose: {
                                           audioPlayer.stop()
                                           if qIndex > 0 || qPhase == .checked || !currentAnswer.isEmpty {
                                               leavingQuiz = true
                                           } else {
                                               withAnimation(reduceMotion ? nil : Motion.reveal) { phase = .reading }
                                           }
                                       })
                Button {
                    audioPlayer.stop()
                    showingSource = true
                } label: {
                    Label(hasEvidence ? "看依据" : "看原文", systemImage: "text.book.closed.fill")
                        .duoFont(.caption, weight: .bold)
                        .foregroundStyle(DuoColors.linkInk)
                        .fixedSize()
                        .padding(.horizontal, 10).frame(minHeight: 44)
                        .background(DuoColors.selectedFill, in: Capsule())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityLabel(hasEvidence ? "查看原文依据" : "回看原文")
                .accessibilityIdentifier("story-source")
                .padding(.trailing, 16)
            }
            .frame(maxWidth: LearningLayout.contentWidth)
            let turn = qIndex
            PracticeTurn(id: turn, verdict: isCorrect) {
                PracticeQuestionView(question: q, context: "阅读理解",
                                     answer: currentAnswer,
                                     phase: qPhase, isCorrect: isCorrect, onChange: { if turn == qIndex && qPhase == .answering { currentAnswer = $0 } })
                    .task {
                        if turn == qIndex && qPhase == .answering && SettingsStore.shared.autoNarrate { audioPlayer.narrate(q) }
                    }
            } feedback: { ok in
                LearningFeedbackPanel(correct: ok, title: feedback.title, answer: q.feedbackAnswer,
                                      explanation: q.explanation, audio: q.audio?.explanation,
                                      buttonTitle: qIndex + 1 >= story.questions.count ? "看结果" : "继续",
                                      reactionKey: qIndex + 1, onContinue: { advance(story) })
            } check: {
                LearningActionDock {
                    let ready = q.canSubmit(currentAnswer)
                    Button { check(q) } label: { AnswerCheckLabel(question: q, ready: ready) }
                        .buttonStyle(ChunkyButtonStyle(ready ? .primary : .disabled))
                        .disabled(!ready)
                        .accessibilityIdentifier("检查答案")
                }
            }
        }
        .confirmationDialog("这次练习还没完成", isPresented: $leavingQuiz, titleVisibility: .visible) {
            Button("退出练习，返回故事", role: .destructive) { StudyActionFeedback.perform { phase = .reading } }
            Button("继续答题", role: .cancel) {}
        } message: {
            Text("退出后要从第一题重新开始。想找线索，可以点右上角查看原文。")
        }
        .sheet(isPresented: $showingSource) {
            sourceSheet(story, item: item)
        }
        .answerMascotPlacement(turn: qIndex, checked: qPhase == .checked, feedback: feedback)
    }

    private func sourceSheet(_ story: Story, item: StoryQuestion) -> some View {
        let evidence = Set(qPhase == .checked ? (item.evidenceSentenceIndices ?? []) : [])
        return NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(story.sentences.enumerated()), id: \.offset) { index, sentence in
                            VStack(alignment: .leading, spacing: 4) {
                                if evidence.contains(index + 1) {
                                    Label("原文依据", systemImage: "bookmark.fill")
                                        .duoFont(.caption).foregroundStyle(DuoColors.successInk)
                                }
                                ReadingSentenceRow(sentence: sentence, index: index,
                                                   active: audioPlayer.nowPlayingIndex == index,
                                                   evidence: evidence.contains(index + 1))
                            }
                            .id(index + 1)
                        }
                    }
                    .learningContent()
                }
                .onAppear {
                    if let first = evidence.min() { proxy.scrollTo(first, anchor: .center) }
                }
            }
            .navigationTitle(story.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("返回练习") { StudyActionFeedback.perform { showingSource = false } }
                }
            }
            .onDisappear { audioPlayer.stop() }
        }
    }

    private func check(_ q: Question) {
        guard qPhase == .answering else { return }
        audioPlayer.stop()
        let ok = Grade.gradeAnswer(question: q, userAnswer: currentAnswer)
        withAnimation(reduceMotion ? nil : Motion.showVerdict) { isCorrect = ok; qPhase = .checked }
        feedback.grade(ok, english: story?.subject == .english)
        feedback.play()
        if ok { correctCount += 1 }
        else if firstMiss == nil { firstMiss = qIndex }
    }

    private func advance(_ story: Story) {
        guard qPhase == .checked else { return }
        audioPlayer.advanceTurn()
        if qIndex + 1 < story.questions.count {
            if isCorrect == true { SFXEngine.shared.play(.progressTick) }
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.nextQuestion) {
                qIndex += 1; currentAnswer = ""; isCorrect = nil; qPhase = .answering
            }
        } else {
            HapticEngine.shared.prepareForCompletion()
            withAnimation(reduceMotion ? nil : Motion.reveal) { phase = .result }
        }
    }

    // ============================================================
    // Phase 3 — 结果
    // ============================================================

    private func accuracy(_ story: Story) -> Double {
        guard !story.questions.isEmpty else { return 1 }
        return Double(correctCount) / Double(story.questions.count)
    }

    /// 三星标准与 web 一致：≥95% 三星，≥75% 两星，其余一星。
    private func stars(_ story: Story) -> Int {
        let a = accuracy(story)
        return a >= 0.95 ? 3 : (a >= 0.75 ? 2 : 1)
    }

    private func resultPhase(_ story: Story) -> some View {
        let acc = accuracy(story)
        let xp = Economy.storyQuizXp(accuracy: acc)
        let alreadyDone = progressStore.isReadingCompleted(storyRewardId)
        return LearningCelebrationBody {
          VStack(spacing: 18) {
            Spacer()
            MascotView(mood: acc >= Economy.ReadingXP.goodThreshold ? .proud : .think, size: 110,
                       reactTo: acc >= Economy.ReadingXP.goodThreshold ? .levelup : nil)
            StarRevealView(earnedStars: stars(story))
            Text(acc >= Economy.ReadingXP.goodThreshold ? "读得真棒！" : "读完啦！").duoFont(.title).foregroundStyle(DuoColors.ink)
            Text("答对 \(correctCount) / \(story.questions.count) 题")
                .duoFont(.subhead).foregroundStyle(DuoColors.inkMuted)

            HStack(spacing: 6) {
                Image(systemName: "bolt.fill").font(.system(size: 15, weight: .heavy))
                Text(alreadyDone && awarded == false ? "已领过奖励" : "+\(xp) XP").duoNumeral(.subhead)
            }
            .foregroundStyle(DuoColors.linkInk)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(DuoColors.selectedFill, in: .capsule)

            Spacer()
          }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 8) {
                    if let firstMiss, story.questions.indices.contains(firstMiss) {
                        let source = story.questions[firstMiss].evidenceSentenceIndices?.first {
                            $0 >= 1 && $0 <= story.sentences.count
                        }
                        Button(source == nil ? "再读一遍" : "回看原文") {
                            returnSentence = source.map { $0 - 1 }
                            withAnimation(reduceMotion ? nil : Motion.reveal) { phase = .reading }
                        }
                        .buttonStyle(StudyTextActionStyle())
                        .accessibilityIdentifier("story-result-evidence")

                        Button("再答一次", action: startQuiz)
                            .accessibilityHint("再次答题不重复计分")
                            .buttonStyle(ChunkyButtonStyle(.secondary))
                            .accessibilityIdentifier("story-result-retry")
                    }
                    Button("完成") { dismiss() }.buttonStyle(ChunkyButtonStyle(.primary))
                        .accessibilityIdentifier("story-result-done")
                }
            }
        }
        .onAppear {
            guard !presentedResult else { return }
            presentedResult = true
            // completeReading 内部按 id 幂等 —— 二刷不再发 XP。
            if !alreadyDone {
                awarded = true
                progressStore.completeReading(id: storyRewardId, xp: xp)
            }
            SFXEngine.shared.play(.complete); HapticEngine.shared.success()
        }
    }

}
