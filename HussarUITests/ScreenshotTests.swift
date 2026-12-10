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
        app.launchArguments = ["-uitest", "-fastOpponent", "-AppleLanguages", "(\(lang))", "-HussarLanguage", lang,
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
        let card = app.descendants(matching: .any)["hint-card"]
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '^[a-h][1-8].*'"), object: card)], timeout: 20)
        sleep(1) // arrow draw-in animation
        try save("learn-hint", lang)
        app.terminate()
    }

    func testScreenshotsEnglish() throws { try shoot("en") }
    func testScreenshotsHungarian() throws { try shoot("hu") }
}
