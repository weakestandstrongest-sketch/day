import XCTest
@testable import HibiKeysCore
#if canImport(Glibc)
import Glibc
#endif
/// 公開の問題集で、本物の打ちかた（1字ずつ）の答えと、1打ちの時間を書き出す
final class BenchTests: XCTestCase {
    struct Q: Codable { var id: String; var ctx: String; var kana: String }
    struct A: Codable { var id: String; var top: String; var segs: [String]; var ms: [Double]; var first: [String]; var lm: Float }
    func testBench() throws {
        guard let d = ProcessInfo.processInfo.environment["IME_DIR"] else { return }
        let u = URL(fileURLWithPath: d), qs = try JSONDecoder().decode([Q].self, from: Data(contentsOf: u.appendingPathComponent("q.json")))
        let part = Int(ProcessInfo.processInfo.environment["PART"] ?? "0")!
        func rss() -> Int { Int((try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8))?.split(separator: " ")[1] ?? "0")! * 4 }
        let r0 = rss(), c = Composer(memory: nil); c.kanji.budget = 9; var out: [A] = []; XCTAssertNotNil(c.kanji.judge)
        c.kanji.tip = 1; c.kanji.budget = [9, 9, 0.07][part]; c.kanji.opts = [8, 16, 16][part]
        for (i, q) in qs.enumerated() where i % 5 < 2 {
            c.settle(); c.ahead = { q.ctx }; var ms: [Double] = []
            if i % 35 == 0 { for x in q.kana { let t = Date(); c.typeKana(String(x)); ms.append(Date().timeIntervalSince(t) * 1000) } } else { c.typeKana(q.kana) }
            out.append(A(id: q.id, top: c.text, segs: c.segs.map(\.text), ms: ms, first: c.options(c.at).prefix(3).map(\.text), lm: 0)); if c.text.contains("口式") { print("SCORE 口式", c.kanji.why(q.kana, q.ctx)) }
        }
        print("SCORE rss KB", r0, rss())
        try JSONEncoder().encode(out).write(to: u.appendingPathComponent("a\(part).json"))
    }
}
