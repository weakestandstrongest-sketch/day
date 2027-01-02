import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

/// 画面に出す語ひとつ
public struct Seg: Equatable {
    /// よみ（英語・記号は、そのままの字）
    public var kana: String
    public var text: String
    public var latin: Bool
    /// 自分で選んだ・区切り直した（もう勝手に変えない）
    public var fixed = false
    var raw = ""
    var from: Candidate?
    var picked = false
    var abc = false
    /// 候補のあとに自動で入れた空白／自分で選んだ英語（もう直さない）
    var auto = false, kept = false
    /// 自分で区切り直したもの（同じ印の語が n 個そろっていたら、その切りかたを覚える）
    var recut = 0, n = 0
    /// ふりがな（漢字が入っているときだけ）
    public var ruby: String? { !latin && kana != text && kana.kata != text ? kana : nil }
    public static func == (a: Seg, b: Seg) -> Bool { a.kana == b.kana && a.text == b.text && a.latin == b.latin && a.fixed == b.fixed }
}

/// 打った字を、確定なしでそのまま本文にする。前の語は、いつでも選び直せる。
public final class Composer {
    public let kanji: Kanji
    public let mixer = Mixer()
    /// 候補の好み。変わったら habitChanged
    public var habit = Habit() { didSet { if habit != oldValue { habitChanged = true }; if habit.lift != oldValue.lift { kanji.setUsual(habit.lift ?? []) } } }
    public var habitChanged = false
    /// 覚えてよいか（設定）
    private let learns: Bool
    /// 直せる語の数（これより前は忘れる）
    private let keep = 14
    private var done: [Seg] = []
    private var solid: [Atom] = []
    private var raw = ""
    private var liveSegs: [Seg] = []
    /// カーソルより後ろに残っている語（前の語を選んで、そこにカーソルを移したとき）
    private var after: [Seg] = []
    private var tail: String = ""
    /// 続きの予測
    public private(set) var guesses: [Pick] = []
    public var plans: [KeysConfig.Plan] = []
    public var now: () -> Date = { Date() }

    /// アメリカ英語（はじめて ABC で打ったときに読む）
    public private(set) lazy var english: English = { let e = English(); e.own = habit.eng ?? [:]; return e }()
    /// まちがえたつづりを、空白で直すか／アドレスなど、打ったままにする欄か
    public var fixes = true, asIs = false

    /// 打ちはじめるときの、カーソルより前の文（変換のときに見るだけで、どこにも残さない）
    public var ahead: () -> String = { "" }
    private var lead = ""

    public init(memory: URL?) { learns = memory != nil; kanji = Kanji(memory: memory) }

    public var segs: [Seg] { done + liveSegs + after }
    /// 本文に入っているはずの字
    public var text: String { segs.map(\.text).joined() }
    /// カーソルの前と後ろ
    public var head: String { (done + liveSegs).map(\.text).joined() }
    public var rest: String { after.map(\.text).joined() }
    /// カーソルのすぐ前の語（ないときは -1）
    public var at: Int { done.count + liveSegs.count - 1 }
    public var isEmpty: Bool { headEmpty && after.isEmpty }
    public var headEmpty: Bool { done.isEmpty && solid.isEmpty && raw.isEmpty }
    /// カーソルを i 番目の語の終わりに移す。そこから打つと、あいだに入る
    public func go(_ i: Int) {
        guard segs.indices.contains(i), i != at else { return }
        if at >= 0 { freeze(upTo: at) }
        let all = done + after; done = Array(all[...i]); after = Array(all[(i + 1)...])
    }

