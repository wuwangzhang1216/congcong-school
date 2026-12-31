import Foundation
import AVFoundation
import UIKit
import Combine

/// 统一音频会话协调器(critic-4)。
///
/// 日常点击用 ambient。语音课里，判题提示和鼓励共用短暂的 playback，
/// 跟随正在学习的朗读音轨，与其他应用混音。单独的题干和课文朗读仍使用
/// spokenAudio，跟读录音使用 playAndRecord，反馈不能抢占录音。
///
/// 此前 `SFXEngine` / `AudioPlayer` / `FollowupSession` 各自 `setCategory` 互相
/// 打架 —— 谁后启动谁说了算。现在**所有**类别切换只有这一个出口:任何地方直接
/// 调 `AVAudioSession.setCategory` 都会让 `mode` 与真实会话漂移,是 bug。
@MainActor
final class AudioSessionCoordinator {
    static let shared = AudioSessionCoordinator()

    enum Mode: Sendable { case ambient, spokenAudio, record, narratedReward }
    private var rewardEnd: Task<Void, Never>?
    // Reserve the requested category synchronously so a tap can never demote
    // a pending recording or narration. Only the system calls run off main.
    private var requested: Mode = .ambient
    private var activation: Task<Bool, Never>?
    private var mustReactivate = false
    private let activate: @Sendable (Mode) -> Bool

    init(activate: @escaping @Sendable (Mode) -> Bool = { AudioSessionCoordinator.apply($0) }) {
        self.activate = activate
    }

    func invalidateAfterInterruption() {
        // Activation is no longer valid even if the category is unchanged.
        // A later tap must ask the OS to activate the session again.
        if requested == .ambient || requested == .narratedReward { mustReactivate = true }
    }

    // Reserve the current route synchronously. The audio worker can then
    // wait for the hardware without waiting for the main actor to save a turn.
    func effectActivation() -> Task<Bool, Never> { request(requested) }

    /// Keep an audible lesson on the same playback category across a verdict.
    /// Only narrated lessons opt in. No system volume or mute setting is changed.
    func rewardActivation() -> Task<Bool, Never> {
        guard requested != .record, requested != .spokenAudio else { return effectActivation() }
        rewardEnd?.cancel()
        rewardEnd = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.85)) } catch { return }
            guard let self, !Task.isCancelled, requested == .narratedReward else { return }
            request(.ambient)
        }
        return request(.narratedReward)
    }

    func ensureAmbient() async -> Bool { await effectActivation().value }

    func beginSpokenAudio() async -> Bool {
        await request(requested == .record ? .record : .spokenAudio).value
    }

    func endSpokenAudio() {
        guard requested == .spokenAudio else { return }
        request(.ambient)
    }

    func beginRecording() async -> Bool {
        await request(.record).value
    }

    func endRecording() {
        guard requested == .record else { return }
        request(.ambient)
    }

    @discardableResult
    private func request(_ mode: Mode) -> Task<Bool, Never> {
        if mode != .narratedReward {
            rewardEnd?.cancel()
            rewardEnd = nil
        }
        if requested == mode, !mustReactivate, let activation { return activation }
        mustReactivate = false
        let prior = activation
        requested = mode
        let work = Task.detached(priority: .userInitiated) { [activate] in
            // Preserve request order even when the learner skips a question
            // during a route change. Never wait synchronously on the UI thread.
            if let prior { _ = await prior.value }
            return activate(mode)
        }
        activation = work
        Task { [weak self] in
            let ok = await work.value
            guard let self, self.activation == work, !ok else { return }
            self.activation = nil
            self.requested = .ambient
        }
        return work
    }

    nonisolated private static func apply(_ newMode: Mode) -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            switch newMode {
            case .ambient:
                try session.setCategory(.ambient, mode: .default, options: [])
            case .narratedReward:
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            case .spokenAudio:
                try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            case .record:
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
            }
            try session.setActive(true)
            return true
        } catch {
            print("[AudioSessionCoordinator] switch failed: \(error)")
            return false
        }
    }
}

