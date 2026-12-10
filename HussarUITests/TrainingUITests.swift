import XCTest

/// D7: puzzles by theme and level, the spaced-repetition queue, and an endgame drill.
final class TrainingUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitestHooks", "-cardsDueNow", "-noLLM", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    override func tearDown() { app.terminate() }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }
    func hook(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func value(_ id: String, timeout: TimeInterval = 20) -> String {
        let e = hook(id)
        let p = NSPredicate(format: "value MATCHES '^[a-h][1-8][a-h][1-8][qrbn]?$'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: e)], timeout: timeout), .completed, "\(id) never ready")
        return e.value as! String
    }

    func play(_ uci: String) {
        square(String(uci.prefix(2))).click()
        square(String(uci.dropFirst(2).prefix(2))).click()
        if uci.count == 5 {
            app.buttons["promote-\(["q": "queen", "r": "rook", "b": "bishop", "n": "knight"][String(uci.last!)]!)"].click()
        }
    }

    func solveCurrentPuzzle() {
        let solved = hook("puzzle-solved")
        for _ in 0..<8 where !solved.exists {
            play(value("hook-expected"))
            _ = solved.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(solved.waitForExistence(timeout: 5), "puzzle not solved")
    }

    func testPuzzlesByThemeAndLevelQueueAndEndgameDrill() {
        app.descendants(matching: .any)["sidebar-puzzles"].click()
        // theme and level
        let theme = app.popUpButtons["puzzle-theme"]
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        theme.click(); app.menuItems["Fork"].click()
        app.popUpButtons["puzzle-level"].click(); app.menuItems["Easier"].click()
        let rating = Int(app.staticTexts["puzzle-rating"].text) ?? 0
        XCTAssertTrue((550...1000).contains(rating), "rating \(rating) not around the easier level")
        solveCurrentPuzzle()

        // miss one: it goes into the review queue
        app.buttons["puzzle-next"].click()
        play(value("hook-wrong"))
        XCTAssertTrue(hook("puzzle-failed").waitForExistence(timeout: 5))
        let source = app.descendants(matching: .any)["puzzle-source"]
        source.radioButtons["Review queue (1)"].click()
        solveCurrentPuzzle()
        app.buttons["puzzle-next"].click()
        XCTAssertTrue(hook("puzzle-empty").waitForExistence(timeout: 5), "queue should be empty after the review")

        // endgame drill: KQ vs K against Stockfish
        app.descendants(matching: .any)["sidebar-endgames"].click()
        app.buttons["drill-kq-k"].click()
        let result = hook("drill-result")
        for _ in 0..<20 where !result.exists {
            play(value("hook-best", timeout: 30))
            _ = result.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Done! Well played."].exists)
        print("D7 TRAINING: fork puzzle at \(rating) solved; missed puzzle reviewed from the queue; KQ–K drill done")
    }
}
