import XCTest

/// E6: captured-pieces trays (right tray, balance, takeback, relaunch, flight with and without
/// Reduce Motion). E7: quick new game from the end card.
final class TrayAndEndCardUITests: XCTestCase {
    var app: XCUIApplication!
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures").standardized

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    func square(_ name: String) -> XCUIElement { any("square-\(name)") }

    func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-fastOpponent", "-noLLM", "-AppleLanguages", "(en)", "-HussarLanguage", "en",
                               "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(square("e1").waitForExistence(timeout: 10))
    }

    /// The tray's pieces, from its VoiceOver label ("Captured by Black: knight, pawn, pawn").
    func waitValue(_ e: XCUIElement, _ v: String, timeout: TimeInterval = 5) -> Bool {
        let p = NSPredicate(format: "label ENDSWITH %@", ": " + v.replacingOccurrences(of: ",", with: ", "))
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: e)], timeout: timeout) == .completed
    }

    func shot(_ name: String) throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-shots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try app.windows.firstMatch.screenshot().pngRepresentation.write(to: dir.appending(path: "\(name).png"))
    }

    func testTraysFollowCapturesTakebackAndRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-e6-\(UUID().uuidString)")
        // free play from 9.d5 of the Italian demo: White took a pawn; Black a knight and two pawns
        launch(["-uitestStore", dir.path, "-demoPGN", fixtures.appending(path: "demo-italian.pgn").path])
        let byWhite = any("tray-white"), byBlack = any("tray-black")
        XCTAssertTrue(waitValue(byWhite, "pawn"))
        XCTAssertTrue(waitValue(byBlack, "knight,pawn,pawn"))
        XCTAssertEqual(any("balance-black").text, "+4")
        XCTAssertFalse(any("balance-white").exists)
        // Black's captures are above the board (White at the bottom), White's below
        XCTAssertLessThan(byBlack.frame.maxY, square("a8").frame.minY + 2)
        XCTAssertGreaterThan(byWhite.frame.minY, square("a1").frame.maxY - 2)

        square("c3").click(); square("b2").click()                   // …Bxb2
        usleep(200_000)
        try shot("flight")
        XCTAssertTrue(waitValue(byBlack, "knight,pawn,pawn,pawn"))
        XCTAssertEqual(any("balance-black").text, "+5")
        app.buttons["takeback"].click()
        XCTAssertTrue(waitValue(byBlack, "knight,pawn,pawn"))
        XCTAssertEqual(any("balance-black").text, "+4")
        square("c3").click(); square("b2").click()
        XCTAssertTrue(waitValue(byBlack, "knight,pawn,pawn,pawn"))
        app.terminate()

        launch(["-uitestStore", dir.path])
        XCTAssertTrue(waitValue(any("tray-black"), "knight,pawn,pawn,pawn", timeout: 10))
        XCTAssertEqual(any("tray-white").label, "Captured by White: pawn")
        XCTAssertEqual(any("balance-black").text, "+5")
        print("E6 TRAYS: before …Bxb2 black=[knight,pawn,pawn] +4, white=[pawn]; after → [knight,pawn,pawn,pawn] +5; takeback → +4; relaunch → [knight,pawn,pawn,pawn] +5; black tray above the board, white below")
    }

    func testCaptureFlightWithReduceMotion() throws {
        launch(["-uitest", "-reduceMotion", "-demoPGN", fixtures.appending(path: "demo-italian.pgn").path])
        square("c3").click(); square("b2").click()
        usleep(100_000)
        try shot("flight-reduce-motion")
        XCTAssertTrue(waitValue(any("tray-black"), "knight,pawn,pawn,pawn"))
        print("E6 REDUCE MOTION: capture fades into the tray; tray updated")
    }

    func testNewGameAndSwapColoursFromTheEndCard() {
        let pgn = fixtures.appending(path: "mate-in-one.pgn").path
        launch(["-uitest", "-demoPGN", pgn, "-demoLearn"])
        square("h5").click(); square("f7").click()                     // Qxf7#
        XCTAssertTrue(any("game-end-card").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["endcard-new"].exists && app.buttons["endcard-swap"].exists && app.buttons["endcard-review"].exists)
        app.buttons["endcard-new"].click()                              // one click
        XCTAssertTrue(app.staticTexts["Maia 600"].waitForExistence(timeout: 5), "same opponent rating")
        XCTAssertEqual(square("e2").label, "e2, white pawn")
        XCTAssertEqual(square("h5").label, "h5")
        XCTAssertTrue(app.buttons["hint"].exists, "still a Learn game")
        XCTAssertLessThan(square("e8").frame.minY, square("e1").frame.minY, "owner still White (at the bottom)")
        app.terminate()

        launch(["-uitest", "-demoPGN", pgn, "-demoLearn"])
        square("h5").click(); square("f7").click()
        XCTAssertTrue(any("game-end-card").waitForExistence(timeout: 10))
        app.buttons["endcard-swap"].click()
        XCTAssertTrue(app.staticTexts["Maia 600"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(square("e8").frame.minY, square("e1").frame.minY, "owner plays Black now (board flipped)")
        let moves = any("move-list").staticTexts.matching(textMatches("^([a-hKQRBN][a-h1-8x=+#QRBN]+|O-O(-O)?)$"))
        XCTAssertTrue(moves.element(boundBy: 0).waitForExistence(timeout: 20), "Maia (White) moves first")
        print("E7 QUICK NEW GAME: New game → Learn vs Maia 600 as White from the start; Swap colours → owner Black, Maia opened with \(moves.element(boundBy: 0).text)")
    }
}
