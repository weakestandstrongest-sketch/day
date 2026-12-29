import XCTest

final class MuUITests: XCTestCase {
    let app = XCUIApplication()
    static var n = 0
    func shot(_ name: String) { Self.n += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/mu/\(String(format: "%02d", Self.n))-\(name).png")) }
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/mu/log.txt"); let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
    func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p(a.0, a.1).press(forDuration: 0.03, thenDragTo: p(b.0, b.1), withVelocity: 900, thenHoldForDuration: 0.02) }
    func tell(_ s: String) { sleep(1); say("\(s) :: \((try? String(contentsOfFile: "/tmp/mu/state.txt", encoding: .utf8)) ?? "")") }
    @discardableResult func tap(_ label: String) -> Bool {
        let q = app.buttons.matching(NSPredicate(format: "label == %@", label))
        guard q.firstMatch.waitForExistence(timeout: 6) else { say("MISSING \(label)"); return false }
        for i in 0..<min(q.count, 6) { let b = q.element(boundBy: i); if b.isHittable { b.tap(); return true } }
        say("NOT HITTABLE \(label)"); return false
    }
    func start() { continueAfterFailure = true; app.launch(); sleep(6); tell("music"); if state().contains("watch=true") { return }; for n in 1...3 { drag((0.0, 0.45), (0.85, 0.45)); sleep(3); if ((try? String(contentsOfFile: "/tmp/mu/state.txt", encoding: .utf8)) ?? "").contains("watch=true") { if n > 1 { say("EDGE took \(n)") }; break } }; tell("opened by edge") }
    override func tearDown() { say("\(name) alive=\(app.state == .runningForeground)"); app.terminate() }

    func testCopy() {
        continueAfterFailure = true; app.launchArguments = ["-yoi"]; app.launch(); sleep(14); shot("page")
        let glass = app.buttons.matching(NSPredicate(format: "label CONTAINS '検索'")).firstMatch
        for b in app.buttons.allElementsBoundByIndex.prefix(30) { say("btn \(b.label) \(b.frame)") }
        if glass.exists { glass.tap() } else { p(0.6, 0.92).tap() }
        sleep(4); shot("open")
        let f = app.textFields.firstMatch
        func value() -> String { "\(f.value ?? "")" }
        func menu() -> String { app.menuItems.allElementsBoundByIndex.map(\.label).joined(separator: "/") }
        guard f.waitForExistence(timeout: 5) else { say("NO FIELD"); return }
        say("value \(value()) menu=\(menu())")
        f.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(2); shot("tap1"); say("tap1 menu=\(menu())")
        let copy = app.menuItems.matching(NSPredicate(format: "label == 'コピー' OR label == 'Copy'")).firstMatch
        if copy.exists { copy.tap(); sleep(1); say("menu copy ok") }
        f.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(2); shot("tap2"); say("tap2 menu=\(menu())")
        f.typeText("X"); sleep(1); say("caret: \(value())"); shot("typed")
        let c = app.buttons["yoi.copy"]; say("copy button \(c.exists) \(c.frame)"); if c.exists { c.tap(); usleep(500_000); shot("copied"); tell("copied") }
        app.buttons["消去"].tap(); sleep(1); say("cleared: \(value())"); shot("cleared")
        let q = app.descendants(matching: .any)["yoi.paste"]; say("paste button \(q.exists) \(q.frame)"); if q.exists { q.tap(); sleep(2); say("pasted: \(value())"); shot("pasted"); say("alerts \(app.alerts.count)") }
        XCUIDevice.shared.appearance = .light; sleep(2); shot("light")
    }

    func testVideo() {
        start(); sleep(12); tell("front"); shot("front"); app.swipeUp(); sleep(4); shot("front-down"); app.swipeUp(); app.swipeUp(); sleep(4); shot("front-more"); tell("rows")
        p(0.5, 0.0).tap(); tap("野球"); sleep(5); shot("genre"); app.swipeUp(); sleep(2); shot("genre-down"); app.swipeUp(); app.swipeUp(); app.swipeUp(); sleep(4); tell("genre more"); tap("音楽"); sleep(4)
        for _ in 0..<4 { drag((0.8, 0.1), (0.2, 0.1)) }
        if tap("ジャンルを足す") { sleep(1); let f = app.alerts.textFields.firstMatch; if f.waitForExistence(timeout: 3) { f.typeText("ギター") }; app.alerts.buttons["足す"].tap(); sleep(6); shot("added"); tell("added") }
        tap("再生"); sleep(9); tell("playing"); shot("player"); p(0.5, 0.15).tap(); sleep(1); shot("controls"); tap("一時停止"); tell("paused"); tap("再生"); tell("resumed"); tap("コメント"); sleep(5); shot("comments"); drag((0.5, 0.52), (0.5, 0.98)); sleep(2)
        app.swipeUp(); sleep(2); shot("player-down"); app.swipeDown(); sleep(1)
        drag((0.5, 0.18), (0.5, 0.75)); sleep(2); tell("mini"); shot("mini"); tap("ホーム"); sleep(3); shot("mini-home"); tap("動画"); sleep(1); tap("閉じる"); sleep(1); tell("closed"); shot("closed")
        drag((1.0, 0.45), (0.1, 0.45)); sleep(2); tell("back to music"); shot("music")
        drag((0.0, 0.45), (0.85, 0.45)); sleep(2); tell("again"); drag((1.0, 0.45), (0.1, 0.45)); sleep(2); drag((1.0, 0.45), (0.1, 0.45)); sleep(2); tell("all closed")
    }

