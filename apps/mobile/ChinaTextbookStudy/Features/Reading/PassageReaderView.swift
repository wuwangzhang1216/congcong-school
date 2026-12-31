import SwiftUI
import AVFoundation

enum ReadingCollectionFilter: String, CaseIterable, Identifiable {
    case all = "全部", unread = "未读", finished = "已读"
    var id: String { rawValue }
    func includes(done: Bool) -> Bool {
        self == .all || (self == .finished ? done : !done)
    }
}

extension PassageKind {
    var displayName: String {
        switch self {
        case .poem, .ancientPoem: return "古诗"
        case .prose:              return "课文"
        case .story:              return "故事"
        case .song:               return "儿歌"
        case .dialogue:           return "对话"
        case .chant:              return "韵律儿歌"
        }
    }
    var symbol: String {
        switch self {
        case .poem, .ancientPoem: return "scroll.fill"
        case .prose:              return "text.alignleft"
        case .story:              return "book.fill"
        case .song:               return "music.note"
        case .dialogue:           return "bubble.left.and.bubble.right.fill"
        case .chant:              return "music.note.list"
        }
    }
}

/// Both libraries keep the same filters, search semantics and tablet grid.
struct ReadingLibrary<Item: Identifiable, Card: View>: View {
    let items: [Item]
    let reward: String
    let matches: (Item, String) -> Bool
    let completed: (Item) -> Bool
    @ViewBuilder var card: (Item, Bool) -> Card
    @State private var filter: ReadingCollectionFilter = .all
    @State private var search = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let done = Set(items.filter(completed).map(\.id))
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = items.filter {
            filter.includes(done: done.contains($0.id)) && (query.isEmpty || matches($0, query))
        }
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(spacing: Space.s) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: Space.m))
                layout {
                    Text("已读 \(done.count) / \(items.count) 篇")
                        .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if done.count < items.count {
                        Text(reward).duoFont(.body, weight: .bold).foregroundStyle(DuoColors.linkInk)
                    }
                }
                StyledProgressBar(progress: Double(done.count) / Double(max(1, items.count)), height: 10)
                    .accessibilityHidden(true)
            }
            Picker("阅读状态", selection: $filter.withStudyFeedback) {
                ForEach(ReadingCollectionFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if visible.isEmpty {
                VStack(spacing: Space.m) {
                    Text(query.isEmpty ? "这个分类里还没有内容。" : "没有找到匹配的内容。")
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                    Button("查看全部") {
                        filter = .all
                        search = ""
                    }
                    .buttonStyle(ChunkySmallButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.xl)
            } else {
                LazyVGrid(columns: typeSize.isAccessibilitySize
                          ? [GridItem(.flexible())]
                          : [GridItem(.adaptive(minimum: 302), spacing: Space.l)], spacing: Space.l) {
                    ForEach(visible) { item in
                        card(item, done.contains(item.id))
                    }
                }
            }
        }
        .frame(maxWidth: 920)
        .padding(LearningLayout.pagePadding)
        .frame(maxWidth: .infinity)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索标题或正文")
    }
}

/// Per-book passage list with a single reward summary above the filters.
struct PassageListView: View {
    let bookId: String
    @Binding var path: [AppRoute]
    @ObservedObject private var progressStore = ProgressStore.shared

    @State private var passages: [Passage] = []
    @State private var loadError: String?

    var body: some View {
        ScrollView {
            if !passages.isEmpty {
                ReadingLibrary(items: passages, reward: "首次听读 +\(Economy.ReadingXP.listen) XP", matches: { passage, term in
                    passage.title.localizedStandardContains(term)
                        || passage.sentences.contains { $0.text.localizedStandardContains(term) }
                }, completed: { passage in
                    progressStore.isReadingCompleted(Reading.id(.listen, passage.id))
                }) { p, done in
                    let cover = ReadingMotif.match(p.title) ?? ReadingMotif(p.kind.symbol, DuoColors.whale)
                    Button { path.append(.passageReader(bookId: bookId, passageId: p.id)) } label: {
                        ReadingCard(
                            title: p.title,
                            subtitle: [p.curriculumRoleLabel, p.kind.displayName, "\(p.sentences.count) 句"].compactMap { $0 }.joined(separator: " · "),
                            symbol: cover.symbol,
                            tint: cover.tint,
                            done: done
                        )
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityIdentifier("passage-\(p.id)")
                }
            } else {
                emptyState
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("课文听读")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.book.closed").font(.system(size: 44)).foregroundStyle(DuoColors.inkSofter)
            Text(loadError ?? "这本书还没有课文听读")
                .duoFont(.subhead).foregroundStyle(DuoColors.inkMuted)
                .multilineTextAlignment(.center)
        }
        .padding(40)
    }

    private func load() {
        do { passages = (try DataLoader.shared.loadPassages(bookId: bookId))?.passages ?? [] }
        catch { loadError = (error as? LocalizedError)?.errorDescription ?? String(describing: error) }
    }
}

/// Shared illustrated card for passages & stories.
/// `imageURL` swaps the icon block for a real illustration banner (content-8).
struct ReadingCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let done: Bool
    var imageURL: URL? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            if let imageURL, let ui = UIImage(contentsOfFile: imageURL.path) {
                Image(uiImage: ui)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
                    .clipped()
            }
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    ReadingStamp(symbol: symbol, tint: tint)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).duoFont(.subhead).foregroundStyle(DuoColors.ink).multilineTextAlignment(.leading)
                    Text(subtitle).duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if done {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(DuoColors.successInk)
                        .accessibilityLabel("已读")
                } else {
                    Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy)).foregroundStyle(DuoColors.inkSofter)
                        .accessibilityHidden(true)
                }
            }
            .padding(14)
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .clipShape(.rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(done ? DuoColors.correctBorder : DuoColors.border, lineWidth: 2) }
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(done ? DuoColors.correctBorder : DuoColors.border).offset(y: 3))
        .padding(.bottom, 3)
    }
}

