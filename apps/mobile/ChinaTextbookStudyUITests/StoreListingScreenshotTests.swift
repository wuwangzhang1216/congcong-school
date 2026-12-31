import XCTest

/// Captures actual, unmodified native screens at each destination's full resolution.
final class StoreListingScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testCaptureListingScreens() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 15))
        capture("listing-01-learning")
        app.buttons["home-continue"].tap()
        skipLessonIntroIfPresent(app)
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 8))
        capture("listing-02-question")
        app.buttons["关闭"].firstMatch.tap()
        if app.buttons["lesson-quit"].waitForExistence(timeout: 1) { app.buttons["lesson-quit"].tap() }
        let shop = app.frame.width >= 850 ? app.buttons["sidebar-shop"] : app.buttons["tab-shop"]
        XCTAssertTrue(shop.waitForExistence(timeout: 5)); shop.tap()
        XCTAssertTrue(app.navigationBars["商店"].waitForExistence(timeout: 4))
        capture("listing-04-shop")
        let profile = app.frame.width >= 850 ? app.buttons["sidebar-profile"] : app.buttons["tab-profile"]
        profile.tap()
        XCTAssertTrue(app.buttons["profile-settings"].waitForExistence(timeout: 4))
        capture("listing-05-profile")

        app.terminate()
        app.launchArguments += ["-uitest-route", "result"]
        app.launch()
        XCTAssertTrue(app.buttons["result-continue"].waitForExistence(timeout: 10))
        // The star reveal is staggered. Capture the settled reward totals.
        try await Task.sleep(for: .milliseconds(1600))
        capture("listing-03-result")
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

