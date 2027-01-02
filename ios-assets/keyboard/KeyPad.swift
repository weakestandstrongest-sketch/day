import UIKit
import HibiKeysCore

enum KeyAct: Equatable {
    case char([String])            // 中・左・上・右・下
    case del, space, enter, daku, shift, cursor, globe, panel
    case page(Page)
    case put(String), edit(Int), pick(Int)   // 横の欄：そのまま入れる・編集・候補
}
enum Page: Equatable { case kana, roman, abc, digits, sym, sym2 }

struct Key {
    var act: KeyAct
    var label: String
    var sub: String = ""
    var symbol: String? = nil      // SF Symbols
    var side = false
    var fn = false                 // 空白・改行
    var bare = false               // 地をつけない（絵文字）
    var size: CGFloat? = nil       // 文字の大きさ
    var frame: CGRect = .zero      // 0〜1 の割合
}

/// 色と形。きせかえ（KeysSkin）があればそれ、なければ標準の白か黒
/// フリックの形。横の欄と、キーの大きさ
struct Shape: Equatable {
    var side = "none", left = false, w: CGFloat = 1, text: CGFloat = 1, favs: [String] = [], phrases: [String] = []
    static let edits = ["←", "→", "先頭", "末尾", "コピー", "切る", "貼る", "1語⌫"]
    init() {}
    /// 横の欄をしまって、フリックだけを幅いっぱいにした形
    var alone: Shape { var s = self; s.side = "none"; s.left = false; s.w = 1; s.favs = []; s.phrases = []; return s }
    init(_ c: KeysConfig) {
        side = c.side ?? "none"; left = c.left ?? false; text = CGFloat(min(max(c.text ?? 1, 0.7), 1.4)); favs = Array((c.favs ?? []).prefix(8)); phrases = side == "phrase" ? Array((c.phrases ?? []).prefix(4)) : []
        w = CGFloat(min(max(c.keyW ?? 1, 0.6), 1)); if side != "none" { w = min(w, 0.82) }
    }
}
struct Look {
    var dark: Bool, photo: Bool, skin: KeysSkin? = nil
    private func own(_ h: String?) -> UIColor? {
        guard let h, h.count == 8, let v = UInt32(h, radix: 16) else { return nil }
        return UIColor(red: CGFloat(v >> 24) / 255, green: CGFloat(v >> 16 & 255) / 255, blue: CGFloat(v >> 8 & 255) / 255, alpha: CGFloat(v & 255) / 255)
    }
    /// 地の上の字（上の2段）
    var ink: UIColor { own(skin?.bar) ?? (dark ? .white : .black) }
    /// キーの上の字
    var cap: UIColor { own(skin?.ink) ?? (dark ? .white : .black) }
    var dim: UIColor { ink.withAlphaComponent(skin == nil ? 0.56 : 0.72) }
    var capDim: UIColor { cap.withAlphaComponent(skin == nil ? 0.56 : 0.72) }
    var key: UIColor { own(skin?.key) ?? (photo ? UIColor(white: 1, alpha: dark ? 0.17 : 0.55) : dark ? UIColor(white: 1, alpha: 0.15) : .white) }
    var side: UIColor { own(skin?.side) ?? (photo ? UIColor(white: dark ? 0 : 1, alpha: 0.28) : dark ? UIColor(white: 1, alpha: 0.07) : UIColor(white: 0, alpha: 0.07)) }
    var down: UIColor { own(skin?.down) ?? (dark ? UIColor(white: 1, alpha: 0.38) : UIColor(white: 0, alpha: 0.2)) }
    var edge: UIColor { own(skin?.edge) ?? UIColor(white: 1, alpha: photo ? 0.26 : dark ? 0.1 : 0) }
    var pop: UIColor { own(skin?.pop) ?? (dark ? UIColor(white: 0.26, alpha: 1) : .white) }
    var popInk: UIColor { own(skin?.popInk) ?? (dark ? .white : .black) }
    var accent: UIColor { own(skin?.acc) ?? .systemBlue }
    var accentInk: UIColor { own(skin?.accInk) ?? .white }
    var fn: UIColor { own(skin?.fn) ?? side }
    var fnInk: UIColor { own(skin?.fnInk) ?? cap }
    var sideInk: UIColor { own(skin?.sideInk) ?? cap }
    var ground: [UIColor] { (skin?.bg ?? []).compactMap(own) }
    /// 角のまるみ
    func round(_ s: CGSize) -> CGFloat { skin?.r.map { CGFloat($0) * min(s.width, s.height) } ?? 9 }
    func font(_ size: CGFloat, _ w: UIFont.Weight = .regular) -> UIFont {
        switch skin?.font {
        case "maru": return UIFont(name: "HiraMaruProN-W4", size: size * 0.96) ?? .systemFont(ofSize: size, weight: w)
        case "min": return UIFont(name: w == .regular ? "HiraMinProN-W3" : "HiraMinProN-W6", size: size * 0.98) ?? .systemFont(ofSize: size, weight: w)
        case "bold": return .systemFont(ofSize: size, weight: .bold)
        default: return .systemFont(ofSize: size, weight: w)
        }
    }
}

final class Cap: UIView {
    let label = UILabel(), sub = UILabel(), icon = UIImageView()
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; layer.cornerCurve = .continuous; layer.cornerRadius = 9; layer.borderWidth = 0.5
        for l in [label, sub] { l.textAlignment = .center; addSubview(l) }
        icon.contentMode = .center; addSubview(icon)
        label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.5
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        let two = !(sub.text ?? "").isEmpty
        label.frame = two ? CGRect(x: 2, y: bounds.height * 0.1, width: bounds.width - 4, height: bounds.height * 0.52) : bounds.insetBy(dx: 3, dy: 0)
        sub.frame = CGRect(x: 0, y: bounds.height * 0.6, width: bounds.width, height: bounds.height * 0.28); icon.frame = bounds
    }
}

