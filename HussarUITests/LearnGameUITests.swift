import XCTest

/// D4: a full Learn game against Maia, using all three hint tiers and a takeback.
/// The owner's moves are the hint moves (Stockfish), read from the hint card's accessibility value.
final class LearnGameUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-fastOpponent", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"]
    }

    override func tearDown() { app.terminate() }

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func waitEnabled(_ e: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let p = NSPredicate(format: "exists == true AND isEnabled == true")
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: e)], timeout: timeout) == .completed
    }

    func testFullLearnGameWithHintsAndTakeback() throws {
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        app.buttons["new-game"].firstMatch.click()
        let mode = app.descendants(matching: .any)["newgame-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.radioButtons["Learn"].click()
        app.switches["newgame-adaptive"].click()                 // fixed rating
        app.sliders["newgame-rating"].adjust(toNormalizedSliderPosition: 0)   // Maia 600
        app.buttons["newgame-start"].click()

        let hint = app.buttons["hint"], card = app.descendants(matching: .any)["candidate-1"]
        let endCard = app.descendants(matching: .any)["game-end-card"]
        var ownerMoves = 0, hintsUsed = 0, tookBack = false
        while !endCard.exists && ownerMoves < 120 {
            guard waitEnabled(hint) else {
                if endCard.waitForExistence(timeout: 2) { break }
                XCTFail("hint button never became available"); return
            }
            for _ in 0..<3 { hint.click(); hintsUsed += 1 }
            let valueReady = NSPredicate(format: "value MATCHES %@", "^[a-h][1-8][a-h][1-8][qrbn]?$")
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: valueReady, object: card)], timeout: 30), .completed)
            let uci = card.value as! String
            square(String(uci.prefix(2))).click()
            square(String(uci.dropFirst(2).prefix(2))).click()
            if uci.count == 5 {
                let piece = ["q": "queen", "r": "rook", "b": "bishop", "n": "knight"][String(uci.last!)]!
                app.buttons["promote-\(piece)"].click()
            }
            ownerMoves += 1
            if ownerMoves == 3 && !tookBack {
                // wait for Maia's reply, then take back the pair and continue
                XCTAssertTrue(waitEnabled(app.buttons["takeback"]))
                app.buttons["takeback"].click()
                tookBack = true
            }
        }
        XCTAssertTrue(endCard.waitForExistence(timeout: 30), "game did not finish")
        XCTAssertTrue(tookBack)
        print("LEARN GAME: owner moves \(ownerMoves), hint clicks \(hintsUsed), takeback used, result: \(endCard.staticTexts.firstMatch.label)")
        XCTAssertTrue(endCard.staticTexts["You won!"].exists)
    }

    func testPracticeGameHasNoHelpAndAClock() {
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        app.buttons["new-game"].firstMatch.click()
        let mode = app.descendants(matching: .any)["newgame-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.radioButtons["Practice"].click()
        let clock = app.popUpButtons.matching(NSPredicate(format: "value == 'No clock'")).firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        clock.click()
        app.menuItems["Rapid 15 + 10"].click()
        app.buttons["newgame-start"].click()
        XCTAssertTrue(square("e2").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["hint"].exists, "no hints in Practice")
        XCTAssertTrue(app.staticTexts["15:00"].firstMatch.exists)
        square("e2").click(); square("e4").click()
        XCTAssertTrue(app.buttons["takeback"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["takeback"].isEnabled, "no takeback in Practice")
        XCTAssertTrue(app.buttons["resign"].exists)
    }
}
