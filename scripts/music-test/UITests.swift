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

    func test4Video() {
        go(["mock"]); search("indigo la End"); tap("動画"); sleep(4); firstRow(); tell("video started"); openMini(); shot("film"); tell("film")
        app.otherElements["動画"].firstMatch.tap(); sleep(1); shot("film-touched"); tap("全画面"); sleep(3); shot("full"); tell("full")
        for l in ["Close", "Done", "閉じる", "完了"] where app.buttons[l].firstMatch.exists { app.buttons[l].firstMatch.tap(); break }
        sleep(3); shot("full-back"); tell("back from full")
        tap("曲だけ"); sleep(4); shot("audio"); tell("audio only"); tap("動画"); sleep(4); shot("film-again"); tell("film again")
        tap("歌詞"); sleep(2); shot("film-lyrics"); tell("lyrics"); tap("歌詞"); sleep(2); tell("back to film"); tap("次の曲"); sleep(4); shot("film-next"); tell("next")
        drag((0.5, 0.12), (0.5, 0.8)); sleep(2); shot("film-closed"); tell("closed"); sleep(3); tell("closed later")
        let e = state(); XCUIDevice.shared.press(.home); sleep(20); app.activate(); sleep(1); tell("after background (was \(e.count > 5 ? e[5] : "?"))"); app.terminate()
    }
    func test5Pair() {
        go(["mock"]); search("indigo la End 夏夜のマジック"); tap("曲"); sleep(4); firstRow(); openMini(); sleep(4); tell("song"); shot("song-pair"); tap("動画"); sleep(4); tell("to video"); shot("pair-film"); tap("曲だけ"); sleep(4); tell("to song"); app.terminate()
    }
}
