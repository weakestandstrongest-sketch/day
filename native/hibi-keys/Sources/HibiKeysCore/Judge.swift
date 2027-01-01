import Foundation
import HibiLM

/// 前の文とのつながりから、どの字の並びが自然かを量る（mitsume-v1-nano）。すべてこの iPhone の中。
/// モデルがないとき・読めないときは作れないので、前の文を見ない変換のままになる。
final class Judge {
    private let m: OpaquePointer
    /// 手もとに持っておく前の文
    static let far = 120
    /// このモデルは、あわせて64字までしか習っていない（超えると急に乱れる）。打っている長さに合わせて、前の文を見る長さを決める。
    /// 1字ごとに変えると、前の文を読み直すことになるので、3段だけ
    static func back(_ typed: Int) -> Int { typed <= 30 ? 40 : typed <= 50 ? 24 : 8 }
    init?(_ path: String? = Judge.file) { guard let path, let m = hlm_open(path) else { return nil }; self.m = m }
    deinit { hlm_close(m) }
    static var file: String? { let u = Bundle.module.resourceURL?.appendingPathComponent("model/kana.hlm"); return u.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0.path : nil } }

    /// 前の文を読んだところ。あとの計算の場所が足りなければ、覚えた分を捨ててから読む
    func start(_ ctx: String, need: Int = 420) -> Int32 {
        if hlm_room(m) < Int32(need) { hlm_clear(m) }
        return walk(0, ctx)?.node ?? -1
    }
    /// node のあとに t が続く当てやすさ。floor を下回ると分かったら、そこでやめる
    func walk(_ node: Int32, _ t: String, floor: Float = -.infinity) -> (node: Int32, lp: Float)? {
        var n = node, s: Float = 0, p: Float = 0
        for u in t.unicodeScalars { if s < floor { return nil }; n = hlm_step(m, n, u.value, &p); if n < 0 { return nil }; s += p }
        return (n, s)
    }
    /// 最初の1字だけの当てやすさ
    func first(_ node: Int32, _ t: String) -> Float { var p: Float = 0; guard let u = t.unicodeScalars.first, hlm_step(m, node, u.value, &p) >= 0 else { return -99 }; return p }
    var used: Int { Int(hlm_count(m)) }
    /// ここで語が終わっていそうか（すぐあとに、句読点や助詞が来る見こみ）
    func closes(_ node: Int32) -> Float {
        var s: Float = 0, p: Float = 0
        for u in Self.ends { guard hlm_step(m, node, u, &p) >= 0 else { return -3 }; s += exp(p) }
        return log(max(s, 1e-5))
    }
    private static let ends = "。、！？」…）がをにのはでともへやかねよだ\n".unicodeScalars.map(\.value)
    static func context(_ t: String, typed: Int = 0) -> String {
        let back = back(typed)
        var o = ""; for c in t.suffix(back * 2) { if c.isNewline { if let l = o.last, !"。！？".contains(l) { o.append("。") } } else { o.append(c) } }
        return String(o.suffix(back))
    }
}
