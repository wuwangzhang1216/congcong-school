import XCTest
@testable import ChinaTextbookStudy

final class SeedUpgradeTests: XCTestCase {
    func testSeedUpgradePreservesDownloadedBooksAndAudio() throws {
        let fm = FileManager.default
        let testRoot = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: testRoot) }
        let installed = testRoot.appendingPathComponent("installed")
        let staged = testRoot.appendingPathComponent("staged")
        func write(_ text: String, root: URL, path: String) throws {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        try write("downloaded-content", root: installed, path: "data/books/g1up/outline.json")
        try write("manifest-sha", root: installed, path: "audio/.downloaded/g1up")
        try write("other-book-audio", root: installed, path: "audio/ab/existing.m4a")
        try write("older-seed", root: staged, path: "data/books/g1up/outline.json")
        try write("revised-book", root: staged, path: "data/books/g1up-2026/outline.json")
        try write("new-seed-audio", root: staged, path: "audio/cd/new.m4a")
        try SeedInstaller.mergeExtractedSeed(from: staged, into: installed)
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("data/books/g1up/outline.json")), "downloaded-content")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/ab/existing.m4a")), "other-book-audio")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("data/books/g1up-2026/outline.json")), "revised-book")
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/cd/new.m4a")), "new-seed-audio")
        // A repeated merge is safe and does not require clearing the cache.
        try SeedInstaller.mergeExtractedSeed(from: staged, into: installed)
        XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("audio/ab/existing.m4a")), "other-book-audio")
    }

    @MainActor
    func testBundledDownloadIndexCoversEveryBook() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "ondemand-manifest", withExtension: "json"))
        let manifest = try JSONDecoder().decode(IosManifest.self, from: Data(contentsOf: url))
        let books = try DataLoader.shared.loadSeedIndex().books
        XCTAssertEqual(Set(books.map(\.id)), Set(manifest.books.map(\.bookId)))
        XCTAssertEqual(books.count, manifest.books.count)
        for entry in manifest.books {
            XCTAssertGreaterThan(entry.data.bytes, 0)
            XCTAssertGreaterThan(entry.audio.bytes, 0)
        }
    }

    func testRetryCanCompleteOverSeedAndSharedAudio() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("installed")
        let staged = root.appendingPathComponent("staged")
        func write(_ value: String, base: URL, path: String) throws {
            let file = base.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(value.utf8).write(to: file)
        }
        let outline = "data/books/g1up/outline.json"
        try write("seed", base: target, path: outline)
        try write("existing", base: target, path: "audio/ab/one.m4a")
        try write("duplicate", base: staged, path: "audio/ab/one.m4a")
        try write("new", base: staged, path: "audio/ab/two.m4a")
        XCTAssertThrowsError(try AssetDownloader.installBook("g1up", from: staged, into: target))
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent(outline)), "seed")
        for _ in 0..<2 {
            try write(#"["/audio/ab/one.m4a","/audio/ab/two.m4a"]"#, base: staged, path: outline)
            try AssetDownloader.installBook("g1up", from: staged, into: target)
        }
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent(outline)), #"["/audio/ab/one.m4a","/audio/ab/two.m4a"]"#)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("audio/ab/one.m4a")), "existing")
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("audio/ab/two.m4a")), "new")
    }
}

