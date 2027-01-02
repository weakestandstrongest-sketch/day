import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

public struct UserWord: Codable, Equatable { 
    public var w: String; public var r: String
    /// 自分で登録したもの（予定の名前なら nil）
    public var own: Bool?
    public init(w: String, r: String, own: Bool? = nil) { self.w = w; self.r = r; self.own = own }
}

/// 変換の候補ひとつ
public struct Pick: Equatable {
    public var text: String
    var from: Candidate?
    /// となりの語とまとめて入れかえる候補（別の区切りかた）。left・right は、いっしょに替えるとなりの語の数
    var clauses: [Kanji.Clause]?, left = 0, right = 0, better = false
    init(_ t: String, _ c: Candidate? = nil) { text = t; from = c }
    public static func == (a: Pick, b: Pick) -> Bool { a.text == b.text }
}

extension String {
    var hira: String { String(String.UnicodeScalarView(unicodeScalars.map { (0x30A1...0x30F6).contains($0.value) ? Unicode.Scalar($0.value - 0x60)! : $0 })) }
    /// 半角カタカナ（ぷにけん → ﾌﾟﾆｹﾝ）。かなのほかの字があれば nil
    var half: String? {
        var o = ""; for c in kata.precomposedStringWithCanonicalMapping { guard let h = halves[c] else { return nil }; o += h }
        return o.isEmpty ? nil : o
    }
    var kata: String { String(String.UnicodeScalarView(unicodeScalars.map { (0x3041...0x3096).contains($0.value) ? Unicode.Scalar($0.value + 0x60)! : $0 })) }
}

/// かな → 漢字。すべてこの iPhone の中で行う。
public final class Kanji {
    struct Clause { var kana: String; var text: String; var from: Candidate? }
    private let conv = KanaKanjiConverter.withDefaultDictionary()
    private let units: KanaKanjiConverter.ConversionSessionID
    private var opt: ConvertRequestOptions
    private var runs: [String: (at: Int, clauses: [Clause], more: [Pick])] = [:]
    private var tick = 0
    /// 自分で登録した言葉（よみ → 言葉）。そのよみを打ったら、いつもいちばん先に出す
    private var own: [String: [String]] = [:], ownLong = 0

    /// 前の文とのつながりを見る。なければ nil
    private(set) lazy var judge: Judge? = Judge()
    /// 前の文を見ないようにする
    public func silence() { judge = nil; runs = [:] }
    /// 語ごとの候補の控え（打つたびに同じ語を引き直さない）
    private var words: [String: [Pick]] = [:]
    private var others: [String: [[Clause]]] = [:]
    /// 前の文を見た並べ直しに使ってよい時間（秒）。過ぎたら、そこまででいちばんよいもの
    public var budget = 0.07
    var opts = 8
    /// 試験用：覚えた言葉の数えかたと、文のはじめの「え」「あ」の重さ
    var mode = 1, callOn: Float = 3
    /// 文のはじめの、ひと声（「え、なんで」「あ、そうなの」）
    private static let calls: Set<Character> = ["え", "あ", "お", "わ", "ん", "う"]
    /// 「えっ」「あー」「へー」のような、ひと声だけのもの。いつもひらがなのまま
    private static func voice(_ k: String) -> Bool { k.count < 7 && k.count > 1 && (calls.contains(k.first!) || "はへまねふほいなやよ".contains(k.first!)) && k.dropFirst().allSatisfy { "ーっ〜".contains($0) } }
    /// 「え」＋残りに分けた文と、そのひいき。文のはじめで、残りが3字以上で、いちばんの読みが「画なんで」「ア、そういえば」のように1字の語から始まるときだけ（「終わったよ」「会いたい」を切らないように）
    private func called(_ kana: String, _ ctx: String, _ best: Candidate?) -> [(cl: [Clause], plus: Float)] {
        guard callOn > 0, kana.count > 3, let c = kana.first, Self.calls.contains(c), ctx.last.map({ "。！？!?…\n".contains($0) }) ?? true else { return [] }
        let head = String(c) + kana.dropFirst().prefix { "ーっ".contains($0) }, rest = String(kana.dropFirst(head.count)); guard rest.count > 2, !"んゃゅょぁぃぅぇぉ".contains(rest.first!) else { return [] }
        guard head.contains("ー") || best?.data.first?.ruby.count == head.count else { return [] }
        let plus = head.contains("っ") || (head.count == 1 && "をがはにのもと".contains(rest.first!)) ? 0 : callOn // 「絵を」「絵が」は、絵のことが多い
        return unit(rest).prefix(4).filter { $0.from != nil }.map { ([Clause(kana: head, text: head, from: nil)] + clauses($0.from!, rest), plus) }
    }
    /// 文の終わりの語が、そこで終わっていそうかを、どれだけ重く見るか
    var tip: Float = 1

