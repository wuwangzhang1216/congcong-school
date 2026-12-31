import AVFoundation
import XCTest
@testable import ChinaTextbookStudy

@MainActor
enum BookFixture {
    static let output = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("dist/ondemand")

    static func wait(_ id: String, _ downloader: AssetDownloader) async throws {
        for _ in 0..<1200 {
            if !downloader.inFlight.contains(id) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw URLError(.timedOut)
    }

    static func install(_ id: String) async throws {
        let downloader = AssetDownloader.shared
        let manifest = try XCTUnwrap(downloader.loadCachedManifest())
        let book = try XCTUnwrap(manifest.books.first { $0.id == id })
        if downloader.isBookDownloaded(id) { return }
        // Only the disposable simulator selected by the local integration runner
        // may install fixtures. Tests never initiate downloads on a user's phone.
        try XCTSkipUnless(isFixtureSimulator, "Run the on-demand pack integration on a clean simulator.")
        let base = downloader.releaseBaseURL
        defer { downloader.releaseBaseURL = base }
        downloader.releaseBaseURL = URL(string: "http://127.0.0.1:19277/v1.9.7-ios-resources")!
        downloader.start(book)
        try await wait(id, downloader)
        XCTAssertNil(downloader.bookErrors[id])
        XCTAssertTrue(downloader.isBookDownloaded(id), id)
        XCTAssertTrue(AssetDownloader.allTracksInstalled(id, root: DataLoader.shared.sandboxDataRoot.deletingLastPathComponent(), expected: book.audioRefCount))
    }

    static var isFixtureSimulator: Bool {
        guard let id = ProcessInfo.processInfo.environment["SIMULATOR_UDID"],
              let selected = try? String(contentsOf: output.appendingPathComponent("simulator.id"), encoding: .utf8)
        else { return false }
        return selected.trimmingCharacters(in: .whitespacesAndNewlines) == id
    }
}

final class OnDemandTests: XCTestCase {
    @MainActor
    func testFirstDownloadFailureRetryAndRemoval() async throws {
        try XCTSkipUnless(BookFixture.isFixtureSimulator)
        let downloader = AssetDownloader.shared
        let manifest = try XCTUnwrap(downloader.loadCachedManifest())
        let book = try XCTUnwrap(manifest.books.first { $0.id == "g1up" })
        let others = Set(manifest.books.filter { downloader.hasBookData($0.id) }.map(\.id))
        XCTAssertFalse(others.contains(book.id))
        let base = downloader.releaseBaseURL
        defer { downloader.releaseBaseURL = base }
        downloader.releaseBaseURL = URL(string: "http://127.0.0.1:1/unavailable")!
        downloader.start(book)
        try await BookFixture.wait(book.id, downloader)
        XCTAssertNotNil(downloader.bookErrors[book.id])
        XCTAssertFalse(downloader.hasBookData(book.id))
        try await BookFixture.install(book.id)
        XCTAssertFalse(try DataLoader.shared.loadOutline(bookId: book.id).pathLessonMetas(bookId: book.id).isEmpty)
        downloader.remove(book.id)
        try await BookFixture.wait(book.id, downloader)
        XCTAssertNil(downloader.bookErrors[book.id])
        XCTAssertEqual(Set(manifest.books.filter { downloader.hasBookData($0.id) }.map(\.id)), others)
    }
}
