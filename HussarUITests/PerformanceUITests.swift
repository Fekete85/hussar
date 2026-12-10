import XCTest

/// D11: frame times during animated moves (Maia and Stockfish busy at the same time),
/// with normal motion and with Reduce Motion.
final class PerformanceUITests: XCTestCase {
    var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    /// The app plays the line itself; the test does not touch the UI until the end.
    func demo(reduceMotion: Bool) -> String {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-frameStats", "-perfDemo", "-noLLM", "-ApplePersistenceIgnoreState", "YES"] + (reduceMotion ? ["-reduceMotion"] : [])
        app.launch(); app.activate()
        sleep(14)
        let stats = app.descendants(matching: .any)["hook-frames"].value as? String ?? ""
        app.terminate()
        return stats
    }

    func testFrameTimesWithoutAutomationInTheLoop() {
        let normal = demo(reduceMotion: false), reduced = demo(reduceMotion: true)
        print("D11 FRAMES (app-driven) normal: \(normal)")
        print("D11 FRAMES (app-driven) reduce motion: \(reduced)")
        for s in [normal, reduced] {
            func value(_ key: String) -> Double {
                Double(s.components(separatedBy: key + "=").last?.prefix { "0123456789.".contains($0) } ?? "") ?? 999
            }
            let pct = Double(s.components(separatedBy: "(").last?.components(separatedBy: "%").first ?? "100") ?? 100
            XCTAssertEqual(value("hz"), 120, "display link not at 120 Hz: \(s)")
            XCTAssertLessThanOrEqual(value("p99"), 17.0, s)       // 99 % of frames within one 60 Hz frame
            XCTAssertLessThan(value("max"), 34.0, s)              // no visible stall
            XCTAssertLessThan(pct, 2.0, "too many hitches: \(s)")
        }
    }
}
