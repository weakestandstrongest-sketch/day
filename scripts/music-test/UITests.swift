import XCTest

final class MuUITests: XCTestCase {
    let app = XCUIApplication()
    static var n = 0
    func shot(_ name: String) { Self.n += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/mu/\(String(format: "%02d", Self.n))-\(name).png")) }
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/mu/log.txt"); let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
    func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p(a.0, a.1).press(forDuration: 0.03, thenDragTo: p(b.0, b.1), withVelocity: 900, thenHoldForDuration: 0.02) }
    func state() -> [String] { ((try? String(contentsOfFile: "/tmp/mu/state.txt", encoding: .utf8)) ?? "").components(separatedBy: "|") }
    func tell(_ s: String) { sleep(1); say("\(s) :: \(state().joined(separator: "|"))") }
    @discardableResult func tap(_ label: String, _ i: Int = 0) -> Bool { let q = app.buttons.matching(NSPredicate(format: "label == %@", label)); let b = q.element(boundBy: i); if b.waitForExistence(timeout: 5) { if b.isHittable { b.tap(); return true }; for k in 0..<q.count where q.element(boundBy: k).isHittable { q.element(boundBy: k).tap(); return true } }; say("MISSING \(label)"); return false }
    func go(_ a: [String]) { continueAfterFailure = true; app.launchArguments = a; app.launch(); sleep(14) }
    override func tearDown() { say("\(name) alive=\(app.state == .runningForeground)"); app.terminate() }