/// Single-track AVAudioPlayer wrapper with a small queue API.
///
/// Question audio comes in clusters: question stem → option N → explanation.
/// Most of the time we want them played sequentially without overlapping.
/// `AudioPlayer.play(paths:)` enqueues a list and plays them in order; calling
/// `play` again interrupts the current queue.
@MainActor
final class AudioPlayer: NSObject, ObservableObject {
    static let shared = AudioPlayer()

    @Published private(set) var isPlaying: Bool = false
    /// The audio file currently being played (local file name).
    @Published private(set) var nowPlayingPath: String?
    /// Index into the `paths` array handed to `play(paths:)` for the item
    /// currently playing (content-12). Entries that were nil / unresolved keep
    /// their slot, so a reader passing `sentences.map(\.audio)` can highlight
    /// sentence N directly — duplicate sentences no longer mis-highlight the
    /// way the old `lastPathComponent` reverse lookup did.
    @Published private(set) var nowPlayingIndex: Int?
    /// Incremented every time a queued run plays through to its natural end
    /// (`stop()` / interruptions do NOT count). Readers use this to detect
    /// "the whole passage finished" for the completion gate (content-5).
    @Published private(set) var queueCompletionCount: Int = 0
    /// 乌龟慢速开关（content-11）。开启后所有后续播放降到 `slowRate`。
    @Published var isSlowMode: Bool = false
    /// Monotonic id of the most recent `play(paths:)` run. Callers that need
    /// to attribute a completion to *their* run (e.g. the read-all gate)
    /// compare this against the value captured when they started playback.
    @Published private(set) var currentRunId: Int = 0

    /// 慢速倍率 —— 儿童跟读友好的 0.65×。
    static let slowRate: Float = 0.65

    private struct QueueItem {
        enum Source { case path(String), file(URL) }
        let source: Source
        let index: Int
    }

    private struct Selection: Equatable {
        let questionID: Int
        let index: Int
        let text: String
        let path: String?
        let language: String?
    }

    private enum Intent: Equatable {
        case playback
        case automaticPrompt
        case option(Selection)
        case listeningPreview
        case praise(startBy: ContinuousClock.Instant)
    }

    // A silent stop is meaningful even if the next run has not begun.
    // Keep this independent of the run ID used to credit completed readings.
    private(set) var feedbackRevision = 0
    private var pendingPraise: Task<Void, Never>?
    private var intent = Intent.playback
    var playingPraise: Bool {
        if case .praise = intent { return true }
        return false
    }
    var playingOption: Bool {
        if case .option = intent { return true }
        return false
    }
    private var turnTimeout: Task<Void, Never>?
    private var nextQuestion: (text: String, path: String?, slow: Bool?)?
    private var nextOption: Selection?
    private var playbackStart: Task<Void, Never>?
    private var quietTail: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var queue: [QueueItem] = []
    private var expectedClips = 0
    private var finishedClips = 0
    private var currentRunRate: Float = 1.0
    private var interruptionObserverRegistered = false
    @Published private(set) var failedSpeechRun: Int?
    @Published private(set) var failedPrompt: String?
    @Published private(set) var spokenQuestion: String?
    private var rejected: [URL: Date] = [:]
    private let catalogPresence = NSCache<NSString, NSNumber>()
    private var unavailableCatalogPaths = Set<String>()
    private var currentSource: String?

    /// Preserve the original indices of unavailable sentences. An explicit
    /// one-line tap supplies its own index and does not fabricate missing clips.
    func play(paths: [String?], settings: SettingsStore? = nil, rate: Float? = nil, preview: Bool = false,
              startingAt index: Int = 0) {
        guard preview || !(settings ?? SettingsStore.shared).isMuted else { stop(); return }
        let items = paths.enumerated().compactMap { offset, path -> QueueItem? in
            guard let path, !path.isEmpty else { return nil }
            return QueueItem(source: .path(path), index: index + offset)
        }
        start(items, expected: paths.count, rate: rate)
    }

    var allowsAutoNarration: Bool {
        SettingsStore.shared.autoNarrate && allowsOption
    }

    private var allowsOption: Bool {
        !SettingsStore.shared.isMuted && !UIAccessibility.isVoiceOverRunning
            && UIApplication.shared.applicationState == .active
    }

