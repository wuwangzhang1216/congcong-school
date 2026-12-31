import Foundation
import Combine
import StoreKit

struct AppRelease: Codable {
    static let id = 6826962612
    static let storeURL = URL(string: "https://apps.apple.com/app/id\(id)")!
    let trackId: Int
    let bundleId: String
    let version: String
    let minimumOsVersion: String

    enum Status: Equatable {
        case current, available(String), requiresSystem(String), failed
    }

    // Normalize missing components so 1.0 and 1.0.0 are identical.
    private static func parts(_ value: String) -> [Int]? {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var result = [0, 0, 0]
        for (i, field) in fields.enumerated() {
            guard field.allSatisfy({ ("0"..."9").contains($0) }), let n = Int(field) else { return nil }
            result[i] = n
        }
        return result
    }

    func status(installed: String, bundle: String, system: OperatingSystemVersion) -> Status {
        guard trackId == Self.id, bundleId == bundle,
              let local = Self.parts(installed), let remote = Self.parts(version),
              let minimum = Self.parts(minimumOsVersion) else { return .failed }
        guard local.lexicographicallyPrecedes(remote) else { return .current }
        let os = [system.majorVersion, system.minorVersion, system.patchVersion]
        return os.lexicographicallyPrecedes(minimum) ? .requiresSystem(minimumOsVersion) : .available(version)
    }

    static func country(_ code: String?) -> String {
        // StoreKit returns ISO alpha-3, Lookup expects alpha-2.
        guard let code, let region = Locale(identifier: "en_" + code).region?.identifier,
              region.count == 2, region.allSatisfy({ $0.isASCII && $0.isLetter }) else { return "cn" }
        return region.lowercased()
    }

    static func lookup() async throws -> AppRelease {
        struct Response: Decodable { let results: [AppRelease] }
        let region = country(await Storefront.current?.countryCode)
        let url = URL(string: "https://itunes.apple.com/lookup?id=\(id)&country=\(region)")!
        #if DEBUG
        try StudyAutomation.checkNetwork()
        #endif
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try JSONDecoder().decode(Response.self, from: data).results.first
        else { throw URLError(.badServerResponse) }
        return release
    }
}

@MainActor
final class AppUpdateStore: ObservableObject {
    static let shared = AppUpdateStore()
    @Published private(set) var status: AppRelease.Status?
    @Published private(set) var checking = false
    @Published private(set) var lastChecked: Date?
    @Published private var skipped: String?
    private let isolated: Bool
    private let defaults: UserDefaults
    private let lookup: () async throws -> AppRelease
    private var retryAfter = Date.distantPast
    private struct Cache: Codable {
        let date: Date
        let release: AppRelease
    }

    init(defaults: UserDefaults = .standard, lookup: @escaping () async throws -> AppRelease = AppRelease.lookup) {
        let temporary = defaults === UserDefaults.standard && StudyAutomation.active
        self.isolated = temporary
        self.defaults = temporary ? StudyAutomation.preferences : defaults
        self.lookup = lookup
        skipped = self.defaults.string(forKey: "appUpdate.skipped")
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-mockUpdate") { skipped = nil }
        #endif
    }

    var bannerVersion: String? {
        guard case .available(let version) = status, version != skipped else { return nil }
        return version
    }

    func skip(_ version: String) {
        skipped = version
        defaults.set(version, forKey: "appUpdate.skipped")
    }

    private func evaluate(_ release: AppRelease) -> AppRelease.Status {
        release.status(installed: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                       bundle: Bundle.main.bundleIdentifier ?? "", system: ProcessInfo.processInfo.operatingSystemVersion)
    }

    func check(manual: Bool = false) async {
        guard !checking else { return }
        if isolated {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-mockUpdate") { status = .available("9.9") }
            #endif
            return
        }
        if !manual {
            guard Date() >= retryAfter else { return }
            if let data = defaults.data(forKey: "appUpdate.cache"),
               let cache = try? JSONDecoder().decode(Cache.self, from: data),
               (0..<86400).contains(-cache.date.timeIntervalSinceNow) {
                let result = evaluate(cache.release)
                if result != .failed {
                    lastChecked = cache.date
                    status = result
                    return
                }
            }
        }
        checking = true
        defer { checking = false }
        if let release = try? await lookup(), !Task.isCancelled, evaluate(release) != .failed {
            let now = Date()
            retryAfter = .distantPast
            lastChecked = now
            status = evaluate(release)
            defaults.set(try? JSONEncoder().encode(Cache(date: now, release: release)), forKey: "appUpdate.cache")
        } else if !Task.isCancelled {
            retryAfter = Date().addingTimeInterval(3600)
            if manual { status = .failed }
        }
    }
}
