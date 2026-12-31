import XCTest
final class ShareUITests: XCTestCase {
    let app = XCUIApplication()
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/key/log.txt"), d = (s + "\n").data(using: .utf8)!; if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) } }
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/key/\(n).png")) }
    func el(_ l: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch }
    func tap(_ l: String, _ t: TimeInterval = 8) -> Bool { let e = el(l); guard e.waitForExistence(timeout: t) else { say("MISSING \(l)"); return false }; e.tap(); return true }
    func choose(_ n: String) -> Bool {
        sleep(6); shot(n + "-1list")
        let c = app.cells.matching(NSPredicate(format: "label == %@", "ShareUI")).firstMatch
        guard c.waitForExistence(timeout: 10) else { say("MISSING cell"); return false }
        c.tap(); return true
    }
    func testShare() {
        continueAfterFailure = true; app.launch(); sleep(3)
        _ = tap("share-url"); if choose("a") { sleep(12); shot("a-2sheet"); say("TREE " + app.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: ",")); _ = tap("デザイン"); _ = tap("# 冬"); sleep(1); shot("a-3picked"); let s = app.buttons.matching(NSPredicate(format: "label == %@", "保存")).firstMatch; if s.exists { s.tap() } else { say("MISSING save") }; sleep(3) } 
        say("A " + app.staticTexts["state"].label); shot("a-4done")
        app.terminate(); app.launch(); sleep(3)
        _ = tap("share-text"); if choose("b") { sleep(10); shot("b-2sheet"); if !tap("前と同じところへ") { let e = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "前と同じ")).firstMatch; if e.exists { e.tap() } }; sleep(3) }
        say("B " + app.staticTexts["state"].label); shot("b-3done")
    }
}