/// キーの面。指を何本でも同時に受け取る
final class KeyPad: UIView {
    var look = Look(dark: true, photo: false) { didSet { if look.skin?.font != oldValue.skin?.font { relabel() } else { paint() }; setNeedsLayout() } }
    var page: Page = .kana { didSet { if page != oldValue { build() } } }
    var shift = 0 { didSet { if shift != oldValue { relabel() } } } // 0 なし・1 次の1字・2 ずっと
    var showGlobe = false { didSet { if showGlobe != oldValue { build() } } }
    var enterName = "改行" { didSet { if enterName != oldValue { relabel() } } }
    var enterBlue = false { didSet { if enterBlue != oldValue { paint() } } }
    var home: Page = .kana
    /// 英語（ABC）もフリックで打つ
    var abcFlick = false { didSet { if abcFlick != oldValue, page == .abc { build() } } }
    private var flickAbc: Bool { abcFlick && page == .abc }
    var shape = Shape() { didSet { if shape != oldValue { build() } } }
    /// 横の欄に出す候補
    var picks: [String] = [] { didSet { if shape.side == "pick", picks != oldValue { relabel() } } }
    /// 押したとき（すぐ）
    var pressed: (() -> Void)?
    /// 決まったとき。2つ目は、くり返しの回数（0 が最初）
    var fire: ((KeyAct, String, Int) -> Void)?
    /// 2本指でつまむ・広げる：始めを 1 とした指の間かくと、終わったか
    var pinch: ((CGFloat, Bool) -> Void)?
    private var pinching: (a: UITouch, b: UITouch, base: CGFloat)?
    /// 空白を押したまま動かして、カーソルを動かす
    var slide: ((Int) -> Void)?
    /// 横へ滑らせはじめた：目盛りにする、カーソルの前と後ろの字をもらう
    var ruleStart: (() -> (before: [Character], after: [Character]))?
    private var ruling: (h: Hold, n: Int, more: Int)?
    /// 上下の行へ／空白の長押しで、面ぜんたいがカーソルを動かす板になった・終わった
    var climb: ((Int) -> Void)?, track: ((Bool) -> Void)?
    private var tracking = false { didSet { if tracking != oldValue { let on = tracking; UIView.animate(withDuration: 0.18) { for c in self.caps { for v in [c.label, c.sub, c.icon] as [UIView] { v.alpha = on ? 0 : 1 } } }; track?(on) } } }

    /// 消すキーを押したまま左へ：消す範囲を選ぶ。始めるとき（1字もう消したか・くり返し中か）に、カーソルより前の字をもらう
    var wipeStart: ((Bool, Bool) -> [Character]?)?, wipeTo: ((Int) -> Void)?
    /// 指を離した：消す字の数。nil は、とちゅうで止まった（何も変えない）
    var wipeEnd: ((Int?) -> Void)?
    private var wiping: (h: Hold, all: Int, n: Int, more: Int)?
    private let rail = Rail()
    /// 指のくせ。nil なら、四角のとおりに見る。place は、大きさと寄せた側
    var finger: Finger?, place = "f"
    /// 次に来そうな字の見込み：キーの字（中・左・上・右・下）→ それぞれの見込み。わからないときは nil
    var likely: (([String]) -> [Double]?)?
    private struct Tap { var key: String, i: Int, at: CGPoint, dir: Int, dx: Double, dy: Double, t: TimeInterval }
    private var last: Tap?, missed: Tap?

    private var keys: [Key] = [], caps: [Cap] = []
    private final class Hold { var i: Int; let at: CGPoint; let seq: Int; var t0 = TimeInterval(0); weak var touch: UITouch?; var from = CGPoint.zero; var fired = false; var dir = 0; var timer: Timer?; var count = 0; var sliding = false; var moved: CGFloat = 0; var rise: CGFloat = 0; var now = CGPoint.zero; init(_ i: Int, _ p: CGPoint, _ n: Int) { self.i = i; at = p; seq = n } }
    /// 最後に決まったキーの、押した時刻と離した時刻（指の時刻。処理が遅れても、すばやさを正しくはかれる）
    private(set) var beat = (down: TimeInterval(0), up: TimeInterval(0))
    private var count = 0
    private var holds: [UITouch: Hold] = [:]
    private let bubble = Drop()
    private var cross: [Drop] = []

    override init(frame: CGRect) {
        super.init(frame: frame); isMultipleTouchEnabled = true
        addSubview(bubble)
        for _ in 0..<5 { let l = Drop(); addSubview(l); cross.append(l) }
        rail.isHidden = true; addSubview(rail); build()
    }
    required init?(coder: NSCoder) { fatalError() }