/// Sentence-by-sentence reader with karaoke play-through, per-line TTS,
/// slow-mode (content-11) and a follow-up recording mode (content-3).
struct PassageReaderView: View {
    let bookId: String
    let passageId: String
    @Environment(\.dismiss) private var dismiss
    @State private var passage: Passage?
    @State private var readerError: String?
    @ObservedObject private var audioPlayer = AudioPlayer.shared
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var progressStore = ProgressStore.shared

    // ---- 完成门槛（content-5）----
    /// True once the「朗读全文」queue has drained to its natural end.
    @State private var listenedWholeThing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    // ---- 跟读模式（content-3）----
    @StateObject private var followup = FollowupSession()
    @State private var showMicrophoneApproval = false
    @State private var showSettingsApproval = false

    var body: some View {
        Group {
            if let passage {
                reader(passage)
            } else if let readerError {
                ContentUnavailableView("暂时无法打开课文", systemImage: "book.closed", description: Text(readerError))
            } else {
                ProgressView().tint(DuoColors.primary)
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .navigationTitle(passage?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { MuteToggle() } }
        .parentalApproval(isPresented: $showMicrophoneApproval, reason: "首次跟读需要家长允许使用麦克风。录音只临时保存在本机，不会上传。") {
            if let passage { startApprovedFollowup(passage) }
        }
        .parentalApproval(isPresented: $showSettingsApproval, reason: "即将离开课堂，打开系统设置管理麦克风权限。", onApprove: openAppSettings)
        .task {
            do {
                passage = try DataLoader.shared.loadPassages(bookId: bookId)?.passages.first { $0.id == passageId }
                if passage == nil { readerError = "返回课文列表，确认这本课本的资源已经下载。" }
            } catch { readerError = error.localizedDescription }
        }
        .onChange(of: audioPlayer.isPlaying) { _, playing in
            if playing { followup.stopPlayback() }
        }
        .onChange(of: settings.isMuted) { _, muted in
            if muted { followup.stopPlayback() }
        }
        .onDisappear {
            AudioPlayer.shared.stop()
            followup.teardown()   // 会话结束删除临时录音
        }
    }

    /// XP 记账 id —— 一律走 `Reading.id`(parity-1)。
    /// 手写 `"\(passageId)-followup"` 之类字面量是 iOS/web 键空间零交集的根因,
    /// 备份互通后阅读进度全部失配;规范键是 `reading:{kind}:{rawId}`。
    private var listenRewardId: String { Reading.id(.listen, passageId) }
    private var followupRewardId: String { Reading.id(.followup, passageId) }

    private func reader(_ passage: Passage) -> some View {
        let hasAudio = audioPlayer.hasAnyResolvable(passage.sentences.map(\.audio))
        let hint = hasAudio ? ReadingSentenceRow.playHint : "按顺序读一遍，也可以录下自己的声音。"
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LearningSectionTitle(title: passage.kind.displayName, detail: followup.isActive ? nil : hint)
                    if let author = passage.author, !author.isEmpty {
                        Text("—— \(author)").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }

                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(passage.sentences.enumerated()), id: \.offset) { idx, s in
                            ReadingSentenceRow(sentence: s, index: idx, active: highlightedIndex() == idx,
                                               recording: followup.stage == .recording(idx),
                                               locked: followup.isActive, dialogue: passage.kind == .dialogue)
                                .id(idx)
                        }
                    }

                    if followup.stage == .finished && !followup.recordings.isEmpty {
                        FollowupCompareList(sentences: passage.sentences, followup: followup)
                            .id("recording-comparison")
                    }

                }
                .learningContent()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                ReaderControlBar {
                    if followup.isActive {
                        followupButton(passage)
                    } else {
                        // Keep one ReadAllButton instance while resizing. Its local
                        // run ID owns the whole-passage completion check.
                        let layout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(spacing: Space.s))
                            : AnyLayout(HStackLayout(spacing: Space.s))
                        layout {
                            if typeSize <= .large {
                                MascotView(mood: .think, size: 46, narrates: true)
                            }
                            ReadAllButton(sentences: passage.sentences,
                                          isPlaying: audioPlayer.isPlaying,
                                          onCompleted: { listenedWholeThing = true })
                            HStack(spacing: Space.s) {
                                followupButton(passage)
                                if hasAudio { SlowModeBadge() }
                            }
                        }
                    }
                    ReadingPosition(index: highlightedIndex(), total: passage.sentences.count,
                                    finished: listenedWholeThing || followup.stage == .finished)
                    if followup.isActive || followup.needsAttention {
                        followupStatusCard(passage)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !followup.isActive {
                    LearningActionDock { completionButton(passage) }
                }
            }
            .onChange(of: followup.stage) { _, stage in
                guard stage == .finished, !followup.recordings.isEmpty else { return }
                withAnimation(reduceMotion ? nil : Motion.reveal) { proxy.scrollTo("recording-comparison", anchor: .top) }
            }
            .onChange(of: highlightedIndex()) { _, idx in
                guard let idx, passage.sentences.indices.contains(idx) else { return }
                withAnimation(reduceMotion ? nil : Motion.reveal) { proxy.scrollTo(idx, anchor: .center) }
            }
        }
    }

    /// Highlight: follow-up的当前句优先，否则用播放器发布的索引（content-12）。
    private func highlightedIndex() -> Int? {
        if followup.isActive { return followup.currentIndex }
        // Replaying a line from the comparison list must keep that list in
        // view. AudioPlayer indexes a single-file queue from zero.
        if followup.comparisonRunID == audioPlayer.currentRunId { return nil }
        return audioPlayer.nowPlayingIndex
    }

    // MARK: - 跟读（content-3）

    /// 开一轮跟读。按钮和错误卡片的「再试一次」共用同一条路径。
    private func startFollowup(_ passage: Passage) {
        if AVAudioApplication.shared.recordPermission == .undetermined {
            showMicrophoneApproval = true
        } else {
            startApprovedFollowup(passage)
        }
    }

    private func startApprovedFollowup(_ passage: Passage) {
        AudioPlayer.shared.stop()
        HapticEngine.shared.tap()
        followup.start(sentences: passage.sentences) {
            // 跟读完整走完 → 首次 +10 XP
            if !progressStore.isReadingCompleted(followupRewardId) {
                progressStore.completeReading(id: followupRewardId, xp: Economy.ReadingXP.followup)
                HapticEngine.shared.success(); SFXEngine.shared.play(.star)
            }
        }
    }

    /// 跳到系统设置页,让家长把麦克风权限打开(iosretention-3)。
    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    @ViewBuilder
    private func followupButton(_ passage: Passage) -> some View {
        Button {
            if followup.isActive {
                followup.abort()
            } else {
                startFollowup(passage)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: followup.isActive ? "stop.fill" : "mic.fill").font(.system(size: 15, weight: .heavy))
                Text(followup.isActive ? "停止跟读" : "跟读")
            }
        }
        .buttonStyle(ChunkySmallButtonStyle(
            background: followup.isActive ? DuoColors.danger : DuoColors.secondary,
            shadowColor: followup.isActive ? DuoColors.dangerDark : DuoColors.secondaryDark
        ))
        .accessibilityLabel(followup.isActive ? "停止跟读" : "跟读模式")
        .accessibilityIdentifier("followup-start")
    }

    @ViewBuilder
    private func followupStatusCard(_ passage: Passage) -> some View {
        HStack(spacing: 10) {
            switch followup.stage {
            case .playingOriginal(let i):
                Text("先听第 \(i + 1) 句，随后跟着读").duoFont(.caption).foregroundStyle(DuoColors.ink)
                Spacer(minLength: 0)
            case .recording(let i):
                Image(systemName: "mic.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(DuoColors.danger)
                Text("录音中 · 第 \(i + 1) 句 · 剩 \(followup.secondsLeft) 秒")
                    .duoNumeral(.caption).foregroundStyle(DuoColors.errorInk)
                Spacer(minLength: 0)
                Button("读完了") { followup.finishCurrentRecordingEarly() }
                    .buttonStyle(ChunkySmallButtonStyle(background: DuoColors.primary, shadowColor: DuoColors.primaryDark))
            case .deniedMic:
                Image(systemName: "mic.slash.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(DuoColors.danger)
                Text("要先允许使用麦克风，才能跟读哦").duoFont(.caption).foregroundStyle(DuoColors.ink)
                Spacer(minLength: 0)
                Button("去设置") { showSettingsApproval = true }
                    .buttonStyle(ChunkySmallButtonStyle(background: DuoColors.fox, shadowColor: DuoColors.fox.opacity(0.6)))
                    .accessibilityIdentifier("followup-open-settings")
            case .recordFailed:
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(DuoColors.danger)
                Text("录音没能开始，先关掉别的正在录音的 App 再试试").duoFont(.caption).foregroundStyle(DuoColors.ink)
                Spacer(minLength: 0)
                Button("再试一次") { startFollowup(passage) }
                    .buttonStyle(ChunkySmallButtonStyle(background: DuoColors.fox, shadowColor: DuoColors.fox.opacity(0.6)))
                    .accessibilityIdentifier("followup-retry")
            default:
                EmptyView()
            }
        }
        .padding(12)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
    }

    // MARK: - 完成门槛（content-5）

    @ViewBuilder
    private func completionButton(_ passage: Passage) -> some View {
        let done = progressStore.isReadingCompleted(listenRewardId)
        let followupDone = followup.stage == .finished || progressStore.isReadingCompleted(followupRewardId)
        // 音频包没落地时「听完整篇」这条门槛是解不开的死结(iosretention-6),
        // 给一条不依赖音频的出路:自己读一遍课文也算读完。
        let audioReady = AudioPlayer.shared.hasAllResolvable(passage.sentences.map(\.audio))
        let eligible = done || listenedWholeThing || followupDone || !audioReady
        VStack(spacing: 8) {
            Button {
                if done { dismiss(); return }
                guard eligible else { return }
                // 课文听读 XP —— 统一口径 Economy.ReadingXP.listen（无宝石）。
                progressStore.completeReading(id: listenRewardId, xp: Economy.ReadingXP.listen)
                HapticEngine.shared.success(); SFXEngine.shared.play(.complete)
            } label: {
                Text(done ? "返回课文列表" : "读完了  +\(Economy.ReadingXP.listen) XP")
            }
            .buttonStyle(ChunkyButtonStyle(!eligible ? .disabled : .primary))
            .disabled(!eligible)

            if !done && !eligible {
                Text("听完全文或跟读一遍即可完成")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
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

/// Keep playback and recording controls in reach when the reader scrolls
/// to the currently spoken sentence, even halfway through a long passage.
struct ReaderControlBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Space.s) { content }
            .frame(maxWidth: LearningLayout.contentWidth)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity)
            .background(DuoColors.bg)
            .overlay(alignment: .bottom) { Rectangle().fill(DuoColors.border).frame(height: 1) }
    }
}

/// "Read the whole thing" button — queues every sentence's audio.
/// `onCompleted` fires only when the queue drains naturally (content-5).
///
/// 音频包没落地时按钮置灰(iosretention-6):以前照样可以点,但队列是空的 ——
/// `isPlaying` 恒 false，`onCompleted` 不触发，用户只看到「毫无反应」。
struct ReadAllButton: View {
    let sentences: [PassageSentence]
    let isPlaying: Bool
    var onCompleted: (() -> Void)? = nil

    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var settings = SettingsStore.shared
    @State private var runActive = false
    @State private var completionCountAtStart = 0
    @State private var runId = 0

    /// 这篇课文/故事本地有没有任何一句音频能播。
    private var hasAudio: Bool {
        AudioPlayer.shared.hasAnyResolvable(sentences.map(\.audio))
    }

    private var needsSound: Bool { hasAudio && !isPlaying && settings.isMuted }
    private var title: String {
        guard hasAudio else { return "待下载" }
        if isPlaying { return "停止" }
        if runId != 0 && player.failedSpeechRun == runId { return "重试朗读" }
        if !player.hasAllResolvable(sentences.map(\.audio)) { return "朗读已有片段" }
        return needsSound ? "开启朗读" : "朗读全文"
    }

    var body: some View {
        ReaderPlayButton {
            guard hasAudio else { return }
            if isPlaying {
                runActive = false
                AudioPlayer.shared.stop()
            } else {
                HapticEngine.shared.tap()
                completionCountAtStart = AudioPlayer.shared.queueCompletionCount
                AudioPlayer.shared.play(paths: sentences.map(\.audio))
                if AudioPlayer.shared.isPlaying {
                    runId = AudioPlayer.shared.currentRunId
                    runActive = true
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: hasAudio ? (isPlaying ? "stop.fill" : "play.fill") : "arrow.down.circle")
                    .font(.system(size: 15, weight: .heavy))
                Text(title)
            }
        }
        .buttonStyle(ChunkySmallButtonStyle(
            background: needsSound ? DuoColors.secondary : hasAudio ? (isPlaying ? DuoColors.danger : DuoColors.primary) : DuoColors.inkSofter,
            shadowColor: needsSound ? DuoColors.secondaryDark : hasAudio ? (isPlaying ? DuoColors.dangerDark : DuoColors.primaryDark) : DuoColors.inkMuted
        ))
        .disabled(!hasAudio)
        .accessibilityLabel(hasAudio ? (isPlaying ? "停止朗读" : title) : "音频尚未下载")
        .accessibilityHint(needsSound ? "确认开启语音后播放全文" : "")
        .accessibilityIdentifier("read-all")
        .onChange(of: player.isPlaying) { _, playing in
            // By the time this fires, a natural drain has already bumped
            // `queueCompletionCount` (both happen in the same MainActor turn),
            // so comparing against the count at run start tells completion
            // apart from stop()/interruption. The runId check makes sure the
            // completion belongs to OUR whole-passage run — a single-line tap
            // that interrupted us must not satisfy the listen gate.
            guard runActive, !playing else { return }
            runActive = false
            if player.queueCompletionCount > completionCountAtStart,
               player.currentRunId == runId {
                onCompleted?()
            }
        }
    }
}

// ============================================================
// 乌龟慢速（content-11）
// ============================================================

/// Turtle chip: shows/toggles the global slow-mode state (content-11 状态提示).
struct SlowModeBadge: View {
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        Button {
            player.isSlowMode.toggle()
            HapticEngine.shared.tap()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: player.isSlowMode ? "tortoise.fill" : "tortoise")
                    .font(.system(size: 15, weight: .bold))
                Text(player.isSlowMode ? "0.65×" : "慢速").duoFont(.caption)
            }
            .foregroundStyle(player.isSlowMode ? DuoColors.successInk : DuoColors.inkMuted)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                player.isSlowMode ? DuoColors.primary.opacity(0.14) : DuoColors.surfaceAlt,
                in: .capsule
            )
            .overlay {
                Capsule().strokeBorder(player.isSlowMode ? DuoColors.primary.opacity(0.5) : DuoColors.border, lineWidth: 1.5)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(player.isSlowMode ? "关闭慢速朗读" : "开启慢速朗读")
        .accessibilityAddTraits(player.isSlowMode ? .isSelected : [])
        .accessibilityHint("下次播放时生效")
        .accessibilityIdentifier("slow-mode-toggle")
    }
}

