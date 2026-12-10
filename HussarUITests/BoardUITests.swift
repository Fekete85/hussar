import XCTest

/// Drives the real app with mouse events: click-click and drag moves, takeback, resume.
final class BoardUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-AppleLanguages", "(en)", "-HussarLanguage", "en", "-ApplePersistenceIgnoreState", "YES"]
    }

    override func tearDown() { app.terminate() }

    /// Launches, brings the app forward and waits for its window (SwiftUI opens it asynchronously).
    func launch() {
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20), "no window")
    }

    func startFreePlay() {
        app.buttons["new-game"].firstMatch.click()
        let mode = app.descendants(matching: .any)["newgame-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.radioButtons["Free play"].click()
        app.buttons["newgame-start"].click()
    }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func moveList() -> XCUIElement { app.descendants(matching: .any)["move-list"] }

    func click(_ from: String, _ to: String) {
        square(from).click()
        square(to).click()
    }

    func waitForMove(_ san: String, file: StaticString = #filePath, line: UInt = #line) {
        let text = moveList().staticTexts[san]
        XCTAssertTrue(text.waitForExistence(timeout: 5), "move \(san) not shown", file: file, line: line)
    }

    func testClickAndDragMovesTakebackAndFlip() {
        launch()
        startFreePlay()
        XCTAssertTrue(square("e2").waitForExistence(timeout: 5))
        click("e2", "e4")
        waitForMove("e4")
        // drag a black knight g8 → f6
        let from = square("g8").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = square("f6").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.click(forDuration: 0.3, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        waitForMove("Nf6")
        XCTAssertEqual(square("f6").label, "f6, black knight")
        // an illegal click does nothing
        click("e4", "e6")
        XCTAssertEqual(square("e4").label, "e4, white pawn")
        app.buttons["takeback"].firstMatch.click()
        XCTAssertEqual(square("g8").label, "g8, black knight")
        app.buttons["flip"].firstMatch.click()
        XCTAssertEqual(square("e4").label, "e4, white pawn")
    }

    func testPromotionPicker() {
        let pgn = FileManager.default.temporaryDirectory.appending(path: "promo.pgn")
        try? "[SetUp \"1\"]\n[FEN \"8/P6k/8/8/8/8/8/K7 w - - 0 1\"]\n\n*\n".write(to: pgn, atomically: true, encoding: .utf8)
        app.launchArguments += ["-demoPGN", pgn.path]
        launch()
        click("a7", "a8")
        let knight = app.buttons["promote-knight"]
        XCTAssertTrue(knight.waitForExistence(timeout: 5))
        knight.click()
        XCTAssertEqual(square("a8").label, "a8, white knight")
    }

    func testResumeAfterRelaunch() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-resume-\(UUID().uuidString)")
        app.launchArguments = ["-uitestStore", dir.path, "-AppleLanguages", "(en)", "-HussarLanguage", "en", "-ApplePersistenceIgnoreState", "YES"]
        launch()
        startFreePlay()
        click("d2", "d4"); waitForMove("d4")
        click("d7", "d5"); waitForMove("d5")
        app.radioButtons["Notes"].firstMatch.click()
        let field = app.textFields["note-field"]
        field.click(); field.typeText("My plan: c4 next\r")
        app.terminate()

        launch()
        waitForMove("d5")
        XCTAssertEqual(square("d4").label, "d4, white pawn")
        app.radioButtons["Notes"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["My plan: c4 next"].waitForExistence(timeout: 5))
    }
}
