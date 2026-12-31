import XCTest

/// Shell / layout coverage.
/// iPhone runs exercise the compact NavigationStack + bottom tab bar;
/// iPad runs exercise the NavigationSplitView sidebar.
final class LayoutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp(extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append("-uitest")
        app.launchArguments.append(contentsOf: extraArgs)
        app.launch()
        return app
    }

    @MainActor
    private func attach(name: String) {
        let att = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    /// Every tab must be reachable from the bottom bar on compact width.
    @MainActor
    func testBottomTabBarReachesEveryTab() throws {
        try skipIfIPad()
        let app = launchApp()

        XCTAssertTrue(app.buttons["tab-learn"].waitForExistence(timeout: 15),
                      "bottom tab bar did not render")
        let tabs = [("learn", "学习"), ("quests", "任务"), ("league", "排行榜"),
                    ("review", "错题本"), ("shop", "商店"), ("profile", "个人主页")]
        var lastEdge = CGFloat.zero
        for (id, name) in tabs {
            let button = app.buttons["tab-\(id)"]
            XCTAssertTrue(button.isHittable)
            XCTAssertEqual(button.label, name)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.minX, lastEdge - 1)
            lastEdge = button.frame.maxX
        }
        attach(name: "shell-launch")
        app.buttons["tab-quests"].tap()
        XCTAssertTrue(app.staticTexts["每日任务"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["tab-quests"].isSelected)
        attach(name: "tasks")


        // Wave E1: 排行 tab（-uitest 零进度 → 未解锁引导页）。
        app.buttons["tab-league"].tap()
        XCTAssertTrue(app.staticTexts["排行榜还没解锁"].waitForExistence(timeout: 4),
                      "league tab did not open the locked guide")

        XCTAssertTrue(app.navigationBars["排行榜"].exists)
        attach(name: "leaderboard")
        app.buttons["tab-review"].tap()
        XCTAssertTrue(app.navigationBars["错题本"].waitForExistence(timeout: 4),
                      "review tab did not open 错题本")

        app.buttons["tab-shop"].tap()
        XCTAssertTrue(app.navigationBars["商店"].waitForExistence(timeout: 4),
                      "shop tab did not open 商店")

        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.navigationBars["个人主页"].waitForExistence(timeout: 4),
                      "profile tab did not open 个人主页")

        // Back to the path.
        app.buttons["tab-learn"].tap()
        XCTAssertTrue(app.buttons["lesson-row-g1up-u1-kp1"].waitForExistence(timeout: 6),
                      "learn tab did not return to the path")
    }

    /// The visual guide button has no text. Check both its spoken name and destination.
    @MainActor
    func testMapGuideOpensFromIconAndReturnsToCurrentLesson() throws {
        try skipIfIPad()
        let app = launchApp(extraArgs: ["-uitest-book", "g1up", "-cstf.muted", "YES"])
        let guide = app.buttons["unit-guide-u1"]
        XCTAssertTrue(guide.waitForExistence(timeout: 15))
        XCTAssertEqual(guide.label, "第 1 单元指南")
        XCTAssertGreaterThanOrEqual(guide.frame.width, 44)
        XCTAssertGreaterThanOrEqual(guide.frame.height, 44)
        guide.tap()
        XCTAssertTrue(app.navigationBars["第 1 单元指南"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["guide-next"].waitForExistence(timeout: 5))
        attach(name: "unit-guide")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab-learn"].isSelected)
    }

    /// Scroll until the element can actually be tapped — the profile is long
    /// enough that its lower rows start below the fold.
    @MainActor
    private func revealAndTap(_ app: XCUIApplication, _ element: XCUIElement, tries: Int = 6) {
        var attempts = 0
        while !element.isHittable && attempts < tries {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(element.isHittable, "could not reveal \(element) after \(tries) swipes")
        element.tap()
    }

    /// Profile is the entry point to both the achievement wall and settings.
    @MainActor
    func testProfileReachesAchievementsAndSettings() throws {
        try skipIfIPad()
        let app = launchApp()

        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 15))
        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.navigationBars["个人主页"].waitForExistence(timeout: 4))

        let achievements = app.buttons["profile-achievements"]
        XCTAssertTrue(achievements.waitForExistence(timeout: 4))
        revealAndTap(app, achievements)
        XCTAssertTrue(app.navigationBars["成就墙"].waitForExistence(timeout: 4),
                      "profile did not navigate to 成就墙")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(app.navigationBars["个人主页"].waitForExistence(timeout: 4))
        let settings = app.buttons["profile-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        revealAndTap(app, settings)
        // Wave F transitions can shift frames mid-tap; retry once if the push
        // didn't land.
        if !app.navigationBars["设置"].waitForExistence(timeout: 4), settings.isHittable {
            settings.tap()
        }
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4),
                      "profile did not navigate to 设置")
    }

    /// Profile surfaces the daily quests and the weekly report.
    @MainActor
    func testProfileShowsQuestsAndWeeklyReport() throws {
        try skipIfIPad()
        let app = launchApp()

        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 15))
        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.navigationBars["个人主页"].waitForExistence(timeout: 4))

        let tasks = app.buttons["profile-quests"]
        XCTAssertTrue(tasks.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["本周报告"].waitForExistence(timeout: 4),
                      "weekly report card missing from profile")

        // Wave D header: the join date ("加入于 yyyy年M月") must render.
        XCTAssertTrue(app.staticTexts["profile-joined-date"].waitForExistence(timeout: 4),
                      "joined-date line missing from profile header")

        attach(name: "profile-quests-report")
        revealAndTap(app, tasks)
        XCTAssertTrue(app.staticTexts["每日任务"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["tab-quests"].isSelected)
        // Fresh state has no progress, so nothing is claimable yet.
        XCTAssertEqual(app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "quest-claim-")
        ).count, 0, "no quest should be claimable at zero progress")
    }

    /// iPad sidebar exposes the same surfaces as the iPhone tab bar.
    @MainActor
    func testSidebarOnRegularWidth() throws {
        let app = launchApp()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        guard app.frame.width >= 850 else {
            XCTAssertTrue(app.buttons["tab-review"].waitForExistence(timeout: 8))
            app.buttons["tab-review"].tap()
            XCTAssertTrue(app.navigationBars["错题本"].waitForExistence(timeout: 4))
            return
        }

        for label in ["league", "review", "shop", "profile", "achievements"] {
            let cell = app.buttons["sidebar-\(label)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 4), "sidebar row \(label) not found on iPad")
        }

        app.buttons["sidebar-achievements"].tap()
        XCTAssertTrue(app.navigationBars["成就墙"].waitForExistence(timeout: 4))
        attach(name: "ipad-split-achievements")
    }

    /// The app owns its appearance (light by default), so dark mode is driven by
    /// our own preference key rather than the system style.
    @MainActor
    func testDarkAppearancePreferenceRenders() throws {
        try skipIfIPad()
        // Launch arguments beginning with "-" set NSUserDefaults for this launch.
        let app = launchApp(extraArgs: ["-cstf.appearance", "dark"])

        XCTAssertTrue(app.buttons["lesson-row-g1up-u1-kp1"].waitForExistence(timeout: 15),
                      "path home did not render under the dark appearance preference")
        attach(name: "dark-mode-home")
    }
}

final class AdaptiveLearningUITests: XCTestCase {
    @MainActor
    func testRotationKeepsAnswerAndReturnsToChosenTab() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad rotation") }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        let option = firstCountingAnswer(app)
        XCTAssertTrue(option.waitForExistence(timeout: 8))
        option.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        let check = app.buttons["检查答案"]
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        XCTAssertTrue(check.isEnabled && check.isHittable)
        XCTAssertFalse(app.buttons["sidebar-shop"].exists)
        check.tap()
        XCTAssertTrue(app.buttons["继续"].firstMatch.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "landscape-feedback"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(app.buttons["lesson-quit"].waitForExistence(timeout: 4))
        app.buttons["lesson-quit"].tap()
        XCTAssertTrue(app.buttons["sidebar-review"].waitForExistence(timeout: 6))
        app.buttons["sidebar-review"].tap()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["错题本"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons[app.frame.width < 850 ? "tab-review" : "sidebar-review"].isSelected)
    }
}