// ============================================================
// 跟读会话（content-3）
// ============================================================

/// Drives the「原音 → 录音 → 下一句」follow-up loop and owns the temp
/// recordings. Recordings live in a scratch folder under tmp/ and are deleted
/// on `teardown()` (session end) — nothing is ever uploaded or persisted.
@MainActor
final class FollowupSession: ObservableObject {
    enum Stage: Equatable {
        case idle
        case playingOriginal(Int)
        case recording(Int)
        case finished
        case deniedMic
        /// 会话切不到 `.playAndRecord`,或 `AVAudioRecorder.record()` 返回 false
        /// (麦克风被别的 App 占用、系统会话被打断……)。以前这里悄无声息:文件
        /// 不生成、返回值没人看,用户只见「录音中」转一圈然后什么都没有
        /// (iosretention-1)。
        case recordFailed
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var secondsLeft = 0
    /// Sentence index → local recording file for the compare list.
    @Published private(set) var recordings: [Int: URL] = [:]

    private var task: Task<Void, Never>?
    private var recorder: AVAudioRecorder?
    private var playbackPlayer: AVAudioPlayer?
    @Published private(set) var recordingIndex: Int?
    @Published private(set) var comparisonIndex: Int?
    private var playbackTask: Task<Void, Never>?
    private var stopCurrentRecording = false
    @Published private(set) var comparisonRunID: Int?
    /// Bumped when a run is cancelled, including during a permission request.
    private var runGeneration = 0

