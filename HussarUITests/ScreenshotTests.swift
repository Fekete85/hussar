import XCTest

/// Window-only screenshots of the main screens in English and Hungarian, for visual review (D11).
/// Run with scripts/screenshots.sh; images land in the runner's tmp folder and are copied to build/shots.
final class ScreenshotTests: XCTestCase {
    var app: XCUIApplication!

    func square(_ name: String) -> XCUIElement { app.descendants(matching: .any)["square-\(name)"] }

    func save(_ name: String, _ lang: String) throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-shots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try app.windows.firstMatch.screenshot().pngRepresentation.write(to: dir.appending(path: "\(name)-\(lang).png"))
    }

    func launch(_ lang: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-fastOpponent", "-noLLM", "-AppleLanguages", "(\(lang))", "-HussarLanguage", lang,
                               "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    func shoot(_ lang: String) throws {
        launch(lang)
        try save("welcome", lang)
        app.buttons["new-game"].firstMatch.click()
        XCTAssertTrue(app.buttons["newgame-start"].waitForExistence(timeout: 5))
        try save("newgame", lang)
        app.buttons["newgame-start"].click()            // Learn, adaptive Maia
        square("e2").click(); square("e4").click()
        let hint = app.buttons["hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 10))
        let enabled = NSPredicate(format: "isEnabled == true")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: hint)], timeout: 20)
        for _ in 0..<3 { hint.click() }
        let card = app.descendants(matching: .any)["candidate-1"]
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"), object: card)], timeout: 20)
        sleep(1) // arrow draw-in animation
        try save("learn-hint", lang)
        // the capture animation, caught mid-flight
        app.terminate()
        let demo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/demo-italian.pgn").standardized
        launch(lang, extra: ["-demoPGN", demo.path])
        square("c3").click(); square("b2").click()      // …Bxb2 captures a pawn
        usleep(150_000)
        try save("capture", lang)
        app.terminate()
        launch(lang)
        app.buttons["new-game"].firstMatch.click()
        if !app.buttons["newgame-start"].waitForExistence(timeout: 5) { app.buttons["new-game"].firstMatch.click() }
        XCTAssertTrue(app.buttons["newgame-start"].waitForExistence(timeout: 10))
        app.buttons["newgame-start"].click()
        square("e2").click(); square("e4").click()
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: app.buttons["hint"])], timeout: 20)
        app.radioButtons.element(boundBy: 1).click()           // Coach tab
        app.buttons["coach-why-mine"].click()
        _ = app.descendants(matching: .any)["coach-answer"].firstMatch.waitForExistence(timeout: 60)
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: app.buttons["coach-why-theirs"])], timeout: 60)
        app.buttons["coach-why-theirs"].click()
        _ = app.descendants(matching: .any).matching(identifier: "coach-answer").element(boundBy: 1).waitForExistence(timeout: 60)
        try save("coach", lang)
        app.descendants(matching: .any)["sidebar-puzzles"].click()
        _ = app.descendants(matching: .any)["puzzle-source"].waitForExistence(timeout: 10)
        sleep(1)
        try save("puzzles", lang)
        app.descendants(matching: .any)["sidebar-endgames"].click()
        app.buttons["drill-kr-k"].click()
        sleep(1)
        try save("endgames", lang)
        app.terminate()

        let pgn = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/blackburne-shilling.pgn").standardized
        launch(lang, extra: ["-noLLM", "-reviewPGN", pgn.path])
        _ = app.descendants(matching: .any)["review-explanation"].firstMatch.waitForExistence(timeout: 60)
        sleep(1)
        try save("review", lang)
        app.terminate()

        launch(lang, extra: ["-lichessStub"])
        app.descendants(matching: .any)["sidebar-lichess"].click()
        _ = app.buttons["lichess-game-stub1"].waitForExistence(timeout: 10)
        try save("lichess-lobby", lang)
        app.buttons["lichess-game-stub1"].click()
        _ = app.buttons["online-back"].waitForExistence(timeout: 10)
        sleep(1)
        try save("lichess-game", lang)
        app.terminate()

        launch(lang, extra: ["-offline"])
        app.descendants(matching: .any)["sidebar-lichess"].click()
        _ = app.buttons["lichess-signin"].waitForExistence(timeout: 10)
        try save("lichess-signin", lang)
        app.terminate()

        launch(lang, extra: ["-showOnboarding"])
        _ = app.descendants(matching: .any)["onboarding"].waitForExistence(timeout: 10)
        try save("onboarding", lang)
        app.terminate()
        app.terminate()
        // 1.1: the end card with "New game" / "Swap colours", and the trays
        let mate = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/mate-in-one.pgn").standardized
        launch(lang, extra: ["-demoPGN", mate.path, "-demoLearn"])
        square("h5").click(); square("f7").click()
        _ = app.descendants(matching: .any)["game-end-card"].waitForExistence(timeout: 10)
        sleep(1)
        try save("endcard", lang)
    }

    func testScreenshotsEnglish() throws { try shoot("en") }
    func testScreenshotsHungarian() throws { try shoot("hu") }
}
