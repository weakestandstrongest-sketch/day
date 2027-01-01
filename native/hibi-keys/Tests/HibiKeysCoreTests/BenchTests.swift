import XCTest
import KanaKanjiConverterModuleWithDefaultDictionary
@testable import HibiKeysCore

/// 公開の問題集で、いまの変換の答えと、候補（N）を書き出す
final class BenchTests: XCTestCase {
    struct Q: Codable { var id: String; var ctx: String; var kana: String }
    struct A: Codable { var id: String; var top: String; var list: [String]; var cost: [Float]; var segs: [String]; var ms: Double; var cuts: [[String]]; var opts: [String: [[String]]] }
    func testBench() throws {
        guard let d = ProcessInfo.processInfo.environment["IME_DIR"] else { return }
        let u = URL(fileURLWithPath: d), qs = try JSONDecoder().decode([Q].self, from: Data(contentsOf: u.appendingPathComponent("q.json")))
        let c = Composer(memory: nil), k = Kanji(memory: nil); var out: [A] = []
        for q in qs {
            c.settle(); for x in q.kana { c.typeKana(String(x)) }
            let t = Date(), l = k.bench(q.kana, 40), ms = Date().timeIntervalSince(t) * 1000
            out.append(A(id: q.id, top: c.text, list: l.list.map(\.0), cost: l.list.map(\.1), segs: c.segs.map(\.text), ms: ms, cuts: l.cuts, opts: l.opts.mapValues { $0.map { [$0.0, String($0.1)] } }))
        }
        try JSONEncoder().encode(out).write(to: u.appendingPathComponent("a.json"))
    }
}