    func search(_ word: String) { tap("検索"); sleep(1); let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 5) { f.tap(); f.typeText(word + "\n") }; sleep(5) }

    func test0Dump() { continueAfterFailure = true; app.launchArguments = ["dump"]; app.launch(); for _ in 0..<45 { sleep(2); if ((try? String(contentsOfFile: "/tmp/mu/log.txt", encoding: .utf8)) ?? "").contains("DONE") { break } } }

    func test1Look() {
        go(["mock"]); sleep(4); shot("home"); app.swipeUp(); sleep(2); shot("home-down"); app.swipeUp(); app.swipeUp(); sleep(3); shot("home-more")
        app.swipeDown(); sleep(1); tap("見つける"); sleep(4); shot("explore"); app.swipeUp(); sleep(2); shot("explore-down"); app.swipeDown()
        tap("ライブラリ"); sleep(1); shot("library"); tap("アカウント"); sleep(2); shot("account"); app.terminate()
    }

    func test2Play() {
        go(["mock"]); search("indigo la End"); shot("search")
        // いちばん上の「曲」の行
        let rows = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "のメニュー")); say("song rows \(rows.count)")
        if rows.count > 0 { let y = rows.element(boundBy: 0).frame.midY; app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: y)).tap() }
        sleep(6); tell("started"); shot("mini")
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "再生画面を開く")).firstMatch; if mini.exists { mini.tap() } else { say("MISSING mini") }
        sleep(3); shot("player"); tell("player")
        let a = state(); tap("一時停止"); tell("paused"); let b = state(); sleep(2); tell("still paused"); say("pause ok=\(b.count > 3 && b[1] == "false") from \(a.first ?? "")"); tap("再生"); tell("resumed")
        tap("次の曲"); sleep(3); tell("next"); let c = state(); sleep(17); tell("after end (index should go up from \(c.count > 5 ? c[5] : "?"))")
        tap("歌詞"); sleep(3); shot("lyrics"); tell("lyrics"); sleep(5); shot("lyrics-quiet"); p(0.5, 0.5).tap(); sleep(1); tap("再生キュー"); sleep(2); shot("queue"); tell("queue")
        tap("リピート"); tap("リピート"); let d = state(); sleep(17); tell("repeat one (index should stay \(d.count > 5 ? d[5] : "?"))"); tap("リピート")
        tap("シャッフル"); tell("shuffled"); tap("再生キュー"); sleep(1)
        drag((0.5, 0.2), (0.5, 0.8)); sleep(2); say("player closed=\(app.buttons["ホーム"].firstMatch.isHittable)"); shot("closed")
        // ホーム画面に出ても、次の曲へ進むか
        let e = state(); XCUIDevice.shared.press(.home); sleep(32); app.activate(); sleep(1); tell("after 32s in background (index was \(e.count > 5 ? e[5] : "?"))"); app.terminate()
    }

    func test3Detail() {
        go(["mock"]); search("indigo la End"); 
        tap("アーティスト"); sleep(4); shot("artists"); p(0.4, 0.36).tap(); sleep(6); shot("artist"); app.swipeUp(); sleep(2); shot("artist-down")
        tap("検索"); sleep(2); tap("アルバム"); sleep(4); shot("albums"); p(0.4, 0.36).tap(); sleep(6); shot("album"); tap("お気に入り"); tap("再生"); sleep(6); tell("album play"); shot("album-playing"); app.swipeUp(); sleep(2); shot("album-down")
        app.swipeDown(); sleep(1); drag((0.01, 0.5), (0.8, 0.5)); sleep(2); shot("back"); tap("ライブラリ"); sleep(2); shot("library-kept"); tap("履歴"); sleep(2); shot("history")
    }

    func openMini() { let m = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "再生画面を開く")).firstMatch; if m.waitForExistence(timeout: 5) { m.tap() } else { say("MISSING mini") }; sleep(2) }
    func firstRow() { let rows = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "のメニュー")); if rows.count > 0 { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: rows.element(boundBy: 0).frame.midY)).tap() } else { say("MISSING rows") }; sleep(6) }

    func playingFilm() { for _ in 0..<40 { let s = state(); if s.count > 13, s[1] == "true", (Int(s[3]) ?? 0) >= 2, s[13].contains("true") { return }; usleep(500_000) }; say("MISSING film playing \(state())") }
    func test4Video() {
        go(["mock", "hist"]); search("indigo la End"); tap("動画"); sleep(4); firstRow(); openMini(); playingFilm()
        p(0.5, 0.39).tap(); usleep(500_000); p(0.935, 0.487).tap(); sleep(3); say("FULL"); let x = app.buttons["Close"].firstMatch; if !x.exists { p(0.5, 0.25).tap(); sleep(1) }; say("CLOSE \(x.exists)"); if x.exists { x.tap() }; sleep(5); tell("back from full (should be playing)"); shot("full-back"); app.terminate()
    }
    func test6Back() {
        go(["mock", "hist"]); search("indigo la End"); tap("動画"); sleep(4); firstRow(); openMini(); playingFilm(); say("HOME"); XCUIDevice.shared.press(.home); sleep(36); say("BACK"); app.activate(); sleep(3); tell("after background"); shot("after")
    }
    func test5Pair() {
        go(["mock"]); search("indigo la End 夏夜のマジック"); tap("曲"); sleep(4); firstRow(); openMini(); sleep(4); tell("song"); shot("song-pair"); tap("動画"); sleep(4); tell("to video"); shot("pair-film"); tap("曲だけ"); sleep(4); tell("to song"); app.terminate()
    }
    func test7Lyr() { continueAfterFailure = true; app.launchArguments = ["lyr", "mock"]; app.launch(); for _ in 0..<110 { sleep(2); if ((try? String(contentsOfFile: "/tmp/mu/log.txt", encoding: .utf8)) ?? "").contains("DONE") { break } } }
    func test8Fix() {
        go(["mock"]); search("アイドル YOASOBI"); tap("曲"); sleep(4); firstRow(); openMini(); sleep(4); tap("歌詞"); sleep(3); shot("lyrics")
        tap("メニュー"); sleep(2); shot("menu"); tap("歌詞がちがうとき"); sleep(5); shot("fix"); sleep(14)
        tap("この曲では歌詞を出さない"); sleep(8); shot("next-kept"); tap("前の曲"); sleep(5); shot("none"); tap("前の曲"); sleep(5); shot("none2"); tap("自分で探す"); sleep(5); app.swipeUp(); sleep(1); shot("fix-list"); p(0.4, 0.5).tap(); sleep(2); shot("picked")
    }
    func test9Add() {
        go(["mock", "lists"]); search("Misty Erroll Garner"); tap("曲"); sleep(4); firstRow(); openMini(); sleep(3)
        if !app.buttons["メニュー"].exists { say("TREE " + String(app.debugDescription.replacingOccurrences(of: "\n", with: " / ").prefix(9000))) }
        tap("メニュー"); sleep(2); shot("menu"); tap("プレイリストに追加"); sleep(3); shot("lists")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "作業用")).firstMatch.tap(); sleep(2); shot("failed"); tap("OK"); sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "jazz")).firstMatch.tap(); usleep(1_600_000); shot("added"); sleep(3)
        tap("メニュー"); sleep(1); tap("プレイリストに追加"); sleep(3); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "朝に聴く")).firstMatch.tap(); sleep(1); shot("ask-remove"); tap("外す"); usleep(1_600_000); shot("sheet-removed"); sleep(3)
        tap("メニュー"); sleep(1); tap("プレイリストに追加"); sleep(3); tap("新しいプレイリスト"); sleep(1); app.typeText("night"); shot("naming"); tap("作って追加"); usleep(1_600_000); shot("created"); app.terminate()
        go(["mock"]); search("Misty Erroll Garner"); tap("曲"); sleep(4); firstRow(); openMini(); tap("メニュー"); sleep(1); tap("プレイリストに追加"); sleep(3); shot("login"); tap("ログインする"); sleep(3); shot("account")
    }
    func testOwn() {
        go(["mock", "lists"]); tap("ライブラリ"); sleep(2); tap("プレイリスト"); sleep(3); shot("playlists"); app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "jazz")).firstMatch.tap(); sleep(3); shot("jazz")
        tap("Misty のメニュー", 1); sleep(2); shot("row-menu"); tap("このプレイリストから外す"); usleep(1_700_000); shot("row-removed"); say("rows left \(app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "のメニュー")).count) (want 2)")
    }

    func log() -> String { (try? String(contentsOfFile: "/tmp/mu/log.txt", encoding: .utf8)) ?? "" }
    func testAssist() {
        go(["mock", "lists", "assist"]); let b = app.descendants(matching: .any)["hibi-assist"]; say("ball \(b.exists) \(b.frame)"); shot("ball-idle")
        b.tap(); usleep(900_000); shot("menu"); say("cells \(["home", "yoi", "camera", "fbset"].map { app.buttons["hibi-assist-\($0)"].frame })")
        app.buttons["hibi-assist-yoi"].tap(); sleep(1); say("picked yoi \(log().contains("PICK yoi"))"); shot("closed")
        b.tap(); sleep(1); p(0.5, 0.2).tap(); sleep(1); say("outside closes \(!app.buttons["hibi-assist-home"].isHittable) ball \(b.exists)"); shot("closed-2"); if !b.exists { say("TREE " + String(app.debugDescription.replacingOccurrences(of: "\n", with: " / ").prefix(9000))) }; sleep(2); say("later \(b.exists)")
        b.press(forDuration: 0.9); sleep(1); say("long home \(log().contains("PICK home"))")
        let from = b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); from.press(forDuration: 0.05, thenDragTo: p(0.3, 0.2), withVelocity: 900, thenHoldForDuration: 0.02); sleep(2); say("moved \(b.frame)"); shot("moved")
        tap("検索"); sleep(1); let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 5) { f.tap() }; sleep(2); b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: p(0.9, 0.95)); sleep(2); say("keyboard \(b.frame) key \(app.keyboards.firstMatch.frame)"); shot("keyboard"); app.terminate()
        go(["mock", "lists", "assist", "few"]); say("kept place \(b.frame)"); b.tap(); sleep(1); shot("few"); p(0.5, 0.2).tap(); sleep(1); b.doubleTap(); sleep(1); say("double back \(log().contains("PICK back"))")
    }
    func testDrag() {
        go(["mock", "lists", "assist"]); let b = app.descendants(matching: .any)["hibi-assist"]
        func mid() -> XCUICoordinate { let f = b.frame; return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)) }
        mid().press(forDuration: 0.05, thenDragTo: p(0.3, 0.3)); sleep(2); say("slow left \(b.frame)"); shot("left")
        mid().press(forDuration: 0.05, thenDragTo: p(0.8, 0.5)); sleep(2); say("slow right \(b.frame)")
        mid().press(forDuration: 0.05, thenDragTo: p(0.3, 0.2), withVelocity: 900, thenHoldForDuration: 0.02); sleep(2); say("fast left \(b.frame)")
        mid().press(forDuration: 0.05, thenDragTo: p(0.7, 0.6), withVelocity: 900, thenHoldForDuration: 0.02); sleep(2); say("fast right \(b.frame)")
        mid().press(forDuration: 0.01, thenDragTo: p(0.6, 0.6), withVelocity: 1500, thenHoldForDuration: 0); sleep(2); say("flick left \(b.frame)"); say("picks \(log().components(separatedBy: "PICK").count - 1)")
        b.swipeLeft(velocity: .fast); sleep(2); say("swipe \(b.frame)")
    }
    func testHeart() {
        go(["mock", "lists"]); tap("ライブラリ"); sleep(2); tap("プレイリスト"); sleep(3); app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "jazz")).firstMatch.tap(); sleep(3); shot("hearts-1")
        tap("Misty のメニュー"); sleep(2); tap("お気に入りに追加"); sleep(2); shot("hearts-2"); tap("Autumn Leaves のメニュー"); sleep(2); shot("heart-menu"); tap("お気に入りから外す"); sleep(2); shot("hearts-3")
    }
    func testRecord() {
        go(["mock"]); search("indigo la End"); tap("アルバム"); sleep(4); shot("albums"); p(0.4, 0.36).tap(); sleep(6); tap("お気に入り"); tap("再生"); sleep(5)
        tap("検索"); sleep(2); app.swipeDown(); let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 5) { f.tap(); f.typeText(" Vaundy\n") }; sleep(5); tap("曲"); sleep(4); firstRow(); sleep(6); openMini(); tell("song"); shot("cover")
        tap("レコード"); sleep(20); shot("record"); tell("record")
        let a = state(); tap("一時停止"); sleep(2); tell("paused, was \(a.first ?? "")"); shot("paused"); tap("再生"); sleep(2); tell("resumed")
        p(0.97, 0.3).tap(); sleep(3); shot("other"); tell("picked other"); tap("このアルバムをかける"); sleep(9); tell("album played"); shot("other-playing")
        p(0.6, 0.75).press(forDuration: 0.05, thenDragTo: p(0.15, 0.86)); sleep(1); say("still open \(app.buttons["次の曲"].firstMatch.isHittable)"); shot("water")
    }
    func testRecord2() {
        app.launchArguments = ["mock"]; app.launch(); sleep(75); app.terminate(); sleep(5)   // 1回目は、試験用の機械の準備で遅い
        go(["mock"]); search("indigo la End"); if !app.buttons["曲"].waitForExistence(timeout: 25) { tap("検索を消す"); app.terminate(); go(["mock"]); search("indigo la End") }; tap("曲"); sleep(4); firstRow(); sleep(6); openMini(); tap("レコード"); sleep(20)
        tap("盤を大きくする"); sleep(5); shot("big"); sleep(4); shot("big-2"); XCUIDevice.shared.orientation = .landscapeLeft; sleep(5); shot("big-wide"); XCUIDevice.shared.orientation = .portrait; sleep(3)
        tap("再生画面を閉じる"); sleep(2); app.terminate(); go(["mock", "keep"]); tap("ライブラリ"); sleep(2); tap("レコード棚"); sleep(8); shot("kept-big"); tap("棚を出す"); sleep(4); shot("shelf"); tell("end")
    }
}

