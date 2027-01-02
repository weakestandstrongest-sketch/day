import UIKit
import HibiKeysCore

/// 上の段：打った語が並ぶ。押すと選び直し、あいだの線を引くと区切り直し、長押しで2つに分ける
final class SegBar: UIView, UIGestureRecognizerDelegate {
    var look = Look(dark: true, photo: false) { didSet { draw() } }
    var tap: ((Int) -> Void)?, move: ((Int, Int, Bool) -> Void)?, cut: ((Int, Int) -> Void)?
    private let scroll = UIScrollView()
    private var segs: [Seg] = [], sel: Int?, at = -1, chips: [UIView] = [], lines: [(x: CGFloat, i: Int)] = []
    private var drag: (i: Int, n: Int, all: Int, x: CGFloat)?
    private var pan: UIPanGestureRecognizer!

    override init(frame: CGRect) {
        super.init(frame: frame); scroll.showsHorizontalScrollIndicator = false; scroll.alwaysBounceHorizontal = true; addSubview(scroll)
        pan = UIPanGestureRecognizer(target: self, action: #selector(dragged)); pan.delegate = self; scroll.addGestureRecognizer(pan); scroll.panGestureRecognizer.require(toFail: pan)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let l = UILongPressGestureRecognizer(target: self, action: #selector(held)); l.minimumPressDuration = 0.45; scroll.addGestureRecognizer(l)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { scroll.frame = bounds; draw() }

    /// at：カーソルのすぐ前の語。途中にあるときだけ、そこに棒を出す
    func set(_ s: [Seg], sel: Int?, at: Int) { segs = s; self.sel = sel; self.at = at; draw() }
    private func draw() {
        chips.forEach { $0.removeFromSuperview() }; chips = []; lines = []
        var x: CGFloat = 8; let h = bounds.height
        func caret(_ x: CGFloat) { let c = UIView(frame: CGRect(x: x, y: h * 0.26, width: 2.5, height: h * 0.52)); c.backgroundColor = look.accent; c.layer.cornerRadius = 1.25; scroll.addSubview(c); chips.append(c) }
        if at < 0, !segs.isEmpty { caret(3) }
        for (i, s) in segs.enumerated() {
            let v = UIView(), t = UILabel(), r = UILabel()
            t.text = s.text.replacingOccurrences(of: "\n", with: "⏎"); t.font = look.font(18); t.textColor = i == sel ? look.cap : look.ink; r.text = s.ruby ?? ""; r.font = look.font(9.5); r.textColor = i == sel ? look.capDim : look.dim; r.textAlignment = .center; t.textAlignment = .center
            let w = max(t.intrinsicContentSize.width, r.intrinsicContentSize.width, 12) + 14
            v.frame = CGRect(x: x, y: 2, width: w, height: h - 4); r.frame = CGRect(x: 0, y: 3, width: w, height: 12); t.frame = CGRect(x: 0, y: 14, width: w, height: h - 20)
            v.layer.cornerRadius = 9; v.layer.cornerCurve = .continuous
            if i == sel { v.backgroundColor = look.key; v.layer.borderWidth = 1; v.layer.borderColor = look.ink.withAlphaComponent(0.7).cgColor }
            v.isAccessibilityElement = true; v.accessibilityLabel = "語 " + s.text; v.accessibilityTraits = .button
            v.addSubview(r); v.addSubview(t); scroll.addSubview(v); chips.append(v); x += w
            if i + 1 < segs.count {
                let both = !s.latin && !segs[i + 1].latin
                let l = UIView(frame: CGRect(x: x + 2.5, y: h * 0.28, width: both ? 2 : 1, height: h * 0.46)); l.backgroundColor = look.ink.withAlphaComponent(both ? 0.42 : 0.14); l.layer.cornerRadius = 1
                if both { l.isAccessibilityElement = true; l.accessibilityLabel = "区切り \(i)" }
                scroll.addSubview(l); chips.append(l); if both { lines.append((x + 3.5, i)) }
                if i == at { l.backgroundColor = .clear; caret(x + 2.25) }
                x += 7
            }
        }
        scroll.contentSize = CGSize(width: x + 8, height: h)
        guard drag == nil else { return }
        let near = sel ?? at, all = boxes
        if near < segs.count - 1 || sel != nil, let v = all.indices.contains(near) ? all[near] : all.first { scroll.scrollRectToVisible(v.frame.insetBy(dx: -30, dy: 0), animated: false) }
        else { scroll.contentOffset.x = max(0, scroll.contentSize.width - bounds.width) }
    }
    private var boxes: [UIView] { chips.filter { $0.accessibilityTraits.contains(.button) } }
    private func hit(_ x: CGFloat) -> Int? { boxes.indices.min { abs(boxes[$0].frame.midX - x) - boxes[$0].frame.width / 2 < abs(boxes[$1].frame.midX - x) - boxes[$1].frame.width / 2 } }
    private func line(_ x: CGFloat) -> Int? { lines.min { abs($0.x - x) < abs($1.x - x) }.flatMap { abs($0.x - x) < 15 ? $0.i : nil } }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === pan else { return true }
        let p = pan.location(in: scroll), t = pan.translation(in: scroll); return line(p.x - t.x) != nil
    }
    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let x = g.location(in: scroll).x
        switch g.state {
        case .began:
            guard let i = line(x - g.translation(in: scroll).x), i + 1 < segs.count else { return }
            drag = (i, segs[i].kana.count, segs[i].kana.count + segs[i + 1].kana.count, x)
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed, .ended:
            guard let d = drag else { return }
            let n = d.n + Int(((x - d.x) / 15).rounded()), end = g.state == .ended
            if end { drag = nil }
            move?(d.i, end ? min(max(n, 0), d.all) : min(max(n, 1), d.all - 1), end)
        default: drag = nil
        }
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) { if let i = hit(g.location(in: scroll).x) { tap?(i) } }
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let i = hit(g.location(in: scroll).x), !segs[i].latin, segs[i].kana.count > 1 else { return }
        let f = boxes[i].frame, n = segs[i].kana.count
        cut?(i, min(max(Int(((g.location(in: scroll).x - f.minX) / f.width * CGFloat(n)).rounded()), 1), n - 1))
    }
}

