import UIKit

enum KeyAct: Equatable {
    case char([String])            // 中・左・上・右・下
    case del, space, enter, daku, shift, cursor, globe, panel
    case page(Page)
}
enum Page: Equatable { case kana, roman, abc, digits, sym, sym2 }

struct Key {
    var act: KeyAct
    var label: String
    var sub: String = ""
    var symbol: String? = nil      // SF Symbols
    var side = false
    var frame: CGRect = .zero      // 0〜1 の割合
}

struct Look {
    var dark: Bool, photo: Bool
    var ink: UIColor { dark ? .white : .black }
    var dim: UIColor { ink.withAlphaComponent(0.56) }
    var key: UIColor { photo ? UIColor(white: dark ? 1 : 1, alpha: dark ? 0.17 : 0.55) : dark ? UIColor(white: 1, alpha: 0.15) : .white }
    var side: UIColor { photo ? UIColor(white: dark ? 0 : 1, alpha: 0.28) : dark ? UIColor(white: 1, alpha: 0.07) : UIColor(white: 0, alpha: 0.07) }
    var down: UIColor { dark ? UIColor(white: 1, alpha: 0.38) : UIColor(white: 0, alpha: 0.2) }
    var edge: UIColor { UIColor(white: 1, alpha: photo ? 0.26 : dark ? 0.1 : 0) }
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
    var look = Look(dark: true, photo: false) { didSet { paint() } }
    var page: Page = .kana { didSet { if page != oldValue { build() } } }
    var shift = 0 { didSet { if shift != oldValue { relabel() } } } // 0 なし・1 次の1字・2 ずっと
    var showGlobe = false { didSet { if showGlobe != oldValue { build() } } }
    var enterName = "改行" { didSet { if enterName != oldValue { relabel() } } }
    var enterBlue = false { didSet { if enterBlue != oldValue { paint() } } }
    var home: Page = .kana
    /// 押したとき（すぐ）
    var pressed: (() -> Void)?
    /// 決まったとき。2つ目は、くり返しの回数（0 が最初）
    var fire: ((KeyAct, String, Int) -> Void)?
    /// 空白を押したまま動かして、カーソルを動かす
    var slide: ((Int) -> Void)?

