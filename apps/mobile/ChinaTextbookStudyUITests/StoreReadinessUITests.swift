import XCTest

final class StoreReadinessUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<8 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func settings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 15))
        app.buttons["tab-profile"].tap()
        app.buttons["profile-settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testAppUpdate() {
        let app = launch(["-mockUpdate", "-appUpdate.skipped", "none"])
        let skip = app.buttons["skip-app-update"]
        XCTAssertTrue(skip.waitForExistence(timeout: 15))
        skip.tap()
        XCTAssertFalse(skip.exists)
        settings(app)
        let check = app.buttons["check-app-update"]
        reveal(check, app: app)
        check.tap()
        let update = app.buttons["open-app-update"]
        reveal(update, app: app)
        update.tap()
        XCTAssertTrue(app.textFields["parental-answer"].waitForExistence(timeout: 4))
        app.buttons["parental-cancel"].tap()
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func solveGate(_ app: XCUIApplication) {
        let text = app.staticTexts["parental-challenge"].label
        let values = text.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
        XCTAssertEqual(values.count, 3)
        guard values.count == 3 else { return }
        let field = app.textFields["parental-answer"]
        field.tap()
        field.typeText(String(values[0] * values[1] + values[2]))
        app.buttons["parental-confirm"].tap()
    }

    @MainActor
    func testPrivacyIsReadableOfflineAndOnlineLinkRequiresParent() throws {
        try skipIfIPad()
        let app = launch()
        settings(app)
        let privacy = app.buttons["privacy-policy"]
        reveal(privacy, app: app)
        privacy.tap()
        XCTAssertTrue(app.staticTexts["适用范围与原则"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["privacy-close"].isHittable)
        capture("store-offline-privacy")
        let online = app.buttons["privacy-online"]
        reveal(online, app: app)
        online.tap()
        XCTAssertTrue(app.textFields["parental-answer"].waitForExistence(timeout: 4))
        app.buttons["parental-cancel"].tap()
        XCTAssertTrue(app.buttons["privacy-close"].isHittable)
        app.buttons["privacy-close"].tap()
        XCTAssertTrue(app.navigationBars["设置"].exists)
    }

    @MainActor
    func testBackupSharingNeedsCorrectParentalApprovalAndCanBeCancelled() throws {
        try skipIfIPad()
        let app = launch()
        settings(app)
        let export = app.buttons["backup-export"]
        reveal(export, app: app)
        export.tap()
        let field = app.textFields["parental-answer"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["parental-confirm"].isEnabled)
        field.tap()
        field.typeText("1")
        app.buttons["parental-confirm"].tap()
        XCTAssertTrue(app.staticTexts["parental-error"].waitForExistence(timeout: 3))
        capture("store-parental-share-gate")
        app.buttons["parental-cancel"].tap()
        XCTAssertTrue(app.navigationBars["设置"].exists)
        export.tap()
        solveGate(app)
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Close', '关闭'}")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6), app.debugDescription)
        capture("store-approved-share")
        close.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
        export.tap()
        XCTAssertTrue(
            app.textFields["parental-answer"].waitForExistence(timeout: 4),
            "Approval must not become a permanent sharing bypass")
        app.buttons["parental-cancel"].tap()
    }

    @MainActor
    func testReminderPermissionIsNotRequestedBeforeParentalApproval() throws {
        try skipIfIPad()
        let app = launch(["-uitest-onboarding"])
        XCTAssertTrue(app.buttons["onboarding-continue"].waitForExistence(timeout: 15))
        app.buttons["onboarding-continue"].tap()
        let book = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'onboarding-book-'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 4))
        book.tap()
        app.buttons["onboarding-continue"].tap()
        app.buttons["onboarding-continue"].tap()
        XCTAssertTrue(app.buttons["onboarding-notify-yes"].waitForExistence(timeout: 4))
        app.buttons["onboarding-notify-yes"].tap()
        XCTAssertTrue(app.textFields["parental-answer"].waitForExistence(timeout: 4))
        capture("store-reminder-parental-gate")
        app.buttons["parental-cancel"].tap()
        XCTAssertTrue(app.buttons["onboarding-notify-later"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
    @MainActor
    func testMicrophonePermissionWaitsForParentAndCancelKeepsReaderUsable() throws {
        let app = launch(["-uitest-book", "chinese-g1up"])
        guard app.buttons["home-continue"].waitForExistence(timeout: 12) else {
            throw XCTSkip("Requires the official Chinese Release fixture")
        }
        let reading = app.buttons["课文听读"]
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        reading.tap()
        let passage = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 5)); passage.tap()
        XCTAssertTrue(app.buttons["followup-start"].waitForExistence(timeout: 5))
        app.buttons["followup-start"].tap()
        XCTAssertTrue(app.textFields["parental-answer"].waitForExistence(timeout: 4))
        capture("store-microphone-parental-gate")
        app.buttons["parental-cancel"].tap()
        XCTAssertTrue(app.buttons["read-all"].isEnabled)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

}

/// Run explicitly on a dedicated simulator. The default test plan stays offline.
final class DownloadJourneyUITests: XCTestCase {
    @MainActor
    func testUpgradeInstalledBooksAndReopen() throws {
        let ids = ProcessInfo.processInfo.environment["CONGCONG_UPGRADE_BOOKS"]?
            .split(separator: ",").map(String.init) ?? []
        guard !ids.isEmpty else { throw XCTSkip("Set CONGCONG_UPGRADE_BOOKS to test resource upgrades") }
        continueAfterFailure = false
        for id in ids {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-uitest-book", id, "-cstf.autoNarrate", "NO"]
            app.launch()
            let start = app.buttons["home-continue"]
            let update = app.buttons["book-update"]
            XCTAssertTrue(start.waitForExistence(timeout: 25), id)
            if update.waitForExistence(timeout: 3) {
                let banner = app.descendants(matching: .any)["book-update-banner"]
                XCTAssertTrue(banner.exists, id)
                update.tap()
                XCTAssertTrue(banner.waitForNonExistence(timeout: 150), id)
            }
            app.terminate()
            app.launch()
            XCTAssertTrue(start.waitForExistence(timeout: 25), id)
            XCTAssertFalse(update.exists, id)
            app.terminate()
        }
    }

    @MainActor
    func testDownloadAndReopenChineseBook() throws {
        guard ProcessInfo.processInfo.environment["CONGCONG_DOWNLOAD_TEST"] == "1" else {
            throw XCTSkip("Set CONGCONG_DOWNLOAD_TEST=1 to download the first Chinese book")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "chinese-g1up", "-cstf.autoNarrate", "NO"]
        app.launch()
        let start = app.buttons["home-continue"]
        let download = app.buttons["book-download"]
        let update = app.buttons["book-update"]
        let updating = app.descendants(matching: .any)["book-update-banner"]
        // An already installed book can appear after seed migration, without
        // ever presenting a download button. Wait for either real state.
        let entry = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["home-continue", "book-download"])).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 25))
        if update.exists {
            // An offline lesson is usable even with a stale receipt. Opening
            // it alone would silently exercise yesterday's question bank.
            XCTAssertTrue(updating.exists)
            update.tap()
            XCTAssertTrue(updating.waitForNonExistence(timeout: 150))
            XCTAssertTrue(start.waitForExistence(timeout: 15))
        } else if !start.exists {
            XCTAssertTrue(download.exists)
            download.tap()
            XCTAssertTrue(start.waitForExistence(timeout: 150))
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(update.exists)
        app.buttons["课文听读"].tap()
        let passage = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 6))
        passage.tap()
        XCTAssertTrue(app.buttons["read-all"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["read-all"].isEnabled)
    }
}

