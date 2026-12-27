import XCTest
final class TapTests: XCTestCase {
    func run(_ mode: String, _ type: String, away: Bool = true) {
        continueAfterFailure = true; let app = XCUIApplication(); app.launchArguments = [mode, type]; app.launch(); sleep(5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(7)
        if away { XCUIDevice.shared.press(.home); sleep(18); app.activate(); sleep(5) } else { sleep(35) }
        app.terminate()
    }
    func testBase() { run("base", "mp4") }
    func testGraph() { run("graph", "mp4") }
    func testGraphSession() { run("graph-session", "mp4") }
    func testCopy() { run("copy", "mp4") }
    func testCopyWebm() { run("copy", "webm") }
    func testReal() { real("real") }
    func testRealPlain() { real("realplain") }
    func real(_ mode: String) {
        continueAfterFailure = true; let app = XCUIApplication(); app.launchArguments = [mode, "dQw4w9WgXcQ"]; app.launch(); sleep(45)
        XCUIDevice.shared.press(.home); sleep(25); app.activate(); sleep(10); app.terminate()
    }
}
