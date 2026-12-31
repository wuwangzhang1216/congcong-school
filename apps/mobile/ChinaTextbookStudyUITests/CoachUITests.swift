import XCTest

final class CoachUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(guided: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uitest", "-uitest-book", "g1up-2026",
            "-cstf.muted", "YES", "-cstf.autoNarrate", "NO",
        ]
        if guided { app.launchArguments += ["-uitest-route", "ux-guided"] }
        app.launch()
        if !guided {
            XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 12))
            capture("journey")
            app.buttons["home-continue"].tap()
        }
        skipLessonIntroIfPresent(app)
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    private func route(_ name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uitest", "-uitest-book", "g1up-2026", "-uitest-route", name,
            "-cstf.muted", "YES", "-cstf.autoNarrate", "NO",
        ]
        app.launch()
        return app
    }

    /// Both guided practice and the transfer exercise use item 30008.
    /// The earlier edition asks about a sphere, the revision about a cylinder.
    @MainActor
    private func secondShapeAnswer(_ app: XCUIApplication, correct: Bool) -> XCUIElement {
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 6))
        if app.buttons["tf-对"].exists {
            let answer = app.buttons[correct ? "tf-错" : "tf-对"]
            XCTAssertTrue(answer.exists)
            return answer
        }
        let circle = app.buttons["answer-option-A"]
        let square = app.buttons["answer-option-B"]
        XCTAssertTrue(circle.waitForExistence(timeout: 6))
        XCTAssertEqual(circle.label, "圆形")
        XCTAssertEqual(square.label, "正方形")
        return correct ? circle : square
    }

    @MainActor
    func testTransferPracticeKeepsScheduledReview() {
        let app = route("ux-variant")
        let alternate = app.buttons["alternate-practice"]
        XCTAssertTrue(alternate.waitForExistence(timeout: 12))
        alternate.tap()
        let answer = secondShapeAnswer(app, correct: true)
        capture("variant")
        answer.tap()
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.buttons["activity-continue"].waitForExistence(timeout: 6))
        XCTAssertEqual(answer.value as? String, "正确答案")
        app.buttons["activity-continue"].tap()
        let review = app.buttons["review-start"]
        XCTAssertTrue(review.waitForExistence(timeout: 6))
        capture("review")
        // A correct transfer must leave the original cuboid question due.
        review.tap()
        let original = app.buttons["answer-option-A"]
        XCTAssertTrue(original.waitForExistence(timeout: 6))
        XCTAssertEqual(original.label, "每个面都是平平的")
    }

    @MainActor
    func testParentReportUsesFirstAttemptOnly() {
        let app = route("ux-report")
        let report = app.buttons["skill-report"]
        XCTAssertTrue(report.waitForExistence(timeout: 12))
        for _ in 0..<6 where !report.isHittable { app.swipeUp() }
        report.tap()
        XCTAssertTrue(app.staticTexts["首答正确 5 / 6 题"].waitForExistence(timeout: 8))
        capture("report")
        app.buttons["完成"].firstMatch.tap()
    }

    @MainActor
    func testGuidedSecondAttemptAndDifferentMistake() {
        let app = launch(guided: true)
        let hearts = app.descendants(matching: .any)["lesson-hearts"]
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 6), id)
            button.tap()
        }
        tap("show-hint")
        tap("next-hint")
        capture("authored-hint")
        XCTAssertTrue(app.staticTexts["hint-body"].label.contains("长方体"))
        tap("dismiss-hint")
        tap("answer-option-B")
        tap("检查答案")
        XCTAssertTrue(app.buttons["guided-retry"].waitForExistence(timeout: 5))
        capture("guided-correction")
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        XCTAssertFalse(app.buttons["activity-continue"].exists)
        XCTAssertFalse(app.buttons["answer-option-A"].exists)
        XCTAssertEqual(app.staticTexts["previous-answer"].label, "只有一个平平的圆形面")
        tap("guided-retry")
        tap("answer-option-C")
        tap("检查答案")
        XCTAssertTrue(app.buttons["activity-continue"].waitForExistence(timeout: 5))
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        tap("activity-continue")
        secondShapeAnswer(app, correct: false).tap()
        tap("检查答案")
        XCTAssertEqual(hearts.label, "剩余 3 颗红心")
    }

    @MainActor
    func testRevealExplanationOnRequest() {
        let app = launch(guided: true)
        let choice = app.buttons["answer-option-B"]
        XCTAssertTrue(choice.waitForExistence(timeout: 6))
        choice.tap()
        app.buttons["检查答案"].tap()
        let reveal = app.buttons["reveal-solution"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 4))
        reveal.tap()
        XCTAssertTrue(app.buttons["activity-continue"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["answer-option-A"].value as? String, "正确答案")
    }

    @MainActor
    func testToolsAndOneShotPlayback() async throws {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = launch()
        let play = app.buttons["tts-play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        XCTAssertEqual(play.label, "只听这一题")
        play.tap()
        if play.label == "停止朗读" { play.tap() }
        XCTAssertEqual(play.label, "只听这一题")
        let checkTop = app.buttons["检查答案"].frame.minY
        if app.buttons["campus-desk-0"].exists {
            for i in 0..<3 {
                XCTAssertTrue(app.buttons["campus-desk-\(i)"].isHittable)
            }
            for (key, number) in [("A", "2"), ("B", "3"), ("C", "4")] {
                let choice = app.buttons["answer-option-\(key)"]
                XCTAssertEqual(choice.label, number)
                XCTAssertTrue(choice.isHittable)
                XCTAssertLessThanOrEqual(choice.frame.maxY, checkTop)
            }
        } else {
            let bottom = app.buttons.matching(NSPredicate(format: "label == %@", "第1层")).firstMatch
            XCTAssertTrue(bottom.isHittable)
            XCTAssertLessThanOrEqual(bottom.frame.maxY, checkTop)
        }
        capture("question")
        let desk = app.buttons["study-desk"]
        XCTAssertTrue(desk.exists)
        desk.tap()
        for page in [0, 1, 2, 3, 4] {
            let button = app.buttons["desk-\(page)"]
            XCTAssertTrue(button.waitForExistence(timeout: 6))
            if !button.isHittable { app.buttons["desk-2"].swipeLeft() }
            button.tap()
            XCTAssertTrue(button.isSelected)
            if page == 4 {
                try await Task.sleep(for: .milliseconds(850))
                capture("cuboid")
                app.buttons["圆柱"].firstMatch.tap()
                try await Task.sleep(for: .milliseconds(450))
            }
            capture("tool-\(page)")
        }
        if tablet {
            XCTAssertTrue(app.buttons["检查答案"].isHittable)
            desk.tap()
        } else {
            app.buttons["完成"].firstMatch.tap()
        }
        XCTAssertTrue(app.buttons["show-hint"].waitForExistence(timeout: 5))
    }
}