    // ---- 打つ
    public func typeKana(_ s: String) {
        if !raw.isEmpty { solid = atoms(); raw = "" }
        if let l = solid.last, ["。", "！", "？"].contains(l.text) { freeze() }
        solid.append(Atom(s)); rebuild(); punct(s)
    }
    public func typeRoman(_ s: String) { raw += s; rebuild(); punct(Mixer.mark[s.first ?? "a"] ?? s) }
    /// 記号・絵文字・定型文など、変換しないもの
    public func typePlain(_ s: String) {
        if ["'", "’"].contains(s), solid.isEmpty, raw.isEmpty, done.last?.abc == true { typeAbc("'"); return }
        guesses = []; if let c = s.first, s.count == 1, ".,!?;:)".contains(c), solid.isEmpty, raw.isEmpty, done.last?.auto == true || done.last?.abc == true { typeAbc(s); return }
        freeze(); done.append(Seg(kana: s, text: s, latin: true, fixed: true)); trim() }
    /// ABC のとき：打ったまま
    public func typeAbc(_ s: String) {
        freeze(); guesses = []; let last = done.last, c = s.first ?? " "
        if c.isLetter || c.isNumber || c == "'" || c == "’", let l = last, l.latin, l.abc { done[done.count - 1].kana += s; done[done.count - 1].text += s; done[done.count - 1].kept = false }
        else if s == " ", last?.auto == true { done[done.count - 1].auto = false; foresee(); return } // 候補のあとの空白は、もう入っている
        else if s == " ", !asIs, done.count > 1, last?.text == " ", done[done.count - 2].abc { done.removeLast(); done.append(Seg(kana: ". ", text: ". ", latin: true, fixed: true)); foresee() }
        else {
            if ".,!?;:)".contains(c), last?.auto == true { done.removeLast() }
            if !c.isLetter, !c.isNumber { mend() }
            var x = Seg(kana: s, text: s, latin: true, fixed: true); x.abc = c.isLetter; done.append(x); if s == " " { foresee() }
        }
        trim()
    }
    /// ひとつ前の語のつづりを直す
    private func mend() {
        guard fixes, !asIs, let l = done.last, l.abc, !l.kept, l.text == l.kana, let w = english.fix(l.kana, before(done.count - 1)) else { return }
        done[done.count - 1].text = w
    }
    /// 空白のあと：次に来そうな語
    private func foresee() { guard !asIs, done.contains(where: \.abc) else { return }; guesses = english.next(before(done.count)).map { Pick($0) } }
    /// i 番目の前の英語（文のはじめなら nil）
    private func before(_ i: Int) -> String? {
        for s in segs.prefix(max(i, 0)).reversed() { if s.abc { return s.text }; if s.text != " " { return s.text == "," ? "," : nil } }; return nil
    }
    /// 次の1字を打つときの、打ちかけの語・前の語・最後のかな
    public var context: (word: String, before: String?, kana: Character?) {
        let n = done.count; if solid.isEmpty, raw.isEmpty, let l = done.last, l.abc { return (l.text, before(n - 1), nil) }
        return ("", before(n), raw.isEmpty ? segs.prefix(at + 1).last?.kana.last : nil)
    }
    public var lastRaw: Character? { raw.last }
    private func punct(_ s: String) {
        guard ["。", "！", "？", "\n"].contains(s) else { return }
        if atoms().last?.latin == true { return } // 3.5 や a.b のとき
        freeze()
    }
    /// 濁点・小さい字
    public func changeLast(_ f: (Character) -> Character?) {
        if !raw.isEmpty { solid = atoms(); raw = "" }
        guard var a = solid.last, !a.latin, let c = a.text.last, let d = f(c) else { return }
        a.text = String(a.text.dropLast()) + String(d); a.raw = ""; solid[solid.count - 1] = a; rebuild()
    }
    /// 同じキーを続けて押して、直前の1字を入れかえる（か→き）。できないときは false
    public func turnLast(_ from: String, _ to: String) -> Bool {
        guard raw.isEmpty, let a = solid.last, !a.latin, a.text.hasSuffix(from), let c = to.first, to.count == 1 else { return false }
        changeLast { _ in c }; return true
    }
    public func backspace() {
        if !raw.isEmpty || !solid.isEmpty {
            var a = atoms(); var x = a.removeLast()
            if x.latin, !x.raw.isEmpty, !raw.isEmpty { raw.removeLast(); rebuild(); return }
            x.text.removeLast()
            if !x.text.isEmpty { x.raw = ""; a.append(x) }
            // 残りがローマ字のままなら、続きを打てるようにローマ字で持っておく
            if solid.isEmpty, a.allSatisfy({ !$0.raw.isEmpty }) { raw = a.map(\.raw).joined() } else { solid = a; raw = "" }
            rebuild()
        } else if var s = done.popLast() {
            s.text.removeLast(); s.kana = s.text; s.from = nil; s.latin = true; s.recut = 0; s.picked = false; s.auto = false; s.kept = false
            if !s.text.isEmpty { done.append(s) }
            guesses = []
        }
    }

    private func atoms() -> [Atom] { solid + mixer.split(raw) }