final class QuestionFlowTests: XCTestCase {
    @MainActor
    private func launch(_ route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.muted", "YES", "-uitest-route", route]
        app.launch()
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testOrderUndo() {
        let app = launch("ux-order")
        let check = app.buttons["检查答案"]
        func record(_ name: String) {
            let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            capture.name = name
            capture.lifetime = .keepAlways
            add(capture)
        }
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        record("sentence-empty")
        for word in ["小鸟", "在", "树上", "唱歌"] {
            XCTAssertFalse(check.isEnabled)
            app.buttons[word].tap()
        }
        XCTAssertTrue(check.isEnabled)
        record("sentence-filled")
        app.buttons["撤回"].tap()
        XCTAssertFalse(check.isEnabled)
        record("sentence-undo")
        app.buttons["唱歌"].tap()
        check.tap()
        XCTAssertTrue(app.buttons["activity-continue"].waitForExistence(timeout: 5))
        record("sentence-checked")
    }

    @MainActor
    func testMatchRetry() {
        let app = launch("ux-match")
        let check = app.buttons["检查答案"]
        app.buttons["大"].tap()
        app.buttons["短"].tap()
        XCTAssertFalse(check.isEnabled)
        XCTAssertTrue(app.staticTexts["已配对"].waitForExistence(timeout: 3))
        for word in ["大", "小", "短", "长", "高", "矮"] { app.buttons[word].tap() }
        XCTAssertTrue(check.isEnabled)
        check.tap()
    }
}

extension QuestionFlowTests {
    @MainActor
    func testNumberEntryAndCorrection() {
        let app = launch("ux-number")
        let check = app.buttons["检查答案"]
        XCTAssertFalse(check.isEnabled)
        app.buttons["3"].tap()
        XCTAssertTrue(check.isEnabled)
        app.buttons["删除一位"].tap()
        XCTAssertFalse(check.isEnabled)
        app.buttons["3"].tap()
        app.buttons["3"].tap()
        app.buttons["清空答案"].tap()
        XCTAssertFalse(check.isEnabled)
    }
}

extension QuestionFlowTests {
    @MainActor
    func testNewPracticeBoards() async throws {
        for (route, actions) in [
            ("math-count", ["disc-0","disc-1","disc-2"]),
            ("ux-place", ["十位加一","十位加一","十位加一","个位加一","个位加一"]),
            ("ux-sums", ["1 + 6","2 + 5"]),
            ("ux-cloze", ["fly"]),
            ("ux-type", ["啼","鸟"]),
            ("ux-compare", ["<"]),
            ("ux-listen", ["apple", "苹果", "鸭子", "duck", "cat", "小猫"]),
            ("ux-spell", ["a","p","p","l","e"])
        ] {
            let app = launch(route)
            let check = app.buttons["检查答案"]
            XCTAssertFalse(check.isEnabled)
            for action in actions {
                // The last occurrence is on the shelf, after any letters already placed.
                if route == "ux-spell" {
                    let key = app.buttons.matching(identifier: action).allElementsBoundByIndex.last
                    XCTAssertNotNil(key)
                    key?.tap()
                } else { app.buttons[action].firstMatch.tap() }
            }
            XCTAssertTrue(check.isEnabled)
            try await Task.sleep(for: .milliseconds(500)) // Capture after the answer transition.
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = route
            shot.lifetime = .keepAlways
            add(shot)
            check.tap()
            XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }
}

extension QuestionFlowTests {
    @MainActor
    func testRecallBeforeOptions() async throws {
        let app = launch("ux-recall")
        XCTAssertFalse(app.buttons["hint-32"].exists)
        let zero = app.buttons["0"]
        XCTAssertTrue(zero.isHittable)
        XCTAssertGreaterThanOrEqual(zero.frame.height, 44)
        XCTAssertLessThanOrEqual(zero.frame.maxY, app.buttons["检查答案"].frame.minY)
        XCTAssertFalse(app.buttons["检查答案"].isEnabled)
        app.buttons["3"].tap()
        app.buttons["2"].tap()
        XCTAssertTrue(app.buttons["检查答案"].isEnabled)
        try await Task.sleep(for: .milliseconds(450))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "recall"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRecallHintDoesNotGiveAwayAnswer() {
        let app = launch("ux-recall")
        app.buttons["show-options"].tap()
        XCTAssertFalse(app.buttons["检查答案"].isEnabled)
        app.buttons["hint-30"].tap()
        app.buttons["检查答案"].tap()
        XCTAssertTrue(app.staticTexts["正确答案是 32"].waitForExistence(timeout: 5))
    }
}

extension QuestionFlowTests {
    @MainActor
    func testListenRepeatAndReveal() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.muted", "NO", "-cstf.autoNarrate", "NO", "-uitest-route", "ux-listen"]
        app.launch()
        let first = app.buttons["试听 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        first.tap()
        if first.exists { first.tap() }
        if app.buttons["显示单词"].exists { app.buttons["显示单词"].tap() }
        XCTAssertTrue(app.buttons["apple"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["apple"].isSelected)
        app.buttons["苹果"].tap()
        XCTAssertFalse(app.buttons["检查答案"].isEnabled)
        XCTAssertTrue(app.staticTexts["1 / 3"].waitForExistence(timeout: 3))
    }
}

final class WorkshopTests: XCTestCase {
    @MainActor
    func testWorkshopFromMap() async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["number-workshop"].waitForExistence(timeout: 15))
        app.buttons["number-workshop"].tap()
        XCTAssertTrue(app.buttons["workshop-count"].waitForExistence(timeout: 6))
        func shot(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(450))
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        try await shot("workshop")
        for (key, option) in [("count","C"), ("compare","B"), ("share","B")] {
            app.buttons["workshop-" + key].tap()
            let object = app.buttons["object-0"]
            XCTAssertTrue(object.waitForExistence(timeout: 5))
            object.tap()
            app.buttons["object-1"].tap()
            object.tap()
            XCTAssertFalse(app.buttons["检查答案"].isEnabled)
            object.tap()
            try await shot("workshop-" + key)
            let target = app.buttons["answer-option-" + option]
            if !target.isHittable { app.swipeUp() }
            target.tap()
            app.buttons["检查答案"].tap()
            XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 4))
            app.buttons["返回动手数学"].tap()
        }
        app.buttons["关闭动手数学"].tap()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 5))
    }
}

