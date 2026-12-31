import XCTest

/// Check both standard and Max full-screen phones. No swipes are allowed
/// between checking an answer and inspecting the graded choices.
final class FeedbackVisibilityUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026",
                               "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testFirstLessonShowsGradedChoicesAndExplainsFirstLossOnly() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        let check = app.buttons["检查答案"]
        let next = app.buttons["activity-continue"]
        let heartHint = app.staticTexts["lesson-heart-hint"]
        let hearts = app.descendants(matching: .any)["lesson-hearts"]
        let progress = app.descendants(matching: .any)["本课进度"]
        let details = app.scrollViews.containing(.button, identifier: "question-report-flag").firstMatch

        func grade(_ letter: String, correct: Bool) {
            XCTAssertTrue(check.waitForExistence(timeout: 6))
            app.buttons["answer-option-" + letter].tap()
            check.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertEqual(next.label, correct ? "继续" : "知道了")
            XCTAssertTrue(next.isHittable)
        }
        func assertVisible(_ letter: String, value: String) {
            let row = app.buttons["answer-option-" + letter]
            XCTAssertEqual(row.value as? String, value)
            // Graded answers are disabled. Compare frames, not hit testing.
            XCTAssertTrue(details.exists)
            XCTAssertGreaterThan(row.frame.height, 0)
            XCTAssertGreaterThanOrEqual(row.frame.minY, app.buttons["关闭"].firstMatch.frame.maxY)
            XCTAssertLessThanOrEqual(row.frame.maxY, details.frame.minY - 12)
        }

        XCTAssertTrue(progress.waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["已完成 0 / 6"].exists)
        XCTAssertEqual(progress.value as? String, "已完成 0 题，共 6 题")
        if app.buttons["campus-desk-0"].exists {
            app.buttons["answer-option-A"].tap()
            let checkFrame = check.frame
            check.tap()
            let retry = app.buttons["guided-retry"]
            XCTAssertTrue(retry.waitForExistence(timeout: 5))
            XCTAssertEqual(heartHint.label, "这次用掉 1 颗心，还剩 4 颗")
            XCTAssertEqual(app.staticTexts["previous-answer"].label, "2")
            let hint = app.staticTexts["guided-hint"]
            XCTAssertTrue(hint.waitForExistence(timeout: 3))
            XCTAssertFalse(hint.label.isEmpty)
            XCTAssertLessThanOrEqual(heartHint.frame.maxY, retry.frame.minY)
            XCTAssertTrue(app.buttons["reveal-solution"].isHittable)
            XCTAssertEqual(retry.frame.width, checkFrame.width, accuracy: 1)
            XCTAssertEqual(retry.frame.maxY, checkFrame.maxY, accuracy: 1)
            capture("feedback-first-miss")
            retry.tap()
            grade("C", correct: false)
            XCTAssertEqual(hearts.label, "剩余 4 颗红心")
            XCTAssertEqual(heartHint.label, "订正不扣心，放心再试")
            assertVisible("C", value: "答错了")
            assertVisible("B", value: "正确答案")
            // The red panel includes 12 pt of top padding before its details.
            // Keep another 16 pt clear above the colored surface.
            XCTAssertLessThanOrEqual(app.buttons["answer-option-C"].frame.maxY, details.frame.minY - 28)
            capture("feedback-retry")
            next.tap()
            grade("C", correct: true)
            assertVisible("C", value: "正确答案")
            XCTAssertFalse(heartHint.exists)
            capture("feedback-bottom-row")
            return
        }

        grade("B", correct: false)
        capture("feedback-first-miss")
        XCTAssertEqual(heartHint.label, "这次用掉 1 颗心，还剩 4 颗")
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        XCTAssertTrue(app.staticTexts["再练 2 题后回来试试"].exists)
        assertVisible("B", value: "答错了")
        assertVisible("A", value: "正确答案")
        next.tap()

        grade("D", correct: true)
        capture("feedback-bottom-row")
        XCTAssertEqual(progress.value as? String, "已完成 1 题，共 6 题")
        assertVisible("D", value: "正确答案")
        XCTAssertFalse(heartHint.exists)
        next.tap()
        grade("B", correct: true)
        next.tap()
        grade("D", correct: false)
        capture("feedback-retry")
        XCTAssertEqual(hearts.label, "剩余 4 颗红心")
        assertVisible("D", value: "答错了")
        assertVisible("A", value: "正确答案")
        XCTAssertEqual(heartHint.label, "订正不扣心，放心再试")
        next.tap()

        let instruction = app.staticTexts["elimination-instruction"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 5))
        capture("elimination-start")
        XCTAssertEqual(instruction.label, "点掉 3 个错答案，留下正确的")
        let right = app.buttons["eliminate-A"]
        right.tap()
        XCTAssertTrue(instruction.label.contains("再点一下可恢复"))
        XCTAssertFalse(check.isEnabled)
        XCTAssertEqual(right.value as? String, "已排除")
        capture("elimination-recovery")
        right.tap()
        XCTAssertEqual(right.value as? String, "待判断")
        app.buttons["eliminate-B"].tap()
        app.buttons["重来"].tap()
        XCTAssertEqual(app.buttons["eliminate-B"].value as? String, "待判断")
        for letter in ["B", "C", "D"] { app.buttons["eliminate-" + letter].tap() }
        XCTAssertTrue(check.isEnabled)
        check.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "继续")
    }

    @MainActor
    func testShapeReviewSupportsTapAndNeverShowsHeartLoss() {
        let app = launch(["-uitest-route", "math-house"])
        XCTAssertTrue(app.staticTexts["点一下，或长按后拖进框里"].waitForExistence(timeout: 12))
        capture("shape-review-instructions")
        let piece = app.buttons["answer-option-B"]
        let check = app.buttons["检查答案"]
        XCTAssertFalse(check.isEnabled)
        piece.tap()
        XCTAssertTrue(piece.isSelected)
        XCTAssertTrue(check.isEnabled)
        check.tap()
        XCTAssertTrue(app.buttons["activity-continue"].waitForExistence(timeout: 5))
        capture("shape-review-feedback")
        XCTAssertEqual(piece.value as? String, "答错了")
        XCTAssertFalse(app.staticTexts["lesson-heart-hint"].exists)
    }
}