/// 消す範囲を選んでいるあいだ、上の2段に出す：残る字はそのまま、消える字には線
final class WipeBar: UIView {
    private let line = UILabel(), note = UILabel(), caret = UIView()
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; caret.layer.cornerRadius = 1; caret.accessibilityIdentifier = "caret"; addSubview(caret); line.lineBreakMode = .byClipping; addSubview(line); addSubview(note); line.accessibilityIdentifier = "wipe" }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { line.frame = CGRect(x: 14, y: 6, width: bounds.width - 28, height: 38); note.frame = CGRect(x: 14, y: 46, width: bounds.width - 28, height: 24) }
    func set(_ t: [Character], _ n: Int, _ look: Look) {
        // 字の場所は動かさず、線だけがのびる。入りきらないほど長いときは、切れ目のまわりを見せる
        let room = max(Int((bounds.width - 28) / 20), 8), k = t.count - n, a = n <= room - 5 ? max(t.count - room, 0) : max(k - 5, 0), b = min(a + room, t.count)
        func show(_ s: ArraySlice<Character>) -> String { String(s).replacingOccurrences(of: "\n", with: "⏎") }
        let f = look.font(19), tint = look.accent, out = NSMutableAttributedString(string: (a > 0 ? "…" : "") + show(t[a..<k]), attributes: [.font: f, .foregroundColor: look.ink])
        let head = out.length
        out.append(NSAttributedString(string: show(t[k..<b]) + (b < t.count ? "…" : ""), attributes: [.font: f, .foregroundColor: look.dim, .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: look.ink]))
        // 縦のバー：消える字の、いちばん前に立つ
        let x = 14 + min(out.attributedSubstring(from: NSRange(location: 0, length: head)).size().width, bounds.width - 28); caret.backgroundColor = tint
        let to = CGRect(x: x - 1, y: 12, width: 2, height: 26)
        if n == 0 || abs(caret.frame.minX - to.minX) > 60 { caret.layer.removeAllAnimations(); caret.frame = to } else { UIView.animate(withDuration: 0.09, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { self.caret.frame = to } }
        line.attributedText = out; note.font = look.font(13, .medium); note.textColor = look.dim; note.text = n == 0 ? "離すと、何も消えません" : "離すと、\(n)文字消えます"
    }
}

