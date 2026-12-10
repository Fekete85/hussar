import XCTest

final class CoachUITests: XCTestCase {
    var app: XCUIApplication!
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures").standardized

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args + ["-fastOpponent", "-noLLM", "-AppleLanguages", "(en)", "-HussarLanguage", "en", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    /// D5: quit mid-game, relaunch – same position, notes and coach history; "Where was I?" appears.
    func testResumeRestoresPositionNotesAndCoachHistory() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-d5-\(UUID().uuidString)")
        launch(["-uitestStore", dir.path])
        app.buttons["new-game"].firstMatch.click()
        XCTAssertTrue(app.buttons["newgame-start"].waitForExistence(timeout: 5))
        app.buttons["newgame-start"].click()                      // Learn vs adaptive Maia, white
        square("e2").click(); square("e4").click()
        // the black cell exists (empty) before Maia answers: wait for a move in it
        let moves = app.descendants(matching: .any)["move-list"].staticTexts.matching(textMatches("^([a-hKQRBN][a-h1-8x=+#QRBN]+|O-O(-O)?)$"))
        let reply = moves.element(boundBy: 1)
        XCTAssertTrue(reply.waitForExistence(timeout: 20), "Maia did not reply")
        let maiaMove = reply.text
        app.radioButtons["Notes"].firstMatch.click()
        app.textFields["note-field"].click(); app.textFields["note-field"].typeText("Plan: develop the knights\r")
        app.radioButtons["Coach"].firstMatch.click()
        app.buttons["coach-why-mine"].click()
        let answer = app.descendants(matching: .any)["coach-answer"].firstMatch
        if !answer.waitForExistence(timeout: 30) {
            XCTFail("no coach answer")
        }
        let answerText = (answer.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? answer.label
        app.terminate()

        launch(["-uitestStore", dir.path, "-recapNow"])
        XCTAssertTrue(app.descendants(matching: .any)["move-list"].staticTexts[maiaMove].waitForExistence(timeout: 10))
        XCTAssertEqual(square("e4").label, "e4, white pawn")
        let recap = app.descendants(matching: .any)["recap-card"]
        XCTAssertTrue(recap.waitForExistence(timeout: 15), "no Where was I? card")
        XCTAssertTrue(recap.staticTexts["Your plan: “Plan: develop the knights”"].exists)
        app.buttons["recap-close"].click()
        app.radioButtons["Coach"].firstMatch.click()
        XCTAssertTrue(app.descendants(matching: .any)["coach-answer"].firstMatch.waitForExistence(timeout: 5))
        let restored = app.descendants(matching: .any)["coach-answer"].firstMatch
        XCTAssertEqual((restored.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? restored.label, answerText)
        XCTAssertTrue(app.descendants(matching: .any)["coach-question"].firstMatch.exists)
        app.radioButtons["Notes"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["Plan: develop the knights"].exists)
        print("D5 RESUME: position (e4 \(maiaMove)), note, coach history (\(answerText.prefix(60))…) and recap restored")
    }

    func testReviewExplainsMistakesAndAddsARetryCard() {
        launch(["-uitest", "-reviewPGN", fixtures.appending(path: "blackburne-shilling.pgn").path])
        let item = app.descendants(matching: .any)["review-item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 60), "no review items")
        let explanation = app.descendants(matching: .any)["review-explanation"].firstMatch
        XCTAssertTrue(explanation.waitForExistence(timeout: 30))
        let text = (explanation.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? explanation.label
        XCTAssertTrue(text.contains("blunder"), text)
        app.buttons["review-retry"].firstMatch.click()
        if !app.staticTexts["In your training queue"].firstMatch.waitForExistence(timeout: 5) {
            XCTFail("no training-queue confirmation")
        }
        print("REVIEW UI: \(app.descendants(matching: .any).matching(identifier: "review-item").count) mistakes; first: \(text)")
    }
}