    /// いつもの書きかた（よみ → 語の並び）
    private var usual: [String: [[String]]] = [:], usualLong = 0
    func setUsual(_ l: [Habit.Lift]) {
        usual = [:]; for x in l where x.parts.allSatisfy({ $0.count == 2 }) { usual[x.kana] = x.parts }
        usualLong = usual.keys.map(\.count).max() ?? 0; runs = [:]
    }
    private func make(_ p: [[String]]) -> [Clause] { p.map { x in Clause(kana: x[0], text: x[1], from: unit(x[0]).first { $0.text == x[1] }?.from) } }
    /// ひと続きのかなが、いつものよみそのものか、それに助詞がついただけのとき
    private func habitual(_ kana: String) -> [Clause]? {
        guard usualLong > 0 else { return nil }; let a = Array(kana)
        for n in stride(from: min(a.count, usualLong), through: 2, by: -1) {
            guard let p = usual[String(a[..<n])] else { continue }; let rest = String(a[n...])
            if rest.isEmpty { return make(p) }; if Self.tails.contains(rest), rest != "せんせい" { return make(p) + [Clause(kana: rest, text: rest, from: nil)] }
        }
        return nil
    }
    /// 文の途中にいつものよみ（＋助詞）があって、両はしが語の切れ目なら、そこを入れかえた文。前後とひどく合わないとき（「はしで食べる」の「橋」など）は、そのまま
    private func lifted(_ cl: [Clause], _ ctx: String) -> [Clause]? {
        guard usualLong > 0, cl.count > 1 else { return nil }
        var now = cl, i = 0, hit = false; let root = judge?.start(ctx) ?? -1
        func score(_ c: [Clause]) -> Float? { root < 0 ? nil : judge?.walk(root, c.map(\.text).joined())?.lp }
        while i < now.count {
            var k = "", found: (Int, [Clause])?
            for j in i..<now.count {
                k += now[j].kana; if k.count > usualLong + 4 { break }
                for t in [""] + Self.tails where k.count - t.count > 1 && k.hasSuffix(t) {
                    guard let p = usual[String(k.dropLast(t.count))] else { continue }
                    var m = make(p); if !t.isEmpty { m[m.count - 1].kana += t; m[m.count - 1].text += t == "せんせい" ? "先生" : t; m[m.count - 1].from = nil }; found = (j, m); break
                }
            }
            guard let (j, m) = found, now[i...j].map(\.text) != m.map(\.text) else { i = (found?.0 ?? i) + 1; continue }
            let new = Array(now[..<i]) + m + Array(now[(j + 1)...])
            if let a = score(now), let b = score(new), b < a - 9 { i = j + 1; continue }
            now = new; hit = true; i += m.count
        }
        return hit ? now : nil
    }

    public init(memory: URL?) {
        units = conv.createSession()
        let tmp = memory ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        opt = ConvertRequestOptions(N_best: 8, requireJapanesePrediction: .manualMix, requireEnglishPrediction: .disabled, keyboardLanguage: .ja_JP,
                                    learningType: memory == nil ? .nothing : .inputAndOutput, maxMemoryCount: 8192, memoryDirectoryURL: tmp, sharedContainerURL: tmp,
                                    textReplacer: .empty, specialCandidateProviders: [], typoCorrectionMode: .disabled, metadata: nil)
        conv.setKeyboardLanguage(.ja_JP)
    }

