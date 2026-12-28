import Foundation

/// ローマ字 → ひらがな の表。
enum Romaji {
    static let table: [String: String] = {
        var t: [String: String] = ["a": "あ", "i": "い", "u": "う", "e": "え", "o": "お", "nn": "ん", "n'": "ん", "xn": "ん", "-": "ー",
                                   "shi": "し", "chi": "ち", "tsu": "つ", "fu": "ふ", "ji": "じ", "wa": "わ", "wo": "を", "wi": "うぃ", "we": "うぇ",
                                   "ya": "や", "yu": "ゆ", "yo": "よ", "ye": "いぇ", "xtu": "っ", "xtsu": "っ", "ltu": "っ", "ltsu": "っ", "xwa": "ゎ", "lwa": "ゎ",
                                   "vu": "ゔ", "va": "ゔぁ", "vi": "ゔぃ", "ve": "ゔぇ", "vo": "ゔぉ", "twu": "とぅ", "dwu": "どぅ", "thi": "てぃ", "dhi": "でぃ", "dhu": "でゅ", "thu": "てゅ",
                                   "tsa": "つぁ", "tsi": "つぃ", "tse": "つぇ", "tso": "つぉ", "che": "ちぇ", "she": "しぇ", "je": "じぇ", "wha": "うぁ", "who": "うぉ"]
        func row(_ c: String, _ k: String) { for (v, x) in zip(["a", "i", "u", "e", "o"], k) { t[c + v] = String(x) } }
        row("k", "かきくけこ"); row("s", "さしすせそ"); row("t", "たちつてと"); row("n", "なにぬねの"); row("h", "はひふへほ"); row("m", "まみむめも"); row("r", "らりるれろ")
        row("g", "がぎぐげご"); row("z", "ざじずぜぞ"); row("d", "だぢづでど"); row("b", "ばびぶべぼ"); row("p", "ぱぴぷぺぽ"); row("x", "ぁぃぅぇぉ"); row("l", "ぁぃぅぇぉ")
        row("c", "かしくせこ")
        for (c, k) in [("ky", "き"), ("gy", "ぎ"), ("sy", "し"), ("zy", "じ"), ("ty", "ち"), ("cy", "ち"), ("dy", "ぢ"), ("ny", "に"), ("hy", "ひ"), ("by", "び"), ("py", "ぴ"), ("my", "み"), ("ry", "り"), ("jy", "じ"), ("fy", "ふ")] {
            for (v, x) in [("a", "ゃ"), ("u", "ゅ"), ("o", "ょ"), ("e", "ぇ"), ("i", "ぃ")] { t[c + v] = k + x }
        }
        for (c, k) in [("sh", "し"), ("ch", "ち"), ("j", "じ")] { for (v, x) in [("a", "ゃ"), ("u", "ゅ"), ("o", "ょ")] { t[c + v] = k + x } }
        for (v, x) in [("a", "ぁ"), ("i", "ぃ"), ("e", "ぇ"), ("o", "ぉ")] { t["f" + v] = "ふ" + x }
        for (v, x) in [("a", "ゃ"), ("u", "ゅ"), ("o", "ょ")] { t["xy" + v] = x; t["ly" + v] = x }
        return t
    }()
    /// 打ちかけ（"ky" "sh" など）
    static let starts: Set<String> = Set(table.keys.flatMap { k in (1..<max(k.count, 2)).map { String(k.prefix($0)) } }.filter { !"aiueo-".contains($0) })
    /// 日本語ではあまり使わない打ち方（英語かどうかを見分けるときに重くする）
    static func odd(_ r: String) -> Bool {
        guard let c = r.first else { return false }
        return (c == "c" && !r.hasPrefix("ch")) || c == "l" || c == "x" || (c == "v" && r != "vu") || r.hasPrefix("th") || r.hasPrefix("wh")
    }
}

/// 打った文字のかたまり。日本語なら kana、英語なら latin。
public struct Atom: Equatable {
    public var text: String
    public var latin: Bool
    /// 打ったままのローマ字（フリックのときは空）
    public var raw: String
    public init(_ text: String, latin: Bool = false, raw: String = "") { self.text = text; self.latin = latin; self.raw = raw }
}