extension WorkshopTests {
    @MainActor
    func testChallengeQuantityKeepsScoringAndOrder() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-uitest-route", "ux-challenge",
                               "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        skipLessonIntroIfPresent(app)
        let check = app.buttons["检查答案"]
        let next = app.buttons["activity-continue"]
        func tap(_ id: String) {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }
        for letter in ["A", "B", "D"] {
            XCTAssertTrue(check.waitForExistence(timeout: 8))
            tap("answer-option-" + letter)
            check.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            next.tap()
        }
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        XCTAssertFalse(check.isEnabled)
        tap("quantity-C")
        XCTAssertTrue(check.isEnabled)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "challenge"
        shot.lifetime = .keepAlways
        add(shot)
        check.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "继续")
    }

    @MainActor
    func testLessonRetryAndElimination() async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-uitest-route", "ux-rhythm",
                               "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        skipLessonIntroIfPresent(app)
        let check = app.buttons["检查答案"]
        let next = app.buttons["activity-continue"]
        func tap(_ id: String) {
            let target = app.buttons[id]
            XCTAssertTrue(target.waitForExistence(timeout: 5), id)
            if !target.isHittable { app.swipeUp() }
            target.tap()
        }
        func shot(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(400))
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        // Deliberately miss the first question, then solve two others.
        for (turn, letter) in ["B","B","B","A"].enumerated() {
            XCTAssertTrue(check.waitForExistence(timeout: 10))
            tap("answer-option-" + letter)
            check.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            if turn == 0 {
                XCTAssertTrue(app.staticTexts["再练 2 题后回来试试"].exists)
                XCTAssertTrue(app.buttons["explanation-replay"].exists)
                try await shot("retry-notice")
            }
            if turn == 3 {
                XCTAssertTrue(app.staticTexts["这次做对了！"].exists)
                XCTAssertTrue(app.descendants(matching: .any)["combo-award"].exists)
                XCTAssertTrue(next.isHittable)
                try await shot("retry-success")
            }
            next.tap()
        }
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        try await shot("elimination-start")
        tap("eliminate-A")
        tap("eliminate-C")
        XCTAssertFalse(check.isEnabled)
        tap("eliminate-D")
        XCTAssertTrue(check.isEnabled)
        tap("eliminate-C")
        XCTAssertFalse(check.isEnabled)
        try await shot("elimination-recovery")
        tap("eliminate-C")
        try await shot("elimination")
        check.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        XCTAssertEqual(next.label, "继续")
    }
}

extension WorkshopTests {
    @MainActor
    func testOnlyMissedWorkshopItemsRepeat() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.muted", "YES", "-cstf.autoNarrate", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["number-workshop"].waitForExistence(timeout: 12))
        app.buttons["number-workshop"].tap()
        app.buttons["workshop-count"].tap()
        // Capture the current textbook wording, then verify that the retry
        // returns to this exact question after the other five have passed.
        let apple = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "苹果", "总数")).firstMatch
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        let originalPrompt = apple.label
        let next = app.buttons["activity-continue"]
        func solve(_ letter: String, correcting: Bool = false) {
            let target = app.buttons["answer-option-" + letter]
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            if !target.isHittable { app.swipeUp() }
            target.tap()
            app.buttons["检查答案"].tap()
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            if correcting {
                XCTAssertTrue(app.staticTexts["这次做对了！"].waitForExistence(timeout: 4))
            }
            next.tap()
        }
        for letter in ["A","C","A","B","A","C"] { solve(letter) }
        let repeatMiss = app.buttons["只练这 1 道错题"]
        XCTAssertTrue(repeatMiss.waitForExistence(timeout: 5))
        repeatMiss.tap()
        XCTAssertTrue(app.staticTexts[originalPrompt].waitForExistence(timeout: 3))
        solve("C", correcting: true)
        XCTAssertTrue(app.staticTexts["全部答对！"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["本轮答对 1 / 1"].exists)
    }
}