    public func setWords(_ w: [UserWord]) {
        own = [:]; for x in w.prefix(600) where x.r.count > 1 && !x.w.isEmpty && x.own == true { own[x.r.hira.lowercased(), default: []].insert(x.w, at: 0) } // 新しいものが先
        ownLong = own.keys.map(\.count).max() ?? 0
        conv.importDynamicUserDictionary(w.prefix(600).filter { !$0.r.isEmpty && !$0.w.isEmpty }.map { DicdataElement(word: $0.w, ruby: $0.r.hira.kata, cid: 1288, mid: 501, value: -5) })
        runs = [:]; words = [:]; others = [:]
    }
    private func ask(_ kana: String) -> ConversionResult {
        var c = ComposingText(); c.insertAtCursorPosition(kana, inputStyle: .direct)
        return conv.requestCandidates(c, options: opt)
    }
    private func covers(_ c: Candidate, _ n: Int) -> Bool { c.composingCount == .surfaceCount(n) || c.composingCount == .inputCount(n) }

    /// 語の並びを、選び直しやすい大きさに分ける。辞書には「は雨」「を教えて」のように助詞から始まる語もあるので、助詞のところで切る
    private func clauses(_ c: Candidate, _ kana: String) -> [Clause] {
        guard c.data.map(\.word).joined() == c.text, c.data.map(\.ruby).joined().hira == kana.hira else { return [Clause(kana: kana, text: c.text, from: c)] }
        var out: [Clause] = [], left = Array(kana), data: [DicdataElement] = [], whole = true, before: UInt8 = 3
        func take(_ n: Int) -> String { let k = String(left.prefix(n)); left.removeFirst(min(n, left.count)); return k }
        func open() { close(); out.append(Clause(kana: "", text: "", from: nil)) }
        func close() {
            if !out.isEmpty, whole, let l = data.last { let i = out.count - 1; out[i].from = Candidate(text: out[i].text, value: -5, composingCount: .surfaceCount(out[i].kana.count), lastMid: l.mid, data: data) }
            data = []; whole = true
        }
        func add(_ k: String, _ t: String) { out[out.count - 1].kana += k; out[out.count - 1].text += t }
        for e in c.data {
            let l = UInt8(DicdataStore.wordTypes[e.lcid]), r = UInt8(DicdataStore.wordTypes[e.rcid]), w = Array(e.word), y = Array(e.ruby.hira)
            if out.isEmpty || (l < 2 && before != 0) { open() }
            var n = 0; while n < min(w.count, y.count), w[n] == y[n] { n += 1 }
            if l == 2, n > 0, n < w.count, !out[out.count - 1].text.isEmpty { // 助詞＋漢字
                add(take(n), String(w[..<n])); whole = false; open(); whole = false; add(take(y.count - n), String(w[n...]))
            } else { add(take(y.count), e.word); data.append(e) }
            before = r
        }
        close()
        return left.isEmpty ? out : [Clause(kana: kana, text: c.text, from: c)]
    }
    /// 登録した言葉
    func mine(_ kana: String) -> [String] { own[kana.hira.lowercased()] ?? [] }
    private static let tails = ["が", "を", "に", "で", "と", "も", "の", "は", "へ", "や", "か", "ね", "よ", "から", "まで", "より", "には", "では", "とは", "って", "とか", "だ", "です", "さん", "くん", "ちゃん", "せんせい"]
    /// 登録したよみそのものか、それに助詞がついただけのとき。長いよみから見る
    private func owned(_ kana: String) -> [Clause]? {
        guard ownLong > 0 else { return nil }
        let a = Array(kana)
        for n in stride(from: min(a.count, ownLong), through: 2, by: -1) {
            guard let w = mine(String(a[..<n])).first else { continue }
            let rest = String(a[n...]); if !rest.isEmpty, !Self.tails.contains(rest) { continue }
            return [Clause(kana: String(a[..<n]), text: w, from: nil)] + (rest.isEmpty ? [] : rest == "せんせい" ? [Clause(kana: rest, text: "先生", from: nil)] : [Clause(kana: rest, text: rest, from: nil)])
        }
        return nil
    }
    /// 「10じ」は、いつも「10時」に
    private static func oclock(_ c: Clause) -> Clause {
        guard c.kana.range(of: "^[0-9]{1,2}じ", options: .regularExpression) != nil, let r = c.text.range(of: "^[0-9]{1,2}[次字児事地]", options: .regularExpression) else { return c }
        var c = c; let d = c.text[r].dropLast(); c.text.replaceSubrange(r, with: d + "時"); c.from = nil; return c
    }
    /// ひと続きのかなを変換する（打つたびに呼ぶ）
    func run(_ kana: String, afterLatin: Bool = false, before ctx: String = "") -> (clauses: [Clause], more: [Pick]) {
        tick += 1
        let key = (afterLatin ? "+" : "") + kana + "\n" + ctx
        if let r = runs[key] { runs[key]!.at = tick; return (r.clauses, r.more) }
        let n = kana.count, res = ask(kana)
        if !afterLatin || n > 2, let o = owned(kana) {
            let more = res.predictionResults.prefix(12).map { Pick($0.text, $0) }; runs[key] = (tick, o, more); return (o, more)
        }
        if !afterLatin || n > 2, let o = habitual(kana) {
            let more = res.predictionResults.prefix(12).map { Pick($0.text, $0) }; runs[key] = (tick, o, more); return (o, more)
        }
        let best = res.mainResults.first { covers($0, n) }
        // 「iPhoneで…」の「で」を「出」にしない
        if afterLatin, n > 1, let d = best?.data.first, d.ruby.count == 1, d.word != d.ruby.hira, "でにをがはとのもへ".contains(d.ruby.hira) {
            let p = String(kana.prefix(1)), o = run(String(kana.dropFirst()), before: ctx + p); let cl = [Clause(kana: p, text: p, from: nil)] + o.clauses
            runs[key] = (tick, cl, []); return (cl, [])
        }
        var cl = (n > 1 ? weigh(res.mainResults.filter { covers($0, n) }, kana, ctx) : nil) ?? best.map { clauses($0, kana) } ?? [Clause(kana: kana, text: kana, from: nil)]
        cl = (lifted(cl, ctx) ?? cl).map(Self.oclock)
        if n == 1 || Self.voice(kana) { cl = [Clause(kana: kana, text: kana, from: nil)] } // 1文字だけのうちは、ひらがなのまま
        let more = res.predictionResults.prefix(12).map { Pick($0.text, $0) }
        if runs.count > 24, let old = runs.min(by: { $0.value.at < $1.value.at })?.key { runs[old] = nil }
        runs[key] = (tick, cl, more)
        return (cl, more)
    }
    // ---- 前の文とのつながりで選ぶ
    /// 自分で選んで覚えた言葉・登録した言葉は、少しひいきする
    private func favor(_ p: Pick, _ kana: String, _ lp: Float) -> Float {
        let d = p.from?.data ?? []
        if ownLong > 0, mine(kana).contains(p.text) || d.first.map({ f in mine(f.ruby).contains(f.word) && d.dropFirst().allSatisfy { $0.word == $0.ruby.hira } }) == true { return max(-4 - lp, 2) } // 珍しい字でも負けないように
        guard d.contains(where: { $0.metadata.contains(.isLearned) }) else { return 0 }
        return mode == 0 || d.filter { DicdataStore.wordTypes[$0.lcid] < 2 }.count < 2 ? 4 : 0 // 「家＋内から」のように、覚えた短い語をつないだだけのものは、ひいきしない
    }
    /// 「家｜内」「身｜内」のように、漢字1字の語に「内（ない）」をつないだ、ありそうもない書きかた（「〜ない」の打ち消しのはず）。「社内」「大学内」は、そのまま
    private func odd(_ cl: [Clause]) -> Bool {
        var last = ""
        for c in cl {
            let d = c.from?.data ?? []
            if d.isEmpty { if c.kana.hasPrefix("ない"), c.text.hasPrefix("内"), single(last) { return true }; last = c.text; continue }
            for e in d { if e.ruby.hasPrefix("ナイ"), e.word.hasPrefix("内"), single(last) { return true }; last = e.word }
        }
        return false
    }
    private func single(_ t: String) -> Bool { t.count == 1 && (0x4E00...0x9FFF).contains(t.unicodeScalars.first!.value) }
    /// 区切りかたと、語ごとの候補の組み合わせから、前の文にいちばん合うものを探す
    private func weigh(_ list: [Candidate], _ kana: String, _ ctx: String) -> [Clause]? {
        guard let j = judge, !list.isEmpty, kana.count <= 64 else { return nil }
        struct Way { var cl: [Clause]; var node: Int32; var lp: Float; var gift: Float = 0; var big: Float = 0; var call = false }
        let root = j.start(ctx), t0 = DispatchTime.now().uptimeNanoseconds, wide = 4, gift: Float = 4; guard root >= 0 else { return nil }
        func late() -> Bool { Double(DispatchTime.now().uptimeNanoseconds - t0) > budget * 1e9 }
        let ways = list.prefix(6).map { clauses($0, kana) }; var ends: [Way] = [], cuts: [[String]] = []
        // まず、辞書が出した文をそのまま比べる
        for w in ways {
            var n = Way(cl: w, node: root, lp: 0), ok = true; let top = ends.map(\.lp).max() ?? -.infinity
            for c in w { guard let s = j.walk(n.node, c.text, floor: top - 12 - n.lp) else { ok = false; break }; let f = favor(Pick(c.text, c.from), c.kana, s.lp); n.node = s.node; n.lp += s.lp + f; if f == gift { n.gift += f; if c.kana.count > 3 { n.big = gift } } }
            if ok { ends.append(n) }
            let k = w.map(\.kana); if k.joined() == kana, !cuts.contains(k) { cuts.append(k) }
            if late() { break }
        }
        // 文のはじめの「え」「あ」を、漢字にしない読みかたも比べる
        for (w, plus) in late() ? [] : called(kana, ctx, list.first) {
            guard let s = j.walk(root, w.map(\.text).joined(), floor: (ends.map(\.lp).max() ?? -.infinity) - 12) else { continue }
            var n = Way(cl: w, node: s.node, lp: s.lp + plus, call: true); let g = w.contains { c in c.from?.data.contains { $0.metadata.contains(.isLearned) } == true }; if g { n.gift = gift; n.lp += gift }; ends.append(n)
        }
        // つぎに、区切りごとに候補を入れかえながら、前から足していく。よさそうな順に見て、もう上に入れないものは途中でやめる
        for cut in cuts.prefix(late() ? 1 : 2) {
            var beam = [Way(cl: [], node: root, lp: 0)]
            for (i, k) in cut.enumerated() {
                var opts = Array(unit(k).prefix(self.opts)), next: [Way] = []
                for w in ways where w.count == cut.count && w[i].kana == k && !opts.contains(where: { $0.text == w[i].text }) { opts.append(Pick(w[i].text, w[i].from)) }
                let own = ownLong > 0 ? Set(mine(k)) : []
                var go: [(b: Way, p: Pick, s: Float)] = []
                for b in late() ? Array(beam.prefix(1)) : beam { for p in opts { go.append((b, p, own.contains(p.text) ? 99 : b.lp + j.first(b.node, p.text))) } }
                go.sort { $0.s > $1.s }
                for g in go {
                    let least = next.count < wide ? -Float.infinity : next[wide - 1].lp
                    if g.s + gift < least { break }; if late(), !next.isEmpty { break }
                    guard let s = j.walk(g.b.node, g.p.text, floor: g.s == 99 ? -.infinity : least - gift - g.b.lp) else { continue }
                    let f = favor(g.p, k, s.lp), n = Way(cl: g.b.cl + [Clause(kana: k, text: g.p.text, from: g.p.from)], node: s.node, lp: g.b.lp + s.lp + f, gift: g.b.gift + (f == gift ? f : 0), big: f == gift && k.count > 3 ? gift : g.b.big)
                    next.insert(n, at: next.firstIndex { $0.lp < n.lp } ?? next.count); if next.count > wide { next.removeLast() }
                }
                beam = next; if beam.isEmpty { break }
            }
            ends += beam
        }
        // 覚えた言葉は、同じ区切りの中で選ぶときだけひいきする。区切りどうしは、文の自然さで比べる（「家｜内から」が、覚えた言葉が2つあるだけで「言えないから」に勝たないように）
        if mode > 0 {
            var per: [[String]: Way] = [:]
            for var w in ends { if odd(w.cl) { w.lp -= 8 }; let k = w.cl.map(\.kana) + (w.call ? ["!"] : []); if per[k].map({ $0.lp < w.lp }) ?? true { per[k] = w } }
            ends = per.values.map { var w = $0; w.lp -= w.gift - (mode == 2 ? w.big : 0); return w }
        }
        // 最後の語が、そこで終わっていそうか
        var best: Way?, seen = Set<String>()
        for var w in ends.sorted(by: { $0.lp > $1.lp }).prefix(8) where seen.insert(w.cl.map(\.text).joined()).inserted {
            if let b = best, w.lp <= b.lp { break }
            w.lp += tip * j.closes(w.node); if w.lp > best?.lp ?? -.infinity { best = w }
        }
        return best?.cl
    }
    private func unit(_ k: String) -> [Pick] {
        if let w = words[k] { return w }
        if words.count > 120 { words = [:] }
        let o = options(k); words[k] = o; return o
    }
    /// 候補を、前の文（とすぐあとの字）に合う順にする。上のほうだけ
    func order(_ p: [Pick], _ kana: String, before ctx: String, after: String) -> [Pick] {
        guard p.count > 1, let j = judge else { return p }
        let root = j.start(ctx); guard root >= 0 else { return p }; let next = String(after.prefix(3)), n = min(p.count, 10)
        var l: [(Int, Float)] = [], top = -Float.infinity; let t0 = DispatchTime.now().uptimeNanoseconds
        for i in (0..<n).map({ ($0, j.first(root, p[$0].text)) }).sorted(by: { $0.1 > $1.1 }) {
            let late = Double(DispatchTime.now().uptimeNanoseconds - t0) > budget * 0.5e9, own = ownLong > 0 && mine(kana).contains(p[i.0].text)
            guard !late, let s = j.walk(root, p[i.0].text + next, floor: own ? -.infinity : top - 10) else { l.append((i.0, -50 + i.1)); continue }
            let v = s.lp + favor(p[i.0], kana, s.lp); top = max(top, v); l.append((i.0, v))
        }
        return l.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.map { p[$0.0] } + p[n...]
    }
    func peek(_ k: String) -> String { let r = ask(k); return r.mainResults.first.map { "\($0.text) " + $0.data.map { "\($0.word)/\($0.ruby)/\($0.lcid),\($0.rcid)/t\(DicdataStore.wordTypes[$0.lcid]),\(DicdataStore.wordTypes[$0.rcid])" }.joined(separator: " ") } ?? "-" }
    /// 予測の候補を文節に分ける
    func split(_ p: Pick) -> [Clause] {
        guard let c = p.from else { return [Clause(kana: p.text, text: p.text, from: nil)] }
        return clauses(c, c.data.map(\.ruby).joined().hira)
    }
    /// ひとつの語の候補（全部を使うものだけ）
    func options(_ kana: String) -> [Pick] {
        let n = kana.count
        let r = (try? conv.withSession(units) { self.ask(kana) }) ?? ask(kana)
        var out = mine(kana).map { Pick($0) }, seen = Set(out.map(\.text))
        for c in r.mainResults where covers(c, n) && seen.insert(c.text).inserted { out.append(Pick(c.text, c)); if out.count >= 90 { break } }
        for t in [kana, kana.kata, kana.half ?? kana] where seen.insert(t).inserted { out.append(Pick(t)) }
        return out
    }
    /// kana を、at とはちがうところで区切った書きかた。よさそうな順に2つまで。better：いまの書きかたより自然そうか
    func recuts(_ kana: String, at cuts: Set<Int>, now: String, before ctx: String, skip: (String) -> Bool) -> [(cl: [Clause], better: Bool)] {
        let n = kana.count, key = kana + "\n" + cuts.sorted().map(String.init).joined(separator: ",")
        let all: [[Clause]]
        if let w = others[key] { all = w } else {
            let r = (try? conv.withSession(units) { self.ask(kana) }) ?? ask(kana); var l: [[Clause]] = [], seen = Set<String>()
            for c in r.mainResults where covers(c, n) && c.text != kana && c.text != kana.kata {
                let cl = clauses(c, kana); var at = 0, edge = Set<Int>(); for x in cl.dropLast() { at += x.kana.count; edge.insert(at) }
                if edge.isDisjoint(with: cuts), seen.insert(c.text).inserted { l.append(cl); if l.count >= 8 { break } }
            }
            if others.count > 60 { others = [:] }; others[key] = l; all = l
        }
        let ok = all.filter { let t = $0.map(\.text).joined(); return t != now && !skip(t) && !$0.contains { skip($0.text) } }
        guard !ok.isEmpty, let j = judge else { return ok.prefix(1).map { ($0, false) } }
        let root = j.start(ctx); guard root >= 0, let base = j.walk(root, now)?.lp else { return ok.prefix(1).map { ($0, false) } }
        var l: [([Clause], Float)] = []; let t0 = DispatchTime.now().uptimeNanoseconds
        for c in ok { if Double(DispatchTime.now().uptimeNanoseconds - t0) > budget * 0.3e9 { break }; if let s = j.walk(root, c.map(\.text).joined(), floor: base - 5) { l.append((c, s.lp)) } }
        return l.filter { $0.1 > base - 5 }.sorted { $0.1 > $1.1 }.prefix(2).map { ($0.0, $0.1 > base) }
    }
    func learn(_ c: [Candidate]) {
        for x in c where x.isLearningTarget { conv.updateLearningData(x) }
        if c.isEmpty { conv.stopComposition() } else { conv.commitUpdateLearningData(); clean() }
    }
    /// この候補の言葉だけ、覚えたことを消す
    func forget(_ c: Candidate) { conv.forgetMemory(c); clean() }
    /// 前の計算の残り（消す前の答え）を使わないように
    private func clean() { conv.stopComposition(); _ = try? conv.withSession(units) { conv.stopComposition() }; runs = [:]; words = [:]; others = [:] }
    public func forget() { conv.resetMemory(); clean() }
}

private let halves: [Character: String] = {
    var m: [Character: String] = [:]
    let (a, b) = ("アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンァィゥェォャュョッー、。「」・ヮヵヶヰヱ", "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜｦﾝｧｨｩｪｫｬｭｮｯｰ､｡｢｣･ﾜｶｹｲｴ"); for (x, y) in zip(a, b.unicodeScalars) { m[x] = String(y) }
    for (a, b) in zip("ガギグゲゴザジズゼゾダヂヅデドバビブベボヴ", "カキクケコサシスセソタチツテトハヒフヘホウ") { m[a] = m[b]! + "\u{FF9E}" }
    for (a, b) in zip("パピプペポ", "ハヒフヘホ") { m[a] = m[b]! + "\u{FF9F}" }
    return m
}()