/// 下の段：候補
final class PickBar: UIView {
    var look = Look(dark: true, photo: false) { didSet { draw() } }
    var tap: ((Int) -> Void)?, hold: ((Int) -> Void)?
    private let scroll = UIScrollView()
    private var items: [String] = [], on = -1
    override init(frame: CGRect) { super.init(frame: frame); scroll.showsHorizontalScrollIndicator = false; scroll.alwaysBounceHorizontal = true; scroll.delaysContentTouches = true; addSubview(scroll)
        let l = UILongPressGestureRecognizer(target: self, action: #selector(held)); l.minimumPressDuration = 0.42; scroll.addGestureRecognizer(l) }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { let w = scroll.frame.width; scroll.frame = bounds; if w != bounds.width { draw() } }
    func set(_ t: [String], on: Int = -1) { if t != items { scroll.contentOffset.x = 0 }; items = t; self.on = on; draw() }
    private func draw() {
        scroll.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 8; let h = bounds.height
        for (i, s) in items.enumerated() {
            let b = UIButton(type: .custom); b.setTitle(s.replacingOccurrences(of: "\n", with: " "), for: .normal); b.titleLabel?.font = look.font(17); b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.setTitleColor(i == on ? look.cap : look.ink, for: .normal); b.setTitleColor(look.dim, for: .highlighted); b.tag = i; b.addTarget(self, action: #selector(hit), for: .touchUpInside); b.accessibilityLabel = "候補 " + s
            let w = min(max(b.intrinsicContentSize.width + 22, 44), 300); b.frame = CGRect(x: x, y: 2, width: w, height: h - 4); b.layer.cornerRadius = (h - 4) / 2; b.layer.cornerCurve = .continuous
            if i == on { b.backgroundColor = look.key }
            scroll.addSubview(b); x += w + 2
        }
        scroll.contentSize = CGSize(width: x + 6, height: h)
    }
    @objc private func hit(_ b: UIButton) { tap?(b.tag) }
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let b = scroll.subviews.first(where: { $0 is UIButton && $0.frame.contains(g.location(in: scroll)) }) else { return }
        hold?(b.tag)
    }
}

/// 候補の一覧（⌄ で開く）。キーのところまで使って、行に並べる。長押しで、減らす・出さない
final class PickList: UIView {
    var look = Look(dark: true, photo: false) { didSet { draw() } }
    var tap: ((Int) -> Void)?, hold: ((Int) -> Void)?, allow: ((String) -> Void)?
    private let scroll = UIScrollView()
    private var items: [String] = [], on = -1, never: [String] = [], showNever = false, width: CGFloat = 0
    /// 右端の ⌃ のぶん
    static let edge: CGFloat = 50, row: CGFloat = 46
    override init(frame: CGRect) {
        super.init(frame: frame); clipsToBounds = true; scroll.alwaysBounceVertical = true; scroll.showsVerticalScrollIndicator = false; addSubview(scroll); accessibilityIdentifier = "list"
        let l = UILongPressGestureRecognizer(target: self, action: #selector(held)); l.minimumPressDuration = 0.42; scroll.addGestureRecognizer(l)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { scroll.frame = bounds; if width != bounds.width { width = bounds.width; draw() } }
    func set(_ t: [String], on: Int, never: [String]) {
        guard t != items || on != self.on || never != self.never else { return }
        if t != items { scroll.contentOffset = .zero; showNever = false }; items = t; self.on = on; self.never = never; draw()
    }
    func top() { scroll.contentOffset = .zero; showNever = false }
    private func button(_ s: String, _ f: CGRect, _ c: UIColor) -> UIButton {
        let b = UIButton(type: .custom); b.setTitle(s.replacingOccurrences(of: "\n", with: " "), for: .normal); b.titleLabel?.font = look.font(19); b.titleLabel?.lineBreakMode = .byTruncatingTail; b.setTitleColor(c, for: .normal); b.setTitleColor(look.dim, for: .highlighted); b.frame = f; scroll.addSubview(b); return b
    }
    private func draw() {
        scroll.subviews.forEach { $0.removeFromSuperview() }; guard !isHidden, bounds.width > 80 else { return }
        // 6つに割った目に合わせる。長い言葉は、いくつぶんか使う
        let n = bounds.width > 560 ? 12 : bounds.width < 300 ? 4 : 6, unit = (bounds.width - Self.edge - 4) / CGFloat(n), h = Self.row
        var x = 0, y: CGFloat = 0
        func line() { let l = UIView(frame: CGRect(x: 4, y: y - 0.25, width: CGFloat(n) * unit, height: 0.5)); l.backgroundColor = look.ink.withAlphaComponent(0.16); scroll.addSubview(l) }
        for (i, s) in items.enumerated() {
            let w = (s as NSString).size(withAttributes: [.font: look.font(19)]).width + 14, k = min(max(Int((w / unit).rounded(.up)), 1), n)
            if x + k > n { x = 0; y += h; line() }
            let b = button(s, CGRect(x: 4 + CGFloat(x) * unit, y: y, width: CGFloat(k) * unit, height: h), i == on ? look.cap : look.ink); b.tag = i; b.accessibilityLabel = "一覧 " + s
            b.addTarget(self, action: #selector(hit), for: .touchUpInside)
            if i == on { let g = UIView(frame: b.frame.insetBy(dx: 2, dy: 5)); g.backgroundColor = look.key; g.layer.cornerRadius = 10; g.layer.cornerCurve = .continuous; scroll.insertSubview(g, belowSubview: b) }
            x += k
        }
        y += h
        if !never.isEmpty {
            line(); let w = CGFloat(n) * unit
            let b = button(showNever ? "押すと、また出るようになります" : "出さない言葉 \(never.count)", CGRect(x: 14, y: y, width: w - 14, height: h), look.dim); b.titleLabel?.font = look.font(14); b.contentHorizontalAlignment = .leading; b.tag = -1; b.accessibilityLabel = "出さない言葉"
            b.addAction(UIAction { [weak self] _ in self?.showNever.toggle(); self?.draw() }, for: .touchUpInside); y += h
            if showNever {
                for s in never.reversed() { line(); let b = button(s, CGRect(x: 14, y: y, width: w - 14, height: h), look.ink); b.contentHorizontalAlignment = .leading; b.tag = -1; b.accessibilityLabel = "また出す " + s; b.addAction(UIAction { [weak self] _ in self?.allow?(s) }, for: .touchUpInside); y += h }
            }
        }
        scroll.contentSize = CGSize(width: bounds.width, height: y + 8)
    }
    @objc private func hit(_ b: UIButton) { tap?(b.tag) }
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let b = scroll.subviews.first(where: { $0 is UIButton && $0.tag >= 0 && $0.frame.contains(g.location(in: scroll)) }) else { return }
        hold?(b.tag)
    }
}

/// 候補を長押ししたときの、選ぶもの
final class HoldMenu: UIView {
    private let plate = UIView()
    private var rows: [UIButton] = [], title = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame); isHidden = true; plate.layer.cornerRadius = 18; plate.layer.cornerCurve = .continuous; plate.clipsToBounds = true; addSubview(plate); title.textAlignment = .center; title.lineBreakMode = .byTruncatingTail
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(away)))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func away() { hide() }
    func hide() { isHidden = true; rows = []; plate.subviews.forEach { $0.removeFromSuperview() } }
    func show(_ word: String, _ look: Look, dark: Bool, _ list: [(String, String, () -> Void)]) {
        hide(); isHidden = false; backgroundColor = UIColor.black.withAlphaComponent(dark ? 0.5 : 0.28)
        plate.backgroundColor = dark ? UIColor(white: 0.17, alpha: 1) : UIColor(white: 1, alpha: 1); let ink: UIColor = dark ? .white : .black
        title.text = word.replacingOccurrences(of: "\n", with: " "); title.font = look.font(18, .semibold); title.textColor = ink; plate.addSubview(title)
        for (t, icon, run) in list {
            var c = UIButton.Configuration.plain(); c.title = t; c.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)); c.imagePadding = 12; c.baseForegroundColor = ink; c.contentInsets = .init(top: 0, leading: 18, bottom: 0, trailing: 18)
            let b = UIButton(configuration: c); b.contentHorizontalAlignment = .leading; b.accessibilityLabel = t; b.addAction(UIAction { [weak self] _ in self?.hide(); run() }, for: .touchUpInside); plate.addSubview(b); rows.append(b)
        }
        setNeedsLayout(); layoutIfNeeded()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        plate.alpha = 0; plate.transform = CGAffineTransform(scaleX: 0.94, y: 0.94); UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { self.plate.alpha = 1; self.plate.transform = .identity }
    }
    override func layoutSubviews() {
        let head: CGFloat = 42, h = min(50, (bounds.height - head - 20) / CGFloat(max(rows.count, 1))), w = min(bounds.width - 32, 300), all = head + h * CGFloat(rows.count) + 4
        plate.bounds = CGRect(x: 0, y: 0, width: w, height: all); plate.center = CGPoint(x: bounds.midX, y: bounds.midY); title.frame = CGRect(x: 14, y: 4, width: w - 28, height: head - 4)
        for (i, b) in rows.enumerated() { b.frame = CGRect(x: 0, y: head + h * CGFloat(i), width: w, height: h) }
    }
}

