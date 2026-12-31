import XCTest

/// Explicit opt-in. Downloads one real book, with progress and preferences
/// confined to the automation suite. Never toggle the phone's radios.
@MainActor
final class OnDemandDeviceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CSTF_DEVICE_DOWNLOAD_TEST"] == "1")
    }

    private func open(_ id: String, offline: Bool) {
        app.launchArguments = ["-uitest", "-uitest-book", id, "-cstf.muted", "YES",
                               "-cstf.appearance", offline ? "dark" : "light"]
            + (offline ? ["-uitest-offline"] : [])
        app.launch()
    }

    private func button(_ id: String, timeout: TimeInterval = 20) -> XCUIElement {
        let element = app.buttons[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: timeout), id)
        return element
    }

    private func capture(_ label: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testUpgradeAndDownload() {
        open("g1up-2026", offline: true)
        _ = button("home-continue")
        _ = button("book-update")
        capture("01-upgrade")
        app.terminate()
        open("g2up-2026", offline: false)
        let download = button("book-download")
        capture("02-before")
        download.tap()
        _ = button("cancel-g2up-2026")
        capture("03-downloading")
        _ = button("home-continue", timeout: 180)
        XCTAssertFalse(app.buttons["book-update"].exists)
        capture("04-ready")
        app.terminate()
    }

    func testVerifyOfflineLearning() {
        open("science-g2down", offline: true)
        button("book-download").tap()
        XCTAssertTrue(app.staticTexts["网络连接中断，联网后可以重试。"].waitForExistence(timeout: 12))
        capture("05-offline-control")
        app.terminate()
        open("g2up-2026", offline: true)
        let lesson = button("home-continue")
        XCTAssertFalse(app.buttons["book-update"].exists)
        capture("06-offline")
        lesson.tap()
        if app.buttons["intro-start"].waitForExistence(timeout: 5) { button("intro-start").tap() }
        let first = button("answer-option-A")
        capture("07-question")
        first.tap()
        button("检查答案").tap()
        let next = button("activity-continue")
        capture("08-feedback")
        next.tap()
        _ = button("检查答案")
        capture("09-next")
        app.terminate()
    }
}