    /// 変換に入れず、打ったままにする記号（「…」が「、」になったりしないように）
    private static let marks: Set<Character> = ["…", "？", "！", "〜", "・", "♪", "☆"]
    private func rebuild() {
        if done.isEmpty, liveSegs.isEmpty { lead = String(ahead().suffix(Judge.far)) }
        let gone = lead + done.map(\.text).joined()
        var out: [Seg] = [], run = "", runRaw = ""; guesses = []; tail = ""
        func flush(_ last: Bool) {
            guard !run.isEmpty else { return }
            // 打ちかけの子音は変換に入れない
            var k = run; var rest = ""
            if last { while let c = k.last, c.isASCII, c.isLetter { rest = String(c) + rest; k.removeLast() } }
            if !k.isEmpty {
                let r = kanji.run(k, afterLatin: out.last?.latin == true && out.last?.text.last.map { $0 != " " && !Self.marks.contains($0) } == true, before: Judge.context(gone + out.map(\.text).joined(), typed: k.count))
                out += r.clauses.map { liked($0) }
                if last, rest.isEmpty { guesses = habit.sort(r.more.filter { $0.text != r.clauses.map(\.text).joined() }); tail = k }
                if out.last?.latin == false { out[out.count - 1].raw = runRaw }
            }
            if !rest.isEmpty { out.append(Seg(kana: rest, text: rest, latin: true)) }
            run = ""; runRaw = ""
        }
        for a in atoms() {
            if a.latin { flush(false); out.append(Seg(kana: a.text, text: a.text, latin: true, raw: a.raw)) }
            else if let c = a.text.first, Self.marks.contains(c) { flush(false); out.append(Seg(kana: a.text, text: a.text, latin: true)) }
            else { run += a.text; runRaw += a.raw }
        }
        flush(true)
        liveSegs = out
    }

    /// 打っているあいだに出す字。減らす・出さないにした言葉なら、次の候補にする
    private func liked(_ c: Kanji.Clause) -> Seg {
        if c.text != c.kana, habit.avoids(c.text), let p = kanji.options(c.kana).first(where: { !habit.avoids($0.text) }) { return Seg(kana: c.kana, text: p.text, latin: false, from: p.from) }
        return Seg(kana: c.kana, text: c.text, latin: false, from: c.from)
    }
    /// 候補を長押しして選ぶこと
    public enum Wish { case less, more, never, forget, up, down }
    /// 候補の、語の並び（よみと字）
    private func parts(_ p: Pick, _ i: Int) -> [[String]]? {
        if let c = p.clauses { return c.map { [$0.kana, $0.text] } }
        guard segs.indices.contains(i), !segs[i].latin else { return nil }; let k = segs[i].kana
        if let c = p.from { let r = c.data.map(\.ruby).joined().hira; return [[r.isEmpty ? k : r, p.text]] }
        return p.text == k || p.text == k.kata || p.text == k.half || p.text == segs[i].text || kanji.mine(k).contains(p.text) ? [[k, p.text]] : nil // 日付などは、日がたつと変わるので増やせない
    }
    /// 「表示を増やす」を選べるか。もう増やしてあれば true
    public func lifted(_ p: Pick, at i: Int) -> Bool? { parts(p, i).map { habit.isLifted($0.map { $0[0] }.joined(), p.text) } }
    public func wish(_ w: Wish, _ p: Pick, at i: Int? = nil) {
        switch w {
        case .up:
            guard let x = parts(p, i ?? at) else { return }
            habit.setLess(p.text, false); habit.setNever(p.text, false); habit.raise(x, up: true)
            if guesses.contains(p), i == nil { guess(p) } else { pick(i ?? at, p) }
            return
        case .down: habit.lower(p.text)
        case .less: habit.setLess(p.text, true)
        case .more: habit.setLess(p.text, false)
        case .never: habit.setNever(p.text, true); if let c = p.from { kanji.forget(c) }
        case .forget: habit.drop(p.text); habit.lower(p.text); if let c = p.from { kanji.forget(c) }
        }
        fresh()
        // もう決まった語として入っているなら、次の候補に替える
        if at >= 0, at < done.count, !done[at].latin, done[at].text == p.text, habit.avoids(p.text) {
            let s = done[at], n = habit.sort(kanji.options(s.kana), keep: [s.kana, s.kana.kata]).first { $0.text != p.text && !habit.avoids($0.text) }
            if let n { done[at].text = n.text; done[at].from = n.from; done[at].picked = false }
        }
    }
    /// 出さないにした言葉を、また出す
    public func allow(_ t: String) { habit.setNever(t, false); fresh() }
    /// 覚えたことをすべて消す（「出さない」は残す）
    public func forgetAll() { kanji.forget(); mixer.taught = []; habit.clear(); english.own = [:]; fresh() }
    private func fresh() { if !solid.isEmpty || !raw.isEmpty { rebuild() } }

