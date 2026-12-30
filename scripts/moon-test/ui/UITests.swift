import XCTest

final class MoonUITests: XCTestCase {
    let app = XCUIApplication(); static var n = 10
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/moon/log.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
    func shot(_ name: String) { Self.n += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/moon/\(Self.n)-\(name).png")); say("\(name) buttons \(app.webViews.buttons.allElementsBoundByIndex.prefix(14).map(\.label))") }
    func b(_ l: String) -> XCUIElement { app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", l)).firstMatch }
    func tap(_ l: String, then n: String = "") {
        let e = b(l); guard e.waitForExistence(timeout: 20) else { say("MISSING \(l)"); return }
        for i in 1...3 { let f = e.frame; at(f.midX, f.midY).tap(); if n.isEmpty { sleep(3); return }; if b(n).waitForExistence(timeout: 12) { say("tap \(l) ok \(i)"); sleep(1); return } }; say("NO EFFECT \(l) \(e.frame)")
    }
    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    func testPin() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-hibi.drive.notiles", "YES"]; app.launch(); say("ready \(b("どこへ行く").waitForExistence(timeout: 90))"); sleep(12); shot("open"); tap("どこへ行く", then: "地図にピンを刺して"); shot("first"); tap("地図にピンを刺して"); sleep(2)
        for i in 1...3 { at(130, 330).press(forDuration: 1.2); if b("ピン").waitForExistence(timeout: 12) { say("held \(i)"); break } }; shot("held")
        tap("ピン留め"); sleep(2); shot("register"); for f in app.webViews.textFields.allElementsBoundByIndex { say("field \(f.label) = \(f.value ?? "-")") }
        tap("職場"); tap("決定"); shot("pinned"); tap("閉じる"); sleep(3); shot("map")
        let p = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '職場'")); say("marks \(p.allElementsBoundByIndex.prefix(5).map { "\($0.elementType.rawValue) \($0.label) \($0.frame)" })")
        if p.firstMatch.exists { let f = p.firstMatch.frame; at(f.midX, f.midY).tap(); sleep(3); shot("tapped"); tap("閉じる") }
        tap("どこへ行く"); shot("list"); tap("地図にピンを刺して"); sleep(1); shot("hint")
        app.terminate(); app.launch(); _ = b("どこへ行く").waitForExistence(timeout: 90); sleep(12)
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '職場'")).firstMatch
        if q.exists { let f = q.frame; at(f.midX, f.midY).tap(); sleep(3); tap("経路"); sleep(7); shot("routes"); tap("案内を始める"); sleep(6); shot("nav"); tap("音声の案内", then: "ためしに聞く"); shot("voice"); say("voices \(app.webViews.staticTexts.allElementsBoundByIndex.prefix(20).map(\.label))"); tap("ためしに聞く"); sleep(20); say("made \((try? String(contentsOfFile: "/tmp/moon/sound.txt", encoding: .utf8)) ?? "none")"); tap("完了"); sleep(2); shot("navagain") }
        shot("again"); say("still \(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '職場'")).firstMatch.exists)"); say("DONE")
    }
}
