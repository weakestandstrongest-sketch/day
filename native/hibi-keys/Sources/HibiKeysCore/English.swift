import Foundation

/// アメリカ英語の予測とスペル直し。english-us.txt：語・よく使う度合い（0〜99、- は候補に出さない語）・次に来やすい語
public final class English {
    private var b: [UInt8] = [], at: [Int32] = [], level: [Int16] = []
    private let uk: [String: String]
    /// 自分で使った語（回数）。2回で「知っている語」になる
    public var own: [String: Int] = [:]
    public var count: Int { at.count }

    public init() {
        func file(_ n: String) -> Data { Bundle.module.url(forResource: n, withExtension: "txt").flatMap { try? Data(contentsOf: $0) } ?? Data() }
        var m: [String: String] = [:]
        for l in String(decoding: file("english-uk"), as: UTF8.self).split(separator: "\n") { let p = l.split(separator: "\t"); if p.count == 2 { m[String(p[0])] = String(p[1]) } }
        uk = m; b = [UInt8](file("english-us")); at.reserveCapacity(47000); level.reserveCapacity(47000)
        var i = 0
        while i < b.count {
            at.append(Int32(i)); while i < b.count, b[i] != 9 { i += 1 }
            i += 1; var neg = false, n: Int16 = 0; if i < b.count, b[i] == 45 { neg = true; i += 1 }
            while i < b.count, b[i] != 9 { n = n * 10 + Int16(b[i] - 48); i += 1 }
            level.append(neg ? -n - 1 : n); while i < b.count, b[i] != 10 { i += 1 }; i += 1
        }
    }

    // ---- 表を引く
    private func length(_ i: Int) -> Int { var n = 0, p = Int(at[i]); while b[p] != 9 { p += 1; n += 1 }; return n }
    private func word(_ i: Int) -> String { let s = Int(at[i]); return String(decoding: b[s..<(s + length(i))], as: UTF8.self) }
    /// p 以上の、はじめの場所
    private func lower(_ p: [UInt8]) -> Int {
        var lo = 0, hi = at.count
        while lo < hi { let m = (lo + hi) / 2; if less(m, p) { lo = m + 1 } else { hi = m } }
        return lo
    }
    private func less(_ i: Int, _ p: [UInt8]) -> Bool {
        var s = Int(at[i]); for c in p { let d = b[s]; if d == 9 { return true }; if d != c { return d < c }; s += 1 }; return false
    }
    private func starts(_ i: Int, _ p: [UInt8]) -> Bool { var s = Int(at[i]); for c in p { if b[s] != c { return false }; s += 1 }; return true }
    private func find(_ w: String) -> Int? { let p = [UInt8](w.utf8), i = lower(p); return i < at.count && starts(i, p) && b[Int(at[i]) + p.count] == 9 ? i : nil }
    private func range(_ p: [UInt8]) -> Range<Int> { let a = lower(p); guard let l = p.last else { return 0..<at.count }; let e = lower(p.dropLast() + [l + 1]); return a..<max(a, e) }
    private func after(_ w: String) -> [String] {
        guard let i = find(w.lowercased()) else { return [] }
        var p = Int(at[i]), t = 0; while t < 2 { if b[p] == 9 { t += 1 }; p += 1 }
        var e = p; while e < b.count, b[e] != 10 { e += 1 }
        return String(decoding: b[p..<e], as: UTF8.self).split(separator: " ").map(String.init)
    }
    /// アメリカ英語として知っている語か
    public func knows(_ w: String) -> Bool { let l = w.lowercased(); return find(l) != nil || own[l, default: 0] >= 2 }

