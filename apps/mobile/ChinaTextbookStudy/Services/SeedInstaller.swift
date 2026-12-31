import Foundation
import CryptoKit
import ZIPFoundation

extension FileManager.DirectoryEnumerator {
    /// On device Foundation may enumerate /private/var/... for a /var/... URL.
    /// Use depth relative to this enumeration, never the absolute prefix length.
    func relativeResourcePath(for file: URL) throws -> String {
        let depth = level
        let parts = file.pathComponents.suffix(depth)
        guard depth > 0, parts.count == depth,
              parts.allSatisfy({ !["/", ".", ".."].contains($0) }) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return parts.joined(separator: "/")
    }
}

/// Upgrade cleanup only. Textbooks are installed exclusively by AssetDownloader.
enum SeedInstaller {
    // Serialize app launches, extra windows and offline tests on the same
    // worker. Decompression and filesystem checks never run on the UI thread.
    private actor Worker {
        func prepare() { SeedInstaller.installIfNeeded() }
    }
    private static let worker = Worker()
    static func prepare() async { await worker.prepare() }

    private static func installIfNeeded() {
        discardInterruptedStages(in: DataLoader.shared.sandboxDataRoot.deletingLastPathComponent())
    }

    private static let stagePrefix = ".seed-install-"

    /// A killed app cannot execute defer. Only the serialized worker may
    /// reclaim an interrupted staging directory, before starting a new one.
    static func discardInterruptedStages(in root: URL) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys)) else {
            return
        }
        for child in children {
            let name = child.lastPathComponent
            guard name.hasPrefix(stagePrefix),
                  let id = UUID(uuidString: String(name.dropFirst(stagePrefix.count))),
                  name == stagePrefix + id.uuidString,
                  let values = try? child.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isSymbolicLink == false else { continue }
            try? fm.removeItem(at: child)
        }
    }

    /// Seed updates only add missing files. Downloaded textbooks, audio and
    /// receipts may share this tree and must survive an app/seed upgrade.
    /// Revised textbook contents use independent book IDs; explicit downloads
    /// handle replacements verified by their resource-manifest fingerprints.
    #if DEBUG
    @discardableResult
    static func install(zipURL: URL, cstfRoot: URL, stampName: String = "seed-version.txt", force: Bool = false) throws -> Bool {
        let fm = FileManager.default
        // Reinstall once over older stamps that could point to misplaced files.
        // Only known seed revisions are upgraded. No progress files are managed here.
        var digest = SHA256()
        digest.update(data: Data("seed-layout-v2".utf8))
        digest.update(data: try Data(contentsOf: zipURL, options: .mappedIfSafe))
        let bundledVersion = hex(digest.finalize())
        try fm.createDirectory(at: cstfRoot, withIntermediateDirectories: true)
        let stampURL = cstfRoot.appendingPathComponent(stampName)
        if !force, let stamped = try? String(contentsOf: stampURL, encoding: .utf8),
           stamped.trimmingCharacters(in: .whitespacesAndNewlines) == bundledVersion {
            return false
        }
        // Fully extract before touching installed files. A corrupt seed cannot
        // wipe a working offline book or leave a success stamp behind.
        let stage = cstfRoot.appendingPathComponent(stagePrefix + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: stage) }
        try fm.unzipItem(at: zipURL, to: stage)
        try mergeExtractedSeed(from: stage, into: cstfRoot, repairAudio: force)
        try bundledVersion.write(to: stampURL, atomically: true, encoding: .utf8)
        return true
    }

    private struct Upgrade: Decodable {
        struct Book: Decodable {
            let files: [String: String]
            let fingerprint: String
        }
        let books: [String: Book]
        let legacy: [String: [String]]
    }

    // Receipt verification touches thousands of small clips. Avoid invoking
    // Foundation's format-string machinery for every individual digest byte.
    private static let digits = Array("0123456789abcdef".utf8)
    private static func hex(_ digest: SHA256.Digest) -> String {
        var result = [UInt8]()
        result.reserveCapacity(64)
        for byte in digest {
            result.append(digits[Int(byte >> 4)])
            result.append(digits[Int(byte & 15)])
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func hash(_ file: URL) throws -> String {
        try hex(SHA256.hash(data: Data(contentsOf: file, options: .mappedIfSafe)))
    }

    /// The seed contains thousands of audio files and fewer than a hundred
    /// documents. On a fresh install publish just the audio subtree in one
    /// move. Existing audio (including receipts) always takes the merge path.
    /// Never move a link or special file that the regular merge would skip.
    private static func publishNewAudio(from stage: URL, into root: URL) throws {
        let fm = FileManager.default
        let source = stage.appendingPathComponent("audio", isDirectory: true)
        let target = root.appendingPathComponent("audio", isDirectory: true)
        guard !fm.fileExists(atPath: target.path), fm.fileExists(atPath: source.path) else { return }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        let folder = try source.resourceValues(forKeys: keys)
        guard folder.isDirectory == true, folder.isSymbolicLink == false else { return }
        var readable = true
        guard let files = fm.enumerator(at: source, includingPropertiesForKeys: Array(keys),
                                        errorHandler: { _, _ in readable = false; return false }) else {
            return
        }
        for case let url as URL in files {
            let values = try url.resourceValues(forKeys: keys)
            guard values.isSymbolicLink == false,
                  values.isRegularFile == true || values.isDirectory == true else { return }
        }
        guard readable else { return }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        // moveItem will not overwrite an existing destination. A download
        // that created the directory meanwhile must take precedence.
        do { try fm.moveItem(at: source, to: target) }
        catch CocoaError.fileWriteFileExists { return }
    }

    static func mergeExtractedSeed(from stage: URL, into cstfRoot: URL, repairAudio: Bool = false) throws {
        let fm = FileManager.default
        let metadata = stage.appendingPathComponent("seed-upgrade.json")
        let upgrade = try fm.fileExists(atPath: metadata.path)
            ? JSONDecoder().decode(Upgrade.self, from: Data(contentsOf: metadata)) : nil
        try publishNewAudio(from: stage, into: cstfRoot)
        guard let enumerator = fm.enumerator(at: stage, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw CocoaError(.fileReadUnknown)
        }
        for case let source as URL in enumerator {
            guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            let relative = try enumerator.relativeResourcePath(for: source)
            guard relative == "CONTENT-LICENSE.md" || relative.hasPrefix("data/books/") ||
                  relative.hasPrefix("audio/") || relative.hasPrefix("data/textbook-pages/") ||
                  relative.hasPrefix("data/story-images/") else { continue }
            let destination = cstfRoot.appendingPathComponent(relative)
            if fm.fileExists(atPath: destination.path) {
                if repairAudio && relative.hasPrefix("audio/") && relative.hasSuffix(".m4a") {
                    if !fm.contentsEqual(atPath: source.path, andPath: destination.path) {
                        try Data(contentsOf: source).write(to: destination, options: .atomic)
                    }
                    continue
                }
                guard let legacy = upgrade?.legacy[relative],
                      let current = try? hash(destination), legacy.contains(current),
                      try hash(source) != current else { continue }
                try Data(contentsOf: source).write(to: destination, options: .atomic)
                continue
            }
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Same-volume move publishes a complete extracted file atomically.
            try fm.moveItem(at: source, to: destination)
        }
        if let upgrade {
            let bundled = Set(upgrade.books.values.flatMap { $0.files.keys })
            let candidates = Set(upgrade.legacy.keys.compactMap { path -> String? in
                guard path.hasPrefix("audio/"), path.hasSuffix(".m4a"), !bundled.contains(path),
                      !path.contains(".."), let current = try? hash(cstfRoot.appendingPathComponent(path)),
                      upgrade.legacy[path]?.contains(current) == true else { return nil }
                return String(path.dropFirst("audio/".count))
            })
            if let orphaned = try? AssetDownloader.unreferencedSeedTracks(candidates, root: cstfRoot) {
                for path in orphaned { try? fm.removeItem(at: cstfRoot.appendingPathComponent("audio/" + path)) }
            }
        }
        // A receipt covers the exact data and media, including shared files.
        // Never stamp a partially installed or externally revised book.
        for (id, book) in upgrade?.books ?? [:] {
            guard !book.files.isEmpty, book.files.keys.contains("data/books/\(id)/outline.json"),
                  book.files.allSatisfy({ path, expected in
                      (try? hash(cstfRoot.appendingPathComponent(path))) == expected
                  }) else { continue }
            let receipts = cstfRoot.appendingPathComponent("audio/.downloaded")
            try fm.createDirectory(at: receipts, withIntermediateDirectories: true)
            try book.fingerprint.write(to: receipts.appendingPathComponent(id), atomically: true, encoding: .utf8)
        }
    }
    #endif
}
