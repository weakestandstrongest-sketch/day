import XCTest
final class TechoUITests: XCTestCase {
    let app = XCUIApplication()
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/key/log.txt"), d = ("UI " + s + "\n").data(using: .utf8)!; if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) } }
    /// 写真は Mac の側で撮る（/tmp/key/want に名前を置くと、撮って消してくれる）
    func shot(_ n: String) { let w = "/tmp/key/want"; try? n.write(toFile: w, atomically: true, encoding: .utf8); let t = Date(); while FileManager.default.fileExists(atPath: w), Date().timeIntervalSince(t) < 40 { usleep(200_000) }; say("shot \(n) \(Int(Date().timeIntervalSince(t)))s") }
    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    func btn(_ l: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", l)).firstMatch }
    func tap(_ l: String) { let e = btn(l); if e.waitForExistence(timeout: 6) { e.tap() } else { say("MISSING " + l) } }
    func xTecho() {
        continueAfterFailure = true; app.launch(); sleep(9); shot("01"); say("size \(app.frame.size)")
        let fab = btn("追加"); guard fab.waitForExistence(timeout: 8) else { say("no fab"); return }
        let f = fab.frame; say("fab \(f)")
        // 長押し → 上の「やること」ですべらせて離す
        let a = at(f.midX, f.midY)
        a.press(forDuration: 0.5, thenDragTo: at(f.midX - 40, f.minY - 90), withVelocity: .slow, thenHoldForDuration: 0.4); sleep(2); shot("02")
        say("todo \(app.textFields.count) \(app.staticTexts["やることを追加"].exists)"); tap("閉じる"); sleep(2)
        // 長押しして、その場で離す：一覧が残る → ＋で閉じる
        a.press(forDuration: 0.6); sleep(1); shot("03"); a.tap(); sleep(1); shot("04")
        // ぽんと押す：予定
        a.tap(); sleep(2); shot("05"); tap("閉じる"); sleep(2)
        tap("タイムライン"); sleep(2); shot("06")
        at(200, 560).press(forDuration: 0.03, thenDragTo: at(200, 300)); sleep(2); shot("07")
        at(43, f.midY).tap(); sleep(2); shot("08")
        tap("日記"); sleep(2); shot("09"); tap("日記のレコードを開く"); sleep(3); shot("10")
        at(320, 330).press(forDuration: 0.03, thenDragTo: at(200, 470)); sleep(2); shot("11"); tap("閉じる"); sleep(2)
        tap("カレンダー"); sleep(2); tap("ほかのボタン"); sleep(1); shot("12"); at(60, 600).tap(); sleep(1)
        tap("カレンダーを5枚の板に分ける"); sleep(6); shot("13"); at(210, 420).press(forDuration: 0.03, thenDragTo: at(300, 360)); sleep(1); shot("14")
        say("done")
    }
    func testBoard() {
        continueAfterFailure = true; app.launch(); sleep(12); shot("20")
        at(377, 722).tap(); sleep(7); shot("21")
        at(210, 420).press(forDuration: 0.03, thenDragTo: at(320, 360)); sleep(2); shot("22")
        say("board done")
    }
    func testHeader() {
        continueAfterFailure = true; app.launch(); sleep(10)
        at(138, 788).tap(); sleep(2); at(200, 560).press(forDuration: 0.03, thenDragTo: at(200, 300)); sleep(2); shot("30")
        at(43, 789).tap(); sleep(2); at(217, 788).tap(); sleep(2); shot("31"); at(377, 722).tap(); sleep(2); shot("32")
    }
}