    // ---- 並び
    private func layoutKeys() -> [Key] {
        var o: [Key] = []
        func put(_ k: Key, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { var k = k; k.frame = CGRect(x: x, y: y, width: w, height: h); o.append(k) }
        func flick(_ s: String) -> Key { let a = s.map { $0 == "＿" ? "" : String($0) }; return Key(act: .char(a), label: a[0]) }
        let cur = showGlobe ? Key(act: .globe, label: "", symbol: "globe", side: true) : Key(act: .cursor, label: "", symbol: "arrow.left.and.right", side: true)
        let panel = Key(act: .panel, label: "", symbol: "face.smiling", side: true)
        let del = Key(act: .del, label: "", symbol: "delete.left", side: true), enter = Key(act: .enter, label: enterName, side: true, fn: true)
        switch page {
        case .abc where abcFlick:
            let w: CGFloat = 0.2, h: CGFloat = 0.25
            let left = [Key(act: .page(home == .kana ? .digits : .sym), label: "☆123", side: true), Key(act: .page(home), label: "あいう", side: true), panel, cur]
            for (i, k) in left.enumerated() { put(k, 0, h * CGFloat(i), w, h) }
            for (i, s) in ["@#/_", "abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz"].enumerated() {
                var k = flick(s); k.label = s; k.size = 19; put(k, w * CGFloat(1 + i % 3), h * CGFloat(i / 3), w, h)
            }
            put(Key(act: .shift, label: "", symbol: "shift", side: true), w, h * 3, w, h)
            for (i, s) in ["'\"()&", ".,?!"].enumerated() { var k = flick(s); k.label = s; k.size = 19; put(k, w * CGFloat(2 + i), h * 3, w, h) }
            put(del, w * 4, 0, w, h); put(Key(act: .space, label: "空白", side: true, fn: true), w * 4, h, w, h); put(enter, w * 4, h * 2, w, h * 2); addSide(&o)
        case .kana, .digits:
            let w: CGFloat = 0.2, h: CGFloat = 0.25, kana = page == .kana
            let left = [kana ? Key(act: .page(.digits), label: "☆123", side: true) : Key(act: .page(.kana), label: "あいう", side: true), Key(act: .page(.abc), label: "ABC", side: true), panel, cur]
            for (i, k) in left.enumerated() { put(k, 0, h * CGFloat(i), w, h) }
            if kana {
                for (i, s) in ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ", "まみむめも", "や「ゆ」よ", "らりるれろ"].enumerated() { put(flick(s), w * CGFloat(1 + i % 3), h * CGFloat(i / 3), w, h) }
                put(Key(act: .daku, label: "゛゜", sub: "小"), w, h * 3, w, h); put(flick("わをんー〜"), w * 2, h * 3, w, h)
                var p = flick("、。？！…"); p.label = "、。"; p.sub = "?!"; put(p, w * 3, h * 3, w, h)
            } else {
                for (i, s) in ["1☆♪→＿", "2¥$€＿", "3%°#＿", "4○＊・＿", "5+×÷＿", "6<=>＿", "7「」:＿", "8〒々〆＿", "9^|\\＿", "()[]＿", "0〜…＿＿", ".,-/＿"].enumerated() {
                    var k = flick(s); if case .char(let a) = k.act { k.sub = i == 9 ? "" : a[1...3].joined(); if i == 9 { k.label = "()" } }
                    put(k, w * CGFloat(1 + i % 3), h * CGFloat(i / 3), w, h)
                }
            }
            put(del, w * 4, 0, w, h); put(Key(act: .space, label: "空白", side: true, fn: true), w * 4, h, w, h); put(enter, w * 4, h * 2, w, h * 2); addSide(&o)
        case .abc: // iPhone の英語キーボードと同じ4段。いちばん下の左は、123 と あ に分ける
            let h: CGFloat = 0.25, u: CGFloat = 0.1
            for (r, row) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
                for (i, c) in row.enumerated() { put(Key(act: .char([String(c)]), label: String(c)), (1 - u * CGFloat(row.count)) / 2 + u * CGFloat(i), h * CGFloat(r), u, h) }
            }
            put(Key(act: .shift, label: "", symbol: "shift", side: true), 0, h * 2, 0.13, h); put(del, 0.87, h * 2, 0.13, h)
            put(Key(act: .page(home == .kana ? .digits : .sym), label: "123", side: true), 0, h * 3, 0.125, h); put(Key(act: .page(home), label: "あ", side: true), 0.125, h * 3, 0.125, h)
            var x: CGFloat = 0.25; if showGlobe { put(cur, x, h * 3, 0.1, h); x = 0.35 }
            put(Key(act: .space, label: "空白"), x, h * 3, 0.75 - x, h); put(enter, 0.75, h * 3, 0.25, h)
        case .roman, .sym, .sym2:
            let letters = page == .roman
            let lines: [String]
            if letters { lines = ["1234567890", "qwertyuiop", "asdfghjklー", "zxcvbnm"] }
            else if page == .sym { lines = ["1234567890", "-/:;()¥&@\"", "「」・〜…％＋＝＃＊", ".,?!'_*"] }
            else { lines = ["①②③④⑤⑥⑦⑧⑨⑩", "[]{}#%^*+=", "\\|~<>$€£•°", "→←↑↓○×☆"] }
            let rows: [[String]] = lines.map { l in l.map { String($0) } }
            let h: CGFloat = 0.2, u: CGFloat = 0.1
            for (r, row) in rows.enumerated() where r < 3 {
                let x0 = (1 - u * CGFloat(row.count)) / 2
                for (i, s) in row.enumerated() { put(Key(act: .char([s]), label: s, side: letters && r == 0), x0 + u * CGFloat(i), h * CGFloat(r), u, h) }
            }
            for (i, s) in rows[3].enumerated() { put(Key(act: .char([s]), label: s), 0.15 + u * CGFloat(i), h * 3, u, h) }
            put(letters ? Key(act: .shift, label: "", symbol: "shift", side: true) : Key(act: .page(page == .sym ? .sym2 : .sym), label: page == .sym ? "#+=" : "123", side: true), 0, h * 3, 0.14, h)
            put(del, 0.86, h * 3, 0.14, h)
            put(letters ? Key(act: .page(.sym), label: "123", side: true) : Key(act: .page(home == .kana ? .kana : .roman), label: "あいう", side: true), 0, h * 4, 0.13, h)
            put(Key(act: .page(.abc), label: "ABC", side: true), 0.13, h * 4, 0.12, h)
            put(panel, 0.25, h * 4, 0.1, h)
            var x: CGFloat = 0.35; if showGlobe { put(cur, x, h * 4, 0.1, h); x = 0.45 }
            put(Key(act: .space, label: "空白"), x, h * 4, 0.61 - x, h)
            put(Key(act: .char([","]), label: page == .roman ? "、" : ","), 0.61, h * 4, 0.1, h)
            put(Key(act: .char(["."]), label: page == .roman ? "。" : "."), 0.71, h * 4, 0.1, h)
            put(enter, 0.81, h * 4, 0.19, h)
        }
        return o
    }
    /// キーを幅に合わせて寄せ、空いたところに横の欄を置く
    private func addSide(_ o: inout [Key]) {
        let W = shape.w, rest = 1 - W, x0 = shape.left ? 0 : W; guard rest > 0.01 else { return }
        for i in o.indices { o[i].frame.origin.x = o[i].frame.minX * W + (shape.left ? rest : 0); o[i].frame.size.width *= W }
        func put(_ k: Key, _ c: CGFloat, _ r: CGFloat, _ n: CGFloat, span: CGFloat = 1) { var k = k; k.frame = CGRect(x: x0 + rest * c / n, y: r / 4, width: rest * span / n, height: 0.25); o.append(k) }
        switch shape.side {
        case "emoji": for (i, e) in shape.favs.enumerated() { put(Key(act: .put(e), label: e, bare: true, size: 27), CGFloat(i % 2), CGFloat(i / 2), 2) }
        case "num":
            for (i, s) in ["7", "8", "9", "4", "5", "6", "1", "2", "3"].enumerated() { put(Key(act: .char([s]), label: s, size: 21), CGFloat(i % 3), CGFloat(i / 3), 3) }
            put(Key(act: .char(["0"]), label: "0", size: 21), 0, 3, 3, span: 3)
        case "edit": for (i, s) in Shape.edits.enumerated() { put(Key(act: .edit(i), label: s, side: true, size: i < 2 ? 19 : 12.5), CGFloat(i % 2), CGFloat(i / 2), 2) }
        case "phrase": for (i, s) in shape.phrases.enumerated() { put(Key(act: .put(s), label: s, size: 12.5), 0, CGFloat(i), 1) }
        case "pick": for i in 0..<4 { put(Key(act: .pick(i), label: "", size: 16), 0, CGFloat(i), 1) }
        default: break
        }
    }
    private func build() {
        stopWipe(nil); stopRule(); last = nil; missed = nil
        for h in holds.values { h.timer?.invalidate() }; holds = [:]; hideBubbles(); tracking = false
        caps.forEach { $0.removeFromSuperview() }
        keys = layoutKeys(); caps = keys.map { _ in Cap() }; caps.forEach { insertSubview($0, at: 0) }
        relabel(); setNeedsLayout()
    }
    private var wide: Bool { page == .kana || page == .digits || flickAbc }
    private func relabel() {
        for (k, c) in zip(keys, caps) {
            var t = k.label
            if case .char(let a) = k.act, shift > 0, a[0].count == 1, a[0].first!.isASCII { t = k.label.uppercased() }
            if k.act == .enter { t = enterName }
            let arrow = k.act == .enter && enterName == "改行", blank = k.act == .space && !wide // 横に長い空白キーと改行は、iPhone の標準と同じ見た目（字なし・矢印）
            if case .pick(let n) = k.act { t = n < picks.count ? picks[n] : ""; c.isHidden = t.isEmpty }
            c.label.text = k.symbol == nil && !arrow && !blank ? t : ""; c.sub.text = k.sub
            let z = shape.text; c.label.font = k.size.map { look.font($0 * z) } ?? (k.side && !(k.label.count == 1) ? look.font(15 * z, .medium) : look.font((wide ? 24 : 22) * z))
            if case .put = k.act, !k.bare { c.label.numberOfLines = 2 }
            c.sub.font = look.font(10 * z, .medium)
            c.isAccessibilityElement = true; c.accessibilityTraits = .keyboardKey; c.accessibilityLabel = k.symbol == nil ? t : ["delete.left": "消す", "face.smiling": "絵文字", "globe": "次のキーボード", "shift": "シフト", "keyboard": "英語をキーボードの並びに", "square.grid.3x3": "英語をフリックに"][k.symbol!] ?? "カーソル"
            let name = k.act == .shift ? (shift == 2 ? "capslock.fill" : shift == 1 ? "shift.fill" : "shift") : arrow ? "return" : k.symbol
            c.icon.image = name.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)) }
        }
        paint()
    }
    private func paint() {
        for (i, c) in caps.enumerated() {
            let k = keys[i], on = holds.values.contains { $0.i == i }, blue = k.act == .enter && enterBlue
            let own = k.fn && look.skin?.fn != nil
            c.backgroundColor = on ? look.down : own ? look.fn : blue ? look.accent : k.bare ? .clear : k.side ? look.side : look.key
            c.label.textColor = own ? look.fnInk : blue ? look.accentInk : k.side ? look.sideInk : look.cap; c.sub.textColor = look.capDim; c.icon.tintColor = own ? look.fnInk : k.side ? look.sideInk : look.cap; c.layer.borderColor = k.bare ? UIColor.clear.cgColor : look.edge.cgColor
        }
        bubble.label.font = look.font(28); for l in cross { l.label.font = look.font(22, .medium) }
    }
    private func rect(_ i: Int) -> CGRect { let f = keys[i].frame, b = bounds; return CGRect(x: f.minX * b.width, y: f.minY * b.height, width: f.width * b.width, height: f.height * b.height) }
    override func layoutSubviews() { super.layoutSubviews(); for (i, c) in caps.enumerated() { c.frame = rect(i).insetBy(dx: wide ? 3 : 2.5, dy: wide ? 3 : 3.5); c.layer.cornerRadius = look.round(c.frame.size) } }

    // ---- 指
    private func find(_ p: CGPoint) -> Int? {
        if let i = keys.indices.first(where: { rect($0).contains(p) }) { return i }
        return keys.indices.min { a, b in d(rect(a), p) < d(rect(b), p) }.flatMap { d(rect($0), p) < 30 ? $0 : nil }
    }
    private func d(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: 0, dy: -2).contains(point) }

    // ---- 指のくせ
    private func name(_ k: Key) -> String { if case .char(let a) = k.act { return a[0] }; return "" }
    private var spot: String { "\(page)\(flickAbc ? "f" : "")|\(place)|\(shape.side == "none" ? "" : shape.left ? "l" : "r")\(Int(shape.w * 20))" }
    /// どのキーのつもりか。字のキーどうしの境目だけ、くせと、次に来そうな字で決める
    private func aim(_ p: CGPoint) -> Int? {
        guard let i = find(p), let f = finger, case .char = keys[i].act else { return find(p) }
        var ids: [Int] = [], all: [Finger.Area] = []
        for (n, k) in keys.enumerated() { if case .char = k.act { let r = rect(n); if d(r, p) < 24 { ids.append(n); all.append(.init(key: name(k), x: r.minX, y: r.minY, w: r.width, h: r.height)) } } }
        guard let at = ids.firstIndex(of: i) else { return i }
        let j = f.aim(spot, p.x, p.y, at, all) { [weak self] key in
            guard let self, self.holds.isEmpty, let n = ids.first(where: { self.name(self.keys[$0]) == key }), case .char(let a) = self.keys[n].act else { return nil }
            return self.likely?(a).map { Likely.sum($0) }
        }
        return ids[j]
    }
    private func way(_ h: Hold, _ a: [String], _ dx: CGFloat, _ dy: CGFloat) -> Int {
        guard let f = finger else { return abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4) }
        return f.way(spot, dx, dy) { [weak self] n in guard let l = self?.likely?(a), l.count == a.count, n < l.count else { return nil }; return l[n] }
    }
    /// 1つ前の字は、消されずに次を打ったところで覚える。すぐ消して打ち直したら、その場所は打ち直したキーのつもりだった
    private func learn(_ h: Hold, _ p: CGPoint, _ t: TimeInterval) {
        guard finger != nil else { return }; let now = Tap(key: name(keys[h.i]), i: h.i, at: h.at, dir: h.dir, dx: p.x - h.at.x, dy: p.y - h.at.y, t: t)
        if let l = last { note(l, l.i, l.dir, 1) }
        if let m = missed, t - m.t < 3 { let a = rect(m.i), b = rect(h.i); if m.i != h.i ? hypot((a.midX - b.midX) / a.width, (a.midY - b.midY) / a.height) < 1.5 : m.dir != h.dir { note(m, h.i, h.dir, 3) } }
        missed = nil; last = now
    }
    private func note(_ t: Tap, _ i: Int, _ dir: Int, _ w: Double) {
        guard keys.indices.contains(i), case .char = keys[i].act else { return }; let r = rect(i)
        finger?.hit(spot, name(keys[i]), (t.at.x - r.midX) / r.width, (t.at.y - r.midY) / r.height, w)
        if dir > 0, hypot(t.dx, t.dy) > 13 { finger?.flick(spot, dir, t.dx, t.dy, w) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // 次のキーを押したら、前に押していた字を先に決める（速く打っても順番が入れ替わらない）
        // ほぼ同時に置いた2本は、つまむ動きかもしれないので、どちらかを離すまで待つ（順番は finish が守る）
        if pinching != nil || tracking || wiping != nil || ruling != nil { return }
        let many = holds.count > 1
        for (t, h) in holds.sorted(by: { $0.value.seq < $1.value.seq }) where !touches.contains(t) && (many || (touches.first?.timestamp ?? 0) - h.t0 > Self.together) { if case .char = keys[h.i].act { finish(t, h) } }
        let pair = !many && (holds.count + touches.count) == 2
        if pair { for h in holds.values where keys[h.i].act == .del && !h.fired { h.timer?.invalidate(); later(h, 0.25) } }
        for t in touches {
            let p = t.location(in: self); guard let i = aim(p) else { continue }
            count += 1
            let h = Hold(i, p, count); h.touch = t; h.t0 = t.timestamp; h.from = t.location(in: nil); h.now = p; holds[t] = h; pressed?(); effect(i)
            switch keys[i].act {
            case .del: later(h, pair ? 0.25 : 0.06)
            case .space:
                h.timer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self, weak h] _ in self?.board(h) }
            case .cursor:
                h.timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self, weak h] _ in self?.again(h) }
            case .char(let a):
                show(h)
                if a.count > 1 { h.timer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { [weak self, weak h] _ in guard let self, let h else { return }; self.guide(h) } }
            default: break
            }
        }
        paint()
    }
    private static let together = 0.12
    /// 空白を長押し：どこへ動かしてもカーソルがついてくる。端まで行ったら、置いているあいだ動き続ける
    private func board(_ h: Hold?) {
        guard let h, ruling == nil, holds.count == 1, holds.values.contains(where: { $0 === h }) else { return }
        if !h.sliding { h.sliding = true; h.moved = h.now.x - h.at.x }
        h.rise = h.now.y - h.at.y; hideBubbles(); tracking = true
        h.timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self, weak h] t in
            guard let self, let h, self.holds.values.contains(where: { $0 === h }) else { t.invalidate(); return }
            let x = h.now.x, dx = x - h.at.x
            if x > self.bounds.width - 18, dx > 10 { self.slide?(1) } else if x < 18, dx < -10 { self.slide?(-1) }
        }
    }
    /// 消すキーは、ほんの少しだけ待ってから効く（つまもうとして触れただけのとき、字を消さない）
    private func later(_ h: Hold, _ s: Double) {
        h.timer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self, weak h] _ in
            guard let self, let h, self.holds.values.contains(where: { $0 === h }) else { return }
            self.erase(h); h.timer = Timer.scheduledTimer(withTimeInterval: 0.36, repeats: false) { [weak self, weak h] _ in self?.again(h) }
        }
    }
    private func erase(_ h: Hold) { if !h.fired { h.fired = true; missed = last; last = nil; fire?(.del, "", 0) } }
    // ---- 空白を横へ：カーソルを動かす（押したところから左右へ、1目盛りが1字）
    private func startRule(_ h: Hold) {
        guard let t = ruleStart?() else { return }
        h.timer?.invalidate(); h.sliding = true; ruling = (h, 0, 0); hideBubbles()
        let k = rect(h.i), f = CGRect(x: 3, y: k.minY + 3, width: bounds.width - 6, height: k.height - 6)
        behind(f, 0); rail.frame = f; rail.set(t.before, after: t.after, from: h.at.x - f.minX, key: min(k.width - 6, 116), look); bringSubviewToFront(rail); rail.isHidden = false
        // 端まで行ったら、置いているあいだ動き続ける
        h.timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self, weak h] t in
            guard let self, let h, let r = self.ruling, r.h === h else { t.invalidate(); return }
            let dx = h.now.x - h.at.x, d = h.now.x > self.bounds.width - 18 && dx > 10 ? 1 : h.now.x < 18 && dx < -10 ? -1 : 0
            if d != 0 { self.ruling?.more += d; self.rule(h) }
        }
    }
    private func rule(_ h: Hold) {
        guard let r = ruling else { return }
        let dx = h.now.x - h.at.x, a = abs(dx), n = (a < Rail.lead * 0.5 ? 0 : max(Int((a - Rail.lead) / Rail.step) + 1, 1) * (dx < 0 ? -1 : 1)) + r.more
        rail.move(h.now.x - rail.frame.minX, more: -r.more)
        if n != r.n { ruling?.n = n; slide?(n - r.n) }
    }
    private func stopRule() { guard let r = ruling else { return }; ruling = nil; r.h.timer?.invalidate(); rail.isHidden = true; behind(rail.frame, 1) }
    // ---- 消す範囲を選ぶ
    private func startWipe(_ h: Hold) {
        guard let t = wipeStart?(h.fired, h.count > 0), !t.isEmpty else { return }
        h.timer?.invalidate(); h.fired = true; h.sliding = true; wiping = (h, t.count, 0, 0)
        let k = rect(h.i), f = CGRect(x: 3, y: k.minY + 3, width: k.maxX - 6, height: k.height - 6)
        behind(f, 0); rail.frame = f; rail.set(t, from: h.at.x - f.minX, key: k.width - 6, look); bringSubviewToFront(rail); rail.isHidden = false
        // 端まで行ったら、置いているあいだ範囲が広がり続ける
        h.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self, weak h] t in
            guard let self, let h, let w = self.wiping, w.h === h else { t.invalidate(); return }
            if h.now.x < 20, w.n < w.all { self.wiping?.more += 1; self.wipe(h) }
        }
    }
    private func wipe(_ h: Hold) {
        guard let w = wiping else { return }
        let dx = h.at.x - h.now.x; if dx < Rail.lead * 0.5 { wiping?.more = 0 }
        let more = wiping?.more ?? 0, n = dx < Rail.lead * 0.5 ? 0 : min(max(Int((dx - Rail.lead) / Rail.step) + 1, 1) + more, w.all)
        rail.move(h.now.x - rail.frame.minX, more: more)
        if n != w.n { wiping?.n = n; wipeTo?(n) }
    }
    private func stopWipe(_ n: Int?) { guard let w = wiping else { return }; wiping = nil; w.h.timer?.invalidate(); rail.isHidden = true; behind(rail.frame, 1); wipeEnd?(n) }
    /// バーの後ろのキーはしまう（ガラスの向こうに、角や字が残らないように）
    private func behind(_ f: CGRect, _ a: CGFloat) { UIView.animate(withDuration: a == 0 ? 0.12 : 0.18) { for c in self.caps where a == 1 || f.insetBy(dx: -4, dy: -4).contains(c.frame) { c.alpha = a } } }
    /// 2本の指が、たがいに近づく（離れる）向きに、はっきり動いたら、つまむ動き。両手のフリックは、もっと短い時間で終わる
    private func startPinch() -> Bool {
        guard pinch != nil, holds.count == 2 else { return false }
        let h = holds.values.sorted { $0.seq < $1.seq }
        guard let s = h[0].touch, let t = h[1].touch, h[1].t0 - h[0].t0 < Self.together, max(s.timestamp, t.timestamp) - h[1].t0 > 0.15,
              !h[0].sliding, !h[1].sliding, !h[0].fired, !h[1].fired else { return false }
        let a = s.location(in: nil), b = t.location(in: nil), p = h[0].from, q = h[1].from
        let u = CGPoint(x: a.x - p.x, y: a.y - p.y), v = CGPoint(x: b.x - q.x, y: b.y - q.y)
        // 2本が逆の向きに動いて、間がはっきり変わったか（始めの指の近さは問わない）
        guard u.x * v.x + u.y * v.y < 0, min(hypot(u.x, u.y), hypot(v.x, v.y)) > 6, abs(hypot(b.x - a.x, b.y - a.y) - hypot(q.x - p.x, q.y - p.y)) > 36 else { return false }
        for o in h { o.timer?.invalidate() }; holds = [:]; hideBubbles(); paint()
        pinching = (s, t, max(hypot(b.x - a.x, b.y - a.y), 1)); return true
    }
    private func pinched(_ end: Bool) {
        guard let p = pinching else { return }
        let a = p.a.location(in: nil), b = p.b.location(in: nil); if end { pinching = nil }
        pinch?(hypot(b.x - a.x, b.y - a.y) / p.base, end)
    }
    private func again(_ h: Hold?) {
        guard let h, holds.values.contains(where: { $0 === h }) else { return }
        h.count += 1; missed = nil; fire?(keys[h.i].act, h.dir == 3 ? "r" : "", h.count)
        h.timer = Timer.scheduledTimer(withTimeInterval: h.count > 16 ? 0.045 : 0.085, repeats: false) { [weak self, weak h] _ in self?.again(h) }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if pinching != nil || startPinch() { pinched(false); return }
        for t in touches {
            guard let h = holds[t] else { continue }
            let p = t.location(in: self), dx = p.x - h.at.x, dy = p.y - h.at.y
            switch keys[h.i].act {
            case .char(let a):
                if a.count == 1 { if let n = find(p), n != h.i, case .char(let to) = keys[n].act, to.count == 1 { h.i = n; paint(); show(h) }; continue }
                let r: CGFloat = 13
                let dir = hypot(dx, dy) < r ? 0 : way(h, a, dx, dy)
                if dir != h.dir { h.dir = dir; show(h) }
            case .cursor: h.dir = dx > 12 ? 3 : dx < -12 ? 1 : h.dir
            case .space:
                h.now = p
                if tracking { let n = Int((dy - h.rise) / 26); if n != 0 { h.rise += CGFloat(n) * 26; climb?(n > 0 ? 1 : -1) } }
                if !h.sliding, abs(dx) > Rail.lead, abs(dy) < abs(dx) * 1.2, holds.count == 1 { startRule(h) }
                if ruling != nil { rule(h) } else if h.sliding { let n = Int((dx - h.moved) / 9); if n != 0 { h.moved += CGFloat(n) * 9; slide?(n) } }
            case .del:
                h.now = p; if !h.sliding, dx < -Rail.lead, abs(dy) < -dx * 1.2, holds.count == 1 { startWipe(h) }
                if h.sliding { wipe(h) }
            default: break
            }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let p = pinching { if touches.contains(p.a) || touches.contains(p.b) { pinched(true) }; return }
        for t in touches.sorted(by: { holds[$0]?.seq ?? 0 < holds[$1]?.seq ?? 0 }) { if let h = holds[t] { finish(t, h) } }; paint()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if let p = pinching, touches.contains(p.a) || touches.contains(p.b) { pinched(true) }; tracking = false; stopWipe(nil); stopRule(); for t in touches { holds[t]?.timer?.invalidate(); holds[t] = nil }; hideBubbles(); paint() }
    private func finish(_ t: UITouch, _ h: Hold) {
        // 先に押した字がまだ決まっていなければ、そちらから
        for (u, o) in holds.sorted(by: { $0.value.seq < $1.value.seq }) where o.seq < h.seq { if case .char = keys[o.i].act { finish(u, o) } else if keys[o.i].act == .del { erase(o) } }
        h.timer?.invalidate(); holds[t] = nil; hideBubbles(); beat = (h.t0, t.timestamp)
        let k = keys[h.i]
        switch k.act {
        case .char: if let s = value(h) { learn(h, t.location(in: self), t.timestamp); fire?(k.act, s, 0) }
        case .del: if h.sliding { stopWipe(wiping?.n) } else { erase(h) }
        case .cursor: if h.count == 0 { fire?(.cursor, h.dir == 3 ? "r" : "", 0) }
        case .space: tracking = false; stopRule(); if !h.sliding { fire?(.space, "", 0) }
        default: fire?(k.act, "", 0)
        }
    }
    private func value(_ h: Hold) -> String? {
        guard case .char(let a) = keys[h.i].act else { return nil }
        let s = h.dir < a.count && !a[h.dir].isEmpty ? a[h.dir] : a[0]
        return shift > 0 && s.count == 1 && s.first!.isASCII ? s.uppercased() : s
    }
    private func show(_ h: Hold) {
        guard case .char(let a) = keys[h.i].act, let s = value(h) else { return }
        if !cross[0].isHidden { mark(h); return }
        let r = rect(h.i), w = max(r.width, 46), hh: CGFloat = 50
        bubble.label.text = s; bubble.set(on: false, look); bubble.isHidden = a.count > 1 && h.dir == 0
        bubble.frame = CGRect(x: min(max(r.midX - w / 2, 2), bounds.width - w - 2), y: r.minY - hh + 2, width: w, height: hh); bringSubviewToFront(bubble)
    }
    private func guide(_ h: Hold) {
        guard case .char(let a) = keys[h.i].act else { return }
        bubble.isHidden = true
        let r = rect(h.i).insetBy(dx: 3, dy: 3), off = [CGPoint.zero, CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)]
        for i in 0..<5 { let l = cross[i]; l.isHidden = i >= a.count || a[i].isEmpty; if l.isHidden { continue }; l.label.text = shift > 0 && a[i].first!.isASCII ? a[i].uppercased() : a[i]; l.frame = r.offsetBy(dx: off[i].x * (r.width + 2), dy: off[i].y * (r.height + 2)); bringSubviewToFront(l) }
        // ガラスの向こうに、下のキーの字が残らないように
        for c in caps where cross.contains(where: { !$0.isHidden && $0.frame.insetBy(dx: 6, dy: 6).intersects(c.frame) }) { for v in [c.label, c.sub, c.icon] as [UIView] { v.alpha = 0 } }
        mark(h)
    }
    private func mark(_ h: Hold) { for (i, l) in cross.enumerated() where !l.isHidden { l.set(on: i == h.dir, look) } }
    /// きせかえの「押したとき」：キーから輪がひろがる／粒がはじける。描くのは押したときだけで、終わったら消す
    private func effect(_ i: Int) {
        guard let fx = look.skin?.fx, fx != "none", !UIAccessibility.isReduceMotionEnabled, (layer.sublayers?.filter { $0.name == "fx" }.count ?? 0) < 60 else { return }
        let r = rect(i), c = CGPoint(x: r.midX, y: r.midY), color = look.accent.cgColor
        func run(_ l: CALayer, _ a: [CABasicAnimation], _ t: Double) {
            l.name = "fx"; l.position = c; l.opacity = 0; layer.addSublayer(l)
            let g = CAAnimationGroup(); g.animations = a; g.duration = t; g.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }; l.add(g, forKey: "fx"); CATransaction.commit()
        }
        func anim(_ k: String, _ a: Any, _ b: Any) -> CABasicAnimation { let x = CABasicAnimation(keyPath: k); x.fromValue = a; x.toValue = b; return x }
        if fx == "ring" {
            let l = CAShapeLayer(), d = min(r.width, r.height); l.bounds = CGRect(x: 0, y: 0, width: d, height: d); l.path = CGPath(ellipseIn: l.bounds, transform: nil); l.fillColor = nil; l.strokeColor = color; l.lineWidth = 2
            run(l, [anim("transform.scale", 0.5, 2.1), anim("opacity", 0.9, 0), anim("lineWidth", 3, 0.4)], 0.5)
        } else {
            for n in 0..<7 {
                let l = CALayer(), a = Double(n) / 7 * 2 * .pi + .random(in: -0.35...0.35), d = Double.random(in: 26...52), s = CGFloat.random(in: 3...6)
                l.bounds = CGRect(x: 0, y: 0, width: s, height: s); l.cornerRadius = s / 2; l.backgroundColor = color
                run(l, [anim("position", NSValue(cgPoint: c), NSValue(cgPoint: CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d))), anim("opacity", 1, 0), anim("transform.scale", 1, 0.3)], 0.48)
            }
        }
    }
    private func hideBubbles() {
        bubble.isHidden = true; guard cross.contains(where: { !$0.isHidden }) else { return }
        cross.forEach { $0.isHidden = true }; if !tracking { for c in caps { for v in [c.label, c.sub, c.icon] as [UIView] { v.alpha = 1 } } }
    }
    func release() { last = nil; missed = nil; pinched(true); tracking = false; stopWipe(nil); stopRule(); for h in holds.values { h.timer?.invalidate() }; holds = [:]; hideBubbles(); paint() }
}

