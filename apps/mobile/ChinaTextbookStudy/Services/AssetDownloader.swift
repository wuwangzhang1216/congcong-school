import Foundation
import CryptoKit
import ZIPFoundation

// MARK: - Manifest models

/// One entry per book in `ios-manifest.json`.
struct ManifestEntry: Codable, Hashable, Identifiable {
    let bookId: String
    let audioRefCount: Int
    let data: ManifestBundle
    let audio: ManifestBundle

    var id: String { bookId }
}

/// Top-level shape produced by `scripts/package-release-ios.sh`.
struct IosManifest: Codable, Hashable {
    let generatedAt: String
    let aacBitrate: String
    let books: [ManifestEntry]
}

// MARK: - Errors

enum AssetDownloadError: Error, LocalizedError {
    case manifestUnavailable
    case sha256Mismatch(expected: String, actual: String, file: String)
    case unzipFailed(String)
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .manifestUnavailable:
            return "无法获取资源 manifest，请检查网络后重试"
        case .sha256Mismatch(let exp, let act, let file):
            return "校验失败 \(file)：期望 \(exp.prefix(12))…，实际 \(act.prefix(12))…"
        case .unzipFailed(let msg):
            return "解压失败：\(msg)"
        case .httpStatus(let code):
            return "下载失败 HTTP \(code)"
        }
    }
}

// MARK: - Downloader

/// Downloads + verifies + unzips the per-book release bundles produced by
/// `scripts/package-release-ios.sh`. State machine is observable so SwiftUI
/// can drive a progress UI without polling.
@MainActor
final class AssetDownloader: ObservableObject {
    static let shared = AssetDownloader()

    /// GitHub Release base URL. Update this when cutting a new iOS asset tag.
    /// The script outputs files like `audio-ios-<bookId>.zip` + `data-<bookId>.zip` + `ios-manifest.json`.
    var releaseBaseURL = URL(string: "https://github.com/wuwangzhang1216/congcong-school/releases/download/v1.9.6-ios-resources")!

