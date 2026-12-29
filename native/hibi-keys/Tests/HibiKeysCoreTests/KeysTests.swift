import XCTest
@testable import HibiKeysCore

final class KeysTests: XCTestCase {
    static let shared = Composer(memory: nil)
    var c: Composer { Self.shared }
    override func setUp() { setvbuf(stdout, nil, _IONBF, 0); c.settle(); c.mixer.taught = [] }
    func roman(_ s: String) -> String { c.settle(); for x in s { c.typeRoman(String(x)) }; return c.text }
    func flick(_ s: String) -> String { c.settle(); for x in s { c.typeKana(String(x)) }; return c.text }
    var bars: String { c.segs.map(\.text).joined(separator: "|") }

    /// 途中の語へ移って、打つ・消す・選び直す・戻る
    func testCaret() {
        _ = flick("わたしはあめがすき"); let all = c.text, n = c.segs.count; XCTAssertGreaterThan(n, 1); XCTAssertEqual(c.at, n - 1)
        c.go(0); XCTAssertEqual(c.at, 0); XCTAssertEqual(c.text, all); XCTAssertEqual(c.head + c.rest, all); XCTAssertEqual(c.head, c.segs[0].text)
        let rest = c.rest; for x in "きょうは" { c.typeKana(String(x)) }
        XCTAssertEqual(c.rest, rest); XCTAssertTrue(c.head.hasSuffix("今日は"), c.head); print("CARET \(c.text) [\(bars)]")
        for _ in 0..<4 { c.backspace() }; XCTAssertEqual(c.text, all)
        c.go(1); if let o = c.options(1).first(where: { $0.text != c.segs[1].text }) { let r = c.rest; c.pick(1, o); XCTAssertEqual(c.segs[1].text, o.text); XCTAssertEqual(c.rest, r) }
        c.go(c.segs.count - 1); XCTAssertEqual(c.rest, ""); c.typeKana("ね"); XCTAssertTrue(c.text.hasSuffix("ね"))
        c.go(0); while !c.headEmpty { c.backspace() }; XCTAssertFalse(c.isEmpty); XCTAssertEqual(c.at, -1); c.typeKana("あ"); XCTAssertEqual(c.at, 0); c.settle(); XCTAssertTrue(c.isEmpty)
    }
    func testTurn() {
        c.settle(); c.typeKana("か"); XCTAssertTrue(c.turnLast("か", "き")); XCTAssertEqual(c.segs.map(\.kana).joined(), "き"); XCTAssertFalse(c.turnLast("か", "く")); c.typeKana("か"); XCTAssertEqual(c.segs.map(\.kana).joined(), "きか")
        c.settle(); c.typeKana("、"); XCTAssertTrue(c.turnLast("、", "。")); c.typeKana("あ"); XCTAssertTrue(c.text.hasPrefix("。"))
    }
    func testRoman() {
        for (a, b) in [("watashihaamegasuki", "私は雨が好き"), ("gyuunyuu", "牛乳"), ("konnnichiha", "こんにちは"), ("kitte", "切手"), ("kyouhaiitenkidesune", "今日はいい天気ですね"), ("kinouhamita", "昨日は見た"), ("asitanozyugyou", "明日の授業"), ("macchi", "マッチ"), ("mattya", "抹茶"), ("sinbunwoyomu", "新聞を読む")] {
            let r = roman(a); print("ROMAN \(a) → \(r) \(r == b ? "ok" : "≠ \(b)") [\(bars)]")
        }
    }
    func testMix() {
        for (a, b) in [("mainnimergeshitekaradeployshimasu", "main|に|merge|して|から|deploy|します"), ("githubnipushsuru", ""), ("youtubewomiru", ""), ("iphonedetoru", ""), ("hello world", ""), ("i am a student", ""), ("kan", ""), ("minnade", ""), ("annaisuru", ""), ("konnichiha", ""), ("wifi", ""), ("Tokyoni", ""), ("thisisapen", ""), ("mainichi", ""), ("mainasu", ""), ("hashitte", ""), ("itta", ""), ("sensei", ""), ("shashin", ""), ("benkyou", ""), ("zoomdekaigi", ""), ("mp3wokiku", ""), ("3jini", ""), ("10ji30pun", ""), ("Tokyo", ""), ("the", ""), ("emailwookuru", ""), ("supa-", ""), ("wifinitunagu", ""), ("kokohakoohii", ""), ("okonomiyaki", ""), ("issho", ""), ("happyou", ""), ("zenzen", ""), ("demo", ""), ("shimeni", ""), ("sukinahito", ""), ("tanosikatta", ""), ("matte", ""), ("appurude", ""), ("pythondekaku", "")] {
            let at = c.mixer.split(a).map(\.text).joined(separator: "/"), r = roman(a); print("MIX \(a) → \(r) [\(bars)] {\(at)} \(b.isEmpty || r == b.replacingOccurrences(of: "|", with: "") ? "" : "≠")")
        }
        XCTAssertEqual(roman("mainnimergeshitekara"), "mainにmergeしてから")
    }
    func testSteps() {
        c.settle(); var o: [String] = []
        for x in "mainnimergeshitekaradeployshimasu" { c.typeRoman(String(x)); o.append(c.text) }
        print("STEPS " + o.joined(separator: " / "))
        c.settle(); o = []; for x in "きのうみたえいがはおもしろかった" { c.typeKana(String(x)); o.append(c.text) }
        print("STEPS " + o.joined(separator: " / "))
    }
    func testFlick() {
        for a in ["わたしはあめがすき", "ここではきものをぬぐ", "きのうみたえいがはおもしろかった", "あしたのよていをおしえて", "らいしゅうのもくようびにあいましょう", "ありがとうございます", "おつかれさまです", "たいふうがきている", "3じにえきであおう", "ちょっとまって、いまいく", "れぽーとをだす", "すまほのがめん", "ねむい", "めっちゃすき", "それな", "りょうかい"] { print("FLICK \(a) → \(flick(a)) [\(bars)]") }
    }
    func testFix() {
        _ = flick("ここではきものをぬぐ"); print("FIX start [\(bars)]")
        // 「ここでは」の区切りを1文字左へ
        if let i = c.segs.firstIndex(where: { $0.kana == "ここでは" }) { c.move(i, to: 3) }
        print("FIX moved [\(bars)]"); XCTAssertEqual(c.segs.first?.kana, "ここで")
        c.typeKana("な"); c.typeKana("ら"); print("FIX typed on [\(bars)]")
        _ = flick("わたしはあめがすき"); let k = c.segs.firstIndex { $0.kana.hasPrefix("あめ") } ?? 1
        print("FIX rain [\(bars)] \(c.segs.map(\.kana))"); guard c.segs.indices.contains(k), c.options(k).count > 3 else { return XCTFail("no options") }
        print("OPT \(c.options(k).prefix(12).map(\.text))"); c.pick(k, c.options(k).dropFirst(3).first ?? c.options(k)[0]); print("PICK [\(bars)]"); XCTAssertTrue(c.segs[k].fixed)
        let t = c.text; c.typeKana("で"); c.typeKana("す"); XCTAssertTrue(c.text.hasPrefix(String(t.prefix(3)))); print("PICK on [\(bars)]")
        for _ in 0..<30 { c.backspace() }; XCTAssertTrue(c.isEmpty)
        for x in "kyaku" { c.typeRoman(String(x)) }; c.backspace(); print("BACK \(c.text)"); c.typeRoman("t"); c.typeRoman("a"); print("BACK \(c.text)")
        for x in "merg" { c.typeRoman(String(x)) }; c.backspace(); c.typeRoman("r"); c.typeRoman("g"); c.typeRoman("e"); print("BACK \(c.text)")
        _ = flick("かき"); c.changeLast { $0 == "き" ? "ぎ" : nil }; print("DAKU \(c.text)")
        _ = flick("きょうはいそがしい。またあした"); print("STOP [\(bars)]"); if let p = c.options(0).dropFirst().first { c.pick(0, p) }; print("STOP picked [\(bars)] \(c.options(0).prefix(5).map(\.text))")
        _ = roman("sushi"); print("LAT \(c.options(0).map(\.text).suffix(3))")
        _ = roman("make"); if let p = c.options(0).last { c.pick(0, p) }; print("TAUGHT [\(bars)]"); print("TAUGHT \(roman("makewotukau"))")
    }
    func testData() {
        for k in ["わたしはあめがすき", "あしたのよていをおしえて", "きのうみたえいがは"] { print("DATA \(c.kanji.peek(k))") }
    }
    func testGuess() {
        _ = flick("ありがとうご"); print("GUESS \(c.guesses.prefix(8).map(\.text))")
        if let g = c.guesses.first { c.guess(g); print("GUESS took [\(bars)]") }
        _ = flick("きょうはおつか"); print("GUESS \(c.guesses.prefix(8).map(\.text))"); if let g = c.guesses.first { c.guess(g); print("GUESS took [\(bars)]") }
    }
    func testExtras() {
        let d = ISO8601DateFormatter().date(from: "2026-12-28T03:00:00Z")! // 月曜
        XCTAssertEqual(Extras.dates("あした", now: d).first, "12月29日（火）"); print("DATE \(Extras.dates("らいしゅうのもくようび", now: d)) \(Extras.dates("にちよう", now: d))")
        let p = [KeysConfig.Plan(d: "2026-12-28", t: "14:00", n: "ゼミ"), .init(d: "2026-12-29", t: nil, n: "帰省"), .init(d: "2026-12-28", t: "09:00", n: "朝")]
        print("PLAN \(Extras.plans("よてい", p, now: d))")
    }
    func testWords() {
        c.kanji.setWords([UserWord(w: "ひび手帳", r: "ひびてちょう"), UserWord(w: "応用数理ゼミ", r: "おうようすうりぜみ")])
        print("WORD \(flick("ひびてちょうをひらく")) \(flick("あしたはおうようすうりぜみ"))"); c.kanji.setWords([])
    }
    func testLearn() {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)"); let k = Composer(memory: u)
        func t(_ s: String) -> String { k.settle(); for x in s { k.typeKana(String(x)) }; return k.text }
        let a = t("はしをわたる"); _ = t("こうか"); let o = k.options(0); k.pick(0, o.dropFirst(4).first ?? o[0]); let want = k.text; k.settle(); print("LEARN \(a) want \(want) now \(t("こうか")) from \(o.prefix(6).map(\.text))")
    }
    func testSpeed() {
        let s = "きのうのよるはともだちといっしょにえいがをみてかららーめんをたべてかえった"; c.settle(); var worst = 0.0; let t0 = Date()
        for x in s { let t = Date(); c.typeKana(String(x)); worst = max(worst, Date().timeIntervalSince(t)) }
        print("SPEED avg \(Int(Date().timeIntervalSince(t0) * 1000) / s.count)ms worst \(Int(worst * 1000))ms \(c.text)")
        if let m = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) { print("MEM " + m.split(separator: "\n").filter { $0.hasPrefix("VmRSS") || $0.hasPrefix("VmHWM") }.joined(separator: " ")) }
    }
}