    var isActive: Bool {
        switch stage {
        case .playingOriginal, .recording: return true
        default: return false
        }
    }

    /// 需要用户处理的错误态。状态卡的显示条件必须带上它 —— 否则
    /// `.deniedMic` / `.recordFailed` 的提示文案是永远渲染不到的死分支,
    /// 点「跟读模式」毫无反馈(iosretention-3)。
    var needsAttention: Bool {
        switch stage {
        case .deniedMic, .recordFailed: return true
        default: return false
        }
    }

    var currentIndex: Int? {
        switch stage {
        case .playingOriginal(let i), .recording(let i): return i
        default: return nil
        }
    }

    private var scratchDir: URL {
        (StudyAutomation.directory ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("cstf-followup", isDirectory: true)
    }

    /// Start the follow-up loop over all sentences. `onFinished` fires only
    /// when the run walks the whole passage (not on abort).
    func start(sentences: [PassageSentence], onFinished: @escaping () -> Void) {
        abort()
        stopPlayback()
        deleteRecordings()
        guard !StudyAutomation.active else {
            stage = .recordFailed
            return
        }
        let gen = runGeneration
        task = Task { [weak self] in
            guard let self, gen == self.runGeneration, !Task.isCancelled else { return }
            let granted = await AVAudioApplication.requestRecordPermission()
            guard gen == self.runGeneration, !Task.isCancelled else { return }
            guard granted else {
                self.stage = .deniedMic
                return
            }
            // 整轮跟读都待在 `.playAndRecord` 会话里(协调器的 `.record` 模式)。
            // 播原音时 AudioPlayer 的 `beginSpokenAudio()` 会主动让路,不再把
            // 类别切成 .playback / .ambient —— 那正是 record() 静默失败的根因
            // (iosretention-1)。切不过去就直接落错误态,别装作在录音。
            let ready = await AudioSessionCoordinator.shared.beginRecording()
            guard gen == self.runGeneration, !Task.isCancelled else { return }
            guard ready else {
                self.stage = .recordFailed
                return
            }
            for (i, s) in sentences.enumerated() {
                if Task.isCancelled { break }
                // 1) 播原音
                self.stage = .playingOriginal(i)
                if let audio = s.audio {
                    AudioPlayer.shared.play(path: audio)
                    // Wait for playback to finish (or be skipped when muted).
                    while AudioPlayer.shared.isPlaying && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 80_000_000)
                    }
                }
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { break }

                // 2) 录音：时长按句长 3–8 秒，可提前点「读完了」
                let seconds = min(max(3.0, Double(s.text.count) * 0.28), 8.0)
                self.secondsLeft = Int(ceil(seconds))
                self.stage = .recording(i)
                self.stopCurrentRecording = false
                guard let url = self.beginRecording(index: i) else {
                    // 录音起不来 —— 停下来把话说清楚,而不是空转到「跟读完成」
                    // 再给一堆放不出声的空录音。
                    self.stopRecorder()
                    AudioSessionCoordinator.shared.endRecording()
                    guard gen == self.runGeneration else { return }
                    self.stage = .recordFailed
                    return
                }
                let deadline = Date().addingTimeInterval(seconds)
                while Date() < deadline && !self.stopCurrentRecording && !Task.isCancelled {
                    let remaining = max(1, Int(ceil(deadline.timeIntervalSinceNow)))
                    if remaining != self.secondsLeft { self.secondsLeft = remaining }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                // A cancelled task may resume after the user has already
                // started a new recording. Only its owner may stop the mic.
                guard gen == self.runGeneration else { return }
                self.stopRecorder()
                if FileManager.default.fileExists(atPath: url.path) {
                    self.recordings[i] = url
                }
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard gen == self.runGeneration else { return }
            AudioSessionCoordinator.shared.endRecording()
            if Task.isCancelled {
                self.stage = .idle
            } else {
                self.stage = .finished
                onFinished()
            }
        }
    }

    /// User tapped「读完了」on the current sentence — stop recording early.
    func finishCurrentRecordingEarly() {
        // Finish before the button emits its click, not at the next timer tick.
        stopRecorder()
        stopCurrentRecording = true
    }

    /// Interrupt an in-flight run. Keeps recordings made so far.
    ///
    /// 错误态(`.deniedMic` / `.recordFailed`)也一并复位 —— 用户去系统设置里
    /// 打开麦克风回来后再点一次「跟读模式」,必须能真的重来一遍(iosretention-3)。
    /// `.finished` 保留,对比回放列表不该被清掉。
    func abort() {
        runGeneration += 1
        task?.cancel()
        task = nil
        stopRecorder()
        AudioPlayer.shared.stop()
        AudioSessionCoordinator.shared.endRecording()
        if isActive || needsAttention { stage = .idle }
    }

    /// Session over (view disappeared): stop everything and delete the files.
    func teardown() {
        abort()
        stopPlayback()
        deleteRecordings()
        stage = .idle
    }

    func stopPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        recordingIndex = nil
        playbackPlayer?.stop()
        playbackPlayer = nil
    }

