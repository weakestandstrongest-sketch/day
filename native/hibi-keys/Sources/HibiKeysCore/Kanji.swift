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

    /// 文節に分ける
    private func clauses(_ c: Candidate, _ kana: String) -> [Clause] {
        var out: [Clause] = [], rest = Array(c.data), left = Array(kana)
        guard c.data.map(\.word).joined() == c.text else { return [Clause(kana: kana, text: c.text, from: c)] }
        while !rest.isEmpty {
            let p = Candidate.makePrefixClauseCandidate(data: rest)
            guard !p.data.isEmpty else { break }
            rest.removeFirst(p.data.count)
            let n = min(p.data.reduce(0) { $0 + $1.ruby.count }, left.count)
            let k = String(left.prefix(n)); left.removeFirst(n)
            out.append(Clause(kana: k, text: p.data.map(\.word).joined(), from: p))
        }
        guard left.isEmpty, out.map(\.kana).joined() == kana else { return [Clause(kana: kana, text: c.text, from: c)] }
        return out
    }
    /// ひと続きのかなを変換する（打つたびに呼ぶ）
    func run(_ kana: String) -> (clauses: [Clause], more: [Pick]) {
        tick += 1
        if let r = runs[kana] { runs[kana]!.at = tick; return (r.clauses, r.more) }
        let n = kana.count, res = ask(kana)
        let best = res.mainResults.first { covers($0, n) }
        var cl = best.map { clauses($0, kana) } ?? [Clause(kana: kana, text: kana, from: nil)]
        if n == 1 { cl = [Clause(kana: kana, text: kana, from: nil)] } // 1文字だけのうちは、ひらがなのまま
        let more = res.predictionResults.prefix(12).map { Pick($0.text, $0) }
        if runs.count > 24, let old = runs.min(by: { $0.value.at < $1.value.at })?.key { runs[old] = nil }
        runs[kana] = (tick, cl, more)
        return (cl, more)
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
        for c in r.mainResults where covers(c, n) && seen.insert(c.text).inserted { out.append(Pick(c.text, c)); if out.count >= 40 { break } }
        for t in [kana, kana.kata] where seen.insert(t).inserted { out.append(Pick(t)) }
        return out
    }
    func learn(_ c: [Candidate]) {
        for x in c where x.isLearningTarget { conv.updateLearningData(x) }
        if !c.isEmpty { conv.commitUpdateLearningData(); runs = [:] }
        conv.stopComposition()
    }
    public func forget() { conv.resetMemory(); runs = [:] }
}