extension MuUITests {
    func testHkMusic() {
        app.launchArguments = ["mock", "hk"]; app.launch(); sleep(60); shot("home"); app.swipeUp(); sleep(2); shot("home-down")
        tap("ライブラリ"); sleep(2); shot("library"); search("indigo la End"); if !app.buttons["アルバム"].waitForExistence(timeout: 30) { shot("search-slow"); tap("検索を消す"); search("indigo la End"); sleep(15) }; shot("search"); tap("アルバム"); sleep(8); p(0.4, 0.36).tap(); sleep(10); shot("album"); tap("再生"); sleep(8); openMini(); sleep(2); shot("player")
    }
    func testHkYoi() {
        app.launchArguments = ["yoi"]; app.launch(); for i in 0..<14 { shot("intro-\(i)"); usleep(400_000) }; sleep(12); shot("yoi-dark"); p(0.5, 0.5).tap(); sleep(3); shot("yoi-bar"); app.terminate(); app.launch(); sleep(18); say("TREE " + String(app.debugDescription.replacingOccurrences(of: "\n", with: " / ").prefix(5000)))
        p(0.01, 0.5).press(forDuration: 0.05, thenDragTo: p(0.8, 0.5)); sleep(2); shot("yoi-side"); app.terminate()
        app.launchArguments = ["yoi", "light"]; app.launch(); sleep(15); shot("yoi-light"); app.swipeUp(); sleep(2); shot("yoi-light-2")
    }
}