    // ---- 直す
    /// i 番目の語の候補
    public func options(_ i: Int) -> [Pick] {
        guard segs.indices.contains(i) else { return [] }
        let s = segs[i]
        if s.latin, s.abc, !asIs {
            // 打ったまま → 英語の候補 → 大文字ちがい → 日本語
            let m = kanji.mine(s.kana); var o = (m.contains(s.text) ? [] : [Pick(s.kana)]) + m.map { Pick($0) }; if !o.contains(Pick(s.kana)) { o.append(Pick(s.kana)) }; func add(_ l: [Pick]) { for p in l where !o.contains(p) { o.append(p) } }
            if s.text != s.kana { add([Pick(s.text)]) }; add(english.suggest(s.kana, before(i)).map { Pick($0) }); add([s.kana.lowercased(), s.kana.prefix(1).uppercased() + s.kana.dropFirst().lowercased(), s.kana.uppercased()].map { Pick($0) })
            if let k = kana(s.kana) { add(Array(habit.sort(kanji.options(k), keep: [k, k.kata]).prefix(8))) }
            return o
        }
        if s.latin, s.text == " " || s.text == ". " { return [] }
        if s.latin {
            var o = [Pick(s.text)]; let r = s.raw.isEmpty ? s.kana : s.raw
            guard r.allSatisfy({ $0.isASCII && $0.isLetter }) else { return o }
            if let k = kana(r) { o += habit.sort(kanji.options(k), keep: [k, k.kata]).prefix(12) }
            for t in [r, r.capitalized, r.uppercased()] where !o.contains(Pick(t)) { o.append(Pick(t)) }
            return o
        }
        let front = Judge.context(lead + segs[..<i].map(\.text).joined(), typed: segs[i].kana.count)
        var o = habit.sort(kanji.order(kanji.options(s.kana), s.kana, before: front, after: segs[(i + 1)...].prefix(3).map(\.text).joined()), keep: [s.kana, s.kana.kata])
        // 半角カタカナは、奥にかくれないように
        if s.kana.count > 1, let h = s.kana.half, let j = o.firstIndex(of: Pick(h)), j > 7 { o.insert(o.remove(at: j), at: 7) }
        if !o.contains(Pick(s.text)) { o.insert(Pick(s.text, s.from), at: 0) }
        // 増やすにした言葉は、いちばん先に
        if let l = habit.lift?.last(where: { $0.up && $0.kana == s.kana }) { if let j = o.firstIndex(of: Pick(l.text)) { o.insert(o.remove(at: j), at: 0) } else { o.insert(Pick(l.text), at: 0) } }
        let other = recuts(i).filter { p in !o.prefix(3).contains(p) }; o.removeAll { other.contains($0) }; for p in other.reversed() { o.insert(p, at: min(p.better ? 1 : 4, o.count)) } // いまより自然そうなら、すぐとなりに
        let ex = Extras.dates(s.kana, now: now()) + Extras.plans(s.kana, plans, now: now())
        o.insert(contentsOf: ex.map { Pick($0) }, at: min(1, o.count))
        // ローマ字で打ったもの（英語だったとき）
        if liveSegs.count == 1, i == at, solid.isEmpty, raw.count >= 2, raw.allSatisfy({ $0.isASCII && $0.isLetter }) { o.append(Pick(raw)) }
        return o
    }
    /// となりの語とつなげて、ちがうところで区切った候補
    private func recuts(_ i: Int) -> [Pick] {
        let all = segs; func ok(_ j: Int) -> Bool { j >= 0 && j <= at && all.indices.contains(j) && !all[j].latin && !all[j].kana.isEmpty }
        guard ok(i) else { return [] }; var out: [Pick] = []
        for (l, r) in [(1, 0), (0, 1)] where ok(i - l) && ok(i + r) {
            let two = all[(i - l)...(i + r)], k = two.map(\.kana).joined(); guard (3...14).contains(k.count) else { continue }
            let front = Judge.context(lead + all[..<(i - l)].map(\.text).joined(), typed: k.count)
            for (c, better) in kanji.recuts(k, at: [two.first!.kana.count], now: two.map(\.text).joined(), before: front, skip: { habit.avoids($0) }) {
                var p = Pick(c.map(\.text).joined(), c.count == 1 ? c[0].from : nil); p.clauses = c; p.left = l; p.right = r; p.better = better; if !out.contains(p) { out.append(p) }
            }
            if !out.isEmpty { break }
        }
        return Array(out.prefix(2))
    }
    private var cuts = 0
    /// lo〜hi の語を、区切り直したものに入れかえる
    private func swap(_ lo: Int, _ hi: Int, _ new: [Seg]) {
        cuts += 1; done.replaceSubrange(lo...hi, with: new.map { var s = $0; s.fixed = true; s.recut = cuts; s.n = new.count; return s })
    }
    private func kana(_ r: String) -> String? {
        let c = Array(r.lowercased()); var i = 0, o = ""
        while i < c.count {
            var hit = false
            for l in stride(from: min(4, c.count - i), through: 1, by: -1) { if let k = Romaji.table[String(c[i..<i + l])] { o += k; i += l; hit = true; break } }
            if hit { continue }
            if c[i] == "n" { o += "ん"; i += 1 } else if i + 1 < c.count, c[i] == c[i + 1] { o += "っ"; i += 1 } else { return nil }
        }
        return o
    }
    public func pick(_ i: Int, _ p: Pick) {
        guard i >= 0, i <= at else { return }
        if let c = p.clauses {
            guard i - p.left >= 0, i + p.right <= at, segs[(i - p.left)...(i + p.right)].map(\.kana).joined() == c.map(\.kana).joined() else { return }
            habit.chose(p.text); freeze(upTo: i + p.right); guesses = []
            swap(i - p.left, i + p.right, c.map { Seg(kana: $0.kana, text: $0.text, latin: false, from: $0.from, picked: $0.from != nil) }); return
        }
        let teach = liveSegs.count == 1 && i == at && p.text == raw && raw.count >= 3 && raw == raw.lowercased() ? raw : nil
        let was = segs[i]; habit.chose(p.text)
        freeze(upTo: i)
        if let teach { mixer.taught.insert(teach) }
        var s = done[i]; s.text = p.text; s.from = p.from; s.fixed = true; s.picked = p.from != nil
        if was.latin, let c = p.from { s.latin = false; s.abc = false; s.kana = c.data.map(\.ruby).joined().hira }
        s.kept = true; if s.abc, p.text == was.kana, was.text != was.kana { wrote(p.text, 2) } // 直しを取り消した語は、もう直さない
        done[i] = s; guesses = []
        if s.abc, i == done.count - 1, after.isEmpty, !asIs { space() }
    }
    /// 続きの予測を選ぶ
    public func guess(_ p: Pick) {
        if tail.isEmpty, solid.isEmpty, raw.isEmpty, done.last?.latin == true {
            guesses = []; done[done.count - 1].auto = false; var x = Seg(kana: p.text, text: p.text, latin: true, fixed: true); x.abc = true; x.kept = true; done.append(x); space(); trim(); return
        }
        guard !tail.isEmpty else { return }
        habit.chose(p.text); let cl = kanji.split(p); var cut = tail.count
        while cut > 0, let l = liveSegs.last { cut -= l.kana.count; liveSegs.removeLast() }
        done += liveSegs.map { var s = $0; s.fixed = true; return s }
        done += cl.map { Seg(kana: $0.kana, text: $0.text, latin: false, fixed: true, from: $0.from, picked: true) }
        liveSegs = []; solid = []; raw = ""; tail = ""; guesses = []; trim()
    }
    private func space() { var x = Seg(kana: " ", text: " ", latin: true, fixed: true); x.auto = true; done.append(x); foresee() }
    private func wrote(_ w: String, _ n: Int) { guard w.count > 1, w.count < 24 else { return }; let l = w.lowercased(); english.own[l, default: 0] += n; if learns { habit.wrote(l, n) } }
    /// i 番目と i+1 番目の区切りを、n 文字目に動かす（0 か全部なら、ひとつにまとめる）
    public func move(_ i: Int, to n: Int) {
        guard i >= 0, i + 1 <= at, !segs[i].latin, !segs[i + 1].latin else { return }
        let all = Array(segs[i].kana + segs[i + 1].kana), n = min(max(n, 0), all.count)
        guard n != segs[i].kana.count else { return }
        freeze(upTo: i + 1)
        let two = [String(all[..<n]), String(all[n...])].filter { !$0.isEmpty }.map { k -> Seg in
            let p = habit.sort(kanji.options(k), keep: [k, k.kata]).first; return Seg(kana: k, text: p?.text ?? k, latin: false, fixed: true, from: p?.from)
        }
        swap(i, i + 1, two)
    }
    /// ひとつの語を n 文字目で2つに分ける
    public func cut(_ i: Int, at n: Int) {
        guard i >= 0, i <= at, !segs[i].latin, n > 0, n < segs[i].kana.count else { return }
        let all = Array(segs[i].kana); freeze(upTo: i)
        swap(i, i, [String(all[..<n]), String(all[n...])].map { k in let p = habit.sort(kanji.options(k), keep: [k, k.kata]).first; return Seg(kana: k, text: p?.text ?? k, latin: false, fixed: true, from: p?.from) })
    }

