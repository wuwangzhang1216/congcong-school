import Foundation
import CryptoKit
import SQLite3

/// Prompt filenames match on_demand.py. Direct audio references already
/// identify the revised clip in the installed book, including its language.
enum SchoolNarration {
    #if os(iOS)
    static func file(forText text: String, language: String? = nil) -> URL? {
        let key = text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !key.isEmpty else { return nil }
        let inferred = key.range(of: "[一-鿿]", options: .regularExpression) != nil ||
            key.range(of: "[A-Za-z]", options: .regularExpression) == nil ? "zh" : "en"
        let lang = language ?? inferred
        guard lang == "zh" || lang == "en" else { return nil }
        let digest = SHA256.hash(data: Data((lang + "|" + key).utf8)).map { String(format: "%02x", $0) }.joined()
        let path = "prompts/\(digest).m4a"
        let local = DataLoader.shared.sandboxAudioRoot.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Starter/audio/\(path)"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
    #endif

    // Legacy catalog reader for the offline packaging tool and migration tests.
    #if !os(iOS) || DEBUG
    final class Catalog: @unchecked Sendable {
        private let root: URL?
        private let cache: URL?
        private let corrections: Catalog?
        private let lock = NSLock()
        private var db: OpaquePointer?

        init(root: URL?, cache: URL?, corrections: URL? = nil) {
            self.root = root
            self.cache = cache
            self.corrections = corrections.map { Catalog(root: $0, cache: cache) }
            guard let root else { return }
            let path = root.appendingPathComponent("catalog.sqlite").path
            if sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
                sqlite3_close(db)
                db = nil
            }
        }

        deinit { sqlite3_close(db) }

        private func query<T>(_ sql: String, _ key: String, read: (OpaquePointer) -> T?) -> T? {
            guard let db else { return nil }
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return nil }
            defer { sqlite3_finalize(st) }
            return key.withCString { keyPtr in
                guard sqlite3_bind_text(st, 1, keyPtr, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
                      sqlite3_step(st) == SQLITE_ROW else { return nil }
                return read(st)
            }
        }

        static func digest(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }

        private static func validID(_ id: String) -> Bool {
            id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }

        private static func relative(_ raw: String) -> String? {
            var value = raw.prefix { $0 != "?" }
            if value.hasPrefix("/") { value = value.dropFirst() }
            if value.hasPrefix("audio/") { value = value.dropFirst(6) }
            guard !value.contains(".."), !value.hasPrefix("/") else { return nil }
            if value.hasSuffix(".opus") { return String(value.dropLast(5)) + ".m4a" }
            if value.hasSuffix(".mp3") { return String(value.dropLast(4)) + ".m4a" }
            return value.hasSuffix(".m4a") ? String(value) : nil
        }

        private func clipID(_ path: String) -> String? {
            guard let name = Self.relative(path) else { return nil }
            if name.hasPrefix("edge17/") {
                let id = String(name.dropFirst(7).dropLast(4))
                return Self.validID(id) ? id : nil
            }
            return query("SELECT clip FROM retired WHERE path=?1", name) { st in
                sqlite3_column_text(st, 0).map { String(cString: $0) }
            }
        }

        func manages(_ path: String) -> Bool { clipID(path) != nil }

        /// nil means a conventional download. The offline verifier must never
        /// count a missing or corrupt replacement as an installed track.
        func verifiedReplacement(_ path: String) -> Bool? {
            guard let id = clipID(path) else { return nil }
            guard let entry = entry(id) else { return false }
            return (try? read(entry)) != nil
        }

        func contains(path: String) -> Bool {
            guard let id = clipID(path), let entry = entry(id) else { return false }
            let url = entry.root.appendingPathComponent("voice-\(entry.part).csta")
            guard let length = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  length >= entry.count else { return false }
            return entry.start <= Int64(length - entry.count)
        }

        func file(forPath raw: String) -> URL? {
            clipID(raw).flatMap(clip)
        }

        // Only remove a byte-identical obsolete copy when ALL references
        // agree on one replacement, and that replacement has been verified.
        func retireSupersededAudio(in root: URL, tracks: Set<String>) {
            let fm = FileManager.default
            for name in tracks {
                guard !Task.isCancelled else { break }
                guard Self.relative(name) == name, name.split(separator: "/").count == 2,
                      let record: (String, String) = query("SELECT clip,sha FROM retired WHERE path=?1", name, read: { st in
                          guard let a = sqlite3_column_text(st, 0), let b = sqlite3_column_text(st, 1) else { return nil }
                          return (String(cString: a), String(cString: b))
                      }) else { continue }
                let file = root.appendingPathComponent("audio").appendingPathComponent(name)
                guard let attrs = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      attrs.isRegularFile == true, attrs.isSymbolicLink == false,
                      let old = try? Data(contentsOf: file), Self.digest(old) == record.1,
                      let entry = entry(record.0), (try? read(entry)) != nil else { continue }
                try? fm.removeItem(at: file)
            }
        }

        func removeObsoleteClips() {
            guard let cache, let db, sqlite3_errcode(db) == SQLITE_OK,
                  let files = try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) else { return }
            lock.lock()
            defer { lock.unlock() }
            for file in files where file.pathExtension == "m4a" {
                let id = file.deletingPathExtension().lastPathComponent
                guard Self.validID(id) else { continue }
                let obsolete: Bool? = query("SELECT NOT EXISTS(SELECT 1 FROM clips WHERE id=?1)", id) { sqlite3_column_int($0,0) != 0 }
                if obsolete == true && corrections?.entry(id) == nil {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }

        func file(forText text: String, language: String?) -> URL? {
            promptID(text, language: language).flatMap(clip)
        }

        func promptID(_ text: String, language: String?) -> String? {
            if let updated = corrections?.promptID(text, language: language) { return updated }
            let key = text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !key.isEmpty else { return nil }
            let inferred = key.range(of: "[一-鿿]", options: .regularExpression) != nil ||
                key.range(of: "[A-Za-z]", options: .regularExpression) == nil ? "zh" : "en"
            let lang = language ?? inferred
            guard lang == "zh" || lang == "en" else { return nil }
            let id: String? = query("SELECT clip FROM prompts WHERE label=?1", lang + "|" + key) { st in
                sqlite3_column_text(st, 0).map { String(cString: $0) }
            }
            return id
        }

        private struct Entry {
            let root: URL
            let part: Int
            let start: Int64
            let count: Int
            let hash: String
        }

        private func entry(_ id: String) -> Entry? {
            if let updated = corrections?.entry(id) { return updated }
            guard let root else { return nil }
            let entry: Entry? = query("SELECT part,start,size,sha FROM clips WHERE id=?1", id) { st in
                guard let hash = sqlite3_column_text(st, 3) else { return nil }
                return Entry(root: root, part: Int(sqlite3_column_int(st, 0)), start: sqlite3_column_int64(st, 1),
                             count: Int(sqlite3_column_int64(st, 2)), hash: String(cString: hash))
            }
            guard let entry, entry.part >= 0, entry.start >= 0, (1...8_388_608).contains(entry.count) else { return nil }
            return entry
        }

        private func read(_ entry: Entry) throws -> Data {
            let file = entry.root.appendingPathComponent("voice-\(entry.part).csta")
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(entry.start))
            guard let bytes = try handle.read(upToCount: entry.count),
                  bytes.count == entry.count, Self.digest(bytes) == entry.hash else { throw CocoaError(.fileReadCorruptFile) }
            return bytes
        }

        /// Only the clips actually played are materialised. Nothing from the
        /// corpus gets extracted on startup or written into the progress backup.
        private func clip(_ id: String) -> URL? {
            guard let cache, Self.validID(id) else { return nil }
            lock.lock()
            defer { lock.unlock() }
            let url = cache.appendingPathComponent(id + ".m4a")
            let fm = FileManager.default
            guard let entry = entry(id) else { return nil }
            if let existing = try? Data(contentsOf: url), existing.count == entry.count, Self.digest(existing) == entry.hash {
                return url
            }
            do {
                let bytes = try read(entry)
                try fm.createDirectory(at: cache, withIntermediateDirectories: true)
                try bytes.write(to: url, options: .atomic)
                return url
            } catch { return nil }
        }

        private struct Change: Decodable {
            let path: [String]
            let original: String
            let clip: String
            let oldExplanation: String?
            let explanation: String?
        }
        /// Group common prefixes so each paragraph/array is copied at most once.
        private static func update(_ value: Any, depth: Int, changes: [Change]) -> Any? {
            guard let first = changes.first else { return nil }
            if depth == first.path.count {
                guard changes.count == 1, value as? String == first.original else { return nil }
                return "/audio/edge17/\(first.clip).m4a"
            }
            guard changes.allSatisfy({ depth < $0.path.count }) else { return nil }
            let groups = Dictionary(grouping: changes) { $0.path[depth] }
            if var dict = value as? [String: Any] {
                // A vetted text edit must accompany its exact explanation recording.
                // Never modify the question, answer or grading data.
                for edit in groups["audio"] ?? [] where edit.path.count == depth + 2 {
                    guard edit.oldExplanation != nil || edit.explanation != nil else { continue }
                    guard edit.path.last == "explanation", let old = edit.oldExplanation,
                          let new = edit.explanation, !new.isEmpty,
                          dict["explanation"] as? String == old else { return nil }
                    dict["explanation"] = new
                }
                for (field, group) in groups {
                    guard let child = dict[field], let updated = update(child, depth: depth + 1, changes: group) else { return nil }
                    dict[field] = updated
                }
                return dict
            }
            if var array = value as? [Any] {
                for (field, group) in groups {
                    guard let i = Int(field), array.indices.contains(i),
                          let updated = update(array[i], depth: depth + 1, changes: group) else { return nil }
                    array[i] = updated
                }
                return array
            }
            return nil
        }

        private func revision(_ digest: String) -> Data? {
            query("SELECT changes FROM revisions WHERE id=?1", digest) { st in
                guard let bytes = sqlite3_column_blob(st, 0) else { return nil }
                return Data(bytes: bytes, count: Int(sqlite3_column_bytes(st, 0)))
            }
        }

        func applyingCorrections(to data: Data) -> Data {
            guard db != nil else { return data }
            let digest = Self.digest(data)
            // Each corrected document includes all earlier voice changes for this exact digest.
            let patch = corrections?.revision(digest) ?? revision(digest)
            guard let patch, let changes = try? JSONDecoder().decode([Change].self, from: patch),
                  changes.allSatisfy({ $0.path.contains("audio") && Self.validID($0.clip) }),
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let edited = Self.update(json, depth: 0, changes: changes) else { return data }
            return (try? JSONSerialization.data(withJSONObject: edited)) ?? data
        }
    }
    #endif
}
