import XCTest
import CryptoKit
import ZIPFoundation
@testable import ChinaTextbookStudy

final class ResourceUpgradeTests: XCTestCase {
    private func seedArchive(root: URL, name: String, files: [String: String]) throws -> URL {
        let source = root.appendingPathComponent(name)
        for (path, text) in files {
            let file = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let archive = root.appendingPathComponent(name + ".zip")
        try FileManager.default.zipItem(at: source, to: archive, shouldKeepParent: false)
        return archive
    }

    private func seedFile(_ root: URL, _ path: String, _ text: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func testCleanInstallVerifiesAudioAndKeepsUnrelatedFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("installed")
        try seedFile(target, "progress.json", "keep")
        let files = ["audio/ab/a.m4a": "first", "audio/cd/b.m4a": "second",
                     "data/books/g1up/outline.json": "outline"]
        var hashes = files.mapValues { text in
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        hashes["audio/cd/b.m4a"] = "incorrect"
        let info: [String: Any] = ["legacy": [String: [String]](),
                                   "books": ["g1up": ["fingerprint": "new", "files": hashes] as [String: Any]]]
        let metadata = try JSONSerialization.data(withJSONObject: info)
        var entries = files
        entries["seed-upgrade.json"] = String(decoding: metadata, as: UTF8.self)
        entries["progress.json"] = "do not publish"
        let seed = try seedArchive(root: root, name: "fresh", files: entries)
        XCTAssertTrue(try SeedInstaller.install(zipURL: seed, cstfRoot: target))
        for (path, text) in files {
            XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent(path)), Data(text.utf8))
        }
        XCTAssertFalse(fm.fileExists(atPath: target.appendingPathComponent("audio/.downloaded/g1up").path))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("progress.json")), Data("keep".utf8))
    }

    func testAudioVerificationIncludesGuidesAndOptionsBeyondTheFirstEightSamples() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let references = (0..<10).map { "/audio/ab/fixture-\($0).mp3" }
        let json: [String: Any] = [
            "questions": [["audio": ["options": Array(references.prefix(9))]]],
            "knowledge": ["audio": ["tips": references[9]]]
        ]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
        try seedFile(root, "data/books/test/lessons/one.json", text)
        func verify() -> Bool { AssetDownloader.allTracksInstalled("test", root: root, expected: 10) }
        for i in 0..<8 { try seedFile(root, "audio/ab/fixture-\(i).m4a", "sample") }
        XCTAssertFalse(verify())
        try seedFile(root, "audio/ab/fixture-9.m4a", "guide")
        XCTAssertFalse(verify())
        try seedFile(root, "audio/ab/fixture-8.m4a", "")
        XCTAssertFalse(verify())
        try seedFile(root, "audio/ab/fixture-8.m4a", "choice")
        XCTAssertTrue(verify())
        XCTAssertFalse(AssetDownloader.allTracksInstalled("test", root: root, expected: 11))
    }

    func testVerifiedRedownloadRepairsAnExistingBrokenClip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let stage = root.appendingPathComponent("stage")
        let path = "audio/ab/fixture-damaged.m4a"
        try seedFile(root, path, "broken")
        try seedFile(stage, path, "correct")
        try seedFile(stage, "data/books/test/outline.json", #"["/audio/ab/fixture-damaged.mp3"]"#)
        try AssetDownloader.installBook("test", from: stage, into: root, repairAudio: true)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(path)), Data("correct".utf8))
    }

    func testNewArchiveAtSamePathSizeAndTimeStillInstalls() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("installed")
        let seed = try seedArchive(root: root, name: "first", files: ["audio/aa/a.m4a": "a"])
        let next = try seedArchive(root: root, name: "other", files: ["audio/bb/b.m4a": "b"])
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let replacement = try Data(contentsOf: next)
        XCTAssertEqual(try Data(contentsOf: seed).count, replacement.count)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: seed.path)
        XCTAssertTrue(try SeedInstaller.install(zipURL: seed, cstfRoot: target))
        try replacement.write(to: seed)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: seed.path)
        XCTAssertTrue(try SeedInstaller.install(zipURL: seed, cstfRoot: target))
        XCTAssertTrue(fm.fileExists(atPath: target.appendingPathComponent("audio/aa/a.m4a").path))
        XCTAssertTrue(fm.fileExists(atPath: target.appendingPathComponent("audio/bb/b.m4a").path))
    }

    func testCleanupTargetsOnlyInstallerOwnedDirectories() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let stale = ".seed-install-" + UUID().uuidString
        try seedFile(root, stale + "/audio/aa/partial", "partial")
        let preserved = [".seed-install-manual/file", ".seed-install-" + UUID().uuidString,
                         "progress.json", "audio/.downloaded/g1up", "data/books/g1up/outline.json"]
        for path in preserved { try seedFile(root, path, "keep") }
        let link = root.appendingPathComponent(".seed-install-" + UUID().uuidString)
        try fm.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("data"))
        SeedInstaller.discardInterruptedStages(in: root)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(stale).path))
        XCTAssertTrue(fm.fileExists(atPath: link.path))
        for path in preserved {
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(path)), Data("keep".utf8))
        }
    }

    func testReplacementPrunesOnlyUnsharedRetiredClips() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let stage = root.appendingPathComponent("stage")
        try seedFile(root, "data/books/g2up/outline.json", #"["/audio/aa/old.mp3","/audio/bb/shared.mp3"]"#)
        try seedFile(root, "data/books/g2down/outline.json", #"["/audio/bb/shared.mp3"]"#)
        try seedFile(root, "audio/aa/old.m4a", "retired")
        try seedFile(root, "audio/bb/shared.m4a", "shared")
        try seedFile(root, "progress.json", "preserve")
        try seedFile(stage, "data/books/g2up/outline.json", #"["/audio/cc/new.mp3"]"#)
        try seedFile(stage, "audio/cc/new.m4a", "new")
        try AssetDownloader.installBook("g2up", from: stage, into: root)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("audio/aa/old.m4a").path))
        for name in ["audio/bb/shared.m4a", "audio/cc/new.m4a", "progress.json"] {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(name).path))
        }
    }

    func testRecognizedSeedOnlyUpgradesMatchingFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let name = "data/books/g1up/outline.json"
        func hash(_ text: String) -> String {
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let payload = #"{"books":{"g1up":{"files":{"\#(name)":"\#(hash("new"))"},"fingerprint":"current"}},"legacy":{"\#(name)":["\#(hash("old"))"]}}"#
        let archive = try seedArchive(root: root, name: "newseed", files: [name:"new", "seed-upgrade.json":payload])
        for source in ["old","downloaded"] {
            let install = root.appendingPathComponent(source)
            try seedFile(install, name, source)
            _ = try SeedInstaller.install(zipURL: archive, cstfRoot: install)
            XCTAssertEqual(try String(contentsOf: install.appendingPathComponent(name), encoding: .utf8), source == "old" ? "new" : source)
            XCTAssertEqual(fm.fileExists(atPath: install.appendingPathComponent("audio/.downloaded/g1up").path), source == "old")
        }
    }

    func testSeedReplacesKnownOldAudioWithoutDeletingOtherBooksRecordings() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed")
        let hashes = SHA256.hash(data: Data("old".utf8)).map { String(format: "%02x", $0) }.joined()
        let clip = "audio/ab/active.m4a"
        let removed = "audio/ab/retired.m4a"
        let shared = "audio/ab/shared.m4a"
        try seedFile(installed,"data/books/g2up/outline.json", #"["/audio/ab/shared.mp3"]"#)
        for item in [clip,removed,shared] { try seedFile(installed, item, "old") }
        let legacy = Dictionary(uniqueKeysWithValues: [clip,removed,shared].map { ($0, [hashes]) })
        let entries = [clip:"active", "data/books/g1up/outline.json":"outline"]
        let files = entries.mapValues { SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x",$0) }.joined() }
        let info: [String:Any] = ["legacy":legacy, "books":["g1up":["fingerprint":"v2", "files":files]]]
        let meta = try JSONSerialization.data(withJSONObject: info)
        let archive = try seedArchive(root: root, name: "bundle", files: entries.merging(
            ["seed-upgrade.json": String(decoding: meta, as: UTF8.self)]) { _,value in value })
        _ = try SeedInstaller.install(zipURL: archive, cstfRoot: installed)
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent(clip), encoding: .utf8), "active")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent(shared), encoding: .utf8), "old")
        XCTAssertFalse(fm.fileExists(atPath: installed.appendingPathComponent(removed).path))
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/.downloaded/g1up"), encoding: .utf8), "v2")
    }

    func testLegacySeedUpgradePreservesDownloadedBooksAudioReceiptsAndGrades() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed")
        let existing = ["data/books/g1up/outline.json": "downloaded original book",
                        "audio/aa/old.m4a": "downloaded audio",
                        "audio/.downloaded/g1up": "verified download receipt",
                        "progress.json": "existing stars and completed lessons",
                        "seed-version.txt": "1792859899"]
        for (path, text) in existing { try seedFile(installed, path, text) }
        let archive = try seedArchive(root: root, name: "seed", files: [
            "data/books/g1up/outline.json": "bundled demo must not replace downloaded book",
            "audio/bb/demo.m4a": "missing demo audio"])
        XCTAssertTrue(try SeedInstaller.install(zipURL: archive, cstfRoot: installed))
        for (path, text) in existing where path != "seed-version.txt" {
            XCTAssertEqual(try Data(contentsOf: installed.appendingPathComponent(path)), Data(text.utf8))
        }
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/bb/demo.m4a"), encoding: .utf8), "missing demo audio")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("seed-version.txt"), encoding: .utf8).count, 64)
    }

    func testLegacySuccessStampWithMissingFilesIsRepairedOnce() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed")
        let lesson = "data/books/first/lessons/start.json"
        let media = "audio/ab/prompt.m4a"
        let archive = try seedArchive(root: root, name: "seed", files: [lesson: "question", media: "voice"])
        let oldStamp = SHA256.hash(data: try Data(contentsOf: archive))
            .map { String(format: "%02x", $0) }.joined()
        try seedFile(installed, "seed-version.txt", oldStamp)
        try seedFile(installed, "progress.json", "unchanged")
        XCTAssertTrue(try SeedInstaller.install(zipURL: archive, cstfRoot: installed))
        for (path, value) in [lesson: "question", media: "voice", "progress.json": "unchanged"] {
            XCTAssertEqual(try Data(contentsOf: installed.appendingPathComponent(path)), Data(value.utf8))
        }
        XCTAssertFalse(try SeedInstaller.install(zipURL: archive, cstfRoot: installed))
    }

    func testIdenticalSeedWithNewPackagingTimestampDoesNotReinstall() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let archive = try seedArchive(root: root, name: "seed", files: ["data/books/g1up/outline.json": "original"])
        let installed = root.appendingPathComponent("installed")
        XCTAssertTrue(try SeedInstaller.install(zipURL: archive, cstfRoot: installed))
        let stamp = try Data(contentsOf: installed.appendingPathComponent("seed-version.txt"))
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_900_000_000)], ofItemAtPath: archive.path)
        XCTAssertFalse(try SeedInstaller.install(zipURL: archive, cstfRoot: installed))
        XCTAssertEqual(try Data(contentsOf: installed.appendingPathComponent("seed-version.txt")), stamp)
    }

    func testChangedSeedAddsIndependentBookAndKeepsOriginalResources() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed")
        let first = try seedArchive(root: root, name: "first", files: [
            "data/books/g1up/outline.json": "original book", "audio/aa/old.m4a": "original audio"])
        try SeedInstaller.install(zipURL: first, cstfRoot: installed)
        let previousStamp = try Data(contentsOf: installed.appendingPathComponent("seed-version.txt"))
        let next = try seedArchive(root: root, name: "next", files: [
            "data/books/g1up/outline.json": "replacement must be ignored",
            "data/books/g1up-54-qingdao/outline.json": "independent five-four book",
            "audio/bb/new.m4a": "new audio"])
        XCTAssertTrue(try SeedInstaller.install(zipURL: next, cstfRoot: installed))
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("data/books/g1up/outline.json"), encoding: .utf8), "original book")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/aa/old.m4a"), encoding: .utf8), "original audio")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("data/books/g1up-54-qingdao/outline.json"), encoding: .utf8), "independent five-four book")
        XCTAssertNotEqual(try Data(contentsOf: installed.appendingPathComponent("seed-version.txt")), previousStamp)
    }

    func testCorruptSeedKeepsOldResourcesAndVersionStamp() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed")
        let existing = ["data/books/g1up/outline.json": "original book", "audio/aa/old.m4a": "original audio", "seed-version.txt": "legacy timestamp"]
        for (path, text) in existing { try seedFile(installed, path, text) }
        let corrupt = root.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: corrupt)
        XCTAssertThrowsError(try SeedInstaller.install(zipURL: corrupt, cstfRoot: installed))
        for (path, text) in existing {
            XCTAssertEqual(try Data(contentsOf: installed.appendingPathComponent(path)), Data(text.utf8))
        }
    }

    func testDataOnlyAndAudioOnlyUpdatesInvalidateTheInstalledReceipt() {
        func entry(_ data: String, _ audio: String) -> ManifestEntry {
            ManifestEntry(bookId: "chinese-g1up", audioRefCount: 1,
                data: ManifestBundle(name: "data.zip", bytes: 1, sha256: data),
                audio: ManifestBundle(name: "audio.zip", bytes: 1, sha256: audio))
        }
        let old = AssetDownloader.bundleFingerprint(entry("data-old", "audio-old"))
        XCTAssertNotEqual(old, AssetDownloader.bundleFingerprint(entry("data-new", "audio-old")))
        XCTAssertNotEqual(old, AssetDownloader.bundleFingerprint(entry("data-old", "audio-new")))
        XCTAssertEqual(old, AssetDownloader.bundleFingerprint(entry("data-old", "audio-old")))
    }

    func testArchiveUpgradeReplacesExistingResourcesAndPreservesOtherFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let destination = root.appendingPathComponent("installed")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("new lesson and pinyin paths".utf8).write(to: source.appendingPathComponent("lesson.json"))
        try Data("old lesson".utf8).write(to: destination.appendingPathComponent("lesson.json"))
        let progress = Data("existing completed grades".utf8)
        try progress.write(to: destination.appendingPathComponent("other-file.json"))
        let archive = root.appendingPathComponent("update.zip")
        try fm.zipItem(at: source, to: archive, shouldKeepParent: false)
        try AssetDownloader.installArchive(archive, destination: destination)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("lesson.json")), Data("new lesson and pinyin paths".utf8))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("other-file.json")), progress)
        // A repeated verified install is idempotent.
        try AssetDownloader.installArchive(archive, destination: destination)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("other-file.json")), progress)
    }

    func testCorruptArchiveDoesNotChangeInstalledResources() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("lesson.json")
        let original = Data("existing lesson".utf8)
        try original.write(to: file)
        let corrupt = root.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: corrupt)
        XCTAssertThrowsError(try AssetDownloader.installArchive(corrupt, destination: root))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }
}