    private var allowsPraise: Bool {
        SettingsStore.shared.effectsEnabled && allowsAutoNarration
    }

    /// Reserve the first beat for the verdict sound. A quick Continue cancels
    /// a reward that hasn't started yet instead of playing it over a new turn.
    @discardableResult
    func schedulePraise(_ praise: AnswerReaction.Praise, after delay: Duration = .milliseconds(155)) -> Bool {
        pendingPraise?.cancel()
        pendingPraise = nil
        if playingOption { stop() }
        guard allowsPraise, !isPlaying || intent == .listeningPreview, let file = praise.fileURL else { return false }
        let revision = feedbackRevision
        // A route change or a suspended app must not deliver an old verdict
        // seconds later. Bound the start, never the length of the word itself.
        let onset = ContinuousClock.now.advanced(by: delay)
        let latest = onset.advanced(by: .milliseconds(450))
        pendingPraise = Task { [weak self] in
            do { try await Task.sleep(until: onset, tolerance: .milliseconds(3), clock: .continuous) }
            catch { return }
            guard let self, !Task.isCancelled, revision == feedbackRevision else { return }
            // A final matching tile may still be pronouncing its word. Yield
            // a bounded interval without cutting off an explicit preview.
            while isPlaying && intent == .listeningPreview && ContinuousClock().now < latest {
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                guard !Task.isCancelled, revision == feedbackRevision else { return }
            }
            pendingPraise = nil
            guard allowsPraise, !isPlaying, ContinuousClock().now <= latest else { return }
            start([QueueItem(source: .file(file), index: 0)], expected: 1, rate: 1,
                  intent: .praise(startBy: latest))
        }
        return true
    }

    func cancelPraise() {
        pendingPraise?.cancel()
        pendingPraise = nil
        if !allowsAutoNarration {
            nextQuestion = nil
            if intent == .automaticPrompt { stop(); return }
        }
        if playingPraise {
            // Disabling effects alone must not also silence the next question.
            if turnTimeout != nil { finishTurn() } else { stop() }
        }
    }

    /// Times are in wall seconds, including at slow playback rates. The natural
    /// finish callback usually wins over the small timeout allowance.
    nonisolated static func turnTail(remaining: TimeInterval, praise: Bool)
        -> (fade: TimeInterval?, wait: TimeInterval) {
        guard remaining.isFinite, remaining > 0 else { return (nil, 0) }
        if remaining <= (praise ? 0.48 : 0.12) { return (nil, remaining + 0.03) }
        let fade = praise ? 0.16 : 0.08
        return (fade, fade + 0.02)
    }

    /// The screen advances immediately. Only the next automatic prompt waits
    /// for this single player. Explicit playback and stop() still take priority.
    func advanceTurn(toResult: Bool = false) {
        nextOption = nil
        guard turnTimeout == nil, let active = player, active.isPlaying else { stop(); return }
        let remaining = (active.duration - active.currentTime) / Double(currentRunRate)
        if toResult {
            // The result has its own cue. Only an already audible reward may
            // cross this boundary, with no deferred prompt or playback credit.
            guard playingPraise, allowsPraise, remaining > 0 else { stop(); return }
            nextQuestion = nil
            yieldChannel(active, fade: remaining > 0.10 ? 0.10 : nil, wait: min(remaining, 0.10) + 0.02)
            return
        }
        let tail = Self.turnTail(remaining: remaining, praise: playingPraise)
        guard tail.wait > 0 else { stop(); return }
        yieldChannel(active, fade: tail.fade, wait: tail.wait)
    }

