import XCTest

/// D12 / E10 support: the notarized build in /Applications runs Maia, Stockfish, the coach and the
/// puzzles under the hardened runtime. Uses a throwaway store (-uitest); skipped if not installed.
final class InstalledAppSmokeTests: XCTestCase {
    func testInstalledNotarizedBuild() throws {
        let url = URL(fileURLWithPath: "/Applications/Hussar.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Hussar is not installed")
        let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let app = XCUIApplication(url: url)
        app.launchArguments = ["-uitest", "-fastOpponent", "-uitestHooks", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch(); app.activate()
        defer { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        func square(_ n: String) -> XCUIElement { app.descendants(matching: .any)["square-\(n)"] }
        app.buttons["new-game"].firstMatch.click()
        app.buttons["newgame-start"].click()
        XCTAssertTrue(app.staticTexts["game-status"].waitForExistence(timeout: 10))
        let sheetGone = NSPredicate(format: "exists == false")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: sheetGone, object: app.buttons["newgame-start"])], timeout: 10)
        app.activate()
        app.staticTexts["game-status"].click()      // make the window key: a first click only activates it
        square("d2").click(); square("d4").click()
        XCTAssertEqual(square("d4").label, "d4, white pawn")
        let moves = app.descendants(matching: .any)["move-list"].staticTexts.matching(textMatches("^([a-hKQRBN][a-h1-8x=+#QRBN]+|O-O(-O)?)$"))
        XCTAssertTrue(moves.element(boundBy: 1).waitForExistence(timeout: 20), "Maia did not answer")
        let maiaMove = moves.element(boundBy: 1).text
        let hint = app.buttons["hint"]
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: hint)], timeout: 20)
        for _ in 0..<3 { hint.click() }
        let card = app.descendants(matching: .any)["candidate-1"]
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"), object: card)], timeout: 30), .completed, "Stockfish hint missing")
        // 1.1: alternatives with ranks, the plan, the trays
        XCTAssertTrue(app.descendants(matching: .any)["candidate-rank-1"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["plan-text"].waitForExistence(timeout: 60), "no plan")
        XCTAssertTrue(app.descendants(matching: .any)["tray-white"].exists && app.descendants(matching: .any)["tray-black"].exists)
        let candidates = (1...3).filter { app.descendants(matching: .any)["candidate-\($0)"].exists }.count
        let plan = app.descendants(matching: .any)["plan-text"].text
        app.radioButtons["Coach"].firstMatch.click()
        app.buttons["coach-why-mine"].click()
        let answer = app.descendants(matching: .any)["coach-answer"].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 60))
        let answerText = answer.text, hintMove = card.value as? String ?? ""
        app.descendants(matching: .any)["sidebar-puzzles"].click()
        XCTAssertTrue(app.staticTexts["puzzle-rating"].waitForExistence(timeout: 10))
        print("E10 INSTALLED SMOKE \(version): \(candidates) candidates, plan: \(plan.prefix(70)), trays shown; Maia answered \(maiaMove), hint \(hintMove), coach: \(answerText.prefix(60)), puzzle \(app.staticTexts["puzzle-rating"].text)")
    }
}