    func playOriginal(_ path: String, index: Int? = nil) {
        stopPlayback()
        AudioPlayer.shared.play(path: path)
        comparisonIndex = index
        comparisonRunID = AudioPlayer.shared.currentRunId
    }

    /// Play back the learner's own recording for sentence `index`.
    func playMyRecording(_ index: Int) {
        guard let url = recordings[index] else { return }
        AudioPlayer.shared.stop()
        let stopping = recordingIndex == index
        stopPlayback()
        guard !stopping, let player = try? AVAudioPlayer(contentsOf: url), player.play() else { return }
        playbackPlayer = player
        recordingIndex = index
        playbackTask = Task { [weak self] in
            while player.isPlaying {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            }
            guard !Task.isCancelled, self?.playbackPlayer === player else { return }
            self?.recordingIndex = nil
            self?.playbackPlayer = nil
        }
    }

    // MARK: - Internals

    /// 起一句的录音。返回 nil = 录不了,调用方必须落到可见错误态。
    ///
    /// 会话类别只走 `AudioSessionCoordinator`(唯一出口);这里以前自己
    /// `setCategory` 而循环里播原音又把类别切走,`record()` 于是返回 false、
    /// 文件根本不生成,返回值还没人检查(iosretention-1 / -2)。
    private func beginRecording(index: Int) -> URL? {
        // The whole run owns the recording session until finish or abort.
        try? FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
        let url = scratchDir.appendingPathComponent("sentence-\(index).m4a")
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 22050,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        do {
            let r = try AVAudioRecorder(url: url, settings: settings)
            guard r.record() else {
                print("[FollowupSession] AVAudioRecorder.record() refused to start")
                return nil
            }
            recorder = r
            return url
        } catch {
            print("[FollowupSession] record failed: \(error)")
            return nil
        }
    }

