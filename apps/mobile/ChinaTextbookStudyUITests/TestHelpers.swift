import XCTest
import UIKit

extension XCTestCase {
    /// Skip the current test on iPad destinations. Several tests were written
    /// against the iPhone-style single NavigationStack; the iPad
    /// NavigationSplitView has a different back-navigation model and needs
    /// its own coverage in `LayoutUITests`.
    func skipIfIPad() throws {
        if UIDevice.current.userInterfaceIdiom == .pad {
            throw XCTSkip("Test is iPhone-only; iPad layout covered by LayoutUITests")
        }
    }

    /// Both revisions of g1up can be present after a local textbook update.
    @MainActor
    func firstCountingAnswer(_ app: XCUIApplication, correct: Bool = true) -> XCUIElement {
        XCTAssertTrue(app.buttons["检查答案"].waitForExistence(timeout: 8))
        if app.buttons["tf-对"].firstMatch.exists {
            return app.buttons[correct ? "tf-对" : "tf-错"].firstMatch
        }
        let choice = app.buttons[correct ? "answer-option-C" : "answer-option-A"]
        XCTAssertTrue(choice.waitForExistence(timeout: 4))
        XCTAssertEqual(choice.label, correct ? "3" : "4")
        return choice
    }

    /// The one-page preview only appears on a lesson's first visit.
    @MainActor
    func skipLessonIntroIfPresent(_ app: XCUIApplication) {
        let start = app.buttons["intro-start"]
        if start.waitForExistence(timeout: 4) { start.tap() }
    }
}