/// ローマ字の列を、日本語と英語に分ける。「mainnimergeshite」→ main／に／merge／して
public final class Mixer {
    private var words: [String] = []
    private var cost: [String: Float] = [:]
    private let proper: [String: String] = ["iphone": "iPhone", "ipad": "iPad", "ios": "iOS", "github": "GitHub", "youtube": "YouTube", "line": "LINE", "wifi": "Wi-Fi", "javascript": "JavaScript", "instagram": "Instagram", "google": "Google", "android": "Android", "airpods": "AirPods", "macbook": "MacBook", "pdf": "PDF", "url": "URL", "gmail": "Gmail", "chatgpt": "ChatGPT", "tiktok": "TikTok", "netflix": "Netflix", "twitter": "Twitter", "zoom": "Zoom", "iphoneair": "iPhone Air"]
    /// ローマ字としても読めるが、英語のことがほとんどの語
    private let sure: Set<String> = ["main", "issue", "youtube", "notion", "gemini", "wifi"]
    /// 使う人が「英語」と教えた語
    public var taught: Set<String> = []
    private let maxLen = 16

    public init() {
        guard let u = Bundle.module.url(forResource: "english", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return }
        words.reserveCapacity(40000)
        for l in s.split(separator: "\n") {
            guard let c = l.last, let lv = Float(String(c)) else { continue }
            let w = String(l.dropLast()); words.append(w); cost[w] = lv
        }
    }

    func isWord(_ w: String) -> Bool { cost[w] != nil }
    private func isPrefix(_ p: String) -> Bool {
        var a = 0, b = words.count
        while a < b { let m = (a + b) / 2; if words[m] < p { a = m + 1 } else { b = m } }
        return a < words.count && words[a].hasPrefix(p)
    }
    /// 全部ローマ字として読めるときの、かなの数
    private func morae(_ w: String) -> Float? {
        let c = Array(w); var i = 0; var n: Float = 0
        while i < c.count {
            var hit = false
            for l in stride(from: min(4, c.count - i), through: 1, by: -1) {
                let s = String(c[i..<i + l]); if let _ = Romaji.table[s] { if Romaji.odd(s) { return nil }; n += 1; i += l; hit = true; break }
            }
            if hit { continue }
            if c[i] == "n" { n += 1; i += 1; continue }
            if i + 1 < c.count, c[i] == c[i + 1], c[i].isLetter { n += 0.5; i += 1; continue }
            return nil
        }
        return n
    }

    public func split(_ raw: String) -> [Atom] {
        let src = Array(raw), c = Array(raw.lowercased()), n = c.count
        guard n > 0, src.count == n else { return raw.isEmpty ? [] : [Atom(raw, latin: true, raw: raw)] }
        var best = [Float](repeating: .infinity, count: n + 1), from = [Int](repeating: 0, count: n + 1), out = [Atom?](repeating: nil, count: n + 1)
        best[0] = 0
        func go(_ i: Int, _ l: Int, _ k: Float, _ a: Atom) { if best[i] + k < best[i + l] { best[i + l] = best[i] + k; from[i + l] = i; out[i + l] = a } }
        func ascii(_ ch: Character) -> Bool { ch.isASCII && ch.isLetter }
        for i in 0..<n where best[i] < .infinity {
            let ch = c[i], up = src[i] != c[i]
            func r(_ l: Int) -> String { String(src[i..<i + l]) }
            if !ascii(ch) {
                if ch == "-", i > 0, !up { go(i, 1, 0.6, Atom("ー", raw: "-")); go(i, 1, 1.4, Atom("-", latin: true, raw: "-")) }
                else if ch == "'" { go(i, 1, 1, Atom("'", latin: true, raw: "'")) }
                else if ch.isNumber { go(i, 1, 0.2, Atom(String(ch), raw: r(1))) }
                else { go(i, 1, 0.2, Atom(Self.mark[ch] ?? String(ch), raw: r(1))) }
                continue
            }
            // 日本語
            if !up {
                for (w, k) in Self.easy where i + w.count <= n && String(c[i..<i + w.count]) == w { go(i, w.count, Float(k.count) * 0.8, Atom(k, raw: r(w.count))) }
                for l in 1...min(4, n - i) where !(1..<l).contains(where: { src[i + $0] != c[i + $0] }) {
                    let s = String(c[i..<i + l])
                    if let k = Romaji.table[s] { go(i, l, Romaji.odd(s) ? 3.6 : 1, Atom(k, raw: r(l))) }
                    if i + l == n, s != "n", Romaji.starts.contains(s) { go(i, l, 0.6 + 0.4 * Float(l - 1), Atom(s, raw: r(l))) }
                }
                if ch == "n", i + 1 == n || !"aiueoyn'".contains(c[i + 1]) { go(i, 1, 1, Atom("ん", raw: r(1))) }
                if i + 1 < n, c[i + 1] == ch, !"aiueon".contains(ch) {
                    go(i, 1, 0.5, Atom("っ", raw: r(1)))
                } else if ch == "t", i + 2 < n, c[i + 1] == "c", c[i + 2] == "h" { go(i, 1, 0.5, Atom("っ", raw: r(1))) }
            }
            // 英語
            var l = 2
            while l <= min(maxLen, n - i), ascii(c[i + l - 1]) || c[i + l - 1] == "'" {
                let w = String(c[i..<i + l])
                let end = i + l == n
                if taught.contains(w) { go(i, l, max(0.4, (morae(w) ?? 9) * 0.9 - 0.4), Atom(show(w, r(l)), latin: true, raw: r(l))) }
                else if let lv = cost[w] {
                    let m = sure.contains(w) ? morae(w) : nil
                    if up { go(i, l, l < 3 ? 2 : 0.5, Atom(show(w, r(l)), latin: true, raw: r(l))) }
                    else if let m { go(i, l, m * 0.9 - 0.3, Atom(show(w, r(l)), latin: true, raw: r(l))) }
                    else if morae(w) == nil { go(i, l, 2.8 + 0.4 * lv, Atom(show(w, r(l)), latin: true, raw: r(l))) }
                } else if end, l >= 3, !up, isPrefix(w), morae(w) == nil { go(i, l, 3.4, Atom(r(l), latin: true, raw: r(l))) }
                l += 1
            }
            if up { // 大文字で始めたら、英字のまま
                var l = 1
                while i + l <= n, ascii(c[i + l - 1]) { go(i, l, 1.2 + 0.3 * Float(l), Atom(r(l), latin: true, raw: r(l))); l += 1 }
            }
            go(i, 1, 8, Atom(r(1), latin: true, raw: r(1)))
        }
        var a: [Atom] = []; var i = n
        while i > 0 { a.append(out[i]!); i = from[i] }
        return tidy(a.reversed())
    }
    /// 「nn」のあとに母音が続くと、きまりどおりでは「みんあ」になる語
    static let easy: [(String, String)] = [("konnichi", "こんにち"), ("minna", "みんな"), ("onna", "おんな"), ("anna", "あんな"), ("donna", "どんな"), ("konna", "こんな"), ("sonna", "そんな")]
    static let mark: [Character: String] = [",": "、", ".": "。", "!": "！", "?": "？", "[": "「", "]": "」", "/": "・", "~": "〜", " ": " "]