    func state() -> String { (try? String(contentsOfFile: "/tmp/mu/state.txt", encoding: .utf8)) ?? "" }
    /// タブを押して、ほんとうに切りかわったかまで見る。落ちた回数を残す
    @discardableResult func go(_ label: String, _ want: String) -> Int {
        for n in 1...4 {
            let b = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            guard b.waitForExistence(timeout: 6) else { say("MISSING \(label)"); return 0 }
            let r = b.frame, hit = b.isHittable; b.tap(); sleep(3)
            if state().contains(want) { say("GO \(label) try \(n) hit=\(hit) \(r)"); return n }
            say("LOST \(label) try \(n) hit=\(hit) \(r)")
        }
        return 0
    }
    /// 開いた直後から何度も切りかえて、押しても効かないことがあるかを数える
    func testTabs() {
        start()
        for _ in 0..<6 { go("短い動画", "tab=short"); go("動画", "tab=video"); go("検索", "tab=search"); go("動画", "tab=video") }
        tell("tabs"); shot("tabs")
    }

    func testShort() {
        start(); sleep(8); go("短い動画", "tab=short"); sleep(12); tell("short"); shot("short"); app.swipeUp(); sleep(6); tell("short 2"); shot("short2"); app.swipeUp(); sleep(6); app.swipeUp(); sleep(6); tell("short 4"); sleep(12); tell("loops"); p(0.5, 0.4).tap(); tell("short paused"); shot("short-paused"); p(0.5, 0.4).tap(); tell("short resumed")
        tap("コメント"); sleep(5); shot("short-comments"); drag((0.5, 0.52), (0.5, 0.98)); sleep(2); tap("リール"); sleep(9); tell("reels"); shot("reels"); tap("ショート"); sleep(4); tell("back to short")
        tap("動画"); sleep(2); tell("left short")
    }

    func testSites() {
        start(); tap("ホーム"); sleep(12); shot("instagram"); tap("X"); sleep(12); shot("x"); tap("Threads"); sleep(12); shot("threads"); tap("メニュー"); sleep(1); shot("menu"); p(0.5, 0.8).tap(); sleep(1); tap("メッセージ"); sleep(10); shot("dm")
        tap("検索"); sleep(3); shot("search"); let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 5) { f.tap(); f.typeText("neko"); sleep(3); shot("suggest"); f.typeText("\n") }; sleep(6); tell("results"); shot("results"); tap("X で探す"); sleep(8); shot("x-search"); tell("end")
    }
}

extension MuUITests {
    func testFit() { start(); sleep(6); go("短い動画", "tab=short"); sleep(14); tell("short"); shot("short"); tap("コメント"); sleep(6); shot("short-talk"); drag((0.5, 0.42), (0.5, 0.98)); sleep(2); app.swipeUp(); sleep(7); shot("short2"); tap("リール"); sleep(9); shot("reels"); sleep(5); shot("reels-later"); tap("ショート"); sleep(4); tell("back"); shot("back") }
    func testFit2() { testFit() }
    func testTalk() {
        start(); sleep(12); tap("再生"); sleep(10); tell("playing"); tap("コメント"); sleep(7); shot("talk"); app.swipeUp(); sleep(2); shot("talk-scrolled"); p(0.5, 0.18).tap(); sleep(1); shot("talk-tapped")
    }
    func chip(_ t: String) -> XCUIElement { app.buttons[t].firstMatch }
    func pull(_ a: String, _ b: String, _ dx: CGFloat, _ name: String) {
        guard chip(a).exists, chip(b).exists else { return say("MISSING chip \(a) \(b)") }
        chip(a).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.8, thenDragTo: chip(b).coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5)), withVelocity: 160, thenHoldForDuration: 0.6); sleep(2); tell(name); shot(name)
    }
    func testChips() {
        start(); sleep(12); tell("before"); shot("chips"); pull("音楽", "野球", 0.8, "right two"); pull("野球", "すべて", 0.5, "野球 to front (すべて stays first)")
        let x = chip("ゲーム").frame.midX; p(0.8, 0.075).press(forDuration: 0.02, thenDragTo: p(0.3, 0.075)); sleep(2); say("row scrolled=\(abs(chip("ゲーム").frame.midX - x) > 40)"); p(0.3, 0.075).press(forDuration: 0.02, thenDragTo: p(0.9, 0.075)); sleep(2)
        chip("ニュース").tap(); sleep(5); say("tap selects=\(chip("ニュース").isSelected)"); shot("tapped"); chip("ニュース").press(forDuration: 1); sleep(1); say("held only, order below should not change"); tell("held")
        app.terminate(); app.launch(); sleep(14); tell("reopened")
    }
}

