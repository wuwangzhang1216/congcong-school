import XCTest

/// Follow the first revised maths lesson, including one deliberate error.
/// All navigation goes through the same buttons a new student sees.
final class FirstRunJourneyUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testSaveResumeRetryFinishAndReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-session", UUID().uuidString, "-uitest-onboarding", "-cstf.muted", "YES"]
        app.launch()
        runJourney(app)
    }

    @MainActor
    func testDarkJourneyResumesAndStartsNextLessonFromReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-session", UUID().uuidString, "-uitest-onboarding", "-cstf.muted", "YES", "-cstf.appearance", "dark"]
        app.launch()
        runJourney(app, directToNext: true)
    }

    @MainActor
    func testUndownloadedBookOffersOfflineWorkshop() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-uitest-session", UUID().uuidString, "-uitest-book", "science-g2down",
                                   "-cstf.muted", "YES", "-cstf.appearance", theme]
            app.launch()
            XCTAssertTrue(app.buttons["book-download"].waitForExistence(timeout: 15))
            let workshop = app.buttons["offline-workshop"]
            XCTAssertTrue(workshop.isHittable)
            capture("download-" + theme)
            workshop.tap()
            XCTAssertTrue(app.buttons["关闭动手数学"].waitForExistence(timeout: 5))
            capture("workshop-" + theme)
            app.terminate()
        }
    }

    /// Opt in on a disposable simulator only. This uses the real CDN and
    /// deliberately relaunches without removing the installed book.
    @MainActor
    func testLiveBookDownloadAndRelaunch() throws {
        let marker = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("dist/ondemand/live-simulator.id")
        let device = ProcessInfo.processInfo.environment["SIMULATOR_UDID"]
        let selected = try? String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        try XCTSkipUnless(device != nil && selected == device)
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "chinese-g3up-2026", "-cstf.muted", "YES", "-cstf.appearance", "light"]
        app.launch()
        let button = app.buttons["book-download"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        capture("before-download")
        button.tap()
        XCTAssertTrue(app.buttons["cancel-chinese-g3up-2026"].waitForExistence(timeout: 10) || !button.exists)
        capture("downloading")
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 180))
        capture("installed")
        XCTAssertFalse(button.exists)
        XCTAssertFalse(app.buttons["book-update"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home-book-picker"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 12))
        capture("reopened")
        XCTAssertFalse(button.exists)
        XCTAssertFalse(app.buttons["book-update"].exists)
    }

    @MainActor
    private func runJourney(_ app: XCUIApplication, directToNext: Bool = false) {
        let next = app.buttons["onboarding-continue"]
        let start = app.buttons["intro-start"]
        let home = app.buttons["home-continue"]
        let check = app.buttons["检查答案"]
        let advance = app.buttons["activity-continue"]
        let close = app.buttons["关闭"].firstMatch
        let save = app.buttons["lesson-quit"]

        func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(button.exists || button.waitForExistence(timeout: 8), file: file, line: line)
            button.tap()
        }

        func answer(_ id: String) {
            tap(app.buttons[id])
            tap(check)
            XCTAssertTrue(advance.waitForExistence(timeout: 6))
            XCTAssertEqual(advance.label, "继续")
        }

        XCTAssertTrue(next.waitForExistence(timeout: 30))
        capture("welcome")
        next.tap()
        let book = app.buttons["onboarding-book-g1up-2026"]
        XCTAssertTrue(book.waitForExistence(timeout: 45))
        capture("book-selection")
        tap(book)
        tap(next)
        let goal = app.buttons["onboarding-goal-50"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertTrue(goal.label.contains("答对"))
        capture("goal")
        tap(next)
        let later = app.buttons["onboarding-notify-later"]
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        XCTAssertTrue(later.label.contains("开始学习"))
        capture("reminder")
        later.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["起始活动 · 数学游戏"].exists)
        XCTAssertFalse(home.exists)
        capture("lesson-preview")
        start.tap()

        let illustrated = app.buttons["campus-desk-0"].waitForExistence(timeout: 3)
        func pair(_ labels: [String]) {
            XCTAssertFalse(advance.exists)
            for label in labels { tap(app.buttons[label]) }
            XCTAssertTrue(advance.waitForExistence(timeout: 5))
            XCTAssertFalse(check.exists, "A complete classroom match must be checked automatically")
            XCTAssertEqual(advance.label, "继续")
        }

        if illustrated {
            capture("desk-initial")
            let first = app.buttons["campus-desk-0"]
            XCTAssertTrue(first.isHittable)
            tap(first)
            tap(app.buttons["campus-desk-1"])
            XCTAssertEqual(first.value as? String, "数到第 1 张")
            tap(app.buttons["campus-desk-2"])
            capture("desk-counted")
            XCTAssertTrue(app.buttons["answer-option-B"].isHittable)
            answer("answer-option-B")
            let gradedAnswer = app.buttons["answer-option-B"]
            XCTAssertLessThanOrEqual(gradedAnswer.frame.maxY + 70, advance.frame.minY,
                                     "Leave space for the feedback above Continue")
            capture("desk-feedback")
            tap(advance)
            XCTAssertTrue(app.buttons["answer-option-C"].waitForExistence(timeout: 5))
            capture("flags")
            answer("answer-option-C")
        } else {
            XCTAssertEqual(app.buttons["answer-option-A"].label, "第2层")
            answer("answer-option-A")
            tap(advance)
            pair(["前面有0个班", "第1个", "前面有1个班", "第2个", "前面有2个班", "第3个", "前面有3个班", "第4个"])
        }
        tap(advance)

        // An authored hint gives an immediate retry without a second penalty.
        tap(app.buttons["tf-对"])
        tap(check)
        let retry = app.buttons["guided-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["lesson-heart-hint"].label, "这次用掉 1 颗心，还剩 4 颗")
        capture("first-error")
        retry.tap()
        answer("tf-错")
        capture("corrected")
        tap(close)
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        capture("pause")
        tap(app.buttons["继续做题"])
        tap(advance)
        // Leaving before checking the next question must not skip it.
        tap(close)
        tap(save)
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        XCTAssertTrue(home.label.contains("继续学习"))
        capture("paused-home")
        home.tap()
        XCTAssertTrue(app.buttons["answer-option-A"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["lesson-resume"].exists)
        capture("resume")
        answer("answer-option-A")
        // Termination on the feedback panel must not replay an awarded turn.
        app.terminate()
        // Keep the same isolated learner. A new launch without the test
        // session would incorrectly inspect a real learner's latest lesson.
        app.launchArguments.removeAll { $0 == "-uitest-onboarding" }
        app.launchArguments.append("-uitest-resume")
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        XCTAssertTrue(home.label.contains("继续学习"))
        home.tap()
        let hearts = app.descendants(matching: .any)["lesson-hearts"].firstMatch
        XCTAssertTrue(hearts.waitForExistence(timeout: 5))
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        let names = illustrated ? ["左边第1人","左边第2人","左边第3人"] : ["小青左边第1个人","小青左边第2个人","小青左边第3个人"]
        XCTAssertTrue(app.buttons[names[0]].waitForExistence(timeout: 8))
        capture("math-pairs")
        // An incorrect link can still be repaired before the one automatic verdict.
        tap(app.buttons[names[0]])
        tap(app.buttons["小林"])
        XCTAssertTrue(app.staticTexts["已配对"].waitForExistence(timeout: 3))
        XCTAssertFalse(advance.exists)
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        tap(app.buttons[names[0]])
        tap(app.buttons["小月"])
        capture("matched-first")
        pair([names[1], "小林", names[2], "小兰", "开始数的人", "小青"])
        XCTAssertTrue(app.staticTexts["调整 1 次后配齐"].exists)
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        tap(advance)
        answer(illustrated ? "tf-对" : "tf-错")
        // Closing the final feedback opens the same single result.
        tap(close)
        let action = app.buttons["result-continue"]
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertEqual(action.label, "开始下一课")
        XCTAssertTrue(action.isHittable)
        XCTAssertEqual(app.staticTexts["result-score"].label, "首次答对 5 题，订正 1 题")
        let xp = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "获得 (50|100) 点经验")).firstMatch
        XCTAssertTrue(xp.exists)
        let review = app.buttons["result-review-mistakes"]
        XCTAssertTrue(review.isHittable)
        capture("result")
        review.tap()
        tap(app.buttons["tf-错"])
        tap(check)
        XCTAssertTrue(advance.waitForExistence(timeout: 5))
        XCTAssertEqual(advance.label, "完成复习")
        tap(advance)
        let due = app.staticTexts["review-next-practice"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.label, "这题明天再练。")
        XCTAssertFalse(app.staticTexts["review-mastered"].exists)
        capture("tomorrow")
        if directToNext {
            let nextLesson = app.buttons["review-result-continue"]
            XCTAssertTrue(nextLesson.isHittable)
            nextLesson.tap()
            XCTAssertTrue(start.waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["找找身边的形状"].exists)
            capture("direct-next")
            return
        }
        tap(app.buttons["review-result-done"])
        tap(app.buttons[app.frame.width < 850 ? "tab-learn" : "sidebar-home"])
        XCTAssertTrue(home.waitForExistence(timeout: 6))
        XCTAssertTrue(home.label.contains("开始学习"))
        capture("next-lesson")
        home.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["起始活动 · 数学游戏"].exists)
        XCTAssertTrue(app.staticTexts["找找身边的形状"].exists)
    }
}