extension MuUITests { func testHkYoi2() { testHkYoi() } }

extension MuUITests {
    func look(_ name: String) { tap("レコードの見た目"); sleep(2); let b = app.buttons[name].firstMatch; if b.waitForExistence(timeout: 4) { b.tap() } else { say("MISSING look \(name)") } }
    func testLooks() {
        go(["mock", "hk"]); sleep(10); search("indigo la End"); if !app.buttons["曲"].waitForExistence(timeout: 30) { tap("検索を消す"); search("indigo la End"); sleep(10) }; tap("曲"); sleep(5); firstRow(); sleep(6); openMini(); sleep(2)
        tap("レコード"); sleep(9); shot("water"); tap("レコードの見た目"); sleep(2); shot("menu"); app.buttons["はみ出す"].firstMatch.tap(); sleep(7); shot("water-wide"); tell("water")
        look("大きな盤"); sleep(9); shot("vinyl"); tell("vinyl"); tap("レコードの見た目"); sleep(2); shot("vinyl-menu"); app.buttons["全体"].firstMatch.tap(); sleep(5); shot("vinyl-all")
        look("机のプレーヤー"); sleep(12); shot("desk"); tap("一時停止"); sleep(3); tell("desk paused"); shot("desk-paused"); tap("再生"); sleep(3); tell("desk resumed")
        look("レコード店"); sleep(8); shot("crate"); p(0.5, 0.35).press(forDuration: 0.05, thenDragTo: p(0.5, 0.52)); sleep(4); shot("crate-2"); tell("crate")
        tap("再生画面を閉じる"); sleep(2); app.terminate(); go(["mock", "hk", "keep"]); tap("ライブラリ"); sleep(2); tap("レコード棚"); sleep(9); shot("kept")
    }
    func testLooks2() { testLooks() }
}

