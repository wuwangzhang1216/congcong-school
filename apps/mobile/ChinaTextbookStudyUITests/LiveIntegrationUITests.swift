import XCTest

@MainActor
final class LiveIntegrationUITests: XCTestCase {
    private let app = XCUIApplication()
    private func reveal(_ el: XCUIElement) {
        for _ in 0..<6 {
            if el.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(el.isHittable)
    }
    private func shot(_ mode: String, _ title: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "live16-\(mode)-\(title)"
        image.lifetime = .keepAlways
        add(image)
    }
    private func openGuide(_ mode: String, studied: Bool) -> XCUIElement {
        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 30))
        app.buttons["tab-profile"].tap()
        app.buttons["profile-settings"].tap()
        let widget = app.buttons["settings-panda-widget"]
        XCTAssertTrue(widget.waitForExistence(timeout: 10))
        reveal(widget)
        if !studied { shot(mode, "02-settings") }
        widget.tap()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        picker.buttons["大头照"].tap()
        let status = studied ? "今天已学习" : "今天还没学习"
        let badge = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "连胜", status)
        ).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "大头照应显示\(status)")
        shot(mode, studied ? "10-widget-studied" : "03-widget")
        return picker
    }
    private func inspect(_ mode: String) throws {
        continueAfterFailure = false
        let common = ["-uitest", "-cstf.appearance", mode, "-cstf.muted", "YES",
                      "-cstf.autoNarrate", "NO", "-uitest-book", "g3up-beishida-2026"]
        app.launchArguments = common + ["-mockUpdate", "-appUpdate.skipped", "none"]
        app.launch()
        let skip = app.buttons["skip-app-update"]
        XCTAssertTrue(skip.waitForExistence(timeout: 90))
        shot(mode, "01-update-sample")
        skip.tap()
        let picker = openGuide(mode, studied: false)
        for (index, label) in ["小号", "中号", "大号"].enumerated() {
            picker.buttons[label].tap()
            shot(mode, "0\(index + 4)-widget")
        }
        app.navigationBars.buttons["完成"].tap()
        let toggle = app.switches["notify-app-update"].firstMatch
        reveal(toggle)
        toggle.tap()
        let cancel = app.buttons["parental-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        shot(mode,"07-gate")
        cancel.tap()
        let cloud = app.buttons["cloud-sync"].firstMatch
        reveal(cloud)
        cloud.tap()
        shot(mode,"08-cloud")
        let check = app.buttons["check-app-update"]
        reveal(check)
        check.tap()
        shot(mode,"09-store-sample")

        app.launchArguments = common + ["-uitest-earned"]
        app.launch()
        _ = openGuide(mode, studied: true)
    }
    func testLight() throws { try inspect("light") }
    func testDark() throws { try inspect("dark") }
}

#if !targetEnvironment(simulator)
/// Opt in on the runner only. Ordinary test runs must never change device preferences.
@MainActor
final class RealDeviceAudioPreferenceTests: XCTestCase {
    func testEnableEffectsIfOff() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CSTF_ENABLE_DEVICE_EFFECTS"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-restore-effects"]
        app.launchEnvironment["CSTF_ENABLE_DEVICE_EFFECTS"] = "1"
        app.launch()
        let profile = app.buttons["tab-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 60))
        profile.tap()
        let settings = app.buttons["profile-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let toggle = app.switches["音效"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        for _ in 0..<4 {
            if toggle.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.label, "音效")
        switch toggle.value as? String {
        case "1":
            print("Effects already enabled. No change.")
        case "0":
            toggle.tap()
            let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
            wait(for: [enabled], timeout: 4)
            print("Enabled effects.")
        default:
            XCTFail("Cannot confirm the sound effects setting. No change.")
        }
    }
}
#endif
