import XCTest
@testable import HibiKeysCore
/// 覚えた言葉が多いときの、区切りのまちがい
final class BenchTests: XCTestCase {
    struct Q: Codable { var id: String; var ctx: String; var kana: String }
    struct A: Codable { var id: String; var top: String }
    static let words: [(String, String)] = [("いえ","家"),("ない","内"),("うち","内"),("まえ","前"),("なか","中"),("いま","今"),("なに","何"),("あと","後"),("いみ","意味"),("かい","会"),("かい","回"),("きょう","今日"),("あした","明日"),("ひと","人"),("とき","時"),("こと","事"),("ほう","方"),("みせ","店"),("えき","駅"),("くるま","車"),("いけ","池"),("め","目"),("て","手"),("き","木"),("え","絵"),("き","気"),("ひ","日"),("かえ","替え"),("あい","愛"),("かお","顔"),("こえ","声"),("うえ","上"),("した","下"),("そと","外"),("がくせい","学生"),("だいがく","大学"),("じゅぎょう","授業"),("せんせい","先生"),("ともだち","友達"),("でんわ","電話"),("つうわ","通話"),("べんきょう","勉強"),("しけん","試験"),("いし","石"),("なつ","夏"),("ふゆ","冬"),("いぬ","犬"),("ねこ","猫"),("みち","道"),("かね","金"),("しごと","仕事"),("かいしゃ","会社"),("きかい","機会"),("いがい","意外"),("さき","先"),("もの","物"),("ところ","所"),("やま","山"),("かわ","川"),("うみ","海"),("そら","空"),("あめ","雨"),("ゆき","雪"),("かぜ","風"),("はな","花"),("いろ","色"),("おと","音"),("ほん","本"),("じ","字"),("な","名"),("み","身"),("ね","値"),("は","歯"),("ま","間"),("す","巣"),("しんかい","新解")]
    static let asks: [(String, [String])] = [("いえないから",["言えないから"]),("いえないよ",["言えないよ"]),("いえないけど",["言えないけど"]),("それはいえないから",["それは言えないから"]),("いけないから",["行けないから","いけないから"]),("みえないから",["見えないから"]),("あえないから",["会えないから"]),("かえないから",["買えないから","変えないから","帰えないから"]),("きえないから",["消えないから"]),("いえなかった",["言えなかった"]),("まだいえない",["まだ言えない"]),("なにもいえない",["何も言えない"]),("いわないから",["言わないから"]),("あわないから",["合わないから","会わないから"]),("きめないと",["決めないと"]),("かかないと",["書かないと"]),("よめないから",["読めないから"]),("ねないから",["寝ないから"]),("でないから",["出ないから"]),("みないから",["見ないから"]),("こないから",["来ないから"]),("つかわないから",["使わないから"]),("はなせないから",["話せないから"]),("まてないから",["待てないから"]),("いえからでる",["家から出る"]),("いえにかえる",["家に帰る"]),("いえないのそうじ",["家内の掃除"]),("かいものにいく",["買い物に行く"]),("きになるから",["気になるから"]),("うちにきて",["家に来て","うちに来て"]),("かえりたくない",["帰りたくない"]),("まえからおもってた",["前から思ってた"])]
    func testBench() throws {
        guard let d = ProcessInfo.processInfo.environment["IME_DIR"] else { return }
        let part = Int(ProcessInfo.processInfo.environment["PART"] ?? "0")!, learn = part > 0, mode = max(0, part - 1)
        let u = URL(fileURLWithPath: d), mem = u.appendingPathComponent("mem\(part)"), c = Composer(memory: learn ? mem : nil); c.kanji.budget = 9; XCTAssertNotNil(c.kanji.judge)
        if learn { var n = 0; for _ in 0..<2 { for (k, w) in Self.words { c.settle(); c.typeKana(k); if let p = c.options(0).first(where: { $0.text == w && $0.from != nil }), c.segs.count == 1 { c.pick(0, p); n += 1 }; c.settle() } }; print("PART", part, "taught", n) }
        c.kanji.mode = mode; var ok = 0
        for (k, w) in Self.asks { c.settle(); c.kanji.trace = k == "いえないから"; if c.kanji.trace { c.typeKana(k); print("DICT", c.kanji.peek(k)) } else { c.typeKana(k) }; c.kanji.trace = false; let y = w.contains(c.text); ok += y ? 1 : 0; if !y { print("PART", part, "NG", w[0], "→", c.segs.map(\.text).joined(separator: "|")) } }
        print("PART", part, "asks", ok, "/", Self.asks.count)
        let qs = try JSONDecoder().decode([Q].self, from: Data(contentsOf: u.appendingPathComponent("q.json"))); var out: [A] = []; c.kanji.budget = 0.3
        for (i, q) in qs.enumerated() where i % 5 < 2 { c.settle(); c.ahead = { q.ctx }; c.typeKana(q.kana); out.append(A(id: q.id, top: c.text)) ; for _ in 0..<80 where !c.isEmpty { c.backspace() } }
        try JSONEncoder().encode(out).write(to: u.appendingPathComponent("a\(part).json"))
    }
}