    private func yieldChannel(_ active: AVAudioPlayer, fade: TimeInterval?, wait: TimeInterval) {
        feedbackRevision &+= 1
        let revision = feedbackRevision
        pendingPraise?.cancel()
        pendingPraise = nil
        spokenQuestion = nil
        queue.removeAll()
        if let fade { active.setVolume(0, fadeDuration: fade) }
        turnTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            guard let self, !Task.isCancelled, revision == feedbackRevision else { return }
            turnTimeout = nil
            finishTurn()
        }
    }

    private func finishTurn() {
        if let prompt = nextQuestion, allowsAutoNarration {
            let selected = nextOption
            playPrompt(prompt.text, path: prompt.path, slow: prompt.slow, intent: .automaticPrompt)
            if isPlaying { nextOption = selected }
        } else if let selected = nextOption, allowsOption {
            playSelection(selected)
        } else {
            stop()
        }
    }

    private func start(_ items: [QueueItem], expected: Int, rate: Float?, prompt: String? = nil,
                       intent: Intent = .playback) {
        // Replacing spoken clips should not detour through ambient mode.
        let useSpokenSession: Bool
        if case .praise = intent { useSpokenSession = false } else { useSpokenSession = true }
        reset(keepSession: isPlaying && !playingPraise && useSpokenSession && !items.isEmpty)
        currentRunId += 1
        let run = currentRunId
        guard !items.isEmpty else {
            failedPrompt = prompt
            failedSpeechRun = run
            return
        }
        registerInterruptionObserverIfNeeded()
        self.intent = intent
        let praise = playingPraise
        queue = items
        expectedClips = expected
        spokenQuestion = prompt
        isPlaying = true
        currentRunRate = rate ?? (isSlowMode ? Self.slowRate : 1.0)
        playbackStart = Task { [weak self] in
            guard !Task.isCancelled else { return }
            // A short reaction borrows the verdict's existing playback session.
            let session = AudioSessionCoordinator.shared
            let ready = praise ? await session.ensureAmbient() : await session.beginSpokenAudio()
            guard let self, !Task.isCancelled, currentRunId == run else { return }
            guard ready, !praise || allowsPraise else {
                stop()
                if praise { return }
                failedPrompt = prompt
                failedSpeechRun = run
                return
            }
            await playNext()
            if currentRunId == run { playbackStart = nil }
        }
    }

    func play(path: String?, settings: SettingsStore? = nil, rate: Float? = nil) {
        play(paths: [path], settings: settings, rate: rate)
    }

    var speechLevel: Double {
        guard let player, player.isPlaying else { return 0 }
        player.updateMeters()
        return Self.openness(decibels: player.averagePower(forChannel: 0))
    }

    nonisolated static func openness(decibels: Float) -> Double {
        guard decibels.isFinite else { return 0 }
        let x = min(1, max(0, (Double(decibels) + 46) / 34))
        return x * x * (3 - 2 * x)
    }

    func narrate(_ q: Question, slow: Bool? = nil) {
        guard !Task.isCancelled, allowsAutoNarration else { return }
        if turnTimeout != nil {
            // Keep only the newest automatic request, and defer resolving its
            // file until the request actually owns the playback channel.
            nextOption = nil
            nextQuestion = (q.question, q.audio?.question, slow)
            return
        }
        playPrompt(q.question, path: q.audio?.question, slow: slow, intent: .automaticPrompt)
    }

    /// A selected answer can replace another answer, never a manual replay.
    /// During the automatic stem keep just the last still-selected option.
    func playOption(_ question: Question, index: Int, preview: Bool = false, deselecting: Bool = false) {
        guard question.options.indices.contains(index) else { return }
        let paths = question.audio?.options ?? []
        let selection = Selection(questionID: question.id, index: index, text: question.options[index],
                                  path: paths.indices.contains(index) ? paths[index] : nil,
                                  language: question.practiceMode == .listenPairs && index < question.options.count / 2 ? "en" : nil)
        if deselecting {
            if nextOption == selection { nextOption = nil }
            if intent == .option(selection), turnTimeout == nil { retireOption() }
            return
        }
        if preview {
            playPrompt(selection.text, path: selection.path, language: selection.language, intent: .listeningPreview)
            return
        }
        guard allowsOption else { return }
        if let prompt = nextQuestion {
            if prompt.text == question.question { nextOption = selection }
        } else if !isPlaying {
            playSelection(selection)
        } else if playingOption {
            nextOption = selection
            if turnTimeout == nil { retireOption() }
        } else if intent == .automaticPrompt && spokenQuestion == question.question {
            nextOption = selection
        }
    }

    private func playSelection(_ selection: Selection) {
        playPrompt(selection.text, path: selection.path, language: selection.language, intent: .option(selection))
    }

    private func retireOption() {
        // Read the media clock once. A clip that just finished (or is still
        // preparing) must hand off to the new selection without clearing it.
        guard let active = player, active.isPlaying else { finishTurn(); return }
        yieldChannel(active, fade: 0.035, wait: 0.045)
    }

    func narrate(text prompt: String, path: String?, slow: Bool? = nil, preview: Bool = false, language: String? = nil) {
        guard preview || !SettingsStore.shared.isMuted else { return }
        playPrompt(prompt, path: path, slow: slow, language: language, intent: .playback)
    }

    private func playPrompt(_ prompt: String, path: String?, slow: Bool? = nil, language: String? = nil, intent: Intent) {
        let url = path.flatMap(resolve)
            ?? SchoolNarration.file(forText: prompt, language: language).flatMap(validClip)
        let clips = url.map { [QueueItem(source: .file($0), index: 0)] } ?? []
        start(clips, expected: 1, rate: (slow ?? isSlowMode) ? Self.slowRate : 1,
              prompt: prompt, intent: intent)
    }

    func narrateFeedback(_ text: String, path: String?, after delay: Duration) async {
        guard !text.isEmpty, !isPlaying, allowsAutoNarration else { return }
        let scheduled = feedbackRevision
        do { try await Task.sleep(for: delay) } catch { return }
        guard !Task.isCancelled, scheduled == feedbackRevision, !isPlaying, allowsAutoNarration else { return }
        playPrompt(text, path: path, intent: .automaticPrompt)
    }

    func stop() {
        reset(keepSession: false)
    }

    private func reset(keepSession: Bool) {
        feedbackRevision &+= 1
        turnTimeout?.cancel()
        turnTimeout = nil
        nextQuestion = nil
        nextOption = nil
        intent = .playback
        pendingPraise?.cancel()
        pendingPraise = nil
        playbackStart?.cancel()
        playbackStart = nil
        quietTail?.cancel()
        quietTail = nil
        failedPrompt = nil
        spokenQuestion = nil
        player?.stop()
        player = nil
        currentSource = nil
        queue.removeAll()
        expectedClips = 0
        finishedClips = 0
        isPlaying = false
        nowPlayingPath = nil
        nowPlayingIndex = nil
        if !keepSession { AudioSessionCoordinator.shared.endSpokenAudio() }
    }

    // MARK: - Path resolution

    /// Map a `Question.audio` style path (e.g. "/audio/8e/8ec5...opus") to
    /// the local m4a file installed by SeedInstaller / AssetDownloader.
    func resolve(_ path: String) -> URL? {
        if let override = SchoolNarration.file(forPath: path).flatMap(validClip) {
            unavailableCatalogPaths.remove(path)
            return override
        }
        if SchoolNarration.manages(path) {
            unavailableCatalogPaths.insert(path)
            return nil
        }
        return localFile(path)
    }

    // A scroll, playback indicator or availability check must not extract
    // the entire chapter. The signed catalog is immutable for this launch.
    private func inCatalog(_ path: String) -> Bool {
        if let known = catalogPresence.object(forKey: path as NSString) { return known.boolValue }
        let present = SchoolNarration.contains(path: path)
        catalogPresence.setObject(NSNumber(value: present), forKey: path as NSString)
        return present
    }

    func canPlay(_ path: String) -> Bool {
        if inCatalog(path) { return !unavailableCatalogPaths.contains(path) }
        guard localFile(path) != nil else { return false }
        return !SchoolNarration.manages(path)
    }

    private func localFile(_ path: String) -> URL? {
        // Drop optional leading slash, swap .opus → .m4a, drop "audio/" prefix
        // because we rebase against `sandboxAudioRoot` which already points at
        // `Application Support/cstf/audio/`.
        var rel = String(path.split(separator: "?", maxSplits: 1).first ?? "")
        if rel.hasPrefix("/") { rel.removeFirst() }
        if rel.hasPrefix("audio/") { rel.removeFirst("audio/".count) }
        guard !rel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if rel.hasSuffix(".opus") { rel = String(rel.dropLast(5)) + ".m4a" }
        else if rel.hasSuffix(".mp3") { rel = String(rel.dropLast(4)) + ".m4a" }
        guard !rel.contains(".."), !rel.hasPrefix("/") else { return nil }
        let loader = DataLoader.shared
        return validClip(loader.sandboxAudioRoot.appendingPathComponent(rel))
            ?? validClip(loader.correctionsRoot.appendingPathComponent("audio/\(rel)"))
    }

    private func validClip(_ url: URL) -> URL? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else { return nil }
        // Avoid retrying the same broken file on every tap. A repaired file
        // becomes eligible as soon as it has been replaced on disk.
        if let failedAt = rejected[url], failedAt == attributes[.modificationDate] as? Date { return nil }
        return url
    }

    private func reject(_ url: URL) {
        if let path = currentSource, inCatalog(path) { unavailableCatalogPaths.insert(path) }
        guard let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return }
        rejected[url] = date
        AssetDownloader.shared.reportDamagedClip(url, modified: date)
    }

    func hasAllResolvable(_ paths: [String?]) -> Bool {
        !paths.isEmpty && paths.allSatisfy { $0.map(canPlay) == true }
    }

    /// 这批路径里**至少有一条**能落到本地文件吗?
    ///
    /// 音频包没下载(或被 SeedInstaller 整体清掉)时,`play(paths:)` 会得到空队列 ——
    /// `isPlaying` 恒 false、`queueCompletionCount` 不动,依赖「整队自然播完」的
    /// 完成门槛就永远解不开(iosretention-6)。UI 需要提前知道这件事,才能把
    /// 「朗读全文」置灰并给一条不依赖音频的出路。
    /// 命中第一条就返回,常见情况只做一次 `fileExists`。
    func hasAnyResolvable(_ paths: [String?]) -> Bool {
        paths.contains { path in
            guard let path else { return false }
            return canPlay(path)
        }
    }

    // MARK: - Internals

    /// 会话类别切换已收敛到 `AudioSessionCoordinator`(critic-4);
    /// 这里只负责注册一次打断监听。
    private func registerInterruptionObserverIfNeeded() {
        guard !interruptionObserverRegistered else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        interruptionObserverRegistered = true
    }

    @objc private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            stop()
        case .ended:
            AudioSessionCoordinator.shared.invalidateAfterInterruption()
            // We don't auto-resume — the user can request playback again.
            break
        @unknown default:
            break
        }
    }

    // AVAudioPlayer.prepareToPlay() can synchronously activate the hardware
    // session too. Hand the prepared player to the main actor before starting
    // playback so an old prompt can never start after stop() or a new run.
    private struct PreparedClip: @unchecked Sendable {
        let player: AVAudioPlayer
        let end: TimeInterval?
    }

    /// Some seed recordings pad a single digit to nearly two seconds. Find
    /// only the outer quiet edges. Retain weak consonants and internal pauses,
    /// and leave long, stereo or unrecognised recordings completely intact.
    nonisolated static func speechWindow(_ url: URL) -> Range<TimeInterval>? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let rate = format.sampleRate
        guard format.channelCount == 1, (8_000...48_000).contains(rate),
              file.length > 0, Double(file.length) <= rate * 12,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let samples = buffer.floatChannelData?[0] else { return nil }
        let length = Int(buffer.frameLength)
        let window = Int(rate / 100)
        // Require a voiced window above -50 dBFS RMS. The total duration
        // check below also protects very faint or truncated recordings.
        func voiced(_ start: Int) -> Bool {
            let end = min(start + window, length)
            var energy: Float = 0
            for frame in start..<end { energy += samples[frame] * samples[frame] }
            return energy > Float(end - start) * 0.00001
        }
        guard length > 0,
              let first = stride(from: 0, to: length, by: window).first(where: voiced),
              let last = stride(from: (length - 1) / window * window, through: 0, by: -window).first(where: voiced),
              Double(last + window - first) / rate >= 0.07 else { return nil }
        let duration = Double(length) / rate
        let start = max(0, Double(first) / rate - 0.06)
        let end = min(duration, Double(last + window) / rate + 0.12)
        guard start >= 0.06 || duration - end >= 0.06 else { return nil }
        return (start >= 0.06 ? start : 0)..<(duration - end >= 0.06 ? end : duration)
    }

    /// Recheck the media clock before releasing the channel. A slow route
    /// startup or slower playback must never cut off the end of a word.
    private func releaseAfterSpeech(_ active: AVAudioPlayer, end: TimeInterval) {
        let id = ObjectIdentifier(active)
        let run = currentRunId
        quietTail = Task { [weak self] in
            while let self, !Task.isCancelled, run == self.currentRunId,
                  let active = self.player, ObjectIdentifier(active) == id, active.isPlaying {
                let remaining = (end - active.currentTime) / Double(self.currentRunRate)
                if remaining <= 0 {
                    self.quietTail = nil
                    active.stop()
                    await self.finished(id, success: true)
                    return
                }
                do { try await Task.sleep(for: .seconds(max(0.01, remaining))) } catch { return }
            }
        }
    }

    private func playNext() async {
        let run = currentRunId
        while !queue.isEmpty {
            let next = queue.removeFirst()
            // Materialise only the sentence about to play. Stopping a story
            // early should never extract the rest of the chapter.
            let url: URL
            switch next.source {
            case .path(let path):
                currentSource = path
                guard let file = resolve(path) else { continue }
                url = file
            case .file(let file):
                currentSource = nil
                url = file
            }
            let rate = currentRunRate
            let trimSpeech = playingOption || intent == .automaticPrompt || intent == .listeningPreview
            let clip = await Task.detached(priority: .userInitiated) { () -> PreparedClip? in
                guard let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
                p.enableRate = true
                p.rate = rate
                p.isMeteringEnabled = true
                let speech = trimSpeech ? Self.speechWindow(url) : nil
                if let speech, speech.lowerBound > 0 { p.currentTime = speech.lowerBound }
                guard p.prepareToPlay() else { return nil }
                return PreparedClip(player: p, end: speech?.upperBound)
            }.value
            guard !Task.isCancelled, run == currentRunId, isPlaying else { return }
            guard let p = clip?.player else { reject(url); continue }
            p.delegate = self
            switch intent {
            case .praise(let deadline):
                guard allowsPraise, ContinuousClock().now <= deadline else { stop(); return }
                p.volume = 0.78
            case .automaticPrompt:
                guard allowsAutoNarration else { stop(); return }
            case .option:
                guard allowsOption else { stop(); return }
            case .playback, .listeningPreview:
                break
            }
            guard p.play() else { continue }
            player = p
            if let end = clip?.end, p.duration - end > 0.05 { releaseAfterSpeech(p, end: end) }
            nowPlayingPath = url.lastPathComponent
            nowPlayingIndex = next.index
            return
        }
        player = nil
        nextOption = nil
        currentSource = nil
        // A reward is never counted as finishing a story or a reading.
        if !playingPraise {
            if Self.completed(expected: expectedClips, successful: finishedClips) {
                queueCompletionCount += 1
            } else {
                failedPrompt = spokenQuestion
                failedSpeechRun = run
            }
        }
        intent = .playback
        spokenQuestion = nil
        isPlaying = false
        nowPlayingPath = nil
        nowPlayingIndex = nil
        AudioSessionCoordinator.shared.endSpokenAudio()
    }

    nonisolated static func completed(expected: Int, successful: Int) -> Bool {
        expected > 0 && successful == expected
    }

    private func finished(_ id: ObjectIdentifier, success: Bool) async {
        guard let active = player, id == ObjectIdentifier(active) else { return }
        quietTail?.cancel()
        quietTail = nil
        if turnTimeout != nil || (success && nextOption != nil) {
            // The previous run was abandoned. Do not credit a reading, report
            // a late completion, or consume any more of its queue.
            finishTurn()
            return
        }
        // Some failures issue both delegate callbacks. Account for the same
        // player once before awaiting the next file's preparation.
        player = nil
        if success { finishedClips += 1 }
        else if let url = active.url { reject(url) }
        await playNext()
    }
}

extension AudioPlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in await self.finished(id, success: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in await self.finished(id, success: false) }
    }
}