    /// 只停录音器,不动会话类别(会话由协调器统一收尾)。
    private func stopRecorder() {
        recorder?.stop()
        recorder = nil
    }

    private func deleteRecordings() {
        recordings = [:]
        try? FileManager.default.removeItem(at: scratchDir)
    }
}

/// 原音 vs 我的 —— 跟读完成后的逐句对比回放列表。
struct FollowupCompareList: View {
    let sentences: [PassageSentence]
    @ObservedObject var followup: FollowupSession
    @ObservedObject private var audio = AudioPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("我的朗读").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Spacer()
                Label("跟读完成", systemImage: "checkmark.circle.fill").duoFont(.caption).foregroundStyle(DuoColors.successInk)
            }
            Text("离开课文后，临时录音会自动删除。").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            ForEach(Array(sentences.enumerated()), id: \.offset) { i, s in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(i + 1). \(s.text)").duoFont(.body).foregroundStyle(DuoColors.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        if let path = s.audio, audio.canPlay(path) {
                            let playing = followup.comparisonRunID == audio.currentRunId && followup.comparisonIndex == i && audio.isPlaying
                            ReaderPlayButton {
                                if playing { audio.stop() } else { followup.playOriginal(path, index: i) }
                            } label: {
                                Label(playing ? "停止" : "原音", systemImage: playing ? "stop.fill" : "play.fill")
                                    .duoFont(.caption, weight: .bold)
                                    .foregroundStyle(DuoColors.successInk)
                                    .frame(minWidth: 88, minHeight: 44)
                                    .background(DuoColors.correctFill, in: .capsule)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(StudyPressStyle())
                            .accessibilityLabel(playing ? "停止原音" : "第 \(i + 1) 句原音")
                        }
                        let playingMine = followup.recordingIndex == i
                        ReaderPlayButton { followup.playMyRecording(i) } label: {
                            Label(playingMine ? "停止" : "我的", systemImage: playingMine ? "stop.fill" : "waveform")
                                .duoFont(.caption, weight: .bold)
                                .foregroundStyle(followup.recordings[i] != nil ? DuoColors.linkInk : DuoColors.inkMuted)
                                .frame(minWidth: 88, minHeight: 44)
                                .background(DuoColors.selectedFill, in: .capsule)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudyPressStyle())
                        .accessibilityLabel(playingMine ? "停止播放" : "第 \(i + 1) 句我的朗读")
                        .disabled(followup.recordings[i] == nil)
                    }
                }
            }
        }
        .padding(14)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
    }
}