/// Liquid Glass（iOS 26 より前は、すりガラス）
func glass(_ v: UIVisualEffectView, _ r: CGFloat, tint: UIColor?) {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
        let g = UIGlassEffect(style: .regular); g.tintColor = tint
        v.effect = g; v.cornerConfiguration = .corners(radius: .fixed(Double(r))); return
    }
    #endif
    v.effect = UIBlurEffect(style: tint == nil ? .systemThinMaterial : .systemThickMaterial); v.layer.cornerRadius = r; v.layer.cornerCurve = .continuous; v.clipsToBounds = true
}
/// 押したときに浮かぶ字。1つぶのガラス
final class Drop: UIView {
    let label = UILabel()
    private let pane = UIVisualEffectView(effect: nil)
    private var was: (tint: UIColor?, dark: Bool)?
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; isHidden = true; addSubview(pane); pane.contentView.addSubview(label)
        label.textAlignment = .center; label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.5
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); pane.frame = bounds; label.frame = bounds.insetBy(dx: 3, dy: 0) }
    /// on：指が向いている字。色つきのガラスにする
    func set(on: Bool, _ look: Look) {
        var w: CGFloat = 0; let d = look.popInk.getWhite(&w, alpha: nil) ? w > 0.5 : look.dark, tint = on ? look.accent : look.pop.withAlphaComponent(0.2)
        label.textColor = on ? look.accentInk : look.popInk
        if let p = was, p.dark == d, p.tint == tint { return }
        was = (tint, d); overrideUserInterfaceStyle = d ? .dark : .light; glass(pane, 16, tint: tint)
    }
}

