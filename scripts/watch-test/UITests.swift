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
    /// 画面のその場所を押し、状態が変わるまでの秒数を測る（部品を探すと重いので、場所で押す）
    func waitState(_ what: String, _ ok: (String) -> Bool, _ max: Double = 40) { let t = Date(); while Date().timeIntervalSince(t) < max { if ok(state()) { say("\(what) after \(String(format: "%.1f", Date().timeIntervalSince(t)))s"); return }; usleep(150_000) }; say("\(what) NOT in \(Int(max))s :: \(state())") }
    /// 上のほうにある、その名前のボタン（下のバーの同じ名前は押さない）
    func tapUp(_ label: String) { let q = app.buttons.matching(NSPredicate(format: "label == %@", label)); for i in 0..<min(q.count, 6) { let b = q.element(boundBy: i); let f = b.frame; if f.midY < 760, f.midY > 60, f.width > 0 { b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); return } }; say("MISSING up \(label)") }
    func marks() -> String { (try? String(contentsOfFile: "/tmp/mu/marks.txt", encoding: .utf8)) ?? "" }
    /// 投稿者を押して、開いたか。押す前と後の記録も残す
    func face(_ what: String, _ go: () -> Void) {
        try? "".write(toFile: "/tmp/mu/marks.txt", atomically: true, encoding: .utf8); let t = Date(); go(); say("\(what): tap call took \(String(format: "%.1f", Date().timeIntervalSince(t)))s")
        waitState(what + " open", { $0.contains("path=[\"") }, 14); shot(what); say(marks())
    }
    /// 再生中に押す。だめなら、同じ動画のまま、もう一度・部品として・終わってからも試す
    func during(_ id: String, _ wait: Double, _ x: CGFloat, _ name: String) {
        play(id); waitState(name + " player", { $0.contains("cur=" + id) && $0.contains("shown=true") && $0.contains("detail=1") }); usleep(UInt32(wait * 1_000_000)); say("before " + String(state().prefix(330)))
        face(name) { p(x, 0.447).tap() }
        if !state().contains("path=[\"") { say("FAILED \(name)"); face(name + "-again") { p(x, 0.447).tap() } }
        if !state().contains("path=[\"") { face(name + "-element") { app.buttons.matching(NSPredicate(format: "label CONTAINS '登録者数'")).firstMatch.tap() } }
        if state().contains("path=[\"") { say("OK \(name)"); tapUp("もどる"); tapUp("戻る"); sleep(1); say("back " + String(state().prefix(60))) }
    }
    func testStory() {
        start(); sleep(10); go("ホーム", "tab=home"); if !state().contains("tab=home") { p(0.16, 0.913).tap(); sleep(3); say("by place " + String(state().contains("tab=home"))) }; sleep(4); try? "1".write(toFile: "/tmp/mu/story.txt", atomically: true, encoding: .utf8); sleep(4); shot("feed"); say(String(state().prefix(80)))
        let o = app.buttons["ストーリーを開く"]; if !o.waitForExistence(timeout: 8) { say("MISSING open") } else { o.tap() }; sleep(3); shot("story"); say(String(state().prefix(80)))
        let h = app.buttons["いいねする"]; say("heart \(h.exists) \(h.exists ? h.frame : .zero) hittable \(h.isHittable)"); if h.exists { h.tap() }; sleep(2); shot("liked"); say(String(state().prefix(80)))
        app.buttons["ストーリーを閉じる"].tap(); sleep(2); shot("closed"); say(String(state().prefix(80)))
        o.tap(); sleep(2); app.buttons["hibinav-back"].tap(); sleep(3); shot("back"); say(String(state().prefix(110)))
        go("動画", "tab=video"); shot("video")
    }
    func testFaceFake() {
        start(); sleep(8)
        during("aRIFzzr_Mi0", 4, 0.2, "play4"); during("rfscVS0vtbw", 0.2, 0.2, "play0"); during("aRIFzzr_Mi0", 2, 0.1, "icon2"); during("rfscVS0vtbw", 7, 0.2, "play7"); during("aRIFzzr_Mi0", 4, 0.45, "right4")
    }
    func testFaceReal() {
        start(); waitState("home", { $0.contains("home=ok") }); sleep(6); tap("見る"); waitState("player", { $0.contains("shown=true") && $0.contains("detail=1") })
        let f = app.buttons.matching(NSPredicate(format: "label CONTAINS '登録者数'")).firstMatch, y = f.exists ? f.frame.midY / app.frame.height : 0.447; say("face at \(y) " + String(state().prefix(300)))
        face("real") { p(0.2, y).tap() }; if !state().contains("path=[\"") { say("FAILED real"); face("real-again") { p(0.2, y).tap() } } else { say("OK real") }
        sleep(4); shot("channel")
    }
    func testChannel() {
        start(); sleep(8); play("aRIFzzr_Mi0"); waitState("player", { $0.contains("shown=true") && $0.contains("chapters=4") }); sleep(4); shot("player")
        p(0.2, 0.447).tap(); say("tapped"); waitState("channel path", { $0.contains("path=[\"") }); waitState("channel loaded", { $0.contains("c|UC_") }); sleep(2); shot("channel"); say(state())
        tapUp("動画"); sleep(8); shot("videos"); tapUp("人気の動画"); sleep(8); shot("popular")
        tapUp("ショート"); sleep(8); shot("shorts"); tapUp("再生リスト"); sleep(8); shot("lists"); tapUp("投稿"); sleep(8); shot("posts"); say(state())
        tapUp("このチャンネルを検索"); sleep(3); app.typeText("chrome\n"); sleep(9); shot("find")
        drag((0.0, 0.5), (0.8, 0.5)); sleep(3); shot("after"); say(state())
    }
    func testHistory() {
        start(); sleep(8); play("rfscVS0vtbw"); sleep(9); play("aRIFzzr_Mi0"); sleep(9); drag((0.5, 0.18), (0.5, 0.75)); sleep(2); shot("front"); tap("再生履歴"); sleep(5); tell("history"); shot("history")
        app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("zzz\n"); sleep(3); shot("none"); tap("消す"); sleep(1); any("メニュー：").tap(); sleep(1); shot("menu"); app.buttons["履歴から消す"].tap(); sleep(2); tell("removed"); shot("removed")
    }
    func testJump() {
        start(); sleep(8); play("rfscVS0vtbw"); sleep(26); tell("ended"); tap("チャプター"); sleep(3)
        let c = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Introduction' AND label CONTAINS '0:00'")).firstMatch
        if c.waitForExistence(timeout: 4) { c.tap(); usleep(700_000); say("chapter 0:00 :: \(state())"); shot("chapter0") } else { say("MISSING chapter0"); say(app.buttons.allElementsBoundByIndex.prefix(30).map(\.label).joined(separator: "|")) }
        sleep(18); drag((0.5, 0.36), (0.5, 0.98)); sleep(2); tell("ended again"); tap("もっと見る"); sleep(2); shot("more")
        let l = app.links.matching(NSPredicate(format: "label == '0:00'")).firstMatch
        for _ in 0..<4 where !(l.exists && l.isHittable) { p(0.5, 0.8).press(forDuration: 0.05, thenDragTo: p(0.5, 0.55)); sleep(1) }
        shot("links"); if l.exists && l.isHittable { l.tap(); usleep(700_000); say("link 0:00 :: \(state())"); shot("link0") } else { say("link not hittable \(l.exists)") }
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
extension MuUITests {
    func testFind() {
        start(); sleep(6); go("検索", "tab=search"); let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 6) { f.tap(); f.typeText("neko\n") }; usleep(2_200_000); shot("wait"); sleep(5); shot("find"); tell("find")
        for _ in 0..<4 { drag((0.9, 0.4), (0.1, 0.4)) }; sleep(2); shot("slid"); for _ in 0..<4 { drag((0.9, 0.4), (0.1, 0.4)) }; sleep(3); shot("slid-end"); app.swipeUp(); sleep(2); shot("down"); tell("end")
    }
}
extension MuUITests {
    func testYoi() {
        for (n, a) in [["yoi"]].enumerated() {
            app.launchArguments = a; app.launch(); for _ in 0..<160 where !FileManager.default.fileExists(atPath: "/tmp/mu/go.txt") { usleep(300_000) }
            for i in 0..<(n == 0 ? 26 : 14) { shot("yoi\(n)-\(i)"); usleep(n == 0 ? 700_000 : 1_700_000) }
            sleep(8); shot("yoi\(n)-end"); say("yoi alive=\(app.state == .runningForeground) \((try? String(contentsOfFile: "/tmp/mu/marks.txt", encoding: .utf8)) ?? "")"); app.terminate()
        }
    }
}
extension MuUITests {
    func testBar() {
        let fm = FileManager.default
        for (n, a) in [["yoi", "parts"], ["yoi", "parts", "white"]].enumerated() {
            try? fm.removeItem(atPath: "/tmp/mu/go.txt"); try? fm.removeItem(atPath: "/tmp/mu/up.txt")
            app.launchArguments = a; app.launch()
            for _ in 0..<160 where !fm.fileExists(atPath: "/tmp/mu/go.txt") { usleep(300_000) }
            if n == 0 { sleep(17); for i in 0..<12 { shot("fly-\(String(format: "%02d", i))"); usleep(500_000) } }
            for _ in 0..<200 where !fm.fileExists(atPath: "/tmp/mu/up.txt") { usleep(300_000) }
            for i in 0..<14 { shot("part\(n)-\(String(format: "%02d", i))"); sleep(2) }
            say("parts alive=\(app.state == .runningForeground)"); app.terminate()
        }
    }
}
