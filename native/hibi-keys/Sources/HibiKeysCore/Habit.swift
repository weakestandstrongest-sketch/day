import Foundation

/// 候補の好み：長押しで「減らす」「出さない」にした言葉と、選ばずにそのまま使った言葉の回数。この iPhone の中だけに残す
public struct Habit: Codable, Equatable {
    /// 後ろのほうに出す言葉 → あと何回選んだら元に戻すか
    public private(set) var less: [String: Int] = [:]
    /// 出さない言葉（新しいものが後ろ）
    public private(set) var never: [String] = []
    /// そのまま使った回数。need 回で覚える（打ちまちがいまで覚えないように）
    private(set) var used: [String: Int] = [:]
    /// 英語で使った語の回数（表にない語だけ）
    var eng: [String: Int]?
    static let need = 3, back = 2
    public init() {}

    private static let joints = ["", "は", "が", "を", "に", "で", "と", "も", "の", "へ", "や", "か", "ね", "よ", "から", "まで", "より", "には", "では", "とは", "だ", "です", "って", "とか"]
    /// 言葉そのものか、それに助詞がついたもの（「端」を出さないなら「端が」も）
    private static func same(_ t: String, _ w: String) -> Bool { t.hasPrefix(w) && (t.count == w.count || (w.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || $0.value == 0x3005 } && joints.contains(String(t.dropFirst(w.count))))) }
    public func isNever(_ t: String) -> Bool { never.contains { Self.same(t, $0) } }
    public func isLess(_ t: String) -> Bool { less.keys.contains { Self.same(t, $0) } }
    func avoids(_ t: String) -> Bool { !(never.isEmpty && less.isEmpty) && (isNever(t) || isLess(t)) }

    public mutating func setLess(_ t: String, _ on: Bool) { if on { less[t] = Self.back } else { less = less.filter { !Self.same(t, $0.key) } } }
    public mutating func setNever(_ t: String, _ on: Bool) { never.removeAll { $0 == t }; if on { never.append(t); less[t] = nil; used = used.filter { !Self.same($0.key, t) } } }
    /// 自分で選んだ：減らしていた言葉は、少しずつ元に戻す
    mutating func chose(_ t: String) { for (k, n) in less where Self.same(t, k) { less[k] = n > 1 ? n - 1 : nil } }
    /// そのまま使った。覚えてよい回数になったら true
    mutating func use(_ t: String) -> Bool {
        if used.count > 600, used[t] == nil { used = used.filter { $0.value > 1 }; if used.count > 500 { used = [:] } }
        let n = used[t, default: 0] + 1; used[t] = n >= Self.need ? 0 : n; return n >= Self.need
    }
    mutating func drop(_ t: String) { used[t] = nil }
    mutating func clear() { less = [:]; used = [:]; eng = nil }
    mutating func wrote(_ w: String, _ n: Int) { var e = eng ?? [:]; if e.count > 400 { e = e.filter { $0.value > 1 }; if e.count > 350 { e = [:] } }; e[w] = min(e[w, default: 0] + n, 9); eng = e }

    /// 候補の並び：出さないものを抜き、減らすものを後ろへ。よみのままの字（keep）は、いつも残す
    func sort(_ p: [Pick], keep: [String] = []) -> [Pick] {
        if never.isEmpty && less.isEmpty { return p }
        let a = p.filter { keep.contains($0.text) || !isNever($0.text) }
        return a.filter { !isLess($0.text) } + a.filter { isLess($0.text) }
    }
}