    // ---- 予測
    private static let first = ["i", "the", "i'm", "it", "what", "we", "how", "thanks"], common = ["the", "to", "and", "a", "i", "in"]
    /// 次に来そうな語。before：前の語（文のはじめなら nil）
    public func next(_ before: String?) -> [String] {
        var o = before.map(after) ?? Self.first; for w in Self.common where o.count < 6 && !o.contains(w) && w != before?.lowercased() { o.append(w) }
        return o.prefix(6).map { shape($0, before == nil ? .first : .plain) }
    }
    /// 打ちかけの語の候補（いちばん合いそうな順）。打ったままの字は入れない
    public func suggest(_ typed: String, _ before: String?, _ n: Int = 6) -> [String] {
        let t = typed.lowercased(), p = [UInt8](t.utf8); guard !p.isEmpty, p.allSatisfy({ $0 == 39 || (97...122).contains($0) }) else { return [] }
        let nx = Set(before.map(after) ?? Self.first); var s: [String: Double] = [:]
        func bonus(_ w: String) -> Double { (nx.contains(w) ? 3 : 0) + min(Double(own[w, default: 0]), 5) * 0.5 }
        // 続き
        var top: [(Int, Double)] = []
        for i in range(p) where level[i] >= 0 {
            let v = Double(level[i]) * 0.14; if top.count < 40 { top.append((i, v)); if top.count == 40 { top.sort { $0.1 > $1.1 } } }
            else if v > top[39].1 { var k = 39; while k > 0, top[k - 1].1 < v { k -= 1 }; top.insert((i, v), at: k); top.removeLast() }
        }
        for (i, v) in top { let w = word(i); if w != t { s[w] = v + bonus(w) - 0.12 * Double(w.utf8.count - p.count) } }
        for w in nx where w.hasPrefix(t) && w != t { if let i = find(w), level[i] >= 0 { s[w] = Double(level[i]) * 0.14 + bonus(w) } }
        for (w, k) in own where k >= 2 && w.hasPrefix(t) && w != t { s[w] = max(s[w] ?? 0, 9 + bonus(w)) }
        // 打ちまちがい
        for (w, v, _) in near(p) where w != t { s[w] = max(s[w] ?? -99, v + bonus(w)) }
        if let w = uk[t] { s[w] = 40 }; if let w = Self.short[t] { s[w] = 41 }
        let k = kind(typed); return s.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n).map { shape($0.key, k) }
    }
    /// 空白を押したときの直し。自信があるときだけ（知っている語・大文字だけの語は、さわらない）
    public func fix(_ typed: String, _ before: String?) -> String? {
        let t = typed.lowercased(), p = [UInt8](t.utf8), k = kind(typed)
        guard k != .other, p.allSatisfy({ $0 == 39 || (97...122).contains($0) }), own[t, default: 0] < 2 else { return nil }
        if t == "i" { return typed == "i" ? "I" : nil }
        if k != .upper, let w = Self.short[t] ?? uk[t] { return shape(w, k) }
        if find(t) != nil { let w = shape(t, k); return k == .plain && w != typed ? w : nil } // monday → Monday
        guard k != .upper, p.count >= 3 else { return nil }
        let nx = Set(before.map(after) ?? Self.first), c = near(p).filter { level[find($0.0)!] >= 20 }.map { ($0.0, $0.1 + (nx.contains($0.0) ? 2.5 : 0), $0.2) }.sorted { $0.1 > $1.1 }
        guard let a = c.first, a.2 <= (p.count <= 4 ? 0.75 : p.count <= 6 ? 1.05 : 1.7) else { return nil }
        if c.count > 1, a.1 - c[1].1 < 0.9 { return nil }
        return shape(a.0, k)
    }
    private static let short = ["im": "i'm", "ive": "i've", "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't", "doesnt": "doesn't", "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't", "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't", "havent": "haven't", "hasnt": "hasn't", "thats": "that's", "whats": "what's", "theres": "there's", "youre": "you're", "theyre": "they're", "youve": "you've", "weve": "we've", "alot": "a lot"]

    // ---- 打ちまちがい
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { Array($0.utf8) }
    private static let spot: [Double] = { var o = [Double](repeating: -9, count: 512); for (r, l) in rows.enumerated() { for (i, c) in l.enumerated() { o[Int(c) * 2] = Double(i) + [0, 0.5, 1.5][r]; o[Int(c) * 2 + 1] = Double(r) } }; return o }()
    private static func beside(_ a: UInt8, _ c: UInt8) -> Bool { let x = spot[Int(a) * 2] - spot[Int(c) * 2], y = spot[Int(a) * 2 + 1] - spot[Int(c) * 2 + 1]; return abs(x) <= 1.05 && abs(y) <= 1.05 }
    /// 近いつづりの語：(語, 点, ちがいの大きさ)
    private func near(_ p: [UInt8]) -> [(String, Double, Double)] {
        guard p.count >= 3, p.count <= 20 else { return [] }
        var o: [(Int, Double, Double)] = [], q = [Double](repeating: 0, count: 24), r = q, u = q
        let most = p.count <= 4 ? 1.05 : 2.05, m = p.count
        for i in at.indices where level[i] >= 0 {
            let s = Int(at[i]), f = b[s]; guard f == p[0] || f == p[1] || Self.beside(f, p[0]) else { continue }
            var n = 0; while b[s + n] != 9 { n += 1; if n > m + 2 { break } }
            guard n >= m - 2, n <= m + 2 else { continue }
            for j in 0...m { q[j] = Double(j) }; var ok = true
            for x in 1...n {
                let c = b[s + x - 1], prev = x > 1 ? b[s + x - 2] : 0; r[0] = Double(x); var low = r[0]
                for y in 1...m {
                    let d = p[y - 1]; var v = q[y - 1] + (c == d ? 0 : Self.beside(c, d) ? 0.7 : 1.15)
                    v = min(v, q[y] + (c == 39 ? 0.2 : c == prev ? 0.55 : 0.9))                                    // 打ちもらし
                    v = min(v, r[y - 1] + (y > 1 && p[y - 2] == d ? 0.55 : 0.95))                                      // よぶん
                    if x > 1, y > 1, c == p[y - 2], prev == d { v = min(v, u[y - 2] + 0.6) }                        // 入れちがい
                    r[y] = v; low = min(low, v)
                }
                if low > most { ok = false; break }
                swap(&u, &q); swap(&q, &r)
            }
            if ok, q[m] <= most { let first = f == p[0] ? 0 : 0.6; o.append((i, Double(level[i]) * 0.14 - (q[m] + first) * 5, q[m] + first)) }
        }
        return o.sorted { $0.1 > $1.1 }.prefix(12).map { (word($0.0), $0.1, $0.2) }
    }

    // ---- 大文字
    enum Kind { case plain, first, upper, other }
    private func kind(_ t: String) -> Kind {
        if t == t.lowercased() { return .plain }; if t.count > 1, t == t.uppercased() { return .upper }
        return t.dropFirst() == t.dropFirst().lowercased() ? .first : .other
    }
    private static let names: [String: String] = {
        var m = ["iphone": "iPhone", "youtube": "YouTube", "tiktok": "TikTok", "wifi": "Wi-Fi", "tv": "TV", "usa": "USA", "uk": "UK", "nyc": "NYC", "lol": "lol", "usb": "USB", "pdf": "PDF", "dvd": "DVD"]
        for w in "monday tuesday wednesday thursday friday saturday sunday january february april june july august september october november december english american america japanese japan tokyo osaka kyoto korean korea seoul chinese china british britain england london french france paris german germany berlin spanish spain italian italy canada canadian mexico mexican australia australian india indian asia asian europe european africa african york california texas florida chicago boston hawaii christmas halloween thanksgiving easter internet google instagram twitter facebook netflix amazon spotify john james david michael mike robert mary emily sarah".split(separator: " ") { let s = String(w); m[s] = s.prefix(1).uppercased() + s.dropFirst() }
        return m
    }()
    private func shape(_ w: String, _ k: Kind) -> String {
        var s = Self.names[w] ?? w; if s == "i" || s.hasPrefix("i'") { s = "I" + s.dropFirst() }
        switch k { case .upper: return s.uppercased(); case .first: return s == w || s.first?.isUppercase == true ? s.prefix(1).uppercased() + s.dropFirst() : s; default: return s }
    }

    /// 次の1字の見込み（0〜1）。境目を押したときの、キーの選び方に使う
    public func letters(_ typed: String, _ before: String?) -> [Character: Double] {
        let p = [UInt8](typed.lowercased().utf8); var o = [Double](repeating: 0, count: 128), all = 0.0
        for i in range(p) { let c = b[Int(at[i]) + p.count]; let v = exp(Double(abs(Int(level[i]))) * 0.14); all += v; if c < 128, c != 9 { o[Int(c)] += v } }
        guard all > 0 else { return [:] }
        for w in before.map(after) ?? Self.first { let u = [UInt8](w.utf8); if u.count > p.count, u.starts(with: p) { o[Int(u[p.count])] += all * 0.12 } }
        let sum = o.reduce(0, +); guard sum > 0 else { return [:] }
        var r: [Character: Double] = [:]; for c in 97...122 { r[Character(UnicodeScalar(UInt8(c)))] = o[c] / sum }
        return r
    }
}
