import XCTest
@testable import ChinaTextbookStudy

final class AppUpdateTests: XCTestCase {
    func testStorefront() {
        XCTAssertEqual(AppRelease.country("CAN"), "ca")
        XCTAssertEqual(AppRelease.country("CHN"), "cn")
        XCTAssertEqual(AppRelease.country(nil), "cn")
    }

    func testVersions() {
        func status(_ v: String, _ os: String = "17.0", _ bundle: String = "app") -> AppRelease.Status {
            AppRelease(trackId: AppRelease.id, bundleId: bundle, version: v, minimumOsVersion: os)
                .status(installed: "1.9", bundle: "app", system: .init(majorVersion: 17, minorVersion: 1, patchVersion: 0))
        }
        XCTAssertEqual(status("1.10"), .available("1.10"))
        XCTAssertEqual(status("1.9.0"), .current)
        XCTAssertEqual(status("1.8.9"), .current)
        XCTAssertEqual(status("1.9.1", "17.1.1"), .requiresSystem("17.1.1"))
        XCTAssertEqual(status("1..1"), .failed)
        XCTAssertEqual(status("2", "17", "other"), .failed)
    }

    @MainActor
    func testCacheAndSkip() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var calls = 0
        let store = AppUpdateStore(defaults: defaults) {
            calls += 1
            return AppRelease(trackId: AppRelease.id, bundleId: Bundle.main.bundleIdentifier!,
                              version: "99.\(calls)", minimumOsVersion: "17")
        }
        await store.check()
        XCTAssertEqual(store.bannerVersion, "99.1")
        store.skip("99.1")
        await store.check()
        XCTAssertNil(store.bannerVersion)
        XCTAssertEqual(store.status, .available("99.1"))
        XCTAssertEqual(calls, 1)
        await store.check(manual: true)
        XCTAssertEqual(store.bannerVersion, "99.2")
        let offline = AppUpdateStore(defaults: defaults) { throw URLError(.notConnectedToInternet) }
        await offline.check()
        XCTAssertEqual(offline.bannerVersion, "99.2")
        await offline.check(manual: true)
        XCTAssertEqual(offline.status, .failed)
    }
}
