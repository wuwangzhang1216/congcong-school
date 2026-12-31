import Foundation
import CryptoKit

enum DataLoaderError: Error, LocalizedError {
    case seedIndexMissing
    case bookNotDownloaded(String)
    case lessonNotFound(String)

    var errorDescription: String? {
        switch self {
        case .seedIndexMissing:
            return "Bundle 内未找到 seed-index.json"
        case .bookNotDownloaded(let id):
            return "教材 \(id) 尚未下载"
        case .lessonNotFound(let id):
            return "课程 \(id) 不存在"
        }
    }
}

/// Reads the user-facing data layout that mirrors apps/web/public/data/.
///
/// Layout under sandbox `Application Support/cstf/data/`:
///
///     index.json
///     books/<bookId>/outline.json
///     books/<bookId>/passages.json   (optional)
///     books/<bookId>/stories.json    (optional)
///     books/<bookId>/lessons/<lessonId>.json
///
/// The same shape is used for the bundled seed (read-only) so that the
/// first launch can still display a bookshelf without network access.
final class DataLoader {
    static let shared = DataLoader()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        return d
    }()

    // MARK: - Sandbox roots

    /// `Application Support/cstf/data/`
    var sandboxDataRoot: URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory,
                                in: .userDomainMask,
                                appropriateFor: nil,
                                create: true)) ?? fm.temporaryDirectory
        return base.appendingPathComponent("cstf/data", isDirectory: true)
    }

    /// `Application Support/cstf/audio/`
    var sandboxAudioRoot: URL {
        sandboxDataRoot.deletingLastPathComponent().appendingPathComponent("audio", isDirectory: true)
    }

    var correctionsRoot: URL {
        sandboxDataRoot.deletingLastPathComponent().appendingPathComponent("edition-corrections", isDirectory: true)
    }

    static func correctedData(for original: Data, in root: URL) -> Data {
        let key = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()
        let url = root.appendingPathComponent("data/\(key).json")
        guard FileManager.default.fileExists(atPath: url.path) else { return original }
        return (try? Data(contentsOf: url)) ?? original
    }

    // MARK: - Index

    /// Load the canonical SiteIndex, falling back to the bundled seed on first launch.
    func loadSiteIndex() throws -> SiteIndex {
        let sandboxIndex = sandboxDataRoot.appendingPathComponent("index.json")
        guard let installed = try? decode(SiteIndex.self, from: sandboxIndex) else { return try loadSeedIndex() }
        guard var latest = try? loadSeedIndex(),
              (latest.generatedAt ?? "") >= (installed.generatedAt ?? "") else { return installed }
        let ids = Set(latest.books.map(\.id))
        latest.books += installed.books.filter { !ids.contains($0.id) }
        return latest
    }

    /// Read the bundled seed index (offline bookshelf placeholder).
    func loadSeedIndex() throws -> SiteIndex {
        guard let url = Bundle.main.url(forResource: "seed-index", withExtension: "json") else {
            throw DataLoaderError.seedIndexMissing
        }
        return try decode(SiteIndex.self, from: url)
    }

    // MARK: - Book-scoped loads

    func loadOutline(bookId: String) throws -> Outline {
        let url = bookDir(bookId).appendingPathComponent("outline.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw DataLoaderError.bookNotDownloaded(bookId)
        }
        return try decode(Outline.self, from: url)
    }

    func loadLesson(bookId: String, lessonId: String) throws -> Lesson {
        #if DEBUG
        // Textbook revisions may mix question types. This UI test needs
        // four consecutive choices and no authored hint on its first miss.
        if lessonId == "uitest-rhythm", ProcessInfo.processInfo.arguments.contains("-uitest") {
            let options = ["三角形", "正方形", "五边形", "六边形"]
            let items = [
                ("有三条边的图形是哪一个？", "A", "三角形有三条边。"),
                ("哪种图形有四个直角？", "B", "正方形的四个角都是直角。"),
                ("哪种图形有四条一样长的边？", "B", "正方形的四条边一样长。"),
                ("哪种图形可以和方形地砖完全重合？", "B", "方形地砖的面是正方形。")
            ]
            let questions = items.enumerated().map { index, item in
                Question(id: 8000 + index, type: .choice, score: 1, difficulty: 1,
                         knowledgePoint: "认识图形", question: item.0, options: options,
                         answer: item.1, explanation: item.2, audio: nil)
            }
            return Lesson(id: lessonId, title: "认识图形", bookId: bookId, unitNumber: 3,
                          unitTitle: "图形", kpIndex: 1, kpTotal: 1, questions: questions)
        }
        #endif
        let url = bookDir(bookId)
            .appendingPathComponent("lessons", isDirectory: true)
            .appendingPathComponent("\(lessonId).json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw DataLoaderError.lessonNotFound(lessonId)
        }
        return try decode(Lesson.self, from: url)
    }

    /// 某节课的文件是否存在于本地（Wave E1：outline 声明了 examLessonId
    /// 但旧资产包没有对应文件时，路径上的挑战节点隐藏）。
    func lessonExists(bookId: String, lessonId: String) -> Bool {
        let url = bookDir(bookId)
            .appendingPathComponent("lessons", isDirectory: true)
            .appendingPathComponent("\(lessonId).json")
        return FileManager.default.fileExists(atPath: url.path)
    }

    func loadPassages(bookId: String) throws -> BookPassages? {
        let url = bookDir(bookId).appendingPathComponent("passages.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decode(BookPassages.self, from: url)
    }

    func loadStories(bookId: String) throws -> BookStories? {
        let url = bookDir(bookId).appendingPathComponent("stories.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decode(BookStories.self, from: url)
    }

    // MARK: - Helpers

    private func bookDir(_ bookId: String) -> URL {
        sandboxDataRoot
            .appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookId, isDirectory: true)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let data = try Data(contentsOf: url)
        if type == Lesson.self || type == BookStories.self || type == BookPassages.self {
            let corrected = Self.correctedData(for: data, in: correctionsRoot)
            let voiced = SchoolNarration.applyingCorrections(to: corrected)
            if voiced != data, let value = try? decoder.decode(T.self, from: voiced) { return value }
            if voiced != corrected, let value = try? decoder.decode(T.self, from: corrected) { return value }
        }
        return try decoder.decode(T.self, from: data)
    }
}