/// 消す範囲を選ぶとき・カーソルを動かすときの目盛り。1つが1字で、長い目盛りは文の切れ目
final class Rail: UIView {
    static let lead: CGFloat = 16, step: CGFloat = 11
    /// 溝もつまみも Liquid Glass（iOS 26 より前は、すりガラス）。つまみは、溝より少しだけ大きい
    private let track = UIVisualEffectView(effect: nil), knob = UIVisualEffectView(effect: nil), face = UIImageView()
    private let ticks = CAShapeLayer(), talls = CAShapeLayer(), gone = UIView()
    private var from: CGFloat = 0, key: CGFloat = 0, dark: Bool?, both = false
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; accessibilityIdentifier = "rail"
        addSubview(track); addSubview(knob); track.contentView.addSubview(gone); track.contentView.clipsToBounds = true
        for l in [ticks, talls] { l.lineCap = .round; track.contentView.layer.addSublayer(l) }
        face.contentMode = .center; knob.contentView.addSubview(face)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// after：カーソルより後ろの字。あれば、左右どちらへも動かす目盛りになる
    func set(_ t: [Character], after: [Character]? = nil, from: CGFloat, key: CGFloat, _ look: Look) {
        self.from = from; self.key = key; both = after != nil
        face.image = UIImage(systemName: both ? "arrow.left.and.right" : "delete.left.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        // きせかえでは、暗い画面でも明るい地のことがある。上の段の字の色で決める
        var w: CGFloat = 0; let d = look.ink.getWhite(&w, alpha: nil) ? w > 0.5 : look.dark
        if dark != d { dark = d; overrideUserInterfaceStyle = d ? .dark : .light }
        let ink: UIColor = d ? .white : .black
        track.frame = bounds; track.contentView.layer.cornerRadius = bounds.height / 2
        glass(track, bounds.height / 2, tint: nil); glass(knob, bounds.height / 2 + 3, tint: UIColor(white: 1, alpha: d ? 0.24 : 0.6))
        face.tintColor = ink; gone.backgroundColor = ink.withAlphaComponent(0.1)
        let a = UIBezierPath(), b = UIBezierPath(), m = bounds.height / 2
        func mark(_ x: CGFloat, _ stop: Bool) { let l = stop ? b : a, h: CGFloat = stop ? 9 : 4; l.move(to: CGPoint(x: x, y: m - h)); l.addLine(to: CGPoint(x: x, y: m + h)) }
        func ends(_ c: Character) -> Bool { "、。，．,.!?！？…」』）)\n 　".contains(c) }
        for k in 0..<min(t.count, 600) { mark(from - Self.lead - CGFloat(k) * Self.step, k + 1 == t.count || ends(t[t.count - k - 2])) }
        if let t = after { for k in 0..<min(t.count, 600) { mark(from + Self.lead + CGFloat(k) * Self.step, k + 1 == t.count || ends(t[k])) } }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        ticks.path = a.cgPath; talls.path = b.cgPath; for (l, o) in [(ticks, 0.45), (talls, 0.9)] { l.strokeColor = ink.withAlphaComponent(o).cgColor; l.lineWidth = 1.5; l.position = .zero }
        CATransaction.commit(); move(from, more: 0)
    }
    func move(_ x: CGFloat, more: Int) {
        let c = min(max(x, key / 2), bounds.width - key / 2)
        CATransaction.begin(); CATransaction.setDisableActions(true); for l in [ticks, talls] { l.position.x = CGFloat(more) * Self.step }; CATransaction.commit()
        knob.frame = CGRect(x: c - key / 2, y: -3, width: key, height: bounds.height + 6); face.frame = knob.bounds; 
        let o = from + CGFloat(more) * Self.step // 動かすときは、もとの場所からつまみまでを塗る
        gone.frame = both ? CGRect(x: min(o, c), y: 0, width: abs(o - c), height: bounds.height) : CGRect(x: c, y: 0, width: max(bounds.width - c, 0), height: bounds.height)
    }
}
