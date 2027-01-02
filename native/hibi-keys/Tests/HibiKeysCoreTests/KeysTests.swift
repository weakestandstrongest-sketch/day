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
    /// 長押し：減らす・出さない・忘れる
    func testHalf() {
        XCTAssertEqual("ぷにけん".half, "ﾌﾟﾆｹﾝ"); XCTAssertEqual("がっこー".half, "ｶﾞｯｺｰ"); XCTAssertEqual("ゔぁ".half, "ｳﾞｧ"); XCTAssertNil("a".half)
        let c = Composer(memory: nil); for s in ["ぷにけん", "ありがとう", "かふぇ"] {
            c.settle(); for x in s { c.typeKana(String(x)) }
            let i = c.segs.count - 1, o = c.options(i).map(\.text), k = o.firstIndex(of: c.segs[i].kana.half!); print("HALF", s, c.segs.map(\.text), k ?? -1, o.prefix(10)); XCTAssertNotNil(k); if let k { XCTAssertLessThan(k, 10) }
        }
        // 選んだら、次からは上のほうに出る
        c.settle(); for x in "ぷにけん" { c.typeKana(String(x)) }; print("HALF text", c.text, c.segs.count)
    }
    func testHabit() {
        c.habit = Habit(); defer { c.habit = Habit() }
        _ = flick("はし"); let a = c.options(c.at), top = a[0].text; print("HABIT はし \(a.prefix(8).map(\.text)) text=\(c.text)"); XCTAssertGreaterThan(a.count, 4)
        c.wish(.less, a[0]); var b = c.options(c.at); XCTAssertNotEqual(b[0].text, top); XCTAssertTrue(b.contains { $0.text == top }); XCTAssertNotEqual(flick("はし"), top)
        for _ in 0..<2 { _ = flick("はし"); let p = c.options(c.at).first { $0.text == top }!; c.pick(c.at, p) }; XCTAssertFalse(c.habit.isLess(top)); XCTAssertEqual(flick("はし"), top)
        c.wish(.never, a[0]); b = c.options(c.at); XCTAssertFalse(b.contains { $0.text == top }); XCTAssertNotEqual(c.text, top); XCTAssertTrue(c.habit.isNever(top + "が")); XCTAssertFalse(c.habit.isNever(top + "っこ"))
        let d = try! JSONDecoder().decode(Habit.self, from: JSONEncoder().encode(c.habit)); XCTAssertEqual(d, c.habit)
        c.allow(top); XCTAssertEqual(flick("はし"), top); XCTAssertTrue(c.habitChanged)
        // ひらがなのままの字は、出さないにできない
        _ = flick("はし"); c.wish(.never, Pick("はし")); XCTAssertTrue(c.options(c.at).contains { $0.text == "はし" })
    }
    /// そのまま使った言葉は、3回で覚える。覚えたことは、1つだけ消せる
    func testUse() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-use-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        var h = Habit(); XCTAssertFalse(h.use("端")); XCTAssertFalse(h.use("端")); XCTAssertTrue(h.use("端"))
        let k = Composer(memory: dir); func type(_ s: String) { for x in s { k.typeKana(String(x)) } }
        type("はし"); let o = k.options(k.at), other = o.first { $0.text != k.text && $0.from != nil && $0.text != "はし" && $0.text != "ハシ" }!, was = k.text
        for _ in 0..<3 { k.settle(); type("はし"); k.pick(k.at, k.options(k.at).first { $0.text == other.text }!) }; k.settle(); type("はし"); print("USE learned \(was) → \(k.text)"); XCTAssertEqual(k.text, other.text)
        k.wish(.forget, k.options(k.at).first { $0.text == other.text }!); k.settle(); type("はし"); print("USE forgot → \(k.text)"); XCTAssertEqual(k.text, was)
        k.settle(); for _ in 0..<3 { type("でんしゃにのる"); k.settle() }; XCTAssertTrue(k.habitChanged); k.forgetAll(); XCTAssertEqual(k.habit, Habit())
    }
    /// 長押しの「表示を増やす」：次から、いちばん先に出る。やめると戻る
    func testLift() {
        c.habit = Habit(); defer { c.habit = Habit() }
        let was = flick("はし"), o = c.options(c.at), p = o.first { $0.text != was && $0.from != nil && $0.text.count == 1 }!
        XCTAssertEqual(c.lifted(p, at: c.at), false); c.wish(.up, p, at: c.at); XCTAssertEqual(c.text, p.text); XCTAssertEqual(c.lifted(p, at: c.at), true)
        XCTAssertEqual(flick("はし"), p.text); XCTAssertEqual(c.options(c.at)[0].text, p.text); XCTAssertEqual(flick("はしが"), p.text + "が"); print("LIFT \(was) → \(p.text)", flick("はしでごはんをたべる"), flick("きょうははしをわたった"))
        XCTAssertEqual(try! JSONDecoder().decode(Habit.self, from: JSONEncoder().encode(c.habit)), c.habit)
        _ = flick("はし"); c.wish(.down, p, at: c.at); XCTAssertEqual(flick("はし"), was)
        c.wish(.up, p, at: c.at); c.wish(.less, p, at: c.at); XCTAssertNotEqual(flick("はし"), p.text); XCTAssertFalse(c.habit.isLifted("はし", p.text))
        // 日付は、日がたつと変わるので増やせない
        _ = flick("あした"); let d = c.options(c.at).first { $0.text.contains("月") }!; XCTAssertNil(c.lifted(d, at: c.at))
        XCTAssertNotNil(try? JSONDecoder().decode(Habit.self, from: Data(#"{"less":{},"never":["端"],"used":{}}"#.utf8))) // 前の版の控え
    }
    /// 別の区切りかたが候補に出て、選ぶと、次からその区切りになる
    func testRecut() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-cut-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let k = Composer(memory: dir); func type(_ s: String) -> String { k.settle(); for x in s { k.typeKana(String(x)) }; return k.text }
        print("CUT いえないから", type("いえないから"), k.segs.map(\.text))
        // わざと「家｜内から」にして、候補から丸ごと直す
        if k.segs.count == 1 { k.cut(0, at: 2) }; XCTAssertEqual(k.segs.map(\.kana), ["いえ", "ないから"])
        for (i, t) in [(0, "家"), (1, "内から")] { if let p = k.options(i).first(where: { $0.text == t }) { k.pick(i, p) } }
        for i in 0...1 {
            let o = k.options(i); print("CUT 候補", k.segs.map(\.text), i, o.prefix(5).map(\.text)); let p = o.prefix(3).first { $0.text == "言えないから" }; XCTAssertNotNil(p)
            if i == 1, let p { k.pick(1, p); XCTAssertEqual(k.text, "言えないから"); XCTAssertEqual(k.segs.count, 1) }
        }
        k.settle(); XCTAssertTrue(k.habitChanged); XCTAssertEqual(k.habit.lift?.last?.text, "言えないから")
        XCTAssertEqual(type("いえないから"), "言えないから"); print("CUT 文の中", type("それはいえないからごめんね"), k.segs.map(\.text))
        // 手で区切り直したのも覚える。自分で打つ・消すは、いままでどおり
        _ = type("きょうはいしゃにいく"); if k.segs.count > 1 { k.move(0, to: k.segs[0].kana.count + 1); print("CUT 手で", k.segs.map(\.text)); k.settle(); print("CUT 次から", type("きょうはいしゃにいく"), k.segs.map(\.text)) }
        for _ in 0..<30 { k.backspace() }; XCTAssertTrue(k.isEmpty); k.settle(); k.forgetAll(); XCTAssertNil(k.habit.lift)
        for s in ["あしたはがっこうにいくよていです", "まえからおもってた", "なにもいえない"] { _ = type(s); for i in k.segs.indices { print("CUT 別", k.segs.map(\.text), i, k.options(i).filter { $0.clauses != nil }.map(\.text)) } }
    }
    /// 「…」は打ったまま。文のはじめのひと声は、ひらがなのまま
    func testVoice() {
        for s in ["あー…", "えー…", "うーん…", "あー…そうなんだ", "えっ", "へー", "あっ", "えーっ", "まー…", "そっか…", "…", "あ…", "えなんで", "あそうなの", "えっ！", "なんで？"] {
            let t = flick(s); print("VOICE", s, t, c.segs.map(\.text), c.options(c.at).prefix(4).map(\.text))
            for m in "…！？" { XCTAssertEqual(t.filter { $0 == m }.count, s.filter { $0 == m }.count, s) }; XCTAssertFalse(t.contains("、"), s)
        }
        for s in ["あー…", "えっ", "へー", "あっ", "えー…", "えなんで"] { XCTAssertEqual(flick(s), s) }
        _ = flick("あー…"); c.backspace(); XCTAssertEqual(c.text, "あー"); c.typeKana("…"); c.typeKana("…"); XCTAssertEqual(c.text, "あー……"); for _ in 0..<9 { c.backspace() }; XCTAssertTrue(c.isEmpty)
    }
    func testSpeed() {
        let s = "きのうのよるはともだちといっしょにえいがをみてかららーめんをたべてかえった"; c.settle(); var worst = 0.0; let t0 = Date()
        for x in s { let t = Date(); c.typeKana(String(x)); worst = max(worst, Date().timeIntervalSince(t)) }
        print("SPEED avg \(Int(Date().timeIntervalSince(t0) * 1000) / s.count)ms worst \(Int(worst * 1000))ms \(c.text)")
        if let m = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) { print("MEM " + m.split(separator: "\n").filter { $0.hasPrefix("VmRSS") || $0.hasPrefix("VmHWM") }.joined(separator: " ")) }
    }
    // ---- 英語（アメリカ）
    func abc(_ s: String) -> String { c.settle(); c.asIs = false; c.habit = Habit(); c.english.own = [:]; for x in s { c.typeAbc(String(x)) }; return c.text }
    func testEnglish() {
        let t0 = Date(); let e = English(); print("ENG load \(Int(Date().timeIntervalSince(t0) * 1000))ms \(e.count)"); XCTAssertGreaterThan(e.count, 40000)
        for (t, b) in [("tom", "see"), ("th", nil), ("wan", "i"), ("beau", nil), ("recieve", nil), ("teh", nil), ("becuase", nil), ("tommorow", "see"), ("colo", nil), ("definately", nil), ("goign", "am"), ("hel", nil), ("Tha", nil), ("mon", "on"), ("s", nil), ("restaraunt", nil), ("hsve", "i")] as [(String, String?)] {
            let d = Date(); let r = e.suggest(t, b); print("ENG \(t) → \(r) \(Int(Date().timeIntervalSince(d) * 1000))ms fix=\(e.fix(t, b) ?? "-")")
        }
        print("ENG next i \(e.next("i")) / thank \(e.next("thank")) / start \(e.next(nil))")
        XCTAssertTrue(e.suggest("tom", "see").contains("tomorrow")); XCTAssertEqual(e.suggest("recieve", nil).first, "receive"); XCTAssertTrue(e.suggest("colo", nil).contains("color")); XCTAssertFalse(e.suggest("colou", nil).contains("colour"))
        for (a, b) in [("teh", "the"), ("recieve", "receive"), ("becuase", "because"), ("dont", "don't"), ("im", "I'm"), ("i", "I"), ("colour", "color"), ("monday", "Monday"), ("Teh", "The"), ("definately", "definitely")] { XCTAssertEqual(e.fix(a, nil), b, a) }
        for w in ["the", "hello", "hibi", "NASA", "iPhone", "ok", "lol", "form", "ya"] { XCTAssertNil(e.fix(w, nil), w) }
    }
    func testAbcTyping() {
        XCTAssertEqual(abc("teh cat "), "the cat "); XCTAssertEqual(abc("i dont know."), "I don't know."); XCTAssertEqual(abc("hello  "), "hello. ")
        XCTAssertEqual(abc("thank "), "thank "); XCTAssertEqual(c.guesses.first?.text, "you"); c.guess(c.guesses[0]); XCTAssertEqual(c.text, "thank you "); c.typeAbc("!"); XCTAssertEqual(c.text, "thank you!")
        // 英語フリックで同じキーを続けて押す（a→b→c）：ひとつ前の字だけが替わり、語はつながったまま
        func turn(_ x: String) { c.backspace(); c.typeAbc(x) }
        XCTAssertEqual(abc("a"), "a"); turn("b"); XCTAssertEqual(c.text, "b"); turn("c"); XCTAssertEqual(c.text, "c"); c.typeAbc("a"); c.typeAbc("t"); XCTAssertEqual(c.text, "cat"); XCTAssertEqual(c.options(c.at)[0].text, "cat")
        XCTAssertEqual(abc("go a"), "go a"); turn("b"); XCTAssertEqual(c.text, "go b"); XCTAssertEqual(abc("A"), "A"); turn("B"); XCTAssertEqual(c.text, "B")
        _ = abc("see tom"); let o = c.options(c.at); XCTAssertEqual(o[0].text, "tom"); c.pick(c.at, o.first { $0.text == "tomorrow" }!); XCTAssertEqual(c.text, "see tomorrow "); c.typeAbc(" "); XCTAssertEqual(c.text, "see tomorrow ")
        // 直しを取り消したら、次からは直さない
        _ = abc("teh "); let i = 0; XCTAssertEqual(c.options(i)[0].text, "teh"); c.pick(i, c.options(i)[0]); XCTAssertEqual(c.text, "teh "); c.settle(); for x in "teh " { c.typeAbc(String(x)) }; XCTAssertEqual(c.text, "teh ")
        c.settle(); c.asIs = true; for x in "teh dont " { c.typeAbc(String(x)) }; XCTAssertEqual(c.text, "teh dont "); c.asIs = false
        _ = abc("dont "); for _ in 0..<3 { c.backspace() }; XCTAssertEqual(c.text, "don"); c.typeAbc("e"); XCTAssertEqual(c.text, "done")
        _ = abc("dont"); c.typePlain("'"); XCTAssertEqual(c.text, "dont'"); c.settle(); c.habit = Habit()
        let d = try! JSONDecoder().decode(Habit.self, from: #"{"less":{},"never":[],"used":{}}"#.data(using: .utf8)!); XCTAssertEqual(d, Habit()) // 前の版の記録も読める
    }
    // ---- 指のくせ
    func testFinger() {
        var f = Finger(); let keys = [Finger.Area(key: "あ", x: 0, y: 0, w: 70, h: 54), .init(key: "か", x: 70, y: 0, w: 70, h: 54)]
        let none: (String) -> Double? = { _ in nil }
        XCTAssertEqual(f.aim("p", 72, 27, 1, keys, prior: none), 1)
        // 次に来そうな字が、はっきりちがうときだけ、境目で変わる。真ん中では変わらない
        XCTAssertEqual(f.aim("p", 72, 27, 1, keys) { $0 == "あ" ? -0.2 : -6 }, 0); XCTAssertEqual(f.aim("p", 72, 27, 1, keys) { $0 == "あ" ? -1 : -2 }, 1); XCTAssertEqual(f.aim("p", 105, 27, 1, keys) { $0 == "あ" ? 0 : -9 }, 1)
        // いつも右にずれて「あ」を押す人
        for _ in 0..<60 { f.hit("p", "あ", 0.42, 0.05); f.hit("p", "か", 0.15, 0) }
        XCTAssertGreaterThan(f.shift("p", "か").x, 0.1); XCTAssertEqual(f.aim("p", 74, 27, 1, keys, prior: none), 0); XCTAssertEqual(f.aim("q", 74, 27, 1, keys, prior: none), 1)
        XCTAssertEqual(f.way("p", -10, 2, prior: { _ in nil }), 1); XCTAssertEqual(f.way("p", 1, -20, prior: { _ in nil }), 2)
        for _ in 0..<60 { f.flick("p", 2, -8, -12) }; XCTAssertEqual(f.way("p", -12.5, -11, prior: { _ in nil }), 2)
        XCTAssertEqual(try! JSONDecoder().decode(Finger.self, from: JSONEncoder().encode(f)), f)
        let v = Likely.kana("と", ["あ", "い", "う", "え", "お"])!; print("KANA と→ \(v)"); XCTAssertGreaterThan(v[2], v[3]); XCTAssertNil(Likely.kana("漢", ["あ"])); XCTAssertGreaterThan(Likely.roma("k", "a")!, Likely.roma("k", "s")!)
        XCTAssertGreaterThan(c.english.letters("tomorro", nil)["w"] ?? 0, 0.9)
    }
}
