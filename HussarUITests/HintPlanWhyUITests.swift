import XCTest

/// E3–E5 in the app: hint alternatives with arrows, ranks and a "why"; no fake alternatives when
/// only one move is good; the plan in a Learn game; both Why buttons.
final class HintPlanWhyUITests: XCTestCase {
    var app: XCUIApplication!
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures").standardized

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    func square(_ name: String) -> XCUIElement { any("square-\(name)") }

    func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-fastOpponent", "-noLLM", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    func newLearnGame() {
        app.buttons["new-game"].firstMatch.click()
        let mode = any("newgame-mode")
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.radioButtons["Learn"].click()
        app.buttons["newgame-start"].click()
        XCTAssertTrue(square("e2").waitForExistence(timeout: 5))
    }

    func hintToTier3() {
        let hint = app.buttons["hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 10))
        for _ in 0..<3 { hint.click() }
        let ready = NSPredicate(format: "value MATCHES %@", "^[a-h][1-8][a-h][1-8][qrbn]?$")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: ready, object: any("candidate-1"))], timeout: 30), .completed)
    }

    func testHintShowsBestMoveAlternativesArrowsAndPlan() {
        launch()
        newLearnGame()
        hintToTier3()
        XCTAssertTrue(any("candidate-1").exists)
        XCTAssertEqual(any("candidate-rank-1").text, "best")
        XCTAssertTrue(any("candidate-2").exists, "the opening position has more than one good move")
        XCTAssertTrue(["also good", "playable but slower"].contains(any("candidate-rank-2").text))
        XCTAssertTrue(any("arrow-1").exists && any("arrow-2").exists, "arrows with numbers")
        XCTAssertFalse(any("candidate-why-1").text.isEmpty)
        XCTAssertFalse(any("candidate-why-2").text.isEmpty)
        XCTAssertTrue(any("plan-text").waitForExistence(timeout: 10))
        var rows: [String] = []
        for i in 1...3 where any("candidate-\(i)").exists {
            rows.append("\(i). \(any("candidate-\(i)").value as? String ?? "") [\(any("candidate-rank-\(i)").text)] \(any("candidate-why-\(i)").text)")
        }
        print("E3 HINT: \(rows.joined(separator: " | ")) || PLAN: \(any("plan-text").text)")
    }

    func testOnlyOneGoodMoveShowsNoFakeAlternatives() {
        launch(["-demoPGN", fixtures.appending(path: "only-move.pgn").path, "-demoLearn"])
        hintToTier3()
        XCTAssertEqual(any("candidate-1").value as? String, "e1d1")
        XCTAssertTrue(any("candidate-1").exists)
        XCTAssertFalse(any("candidate-2").exists, "no fake alternative")
        XCTAssertFalse(any("arrow-2").exists)
        XCTAssertTrue(any("only-one-move").exists)
        print("E3 SINGLE: Kxd1 only, \(any("only-one-move").text), no second candidate or arrow")
    }

    func testPlanButtonInALearnGame() {
        launch()
        newLearnGame()
        app.buttons["plan"].click()
        XCTAssertTrue(any("plan-card").waitForExistence(timeout: 10))
        XCTAssertTrue(any("plan-text").waitForExistence(timeout: 30))
        XCTAssertFalse(any("candidate-1").exists, "the Plan button shows no candidates")
        XCTAssertFalse(any("arrow-1").exists, "and no arrows")
        print("E4 PLAN BUTTON: \(any("plan-text").text)")
    }

    func testWhyMyMoveAndWhyThatMove() {
        launch()
        newLearnGame()
        square("g1").click(); square("f3").click()
        let theirs = app.buttons["coach-why-theirs"]
        app.radioButtons["Coach"].firstMatch.click()
        XCTAssertTrue(theirs.waitForExistence(timeout: 5))
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: theirs)], timeout: 20), .completed, "Maia did not reply")
        app.buttons["coach-why-mine"].click()
        let answers = app.descendants(matching: .any).matching(identifier: "coach-answer")
        XCTAssertTrue(answers.element(boundBy: 0).waitForExistence(timeout: 60))
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: theirs)], timeout: 60), .completed)
        theirs.click()
        XCTAssertTrue(answers.element(boundBy: 1).waitForExistence(timeout: 60))
        let mine = answers.element(boundBy: 0).text, other = answers.element(boundBy: 1).text
        XCTAssertTrue(mine.contains("Nf3") && !mine.lowercased().contains("best move"), mine)
        XCTAssertTrue(other.hasPrefix("Your opponent's"), other)
        print("E5 WHY MINE: \(mine) || WHY THAT: \(other)")
    }
}