    /// i 番目までを動かないようにする。そのあとは、続けて打てるように残す
    private func freeze(upTo i: Int? = nil) {
        guard !liveSegs.isEmpty || !raw.isEmpty || !solid.isEmpty else { return }
        let last = i ?? (done.count + liveSegs.count - 1), k = last - done.count + 1
        guard k > 0 else { return }
        var n = liveSegs.prefix(k).reduce(0) { $0 + ($1.latin ? $1.text.count : $1.kana.count) }
        done += liveSegs.prefix(k).map { var s = $0; s.fixed = true; return s }
        var a = atoms()
        while n > 0, !a.isEmpty {
            let c = a[0].text.count
            if c <= n { n -= c; a.removeFirst() } else { a[0].text = String(a[0].text.dropFirst(n)); a[0].raw = ""; n = 0 }
        }
        // ローマ字のまま残せるところ（後ろ）は残す
        var r: [Atom] = []; while let l = a.last, !l.raw.isEmpty, !raw.isEmpty { r.insert(l, at: 0); a.removeLast() }
        solid = a; raw = r.map(\.raw).joined()
        if i == nil { liveSegs = []; solid = []; raw = ""; tail = ""; guesses = [] } else { rebuild() }
        if i == nil { trim() }
    }
    private func trim() { if done.count > keep { learn(done.prefix(done.count - keep)); let t = done.prefix(done.count - keep).map(\.text).joined(); dropped += t; lead = String((lead + t).suffix(Judge.far)); done.removeFirst(done.count - keep) } }
    private var dropped = ""
    /// 直せなくなった（前のほうの）字
    public func takeDropped() -> String { defer { dropped = "" }; return dropped }
    /// 自分で選んだ言葉は、すぐ覚える。そのまま使った漢字は、3回使ったら覚える
    private func learn(_ s: some Collection<Seg>) {
        guard learns else { return }
        // 直した区切りかた
        let l = Array(s); var i = 0
        while i < l.count {
            let g = l[i].recut, n = l[i].n; guard g > 0, n > 0, i + n <= l.count, l[i..<(i + n)].allSatisfy({ $0.recut == g && !$0.latin }) else { i += 1; continue }
            let p = l[i..<(i + n)]; if p.reduce(0, { $0 + $1.kana.count }) > 2, !p.contains(where: { habit.avoids($0.text) }) { habit.raise(p.map { [$0.kana, $0.text] }, up: false) }; i += n
        }
        kanji.learn(s.filter { x in
            if x.picked { return true }
            return x.from != nil && !x.latin && x.ruby != nil && !habit.avoids(x.text) && habit.use(x.text)
        }.compactMap(\.from))
    }
    /// ここまでで一区切り（場所を動かした・送った・閉じた）
    public func settle() {
        for s in done where s.abc && s.text == s.kana && !asIs && !english.knows(s.text) && s.text.allSatisfy({ $0.isLetter || $0 == "'" }) { wrote(s.text, 1) }
        learn(done + liveSegs + after); done = []; after = []; dropped = ""; lead = ""; liveSegs = []; solid = []; raw = ""; tail = ""; guesses = []
    }
}
