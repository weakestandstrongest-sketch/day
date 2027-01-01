import XCTest
@testable import HibiKeysCore

/// 自分で登録した言葉は、そのよみを打ったら、いつもいちばん先に出る
final class WordsTests: XCTestCase {
    func testOwn() {
        let c = Composer(memory: nil)
        func put(_ s: String) -> String { c.settle(); for x in s { c.typeKana(String(x)) }; return c.text }
        c.kanji.setWords([UserWord(w: "鷹梨", r: "たかなし", own: true), UserWord(w: "me@example.com", r: "めあど", own: true), UserWord(w: "第3ゼミ室", r: "ぜみしつ", own: true), UserWord(w: "応用数理研究会", r: "okk", own: true), UserWord(w: "雨宮", r: "あめ", own: true)])
        XCTAssertEqual(put("たかなし"), "鷹梨"); XCTAssertEqual(put("たかなしさん"), "鷹梨さん"); XCTAssertEqual(put("めあどを"), "me@example.comを")
        XCTAssertEqual(c.segs.first?.kana, "めあど"); XCTAssertEqual(c.options(0).first?.text, "me@example.com")
        XCTAssertFalse(put("あめりかにいく").contains("雨宮"), c.text)
        for s in ["たかなしさんにあう", "きょうはたかなしさんとごはん", "めあどをおしえて", "ぜみしつのかぎをかりた", "ごごはぜみしつにいる", "あめがふる", "しらないあめだま"] { print("OWN \(s) → \(put(s)) \(c.segs.map(\.text))") }
        for _ in 0..<40 { c.backspace() }; XCTAssertTrue(c.isEmpty)
        for x in "okk" { c.typeAbc(String(x)) }; XCTAssertEqual(c.text, "okk"); XCTAssertEqual(c.options(0).prefix(2).map(\.text), ["okk", "応用数理研究会"])
        c.kanji.setWords([]); XCTAssertNotEqual(put("たかなし"), "鷹梨")
    }
}