extension SeedUpgradeTests {
    func testRemovingDownloadedBookPreservesSharedAudioAndProgress() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        func write(_ path: String, _ text: String = "sample") throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        try write("data/books/chinese-g1up/lessons/test.json", #"["/audio/aa/shared.mp3","/audio/ab/own.edge-xyz.opus?v=2"]"#)
        try write("data/books/g1up/outline.json", #"["\/audio\/aa\/shared.mp3"]"#)
        try write("audio/.downloaded/chinese-g1up")
        try write("audio/aa/shared.m4a")
        try write("audio/ab/own.edge-xyz.m4a")
        try write("data/story-images/chinese-g1up/test.jpg")
        try write("progress.json")
        XCTAssertTrue(AssetDownloader.removable("g1up"))
        XCTAssertFalse(AssetDownloader.removable("../data"))
        try AssetDownloader.removeBook("chinese-g1up", from: root)
        for path in ["data/books/chinese-g1up", "audio/.downloaded/chinese-g1up", "audio/ab/own.edge-xyz.m4a", "data/story-images/chinese-g1up"] {
            XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(path).path))
        }
        for path in ["data/books/g1up/outline.json", "audio/aa/shared.m4a", "progress.json"] {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(path).path))
        }
    }
}

final class ParallelEditionTests: XCTestCase {
    @MainActor
    func testOfflineBooksIncludeEveryActivityCoverAndRecording() async throws {
        await SeedInstaller.prepare()
        let loader = DataLoader.shared
        let downloader = AssetDownloader.shared
        _ = try XCTUnwrap(downloader.loadCachedManifest())
        let math = "g3up-beishida-2026", english = "english-g3up-hujiao-2026"
        for id in [math, english] {
            try await BookFixture.install(id)
            XCTAssertTrue(downloader.isBookDownloaded(id), id)
            XCTAssertTrue(AssetDownloader.removable(id))
            let outline = try loader.loadOutline(bookId: id)
            let lessons = outline.pathLessonMetas(bookId: id)
            let exams = outline.examSlots(bookId: id)
            XCTAssertEqual(lessons.count, id == math ? 41 : 24)
            XCTAssertEqual(exams.count, id == math ? 11 : 8)
            let stories = try XCTUnwrap(loader.loadStories(bookId: id)?.stories)
            XCTAssertEqual(stories.count, id == math ? 48 : 32)
            XCTAssertEqual(Set(stories.compactMap(\.lessonId)), Set(lessons.map(\.id)))
            var items = [Question]()
            var tracks = Set<String>()
            for lessonId in lessons.map(\.id) + exams.map(\.lessonId) {
                let lesson = try loader.loadLesson(bookId: id, lessonId: lessonId)
                XCTAssertEqual(lesson.questions.count, 6)
                items.append(contentsOf: lesson.questions)
            }
            for story in stories {
                XCTAssertNotNil(AssetDownloader.storyImageURL(bookId: id, storyId: story.id, imagePath: story.image))
                XCTAssertEqual(story.questions.count, 8)
                items += story.questions.map(\.practiceQuestion)
                for s in story.sentences { tracks.insert(try XCTUnwrap(s.audio)) }
            }
            let lines = try loader.loadPassages(bookId: id)?.passages.flatMap(\.sentences) ?? []
            XCTAssertEqual(lines.count, id == english ? 84 : 0)
            for line in lines { tracks.insert(try XCTUnwrap(line.audio)) }
            for q in items {
                XCTAssertTrue(Grade.gradeAnswer(question: q, userAnswer: q.answer), "\(id) #\(q.id)")
                XCTAssertFalse(Grade.gradeAnswer(question: q, userAnswer: ""))
                tracks.insert(try XCTUnwrap(q.audio?.question))
                tracks.insert(try XCTUnwrap(q.audio?.explanation))
                for track in q.audio?.options ?? [] { tracks.insert(try XCTUnwrap(track)) }
            }
            for track in tracks { XCTAssertNotNil(AudioPlayer.shared.resolve(track), track) }
        }
    }

    func testCorrectionIsBoundToOneOriginalRevision() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let data = temp.appendingPathComponent("data")
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        let original = Data("abc".utf8), replacement = Data("corrected".utf8), later = Data("abc2".utf8)
        try replacement.write(to: data.appendingPathComponent("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad.json"))
        XCTAssertEqual(DataLoader.correctedData(for: original, in: temp), replacement)
        XCTAssertEqual(DataLoader.correctedData(for: later, in: temp), later)
    }
}
