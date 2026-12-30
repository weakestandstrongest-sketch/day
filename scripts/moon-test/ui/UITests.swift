import XCTest

final class MoonUITests: XCTestCase {
    let app = XCUIApplication(); static var n = 10
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/moon/log.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
    func tell(_ s: String) { say("\(s) :: \((try? String(contentsOfFile: "/tmp/moon/state.txt", encoding: .utf8)) ?? "-")") }
    func shot(_ name: String) { Self.n += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/moon/\(Self.n)-\(name).png")); tell(name) }
    func tap(_ label: String) { let e = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch; if e.waitForExistence(timeout: 6) { e.tap() } else { say("MISSING \(label)") } }
    func testKinen() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]; app.launch(); sleep(12); shot("empty")
        app.webViews.buttons.matching(NSPredicate(format: "label == '記念日を追加'")).element(boundBy: 1).tap(); sleep(2)
        let t = app.webViews.textFields.firstMatch; if t.exists { t.tap(); sleep(2); t.typeText("kekkon") } else { say("MISSING field") }; sleep(1); shot("typing")
        tap("追加する"); sleep(9); shot("gem")
        let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.32)); c.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.36)), withVelocity: .fast, thenHoldForDuration: 0); sleep(1); shot("spin"); sleep(4); shot("rest")
        tap("えらぶ"); sleep(5); shot("pick"); tap("ルビー"); sleep(3); shot("ruby"); tap("香水瓶"); sleep(3); shot("bottles"); tap("ブルー"); sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); sleep(2); shot("bottle"); say("DONE")
    }
}