    private var keys: [Key] = [], caps: [Cap] = []
    private final class Hold { var i: Int; let at: CGPoint; var dir = 0; var timer: Timer?; var count = 0; var sliding = false; var moved: CGFloat = 0; init(_ i: Int, _ p: CGPoint) { self.i = i; at = p } }
    private var holds: [UITouch: Hold] = [:]
    private let bubble = UILabel()
    private var cross: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame); isMultipleTouchEnabled = true
        bubble.textAlignment = .center; bubble.layer.cornerRadius = 12; bubble.layer.cornerCurve = .continuous; bubble.clipsToBounds = true; bubble.isHidden = true; bubble.font = .systemFont(ofSize: 28)
        addSubview(bubble)
        for _ in 0..<5 { let l = UILabel(); l.textAlignment = .center; l.font = .systemFont(ofSize: 21, weight: .medium); l.layer.cornerRadius = 10; l.layer.cornerCurve = .continuous; l.clipsToBounds = true; l.isHidden = true; addSubview(l); cross.append(l) }
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    // ---- 並び
    private func layoutKeys() -> [Key] {
        var o: [Key] = []
        func put(_ k: Key, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { var k = k; k.frame = CGRect(x: x, y: y, width: w, height: h); o.append(k) }
        func flick(_ s: String) -> Key { let a = s.map { $0 == "＿" ? "" : String($0) }; return Key(act: .char(a), label: a[0]) }
        let cur = showGlobe ? Key(act: .globe, label: "", symbol: "globe", side: true) : Key(act: .cursor, label: "", symbol: "arrow.left.and.right", side: true)
        let panel = Key(act: .panel, label: "", symbol: "face.smiling", side: true)
        let del = Key(act: .del, label: "", symbol: "delete.left", side: true), enter = Key(act: .enter, label: enterName, side: true)
        switch page {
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
            put(del, w * 4, 0, w, h); put(Key(act: .space, label: "空白", side: true), w * 4, h, w, h); put(enter, w * 4, h * 2, w, h * 2)
        case .roman, .abc, .sym, .sym2:
            let letters = page == .roman || page == .abc
            let lines: [String]
            if letters { lines = ["1234567890", "qwertyuiop", page == .roman ? "asdfghjklー" : "asdfghjkl", "zxcvbnm"] }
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
            put(letters ? Key(act: .page(home == .kana && page == .abc ? .digits : .sym), label: "123", side: true) : Key(act: .page(home == .kana ? .kana : .roman), label: "あいう", side: true), 0, h * 4, 0.13, h)
            put(page == .abc ? Key(act: .page(home), label: "あ", side: true) : Key(act: .page(.abc), label: "ABC", side: true), 0.13, h * 4, 0.12, h)
            put(panel, 0.25, h * 4, 0.1, h)
            var x: CGFloat = 0.35; if showGlobe { put(cur, x, h * 4, 0.1, h); x = 0.45 }
            put(Key(act: .space, label: "空白"), x, h * 4, 0.61 - x, h)
            put(Key(act: .char([","]), label: page == .roman ? "、" : ","), 0.61, h * 4, 0.1, h)
            put(Key(act: .char(["."]), label: page == .roman ? "。" : "."), 0.71, h * 4, 0.1, h)
            put(enter, 0.81, h * 4, 0.19, h)
        }
        return o
    }
    private func build() {
        for h in holds.values { h.timer?.invalidate() }; holds = [:]; hideBubbles()
        caps.forEach { $0.removeFromSuperview() }
        keys = layoutKeys(); caps = keys.map { _ in Cap() }; caps.forEach { insertSubview($0, at: 0) }
        relabel(); setNeedsLayout()
    }
    private var wide: Bool { page == .kana || page == .digits }
    private func relabel() {
        for (k, c) in zip(keys, caps) {
            var t = k.label
            if case .char(let a) = k.act, shift > 0, a[0].count == 1, a[0].first!.isASCII { t = a[0].uppercased() }
            if k.act == .enter { t = enterName }
            c.label.text = k.symbol == nil ? t : ""; c.sub.text = k.sub
            c.label.font = k.side && !(k.label.count == 1) ? .systemFont(ofSize: 15, weight: .medium) : .systemFont(ofSize: wide ? 24 : 22)
            c.sub.font = .systemFont(ofSize: 10, weight: .medium)
            c.isAccessibilityElement = true; c.accessibilityTraits = .keyboardKey; c.accessibilityLabel = k.symbol == nil ? t : ["delete.left": "消す", "face.smiling": "絵文字", "globe": "次のキーボード", "shift": "シフト"][k.symbol!] ?? "カーソル"
            let name = k.act == .shift ? (shift == 2 ? "capslock.fill" : shift == 1 ? "shift.fill" : "shift") : k.symbol
            c.icon.image = name.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)) }
        }
        paint()
    }
    private func paint() {
        for (i, c) in caps.enumerated() {
            let k = keys[i], on = holds.values.contains { $0.i == i }, blue = k.act == .enter && enterBlue
            c.backgroundColor = on ? look.down : blue ? .systemBlue : k.side ? look.side : look.key
            c.label.textColor = blue ? .white : look.ink; c.sub.textColor = look.dim; c.icon.tintColor = look.ink; c.layer.borderColor = look.edge.cgColor
        }
        let b = look.dark ? UIColor(white: 0.26, alpha: 1) : .white
        bubble.backgroundColor = b; bubble.textColor = look.ink
        for l in cross { l.backgroundColor = b; l.textColor = look.ink }
    }
    private func rect(_ i: Int) -> CGRect { let f = keys[i].frame, b = bounds; return CGRect(x: f.minX * b.width, y: f.minY * b.height, width: f.width * b.width, height: f.height * b.height) }
    override func layoutSubviews() { super.layoutSubviews(); for (i, c) in caps.enumerated() { c.frame = rect(i).insetBy(dx: wide ? 3 : 2.5, dy: wide ? 3 : 3.5) } }

    // ---- 指
    private func find(_ p: CGPoint) -> Int? {
        if let i = keys.indices.first(where: { rect($0).contains(p) }) { return i }
        return keys.indices.min { a, b in d(rect(a), p) < d(rect(b), p) }.flatMap { d(rect($0), p) < 30 ? $0 : nil }
    }
    private func d(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: 0, dy: -2).contains(point) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // 次のキーを押したら、前に押していた字を先に決める（速く打っても順番が入れ替わらない）
        for (t, h) in holds where !touches.contains(t) { if case .char = keys[h.i].act { finish(t, h) } }
        for t in touches {
            let p = t.location(in: self); guard let i = find(p) else { continue }
            let h = Hold(i, p); holds[t] = h; pressed?()
            switch keys[i].act {
            case .del, .cursor:
                if keys[i].act == .del { fire?(.del, "", 0) }
                h.timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self, weak h] _ in self?.again(h) }
            case .char(let a):
                show(h)
                if a.count > 1 { h.timer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { [weak self, weak h] _ in guard let self, let h else { return }; self.guide(h) } }
            default: break
            }
        }
        paint()
    }
    private func again(_ h: Hold?) {
        guard let h, holds.values.contains(where: { $0 === h }) else { return }
        h.count += 1; fire?(keys[h.i].act, h.dir == 3 ? "r" : "", h.count)
        h.timer = Timer.scheduledTimer(withTimeInterval: h.count > 16 ? 0.045 : 0.085, repeats: false) { [weak self, weak h] _ in self?.again(h) }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let h = holds[t] else { continue }
            let p = t.location(in: self), dx = p.x - h.at.x, dy = p.y - h.at.y
            switch keys[h.i].act {
            case .char(let a):
                if a.count == 1 { if let n = find(p), n != h.i, case .char = keys[n].act { h.i = n; paint(); show(h) }; continue }
                let r: CGFloat = 13
                let dir = hypot(dx, dy) < r ? 0 : abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4)
                if dir != h.dir { h.dir = dir; show(h) }
            case .cursor: h.dir = dx > 12 ? 3 : dx < -12 ? 1 : h.dir
            case .space:
                if !h.sliding, abs(dx) > 14 { h.sliding = true; h.moved = dx }
                if h.sliding { let n = Int((dx - h.moved) / 9); if n != 0 { h.moved += CGFloat(n) * 9; slide?(n) } }
            default: break
            }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { if let h = holds[t] { finish(t, h) } }; paint() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { holds[t]?.timer?.invalidate(); holds[t] = nil }; hideBubbles(); paint() }
    private func finish(_ t: UITouch, _ h: Hold) {
        h.timer?.invalidate(); holds[t] = nil; hideBubbles()
        let k = keys[h.i]
        switch k.act {
        case .char: if let s = value(h) { fire?(k.act, s, 0) }
        case .del: break
        case .cursor: if h.count == 0 { fire?(.cursor, h.dir == 3 ? "r" : "", 0) }
        case .space: if !h.sliding { fire?(.space, "", 0) }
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
        bubble.text = s; bubble.isHidden = a.count > 1 && h.dir == 0
        bubble.frame = CGRect(x: min(max(r.midX - w / 2, 2), bounds.width - w - 2), y: r.minY - hh + 2, width: w, height: hh); bringSubviewToFront(bubble)
    }
    private func guide(_ h: Hold) {
        guard case .char(let a) = keys[h.i].act else { return }
        bubble.isHidden = true
        let r = rect(h.i).insetBy(dx: 3, dy: 3), off = [CGPoint.zero, CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)]
        for i in 0..<5 { let l = cross[i]; l.isHidden = i >= a.count || a[i].isEmpty; if l.isHidden { continue }; l.text = a[i]; l.frame = r.offsetBy(dx: off[i].x * (r.width + 2), dy: off[i].y * (r.height + 2)); bringSubviewToFront(l) }
        mark(h)
    }
    private func mark(_ h: Hold) { let b = look.dark ? UIColor(white: 0.26, alpha: 1) : UIColor.white; for (i, l) in cross.enumerated() { l.backgroundColor = i == h.dir ? .systemBlue : b; l.textColor = i == h.dir ? .white : look.ink } }
    private func hideBubbles() { bubble.isHidden = true; cross.forEach { $0.isHidden = true } }
    func release() { for h in holds.values { h.timer?.invalidate() }; holds = [:]; hideBubbles(); paint() }
}
