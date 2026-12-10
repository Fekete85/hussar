import XCTest

/// D10: with the network blocked (`-offline`: every request except localhost fails), everything but
/// Lichess works, and Lichess shows a friendly offline state.
final class OfflineUITests: XCTestCase {
    var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-offline", "-fastOpponent", "-uitestHooks", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    func testEverythingButLichessWorksOffline() {
        launch([])
        var report: [String] = []
        // Learn game vs Maia with a hint and the coach
        app.buttons["new-game"].firstMatch.click()
        app.buttons["newgame-start"].click()
        square("e2").click(); square("e4").click()
        let moves = app.descendants(matching: .any)["move-list"].staticTexts.matching(textMatches("^([a-hKQRBN][a-h1-8x=+#QRBN]+|O-O(-O)?)$"))
        XCTAssertTrue(moves.element(boundBy: 1).waitForExistence(timeout: 20)); report.append("Maia replied \(moves.element(boundBy: 1).text)")
        let hint = app.buttons["hint"]
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: hint)], timeout: 20)
        for _ in 0..<3 { hint.click() }
        let card = app.descendants(matching: .any)["candidate-1"]
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"), object: card)], timeout: 30), .completed)
        report.append("hint \(card.value as? String ?? "")")
        app.radioButtons["Coach"].firstMatch.click()
        app.buttons["coach-why-mine"].click()
        let answer = app.descendants(matching: .any)["coach-answer"].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 60)); report.append("coach: \(answer.text.prefix(50))")
        // puzzles
        app.descendants(matching: .any)["sidebar-puzzles"].click()
        let expected = app.descendants(matching: .any)["hook-expected"]
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"), object: expected)], timeout: 20), .completed)
        report.append("puzzle loaded (\(app.staticTexts["puzzle-rating"].text))")
        // endgame drill (Stockfish)
        app.descendants(matching: .any)["sidebar-endgames"].click()
        app.buttons["drill-kq-k"].click()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"),
                                                                        object: app.descendants(matching: .any)["hook-best"])], timeout: 30), .completed)
        report.append("endgame drill started")
        // Lichess: friendly offline state
        app.descendants(matching: .any)["sidebar-lichess"].click()
        app.buttons["lichess-signin"].click()
        XCTAssertTrue(app.descendants(matching: .any)["lichess-offline"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lichess needs the internet"].exists)
        report.append("Lichess: offline state shown")
        app.terminate()

        // review of a game, offline
        let pgn = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/blackburne-shilling.pgn").standardized
        launch(["-reviewPGN", pgn.path])
        let exp = app.descendants(matching: .any)["review-explanation"].firstMatch
        XCTAssertTrue(exp.waitForExistence(timeout: 90)); report.append("review: \(exp.text.prefix(50))")
        print("D10 OFFLINE: " + report.joined(separator: " | "))
    }
}
