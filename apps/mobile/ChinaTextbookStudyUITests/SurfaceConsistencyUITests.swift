import XCTest

/// Real native surfaces, including sheets, keyboard and result stages. Checks
/// the complete action rectangle, rather than merely finding its label.
final class SurfaceConsistencyUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(route: String? = nil, earned: Bool = false, book: String = "g1up", large: Bool = false, zeroHearts: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", book, "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        if let appearance = ProcessInfo.processInfo.environment["CONGCONG_APPEARANCE"] {
            app.launchArguments += ["-cstf.appearance", appearance]
        }
        if let route { app.launchArguments += ["-uitest-route", route] }
        if earned { app.launchArguments += ["-uitest-earned"] }
        if zeroHearts { app.launchArguments.append("-uitest-zero-hearts") }
        if large || ProcessInfo.processInfo.environment["CONGCONG_LARGE_TYPE"] == "1" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        }
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "audit-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func assertAction(_ button: XCUIElement, in app: XCUIApplication, aboveTabs: Bool = false,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.waitForExistence(timeout: 8), file: file, line: line)
        XCTAssertTrue(button.isHittable, "Primary action must be visible without scrolling", file: file, line: line)
        XCTAssertGreaterThanOrEqual(button.frame.height, 44, file: file, line: line)
        XCTAssertGreaterThanOrEqual(button.frame.minX, app.frame.minX + 8, file: file, line: line)
        XCTAssertLessThanOrEqual(button.frame.maxX, app.frame.maxX - 8, file: file, line: line)
        XCTAssertLessThanOrEqual(button.frame.maxY, app.frame.maxY - 8, file: file, line: line)
        if aboveTabs {
            XCTAssertLessThanOrEqual(button.frame.maxY, app.buttons["tab-learn"].frame.minY, file: file, line: line)
        }
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThanOrEqual(button.frame.maxY, app.keyboards.firstMatch.frame.minY, file: file, line: line)
        }
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func answerAny(_ app: XCUIApplication) {
        if app.buttons["tf-对"].firstMatch.exists {
            reveal(app.buttons["tf-对"].firstMatch, in: app)
            app.buttons["tf-对"].firstMatch.tap()
        } else if app.buttons["answer-option-A"].exists {
            reveal(app.buttons["answer-option-A"], in: app)
            app.buttons["answer-option-A"].tap()
        } else {
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 3))
            reveal(field, in: app)
            field.tap(); field.typeText("1")
        }
    }

    @MainActor
    func testHomeStatisticSheetsAndDailyGoalUseReachableDocks() throws {
        try skipIfIPad()
        let app = launch()
        XCTAssertTrue(app.buttons["home-stat-streak"].waitForExistence(timeout: 15))
        for stat in ["streak", "gems", "hearts"] {
            app.buttons["home-stat-\(stat)"].tap()
            let done = app.buttons["dock-dismiss"]
            assertAction(done, in: app)
            capture("sheet-\(stat)")
            done.tap()
        }
        app.buttons["daily-goal"].firstMatch.tap()
        assertAction(app.buttons["dock-dismiss"], in: app)
        XCTAssertTrue(app.buttons["daily-goal-option-50"].exists)
        capture("sheet-goal")
        app.buttons["dock-dismiss"].tap()
        XCTAssertTrue(app.buttons["tab-learn"].isSelected)
    }

    @MainActor
    func testGuideUsesOneNarrationMenuAndResetsOnPageTurn() {
        let app = launch(route: "guide")
        let menu = app.buttons["guide-audio"]
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["tts-play"].firstMatch.exists)
        capture("guide")
        menu.tap()
        let all = app.buttons["连续朗读"]
        XCTAssertTrue(all.waitForExistence(timeout: 3))
        capture("guide-menu")
        all.tap()
        let confirm = app.alerts["语音朗读已关闭"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.buttons["取消"].tap()
        menu.tap()
        XCTAssertTrue(all.waitForExistence(timeout: 3))
        all.tap()
        confirm.buttons["开启朗读并播放"].tap()
        let stop = app.buttons["guide-audio-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 3))
        capture("guide-playing")
        app.buttons["guide-next"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 4))
        XCTAssertFalse(stop.exists)
    }

    @MainActor
    func testIntroExpandsWithOneNarrationControl() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 12))
        app.buttons["home-continue"].tap()
        let details = app.buttons["intro-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        capture("intro")
        details.tap()
        let audio = app.buttons["intro-details-audio"]
        XCTAssertTrue(audio.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tts-play"].firstMatch.exists)
        capture("intro-details")
        details.tap()
        XCTAssertFalse(audio.exists)
        app.buttons["intro-start"].tap()
        XCTAssertTrue(app.buttons["tts-play"].firstMatch.waitForExistence(timeout: 4))
        capture("question")
        firstCountingAnswer(app).tap()
        app.buttons["检查答案"].tap()
        let explanation = app.buttons["feedback-explanation"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 4))
        explanation.tap()
        XCTAssertTrue(app.buttons["explanation-replay"].isHittable)
        capture("correct-explanation")
    }

    @MainActor
    func testPassageSentenceLongPressDoesNotTriggerPlayback() throws {
        try skipIfIPad()
        let app = launch(book: "chinese-g1up")
        guard app.buttons["课文听读"].waitForExistence(timeout: 10) else {
            throw XCTSkip("Requires the chinese-g1up resource bundle")
        }
        app.buttons["课文听读"].tap()
        let passage = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        passage.tap()
        let read = app.buttons["read-all"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        guard read.isEnabled else { throw XCTSkip("Requires the chinese-g1up audio bundle") }
        capture("passage")
        let line = app.buttons["tts-play"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 3))
        let slow = app.buttons["slow-mode-toggle"]
        let initial = slow.isSelected
        line.press(forDuration: 0.8)
        XCTAssertNotEqual(slow.isSelected, initial)
        let confirm = app.alerts["语音朗读已关闭"]
        XCTAssertFalse(confirm.exists)
        capture("passage-slow")
        line.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.buttons["取消"].tap()
        XCTAssertEqual(read.label, "开启朗读")
        slow.tap()
        XCTAssertEqual(slow.isSelected, initial)
    }

    @MainActor
    func testReviewOnlyOffersNarrationForExpandedExplanations() {
        let app = launch(route: "review")
        XCTAssertTrue(app.buttons["review-start"].waitForExistence(timeout: 15))
        let audio = app.buttons["review-audio-g1up-u1-kp1-1001"]
        XCTAssertFalse(audio.exists)
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "苹果的总数")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(audio.waitForExistence(timeout: 4))
        reveal(audio, in: app)
        capture("review-row")
        audio.tap()
        let confirm = app.alerts["语音朗读已关闭"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.buttons["取消"].tap()
        row.tap()
        XCTAssertFalse(audio.exists)
    }

    @MainActor
    func testGuidedHintAndExplanationHaveSeparateReadingActions() {
        let app = launch(route: "ux-guided", book: "g1up-2026")
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["show-hint"].waitForExistence(timeout: 6))
        app.buttons["show-hint"].tap()
        XCTAssertTrue(app.buttons["read-hint"].waitForExistence(timeout: 4))
        capture("hint")
        app.buttons["dismiss-hint"].tap()
        app.buttons["answer-option-B"].tap()
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.buttons["reveal-solution"].waitForExistence(timeout: 4))
        capture("retry-hint")
        app.buttons["reveal-solution"].tap()
        XCTAssertTrue(app.buttons["explanation-replay"].waitForExistence(timeout: 5))
        capture("explanation")
        app.buttons["question-report-flag"].tap()
        XCTAssertTrue(app.buttons["report-dismiss"].waitForExistence(timeout: 4))
        capture("report-issue")
    }

    @MainActor
    func testReadingModeDoesNotSelectAPair() {
        let app = launch(route: "ux-listen", book: "g1up-2026")
        let mode = app.buttons["matching-audio"]
        XCTAssertTrue(mode.waitForExistence(timeout: 15))
        capture("match")
        mode.tap()
        let word = app.buttons["apple"]
        XCTAssertTrue(word.waitForExistence(timeout: 4))
        word.tap()
        XCTAssertFalse(word.isSelected)
        XCTAssertFalse(app.buttons["检查答案"].isEnabled)
        capture("match-read")
    }

    @MainActor
    func testIncompleteReadingPackOffersDownloadAndKeepsTheBookAvailable() throws {
        try skipIfIPad()
        let app = launch(book: "chinese-g1up")
        guard app.descendants(matching: .any)["book-update-banner"].waitForExistence(timeout: 10),
              app.buttons["home-continue"].exists else {
            throw XCTSkip("Requires the chinese-g1up data pack without a complete audio receipt")
        }
        capture("book-update")
        app.buttons["home-book-picker"].tap()
        let update = app.buttons["picker-download-chinese-g1up"]
        XCTAssertTrue(update.waitForExistence(timeout: 4))
        reveal(update, in: app)
        capture("book-picker")
        app.buttons["book-picker-close"].tap()
        app.buttons["tab-profile"].tap()
        let library = app.buttons["resource-center"]
        reveal(library, in: app)
        library.tap()
        let offline = app.buttons["已下载"].firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout: 5))
        offline.tap()
        let download = app.buttons["download-chinese-g1up"]
        XCTAssertTrue(download.waitForExistence(timeout: 5))
        reveal(download, in: app)
        capture("book-download")
    }

    @MainActor
    func testWorkshopKeepsASingleMuteControl() {
        let app = launch(book: "g1up-2026")
        let workshop = app.buttons["number-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 15))
        reveal(workshop, in: app)
        workshop.tap()
        XCTAssertTrue(app.buttons["workshop-count"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "mute-toggle").count, 1)
        capture("workshop")
        app.buttons["workshop-count"].tap()
        XCTAssertTrue(app.buttons["tts-play"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "mute-toggle").count, 1)
        capture("workshop-question")
    }

    @MainActor
    func testGuideHasVisiblePreviousAndNextActions() throws {
        let app = launch(route: "guide")
        let next = app.buttons["guide-next"]
        assertAction(next, in: app)
        XCTAssertFalse(app.buttons["guide-previous"].exists)
        capture("guide-first")
        next.tap()
        XCTAssertTrue(app.buttons["guide-previous"].isEnabled)
        assertAction(next, in: app)
        capture("guide-next")
        app.buttons["guide-previous"].tap()
    }

    @MainActor
    func testJumpBriefingFeedbackAndQuitUseTheSameControls() throws {
        try skipIfIPad()
        let app = launch(route: "jump")
        assertAction(app.buttons["jump-start"], in: app)
        capture("jump-briefing")
        app.buttons["jump-start"].tap()
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 5))
        answerAny(app)
        assertAction(app.buttons["检查答案"], in: app)
        app.buttons["检查答案"].tap()
        assertAction(app.buttons["activity-continue"], in: app)
        capture("jump-feedback")
        app.buttons["关闭"].firstMatch.tap()
        assertAction(app.buttons["jump-quit"], in: app)
        capture("jump-quit")
        app.buttons["jump-quit"].tap()
        XCTAssertTrue(app.buttons["tab-learn"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testReviewFeedbackAndCompletionHavePinnedActions() throws {
        try skipIfIPad()
        let app = launch(route: "review-direct")
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["tab-learn"].exists)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 5))
        answerAny(app)
        app.buttons["检查答案"].tap()
        assertAction(app.buttons["activity-continue"], in: app)
        capture("review-feedback")
        app.buttons["activity-continue"].tap()
        assertAction(app.buttons["review-result-done"], in: app)
        capture("review-result")
        let retry = app.buttons["review-result-retry"]
        assertAction(retry, in: app)
        retry.tap()
        firstCountingAnswer(app).tap()
        app.buttons["检查答案"].tap()
        assertAction(app.buttons["activity-continue"], in: app)
        app.buttons["activity-continue"].tap()
        assertAction(app.buttons["review-result-done"], in: app)
        XCTAssertFalse(retry.exists, "A corrected item must leave the same-day retry queue")
        capture("review-retried")
        app.buttons["review-result-done"].tap()
        XCTAssertTrue(app.buttons["tab-review"].isSelected)
    }

    @MainActor
    func testReadingLibrariesKeepNavigationAndStoriesUseSharedFeedback() throws {
        try skipIfIPad()
        let app = launch(book: "chinese-g1up")
        guard app.buttons["home-continue"].waitForExistence(timeout: 12) else {
            throw XCTSkip("Requires the installed official chinese-g1up iOS resource bundles")
        }
        app.buttons["课文听读"].tap()
        let passage = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab-learn"].exists, "The two reading libraries must share navigation policy")
        capture("reading-navigation")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["课外故事"].tap()
        let story = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'story-'")).firstMatch
        XCTAssertTrue(story.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab-learn"].exists)
        capture("stories-navigation")
        story.tap()
        XCTAssertFalse(app.buttons["tab-learn"].exists)
        assertAction(app.buttons["story-quiz-start"], in: app)
        capture("story-reader")
        let narration = app.buttons["read-all"]
        if narration.isEnabled {
            XCTAssertEqual(narration.label, "开启朗读")
            narration.tap()
            let confirmation = app.alerts["语音朗读已关闭"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
            confirmation.buttons["取消"].tap()
            XCTAssertEqual(narration.label, "开启朗读")
        }
        app.buttons["story-quiz-start"].tap()
        let source = app.buttons["story-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        let back = app.buttons["返回练习"]
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        capture("story-source")
        back.tap()
        for index in 0..<8 {
            if app.buttons["story-result-done"].exists { break }
            XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 4))
            // The first official Chinese story also tests matching and sequencing.
            let labels: [String]
            if app.buttons["matching-audio"].exists {
                capture("story-match")
                labels = ["门口", "中国国旗", "红旗上", "黄色星星", "熊猫馆里", "安静听讲", "学习袋", "熊猫脚印图"]
            } else if app.buttons["大家安静听饲养员讲解"].exists {
                capture("story-order")
                labels = ["大家安静听饲养员讲解", "乐乐把班牌交给老师", "饲养员拿来脚印图", "乐乐把图放进学习袋"]
            } else {
                labels = []
                answerAny(app)
            }
            for text in labels {
                let card = app.buttons[text].firstMatch
                XCTAssertTrue(card.waitForExistence(timeout: 4), text)
                reveal(card, in: app)
                card.tap()
            }
            app.buttons["检查答案"].tap()
            assertAction(app.buttons["activity-continue"], in: app)
            if index == 0 { capture("story-feedback") }
            app.buttons["activity-continue"].tap()
        }
        assertAction(app.buttons["story-result-done"], in: app)
        capture("story-result")
        let retry = app.buttons["story-result-retry"]
        assertAction(retry, in: app)
        retry.tap()
        let check = app.buttons["检查答案"]
        XCTAssertTrue(check.waitForExistence(timeout: 4))
        XCTAssertFalse(check.isEnabled, "Retaking a story must reset the last answer")
        capture("story-retry")
        app.buttons["退出练习"].firstMatch.tap()
        XCTAssertTrue(app.buttons["story-quiz-start"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tab-learn"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testRenameActionsStayAboveTheKeyboardAndPreviewUsesTheSameDock() throws {
        try skipIfIPad()
        let app = launch()
        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 15)); app.buttons["tab-profile"].tap()
        app.buttons["修改昵称"].tap()
        let field = app.textFields["rename-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap(); field.typeText("A")
        assertAction(app.buttons["rename-save"], in: app)
        capture("rename-keyboard")
        app.buttons["rename-save"].tap()
        app.buttons["tab-shop"].tap()
        app.buttons["cosmetic-skin_graduate"].tap()
        assertAction(app.buttons["cosmetic-confirm-buy"], in: app)
        assertAction(app.buttons["cosmetic-cancel-buy"], in: app)
        capture("cosmetic-preview")
        app.buttons["cosmetic-cancel-buy"].tap()
    }

    @MainActor
    func testSettingsReportsAndAchievementSharingRemainConsistent() throws {
        try skipIfIPad()
        let app = launch(earned: true)
        XCTAssertTrue(app.buttons["tab-profile"].waitForExistence(timeout: 15)); app.buttons["tab-profile"].tap()
        app.buttons["profile-settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
        capture("settings")
        let reports = app.buttons["reports-list"]
        reveal(reports, in: app); reports.tap()
        assertAction(app.buttons["dock-dismiss"], in: app)
        capture("reports")
        app.buttons["dock-dismiss"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        let achievements = app.buttons["profile-achievements"]
        reveal(achievements, in: app); achievements.tap()
        XCTAssertTrue(app.navigationBars["成就墙"].waitForExistence(timeout: 4))
        capture("achievements")
        let claim = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'ach-claim-'")).firstMatch
        reveal(claim, in: app); claim.tap()
        assertAction(app.buttons["achievement-share-dismiss"], in: app)
        capture("achievement-share")
        app.buttons["achievement-share-dismiss"].tap()
    }

    @MainActor
    func testEveryLessonResultStageKeepsActionsVisibleAndClaimTargetsTheQuestsTab() throws {
        try skipIfIPad()
        let app = launch(route: "result")
        let next = app.buttons["result-continue"]
        assertAction(next, in: app)
        XCTAssertEqual(next.label, "开始下一课")
        capture("lesson-result")
        let rewards = app.buttons["result-show-rewards"]
        reveal(rewards, in: app)
        rewards.tap()
        XCTAssertTrue(app.staticTexts["每日任务"].waitForExistence(timeout: 4))
        assertAction(next, in: app)
        capture("lesson-rewards")
        let claim = app.buttons["quests-claim-jump"]
        if claim.exists {
            reveal(claim, in: app)
            XCTAssertLessThanOrEqual(claim.frame.maxY, next.frame.minY)
            claim.tap()
            XCTAssertTrue(app.buttons["tab-quests"].waitForExistence(timeout: 4))
            XCTAssertTrue(app.buttons["tab-quests"].isSelected)
            let reward = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quest-claim-'")).firstMatch
            XCTAssertTrue(reward.waitForExistence(timeout: 5))
            XCTAssertTrue(reward.isHittable)
            XCTAssertLessThanOrEqual(reward.frame.maxY, app.buttons["tab-quests"].frame.minY)
            capture("result-quests-navigation")
            let id = reward.identifier
            reward.tap()
            XCTAssertFalse(app.buttons[id].exists)
            capture("reward-claimed")
        } else {
            app.buttons["result-back-to-path"].tap()
            XCTAssertTrue(app.buttons["tab-learn"].waitForExistence(timeout: 4))
        }
    }

    @MainActor
    func testUnlockedLeagueHasTheSameNavigationAndReadingWidth() throws {
        let app = launch(route: "league", earned: true)
        XCTAssertTrue(app.scrollViews["league-board"].waitForExistence(timeout: 15))
        capture("league-unlocked")
        if UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertTrue(app.buttons["tab-league"].isSelected)
            for name in ["learn", "quests", "league", "review", "shop", "profile"] {
                let tab = app.buttons["tab-\(name)"]
                XCTAssertTrue(tab.isHittable)
                XCTAssertGreaterThanOrEqual(tab.frame.height, 44)
                XCTAssertGreaterThanOrEqual(tab.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(tab.frame.maxX, app.frame.maxX)
            }
        }
    }

    @MainActor
    func testLargeTypeGuideAndResultKeepTheirBottomActionsVisible() throws {
        try skipIfIPad()
        var app = launch(route: "guide", large: true)
        assertAction(app.buttons["guide-next"], in: app)
        capture("large-guide")
        app.terminate()
        app = launch(route: "result", large: true)
        let next = app.buttons["result-continue"]
        assertAction(next, in: app)
        capture("large-result")
        let rewards = app.buttons["result-show-rewards"]
        reveal(rewards, in: app)
        rewards.tap()
        let calendar = app.descendants(matching: .any)["streak-calendar"].firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(calendar.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(calendar.frame.maxX, app.frame.maxX)
        assertAction(next, in: app)
    }

    @MainActor
    func testBookPickerAndChestKeepTheirControlsInsideTheSheet() throws {
        try skipIfIPad()
        let app = launch(earned: true)
        XCTAssertTrue(app.buttons["home-book-picker"].waitForExistence(timeout: 15))
        app.buttons["home-book-picker"].tap()
        XCTAssertTrue(app.buttons["book-picker-close"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["book-picker-close"].isHittable)
        XCTAssertGreaterThanOrEqual(app.buttons["book-picker-close"].frame.height, 44)
        capture("book-picker")
        app.buttons["book-picker-close"].tap()
        let chest = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chest-node-' AND label CONTAINS '可领取'")).firstMatch
        let scroll = app.scrollViews.firstMatch
        // A stone underneath the pinned unit header can still report
        // isHittable. Reveal the whole stone clear of the header and dock.
        let viewport = scroll.frame
        let visiblePath = viewport.insetBy(dx: 0, dy: viewport.height * 0.2)
        for _ in 0..<20 {
            if chest.isHittable && visiblePath.contains(chest.frame) { break }
            let above = chest.frame.midY < viewport.midY
            let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.35 : 0.65))
            let to = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.65 : 0.35))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(chest.isHittable)
        XCTAssertTrue(visiblePath.contains(chest.frame), "The chest must be clear of the pinned header before tapping")
        chest.tap()
        assertAction(app.buttons["chest-open"], in: app)
        capture("chest-closed")
        app.buttons["chest-open"].tap()
        assertAction(app.buttons["chest-claim"], in: app)
        capture("chest-opened")
        app.buttons["chest-claim"].tap()
        XCTAssertTrue(app.buttons["tab-learn"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testZeroHeartsGateKeepsRefillAndDismissVisible() throws {
        try skipIfIPad()
        let app = launch(zeroHearts: true)
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        app.buttons["home-continue"].tap()
        assertAction(app.buttons["heart-refill"], in: app)
        assertAction(app.buttons["dock-dismiss"], in: app)
        let balance = app.descendants(matching: .any)["heart-balance"].firstMatch
        XCTAssertEqual(balance.value as? String, "剩余 0 颗，共 5 颗")
        capture("zero-hearts")
        app.buttons["heart-refill"].tap()
        XCTAssertTrue(app.staticTexts["红心已满"].waitForExistence(timeout: 4))
        XCTAssertEqual(balance.value as? String, "剩余 5 颗，共 5 颗")
        app.buttons["dock-dismiss"].tap()
        XCTAssertTrue(app.buttons["tab-learn"].isSelected)
    }

    @MainActor
    func testLessonSettingsAndQuestionReportHaveTheSamePinnedDismissAction() throws {
        try skipIfIPad()
        let app = launch(large: true)
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        reveal(app.buttons["home-continue"], in: app)
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["lesson-settings"].waitForExistence(timeout: 5))
        app.buttons["lesson-settings"].tap()
        assertAction(app.buttons["lesson-settings-done"], in: app)
        capture("lesson-settings-large")
        app.buttons["lesson-settings-done"].tap()
        answerAny(app)
        app.buttons["检查答案"].tap()
        // A guided wrong answer hides the solution until requested.
        if app.buttons["reveal-solution"].waitForExistence(timeout: 1) {
            app.buttons["reveal-solution"].tap()
        }
        XCTAssertTrue(app.buttons["question-report-flag"].waitForExistence(timeout: 4))
        app.buttons["question-report-flag"].tap()
        assertAction(app.buttons["report-dismiss"], in: app)
        capture("question-report-large")
        app.buttons["report-dismiss"].tap()
        XCTAssertTrue(app.buttons["activity-continue"].firstMatch.isHittable)
    }

    @MainActor
    func testBookCatalogueAndBookPathUseTheSameNavigationPolicy() throws {
        try skipIfIPad()
        var app = launch(route: "books")
        XCTAssertTrue(app.navigationBars["1 年级"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tab-learn"].isSelected)
        capture("book-catalogue")
        app.terminate()
        app = launch(route: "book")
        XCTAssertTrue(app.buttons["lesson-row-g1up-u1-kp1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tab-learn"].isSelected)
        capture("book-path")
    }
}
