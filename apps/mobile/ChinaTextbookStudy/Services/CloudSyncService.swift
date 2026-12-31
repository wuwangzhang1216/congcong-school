import Foundation
import Combine
import CryptoKit

/// KVS exposes a local replica. A successful synchronize() is not an acknowledgement
/// from another device, so neither the state nor the UI claims that a transfer finished.
@MainActor
final class CloudSyncService: ObservableObject {
    static let shared = CloudSyncService()

    struct Conflict: Equatable {
        let localXP: Int
        let remoteXP: Int
        let localLessons: Int
        let remoteLessons: Int
        let localRevision: Data
        let remoteRevision: Data
    }

    enum Status: Equatable {
        case idle, noProgress, checkedEmpty, checkingCloud, restoreAvailable, queued(Date), same(Date?)
        case accountChanged, quota, unavailable, unreadable, failed, isolated
        case conflict(Conflict)
    }

    @Published private(set) var status: Status = .idle
    private weak var activeStore: ProgressStore?
    private var scheduled: Task<Void, Never>?
    private let defaults: UserDefaults
    private let client: Client
    private static let revisionKey = "cstf.cloudSync.knownRevision"
    private static let pausedKey = "cstf.cloudSync.accountChanged"
    private static let quotaKey = "cstf.cloudSync.quotaExceeded"

    struct Client {
        var synchronize: () -> Bool
        var read: () -> Any?
        var write: (Data) -> Void
    }

    init(defaults: UserDefaults = .standard, client: Client? = nil) {
        self.defaults = defaults === UserDefaults.standard ? StudyAutomation.preferences : defaults
        isolated = client == nil && StudyAutomation.active
        self.client = client ?? Client(
            synchronize: { NSUbiquitousKeyValueStore.default.synchronize() },
            read: { NSUbiquitousKeyValueStore.default.object(forKey: ProgressStore.cloudBackupKey) },
            write: { NSUbiquitousKeyValueStore.default.set($0, forKey: ProgressStore.cloudBackupKey) }
        )
    }

    var pausedForAccount: Bool { defaults.bool(forKey: Self.pausedKey) }

    // Explicitly injected in-memory replicas still exercise reconciliation.
    private let isolated: Bool

    /// The first foreground refresh enables this path, after local migrations and
    /// the existing restore check. Do not read ProgressStore.shared from its init.
    func schedule(_ store: ProgressStore) {
        guard activeStore === store, !isolated else { return }
        scheduled?.cancel()
        scheduled = Task { @MainActor [weak self, weak store] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let store, self?.activeStore === store else { return }
            self?.sync(store)
        }
    }

    func sync(_ store: ProgressStore, now: Date = .now, manual: Bool = false,
              replacing conflict: Conflict? = nil) {
        scheduled?.cancel()
        guard !isolated else {
            status = manual ? .isolated : .noProgress
            return
        }
        activeStore = store
        guard !defaults.bool(forKey: Self.pausedKey) else { status = .accountChanged; return }
        guard store.pendingCloudRestore == nil else { status = .restoreAvailable; return }
        if defaults.bool(forKey: Self.quotaKey), !manual { status = .quota; return }
        if manual { defaults.removeObject(forKey: Self.quotaKey) }
        let local = store.exportBackupEnvelope(now: now)
        let result = reconcile(local: local, now: now, replacing: conflict) {
            if case .empty = store.cloudRead(now: now) { return true }
            return false
        }
        if manual, result == .noProgress {
            switch store.cloudRead(now: now) {
            case .empty: status = .checkedEmpty
            case .unknown: status = .checkingCloud
            case .archive(let archive):
                status = ProgressStore.CloudSnapshot(archive).isEmpty ? .checkedEmpty : .restoreAvailable
            }
        } else {
            status = result
        }
    }

