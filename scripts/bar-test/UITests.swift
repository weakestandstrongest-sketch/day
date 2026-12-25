import XCTest

final class BarUITests: XCTestCase {
    let app = XCUIApplication()
    func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/mu/s-\(n).png")) }
    func go(_ a: [String], _ t: UInt32) { continueAfterFailure = true; app.launchArguments = a; app.launch(); sleep(t) }
    func slide(_ a: CGFloat, _ b: CGFloat, _ y: CGFloat, _ v: CGFloat = 90) { p(a, y).press(forDuration: 0.5, thenDragTo: p(b, y), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: 0.5) }
    let y: CGFloat = 837
    func test1Light() { go(["light"], 3); shot("light"); slide(55, 290, y); sleep(1); p(212, y).tap(); sleep(1); p(135, y).tap(); sleep(2); shot("light-back"); app.terminate() }
    func test2Dark() { go(["dark"], 3); shot("dark"); slide(55, 290, y); sleep(1); app.terminate() }
    func test3Hide() { go(["light", "hide"], 11); shot("two"); slide(160, 260, y); sleep(1); app.terminate() }
    func test4Yoi() { go(["dark", "yoi"], 9); shot("yoi"); p(120, 300).press(forDuration: 0.4, thenDragTo: p(300, 620), withVelocity: 260, thenHoldForDuration: 0.5); sleep(1); p(210, 400).tap(); sleep(3); shot("yoi-after"); app.terminate() }
    func test5Link() { go(["dark", "link"], 24); shot("link"); app.terminate(); go(["dark", "link2"], 16); shot("link2"); app.terminate() }
    func music() { go(["dark", "music"], 9); slide(60, 260, 847); sleep(2); shot("music-tab"); p(1, 400).press(forDuration: 0.03, thenDragTo: p(380, 400), withVelocity: 900, thenHoldForDuration: 0.02) }
    func test6Music() { music(); sleep(2); slide(60, 200, 847); sleep(2); shot("w1-short"); slide(230, 60, 847); sleep(3); shot("w2-home"); slide(60, 130, 847); sleep(2); shot("w3-video"); slide(130, 215, 847); sleep(2); shot("w4-short"); slide(215, 130, 847); sleep(2); shot("w5-video"); p(290, 847).tap(); sleep(3); shot("w6-dm"); app.terminate() }
    func pull(_ y: CGFloat, _ v: CGFloat = 420) { p(200, 260).press(forDuration: 0.05, thenDragTo: p(200, y), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: 0.6) }
    func test7Pull() { go(["light", "pull"], 22); shot("p1-before"); pull(360); sleep(1); pull(720); sleep(3); shot("p1-after"); app.terminate() }
    func test8Pull() { go(["light", "pull2"], 16); shot("p2-before"); pull(380); sleep(1); pull(740); sleep(3); shot("p2-after"); app.terminate() }
    func nav(_ k: String) {
        let b = app.buttons["hibinav-\(k)"]
        XCTAssertTrue(b.exists && b.isHittable, "hibinav-\(k) is covered")
        let t = Date(); b.tap()
        print("TESTMS tap \(k) \(Int(Date().timeIntervalSince(t) * 1000)) ms, label: \(app.staticTexts["ms"].exists ? app.staticTexts["ms"].label : "none")")
    }
    func test9Home() { continueAfterFailure = true; go(["dark", "home", "app:page", "app:jam"], 9); shot("h1-page"); nav("back"); shot("h2-back"); nav("home"); sleep(2); shot("h3-base"); sleep(7); shot("h4-jam"); nav("home"); sleep(2); shot("h5-end"); app.terminate() }
    func testAHome() { continueAfterFailure = true; go(["light", "home", "app:music", "app:watch", "app:search"], 9); shot("m1-music"); nav("recents"); sleep(2); shot("m2-base"); sleep(7); shot("m3-watch"); nav("home"); sleep(12); shot("m4-search"); nav("back"); sleep(2); shot("m5-back"); nav("home"); sleep(2); shot("m6-end"); app.terminate() }
}
