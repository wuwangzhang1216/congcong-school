import AVFoundation
import Foundation
import SQLite3
import XCTest
@testable import ChinaTextbookStudy

final class SchoolNarrationTests: XCTestCase {
    func testNoTextbookOrFullVoiceArchiveInApp() throws {
        let root = try XCTUnwrap(Bundle.main.resourceURL)
        for path in ["SchoolVoices", "VoiceCorrections", "seed-data.zip", "grade-three.zip",
                     "edition-voices.zip", "edition-corrections.zip", "ios-manifest.json", "books"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path), path)
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "ondemand-manifest", withExtension: "json"))
    }

    func testExplanationAndAudioChangeTogetherOrNotAtAll() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let raw = Data(#"{"questions":[{"answer":"A","explanation":"旧解析","audio":{"explanation":"old.mp3"}}]}"#.utf8)
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(root.appendingPathComponent("catalog.sqlite").path, &database), SQLITE_OK)
        defer { sqlite3_close(database) }
        let id = String(repeating: "3", count: 64)
        let sha = SchoolNarration.Catalog.digest(raw)
        let sql = """
        CREATE TABLE revisions(id TEXT PRIMARY KEY,changes BLOB);
        INSERT INTO revisions VALUES('\(sha)','[{"path":["questions","0","audio","explanation"],"original":"old.mp3","clip":"\(id)","oldExplanation":"旧解析","explanation":"新解析"}]');
        """
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
        let catalog = SchoolNarration.Catalog(root: root, cache: nil)
        let changed = catalog.applyingCorrections(to: raw)
        let decoded = try XCTUnwrap(try JSONSerialization.jsonObject(with: changed) as? [String: [[String: Any]]])
        let question = try XCTUnwrap(decoded["questions"]?.first)
        XCTAssertEqual(question["answer"] as? String, "A")
        XCTAssertEqual(question["explanation"] as? String, "新解析")
        XCTAssertEqual((question["audio"] as? [String: String])?["explanation"], "/audio/edge17/\(id).m4a")
        XCTAssertEqual(sqlite3_exec(database, "UPDATE revisions SET changes=replace(changes,'旧解析','不同版本')", nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(catalog.applyingCorrections(to: raw), raw)
    }

    @MainActor
    func testOfflineWorkshopAndLanguageSpecificPrompts() throws {
        XCTAssertEqual(NumberWorkshop.library.count, 18)
        for question in NumberWorkshop.library {
            let path = try XCTUnwrap(question.audio?.question)
            let file = try XCTUnwrap(AudioPlayer.shared.resolve(path))
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: file).duration, 0.1)
        }
        let text = "选一个苹果作起点，点一个数一个。"
        let voice = try XCTUnwrap(SchoolNarration.file(forText: text))
        XCTAssertEqual(voice, SchoolNarration.file(forText: " \n" + text + " ", language: "zh"))
        XCTAssertNil(SchoolNarration.file(forText: text, language: "en"))
        XCTAssertNil(AudioPlayer.shared.resolve("/audio/edge17/../../private.m4a"))
    }

    @MainActor
    func testDownloadedClassroomHasOfflinePrompts() async throws {
        try await BookFixture.install("g1up-2026")
        for text in ["教室里有几张课桌？", "先数靠黑板的课桌，再数靠近你的课桌。"] {
            let voice = try XCTUnwrap(SchoolNarration.file(forText: text))
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: voice).duration, 0.25)
        }
    }

    func testPatchRequiresExactDocumentAndPositionAndNeverMutatesLessonText() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = Data(#"{"questions":[{"options":["19","19"],"audio":{"options":["/audio/ab/original.mp3","/audio/ab/original.mp3"]}}]}"#.utf8)
        let id = String(repeating: "1", count: 64)
        let sha = SchoolNarration.Catalog.digest(source)
        let patch = #"[{"path":["questions","0","audio","options","1"],"original":"/audio/ab/original.mp3","clip":"\#(id)"}]"#
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(root.appendingPathComponent("catalog.sqlite").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE revisions(id TEXT PRIMARY KEY,changes BLOB);
        INSERT INTO revisions VALUES('\(sha)','\(patch)');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let catalog = SchoolNarration.Catalog(root: root, cache: nil)
        let modified = catalog.applyingCorrections(to: source)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: modified) as? [String: [[String: Any]]])
        let first = try XCTUnwrap(json["questions"]?.first)
        XCTAssertEqual(first["options"] as? [String], ["19", "19"])
        let audio = try XCTUnwrap(first["audio"] as? [String: [String]])
        XCTAssertEqual(audio["options"], ["/audio/ab/original.mp3", "/audio/edge17/\(id).m4a"])
        let revised = source + Data(" ".utf8)
        XCTAssertEqual(catalog.applyingCorrections(to: revised), revised)
    }

    func testOnlyVerifiedObsoleteBytesAreReclaimedAndInvalidCacheIsRepaired() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = root.appendingPathComponent("cache")
        let parent = root.appendingPathComponent("audio/aa")
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let id = String(repeating: "2", count: 64)
        let old = Data("old".utf8), replacement = Data("replacement".utf8)
        let legacy = parent.appendingPathComponent("old.m4a")
        let shard = root.appendingPathComponent("voice-0.csta")
        let clip = cache.appendingPathComponent(id + ".m4a")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(root.appendingPathComponent("catalog.sqlite").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE clips(id TEXT PRIMARY KEY, part INTEGER,start INTEGER,size INTEGER,sha TEXT);
        INSERT INTO clips VALUES('\(id)',0,0,\(replacement.count),'\(SchoolNarration.Catalog.digest(replacement))');
        CREATE TABLE retired(path TEXT PRIMARY KEY,clip TEXT,sha TEXT);
        INSERT INTO retired VALUES('aa/old.m4a','\(id)','\(SchoolNarration.Catalog.digest(old))');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let catalog = SchoolNarration.Catalog(root: root, cache: cache)
        func clean() { catalog.retireSupersededAudio(in: root, tracks: ["aa/old.m4a"]) }
        try old.write(to: legacy)
        try old.write(to: shard)
        clean()
        XCTAssertTrue(fm.fileExists(atPath: legacy.path))
        XCTAssertNil(catalog.file(forPath: "aa/old.m4a"))
        XCTAssertFalse(catalog.contains(path: "aa/old.m4a"))
        XCTAssertEqual(catalog.verifiedReplacement("aa/old.m4a"), false)
        XCTAssertNil(catalog.verifiedReplacement("bb/shared.m4a"))
        try replacement.write(to: shard)
        XCTAssertEqual(catalog.verifiedReplacement("aa/old.m4a"), true)
        try Data("different user resource".utf8).write(to: legacy)
        clean()
        XCTAssertTrue(fm.fileExists(atPath: legacy.path))
        try old.write(to: legacy)
        clean()
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertTrue(catalog.contains(path: "/audio/aa/old.mp3"))
        XCTAssertFalse(fm.fileExists(atPath: clip.path))
        try old.write(to: clip)
        let resolved = try XCTUnwrap(catalog.file(forPath: "/audio/aa/old.mp3"))
        XCTAssertEqual(try Data(contentsOf: resolved), replacement)
        XCTAssertEqual(catalog.file(forPath: "audio/edge17/\(id).m4a"), resolved)
        // A damaged cache entry must be repairable even in the same process.
        try old.write(to: clip)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(catalog.file(forPath: "aa/old.m4a"))), replacement)
        let orphan = cache.appendingPathComponent(String(repeating: "3", count: 64) + ".m4a")
        try old.write(to: orphan)
        catalog.removeObsoleteClips()
        XCTAssertFalse(fm.fileExists(atPath: orphan.path))
        XCTAssertTrue(fm.fileExists(atPath: clip.path))
    }
}