final class ResourceCenterTests: XCTestCase {
    @MainActor
    func testManagerEntrySearchAndQueue() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES", "-uitest-book", "g1up-2026"]
        app.launch()
        let picker = app.buttons["home-book-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        picker.tap()
        let center = app.buttons["resource-center"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        center.tap()
        let first = app.staticTexts["内置"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "downloads"
        shot.lifetime = .keepAlways
        add(shot)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.exists)
        search.tap()
        search.typeText("8")
        XCTAssertTrue(app.buttons["查看全部课本"].waitForExistence(timeout: 4))
        app.buttons["查看全部课本"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["downloads-done"].waitForExistence(timeout: 4))
        app.buttons["downloads-done"].tap()
        XCTAssertTrue(center.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPauseAndResumeFromTasks() throws {
        guard ProcessInfo.processInfo.environment["CONGCONG_DOWNLOAD_TEST"] == "1" else { throw XCTSkip("Network test") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES", "-uitest-book", "g1up-2026"]
        app.launch()
        let picker = app.buttons["home-book-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 12))
        picker.tap()
        app.buttons["resource-center"].tap()
        let book = app.buttons["download-g1down-2026"]
        let pause = app.buttons["cancel-g1down-2026"]
        for _ in 0..<4 where !book.waitForExistence(timeout: 2) { app.swipeUp() }
        try XCTSkipUnless(book.exists, "Requires an uninstalled 2026 second semester")
        book.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.label, "暂停")
        pause.tap()
        XCTAssertTrue(app.buttons["discard-g1down-2026"].waitForExistence(timeout: 8))
        app.buttons["downloads-done"].tap()
        app.buttons["resource-center"].tap()
        let tasks = app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH '任务'")).firstMatch
        XCTAssertTrue(tasks.waitForExistence(timeout: 5))
        tasks.tap()
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        XCTAssertEqual(book.label, "续传")
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "paused-download"
        image.lifetime = .keepAlways
        add(image)
        book.tap()
        app.segmentedControls.buttons["全部"].firstMatch.tap()
        XCTAssertTrue(app.buttons["remove-g1down-2026"].waitForExistence(timeout: 100))
    }

    @MainActor
    func testDownloadWhileBrowsingAndReopen() throws {
        guard ProcessInfo.processInfo.environment["CONGCONG_DOWNLOAD_TEST"] == "1" else { throw XCTSkip("Network test") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES", "-uitest-book", "g1up-2026"]
        app.launch()
        let profile = app.buttons[app.frame.width >= 850 ? "sidebar-profile" : "tab-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let center = app.buttons["resource-center"]
        XCTAssertTrue(center.waitForExistence(timeout: 6))
        center.tap()
        let book = app.buttons["download-g1down"]
        let list = app.scrollViews.containing(.button, identifier: "download-g1down-2026").firstMatch
        for _ in 0..<4 where !book.waitForExistence(timeout: 1) {
            if list.exists { list.swipeUp() } else { app.swipeUp() }
        }
        try XCTSkipUnless(book.exists, "Requires an undownloaded second semester")
        book.tap()
        let second = app.buttons["download-g1down-2026"]
        second.tap()
        let cancel = app.buttons["cancel-g1down-2026"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        app.buttons["downloads-done"].tap()
        center.tap()
        XCTAssertTrue(app.buttons["remove-g1down"].waitForExistence(timeout: 100))
        XCTAssertFalse(book.exists)
    }
}
