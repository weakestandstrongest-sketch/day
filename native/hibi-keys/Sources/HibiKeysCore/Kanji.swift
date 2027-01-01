import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

public struct UserWord: Codable, Equatable { public var w: String; public var r: String; public init(w: String, r: String) { self.w = w; self.r = r } }

/// 変換の候補ひとつ
public struct Pick: Equatable {
    public var text: String
    var from: Candidate?
    init(_ t: String, _ c: Candidate? = nil) { text = t; from = c }
    public static func == (a: Pick, b: Pick) -> Bool { a.text == b.text }
}

extension String {
    var hira: String { String(String.UnicodeScalarView(unicodeScalars.map { (0x30A1...0x30F6).contains($0.value) ? Unicode.Scalar($0.value - 0x60)! : $0 })) }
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
        conv.importDynamicUserDictionary(w.prefix(600).filter { !$0.r.isEmpty && !$0.w.isEmpty }.map { DicdataElement(word: $0.w, ruby: $0.r.hira.kata, cid: 1288, mid: 501, value: -5) })
        runs = [:]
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
    /// 「10じ」は、いつも「10時」に
    private static func oclock(_ c: Clause) -> Clause {
        guard c.kana.range(of: "^[0-9]{1,2}じ", options: .regularExpression) != nil, let r = c.text.range(of: "^[0-9]{1,2}[次字児事地]", options: .regularExpression) else { return c }
        var c = c; let d = c.text[r].dropLast(); c.text.replaceSubrange(r, with: d + "時"); c.from = nil; return c
    }
    /// ひと続きのかなを変換する（打つたびに呼ぶ）
    func run(_ kana: String, afterLatin: Bool = false) -> (clauses: [Clause], more: [Pick]) {
        tick += 1
        let key = afterLatin ? "+" + kana : kana
        if let r = runs[key] { runs[key]!.at = tick; return (r.clauses, r.more) }
        let n = kana.count, res = ask(kana)
        let best = res.mainResults.first { covers($0, n) }
        // 「iPhoneで…」の「で」を「出」にしない
        if afterLatin, n > 1, let d = best?.data.first, d.ruby.count == 1, d.word != d.ruby.hira, "でにをがはとのもへ".contains(d.ruby.hira) {
            let p = String(kana.prefix(1)), o = run(String(kana.dropFirst())); let cl = [Clause(kana: p, text: p, from: nil)] + o.clauses
            runs[key] = (tick, cl, []); return (cl, [])
        }
        var cl = best.map { clauses($0, kana) } ?? [Clause(kana: kana, text: kana, from: nil)]
        cl = cl.map(Self.oclock)
        if n == 1 { cl = [Clause(kana: kana, text: kana, from: nil)] } // 1文字だけのうちは、ひらがなのまま
        let more = res.predictionResults.prefix(12).map { Pick($0.text, $0) }
        if runs.count > 24, let old = runs.min(by: { $0.value.at < $1.value.at })?.key { runs[old] = nil }
        runs[key] = (tick, cl, more)
        return (cl, more)
    }
    func bench(_ k: String, _ n: Int) -> (list: [(String, Float)], cuts: [[String]], opts: [String: [(String, Float)]]) {
        var c = ComposingText(); c.insertAtCursorPosition(k, inputStyle: .direct); var o = opt; o.N_best = n; conv.stopComposition()
        let l = conv.requestCandidates(c, options: o).mainResults.filter { covers($0, k.count) }
        var cuts: [[String]] = [], opts: [String: [(String, Float)]] = [:]
        for x in l { let u = clauses(x, k).map(\.kana); if u.joined() == k, !cuts.contains(u) { cuts.append(u) } }
        for u in Set(cuts.flatMap { $0 }) { opts[u] = options(u).prefix(14).map { ($0.text, Float($0.from?.value ?? -99)) } }
        return (l.map { ($0.text, Float($0.value)) }, cuts, opts)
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
        var out: [Pick] = [], seen = Set<String>()
        for c in r.mainResults where covers(c, n) && seen.insert(c.text).inserted { out.append(Pick(c.text, c)); if out.count >= 90 { break } }
        for t in [kana, kana.kata] where seen.insert(t).inserted { out.append(Pick(t)) }
        return out
    }
    func learn(_ c: [Candidate]) {
        for x in c where x.isLearningTarget { conv.updateLearningData(x) }
        if c.isEmpty { conv.stopComposition() } else { conv.commitUpdateLearningData(); clean() }
    }
    /// この候補の言葉だけ、覚えたことを消す
    func forget(_ c: Candidate) { conv.forgetMemory(c); clean() }
    /// 前の計算の残り（消す前の答え）を使わないように
    private func clean() { conv.stopComposition(); _ = try? conv.withSession(units) { conv.stopComposition() }; runs = [:] }
    public func forget() { conv.resetMemory(); clean() }
}