extension MuUITests {
    func openRecord(_ a: [String]) {
        go(["mock", "hk"] + a); sleep(8); search("indigo la End"); if !app.buttons["曲"].waitForExistence(timeout: 30) { tap("検索を消す"); search("indigo la End"); sleep(10) }; tap("曲"); sleep(5); firstRow(); sleep(6); openMini(); sleep(3); for _ in 0..<3 where !app.buttons["レコード"].waitForExistence(timeout: 12) { openMini(); sleep(4) }; tap("レコード"); sleep(12)
    }
    func testVinyl() { openRecord(["look-vinyl"]); shot("vinyl"); tell("vinyl"); p(0.22, 0.45).tap(); sleep(3); tell("disc tapped"); shot("vinyl-paused"); p(0.22, 0.45).tap(); sleep(3); tell("again") }
    func testDesk() { openRecord(["look-desk"]); sleep(5); shot("desk"); tell("desk"); p(0.35, 0.66).tap(); sleep(3); tell("disc tapped"); shot("desk-paused") }
    func testCrate() { openRecord(["look-crate"]); shot("crate"); p(0.5, 0.35).press(forDuration: 0.05, thenDragTo: p(0.5, 0.5)); sleep(4); shot("crate-2"); tell("crate"); p(0.5, 0.4).tap(); sleep(9); tell("picked"); shot("crate-3") }
    func testMenu() { openRecord(["wide", "look-water"]); shot("wide"); tell("wide"); tap("レコードの見た目"); sleep(4); shot("menu"); p(0.55, 0.62).tap(); sleep(9); shot("after-menu") }
}

extension MuUITests {
    func testPick() { openRecord(["wide", "look-water"]); sleep(6); shot("wide"); tap("レコードの見た目"); sleep(4); shot("menu"); p(0.55, 0.706).tap(); sleep(14); shot("picked-desk"); tap("レコードの見た目"); sleep(4); shot("menu-2") }
    func testPick2() { testPick() }
}

extension MuUITests { func testCrate2() { testCrate() } }

extension MuUITests {
    func testSwap() { openRecord(["wide", "look-water"]); sleep(6); shot("wide"); tap("レコードの見た目"); sleep(4); p(0.55, 0.706).tap(); for i in 0..<6 { sleep(7); shot("desk-\(i)") }; tap("レコードの見た目"); sleep(4); p(0.5, 0.165).tap(); sleep(9); shot("vinyl-a"); sleep(9); shot("vinyl-b") }
    func testSwap2() { testSwap() }
}

extension MuUITests {
    func testAuto() { continueAfterFailure = true; app.launchArguments = ["mock", "auto"]; app.launch(); for _ in 0..<60 { sleep(2); if log().contains("AUTO shown") { break } }; for i in 0..<24 { sleep(4); shot("t\(i)"); say("SHOT \(i)") } }
    func testAuto2() { testAuto() }
}