extension MuUITests {
    func play(_ id: String) { try? id.write(toFile: "/tmp/mu/do.txt", atomically: true, encoding: .utf8) }
    func any(_ begins: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", begins)).firstMatch }
    func testChannel() {
        start(); sleep(8); play("aRIFzzr_Mi0"); sleep(12); tell("playing"); shot("player")
        let face = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Google for Developers")).firstMatch
        if face.waitForExistence(timeout: 5) { face.tap() } else { say("MISSING face") }
        sleep(8); tell("channel"); shot("channel"); tap("動画"); sleep(6); shot("videos"); tell("videos"); tap("人気の動画"); sleep(6); shot("popular"); app.swipeUp(); app.swipeUp(); sleep(3); shot("popular-down"); tell("popular")
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        tap("ショート"); sleep(6); shot("shorts"); tell("shorts"); p(0.17, 0.72).tap(); sleep(6); tell("one short"); shot("short"); tap("もどる"); sleep(3); tell("back to channel"); shot("back")
        for t in ["再生リスト", "投稿"] { app.scrollViews.element(boundBy: 0).exists ? () : (); tap(t); sleep(6); shot(t == "投稿" ? "posts" : "lists"); tell(t) }
        tap("このチャンネルを検索"); sleep(1); app.textFields.firstMatch.typeText("chrome\n"); sleep(7); shot("find"); tell("find")
        drag((0.0, 0.5), (0.8, 0.5)); sleep(2); tell("edge back"); shot("after")
    }
    func testHistory() {
        start(); sleep(8); play("rfscVS0vtbw"); sleep(9); play("aRIFzzr_Mi0"); sleep(9); drag((0.5, 0.18), (0.5, 0.75)); sleep(2); shot("front"); tap("再生履歴"); sleep(5); tell("history"); shot("history")
        app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("zzz\n"); sleep(3); shot("none"); tap("消す"); sleep(1); any("メニュー：").tap(); sleep(1); shot("menu"); app.buttons["履歴から消す"].tap(); sleep(2); tell("removed"); shot("removed")
    }
    func testTalk2() {
        start(); sleep(8); play("rfscVS0vtbw"); sleep(14); tell("playing"); shot("player"); tap("チャプター"); sleep(3); shot("chapters"); app.swipeUp(); sleep(1); shot("chapters-moved"); tap("動画に合わせる"); sleep(1); p(0.5, 0.62).tap(); sleep(2); tell("jumped"); shot("jumped")
        drag((0.5, 0.36), (0.5, 0.98)); sleep(2); tap("コメント"); sleep(8); shot("talk"); let r = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "返信")).firstMatch
        if r.waitForExistence(timeout: 4) { say("reply button \(r.label)"); r.tap(); sleep(6); shot("replies"); app.swipeUp(); sleep(1); shot("replies-down") } else { say("MISSING replies") }
        let l = app.links.firstMatch; if l.exists { say("link \(l.label)"); l.tap(); sleep(2); tell("link jumped") } else { say("no time link here") }
    }
}
extension MuUITests {
    func testLook() {
        start(); sleep(14); tell("deck"); shot("deck"); p(0.86, 0.6).tap(); sleep(3); shot("deck-next"); let y: CGFloat = 0.62; drag((0.85, y), (0.1, y)); sleep(3); shot("deck-swiped")
        tap("新作"); sleep(4); shot("fresh"); app.swipeUp(); sleep(2); shot("fresh-down"); tap("すべて"); sleep(2)
        tap("一覧の形にする"); sleep(4); shot("feed"); app.swipeUp(); sleep(3); shot("feed-down"); app.swipeUp(); app.swipeUp(); app.swipeUp(); sleep(4); tell("feed more"); tap("片手の形にする"); sleep(3)
        tap("見る"); sleep(9); tell("playing"); drag((0.5, 0.18), (0.5, 0.75)); sleep(2); shot("mini"); tap("つづき"); sleep(2); shot("going"); tap("再生履歴"); sleep(3); shot("history"); tell("end")
    }
}
