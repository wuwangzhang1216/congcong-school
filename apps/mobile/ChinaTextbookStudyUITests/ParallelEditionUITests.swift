import XCTest

/// Exercises the actual bundled editions without changing a learner's archive,
/// desktop icon, notifications, device appearance or global audio settings.
@MainActor
final class ParallelEditionUITests: XCTestCase {
    private let math = "g3up-beishida-2026"
    private let english = "english-g3up-hujiao-2026"
    private let app = XCUIApplication()
    private var theme = ""

    private func open(_ book: String, onboarding: Bool = false, voice: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = ["-uitest", "-uitest-book", book, "-cstf.muted", voice ? "NO" : "YES",
                               "-cstf.autoNarrate", "NO", "-cstf.effectsEnabled", "NO",
                               "-cstf.appearance", theme] + (onboarding ? ["-uitest-onboarding"] : [])
        app.launch()
    }

    @discardableResult
    private func button(_ id: String) -> XCUIElement {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 95), id)
        return b
    }

    private func capture(_ label: String) {
        Thread.sleep(forTimeInterval: 0.55)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "edition-" + theme + "-" + label
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func catalogue() {
        open(math, onboarding: true)
        button("onboarding-continue").tap()
        button("3 年级").tap()
        button("onboarding-book-" + math).tap()
        capture("01-books-math")
        button("subject-english").tap()
        button("onboarding-book-" + english).tap()
        capture("02-books-english")
    }

    private func lesson(_ book: String, _ prefix: String) {
        open(book)
        let start = button("home-continue")
        capture(prefix + "1-home")
        button("unit-guide-u1").tap()
        button("guide-next")
        capture(prefix + "2-guide")
        app.navigationBars.buttons.firstMatch.tap()
        start.tap()
        if app.buttons["intro-start"].waitForExistence(timeout: 5) {
            capture(prefix + "3-intro")
            button("intro-start").tap()
        }
        button("检查答案")
        capture(prefix + "4-question")
        button("answer-option-A").tap()
        button("检查答案").tap()
        button("activity-continue")
        capture(prefix + "5-feedback")
    }

    private func reader(_ book: String, _ prefix: String) {
        open(book)
        button("课外故事").tap()
        let story = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'story-'")).firstMatch
        XCTAssertTrue(story.waitForExistence(timeout: 10))
        capture(prefix + "1-library")
        story.tap()
        let start = button("story-quiz-start")
        capture(prefix + "2-reading")
        start.tap()
        button("story-source")
        capture(prefix + "3-quiz")
    }

    private func listen() {
        open(english, voice: true)
        button("课文听读").tap()
        let line = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passage-'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        capture("51-passages")
        line.tap()
        XCTAssertTrue(button("read-all").isEnabled)
        capture("52-english-lines")
        let player = button("read-all")
        player.tap()
        let playing = NSPredicate(format: "label == %@", "停止朗读")
        expectation(for: playing, evaluatedWith: player)
        waitForExpectations(timeout: 5)
        capture("53-playing")
        if player.label == "停止朗读" { player.tap() }
    }

    private func rejection() {
        open(math)
        button("课外故事").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("2025\n")
        button("story-" + math + "-r3-u103-4").tap()
        button("story-quiz-start").tap()
        button("answer-option-B").tap()
        button("检查答案").tap()
        button("activity-continue").tap()
        let input = app.textFields["answer-field"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        for c in ["2", ".", "8"] {
            input.tap()
            input.typeText(c)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertEqual(input.value as? String, "2.8")
        capture("61-decimal")
        button("检查答案").tap()
        button("activity-continue")
        capture("62-rejected")
        XCTAssertTrue(app.staticTexts["这次没答对"].exists, "A month cannot have 2.8 days")
    }

    private func icons() {
        open(math)
        button("trail-panda").tap()
        XCTAssertTrue(app.descendants(matching: .any)["panda-greeting"].waitForExistence(timeout: 4))
        capture("71-mood")
        button("tab-profile").tap()
        button("profile-settings").tap()
        button("settings-panda-icon").tap()
        for key in ["Happy", "Excited", "Proud", "Tired", "Longing", "Pout", "Sad", "Sleeping"] {
            button("panda-icon-" + key)
        }
        capture("72-icon-picker")
    }

    func testLightBooks() { theme = "light"; catalogue(); lesson(math, "1"); lesson(english, "2") }
    func testDarkBooks() { theme = "dark"; catalogue(); lesson(math, "1"); lesson(english, "2") }
    func testLightReading() { theme = "light"; reader(math, "3"); reader(english, "4"); listen() }
    func testDarkReading() { theme = "dark"; reader(math, "3"); reader(english, "4"); listen() }
    func testLightGrading() { theme = "light"; rejection() }
    func testDarkGrading() { theme = "dark"; rejection() }
    func testLightMood() { theme = "light"; icons() }
    func testDarkMood() { theme = "dark"; icons() }
}
