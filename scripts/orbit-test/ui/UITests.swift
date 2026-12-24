import XCTest

final class OrbitUITests: XCTestCase {
    let app = XCUIApplication()
    static var n = 0

    func shot(_ name: String) {
        Self.n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/orbit-shots/\(String(format: "%02d", Self.n))-\(name).png"))
    }
    func say(_ s: String) {
        let u = URL(fileURLWithPath: "/tmp/orbit-shots/log.txt")
        let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8)
    }
    func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p(a.0, a.1).press(forDuration: 0.02, thenDragTo: p(b.0, b.1), withVelocity: 900, thenHoldForDuration: 0.02) }
    func has(_ label: String) -> Bool { app.buttons[label].firstMatch.waitForExistence(timeout: 2) }
    func tap(_ label: String) { let b = app.buttons[label].firstMatch; if b.waitForExistence(timeout: 4) { b.tap() } else { say("MISSING \(label)") } }
    /// 名前の一部で探す（下の説明まで読み上げに入る行）
    func row(_ part: String) { let b = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch; if b.waitForExistence(timeout: 4) { b.tap() } else { say("MISSING row \(part)") } }

    func start(_ wait: UInt32 = 12) { continueAfterFailure = true; app.launchArguments = []; app.launch(); if app.state != .runningForeground { app.activate() }; sleep(wait) }
    override func tearDown() { say("\(name) alive=\(app.state == .runningForeground)"); app.terminate() }

    func test1Scroll() {
        for mode in ["full"] {
            for way in ["swipe", "drag", "slow", "side"] {
                app.launchArguments = mode.split(separator: " ").map(String.init) + [way]; app.launch(); sleep(13)
                switch way {
                case "swipe": app.swipeUp()
                case "drag": drag((0.5, 0.7), (0.5, 0.3))
                case "slow": p(0.5, 0.7).press(forDuration: 0.12, thenDragTo: p(0.5, 0.35), withVelocity: 350, thenHoldForDuration: 0.1)
                default: drag((0.3, 0.5), (0.8, 0.5))
                }
                sleep(2)
                say("\(mode) \(way) alive=\(app.state == .runningForeground)")
                if way == "slow" && mode == "full" { shot("\(mode)-\(way)") }
                app.terminate()
            }
        }
    }

    func test2Bar() {
        start()
        drag((0.5, 0.935), (0.95, 0.935)); sleep(2); shot("prev-tab")
        drag((0.5, 0.935), (0.05, 0.935)); sleep(1); drag((0.5, 0.935), (0.05, 0.935)); sleep(2); shot("shelf")
        say("shelf plus=\(has("ブックマークを追加"))")
        p(0.07, 0.5).tap(); sleep(1)
        say("shelf closed=\(has("メニュー"))")
    }

    func test3Deck() {
        start()
        drag((0.5, 0.935), (0.5, 0.6)); sleep(2); shot("deck")
        if !app.buttons["新しいタブ"].exists {
            say("deck did not open on the first swipe"); sleep(4); say("deck after 6s=\(app.buttons["新しいタブ"].exists)")
            drag((0.3, 0.935), (0.3, 0.5)); sleep(2); shot("deck-again"); say("deck second=\(app.buttons["新しいタブ"].exists)")
            if !app.buttons["新しいタブ"].exists { tap("タブの一覧"); sleep(2); shot("deck-by-button") }
        }
        drag((0.3, 0.5), (0.8, 0.5)); sleep(1); shot("deck-moved")
        p(0.5, 0.5).tap(); sleep(2); shot("deck-picked")
        tap("タブの一覧"); sleep(2)
        drag((0.5, 0.55), (0.5, 0.1)); sleep(2); shot("deck-closed-one")
        tap("新しいタブ"); sleep(2); shot("start")
    }

    func test4Menu() {
        start()
        drag((0.5, 0.935), (0.95, 0.935)); sleep(3)
        tap("メニュー"); sleep(2); shot("menu")
        app.swipeUp(); sleep(1); shot("menu-large")
        app.swipeDown(); sleep(1)
        row("リーダーで読む"); sleep(3); shot("reader")
        tap("リーダーを閉じる"); sleep(1)
        say("reader closed=\(has("メニュー"))")
    }

    func test5Search() {
        start()
        tap("検索"); sleep(2); shot("search")
        let f = app.textFields.firstMatch
        if f.exists { if app.buttons["消去"].exists { app.buttons["消去"].tap() }; f.typeText("example.com\n") }
        sleep(5); shot("example")
        say("back button=\(has("戻る"))")
        drag((0.3, 0.5), (0.8, 0.5)); sleep(4); shot("swiped-back")
        say("after swipe back button=\(app.buttons["戻る"].exists)")
    }

    func test6Sidebar() {
        start()
        drag((0.005, 0.5), (0.7, 0.5)); sleep(2); shot("sidebar")
        p(0.95, 0.5).tap(); sleep(1)
        tap("メニュー"); sleep(2); app.swipeUp(); sleep(1); row("設定"); sleep(2); shot("settings")
        app.swipeUp(); sleep(1); shot("settings2")
        tap("完了"); sleep(1)
    }

    func go(_ args: [String], _ wait: UInt32 = 12) { app.launchArguments = args; app.launch(); sleep(wait) }
    var searching: Bool { app.textFields.firstMatch.exists }

    func test7Fixed() {
        for m in ["contain", "cover", "youtube", "x"] {
            go([m]); shot("fixed-\(m)")
            app.swipeUp(); sleep(2); shot("fixed-\(m)-scrolled")
            if m == "contain" || m == "cover" { for _ in 0..<5 { app.swipeUp(velocity: .fast) }; sleep(2); shot("fixed-\(m)-end") }
            app.terminate()
        }
    }

    func test8Slide() {
        for (n, dx, v) in [("tiny", 0.06, 60.0), ("short", 0.12, 150.0), ("slow", 0.2, 120.0), ("up", 0.0, 120.0)] as [(String, CGFloat, Double)] {
            for dir in [CGFloat(1), -1] {
                go([], 8)
                let up: CGFloat = n == "up" ? 0.05 : 0
                p(0.5, 0.935).press(forDuration: 0.05, thenDragTo: p(0.5 + dx * dir, 0.935 - up), withVelocity: XCUIGestureVelocity(CGFloat(v)), thenHoldForDuration: 0.05)
                sleep(1); say("slide \(n) \(dir) search opened=\(searching)")
                app.terminate()
            }
        }
        go([], 8); p(0.5, 0.935).tap(); sleep(2); say("tap search opened=\(searching)"); app.terminate()
        go([], 8); tap("メニュー"); sleep(2); say("tap menu opened=\(app.staticTexts["リーダーで読む"].exists || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "リーダーで読む")).firstMatch.exists)"); app.terminate()
    }

    func testURL() {
        go([]); p(0.5, 0.935).tap(); sleep(2); shot("bar-selected")
        let f = app.textFields.firstMatch; say("url before=\(f.value ?? "nil")")
        app.typeText("mount fuji"); sleep(1); say("typed over=\(f.value ?? "nil") (should be only the words)"); shot("bar-typed")
        app.typeText("\n"); sleep(7); say("bar closed=\(!app.textFields.firstMatch.exists)"); shot("bar-result")
        // 2回目：開いてから末尾を触れば、ふつうに直せる
        p(0.5, 0.935).tap(); sleep(2); app.textFields.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap(); sleep(1); app.typeText("zz"); sleep(1); say("edited=\(app.textFields.firstMatch.value ?? "nil") (should still hold the URL)"); shot("bar-edited"); app.terminate()
        go(["blank"]); p(0.5, 0.935).tap(); sleep(2); app.typeText("abc"); sleep(1); say("blank tab typed=\(app.textFields.firstMatch.value ?? "nil")"); app.terminate()
    }

    func test9Home() {
        go(["blank"]); shot("home")
        p(0.5, 0.4).tap(); sleep(2); say("home tap search opened=\(searching) (should be false)"); p(0.5, 0.85).tap(); sleep(2); say("hint tap search opened=\(searching)"); shot("home-search"); app.terminate()
        go([]); drag((0.5, 0.935), (0.05, 0.935)); sleep(2); if !has("ブックマークを追加") { drag((0.5, 0.935), (0.05, 0.935)); sleep(2) }; shot("bookmarks")
        tap("ブックマークを追加"); sleep(1); shot("bookmarks-add"); p(0.5, 0.3).tap(); sleep(1); app.terminate()
        go(["blank"]); drag((0.005, 0.5), (0.7, 0.5)); sleep(2); shot("space-1")
        tap("仕事"); sleep(2); shot("space-2"); tap("プライベート"); sleep(2); shot("space-3")
        p(0.95, 0.5).tap(); sleep(2); shot("home-private"); app.terminate()
        go(["blank", "light"]); shot("home-light"); app.terminate()
    }

    var player: Bool { app.buttons["小窓で見る"].firstMatch.exists }
    func playerY() -> Int { Int(app.buttons["小窓で見る"].firstMatch.frame.midY) }

    func testPlayer() {
        go(["blank", "player"], 9); say("player on home=\(player) y=\(playerY())"); shot("player-bottom")
        drag((0.3, 0.86), (0.3, 0.3)); sleep(2); say("dragged up y=\(playerY())"); shot("player-top")
        drag((0.3, 0.1), (0.3, 0.16)); sleep(2); say("small drag stays y=\(playerY())")
        drag((0.3, 0.1), (0.3, 0.7)); sleep(2); say("dragged down y=\(playerY())")
        say("still playing=\(app.buttons["一時停止"].firstMatch.exists)")
        drag((0.3, 0.86), (0.9, 0.86)); usleep(700_000); shot("player-flung"); sleep(1); say("flung away=\(!player)"); app.terminate()
        go(["blank", "player"], 9); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "隠す")).firstMatch.tap(); sleep(1); say("x hides=\(!player)"); app.terminate()
        go(["player"], 9); say("other page: player=\(player)"); shot("player-on-page"); app.terminate()
        go(["ownplayer"], 9); say("own page: player=\(player) (should be false)"); app.terminate()
        go(["blank", "player", "never"], 9); say("never: player=\(player) (should be false)"); app.terminate()
    }

    func testRipple() {
        go(["blank", "slowripple"], 9); p(0.55, 0.45).tap()
        for i in 0..<9 { shot("ripple-\(i)"); usleep(300_000) }
        say("ripple search opened=\(searching) (should be false)"); app.terminate()
    }

    func testIntro() {
        for look in ["dark", "light"] {
            app.launchArguments = ["intro", look]
            app.launch()
            usleep(3_700_000)
            for i in 0..<9 { shot("intro-\(look)-\(i)"); usleep(120_000) }
            for i in 0..<8 { shot("after-\(look)-\(i)"); usleep(700_000) }; say("bar after intro=\(has("検索")) hittable=\(app.buttons["検索"].firstMatch.isHittable)"); shot("start-\(look)")
            app.terminate()
        }
    }

    /// ローカルの遅いページ（10秒かけて届く）と、本物の YouTube
    func testLoad() {
        go(["slowpage"], 3)
        let b = app.descendants(matching: .any)["読み込み中"].firstMatch
        for i in 0..<6 { say("slow bar=\(b.exists) \(b.exists ? "\(b.value ?? "") \(b.frame)" : "")"); if i < 4 { shot("slow") }; usleep(600_000) }
        sleep(9); say("after bar=\(b.exists)"); shot("slow-done"); app.terminate()
        go(["youtube"], 2); for _ in 0..<3 { shot("yt"); usleep(200_000) }; sleep(6); say("yt after bar=\(b.exists)"); shot("yt-done"); app.terminate()
        go(["slowpage", "light"], 5); shot("slow-light"); app.terminate()
    }
}