    private func show(_ w: String, _ typed: String) -> String { typed == w ? (proper[w] ?? typed) : typed }

    /// 英字のとなりの数字・記号・空白を整え、英字が続いたらひとつにまとめる
    private func tidy(_ a: [Atom]) -> [Atom] {
        // 空白で区切られた「to」「i」などは、となりが英語なら英語に
        var parts: [[Atom]] = [[]]
        for x in a { if x.raw == " " { parts.append([x]); parts.append([]) } else { parts[parts.count - 1].append(x) } }
        let gap = { (p: [Atom]) in p.count == 1 && p[0].raw == " " }
        let eng = { (p: [Atom]) in !p.isEmpty && p.allSatisfy { $0.latin } }
        for _ in 0..<2 {
            for k in parts.indices where !gap(parts[k]) && !parts[k].isEmpty && !eng(parts[k]) {
                let raw = parts[k].map(\.raw).joined(), w = raw.lowercased()
                guard w == "i" || w == "a" || (cost[w] ?? 9) <= 2 else { continue }
                if (k >= 2 && eng(parts[k - 2])) || (k + 2 < parts.count && eng(parts[k + 2])) { parts[k] = [Atom(w == "i" ? "I" : raw, latin: true, raw: raw)] }
            }
        }
        let b = parts.flatMap { $0 }
        var o: [Atom] = []
        for (k, x) in b.enumerated() {
            var x = x
            let prev = o.last, next = k + 1 < b.count ? b[k + 1] : nil
            if x.raw == " " {
                if prev?.latin == true || next?.latin == true { x = Atom(" ", latin: true, raw: " ") } else { x.text = "　" }
            } else if x.raw.count == 1, let ch = x.raw.first, !x.latin, prev?.latin == true, prev?.text != " " {
                if ch.isNumber || (".,!?/-".contains(ch) && next?.latin == true) || (".-/".contains(ch) && next?.raw.first?.isNumber == true) { x = Atom(x.raw, latin: true, raw: x.raw) }
            } else if x.raw == ".", prev?.raw.last?.isNumber == true, next?.raw.first?.isNumber == true { x.text = "." }
            if x.latin, let p = prev, p.latin, x.text != " ", p.text.last != " ", x.raw.count == 1 || p.raw.count == 1 || x.raw.first?.isNumber == true { o[o.count - 1] = Atom(p.text + x.text, latin: true, raw: p.raw + x.raw) }
            else { o.append(x) }
        }
        return o
    }
}