final class ExperiencePassTests: XCTestCase {
    @MainActor
    private func launch(_ route: String, earned: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-book", "g1up-2026", "-cstf.autoNarrate", "NO",
                               "-cstf.muted", "YES", "-cstf.effectsEnabled", "NO", "-uitest-route", route]
        if earned { app.launchArguments += ["-uitest-earned"] }
        app.launch()
        return app
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testAdditionalInteractionBoards() async throws {
        for (route, button, undo) in [("ux-direction","direction-南","direction-南"),
                                      ("ux-punctuation","？",""),
                                      ("ux-tile","character-tile-0","character-slot")] {
            let app = launch(route)
            let check = app.buttons["检查答案"]
            XCTAssertTrue(check.waitForExistence(timeout: 12))
            XCTAssertFalse(check.isEnabled)
            let tile = app.buttons[button].firstMatch
            XCTAssertTrue(tile.waitForExistence(timeout: 4))
            if !tile.isHittable { app.swipeUp() }
            tile.tap()
            XCTAssertTrue(check.isEnabled)
            if !undo.isEmpty {
                app.buttons[undo].tap()
                XCTAssertFalse(check.isEnabled)
                tile.tap()
            }
            try await Task.sleep(for: .milliseconds(490))
            shot(route)
            check.tap()
            XCTAssertTrue(app.staticTexts["答对了！"].waitForExistence(timeout: 4))
            app.terminate()
        }
    }

    @MainActor
    func testFittingRoomDoesNotBuyWhileBrowsing() throws {
        let app = launch("ux-shop")
        let outfits = app.buttons["跳到聪聪装扮"]
        XCTAssertTrue(outfits.waitForExistence(timeout: 12))
        outfits.tap()
        let cap = app.buttons["cosmetic-skin_graduate"]
        XCTAssertTrue(cap.waitForExistence(timeout: 6))
        XCTAssertTrue(outfits.isSelected)
        shot("outfits")
        cap.tap()
        let next = app.buttons["outfit-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        let name = app.staticTexts["outfit-name"]
        let first = name.label
        next.tap()
        XCTAssertNotEqual(first, name.label)
        app.buttons["outfit-Cheer"].tap()
        shot("fitting")
        app.buttons["outfit-prev"].tap()
        XCTAssertEqual(first, name.label)
        app.buttons["outfit-prev"].tap()
        XCTAssertTrue(app.buttons["cosmetic-confirm-owned"].exists)
        XCTAssertFalse(app.buttons["cosmetic-confirm-buy"].exists)
        app.buttons["cosmetic-cancel-buy"].tap()
        XCTAssertTrue(app.buttons["cosmetic-skin_default"].isSelected)
        XCTAssertFalse(cap.isSelected)
        let backdrops = app.buttons["跳到课程背景"]
        backdrops.tap()
        XCTAssertTrue(backdrops.wait(for: \.isSelected, toEqual: true, timeout: 3))
        app.buttons["跳到红心与连胜"].tap()
        XCTAssertTrue(app.buttons["跳到红心与连胜"].wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertFalse(cap.exists, "Supplies should not show the outfits shelf")
        shot("shop-supplies")
        backdrops.tap()
        XCTAssertTrue(backdrops.wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cosmetic-backdrop'")).firstMatch.waitForExistence(timeout: 3))
        shot("shop-backdrops")
    }

    @MainActor
    func testClaimAndLeagueNavigation() throws {
        var app = launch("ux-wall", earned: true)
        let toggle = app.buttons["achievement-filter"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        toggle.tap()
        XCTAssertTrue(toggle.isSelected)
        shot("wall")
        let claim = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'ach-claim-'")).firstMatch
        let previous = claim.identifier
        claim.tap()
        let dismiss = app.buttons["achievement-share-dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any)["achievement-receipt"].exists)
        shot("receipt")
        dismiss.tap()
        XCTAssertFalse(app.buttons[previous].exists)
        app.terminate()
        app = launch("league", earned: true)
        let study = app.buttons["league-study"]
        XCTAssertTrue(study.waitForExistence(timeout: 12))
        XCTAssertTrue(study.isHittable)
        shot("league")
        study.tap()
        XCTAssertTrue(app.buttons["home-continue"].waitForExistence(timeout: 6))
        shot("map")
    }
}