extension MuUITests {
    func testQueue() { app.launchArguments = ["mock", "queue"]; app.launch(); for _ in 0..<150 { sleep(2); if log().contains("Q done") { break } }; shot("queue") }
    func testQueue2() { testQueue() }
}

extension MuUITests {
    func listen(_ a: [String]) { app.launchArguments = ["listen"] + a; app.launch(); var n = 0; for i in 0..<110 { sleep(2); if log().contains("LISTEN done") { break }; if i % 8 == 7, n < 8 { shot("listen-\(n)"); n += 1 } } }
    func testListen() { listen(["mse"]) }
    func testListen2() { listen(["mse", "two"]) }
}

extension MuUITests {
    func shelf(_ a: [String]) {
        go(["mock", "hk", "shelf"] + a); sleep(8); search("indigo la End"); if !app.buttons["アーティスト"].waitForExistence(timeout: 30) { tap("検索を消す"); search("indigo la End"); sleep(10) }
        tap("アーティスト"); sleep(5); p(0.4, 0.36).tap(); sleep(8); shot("artist")
        let rows = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "のメニュー")).allElementsBoundByIndex.map(\.frame).filter { $0.midY > 480 && $0.midY < 760 }
        say("rows \(rows.map { Int($0.midY) })"); if let f = rows.dropFirst().first ?? rows.first { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: f.midY)).tap() }; sleep(12); tell("artist song"); openMini(); sleep(2); tap("再生キュー"); sleep(4); shot("queue"); tell("queue")
        tap("レコード"); sleep(9); shot("shelf"); for _ in 0..<45 { sleep(2); if log().contains("SHELF done") { break } }; shot("shelf-end")
    }
    func testShelf() { shelf(["look-water"]) }
    func testDock() {
        openRecord(["look-water"]); sleep(3)
        func four(_ n: String) { say("DOCK \(n) " + ["レコード", "歌詞", "再生キュー"].map { "\($0)=\(app.buttons[$0].exists && app.buttons[$0].isHittable)" }.joined(separator: " ")); shot("dock-\(n)") }
        four("棚")
        for (label, n) in [("盤を大きくする", "大きい"), ("盤をさらに大きくする", "はみ出す")] {
            tap(label); sleep(3); four(n)
            tap("歌詞"); sleep(2); say("DOCK \(n) 歌詞 selected=\(app.buttons["歌詞"].isSelected)"); shot("dock-lyrics"); if !app.buttons["歌詞"].isHittable { p(0.5, 0.4).tap(); sleep(1) }; tap("歌詞"); sleep(3); say("DOCK \(n) back record=\(app.buttons["レコード"].isSelected)")
            tap("再生キュー"); sleep(2); say("DOCK \(n) キュー selected=\(app.buttons["再生キュー"].isSelected)"); tap("再生キュー"); sleep(3); say("DOCK \(n) back record=\(app.buttons["レコード"].isSelected)")
        }
        tap("次の曲"); sleep(3); say("DOCK next hittable=\(app.buttons["次の曲"].isHittable)"); shot("dock-end"); tap("レコード"); sleep(2); say("DOCK off record=\(app.buttons["レコード"].isSelected)")
    }
    func testQueuePast() {
        openRecord(["look-water"]); tap("再生キュー"); sleep(3)
        func rows() -> [String] { app.cells.allElementsBoundByIndex.prefix(12).map { c in let b = c.buttons.firstMatch; return (b.isSelected ? "*" : "") + String(b.label.prefix(14)) + "@\(Int(c.frame.midY))" } }
        say("QUEUE start \(rows())"); shot("queue-start")
        for _ in 0..<4 { tap("次の曲"); sleep(3) }; say("QUEUE after4 \(rows())"); shot("queue-after4")
        p(0.5, 0.45).press(forDuration: 0.05, thenDragTo: p(0.5, 0.75)); sleep(2); say("QUEUE scrolled up \(rows())"); shot("queue-up")
        let c = app.cells.element(boundBy: 0); if c.exists { c.tap(); sleep(4) }; say("QUEUE jumped back \(rows())"); shot("queue-back"); tell("queue back")
        let d = app.cells.element(boundBy: 2); if d.exists { d.press(forDuration: 1.0, thenDragTo: app.cells.element(boundBy: 0)); sleep(2) }; say("QUEUE moved up \(rows())"); shot("queue-moved")
    }
    func testShelf2() { shelf(["look-crate"]) }
}
