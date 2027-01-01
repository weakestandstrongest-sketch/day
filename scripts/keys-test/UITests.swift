import XCTest

final class KeyUITests: XCTestCase {
    var app: XCUIApplication!
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/key/log.txt"); let d = (s + "\n").data(using: .utf8)!; if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) } }
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/key/\(n).png")) }
    func open(_ a: [String]) { continueAfterFailure = true; cache = [:]; app = XCUIApplication(); app.launchArguments = a; app.launch(); sleep(4) }
    var text: String { (app.textViews["field"].value as? String) ?? "?" }
    lazy var cache: [String: CGPoint] = [:]
    func at(_ l: String) -> CGPoint? {
        if let p = cache[l] { return p }
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch
        guard e.waitForExistence(timeout: 4) else { say("MISSING \(l)"); return nil }
        let p = CGPoint(x: e.frame.midX, y: e.frame.midY); cache[l] = p; return p
    }
    func co(_ p: CGPoint) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)) }
    func tap(_ l: String) { if let p = at(l) { co(p).tap() } }
    func flick(_ l: String, _ dx: CGFloat, _ dy: CGFloat) { if let p = at(l) { co(p).press(forDuration: 0.03, thenDragTo: co(CGPoint(x: p.x + dx, y: p.y + dy)), withVelocity: .fast, thenHoldForDuration: 0) } }
    static let rows = ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ", "まみむめも", "や（ゆ）よ", "らりるれろ", "わをんー"]
    func kana(_ s: String) {
        for c in s { for r in Self.rows { if let i = Array(r).firstIndex(of: c) { let k = String(r.first!); i == 0 ? tap(k) : flick(k, [0, -46, 0, 46, 0][i], [0, 0, -46, 0, 46][i]) } } }
    }
    func chips() -> [String] { app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "語 ")).allElementsBoundByIndex.map { String($0.label.dropFirst(2)) } }
    func picks() -> [String] { app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "候補 ")).allElementsBoundByIndex.prefix(9).map { String($0.label.dropFirst(3)) } }

    func testFlick() {
        open([]); shot("01-empty"); say("windows " + app.debugDescription.split(separator: "\n").prefix(30).joined(separator: " / ").prefix(1800)); kana("わたしはあめかすき"); sleep(1); say("flick text=\(text) chips=\(chips()) picks=\(picks())"); shot("02-flick")
        if chips().count > 1 { let c = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "語 ")).element(boundBy: 1); let f = c.frame; co(CGPoint(x: f.midX, y: f.midY)).tap(); sleep(1); say("tapped picks=\(picks())"); shot("03-pick"); let p = picks(); if p.count > 2 { cache = [:]; tap("候補 " + p[2]); sleep(1); say("picked text=\(text) chips=\(chips())") } }
        tap("゛゜"); say("daku text=\(text)"); tap("消す"); tap("消す"); say("del text=\(text)")
        tap("決める"); tap("空白"); kana("ここてはきものをぬく"); sleep(1); say("kimono text=\(text) chips=\(chips())")
        tap("改行"); say("enter text=\(text)")
        tap("絵文字"); sleep(1); shot("04-emoji"); tap("予定"); sleep(1); shot("05-plan"); tap("もどる"); sleep(1); tap("☆123"); sleep(1); shot("06-digits")
    }
    /// 選んだ語の終わりへカーソル・続けて押す・空白の長押し
    func testCaret() {
        func many(_ l: String, _ n: Int) { let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch; if e.waitForExistence(timeout: 4) { e.tap(withNumberOfTaps: n, numberOfTouches: 1) } else { say("MISSING \(l)") }; sleep(1) }
        func chip(_ i: Int) { let e = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "語 ")).element(boundBy: i); if e.exists { co(CGPoint(x: e.frame.midX, y: e.frame.midY)).tap() }; sleep(1) }
        for (n, a) in [("61", ["-side", "emoji"]), ("65", ["-real", "-share", "caret"])] {
            open(a); kana("わたしは"); if n == "61" { tap("🎉") }; kana("あめかすき"); sleep(1); say("\(n) start text=\(text) chips=\(chips())")
            chip(0); shot("\(n)-chip"); kana("いま"); sleep(1); say("\(n) mid text=\(text) chips=\(chips())"); shot("\(n)-mid"); tap("消す"); tap("消す"); sleep(1); say("\(n) del text=\(text)")
            chip(0); chip(0); kana("ね"); sleep(1); say("\(n) end text=\(text)")
            chip(0); let p = picks(); if p.count > 1 { co(at("候補 " + p[1])!).tap(); sleep(1); say("\(n) pick \(p[1]) text=\(text)"); kana("と"); sleep(1); say("\(n) picked text=\(text)") }
            tap("決める"); sleep(1); many("か", 2); say("\(n) ka2 text=\(text)"); many("た", 3); say("\(n) ta3 text=\(text)"); tap("は"); sleep(1); tap("は"); sleep(1); say("\(n) haha text=\(text)")
            tap("決める"); if let s = at("空白") {
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) { self.shot("\(n)-board") }
                co(s).press(forDuration: 0.8, thenDragTo: co(CGPoint(x: s.x - 60, y: s.y)), withVelocity: .slow, thenHoldForDuration: 1.2); sleep(1)
                kana("ん"); sleep(1); say("\(n) space text=\(text)"); shot("\(n)-space")
                co(s).press(forDuration: 0.8); sleep(1); say("\(n) hold text=\(text)")
            }
        }
    }
    func testBoundary() {
        open([]); for (k, n) in [("か", 4), ("か", 4)] { _ = n; flick(k, 0, 46) }; flick("た", 46, 0); tap("゛゜"); tap("は"); flick("か", -46, 0); flick("ま", 0, 46); flick("な", 0, 46); flick("わ", -46, 0); flick("な", 0, -46); flick("か", 0, -46); tap("゛゜"); sleep(1)
        say("before text=\(text) chips=\(chips())"); shot("11-before")
        let l = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "区切り 0")).firstMatch
        if l.exists { let f = l.frame; co(CGPoint(x: f.midX, y: f.midY)).press(forDuration: 0.1, thenDragTo: co(CGPoint(x: f.midX - 30, y: f.midY)), withVelocity: .slow, thenHoldForDuration: 0.2); sleep(1) }
        say("after text=\(text) chips=\(chips())"); shot("12-after")
    }
    /// 英語のフリック：左上で切りかえ、日本語に戻しても覚えている
    func testAbcFlick() {
        for (n, a) in [("76", ["-photo"]), ("77", ["-light"]), ("78", ["-skin2", "-photo"])] {
            open(a); if let p = at("な") { DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) { self.shot("\(n)-glass") }; co(p).press(forDuration: 0.6, thenDragTo: co(CGPoint(x: p.x + 40, y: p.y)), withVelocity: .slow, thenHoldForDuration: 1.2) }
        }
        open(["-real", "-share", "abcflick"]); kana("あ"); tap("決める"); tap("ABC"); sleep(1); shot("71-abc")
        if at("英語をフリックに") != nil { tap("英語をフリックに") }; sleep(1); cache = [:]; shot("72-flick")
        for l in ["tuv", "TUV"] where app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch.exists { flick(l, 0, 0.1); tap(l) }
        sleep(1); cache = [:]; say("abcflick 1 text=\(text)")
        if let p = at("abc") { co(p).tap(); co(at("pqrs")!).tap(); co(at("pqrs")!).tap(); flick("jkl", 0, -46); flick("def", -46, 0); tap("空白"); flick("abc", 0, 46) }; sleep(1); say("abcflick 2 text=\(text) picks=\(picks())"); shot("73-typed")
        if let p = at("pqrs") { DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { self.shot("74-guide") }; co(p).press(forDuration: 1.0) }
        cache = [:]; tap("あいう"); sleep(1); cache = [:]; kana("い"); tap("決める"); cache = [:]; tap("ABC"); sleep(1); cache = [:]; say("abcflick back \(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "abc")).firstMatch.exists)"); shot("75-back")
        tap("英語をキーボードの並びに"); sleep(1); cache = [:]; tap("q"); sleep(1); say("abcflick qwerty text=\(text)")
    }
    func testRoman() {
        open(["-qwerty", "-light"]); shot("21-roman"); for c in "mainnimergeshitekara" { tap(String(c)) }; sleep(1); say("roman text=\(text) chips=\(chips()) picks=\(picks())"); shot("22-roman")
        let t = Date(); for c in "deployshimasu" { tap(String(c)) }; say("roman2 text=\(text) \(Int(Date().timeIntervalSince(t) * 1000 / 13))ms each")
        app.textViews["field"].coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.06)).tap(); sleep(1); tap("a"); sleep(1); say("moved text=\(text) chips=\(chips())")
        open(["-photo", "-qwerty"]); for c in "kinoumitaeiga" { tap(String(c)) }; sleep(1); shot("23-photo")
        open(["-photo"]); tap("あ"); sleep(1); if let p = at("か") { co(p).press(forDuration: 0.6) }; shot("24-photo")
    }
    func testSkin() {
        for (n, g) in [("41-skin1", ["-skin1"]), ("43-skin2", ["-skin2", "-photo"])] {
            open(g); kana("わたしはあめかすき"); sleep(1); shot(n); say("\(n) text=\(text) chips=\(chips())")
            if let p = at("な") { co(p).press(forDuration: 0.7); shot(n + "-after") }
        }
        open(["-skin2", "-photo", "-qwerty"]); for c in "yoruniaruku" { tap(String(c)) }; sleep(1); shot("45-skin-qw"); tap("絵文字"); sleep(1); tap("定型文"); sleep(1); shot("46-skin-panel")
    }
    func testSide() {
        open(["-side", "emoji"]); kana("わたしは"); tap("🎉"); tap("👍"); sleep(1); say("side emoji text=\(text)"); shot("51-emoji")
        open(["-side", "num", "-left"]); kana("あと"); for c in "120" { tap(String(c)) }; kana("えん"); sleep(1); say("side num text=\(text) chips=\(chips())"); shot("52-num")
        open(["-side", "edit"]); kana("あさ"); tap("決める"); tap("←"); kana("か"); tap("決める"); tap("末尾"); kana("た"); tap("決める"); say("side edit text=\(text)"); tap("1語⌫"); sleep(1); say("side word del text=\(text)"); shot("53-edit")
        open(["-side", "phrase"]); tap("少し遅れます"); sleep(1); say("side phrase text=\(text)"); shot("54-phrase")
        open(["-side", "pick", "-big"]); kana("あめ"); sleep(1); shot("55-pick"); co(CGPoint(x: app.frame.width * 0.87, y: app.frame.height * 0.8)).tap(); sleep(1); say("side pick text=\(text)"); shot("56-pick")
    }
    func testReal() {
        open(["-real"]); sleep(3); shot("31-real"); let up = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "゛゜")).firstMatch.waitForExistence(timeout: 5); say("real keyboard shown=\(up)")
        shot("32-real"); if up { kana("わたしはあめかすき"); sleep(1); say("real text=\(text) chips=\(chips())") }
        else { // キーボードの中身が見えないとき：場所で押す（あ・か・さ …）
            say("tree " + app.debugDescription.split(separator: "\n").filter { $0.contains("Keyboard") || $0.contains("Key") || $0.contains("Window") }.prefix(12).joined(separator: " / "))
            let w = app.frame.width, h = app.frame.height; for y in [0.72, 0.78, 0.84] { co(CGPoint(x: w * 0.5, y: h * y)).tap() }; sleep(1); say("real blind text=\(text)")
        }
        shot("33-real"); sleep(3)
    }
    /// ひび手帳が書いたきせかえが、本物のキーボードに出るか。2回目は、作り直したものに変わるか
    func testShared() {
        for (n, a) in [("71-share-skin1", ["-real", "-skin1", "-share", "one"]), ("72-share-skin2", ["-real", "-skin2", "-photo", "-share", "two"]), ("73-share-back", ["-real", "-skin1", "-share", "three"])] {
            open(a); sleep(3); kana("わたしはあめかすき"); sleep(4); say("\(n) text=\(text) \(app.staticTexts["state"].label)"); shot(n)
        }
    }
    /// 2本指でつまんで小さく・反対側へ・もとの大きさへ
    func testPinch() {
        for (n, a) in [("81", ["-fresh"]), ("85", ["-real", "-skin1", "-share", "pinch"])] {
            open(a); kana("わたしは"); sleep(1); let was = text; let pad = app.descendants(matching: .any)["pad"].firstMatch; say("\(n) pad \(pad.exists ? "\(pad.frame)" : "none")"); guard pad.exists else { continue }
            func after(_ t: String) { sleep(2); cache = [:]; say("\(n) \(t) pad=\(pad.frame) same=\(text == was) text=\(text)"); shot("\(n)-\(t)") }
            pad.pinch(withScale: 0.5, velocity: -1); after("small")
            kana("あめかすき"); tap("消す"); sleep(1); say("\(n) small text=\(text)"); tap("反対側に寄せる"); sleep(1); say("\(n) left pad=\(pad.frame)"); shot("\(n)-left")
            tap("もとの大きさにもどす"); sleep(1); say("\(n) full pad=\(pad.frame)"); shot("\(n)-full")
        }
        // 横に数字：広げるとフリックだけ、ボタンで数字、つまむとまず数字、もう一度つまむと小さく
        do {
            open(["-side", "num", "-left"]); let pad = app.descendants(matching: .any)["pad"].firstMatch
            func num() -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "7")).firstMatch.exists }
            func look(_ t: String) { sleep(1); cache = [:]; say("86 \(t) num=\(num()) pad=\(pad.frame)"); shot("86-\(t)") }
            look("start"); pad.pinch(withScale: 2, velocity: 1); look("wide"); kana("わたしはあめ"); sleep(1); say("86 wide text=\(text)")
            tap("横の欄を出す"); look("tapped"); tap("7"); sleep(1); say("86 seven text=\(text)"); tap("横の欄をしまう"); look("hidden"); pad.pinch(withScale: 0.5, velocity: -1); look("back"); pad.pinch(withScale: 0.5, velocity: -1); look("small"); tap("もとの大きさにもどす"); look("end")
        }
        open(["-qwerty"]); let pad = app.descendants(matching: .any)["pad"].firstMatch; if pad.exists { pad.pinch(withScale: 0.5, velocity: -1); sleep(2); cache = [:]; for c in "yoru" { tap(String(c)) }; shot("89-qwerty"); say("89 pad=\(pad.frame) text=\(text)"); pad.pinch(withScale: 2.2, velocity: 1); sleep(2); say("89 wide pad=\(pad.frame)") }
    }
    func testHeights() { for i in 0..<5 { open(["-real"]); sleep(2); tap("あ"); sleep(2); shot("6\(i)-height") } }
}