extension ResourceUpgradeTests {
    func testReleaseRouteMatchesOnlyThePinnedAsset() throws {
        let index = ReleaseDownloadRoutes.self
        let url = try XCTUnwrap(URL(string: "https://github.com/wuwangzhang1216/congcong-school/releases/download/v1.9.6-ios-resources/data-g3up-beishida-2026.zip"))
        let choices = index.requests(for: url)
        XCTAssertEqual(choices.last?.url, url)
        XCTAssertEqual(choices.first?.url?.absoluteString, "https://d3nmsqi4n72idj.cloudfront.net/ios/v1.9.6-ios-resources/data-g3up-beishida-2026.zip")
        XCTAssertEqual(choices.map(\.timeoutInterval), [15, 60])
        XCTAssertNil(choices.last?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(index.requests(for: url).map { $0.url?.host }, [index.mirrorHost, "github.com"])
        XCTAssertEqual(index.requests(for: url.appendingPathExtension("bak")).count, 1)
        for name in ["ios-manifest.json", "audio-ios-g3up-beishida-2026.zip"] {
            let attempts = index.requests(for: url.deletingLastPathComponent().appendingPathComponent(name))
            XCTAssertEqual(attempts.map { $0.url?.host }, [index.mirrorHost, "github.com"])
            XCTAssertEqual(attempts.first?.url?.path, "/ios/\(index.mirroredTag)/\(name)")
        }
        let legacy = ManifestBundle(name: "data-chinese-g1up.zip", bytes: 1, sha256: "test", releaseTag: "v1.9.5-ios-resources")
        let prior = try legacy.downloadURL(relativeTo: url.deletingLastPathComponent())
        XCTAssertEqual(index.requests(for: prior).first?.url?.absoluteString,
                       "https://d3nmsqi4n72idj.cloudfront.net/ios/v1.9.5-ios-resources/data-chinese-g1up.zip")
        XCTAssertEqual(index.requests(for: prior).last?.url, prior)
        for component in ["v1.9.6-ios-resources", "github.com", "congcong-school"] {
            let other = try XCTUnwrap(URL(string: url.absoluteString.replacingOccurrences(of: component, with: "other")))
            XCTAssertEqual(index.requests(for: other).count, 1)
        }
    }

    func testRetryOnlyBeforeInstallationAndNeverForCancellation() {
        XCTAssertTrue(AssetDownloader.canRetryTransfer(URLError(.timedOut)))
        XCTAssertTrue(AssetDownloader.canRetryTransfer(AssetDownloadError.httpStatus(503)))
        XCTAssertTrue(AssetDownloader.canRetryTransfer(AssetDownloadError.httpStatus(502)))
        XCTAssertTrue(AssetDownloader.canRetryTransfer(AssetDownloadError.sha256Mismatch(expected: "a", actual: "b", file: "x")))
        XCTAssertFalse(AssetDownloader.canRetryTransfer(AssetDownloadError.unzipFailed("disk")))
        XCTAssertFalse(AssetDownloader.canRetryTransfer(URLError(.cancelled)))
        XCTAssertFalse(AssetDownloader.canRetryTransfer(CancellationError()))
    }
}
