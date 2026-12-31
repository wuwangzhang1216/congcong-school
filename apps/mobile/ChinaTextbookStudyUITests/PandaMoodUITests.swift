import XCTest

final class PandaMoodUITests: XCTestCase {
    @MainActor
    func testGreetingAndIconSelection() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES"]
        app.launch()
        let panda = app.buttons["trail-panda"].firstMatch
        XCTAssertTrue(panda.waitForExistence(timeout: 60))
        panda.tap()
        XCTAssertTrue(app.descendants(matching: .any)["panda-greeting"].waitForExistence(timeout: 2))
        app.buttons["tab-profile"].tap()
        app.buttons["profile-settings"].tap()
        let setting = app.buttons["settings-panda-icon"]
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        setting.tap()
        let apply = app.buttons["apply-panda-icon"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled)
        for name in ["Happy", "Excited", "Proud", "Tired", "Longing", "Pout", "Sad", "Sleeping"] {
            XCTAssertTrue(app.buttons["panda-icon-" + name].exists)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "聪聪的八种表情"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let target = app.buttons["panda-icon-Tired"].isSelected ? "Happy" : "Tired"
        app.buttons["panda-icon-" + target].tap()
        XCTAssertTrue(apply.isEnabled)
        XCTAssertTrue(app.buttons["panda-icon-" + target].isSelected)
    }
}

#if targetEnvironment(simulator)
extension PandaMoodUITests {
    @MainActor
    func testAutomaticStudyIconAndRecovery() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let session = UUID().uuidString
        for earned in [true, false] {
            app.launchArguments = ["-uitest", "-uitest-session", session, "-uitest-auto-icon", "-cstf.muted", "YES",
                                   "-cstf.appearance", earned ? "light" : "dark"] + (earned ? ["-uitest-earned"] : [])
            app.launch()
            let alert = springboard.alerts.firstMatch
            let ownAlert = app.alerts.firstMatch
            let prompt = alert.waitForExistence(timeout: 12) ? alert : ownAlert
            XCTAssertTrue(prompt.waitForExistence(timeout: 5))
            let notice = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            notice.name = earned ? "icon-auto-earned" : "icon-auto-restored"
            notice.lifetime = .keepAlways
            add(notice)
            prompt.buttons.firstMatch.tap()
            app.buttons["tab-profile"].tap()
            app.buttons["profile-settings"].tap()
            app.buttons["settings-panda-icon"].tap()
            let automatic = app.buttons["auto-panda-icon"]
            XCTAssertTrue(automatic.waitForExistence(timeout: 5))
            XCTAssertTrue(automatic.isSelected)
            let apply = app.buttons["apply-panda-icon"]
            XCTAssertTrue(apply.waitForExistence(timeout: 5))
            XCTAssertFalse(apply.isEnabled, "The applied icon should match the current activity")
            let sheet = XCTAttachment(screenshot: app.screenshot())
            sheet.name = earned ? "icon-settings-earned" : "icon-settings-restored"
            sheet.lifetime = .keepAlways
            add(sheet)
        }
    }

    @MainActor
    func testChangeIconAndRestore() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 60))
        app.buttons["tab-profile"].tap()
        app.buttons["profile-settings"].tap()
        let setting = app.buttons["settings-panda-icon"]
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        setting.tap()
        let apply = app.buttons["apply-panda-icon"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'panda-icon-'")).allElementsBoundByIndex
        let auto = app.buttons["auto-panda-icon"]
        let wasAuto = auto.isSelected
        let original = wasAuto ? "auto-panda-icon" : try XCTUnwrap(options.first(where: { $0.isSelected })).identifier
        let target = original == "panda-icon-Tired" ? "panda-icon-Happy" : "panda-icon-Tired"
        for id in [target, original] {
            app.buttons[id].tap()
            XCTAssertTrue(apply.isEnabled)
            apply.tap()
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if system.alerts.firstMatch.waitForExistence(timeout: 3) {
                system.alerts.firstMatch.buttons.firstMatch.tap()
            } else if app.alerts.firstMatch.exists {
                app.alerts.firstMatch.buttons.firstMatch.tap()
            }
            if id == "auto-panda-icon" {
                XCTAssertTrue(auto.isSelected)
                XCTAssertTrue(apply.wait(for: \.isEnabled, toEqual: false, timeout: 5))
                continue
            }
            XCTAssertTrue(app.buttons[id].wait(for: \.label, toEqual: app.buttons[id].label.components(separatedBy: "，")[0] + "，使用中", timeout: 5))
            XCTAssertFalse(apply.isEnabled)
        }
    }
}
#endif
