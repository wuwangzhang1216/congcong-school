import XCTest

/// Exercise user-visible decisions and their outcomes, including the new
/// direct lesson entry and onboarding's grade/book consistency rule.
final class LearningExperienceUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testHomeContinueStartsTheCurrentLesson() throws {
        try skipIfIPad()
        let app = launch()
        let start = app.buttons["home-continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertTrue(start.isHittable)
        capture("upgrade-home")
        start.tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 8))
        capture("upgrade-question")
        firstCountingAnswer(app).tap()
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.buttons["继续"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["继续"].firstMatch.isHittable)
        capture("upgrade-feedback")
    }

    @MainActor
    func testChangingGradeRequiresChoosingAMatchingBook() throws {
        let app = launch(["-uitest-onboarding"])
        let next = app.buttons["onboarding-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        capture("upgrade-onboarding-welcome")
        next.tap()
        XCTAssertFalse(next.isEnabled)
        let books = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'onboarding-book-'"))
        XCTAssertTrue(books.firstMatch.waitForExistence(timeout: 4))
        books.firstMatch.tap()
        XCTAssertTrue(next.isEnabled)
        app.buttons["2 年级"].tap()
        XCTAssertFalse(next.isEnabled, "A book from grade one must not remain selected after changing grade")
        books.firstMatch.tap()
        XCTAssertTrue(next.isEnabled)
        capture("upgrade-onboarding-books")
        next.tap()
        XCTAssertTrue(app.buttons["onboarding-goal-50"].waitForExistence(timeout: 4))
        capture("upgrade-onboarding-goal")
        next.tap()
        XCTAssertTrue(app.buttons["onboarding-notify-later"].waitForExistence(timeout: 4))
        capture("upgrade-onboarding-reminder")
    }

    @MainActor
    func testEmptyReviewOffersAWayBackToLearning() throws {
        try skipIfIPad()
        let app = launch()
        XCTAssertTrue(app.buttons["tab-review"].waitForExistence(timeout: 15))
        app.buttons["tab-review"].tap()
        let resume = app.buttons["review-continue-learning"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        capture("upgrade-review")
        resume.tap()
        XCTAssertTrue(app.buttons["lesson-row-g1up-u1-kp1"].waitForExistence(timeout: 6))
    }

    @MainActor
    func testShopPreviewAndProfileRemainReachable() throws {
        try skipIfIPad()
        let app = launch()
        XCTAssertTrue(app.buttons["tab-shop"].waitForExistence(timeout: 15))
        app.buttons["tab-shop"].tap()
        capture("upgrade-shop")
        app.buttons["tab-profile"].tap()
        let settings = app.buttons["profile-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        capture("upgrade-profile")
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testLargeTypeKeepsLessonActionsReachable() throws {
        try skipIfIPad()
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"])
        let start = app.buttons["home-continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        if !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.isHittable)
        capture("upgrade-large-type-home")
        start.tap()
        skipLessonIntroIfPresent(app)
        let check = app.buttons["检查答案"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        let yes = firstCountingAnswer(app)
        if !yes.isHittable { app.swipeUp() }
        XCTAssertTrue(yes.isHittable)
        yes.tap()
        XCTAssertTrue(check.isHittable)
        check.tap()
        let next = app.buttons["继续"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        XCTAssertTrue(next.isHittable)
        let panel = app.scrollViews.containing(.button, identifier: "question-report-flag").firstMatch
        XCTAssertTrue(panel.exists)
        XCTAssertLessThanOrEqual(yes.frame.maxY, panel.frame.minY)
        capture("upgrade-large-type-feedback")
    }

    /// Optional integration checks use the actual v1.7.0 iOS Release bundles
    /// installed in the simulator. The portable seed-only suite skips them.
    @MainActor
    func testInstalledChineseReleaseReadingJourney() throws {
        try skipIfIPad()
        let app = launch(["-uitest-book", "chinese-g1up"])
        guard app.buttons["home-continue"].waitForExistence(timeout: 12) else {
            throw XCTSkip("Install the official chinese-g1up iOS Release bundles to run this integration check")
        }
        app.buttons["课文听读"].tap()
        let passages = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'"))
        XCTAssertTrue(passages.firstMatch.waitForExistence(timeout: 5))
        capture("upgrade-passage-library")
        passages.firstMatch.tap()
        XCTAssertTrue(app.buttons["read-all"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["read-all"].isEnabled, "The installed AAC audio must resolve")
        capture("upgrade-passage-reader")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["课外故事"].tap()
        let stories = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'story-'"))
        XCTAssertTrue(stories.firstMatch.waitForExistence(timeout: 5))
        capture("upgrade-story-library")
        stories.firstMatch.tap()
        XCTAssertTrue(app.buttons["story-quiz-start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["story-quiz-start"].isHittable)
        capture("upgrade-story-reader")
        app.buttons["story-quiz-start"].tap()
        XCTAssertTrue(app.staticTexts["阅读理解"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testInstalledRevisedMathReleaseOpensCurrentLesson() throws {
        try skipIfIPad()
        let app = launch(["-uitest-book", "g1up-2026"])
        let start = app.buttons["home-continue"]
        guard start.waitForExistence(timeout: 12) else {
            throw XCTSkip("Install the official g1up-2026 iOS Release bundles to run this integration check")
        }
        capture("upgrade-revised-math")
        start.tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 8))
        capture("upgrade-revised-math-question")
    }

    @MainActor
    func testWrongAnswerFlowsIntoScheduledReview() throws {
        try skipIfIPad()
        let app = launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        firstCountingAnswer(app, correct: false).tap()
        app.buttons["检查答案"].tap()
        // The first miss may offer coaching before showing the solution.
        let reveal = app.buttons["reveal-solution"]
        if reveal.waitForExistence(timeout: 2) {
            XCTAssertTrue(app.buttons["guided-retry"].exists)
            reveal.tap()
        }
        let acknowledge = app.buttons["activity-continue"]
        XCTAssertTrue(acknowledge.waitForExistence(timeout: 5))
        XCTAssertEqual(acknowledge.label, "知道了")
        XCTAssertTrue(acknowledge.isHittable)
        capture("upgrade-wrong-answer")
        app.buttons["关闭"].firstMatch.tap()
        app.buttons["lesson-quit"].tap()
        app.buttons["tab-review"].tap()
        XCTAssertTrue(app.buttons["review-start"].waitForExistence(timeout: 5))
        capture("upgrade-review-due")
        app.buttons["review-bucket-明天"].tap()
        XCTAssertTrue(app.staticTexts["明天 · 0 道题"].waitForExistence(timeout: 3))
        app.buttons["review-bucket-今天"].tap()
        XCTAssertTrue(app.staticTexts["今天 · 1 道题"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testCompletedLessonCanReturnToTheNextStepWithoutLosingProgress() throws {
        try skipIfIPad()
        let app = launch(["-cstf.muted", "YES"])
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 8))
        let pictureLesson = app.buttons["answer-option-C"].exists
        let answers = pictureLesson ? ["3", "5", "5", "8", "6", "10"] :
            ["对", "对", "5个", "5", "9", "1块", "8", "6人", "3", "4", "7", "4"]
        for answer in answers {
            XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 5))
            if pictureLesson {
                let option = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'answer-option-' AND label == %@", answer)).firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 5))
                if !option.isHittable { app.swipeUp() }
                option.tap()
            } else if answer == "对" {
                firstCountingAnswer(app).tap()
            } else if app.buttons["eliminate-A"].exists {
                let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'eliminate-'")).allElementsBoundByIndex
                XCTAssertEqual(options.filter { $0.label == answer }.count, 1)
                for option in options where option.label != answer { option.tap() }
            } else if app.buttons["检查答案"].label == "选满两个算式" {
                let sums = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ [+] [0-9]+")).allElementsBoundByIndex
                let matches = sums.filter { button in
                    button.label.components(separatedBy: " + ").compactMap(Int.init).reduce(0, +) == Int(answer)
                }
                XCTAssertEqual(matches.count, 2)
                matches.forEach { $0.tap() }
            } else if app.textFields.firstMatch.exists {
                app.textFields.firstMatch.tap()
                app.textFields.firstMatch.typeText(answer)
            } else {
                app.buttons[answer].firstMatch.tap()
            }
            XCTAssertTrue(app.buttons["检查答案"].isEnabled)
            app.buttons["检查答案"].tap()
            let next = app.buttons["继续"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            next.tap()
        }
        let back = app.buttons["result-back-to-path"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        capture("upgrade-lesson-result")
        back.tap()
        let completed = app.buttons["lesson-row-g1up-u1-kp1"]
        XCTAssertTrue(completed.waitForExistence(timeout: 6))
        XCTAssertTrue(completed.label.contains("已完成"))
        XCTAssertTrue(app.buttons["lesson-row-g1up-u1-kp2"].label.contains("当前"))
    }
}

extension LearningExperienceUITests {
    @MainActor
    func testOnboardingStartsBundledLessonWithoutPresentingHomeOverlays() throws {
        let app = launch(["-uitest-onboarding", "-cstf.muted", "YES"])
        let next = app.buttons["onboarding-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["sidebar-grade-2"].exists)
        XCTAssertFalse(app.buttons["tab-learn"].exists)
        next.tap()
        let book = app.buttons["onboarding-book-g1up-2026"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        next.tap()
        next.tap()
        app.buttons["onboarding-notify-later"].tap()
        XCTAssertTrue(app.buttons["intro-start"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["起始活动 · 数学游戏"].exists)
        XCTAssertFalse(app.buttons["home-continue"].exists)
        XCTAssertFalse(app.buttons["daily-reward-claim"].exists)
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 6))
    }
}

extension LearningExperienceUITests {
    @MainActor
    func testContinueOpensNextLessonWithoutReturningToHome() {
        let app = launch(["-uitest-route", "result", "-cstf.muted", "YES"])
        let action = app.buttons["result-continue"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertEqual(action.label, "开始下一课")
        XCTAssertTrue(action.isHittable)
        XCTAssertFalse(app.buttons["result-review-mistakes"].exists)
        action.tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home-continue"].exists)
    }

    @MainActor
    func testUnitAndBookEndOfferAnImmediateWayForward() {
        let unit = launch(["-uitest-book", "g1up-2026", "-uitest-route", "result-unit-end", "-cstf.muted", "YES"])
        let next = unit.buttons["result-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        XCTAssertEqual(next.label, "开始下一课")
        capture("end-of-unit")
        next.tap()
        XCTAssertTrue(unit.staticTexts["认识 1 到 5"].waitForExistence(timeout: 6))
        unit.terminate()

        let book = launch(["-uitest-book", "g1up-2026", "-uitest-route", "result-book-end", "-cstf.muted", "YES"])
        let done = book.buttons["result-continue"]
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        XCTAssertEqual(done.label, "回到路线")
        capture("end-of-book")
        done.tap()
        XCTAssertTrue(book.buttons["lesson-row-g1up-2026-u101-kp1"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(book.buttons["home-continue"].exists)
    }

    @MainActor
    func testSchoolFloorSelectionAndNarration() async throws {
        let app = launch(["-uitest-book", "g1up-2026", "-cstf.muted", "NO", "-cstf.autoNarrate", "NO"])
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 12))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        let speaker = app.buttons["tts-play"].firstMatch
        XCTAssertTrue(speaker.waitForExistence(timeout: 5))
        XCTAssertEqual(speaker.label, "朗读题目")
        speaker.tap()
        try await Task.sleep(for: .milliseconds(290))
        capture("audit-talking")
        XCTAssertEqual(speaker.value as? String, "正在朗读")
        let desks = app.buttons["answer-option-B"]
        XCTAssertEqual(desks.label, "3")
        desks.tap()
        XCTAssertTrue(desks.isSelected)
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.buttons["继续"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()

        // The textbook now opens with desks. Exercise the four-floor control
        // separately, with the same selection and grading checks.
        let building = launch(["-uitest-route", "math-floor", "-cstf.muted", "YES"])
        let floor = building.buttons["answer-option-A"]
        XCTAssertTrue(floor.waitForExistence(timeout: 10))
        XCTAssertEqual(floor.label, "第2层")
        floor.tap()
        XCTAssertTrue(floor.isSelected)
        capture("audit-floor")
        building.buttons["检查答案"].tap()
        XCTAssertTrue(building.staticTexts["答对了！"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMapFocusReturnsToLearningAfterReview() {
        let app = launch(["-uitest-route", "review-map", "-cstf.muted", "YES"])
        let focus = app.buttons["path-review"]
        XCTAssertTrue(focus.waitForExistence(timeout: 12))
        capture("audit-focus")
        focus.tap()
        firstCountingAnswer(app).tap()
        app.buttons["检查答案"].tap()
        app.buttons["activity-continue"].tap()
        app.buttons["review-result-done"].tap()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 5))
        XCTAssertFalse(focus.exists)
    }

    @MainActor
    func testNumberTrackDragAndStepGradeTogether() {
        let app = launch(["-uitest-route", "math-track", "-cstf.muted", "YES"])
        let track = app.descendants(matching: .any)["math-track"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        track.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.35))
            .press(forDuration: 0.12, thenDragTo: track.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.35)))
        XCTAssertEqual(app.textFields["answer-field"].value as? String, "10")
        app.buttons["加一"].tap()
        app.buttons["加一"].tap()
        XCTAssertEqual(app.textFields["answer-field"].value as? String, "12")
        // Revised u5-kp1 asks for the missing stickers from 9 to 16.
        // Preserve the positive-step assertion, then step back to 7.
        for _ in 0..<5 { app.buttons["减一"].tap() }
        XCTAssertEqual(app.textFields["answer-field"].value as? String, "7")
        capture("audit-track")
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testSplitBeadsAndBuildRoof() async throws {
        let app = launch(["-uitest-route", "math-split", "-cstf.muted", "YES"])
        let bead = app.buttons["移到左边"].firstMatch
        XCTAssertTrue(bead.waitForExistence(timeout: 12))
        bead.tap()
        XCTAssertEqual(app.textFields["answer-field"].value as? String, "4")
        try await Task.sleep(for: .milliseconds(480))
        capture("audit-split")
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 4))
        app.terminate()
        let house = launch(["-uitest-route", "math-house", "-cstf.muted", "YES"])
        let roof = house.buttons["answer-option-D"]
        XCTAssertTrue(roof.waitForExistence(timeout: 12))
        if roof.frame.maxY > house.buttons["检查答案"].frame.minY || !roof.isHittable { house.swipeUp() }
        roof.tap()
        XCTAssertTrue(house.buttons["检查答案"].isEnabled)
        try await Task.sleep(for: .milliseconds(480))
        capture("audit-house")
        house.buttons["检查答案"].tap()
        XCTAssertTrue(house.staticTexts["答对了！"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testCountAndUndoDoesNotSubmitAnAnswer() {
        let app = launch(["-uitest-route", "math-count", "-cstf.muted", "YES"])
        let first = app.buttons["counter-0"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        first.tap()
        app.buttons["counter-1"].tap()
        first.tap()
        XCTAssertTrue(app.staticTexts["数到了 1 个"].exists)
        XCTAssertFalse(app.buttons["检查答案"].isEnabled)
        capture("audit-count")
    }
}

extension LearningExperienceUITests {
    @MainActor
    func testDragBeadAndRoofOntoTargets() {
        let app = launch(["-uitest-route", "math-split", "-cstf.muted", "YES"])
        let bead = app.buttons["移到左边"].firstMatch
        XCTAssertTrue(bead.waitForExistence(timeout: 10))
        let tray = app.staticTexts["0"].firstMatch
        XCTAssertTrue(tray.exists)
        bead.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.85, thenDragTo: tray.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 1.4)))
        XCTAssertEqual(app.textFields["answer-field"].value as? String, "4")
        app.terminate()
        let house = launch(["-uitest-route", "math-house", "-cstf.muted", "YES"])
        let roof = house.buttons["answer-option-D"]
        XCTAssertTrue(roof.waitForExistence(timeout: 10))
        let prompt = house.staticTexts["把屋顶拼上去"]
        let target = prompt.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 1)).withOffset(.init(dx: 0, dy: 48))
        roof.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.85, thenDragTo: target)
        XCTAssertTrue(roof.isSelected)
        house.buttons["检查答案"].tap()
        XCTAssertTrue(house.staticTexts["答对了！"].waitForExistence(timeout: 4))
    }
}

extension LearningExperienceUITests {
    @MainActor
    func testAutomaticPromptExplanationAndNextPrompt() throws {
        let app = launch(["-uitest-book", "g1up-2026", "-cstf.muted", "NO", "-cstf.autoNarrate", "YES"])
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 12))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        let speaker = app.buttons["tts-play"].firstMatch
        XCTAssertTrue(speaker.wait(for: \.label, toEqual: "停止朗读", timeout: 5))
        XCTAssertEqual(speaker.value as? String, "正在朗读")
        app.buttons["answer-option-B"].tap()
        app.buttons["检查答案"].tap()
        let explanation = app.buttons["explanation-replay"]
        XCTAssertTrue(explanation.wait(for: \.label, toEqual: "停止朗读解析", timeout: 5))
        XCTAssertEqual(speaker.label, "朗读题目")
        app.buttons["activity-continue"].tap()
        XCTAssertTrue(speaker.wait(for: \.label, toEqual: "停止朗读", timeout: 5))
        XCTAssertFalse(explanation.exists)
        speaker.tap()
        XCTAssertTrue(speaker.wait(for: \.label, toEqual: "朗读题目", timeout: 3))
    }
}