/// Prefer downloaded illustrations. When a cover is unavailable, identify a
/// concrete subject in the title, keeping the same shape in light and dark.
struct ReadingMotif {
    let symbol: String
    let tint: Color

    init(_ symbol: String, _ tint: Color) {
        self.symbol = symbol
        self.tint = tint
    }

    private static let themes: [([String], ReadingMotif)] = [
        (["帐篷", "营地"], .init("tent.fill", DuoColors.fox)),
        (["绿客人", "花盆", "薄荷"], .init("tree.fill", DuoColors.treeFrog)),
        (["豆苗", "蒜苗", "根牌", "种子"], .init("leaf.circle.fill", DuoColors.whale)),
        (["邮局", "写信"], .init("envelope.fill", DuoColors.macaw)),
        (["寻花", "月季", "花苞", "花坛", "白花", "纸花", "花园", "flowers"], .init("camera.macro", DuoColors.cardinal)),
        (["落叶", "红叶", "秋天", "autumn"], .init("leaf.fill", DuoColors.fox)),
        (["新叶", "叶卡", "嫩叶", "绿叶", "草", "春天", "spring"], .init("leaf.fill", DuoColors.treeFrog)),
        (["树叶", "枝", "树", "果园", "森林"], .init("tree.fill", DuoColors.treeFrog)),
        (["兔", "羊", "玩偶", "狗", "猫", "动物", "animals"], .init("pawprint.fill", DuoColors.fox)),
        (["鸟", "翅膀", "birds"], .init("bird.fill", DuoColors.macaw)),
        (["空气", "吹", "风车", "躲风"], .init("wind", DuoColors.whale)),
        (["月亮", "月光", "月夜", "夜晚", "moon"], .init("moon.stars.fill", DuoColors.beetle)),
        (["月历", "日期", "calendar"], .init("calendar", DuoColors.cardinal)),
        (["细胞", "镜片", "纤维", "访客"], .init("microbe.fill", DuoColors.treeFrog)),
        (["光源", "光点", "太阳", "影子", "日光"], .init("sun.max.fill", DuoColors.fox)),
        (["地球", "昼夜", "火星", "地貌", "earth"], .init("globe.asia.australia.fill", DuoColors.whale)),
        (["冰", "雪", "冬", "winter"], .init("snowflake", DuoColors.macaw)),
        (["雾", "气温", "℃", "一百度"], .init("thermometer.medium", DuoColors.cardinal)),
        (["水珠", "水", "泡泡", "雨", "潮湿"], .init("drop.fill", DuoColors.macaw)),
        (["海", "贝壳", "小河"], .init("water.waves", DuoColors.whale)),
        (["呼吸", "肺活量"], .init("lungs.fill", DuoColors.cardinal)),
        (["声音", "琴", "音", "话筒", "广播", "滴答", "嗡"], .init("waveform", DuoColors.beetle)),
        (["桌", "凳", "长椅"], .init("chair.fill", DuoColors.fox)),
        (["旗"], .init("flag.fill", DuoColors.cardinal)),
        (["篮", "集市"], .init("basket.fill", DuoColors.fox)),
        (["积木", "圆柱", "木块", "包裹"], .init("cube.fill", DuoColors.whale)),
        (["卡片", "纸片", "牌", "卡"], .init("rectangle.stack.fill", DuoColors.treeFrog)),
        (["杯子", "蓝杯", "杯口"], .init("cup.and.saucer.fill", DuoColors.macaw)),
        (["小球", "足球", "运动", "sport"], .init("soccerball", DuoColors.treeFrog)),
        (["图书", "书店", "books"], .init("books.vertical.fill", DuoColors.fox)),
        (["朋友", "friend", "family", "hello"], .init("person.2.fill", DuoColors.beetle)),
        (["星星", "星光", "纸星"], .init("star.fill", DuoColors.fox))
    ]

