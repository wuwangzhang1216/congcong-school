import XCTest
@testable import ChinaTextbookStudy

@MainActor
final class CloudSyncTests: XCTestCase {
    private final class Replica {
        var object: Any?
        var writes = 0
        var syncOK = true
        var keepWrites = true
        var onNextRead: (() -> Void)?
    }

    private let now = Date(timeIntervalSince1970: 1_781_111_111)

    private func fixture() throws -> (CloudSyncService, Replica) {
        let name = "CloudSyncTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let kv = Replica()
        let client = CloudSyncService.Client(
            synchronize: { kv.syncOK },
            read: {
                let result = kv.object
                kv.onNextRead?()
                kv.onNextRead = nil
                return result
            },
            write: { value in
                kv.writes += 1
                if kv.keepWrites { kv.object = value }
            }
        )
        return (CloudSyncService(defaults: defaults, client: client), kv)
    }

    private func archive(_ xp: Int, lesson: String? = nil) -> Backup.Envelope {
        var data = Backup.DataPayload()
        data.xp = xp
        if let lesson {
            data.completedLessons[lesson] = .init(stars: 2, accuracy: 0.8, completedAt: "2026-01-05")
        }
        return Backup.Envelope(schema: Backup.schema, version: Backup.version,
                               exportedAt: SRS.isoFormatter.string(from: now), platform: "ios", data: data)
    }

    func testUnknownAndEmptyProgressCannotUpload() throws {
        let (service, kv) = try fixture()
        XCTAssertEqual(service.reconcile(local: archive(12), now: now) { false }, .checkingCloud)
        XCTAssertEqual(service.reconcile(local: archive(0), now: now) { true }, .noProgress)
        kv.object = try Backup.encode(archive(350))
        XCTAssertEqual(service.reconcile(local: archive(0), now: now) { true }, .restoreAvailable)
        XCTAssertEqual(kv.writes, 0)
    }

    func testUnchangedReplicaIsNotWrittenAgain() throws {
        let (service, kv) = try fixture()
        XCTAssertEqual(service.reconcile(local: archive(12), now: now) { true }, .queued(now))
        var later = archive(12)
        later.exportedAt = "2026-12-30T12:34:00Z"
        XCTAssertEqual(service.reconcile(local: later, now: now) { true }, .same(now))
        XCTAssertEqual(kv.writes, 1)
        XCTAssertEqual(service.reconcile(local: archive(15), now: now) { true }, .queued(now))
        XCTAssertEqual(kv.writes, 2)
    }

    func testConflictingLessonSetsRequireFreshApproval() throws {
        let (service, kv) = try fixture()
        let local = archive(12, lesson: "a")
        kv.object = try Backup.encode(archive(12, lesson: "b"))
        guard case .conflict(let first) = service.reconcile(local: local, now: now, confirmedEmpty: { true })
        else { return XCTFail("Different lessons cannot be inferred from XP and count") }
        kv.object = try Backup.encode(archive(12, lesson: "c"))
        guard case .conflict(let second) = service.reconcile(local: local, now: now, replacing: first, confirmedEmpty: { true })
        else { return XCTFail("A changed remote archive requires fresh confirmation") }
        XCTAssertNotEqual(first, second)
        guard case .conflict = service.reconcile(local: archive(18), now: now, replacing: second, confirmedEmpty: { true })
        else { return XCTFail("A changed local archive requires fresh confirmation") }
        XCTAssertEqual(kv.writes, 0)
        XCTAssertEqual(service.reconcile(local: local, now: now, replacing: second) { true }, .queued(now))
        XCTAssertEqual(kv.writes, 1)
    }

    func testReadBackFailureCanRetryWithoutDataLoss() throws {
        let (service, kv) = try fixture()
        kv.syncOK = false
        XCTAssertEqual(service.reconcile(local: archive(12), now: now) { true }, .unavailable)
        XCTAssertEqual(kv.writes, 0)
        kv.syncOK = true
        kv.keepWrites = false
        XCTAssertEqual(service.reconcile(local: archive(12), now: now) { true }, .failed)
        kv.keepWrites = true
        XCTAssertEqual(service.reconcile(local: archive(12), now: now) { true }, .queued(now))
    }

    func testAccountSwitchInvalidatesSynchronization() throws {
        let (service, kv) = try fixture()
        XCTAssertEqual(service.reconcile(local: archive(10), now: now) { true }, .queued(now))
        service.pauseForAccountChange()
        XCTAssertTrue(service.pausedForAccount)
        XCTAssertEqual(service.reconcile(local: archive(15), now: now) { true }, .accountChanged)
        XCTAssertEqual(kv.writes, 1)
    }

    func testUnreadableAndOversizedArchivesAreProtected() throws {
        let (service, kv) = try fixture()
        kv.object = Data("corrupt".utf8)
        XCTAssertEqual(service.reconcile(local: archive(10), now: now) { true }, .unreadable)
        var newer = archive(10)
        newer.version += 1
        kv.object = try Backup.encode(newer)
        XCTAssertEqual(service.reconcile(local: archive(15), now: now) { true }, .unreadable)
        kv.object = nil
        var large = archive(100)
        large.data.joinedDate = String(repeating: "A", count: ProgressStore.cloudBackupByteLimit)
        XCTAssertEqual(service.reconcile(local: large, now: now) { true }, .quota)
        XCTAssertEqual(kv.writes, 0)
    }

    func testUpdateBetweenReadAndWriteAborts() throws {
        let (service, kv) = try fixture()
        let remote = try Backup.encode(archive(10))
        kv.onNextRead = { kv.object = remote }
        XCTAssertEqual(service.reconcile(local: archive(15), now: now) { true }, .checkingCloud)
        XCTAssertEqual(kv.writes, 0)
    }
}