    @Published private(set) var manifest: IosManifest?
    @Published private(set) var bookProgress: [String: Double] = [:]   // bookId → 0...1
    @Published private(set) var inFlight: Set<String> = []
    @Published private(set) var bookErrors: [String: String] = [:]
    @Published private(set) var lastError: String?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 60 * 30
        return URLSession(configuration: cfg)
    }()

    /// Local destination roots — mirror what DataLoader expects.
    private var dataRoot: URL { DataLoader.shared.sandboxDataRoot }
    private var audioRoot: URL { DataLoader.shared.sandboxAudioRoot }

    /// bookId → 音频包是否齐。`isBookDownloaded` 会被书单每帧调用,探测要解 JSON,
    /// 不缓存会很贵。任何一次下载完成都整表清空 —— 音频分片是内容寻址、跨书共享的,
    /// 下了 A 也可能补齐 B 缺的那几条。
    private var audioReadyCache: [String: Bool] = [:]
    private var pendingChecks: [String: Task<Void, Never>] = [:]
    private var damagedFiles: [String: Date] = [:]
    private let verifier = AudioVerifier()

    private func resetAudioChecks() {
        pendingChecks.values.forEach { $0.cancel() }
        pendingChecks.removeAll()
        audioReadyCache.removeAll()
    }

    func reportDamagedClip(_ url: URL, modified: Date) {
        guard url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == audioRoot.standardizedFileURL else { return }
        let relative = url.pathComponents.suffix(2).joined(separator: "/")
        damagedFiles[relative] = modified
        resetAudioChecks()
        objectWillChange.send()
    }

    // MARK: - Manifest

    @discardableResult
    func loadManifest() async throws -> IosManifest {
        let url = releaseBaseURL.appendingPathComponent("ios-manifest.json")
        let choices = ReleaseDownloadRoutes.requests(for: url)
        for (i, request) in choices.enumerated() {
            do {
                let (data, resp) = try await session.data(for: request)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                    throw AssetDownloadError.httpStatus((resp as? HTTPURLResponse)?.statusCode ?? -1)
                }
                let manifest = try JSONDecoder().decode(IosManifest.self, from: data)
                // Do not downgrade the bundled catalog if a stale endpoint serves only 95 books.
                if !SeedInstaller.gradeThreeBooks.isSubset(of: Set(manifest.books.map(\.bookId))),
                   let bundled = loadCachedManifest() { return bundled }
                try Task.checkCancellation()
                cacheManifest(data, manifest)
                return manifest
            } catch {
                guard i + 1 < choices.count, !Task.isCancelled, (error as? URLError)?.code != .cancelled else { throw error }
            }
        }
        throw AssetDownloadError.manifestUnavailable
    }

    private func cacheManifest(_ data: Data, _ manifest: IosManifest) {
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        try? data.write(to: cacheRoot.appendingPathComponent("ios-manifest.json"))
        self.manifest = manifest
        resetAudioChecks()
    }

    /// Preserve the origin of old receipts before switching to the bundled release.
    func loadCachedManifest() -> IosManifest? {
        func read(_ url: URL) -> IosManifest? {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(IosManifest.self, from: data)
        }
        let cached = read(cacheRoot.appendingPathComponent("ios-manifest.json"))
        let bundled = Bundle.main.url(forResource: "ios-manifest", withExtension: "json").flatMap(read)
        guard let current = bundled ?? cached else { return nil }
        if let m = cached {
            // Bind legacy audio-only receipts to the manifest under which they were
            // installed, before a newer network manifest replaces that evidence.
            for entry in m.books where hasBookData(entry.bookId) {
                let marker = audioMarkerURL(entry.bookId)
                if let old = try? String(contentsOf: marker, encoding: .utf8),
                   old.trimmingCharacters(in: .whitespacesAndNewlines) == entry.audio.sha256 {
                    try? Self.bundleFingerprint(entry).write(to: marker, atomically: true, encoding: .utf8)
                }
            }
        }
        self.manifest = current
        resetAudioChecks()
        return current
    }

    // MARK: - Per-book download

    /// 这本书是不是**真的**下好了 —— 数据包 + 音频包都得在。
    ///
    /// 以前只看 `outline.json`,于是「数据包下好了、音频包失败/被清掉」的书照样
    /// 显示「已下载」:课文页点「朗读全文」毫无反应,听读完成门槛永远解不开,
    /// 用户也找不到重新下载的入口(iosretention-6)。
    ///
    /// 内置体验包升级只补缺失文件，保留下载标记。资源包更新由数据/音频指纹
    /// 判断；标记缺失或不匹配时回到「需下载」，避免出现已下载却无声音的状态。
    func isBookDownloaded(_ bookId: String) -> Bool {
        hasBookData(bookId) && hasBookAudio(bookId)
    }

    /// 数据包(课程/课文/故事 JSON)是否已解压到本地。
    func hasBookData(_ bookId: String) -> Bool {
        let outline = dataRoot
            .appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookId, isDirectory: true)
            .appendingPathComponent("outline.json")
        return FileManager.default.fileExists(atPath: outline.path)
    }

    /// Show the last receipt immediately. A serial worker checks all original
    /// track references, including choices and guides, without blocking SwiftUI.
    func hasBookAudio(_ bookId: String) -> Bool {
        if let cached = audioReadyCache[bookId] { return cached }
        let entry = manifest?.books.first { $0.bookId == bookId }
        let marker = try? String(contentsOf: audioMarkerURL(bookId), encoding: .utf8)
        let current = entry.map { marker?.trimmingCharacters(in: .whitespacesAndNewlines) == Self.bundleFingerprint($0) }
            ?? (marker != nil || Self.removable(bookId))
        let provisional = current && hasBookData(bookId)
        audioReadyCache[bookId] = provisional
        if provisional {
            let root = cacheRoot
            pendingChecks[bookId] = Task(priority: .utility) { [weak self, damagedFiles, verifier] in
                guard !Task.isCancelled else { return }
                let valid = await verifier.check(bookId, root: root, expected: entry?.audioRefCount, damaged: damagedFiles)
                guard let self, !Task.isCancelled else { return }
                pendingChecks[bookId] = nil
                guard !valid else { return }
                audioReadyCache[bookId] = false
                libraryRevision += 1
            }
        }
        return provisional
    }

    enum OfflineState: Equatable {
        case newBook, needsUpdate, needsAudio, ready
        var action: String {
            switch self {
            case .newBook: "下载"
            case .needsUpdate: "更新"
            case .needsAudio: "补音频"
            case .ready: "已下载"
            }
        }
    }

    nonisolated static func offlineState(data: Bool, installed: Bool, receipt: String?, expected: String) -> OfflineState {
        if !data { return .newBook }
        if installed { return .ready }
        let old = receipt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !old.isEmpty && old != expected ? .needsUpdate : .needsAudio
    }

    func offlineState(_ entry: ManifestEntry) -> OfflineState {
        let data = hasBookData(entry.bookId)
        let installed = data && isBookDownloaded(entry.bookId)
        let receipt = data && !installed ? try? String(contentsOf: audioMarkerURL(entry.bookId), encoding: .utf8) : nil
        return Self.offlineState(data: data, installed: installed, receipt: receipt, expected: Self.bundleFingerprint(entry))
    }

    private var audioMarkerDir: URL {
        audioRoot.appendingPathComponent(".downloaded", isDirectory: true)
    }

    private func audioMarkerURL(_ bookId: String) -> URL {
        audioMarkerDir.appendingPathComponent(bookId)
    }

    nonisolated static func bundleFingerprint(_ entry: ManifestEntry) -> String {
        "\(entry.data.sha256)\n\(entry.audio.sha256)"
    }

    private func writeAudioMarker(_ entry: ManifestEntry) {
        try? FileManager.default.createDirectory(at: audioMarkerDir, withIntermediateDirectories: true)
        try? Self.bundleFingerprint(entry).write(to: audioMarkerURL(entry.bookId), atomically: true, encoding: .utf8)
    }

    private actor AudioVerifier {
        func check(_ id: String, root: URL, expected: Int?, damaged: [String: Date]) -> Bool {
            AssetDownloader.allTracksInstalled(id, root: root, expected: expected, damaged: damaged, reclaim: true)
        }
    }

    /// Check the release's original reference count. Retire a local copy only
    /// when all uses have a verified, byte-addressed replacement in the app.
    nonisolated static func allTracksInstalled(_ id: String, root: URL, expected: Int?, damaged: [String: Date] = [:], reclaim: Bool = false) -> Bool {
        guard !Task.isCancelled, let names = try? tracks(in: root.appendingPathComponent("data/books/\(id)")),
              expected == nil || expected == names.count else { return false }
        let files = FileManager.default
        let valid = names.allSatisfy { relative in
            if let verified = SchoolNarration.verifiedReplacement(relative) { return verified }
            let path = root.appendingPathComponent("audio/\(relative)")
            guard !Task.isCancelled, let attributes = try? files.attributesOfItem(atPath: path.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else { return false }
            if let date = damaged[relative], date == attributes[.modificationDate] as? Date { return false }
            return true
        }
        if valid && reclaim && !StudyAutomation.active {
            SchoolNarration.retireSupersededAudio(in: root, tracks: names)
        }
        return valid
    }

    enum Phase: String {
        case queued = "排队中", book = "下载课本", audio = "下载音频"
        case checking = "校验并解压", installing = "正在安装", removing = "正在清理"
    }

    @Published private(set) var phases: [String: Phase] = [:]
    @Published private(set) var libraryRevision = 0
    private var queue: [ManifestEntry] = []
    private var activeID: String?
    private var transfer: URLSessionDownloadTask?
    private var cancelled = false
    private var transferID = UUID()
    private var activeCheckpoint: URL?
    // URLSession resumes the original URL embedded in the checkpoint.
    // Never let a partial GitHub download bypass the CloudFront attempt.
    private func checkpoint(_ bundle: ManifestBundle, route: URL? = nil) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyTransfers", isDirectory: true)
            .appendingPathComponent(Self.checkpointName(bundle.sha256 + (route?.absoluteString ?? "")))
    }
    nonisolated static func checkpointName(_ sha: String) -> String {
        SHA256.hash(data: Data(sha.utf8)).map { String(format: "%02x", $0) }.joined() + ".resume"
    }
    nonisolated private static func saveCheckpoint(_ bytes: Data?, at path: URL) {
        guard let bytes, !bytes.isEmpty else { return }
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? bytes.write(to: path, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func checkpoints(_ bundle: ManifestBundle) -> [URL] {
        guard let url = try? bundle.downloadURL(relativeTo: releaseBaseURL) else { return [] }
        return ReleaseDownloadRoutes.requests(for: url).map { checkpoint(bundle, route: $0.url) }
    }

    private func clearCheckpoints(_ bundle: ManifestBundle) {
        for file in checkpoints(bundle) + [checkpoint(bundle)] {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func canResume(_ entry: ManifestEntry) -> Bool {
        suspendedID == entry.bookId || [entry.data, entry.audio].flatMap { checkpoints($0) }.contains { FileManager.default.fileExists(atPath: $0.path) }
    }
    @Published private(set) var paused: Set<String> = []
    // Keep the current task (and its staged data) intact while the queue is idle.
    // As soon as another book needs the slot, fall back to a disk checkpoint.
    private var suspendedID: String?
    private var phaseWaiter: CheckedContinuation<Void, Never>?

    private func releaseHold() {
        suspendedID = nil
        phaseWaiter?.resume()
        phaseWaiter = nil
    }

    // A tap can land while the archive is being checked, when there is no
    // URLSession task to suspend. Preserve the verified staging directory too.
    private func awaitActive(_ id: String) async throws {
        while suspendedID == id && !cancelled {
            await withCheckedContinuation { phaseWaiter = $0 }
        }
        if cancelled { throw CancellationError() }
    }
    private let pausedKey = "cstf.pausedDownloads"
    private let unfinishedKey = "cstf.pendingDownloads"

    func discardPaused(_ entry: ManifestEntry) {
        guard paused.remove(entry.bookId) != nil else { return }
        if suspendedID == entry.bookId {
            releaseHold()
            cancelled = true
            transfer?.cancel()
        }
        for part in [entry.data, entry.audio] {
            clearCheckpoints(part)
        }
        bookProgress[entry.bookId] = nil
        saveQueue()
    }

    func recoverInterruptedDownloads() {
        let prior = StudyAutomation.preferences.stringArray(forKey: pausedKey) ?? []
        paused = Set(prior.filter { (!inFlight.contains($0) || $0 == suspendedID) && !isBookDownloaded($0) })
        let ids = StudyAutomation.preferences.stringArray(forKey: unfinishedKey) ?? []
        for id in ids where !paused.contains(id) && !inFlight.contains(id) && !isBookDownloaded(id) {
            bookErrors[id] = "上次下载中断，点重试重新下载。"
        }
    }

    private func saveQueue() {
        StudyAutomation.preferences.set(Array(paused), forKey: pausedKey)
        StudyAutomation.preferences.set(Array(inFlight.union(bookErrors.keys).subtracting(paused)), forKey: unfinishedKey)
    }

    func start(_ entry: ManifestEntry) {
        let id = entry.bookId
        if suspendedID == id {
            releaseHold()
            paused.remove(id)
            if let transfer, transfer.state == .suspended { transfer.resume() }
            saveQueue()
            return
        }
        guard !inFlight.contains(id), !isBookDownloaded(id) else { return }
        bookProgress[id] = 0
        bookErrors[id] = nil
        paused.remove(id)
        phases[id] = .queued
        inFlight.insert(id)
        queue.append(entry)
        if let suspendedID { cancel(suspendedID) }
        saveQueue()
        startNext()
    }

    func cancel(_ id: String) {
        guard let phase = phases[id], phase != .installing && phase != .removing else { return }
        if phase == .queued {
            queue.removeAll { $0.bookId == id }
            phases[id] = nil
            inFlight.remove(id)
            saveQueue()
        } else if activeID == id && !cancelled {
            if queue.isEmpty {
                if let transfer, transfer.state == .running { transfer.suspend() }
                suspendedID = id
                paused.insert(id)
                saveQueue()
                return
            }
            releaseHold()
            cancelled = true
            paused.insert(id)
            saveQueue()
            if let path = activeCheckpoint, let transfer {
                let mark = transferID
                transfer.cancel(byProducingResumeData: { [weak self] data in
                    Task { @MainActor in
                        guard let self, self.paused.contains(id),
                              self.activeID != id || self.transferID == mark else { return }
                        Self.saveCheckpoint(data, at: path)
                        self.objectWillChange.send()
                    }
                })
            } else { transfer?.cancel() }
        }
    }

    private func startNext() {
        guard activeID == nil, !queue.isEmpty else { return }
        let entry = queue.removeFirst()
        activeID = entry.bookId
        phases[entry.bookId] = .book
        cancelled = false
        Task { await performDownload(entry) }
    }

    private func finish(_ id: String) {
        activeID = nil
        if suspendedID == id {
            releaseHold()
            paused.remove(id)
        }
        activeCheckpoint = nil
        transfer = nil
        phases[id] = nil
        inFlight.remove(id)
        saveQueue()
        startNext()
    }

    private func performDownload(_ entry: ManifestEntry) async {
        let id = entry.bookId
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            finish(id)
            Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: staging) }
        }
        let total = max(1, Double(entry.audio.bytes + entry.data.bytes))
        let split = 0.98 * Double(entry.data.bytes) / total
        do {
            try await awaitActive(id)
            if SeedInstaller.gradeThreeBooks.contains(id) || (["g1up", "g1up-2026"].contains(id) && offlineState(entry) == .needsAudio) {
                phases[id] = .installing
                let root = cacheRoot
                try await Task.detached(priority: .utility) {
                    try SeedInstaller.restoreAudio(for: id, into: root)
                    guard Self.allTracksInstalled(id, root: root, expected: entry.audioRefCount, reclaim: true) else {
                        throw AssetDownloadError.unzipFailed("内置音频不完整")
                    }
                }.value
                resetAudioChecks()
                guard isBookDownloaded(id) else { throw AssetDownloadError.unzipFailed("内置课本校验未通过") }
                bookProgress[id] = 1
                libraryRevision += 1
                return
            }
            try await downloadBundle(entry.data, to: staging.appendingPathComponent("data"),
                                     range: 0...split, bookId: id)
            try await awaitActive(id)
            if entry.audio.bytes > 0 {
                phases[id] = .audio
                try await downloadBundle(entry.audio, to: staging, range: split...0.98, bookId: id)
            }
            try await awaitActive(id)
            phases[id] = .installing
            let root = cacheRoot
            try await Task.detached(priority: .utility) {
                // Released book packages are complete. Check the candidate
                // before it can replace any currently readable book.
                guard Self.allTracksInstalled(id, root: staging, expected: entry.audioRefCount) else {
                    throw AssetDownloadError.unzipFailed("下载包录音不完整，已保留原课本")
                }
                try Self.installBook(id, from: staging, into: root, repairAudio: true)
                guard Self.allTracksInstalled(id, root: root, expected: entry.audioRefCount, reclaim: true) else {
                    throw AssetDownloadError.unzipFailed("课本录音不完整，请重新下载")
                }
            }.value
            writeAudioMarker(entry)
            resetAudioChecks()
            bookProgress[id] = 1
            try? markExcludedFromBackup(dataRoot)
            try? markExcludedFromBackup(audioRoot)
            libraryRevision += 1
        } catch {
            resetAudioChecks()
            bookProgress[id] = 0
            guard !cancelled else { return }
            if case AssetDownloadError.sha256Mismatch = error {
                bookErrors[id] = "资源校验未通过，请重新下载。"
            } else if case AssetDownloadError.httpStatus(let code) = error {
                bookErrors[id] = "资源暂时不可用（\(code)），请稍后重试。"
            } else if let network = error as? URLError {
                bookErrors[id] = network.code == .timedOut ? "下载超时，请重试。" : "网络连接中断，联网后可以重试。"
            } else {
                bookErrors[id] = "安装未完成，请检查可用空间后重试。"
            }
        }
    }

    func remove(_ id: String) {
        guard activeID == nil, isBookDownloaded(id), Self.removable(id) else { return }
        activeID = id
        inFlight.insert(id)
        phases[id] = .removing
        bookProgress[id] = nil
        let root = cacheRoot
        Task {
            defer { finish(id) }
            do {
                try await Task.detached(priority: .utility) {
                    try Self.removeBook(id, from: root)
                }.value
                resetAudioChecks()
                bookErrors[id] = nil
                libraryRevision += 1
            } catch {
                bookErrors[id] = "清理未完成，请稍后重试。"
            }
        }
    }

    nonisolated static func removable(_ id: String) -> Bool {
        !id.isEmpty && !["g1up", "g1up-2026"].contains(id) && !SeedInstaller.gradeThreeBooks.contains(id)
            && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    // Content-addressed recordings are shared. Compute the exact difference
    // before removing anything. Preserve the bundled books and all progress.
    nonisolated static func removeBook(_ id: String, from root: URL) throws {
        guard removable(id) else { throw AssetDownloadError.unzipFailed("内置课本") }
        let fm = FileManager.default
        let books = root.appendingPathComponent("data/books")
        let target = books.appendingPathComponent(id)
        let unique = try exclusiveTracks(try tracks(in: target), excluding: id, in: books)
        try fm.removeItem(at: target)
        for path in ["audio/.downloaded/\(id)", "data/story-images/\(id)", "data/textbook-pages/\(id)"] {
            try? fm.removeItem(at: root.appendingPathComponent(path))
        }
        for name in unique { try? fm.removeItem(at: root.appendingPathComponent("audio/" + name)) }
    }

    private nonisolated static func tracks(in dir: URL) throws -> Set<String> {
        let fm = FileManager.default
        let pattern = try NSRegularExpression(pattern: #"/?audio/([a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+)\.(?:mp3|opus|m4a)"#)
        var result = Set<String>()
        for url in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) {
            if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                result.formUnion(try tracks(in: url))
            } else if url.pathExtension == "json" {
                let text = try String(contentsOf: url, encoding: .utf8).replacingOccurrences(of: "\\/", with: "/")
                for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    if let r = Range(match.range(at: 1), in: text) { result.insert(String(text[r]) + ".m4a") }
                }
            }
        }
        return result
    }

    private nonisolated static func exclusiveTracks(_ candidates: Set<String>, excluding id: String, in books: URL) throws -> Set<String> {
        var remaining = candidates
        guard !remaining.isEmpty else { return [] }
        for dir in try FileManager.default.contentsOfDirectory(at: books, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
            where dir.lastPathComponent != id && !remaining.isEmpty {
            if try dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                remaining.subtract(try tracks(in: dir))
            }
        }
        return remaining
    }

    // Called after upgrading the built-in books. Keep clips used by any installed book.
    nonisolated static func unreferencedSeedTracks(_ names: Set<String>, root: URL) throws -> Set<String> {
        try exclusiveTracks(names, excluding: "", in: root.appendingPathComponent("data/books"))
    }

    /// Files are moved on the same volume. Only publish the outline after
    /// shared media and the rest of the book have been installed.
    nonisolated static func installBook(_ id: String, from staging: URL, into root: URL, repairAudio: Bool = false) throws {
        let fm = FileManager.default
        let book = "data/books/\(id)"
        let outline = staging.appendingPathComponent("\(book)/outline.json")
        guard fm.fileExists(atPath: outline.path) else { throw AssetDownloadError.unzipFailed("缺少目录") }
        let previous = try? tracks(in: root.appendingPathComponent(book))
        let audio = staging.appendingPathComponent("audio")
        if fm.fileExists(atPath: audio.path) {
            guard let files = fm.enumerator(at: audio, includingPropertiesForKeys: [.isRegularFileKey],
                                      options: [.skipsHiddenFiles]) else { throw AssetDownloadError.unzipFailed("无法读取音频") }
            for case let file as URL in files {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                let relative = try files.relativeResourcePath(for: file)
                let target = root.appendingPathComponent("audio/\(relative)")
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                do { try fm.moveItem(at: file, to: target) }
                catch CocoaError.fileWriteFileExists {
                    // Only a verified archive may repair a shared address.
                    guard repairAudio, !fm.contentsEqual(atPath: file.path, andPath: target.path) else { continue }
                    try Data(contentsOf: file).write(to: target, options: .atomic)
                }
            }
        }
        for path in ["data/story-images/\(id)", "data/textbook-pages/\(id)", book] {
            let source = staging.appendingPathComponent(path)
            guard fm.fileExists(atPath: source.path) else { continue }
            let target = root.appendingPathComponent(path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: source)
            } else {
                try fm.moveItem(at: source, to: target)
            }
        }
        // Only collect superseded clips after the replacement is visible. On
        // an unreadable sibling book, defer cleanup rather than guess ownership.
        if let previous, let current = try? tracks(in: root.appendingPathComponent(book)),
           let garbage = try? exclusiveTracks(previous.subtracting(current), excluding: id, in: root.appendingPathComponent("data/books")) {
            for name in garbage { try? fm.removeItem(at: root.appendingPathComponent("audio/" + name)) }
        }
    }

    private func downloadBundle(_ bundle: ManifestBundle, to destination: URL,
                                range: ClosedRange<Double>, bookId: String) async throws {
        let url = try bundle.downloadURL(relativeTo: releaseBaseURL)
        let choices = ReleaseDownloadRoutes.requests(for: url)
        let phase = phases[bookId]
        for (i, request) in choices.enumerated() {
            try await awaitActive(bookId)
            do {
                try await downloadAttempt(request, bundle: bundle, to: destination, range: range, bookId: bookId)
                clearCheckpoints(bundle)
                return
            } catch {
                guard !cancelled, !Task.isCancelled, i + 1 < choices.count,
                      Self.canRetryTransfer(error) else { throw error }
                // Signed partial responses cannot be resumed on a different URL.
                transferID = UUID()
                transfer = nil
                try? FileManager.default.removeItem(at: checkpoint(bundle, route: request.url))
                phases[bookId] = phase
                bookProgress[bookId] = range.lowerBound
            }
        }
    }

    nonisolated static func canRetryTransfer(_ error: Error) -> Bool {
        if let network = error as? URLError {
            return network.code != .cancelled && network.code != .notConnectedToInternet
        }
        switch error {
        case AssetDownloadError.httpStatus, AssetDownloadError.sha256Mismatch: return true
        default: return false
        }
    }

    private func downloadAttempt(_ request: URLRequest, bundle: ManifestBundle, to destination: URL,
                                 range: ClosedRange<Double>, bookId: String) async throws {
        let generation = UUID()
        transferID = generation
        let saved = checkpoint(bundle, route: request.url)
        activeCheckpoint = saved
        let resume = try? Data(contentsOf: saved)
        let progress: (Int64, Int64) -> Void = { [weak self] received, expected in
            let total = expected > 0 ? expected : bundle.bytes
            let fraction = min(1, max(0, Double(received) / Double(max(1, total))))
            let value = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
            Task { @MainActor in
                guard let self, self.transferID == generation, self.inFlight.contains(bookId),
                      value > (self.bookProgress[bookId] ?? 0) else { return }
                self.bookProgress[bookId] = value
            }
        }
        let tempURL: URL
        let resp: URLResponse
        do {
            (tempURL, resp) = try await session.download(request: request, resume: resume, started: { self.transfer = $0 }, progress: progress)
        } catch {
            // A server may decline byte ranges or a temporary signed link may expire.
            if !cancelled {
                if resume != nil { try? FileManager.default.removeItem(at: saved) }
                Self.saveCheckpoint((error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data, at: saved)
            }
            throw error
        }
        try? FileManager.default.removeItem(at: saved)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        transfer = nil
        guard !cancelled else { throw CancellationError() }
        phases[bookId] = .checking
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 && !(resume != nil && http.statusCode == 206) {
            throw AssetDownloadError.httpStatus(http.statusCode)
        }
        try await Task.detached(priority: .utility) {
            let actual = try Self.sha256Hex(of: tempURL)
            guard actual == bundle.sha256 else {
                throw AssetDownloadError.sha256Mismatch(expected: bundle.sha256, actual: actual, file: bundle.name)
            }
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            try Self.installArchive(tempURL, destination: destination)
        }.value
        guard !cancelled else { throw CancellationError() }
        bookProgress[bookId] = range.upperBound
    }

    nonisolated static func installArchive(_ archive: URL, destination: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("cstf-install-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.unzipItem(at: archive, to: staging)
        guard let entries = fm.enumerator(at: staging, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
            throw AssetDownloadError.unzipFailed("无法读取解压资源")
        }
        var files: [(URL, URL)] = []
        for case let source as URL in entries {
            let attributes = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard attributes.isSymbolicLink != true else { throw AssetDownloadError.unzipFailed("资源包含符号链接") }
            guard attributes.isRegularFile == true else { continue }
            let relative = try entries.relativeResourcePath(for: source)
            files.append((source, destination.appendingPathComponent(relative)))
        }
        // Complete archive validation precedes any writes to installed resources.
        for (source, target) in files {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) {
                try fm.moveItem(at: source, to: target)
                continue
            }
            let data = try Data(contentsOf: source)
            if (try? Data(contentsOf: target)) != data { try data.write(to: target, options: .atomic) }
        }
    }

    // MARK: - Story illustrations (content-8)

    /// Resolve a story illustration to the locally extracted file, or nil
    /// when the file is missing (callers degrade to a placeholder block).
    ///
    /// The data zip built by `scripts/package-release-ios.sh` carries the
    /// book's illustrations at `story-images/<bookId>/<storyId>.jpg`, which
    /// unzips next to `books/` under `Application Support/cstf/data/`.
    /// `imagePath` is the web-style path from `Story.image`
    /// (e.g. "/story-images/<bookId>/<storyId>.jpg"); when absent we fall
    /// back to the conventional location.
    nonisolated static func storyImageURL(bookId: String, storyId: String, imagePath: String? = nil) -> URL? {
        let root = DataLoader.shared.sandboxDataRoot
        var candidates: [URL] = []
        if let imagePath, !imagePath.isEmpty {
            var rel = imagePath
            if rel.hasPrefix("/") { rel.removeFirst() }
            candidates.append(root.appendingPathComponent(rel))
        }
        candidates.append(
            root.appendingPathComponent("story-images", isDirectory: true)
                .appendingPathComponent(bookId, isDirectory: true)
                .appendingPathComponent("\(storyId).jpg")
        )
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: - Helpers

    private var cacheRoot: URL {
        dataRoot.deletingLastPathComponent()  // .../cstf/
    }

    nonisolated private static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func markExcludedFromBackup(_ url: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try u.setResourceValues(values)
    }
}

// MARK: - URLSession async download with progress

private extension URLSession {
    /// `download(from:)` with a progress callback. Wraps the delegate-based
    /// API in async/await so the call site stays clean.
    func download(
        request: URLRequest,
        resume: Data?,
        started: (URLSessionDownloadTask) -> Void,
        progress: @escaping (Int64, Int64) -> Void
    ) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { cont in
            let completion: @Sendable (URL?,URLResponse?,Error?) -> Void = { tmp, resp, err in
                if let err = err { cont.resume(throwing: err); return }
                guard let tmp, let resp else {
                    cont.resume(throwing: URLError(.badServerResponse)); return
                }
                // Move out of the system tmp dir before iOS reclaims it
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("cstf-\(UUID().uuidString).zip")
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    cont.resume(returning: (dest, resp))
                } catch {
                    cont.resume(throwing: error)
                }
            }
            let task = resume.map { self.downloadTask(withResumeData: $0, completionHandler: completion) }
                ?? self.downloadTask(with: request, completionHandler: completion)
            let observation = task.progress.observe(\.fractionCompleted) { p, _ in
                progress(Int64(p.completedUnitCount), Int64(p.totalUnitCount))
            }
            // Keep the observation alive for the lifetime of the task
            objc_setAssociatedObject(task, &progressObservationKey, observation, .OBJC_ASSOCIATION_RETAIN)
            started(task)
            task.resume()
        }
    }
}

private var progressObservationKey: UInt8 = 0