/// 絵文字・定型文・予定
final class PanelView: UIView {
    var look = Look(dark: true, photo: false) { didSet { draw() } }
    var phrases: [String] = [], plans: [String] = []
    var put: ((String) -> Void)?, close: (() -> Void)?, del: (() -> Void)?
    private var tab = 0
    private let scroll = UIScrollView(), bar = UIStackView()
    private static let emoji = "😀😄😁😆😅😂🤣🥹😊😇🙂🙃😉😌😍🥰😘😋😛😝😜🤪🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤯😳🥵🥶😱😨😰😥😓🤗🤔🫣🤭🫡🤫😶😐😑😬🙄😯😮😲🥱😴🤤😪😵🤐🤢🤧😷🤒👻💀🙈🙏👍👎👏🙌🤝✌️🤞🫶👌🤙💪👋✋☝️👀❤️🩷🧡💛💚🩵💙💜🖤🤍💔💕✨⭐️🌟💫🔥🎆🎉🎊🎁🎂🌸🌷🌻🍀🍁❄️☀️🌤☁️☔️⚡️🌈🌙🌊🐶🐱🐰🐻🐼🐧🐟🍎🍓🍑🍙🍣🍜🍛🍕🍔🍟🍰🍫🍦☕️🍵🍺🏠🏫🏥🚉🚃🚌🚗✈️🚲🏃🚶📱💻📷🎧🎵🎤🎮📚📖✏️📝📅⏰⌛️🔔📍✅❌⭕️❗️❓💯💤💦💬👑💍👕👓🎒⚽️⚾️🏀🎾🏊".map(String.init)
    override init(frame: CGRect) {
        super.init(frame: frame); addSubview(scroll); addSubview(bar); bar.distribution = .fillEqually; bar.spacing = 6
        for (i, t) in ["もどる", "絵文字", "定型文", "予定", "⌫"].enumerated() { let b = UIButton(type: .system); b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium); b.tag = i; b.layer.cornerRadius = 9; b.layer.cornerCurve = .continuous; b.addTarget(self, action: #selector(press), for: .touchUpInside); bar.addArrangedSubview(b) }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func press(_ b: UIButton) { switch b.tag { case 0: close?(); case 4: del?(); default: tab = b.tag - 1; draw() } }
    override func layoutSubviews() { bar.frame = CGRect(x: 6, y: bounds.height - 42, width: bounds.width - 12, height: 38); scroll.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 46); draw() }
    func draw() {
        guard bounds.width > 0, !isHidden else { return }
        for case let b as UIButton in bar.arrangedSubviews { b.setTitleColor(look.sideInk, for: .normal); b.titleLabel?.font = look.font(15, .medium); b.backgroundColor = b.tag == tab + 1 ? look.down : look.side }
        scroll.subviews.forEach { $0.removeFromSuperview() }; scroll.contentOffset = .zero
        func add(_ s: String, _ f: CGRect, _ size: CGFloat, _ left: Bool) {
            let b = UIButton(type: .custom); b.setTitle(s, for: .normal); b.setTitleColor(look.ink, for: .normal); b.titleLabel?.font = .systemFont(ofSize: size); b.frame = f
            if left { b.contentHorizontalAlignment = .leading; b.configuration = nil; b.titleLabel?.lineBreakMode = .byTruncatingTail; b.backgroundColor = look.key; b.layer.cornerRadius = 10; b.layer.cornerCurve = .continuous; var c = UIButton.Configuration.plain(); c.title = s; c.baseForegroundColor = look.cap; c.contentInsets = .init(top: 0, leading: 14, bottom: 0, trailing: 14); c.titleLineBreakMode = .byTruncatingTail; b.configuration = c }
            b.addAction(UIAction { [weak self] _ in self?.put?(s) }, for: .touchUpInside); scroll.addSubview(b)
        }
        if tab == 0 {
            let n = 9, w = (bounds.width - 8) / CGFloat(n)
            for (i, e) in Self.emoji.enumerated() { add(e, CGRect(x: 4 + w * CGFloat(i % n), y: 2 + 42 * CGFloat(i / n), width: w, height: 42), 28, false) }
            scroll.contentSize = CGSize(width: bounds.width, height: 42 * CGFloat((Self.emoji.count + n - 1) / n) + 8)
        } else {
            let a = tab == 1 ? phrases : plans
            for (i, s) in a.enumerated() { add(s, CGRect(x: 8, y: 4 + 46 * CGFloat(i), width: bounds.width - 16, height: 40), 16, true) }
            scroll.contentSize = CGSize(width: bounds.width, height: 46 * CGFloat(a.count) + 8)
            if a.isEmpty { let l = UILabel(frame: CGRect(x: 20, y: 30, width: bounds.width - 40, height: 60)); l.numberOfLines = 0; l.textAlignment = .center; l.font = .systemFont(ofSize: 14); l.textColor = look.dim; l.text = tab == 1 ? "ひび手帳の「キーボード」で、よく使う文を登録できます" : "これからの予定が、ここに並びます"; scroll.addSubview(l) }
        }
    }
}