    /// Automatic writes can advance only a known revision. A different lesson
    /// set can have the very same XP and count. Never guess which copy to keep.
    func reconcile(local: Backup.Envelope, now: Date, replacing approval: Conflict? = nil,
                   confirmedEmpty: () -> Bool) -> Status {
        guard !isolated else { return .isolated }
        guard !defaults.bool(forKey: Self.pausedKey) else { return .accountChanged }
        guard client.synchronize() else { return .unavailable }
        let original = client.read()
        let localSnapshot = ProgressStore.CloudSnapshot(local)
        if let original {
            guard let data = original as? Data, case .success(let remote) = Backup.validate(data),
                  remote.version == Backup.version else { return .unreadable }
            let remoteSnapshot = ProgressStore.CloudSnapshot(remote)
            if localSnapshot.isEmpty { return remoteSnapshot.isEmpty ? .noProgress : .restoreAvailable }
            let revision = Self.digest(data)
            if remote.data == local.data {
                defaults.set(revision, forKey: Self.revisionKey)
                return .same(SRS.isoFormatter.date(from: remote.exportedAt))
            }
            let safe = defaults.data(forKey: Self.revisionKey) == revision &&
                ProgressStore.shouldMirrorBackup(local: localSnapshot, cloud: remoteSnapshot, restorePending: false) &&
                remote.data.completedLessons.keys.allSatisfy { local.data.completedLessons[$0] != nil } &&
                remote.data.completedReadings.keys.allSatisfy { local.data.completedReadings[$0] != nil }
            if !safe || approval != nil {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                guard let localData = try? encoder.encode(local.data) else { return .failed }
                let diff = Conflict(localXP: localSnapshot.xp, remoteXP: remoteSnapshot.xp,
                                    localLessons: localSnapshot.lessonCount, remoteLessons: remoteSnapshot.lessonCount,
                                    localRevision: Self.digest(localData), remoteRevision: revision)
                guard diff == approval else { return .conflict(diff) }
            }
        } else {
            guard approval == nil else { return .checkingCloud }
            guard !localSnapshot.isEmpty else { return .noProgress }
            guard confirmedEmpty() else { return .checkingCloud }
        }
        guard let bytes = try? JSONEncoder().encode(local) else { return .failed }
        guard bytes.count < ProgressStore.cloudBackupByteLimit else { return .quota }
        // Recheck both the data type and exact bytes immediately before staging.
        // KVS has no transactional compare-and-set across devices.
        let latest = client.read()
        guard (latest == nil && original == nil) ||
              (latest is Data && latest as? Data == original as? Data) else { return .checkingCloud }
        client.write(bytes)
        guard client.synchronize(), client.read() as? Data == bytes else { return .failed }
        defaults.set(Self.digest(bytes), forKey: Self.revisionKey)
        defaults.set(true, forKey: ProgressStore.cloudReadConfirmedKey)
        return .queued(now)
    }

    private static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    func externalChange(_ store: ProgressStore, reason: Int?) {
        guard !isolated else { return }
        scheduled?.cancel()
        switch reason {
        case NSUbiquitousKeyValueStoreAccountChange:
            pauseForAccountChange()
            store.pendingCloudRestore = nil
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            defaults.set(true, forKey: Self.quotaKey)
            status = .quota
        case NSUbiquitousKeyValueStoreServerChange, NSUbiquitousKeyValueStoreInitialSyncChange:
            guard !defaults.bool(forKey: Self.pausedKey) else { return }
            store.handleCloudStoreChangedExternally()
            if activeStore === store { sync(store) }
        default: break
        }
    }

    func pauseForAccountChange() {
        guard !isolated else { return }
        defaults.set(true, forKey: Self.pausedKey)
        for key in [Self.revisionKey, Self.quotaKey, ProgressStore.cloudReadConfirmedKey,
                    ProgressStore.cloudFirstReadAtKey, ProgressStore.cloudRestoreHandledKey,
                    ProgressStore.cloudArchiveDisownedKey] {
            defaults.removeObject(forKey: key)
        }
        status = .accountChanged
    }

    func resumeAfterAccountChange(_ store: ProgressStore) {
        guard !isolated, defaults.bool(forKey: Self.pausedKey) else { return }
        defaults.removeObject(forKey: Self.pausedKey)
        store.checkCloudRestoreOffer()
        sync(store, manual: true)
    }
}