    static func match(_ title: String) -> ReadingMotif? {
        themes.first { entry in entry.0.contains { title.localizedStandardContains($0) } }?.1
    }
}

struct ReadingStamp: View {
    let symbol: String
    let tint: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 17).fill(tint.opacity(0.18))
            Image(systemName: UIImage(systemName: symbol) == nil ? "book.fill" : symbol)
                .font(.system(size: 30, weight: .bold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.25), radius: 0, y: 2)
        }
        .frame(width: 58, height: 58)
        .accessibilityHidden(true)
    }
}

/// Stable line height keeps the reader's place through playback and recording.
struct ReadingSentenceRow: View {
    let sentence: PassageSentence
    let index: Int
    let active: Bool
    var recording = false
    var locked = false
    var dialogue = false
    var evidence = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size

    @ObservedObject private var player = AudioPlayer.shared

    static let playHint = "轻点听读，长按切换慢速。"

    private var accent: Color {
        recording ? DuoColors.errorInk : evidence || active ? DuoColors.successInk : DuoColors.inkMuted
    }

    private var reply: Bool { dialogue && !index.isMultiple(of: 2) }
    private var speaking: Bool { active && player.isPlaying }

    var body: some View {
        Group {
            if !locked, let path = sentence.audio, !path.isEmpty, player.canPlay(path) {
                ReaderPlayButton {
                    HapticEngine.shared.tap()
                    if speaking { player.stop(); return }
                    // Preserve the index even when several sentences use the same recording.
                    player.play(paths: [path], startingAt: index)
                } label: { line }
                .buttonStyle(StudyPressStyle())
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in toggleSpeed() })
                .accessibilityValue(speaking ? "正在朗读" : player.isSlowMode ? "慢速" : "")
                .accessibilityHint(speaking ? "点一下停止" : "点一下朗读，长按切换慢速")
                .accessibilityAction(named: "切换慢速") { toggleSpeed() }
                .accessibilityIdentifier("tts-play")
            } else {
                line.accessibilityValue(recording ? "正在录音" : speaking ? "正在朗读" : "")
            }
        }
        .padding(.leading, reply && !size.isAccessibilitySize ? 20 : 0)
        .padding(.trailing, dialogue && !reply && !size.isAccessibilitySize ? 20 : 0)
        .animation(reduced ? nil : Motion.press, value: active)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reading-sentence-\(index)")
    }

    private func toggleSpeed() {
        player.isSlowMode.toggle()
        HapticEngine.shared.tap()
    }

    private var line: some View {
        let color = recording ? DuoColors.wrongFill :
            active || evidence ? DuoColors.correctFill : reply ? DuoColors.selectedFill : DuoColors.bgSoft
        return HStack(alignment: .top, spacing: 8) {
            Text("\(index + 1)")
                .duoNumeral(.caption)
                .opacity(recording || speaking ? 0 : 1)
                .frame(minWidth: 24, minHeight: 44)
                .overlay {
                    if recording {
                        Image(systemName: "mic.fill")
                            .symbolEffect(.pulse, options: .repeating, isActive: !reduced)
                    } else if speaking {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: !reduced)
                    }
                }
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(sentence.text)
                .duoFont(.heading, weight: .medium)
                .foregroundStyle(active ? accent : DuoColors.ink)
                .lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(color, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(recording ? DuoColors.wrongBorder : DuoColors.correctBorder,
                              lineWidth: active || evidence ? 2 : 0)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(index + 1) 句，\(sentence.text)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ReadingPosition: View {
    let index: Int?
    let total: Int
    let finished: Bool

    var body: some View {
        let count = index.map { $0 + 1 } ?? (finished ? total : 0)
        HStack(spacing: 10) {
            StyledProgressBar(progress: Double(count) / Double(max(1, total)), height: 8)
                .accessibilityHidden(true)
            Text(count > 0 ? "\(count) / \(total) 句" : "共 \(total) 句")
                .duoNumeral(.caption).foregroundStyle(DuoColors.inkMuted)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
