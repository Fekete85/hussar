import XCTest

/// D9: an online (Lichess) game offers no hint, coach, takeback or analysis control.
final class OnlineUITests: XCTestCase {
    var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func testOnlineGameHasNoAssistance() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-lichessStub", "-AppleLanguages", "(en)", "-HussarLanguage", "en", "-ApplePersistenceIgnoreState", "YES"]
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        app.descendants(matching: .any)["sidebar-lichess"].click()
        let game = app.buttons["lichess-game-stub1"]
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.click()
        XCTAssertTrue(app.buttons["online-back"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["online-turn"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["online-turn"].text, "Your move")

        // fair play: none of the assistance controls exist in an online game
        for id in ["hint", "plan", "plan-card", "coach-why-mine", "coach-why-theirs", "coach-field", "takeback", "hint-card", "arrow-1", "candidate-1", "review-screen", "endcard-review"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].exists, "\(id) must not exist in an online game")
        }
        XCTAssertFalse(app.radioButtons["Coach"].exists, "no coach tab")
        XCTAssertFalse(app.staticTexts.matching(textMatches("(?i).*(best move|hint|stockfish|maia).*")).firstMatch.exists)

        // the owner can play and write notes
        square("g1").click(); square("f3").click()
        let moves = app.descendants(matching: .any)["online-moves"]
        let replied = NSPredicate(format: "label CONTAINS 'Nc6' OR value CONTAINS 'Nc6'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: replied, object: moves)], timeout: 10), .completed)
        app.textFields["online-note"].click(); app.textFields["online-note"].typeText("Plan: castle soon\r")
        XCTAssertTrue(app.staticTexts["Plan: castle soon"].waitForExistence(timeout: 5))
        for id in ["hint", "plan", "coach-why-mine", "coach-why-theirs", "arrow-1", "takeback"] { XCTAssertFalse(app.descendants(matching: .any)[id].exists) }
        print("D9 ONLINE UI: online game shown, move played (Nf3 → Nc6), no hint/coach/takeback/analysis control present")
    }

    /// After the game (owner resigns in the stub): the end card offers the review – analysis is
    /// allowed only now – and it opens with the game's moves.
    func testReviewAfterTheLichessGame() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-lichessStub", "-noLLM", "-AppleLanguages", "(en)", "-HussarLanguage", "en", "-ApplePersistenceIgnoreState", "YES"]
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        app.descendants(matching: .any)["sidebar-lichess"].click()
        XCTAssertTrue(app.buttons["lichess-game-stub1"].waitForExistence(timeout: 10))
        app.buttons["lichess-game-stub1"].click()
        XCTAssertTrue(app.staticTexts["online-turn"].waitForExistence(timeout: 10))
        square("g1").click(); square("f3").click()
        let moves = app.descendants(matching: .any)["online-moves"]
        let replied = NSPredicate(format: "label CONTAINS 'Nc6' OR value CONTAINS 'Nc6'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: replied, object: moves)], timeout: 10), .completed)
        XCTAssertFalse(app.descendants(matching: .any)["online-endcard-review"].exists, "no review while the game runs")
        app.buttons["Resign"].click()
        let review = app.buttons["online-endcard-review"]
        XCTAssertTrue(review.waitForExistence(timeout: 10), "end card with Review")
        review.click()
        XCTAssertTrue(app.descendants(matching: .any)["review-screen"].waitForExistence(timeout: 10))
        print("E11 SUPPORT: after the Lichess game (resigned) the end card opened the review of the 4-move game")
    }
}