/// Track the same run across real button commits, then break it on the
/// final item. Scroll/cancel must not count as a selection or a submission.
@MainActor
final class ReactionFlowUITests: XCTestCase {
    func testDarkFiveCorrectThenMiss() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let audible = ProcessInfo.processInfo.environment["CSTF_AUDIBLE_REACTION_QA"] == "1"
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026",
                               "-cstf.appearance", "dark", "-cstf.muted", audible ? "NO" : "YES",
                               "-cstf.autoNarrate", audible ? "YES" : "NO",
                               "-cstf.effectsEnabled", audible ? "YES" : "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["number-workshop"].waitForExistence(timeout: 35))
        app.buttons["number-workshop"].tap()
        XCTAssertTrue(app.buttons["workshop-count"].waitForExistence(timeout: 12))
        app.buttons["workshop-count"].tap()
        let check = app.buttons["检查答案"]
        let next = app.buttons["activity-continue"]
        let streak = app.descendants(matching: .any)["combo-award"]
        func shot(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "reaction-dark-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let first = app.buttons["answer-option-A"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertFalse(check.isEnabled)
        if !first.isHittable { app.swipeUp() }
        let origin = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        origin.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: 0, dy: -135)))
        XCTAssertFalse(check.isEnabled)
        for (turn, letter) in ["C", "C", "A", "B", "A", "A"].enumerated() {
            let selection = app.buttons["answer-option-" + letter]
            XCTAssertTrue(selection.waitForExistence(timeout: 8))
            if !selection.isHittable { app.swipeUp() }
            selection.tap()
            XCTAssertTrue(check.isEnabled)
            let baseline = check.frame.maxY
            check.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            XCTAssertTrue(next.isHittable)
            XCTAssertEqual(baseline, next.frame.maxY, accuracy: 1)
            let title = ["答对了！", "漂亮！", "真棒！", "好样的！", "做得真好！", "这次没答对"][turn]
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 6))
            if (1...4).contains(turn) {
                XCTAssertTrue(streak.waitForExistence(timeout: 3))
                XCTAssertEqual(streak.label, "连续答对 \(turn + 1) 题")
            } else {
                XCTAssertFalse(streak.exists)
            }
            if [0, 2, 4, 5].contains(turn) { shot(String(turn + 1)) }
            if audible && [2, 4].contains(turn) { Thread.sleep(forTimeInterval: 1.6) }
            if turn < 5 { next.tap() }
        }
    }
}

#if targetEnvironment(simulator)
@MainActor
final class SpokenFeedbackUITests: XCTestCase {
    func testChooseMilestonesInTheClassroomWithoutChangingOtherSwitches() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.appearance", "light",
                               "-cstf.muted", "NO", "-cstf.autoNarrate", "YES", "-cstf.effectsEnabled", "YES",
                               "-cstf.hapticEnabled", "YES", "-cstf.spokenFeedback", "every"]
        app.launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        let settings = app.buttons["lesson-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let mode = app.buttons["spoken-feedback"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 6))
        if !mode.isHittable { app.swipeUp() }
        mode.tap()
        let choice = app.buttons["连击和订正"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        let done = app.buttons["lesson-settings-done"]
        XCTAssertTrue(done.isHittable)
        done.tap()
        settings.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertTrue(mode.value as? String == "连击和订正" || mode.label.contains("连击和订正"))
        for title in ["触感反馈", "语音朗读", "音效", "自动朗读"] {
            XCTAssertEqual(app.switches[title].firstMatch.value as? String, "1", title)
        }
        let snapshot = XCTAttachment(screenshot: app.screenshot())
        snapshot.name = "课堂鼓励语音"
        snapshot.lifetime = .keepAlways
        add(snapshot)
    }
}
#endif
