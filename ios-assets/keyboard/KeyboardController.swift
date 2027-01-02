import ImageIO
import UIKit
import HibiKeysCore

final class ClickView: UIInputView, UIInputViewAudioFeedback { var enableInputClicksWhenVisible: Bool { true } }
/// 中身をのせる面。高さは、これの制約で決める
final class Box: UIView { var laid: (() -> Void)?; override func layoutSubviews() { super.layoutSubviews(); laid?() } }

@objc(KeyboardController)
final class KeyboardController: UIInputViewController {
    private var config = KeysConfig()
    /// 変換の部分（辞書が重い）は、アプリを移るたびに作り直さず、1つを使い回す。写真も、いま出ているキーボードだけが持つ。
    /// メモリを使いすぎると、iPhone がこのキーボードを止めて、標準のキーボードに戻してしまうため
    private static var made: (c: Composer, learn: Bool)?
    private static weak var last: KeyboardController?
    private var maker: Composer? { Self.made?.c }
    private var composer: Composer { if let c = maker { return c }; let c = makeComposer(); Self.made = (c, config.learn != false); return c }
    private let pad = KeyPad(), wipeBar = WipeBar(), segBar = SegBar(), pickBar = PickBar(), panel = PanelView(), list = PickList(), menu = HoldMenu(), more = UIButton(type: .system), photo = UIImageView(), shade = UIView(), ground = CAGradientLayer(), ok = UIButton(type: .system)
    private var tall: NSLayoutConstraint!
    /// いま本文に入っている（とこちらが思っている）字
    private var shown = ""
    /// そのうち、カーソルより後ろにあるもの（途中の語を選んだとき）
    private var rest = ""
    /// 続けて押したときに変える字
    private var cyc: (keys: [String], list: [String], n: Int, at: TimeInterval)?
    private var edited = Date.distantPast
    private var sel: Int?
    private var offered: [Pick] = [], guessCount = 0
    private let barH: CGFloat = 46, pickH: CGFloat = 38
    private var hap: UIImpactFeedbackGenerator?

    private let box = Box()
    /// キーボードの中身。つまむと、この面だけが小さくなって、右か左に寄る
    /// 地（写真・色）だけの面。上の端を少しずつ透かして、iPhone がキーボードの上に足す帯（LINE など）との境目をなじませる
    private let back = UIView(), fade = CAGradientLayer()
    private let card = UIView(), move = UIButton(type: .system), grow = UIButton(type: .system)
    private var scale = CGFloat(1), right = true, pinchFrom: CGFloat?
    /// 横の欄（数字など）をしまって、フリックだけを大きく出しているか。候補の段の端のボタンか、2本指で広げて切り替える
    private var alone = UserDefaults.standard.bool(forKey: "alone"), used = false
    private let swap = UIButton(type: .system)
    /// 英語を、ふつうの並びとフリックで切り替える（候補の段の左端。日本語の「横の欄」と同じ場所）
    private let form = UIButton(type: .system)
    private var canSwap: Bool { pad.home == .kana && (pad.page == .kana || pad.page == .digits || pad.page == .abc && pad.abcFlick) && Shape(config).w < 0.99 }
    /// 候補の一覧を出しているか
    private var listing = false
    private static let least: CGFloat = 0.62, most: CGFloat = 0.88
    override func loadView() { let v = ClickView(frame: CGRect(x: 0, y: 0, width: 390, height: 312), inputViewStyle: .default); v.allowsSelfSizing = false; view = v }
    override func viewDidLoad() {
        super.viewDidLoad()
        photo.contentMode = .scaleAspectFill; photo.clipsToBounds = true; photo.layer.cornerRadius = 24; photo.layer.cornerCurve = .continuous
        ground.cornerRadius = 24; ground.cornerCurve = .continuous; ground.isHidden = true; back.isUserInteractionEnabled = false; back.layer.cornerCurve = .continuous; back.layer.addSublayer(ground); back.addSubview(photo); back.addSubview(shade); card.addSubview(back); box.addSubview(card)
        fade.colors = [0, 0.16, 0.5, 0.84, 1].map { UIColor(white: 0, alpha: $0).cgColor }
        for v in [segBar, pickBar, pad, panel, list, more, ok, wipeBar] as [UIView] { card.addSubview(v) }; wipeBar.isHidden = true
        let own = UserDefaults.standard; if let s = own.object(forKey: "scale") as? Double, s < 1 { scale = min(max(CGFloat(s), Self.least), Self.most) }; right = own.object(forKey: "right") as? Bool ?? true
        for (b, n, l) in [(move, "", "反対側に寄せる"), (grow, "arrow.up.left.and.arrow.down.right", "もとの大きさにもどす")] { b.accessibilityLabel = l; b.isHidden = true; if !n.isEmpty { b.setImage(Self.sign(n), for: .normal) }; box.addSubview(b) }
        move.addAction(UIAction { [weak self] _ in guard let self else { return }; self.right.toggle(); self.resize(self.scale) }, for: .touchUpInside)
        grow.addAction(UIAction { [weak self] _ in self?.resize(1) }, for: .touchUpInside)
        pad.accessibilityIdentifier = "pad"; swap.isHidden = true; card.insertSubview(swap, belowSubview: pad); form.isHidden = true; card.insertSubview(form, belowSubview: pad); card.addSubview(menu); list.isHidden = true; more.isHidden = true
        more.addAction(UIAction { [weak self] _ in guard let self else { return }; self.open(list: !self.listing) }, for: .touchUpInside)
        swap.addAction(UIAction { [weak self] _ in guard let self else { return }; self.show(alone: !self.alone) }, for: .touchUpInside)
        form.addAction(UIAction { [weak self] _ in // 選んだ形は覚えておき、次に ABC を押したときも同じ形で出す
            guard let self else { return }; UserDefaults.standard.set(!self.pad.abcFlick, forKey: "abcFlick"); self.pad.pressed?()
            UIView.transition(with: self.pad, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.pad.abcFlick.toggle(); self.pad.layoutIfNeeded() }; self.arrange() }, for: .touchUpInside)
        pad.pinch = { [weak self] r, end in
            guard let self else { return }
            let from = self.pinchFrom ?? self.scale; self.pinchFrom = end ? nil : from
            // ふつうの大きさから：広げると横の欄をしまい、しまっているときにつまむと、まず欄を出す（そこから先は、次につまんだとき小さく）
            if from == 1, self.canSwap, !self.used, self.alone ? r < 0.85 : r > 1.15 { self.used = true; self.show(alone: !self.alone) }
            if self.used || (from == 1 && self.canSwap && self.alone) { if end { self.used = false; self.arrange() }; return }
            let s = min(max(from * r, Self.least), 1)
            // 指の動きのあいだは幅だけ。高さは、離してから1回で変える（下のアプリが何度も並べ直さないように）
            if end { self.resize(s > (Self.most + 1) / 2 ? 1 : min(s, Self.most)) } else { self.scale = s; self.arrange() }
        }
        box.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(box)
        NSLayoutConstraint.activate([box.topAnchor.constraint(equalTo: view.topAnchor), box.leadingAnchor.constraint(equalTo: view.leadingAnchor), box.trailingAnchor.constraint(equalTo: view.trailingAnchor), box.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        box.laid = { [weak self] in self?.arrange() }
        shade.isUserInteractionEnabled = false; shade.layer.cornerRadius = 24; shade.layer.cornerCurve = .continuous; panel.isHidden = true
        ok.setImage(UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal); ok.layer.cornerCurve = .continuous; ok.accessibilityLabel = "決める"
        ok.addAction(UIAction { [weak self] _ in guard let self else { return }; self.guardText(); self.seek(self.composer.segs.count - 1); self.settle(); self.redraw() }, for: .touchUpInside)
        tall = view.heightAnchor.constraint(equalToConstant: 310); tall.priority = .init(999); tall.isActive = true
        pad.pressed = { [weak self] in guard let self else { return }; if self.config.buzz != false { UIDevice.current.playInputClick(); self.hap?.impactOccurred() } }
        pad.fire = { [weak self] in self?.key($0, $1, $2) }
        pad.likely = { [weak self] in self?.likely($0) }
        pad.slide = { [weak self] n in guard let self else { return }; self.settle(); self.textDocumentProxy.adjustTextPosition(byCharacterOffset: n); self.redraw(); if self.hap != nil { self.tick.selectionChanged() } }
        pad.ruleStart = { [weak self] in
            guard let self else { return ([], []) }; self.settle(); self.redraw(); self.tick.prepare()
            return (Array(self.textDocumentProxy.documentContextBeforeInput ?? ""), Array(self.textDocumentProxy.documentContextAfterInput ?? ""))
        }
        pad.climb = { [weak self] n in self?.climb(n) }
        pad.wipeStart = { [weak self] erased, repeating in self?.wipeOn(erased && !repeating) }
        pad.wipeTo = { [weak self] n in guard let self, let w = self.wipe else { return }; self.wipeBar.set(w.text, n, self.pad.look); self.walk(n); if self.hap != nil { self.tick.selectionChanged() } }
        pad.wipeEnd = { [weak self] n in self?.wipeOff(n) }
        pad.track = { [weak self] on in guard let self else { return }; if on { self.settle(); self.redraw(); self.hap?.impactOccurred() }; UIView.animate(withDuration: 0.18) { self.segBar.alpha = on ? 0.25 : 1; self.pickBar.alpha = on ? 0.25 : 1 } }
        segBar.tap = { [weak self] i in guard let self else { return }; self.guardText()
            // 選んだ語の終わりにカーソルを移す。もう一度押すと、いちばん後ろに戻る
            let n = self.composer.segs.count; guard i < n else { self.redraw(); return }
            if self.sel == i { self.sel = nil; self.seek(n - 1) } else { self.sel = i; self.seek(i) }
            self.redraw() }
        segBar.move = { [weak self] i, n, _ in guard let self, self.intact() else { return }; if i + 1 > self.composer.at { self.seek(i + 1) }; self.composer.move(i, to: n); self.sel = nil; self.apply() }
        segBar.cut = { [weak self] i, n in guard let self, self.intact() else { return }; if i > self.composer.at { self.seek(i) }; self.composer.cut(i, at: n); self.sel = nil; self.apply() }
        pickBar.tap = { [weak self] in self?.choose($0) }; pickBar.hold = { [weak self] in self?.hold($0) }
        list.tap = { [weak self] in self?.choose($0) }; list.hold = { [weak self] in self?.hold($0) }
        list.allow = { [weak self] s in guard let self else { return }; self.guardText(); self.composer.allow(s); self.keepHabit(); self.apply() }
        panel.close = { [weak self] in self?.panel.isHidden = true; self?.pad.isHidden = false }
        panel.del = { [weak self] in self?.key(.del, "", 0) }
        panel.put = { [weak self] s in guard let self else { return }; self.guardText(); self.composer.typePlain(s); self.apply() }
        load()
    }
    private func makeComposer() -> Composer {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?.appendingPathComponent("keys-memory", isDirectory: true)
        let c = Composer(memory: config.learn == false ? nil : lib); c.kanji.setWords(config.words ?? []); c.plans = config.plans ?? []
        c.ahead = { [weak self] in guard let self, self.shown.isEmpty else { return "" }; return self.textDocumentProxy.documentContextBeforeInput ?? "" } // 前の文に合わせて変換する
        c.mixer.taught = Set(UserDefaults.standard.stringArray(forKey: "taught") ?? [])
        if let d = UserDefaults.standard.data(forKey: "habit"), let h = try? JSONDecoder().decode(Habit.self, from: d) { c.habit = h; c.habitChanged = false }
        return c
    }
    private func keepHabit() {
        guard let c = maker, c.habitChanged else { return }; c.habitChanged = false
        if let d = try? JSONEncoder().encode(c.habit) { UserDefaults.standard.set(d, forKey: "habit") }
    }
    private func open(list on: Bool) {
        guard on != listing else { return }; listing = on; if on { list.top() }
        list.isHidden = !on; pad.isHidden = on || !panel.isHidden; redraw(); arrange()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        (on ? list : pad).alpha = 0; UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction]) { self.list.alpha = 1; self.pad.alpha = 1 }
    }
    /// 候補の長押し：増やす・減らす・出さない・忘れる
    private func hold(_ n: Int) {
        guard maker?.isEmpty == false, n < offered.count else { return }
        let p = offered[n], c = composer, low = c.habit.isLess(p.text), i = sel ?? c.at, plain = c.segs.indices.contains(i) && c.segs[i].kana == p.text
        func go(_ w: Composer.Wish) -> () -> Void { { [weak self] in guard let self else { return }; self.guardText(); self.composer.wish(w, p, at: n < self.guessCount ? nil : i); if w == .up { self.sel = nil; self.open(list: false) }; self.keepHabit(); self.apply() } }
        var a: [(String, String, () -> Void)] = []
        if let up = c.lifted(p, at: i) { a.append((up ? "増やすのをやめる" : "表示を増やす", up ? "arrow.uturn.backward" : "arrow.up", go(up ? .down : .up))) }
        a.append((low ? "減らすのをやめる" : "表示を減らす", low ? "arrow.uturn.backward" : "arrow.down", go(low ? .more : .less)))
        if !plain { a.append(("出さない", "eye.slash", go(.never))) } // よみのままの字は、なくなると困るので出さない
        if config.learn != false { a.append(("覚えたことを忘れる", "arrow.counterclockwise", go(.forget))) }
        hap?.impactOccurred(); menu.show(p.text, pad.look, dark: overlay, a)
    }
    private var overlay: Bool { config.look == "dark" ? true : config.look == "light" ? false : textDocumentProxy.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark }

    // ---- 設定（ひび手帳が App Group に書いたもの。読めないときは前に読めたもの）
    private func load() {
        let own = UserDefaults.standard
        fetch(own)
        let was = config
        if let d = own.data(forKey: "config"), let c = try? JSONDecoder().decode(KeysConfig.self, from: d) { config = c }
        if let t = config.forget, t != own.string(forKey: "forgot") { own.set(t, forKey: "forgot"); own.removeObject(forKey: "taught"); composer.forgetAll(); keepHabit() }
        if let m = Self.made, was != config { let c = m.c; if m.learn != (config.learn != false) { settle(); Self.made = nil } else { c.kanji.setWords(config.words ?? []); c.plans = config.plans ?? [] } }
        if config.touch == false { pad.finger = nil } else if pad.finger == nil { pad.finger = own.data(forKey: "finger").flatMap { try? JSONDecoder().decode(Finger.self, from: $0) } ?? Finger() }
        if let t = config.reset, t != own.string(forKey: "unfinger") { own.set(t, forKey: "unfinger"); own.removeObject(forKey: "finger"); if pad.finger != nil { pad.finger = Finger() } }
        photo.image = config.photo == true ? picture() : nil
        pad.home = config.layout == "qwerty" ? .roman : .kana; pad.abcFlick = own.bool(forKey: "abcFlick"); fit()
        panel.phrases = config.phrases ?? []
        hap = config.buzz != false && hasFullAccess ? UIImpactFeedbackGenerator(style: .light) : nil
        paint()
    }
    /// 受け取った写真の控え（キーボード自身の場所）
    private static let kept = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent(HibiGroup.keysPhoto)
    /// ひび手帳が置いた設定を受け取る：App Group から。だめなら（フルアクセスのとき）仲間だけの置き場から
    private func fetch(_ own: UserDefaults) {
        struct Mark: Decodable { var stamp: String?, photo: Bool?, at: Double? }
        func mark(_ d: Data?) -> Mark? { d.flatMap { try? JSONDecoder().decode(Mark.self, from: $0) } }
        var data = HibiGroup.newest(HibiGroup.keysName).flatMap { try? Data(contentsOf: $0) }, picture: Data?
        if hasFullAccess, let b = UIPasteboard(name: .init(HibiGroup.keysBoard), create: false), let other = b.data(forPasteboardType: HibiGroup.keysType), let m = mark(other), m.at ?? 0 > mark(data)?.at ?? 0 {
            data = other; if m.photo == true { picture = b.data(forPasteboardType: HibiGroup.keysPhotoType) }
        }
        guard let data, let new = mark(data) else { return }
        let old = own.data(forKey: "config"), has = FileManager.default.fileExists(atPath: Self.kept.path)
        if new.photo == true {
            if data != old || !has { if let p = picture ?? HibiGroup.newest(HibiGroup.keysPhoto).flatMap({ try? Data(contentsOf: $0) }) { try? p.write(to: Self.kept, options: .atomic) } }
        } else if has { try? FileManager.default.removeItem(at: Self.kept) }
        if data != old { own.set(data, forKey: "config") }
        guard hasFullAccess, let stamp = new.stamp, own.string(forKey: "told") != stamp || data != old else { return }
        // 受け取ったことを、ひび手帳に知らせる（設定の印だけ。打った内容は書かない）
        own.set(stamp, forKey: "told")
        guard let note = try? JSONSerialization.data(withJSONObject: ["stamp": stamp, "photo": FileManager.default.fileExists(atPath: Self.kept.path), "at": Date().timeIntervalSince1970]) else { return }
        if !HibiGroup.write(note, HibiGroup.keysSeen) { UIPasteboard(name: .init(HibiGroup.keysBoard + ".seen"), create: true)?.items = [[HibiGroup.keysSeenType: note]] }
    }
    /// 写真は、画面の幅に合わせた大きさで開く
    private func picture() -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(Self.kept as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let c = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1100] as CFDictionary) else { return nil }
        return UIImage(cgImage: c)
    }
    private func paint() {
        let dark: Bool = config.look == "dark" ? true : config.look == "light" ? false : textDocumentProxy.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        let l = Look(dark: dark, photo: photo.image != nil, skin: config.skin)
        view.overrideUserInterfaceStyle = config.skin != nil ? .unspecified : config.look == "dark" ? .dark : config.look == "light" ? .light : .unspecified
        // きせかえの地：1色か、ang の向き（0 が上から下、時計まわり）のグラデーション
        let g = l.ground; CATransaction.begin(); CATransaction.setDisableActions(true); ground.isHidden = g.isEmpty
        if let a = g.first { ground.colors = (g.count > 1 ? g : [a, a]).map(\.cgColor); let t = (config.skin?.ang ?? 0) * .pi / 180, x = -sin(t) / 2, y = cos(t) / 2; ground.startPoint = CGPoint(x: 0.5 - x, y: 0.5 - y); ground.endPoint = CGPoint(x: 0.5 + x, y: 0.5 + y) }
        CATransaction.commit()
        pad.look = l; segBar.look = l; pickBar.look = l; panel.look = l; list.look = l; more.tintColor = l.ink; list.backgroundColor = photo.image == nil ? .clear : ((config.skin?.dark ?? dark) ? UIColor.black : .white).withAlphaComponent(0.62)
        photo.isHidden = photo.image == nil; shade.isHidden = photo.isHidden; shade.backgroundColor = ((config.skin?.dark ?? dark) ? UIColor.black : .white).withAlphaComponent(config.dim ?? 0.35)
        move.tintColor = .secondaryLabel; grow.tintColor = .secondaryLabel; swap.tintColor = l.dim; form.tintColor = l.dim; ok.tintColor = l.cap; ok.backgroundColor = l.key
        // 小さくしたときの余白は、うしろが透けるように、色はキーのある面だけに塗る
        view.backgroundColor = .clear; card.layer.cornerCurve = .continuous
        back.backgroundColor = config.skin == nil && config.look == "dark" && l.photo == false ? UIColor(white: 0.04, alpha: 1) : .clear
    }
    override func traitCollectionDidChange(_ p: UITraitCollection?) { super.traitCollectionDidChange(p); paint() }

    override func viewWillAppear(_ a: Bool) {
        super.viewWillAppear(a); tall.isActive = true; if Self.last !== self { Self.last?.settle(); Self.last?.photo.image = nil; settle() } /* 前のアプリが途中で終わっていても、打ちかけの語を持ちこさない */; Self.last = self; load(); pad.showGlobe = needsInputModeSwitchKey; start(); redraw()
        DispatchQueue.main.async { [weak self] in _ = self?.composer }
    }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false; $0.delaysTouchesEnded = false } } // 画面の端のキーが遅れないように
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); pad.release(); if let f = pad.finger, !f.isEmpty, let d = try? JSONEncoder().encode(f) { UserDefaults.standard.set(d, forKey: "finger") }; menu.hide(); open(list: false); if Self.last === self || Self.last == nil { settle() } }
    override func viewDidDisappear(_ a: Bool) { super.viewDidDisappear(a); photo.image = nil }
    private func start() {
        switch textDocumentProxy.keyboardType ?? .default {
        case .URL, .emailAddress, .asciiCapable: pad.page = .abc
        case .numberPad, .decimalPad, .phonePad, .numbersAndPunctuation, .asciiCapableNumberPad: pad.page = pad.home == .kana ? .digits : .sym
        default: pad.page = pad.home
        }
        box.setNeedsLayout(); lift()
    }
    private static func sign(_ n: String) -> UIImage? { UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)) }
    /// 次に来そうな字。キーの境目を押したときだけ聞かれる
    private var guessed: (word: String, before: String?, m: [Character: Double])?
    private func likely(_ k: [String]) -> [Double]? {
        guard let c = maker else { return nil }; let x = c.context
        switch pad.page {
        case .kana: return (x.kana ?? (c.isEmpty && x.word.isEmpty && before().isEmpty ? "^" : nil)).flatMap { Likely.kana($0, k) }
        case .roman: return k.first?.first.flatMap { Likely.roma(c.lastRaw ?? "^", $0) }.map { [$0] }
        case .abc:
            guard !plainField else { return nil }
            if guessed?.word != x.word || guessed?.before != x.before { guessed = (x.word, x.before, c.english.letters(x.word, x.before)) }
            guard let m = guessed?.m, !m.isEmpty, k.first?.isEmpty == false else { return nil }; return k.map { t in t.lowercased().first.map { log(max(m[$0] ?? 0, 1e-4)) } ?? -30 }
        default: return nil
        }
    }
    /// アドレスなど、打ったままにする欄
    private var plainField: Bool { let t = textDocumentProxy; return t.autocorrectionType == .no || [.URL, .emailAddress].contains(t.keyboardType ?? .default) }
    /// 英語の文のはじめは、大文字に（自動で上げたものだけ、自動で下げる）
    private var lifted = false
    private func lift() {
        guard pad.page == .abc, pad.shift != 2 else { return }
        var on = false
        if !plainField, config.eng != false, textDocumentProxy.autocapitalizationType ?? .sentences != UITextAutocapitalizationType.none {
            let b = before(); on = b.isEmpty && (textDocumentProxy.selectedText ?? "").isEmpty || b.hasSuffix("\n") || [". ", "! ", "? "].contains { b.hasSuffix($0) }
        }
        if on, pad.shift == 0 { pad.shift = 1; lifted = true } else if !on, lifted, pad.shift == 1 { pad.shift = 0; lifted = false }
    }
    private func fit() { let s = Shape(config); pad.shape = alone ? s.alone : s; box.setNeedsLayout() }
    private func show(alone on: Bool) {
        alone = on; UserDefaults.standard.set(on, forKey: "alone")
        UIView.transition(with: pad, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.fit(); self.pad.layoutIfNeeded() }
        arrange()
    }
    /// 大きさと寄せる側を決めて、覚えておく
    private func resize(_ s: CGFloat) {
        scale = s; UserDefaults.standard.set(Double(s), forKey: "scale"); UserDefaults.standard.set(right, forKey: "right")
        if UIAccessibility.isReduceMotionEnabled { arrange(); return }
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { self.arrange(); self.pad.layoutIfNeeded(); self.view.superview?.layoutIfNeeded() }
    }
    private func arrange() {
        let all = box.bounds, top: CGFloat = 4, wide = all.width > 560, w = (all.width * scale).rounded()
        pad.place = scale < 1 ? (right ? "r" : "l") + "\(Int(scale * 10))" : "f"
        card.frame = CGRect(x: right ? all.width - w : 0, y: 0, width: w, height: all.height)
        let b = card.bounds, gap = all.width - w, mid = right ? gap / 2 : w + gap / 2, live = pinchFrom != nil
        for (v, y) in [(grow, all.height / 2 - 30), (move, all.height / 2 + 30)] { v.isHidden = gap < 44 || live; v.bounds.size = CGSize(width: 44, height: 44); v.center = CGPoint(x: mid, y: y) }
        move.setImage(Self.sign(right ? "chevron.left" : "chevron.right"), for: .normal)
        if !live { let small = 1 - (1 - scale) * 0.5; tall.constant = top + barH + pickH + (wide ? 168 : pad.home == .kana ? 216 : 226) * CGFloat(min(max(config.keyH ?? 1, 0.75), 1.4)) * small + 4 }
        photo.frame = b; shade.frame = b; CATransaction.begin(); CATransaction.setDisableActions(true); ground.frame = b; CATransaction.commit(); back.frame = b; melt()
        segBar.frame = CGRect(x: 0, y: top, width: b.width - 54, height: barH); ok.frame = CGRect(x: b.width - 48, y: top + 6, width: 42, height: 34); ok.layer.cornerRadius = 17
        // 右端：打っているあいだは ⌄（候補の一覧）。横の欄のボタンが右のときは、同じ場所を打っていないあいだに使う
        let left = config.left == true, full = !more.isHidden, on = canSwap && !listing && (left || !full), eng = pad.page == .abc && !listing, e: CGFloat = eng ? 44 : 0, l: CGFloat = e + (on && left ? 44 : 0), r0: CGFloat = full || (on && !left) ? 44 : 0
        pickBar.isHidden = listing; pickBar.frame = CGRect(x: l, y: top + barH, width: b.width - l - r0, height: pickH)
        more.frame = CGRect(x: b.width - 46, y: top + barH - 3, width: 44, height: 44); more.setImage(Self.sign(listing ? "chevron.up" : "chevron.down"), for: .normal); more.accessibilityLabel = listing ? "候補をたたむ" : "候補をぜんぶ見る"
        list.frame = CGRect(x: 0, y: top + barH - 4, width: b.width, height: max(b.height - top - barH + 4, 0)); menu.frame = b
        swap.isHidden = !on; swap.frame = CGRect(x: left ? e : b.width - 44, y: top + barH - 3, width: 44, height: 44)
        if on { swap.setImage(Self.sign(left ? "sidebar.left" : "sidebar.right"), for: .normal); swap.accessibilityLabel = alone ? "横の欄を出す" : "横の欄をしまう" }
        form.isHidden = !eng; form.frame = CGRect(x: 0, y: top + barH - 3, width: 44, height: 44)
        if eng { form.setImage(Self.sign(pad.abcFlick ? "keyboard" : "square.grid.3x3"), for: .normal); form.accessibilityLabel = pad.abcFlick ? "英語をキーボードの並びに" : "英語をフリックに" }
        let r = CGRect(x: 3, y: top + barH + pickH, width: b.width - 6, height: max(b.height - top - barH - pickH - 4, 0)); pad.frame = r; panel.frame = r
    }

    /// 地の上の端を透かす。打っているあいだは、語の字にかからないように短く。小さくしたときは1枚の板に見せるので、透かさない
    private func melt() {
        let b = back.bounds, small = scale < 1; back.layer.cornerRadius = small ? 24 : 0
        guard !small, b.height > 0 else { back.layer.mask = nil; return }
        let was = back.layer.mask === fade, h = (more.isHidden ? 48 : 12) / b.height
        CATransaction.begin(); CATransaction.setDisableActions(true); fade.frame = b; if !was { back.layer.mask = fade }; CATransaction.commit()
        CATransaction.begin(); if was { CATransaction.setAnimationDuration(0.2) } else { CATransaction.setDisableActions(true) }
        fade.locations = [0, 0.25, 0.5, 0.75, 1].map { NSNumber(value: Double($0 * h)) }; CATransaction.commit()
    }

    // ---- 本文とのやりとり
    /// 本文が、こちらの思っているとおりか（場所を動かした・送信した、を見つける）
    private func intact() -> Bool {
        guard !shown.isEmpty || !rest.isEmpty else { return true }
        let b = textDocumentProxy.documentContextBeforeInput ?? "", a = textDocumentProxy.documentContextAfterInput ?? ""
        return (b.hasSuffix(shown) || (!b.isEmpty && shown.hasSuffix(b))) && (rest.isEmpty || (a.isEmpty ? !shown.isEmpty : a.hasPrefix(rest) || rest.hasPrefix(a)))
    }
    /// カーソルを i 番目の語の終わりへ
    private func seek(_ i: Int) {
        composer.go(i); let r = composer.rest, d = rest.utf16.count - r.utf16.count
        if d != 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: d); edited = Date() }
        shown = composer.head; rest = r
    }
    /// 改行をまたいで、上か下の行の同じあたりへ（折り返しだけの行は、iPhone から場所がわからない）
    private func climb(_ n: Int) {
        let a = textDocumentProxy.documentContextBeforeInput ?? "", b = textDocumentProxy.documentContextAfterInput ?? ""
        let up = a.split(separator: "\n", omittingEmptySubsequences: false), down = b.split(separator: "\n", omittingEmptySubsequences: false), col = up.last?.utf16.count ?? 0
        if n < 0, up.count > 1 { let l = up[up.count - 2].utf16.count; textDocumentProxy.adjustTextPosition(byCharacterOffset: -(col + 1 + max(l - col, 0))) }
        if n > 0, down.count > 1 { textDocumentProxy.adjustTextPosition(byCharacterOffset: down[0].utf16.count + 1 + min(col, down[1].utf16.count)) }
    }
    private func guardText() { if Date().timeIntervalSince(edited) > 0.4, !intact() { settle() } }
    private func settle() { maker?.settle(); keepHabit(); shown = ""; rest = ""; sel = nil; cyc = nil }
    private func apply() {
        let gone = composer.takeDropped(), text = composer.head, want = gone + text
        let a = Array(shown), b = Array(want); var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        for _ in i..<max(a.count, i) { textDocumentProxy.deleteBackward() }
        if i < b.count { textDocumentProxy.insertText(String(b[i...])) }
        shown = text; rest = composer.rest; edited = Date(); redraw(); lift()
    }
    override func textDidChange(_ t: UITextInput?) {
        super.textDidChange(t); guard wipe == nil else { return } // 消す範囲を選んでいるあいだ、バーが動いただけ
        if shown.isEmpty { lift() }
        pad.enterName = Self.enters[textDocumentProxy.returnKeyType ?? .default] ?? "改行"
        pad.enterBlue = pad.enterName != "改行"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in guard let self, self.wipe == nil, !self.shown.isEmpty || !self.rest.isEmpty, Date().timeIntervalSince(self.edited) > 0.4, !self.intact() else { return }; self.settle(); self.redraw() }
    }

    private func redraw() {
        let c = maker, s = c?.segs ?? []
        if let i = sel, i >= s.count { sel = nil }
        segBar.set(s, sel: sel, at: c?.at ?? -1); ok.isHidden = s.isEmpty
        if s.isEmpty { offered = []; showMore(false); guessCount = 0; pickBar.set([]); pad.picks = []; return } // 何も打っていないときは、何も出さない
        let i = sel ?? c?.at ?? -1; guard i >= 0 else { offered = []; showMore(false); guessCount = 0; pickBar.set([]); pad.picks = []; return }
        let g = sel == nil ? Array((c?.guesses ?? []).prefix(6)) : [], o = c?.options(i) ?? []
        guessCount = g.count; offered = g + o; pad.picks = Array(offered.prefix(4).map(\.text))
        let names = offered.map(\.text), on = g.count + (o.firstIndex { $0.text == s[i].text } ?? -99)
        showMore(true); pickBar.set(Array(names.prefix(40)), on: on); if listing { list.set(names, on: on, never: c?.habit.never ?? []) }
    }
    /// ⌄ を出す・しまう
    private func showMore(_ on: Bool) { menu.hide(); if !on { open(list: false) }; if more.isHidden == on { more.isHidden = !on; arrange() } }
    private func choose(_ n: Int) {
        guard intact() || Date().timeIntervalSince(edited) < 0.4 else { settle(); redraw(); return }
        if composer.isEmpty { return }
        guard n < offered.count else { return }
        if n < guessCount { composer.guess(offered[n]) } else { composer.pick(sel ?? composer.at, offered[n]); UserDefaults.standard.set(Array(composer.mixer.taught), forKey: "taught") }
        sel = nil; keepHabit(); open(list: false); apply()
    }

    // ---- 消すキーを左へ：消す範囲を選ぶ
    private let tick = UISelectionFeedbackGenerator()
    /// text：カーソルより前の字　now：いま本文に残っている字（押した瞬間に1字消えていることがある）
    private var wipe: (text: [Character], now: String)?
    private var eve = (text: "", shown: "")
    private func before() -> String {
        guard textDocumentProxy.selectedText?.isEmpty != false else { return "" }
        let b = textDocumentProxy.documentContextBeforeInput ?? ""; return shown.isEmpty || b.hasSuffix(shown) ? b : shown
    }
    private func wipeOn(_ erased: Bool) -> [Character]? {
        let t = erased ? eve.text : before(); guard !t.isEmpty else { return nil }
        let now = !erased ? t : eve.shown.isEmpty ? String(t.dropLast()) : String(t.dropLast(eve.shown.count)) + shown
        wipe = (Array(t), now); wipeBar.frame = CGRect(x: 0, y: segBar.frame.minY, width: card.bounds.width, height: barH + pickH); wipeBar.set(Array(t), 0, pad.look); tick.prepare()
        wipeBar.isHidden = false; for v in [segBar, pickBar, more, ok, swap, form] as [UIView] { v.alpha = 0 }
        return Array(t)
    }
    /// 本文の縦のバーも、消える字の前まで動かす。絵文字などは、動く幅がアプリによってちがうので、その手前で止める
    private var walked = 0
    private func walk(_ n: Int) {
        guard let w = wipe else { return }
        let a = Array(w.now), b = Array(w.text.dropLast(n)); var i = 0, d = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        for c in a[i...].reversed() { if c.utf16.count != 1 { break }; d += 1 }
        if d != walked { textDocumentProxy.adjustTextPosition(byCharacterOffset: walked - d); walked = d; edited = Date() }
    }
    private func wipeOff(_ n: Int?) {
        if walked != 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: walked); walked = 0; edited = Date() } // もとの場所へ戻してから消す
        wipeBar.isHidden = true; for v in [segBar, pickBar, more, ok, swap, form] as [UIView] { v.alpha = 1 }
        guard let w = wipe else { return }; wipe = nil
        guard let n else { return }
        // ちがうところだけを直す（0字に戻したら、押した瞬間に消えた字も返す）
        let a = Array(w.now), b = Array(w.text.dropLast(n)); var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        settle(); for _ in i..<max(a.count, i) { textDocumentProxy.deleteBackward() }
        if i < b.count { textDocumentProxy.insertText(String(b[i...])) }
        edited = Date(); redraw()
    }

    // ---- キー
    private func key(_ a: KeyAct, _ s: String, _ n: Int) {
        guardText()
        let c = composer, was = cyc; cyc = nil
        func abc(_ x: String, _ ks: [String]) { if ks.count > 1, "@#/_\"(&".contains(x) { c.typePlain(x) } else { c.typeAbc(x) } }
        switch a {
        case .char(let ks):
            sel = nil; c.fixes = config.eng != false; c.asIs = plainField || config.eng == false
            // 同じキーを続けて押したら、次の字に変える（か→き→く）。フリックや、間をあけたときは変えない
            if config.multi != false, ks.count > 1, pad.page == .abc ? s.lowercased() == ks[0] : s == ks[0] {
                if let w = was, w.keys == ks, pad.beat.down - w.at < 0.6 {
                    let n = (w.n + 1) % w.list.count, x = w.list[n]
                    if !c.turnLast(w.list[w.n], x) { c.backspace(); if pad.page == .kana || x.first?.isNumber == true { c.typeKana(x) } else if pad.page == .abc { abc(x, ks) } else { c.typePlain(x) } }
                    cyc = (ks, w.list, n, pad.beat.up); apply(); return
                }
                let l = Self.rounds[s] ?? ks.filter { !$0.isEmpty }; cyc = (ks, s != ks[0] ? l.map { $0.uppercased() } : l, 0, pad.beat.up) // 大文字で始めたら、大文字のまま回る
            }
            switch pad.page {
            case .roman: c.typeRoman(s == "ー" ? "-" : s)
            case .kana: c.typeKana(s)
            case .abc: abc(s, ks)
            default: if pad.home == .kana, s.first?.isNumber == true { c.typeKana(s) } else { c.typePlain(s) }
            }
            if pad.shift == 1 { pad.shift = 0 }
            apply()
        case .daku: c.changeLast { Self.turn[$0] }; apply()
        case .del:
            sel = nil; if n == 0 { eve = (before(), shown) }
            if c.headEmpty { textDocumentProxy.deleteBackward(); edited = Date(); lift() } else { c.backspace(); apply() }
        case .space:
            sel = nil; c.fixes = config.eng != false; c.asIs = plainField || config.eng == false
            switch pad.page { case .roman: c.typeRoman(" "); case .kana: c.typePlain("　"); case .abc: c.typeAbc(" "); default: c.typePlain(pad.home == .kana ? "　" : " ") }
            apply()
        case .enter: settle(); textDocumentProxy.insertText("\n"); redraw(); lift()
        case .shift: pad.shift = pad.shift == 0 ? 1 : pad.shift == 1 && Date().timeIntervalSince(shiftAt) < 0.35 ? 2 : 0; shiftAt = Date(); lifted = false
        case .cursor: settle(); textDocumentProxy.adjustTextPosition(byCharacterOffset: s == "r" ? 1 : -1); redraw()
        case .globe: advanceToNextInputMode()
        case .put(let t): sel = nil; c.typePlain(t); apply()
        case .pick(let i): choose(i)
        case .edit(let i): edit(i)
        case .page(let p): pad.shift = 0; lifted = false; pad.page = p; box.setNeedsLayout(); lift()
        case .panel:
            let d = Extras.plans("よてい", config.plans ?? []); panel.plans = d; open(list: false); panel.isHidden = false; pad.isHidden = true; panel.draw()
        }
    }
    private static let rounds: [String: [String]] = ["あ": "あいうえおぁぃぅぇぉ", "た": "たちつてとっ", "や": "やゆよゃゅょ", "わ": "わをんゎー〜"].mapValues { $0.map { String($0) } }
    private var shiftAt = Date.distantPast
    /// 横の欄の「編集」。並びは Shape.edits。コピーと貼り付けには、フルアクセスがいる
    private func edit(_ i: Int) {
        settle(); let t = textDocumentProxy, a = t.documentContextBeforeInput ?? "", b = t.documentContextAfterInput ?? ""
        switch i {
        case 0: t.adjustTextPosition(byCharacterOffset: -1)
        case 1: t.adjustTextPosition(byCharacterOffset: 1)
        case 2: t.adjustTextPosition(byCharacterOffset: -a.count)
        case 3: t.adjustTextPosition(byCharacterOffset: b.count)
        case 4: if hasFullAccess, let s = t.selectedText { UIPasteboard.general.string = s }
        case 5: if hasFullAccess, let s = t.selectedText { UIPasteboard.general.string = s; t.deleteBackward() }
        case 6: if hasFullAccess, let s = UIPasteboard.general.string { t.insertText(s) }
        default: // 1語：うしろの空白と、同じ種類の字の続きまで
            func kind(_ c: Character) -> Int { let u = c.unicodeScalars.first!.value; return c.isWhitespace ? 0 : (0x3041...0x309F).contains(u) ? 1 : (0x30A0...0x30FF).contains(u) ? 2 : u < 0x250 && (c.isLetter || c.isNumber) ? 3 : c.isLetter ? 4 : 5 }
            if t.selectedText?.isEmpty == false { t.deleteBackward(); break }
            let r = Array(a.reversed()); var n = 0; while n < r.count, kind(r[n]) == 0 { n += 1 }
            if n < r.count { let k = kind(r[n]); while n < r.count, kind(r[n]) == k { n += 1 } }
            for _ in 0..<max(n, 1) { t.deleteBackward() }
        }
        redraw()
    }
    private static let enters: [UIReturnKeyType: String] = [.go: "開く", .search: "検索", .google: "検索", .yahoo: "検索", .send: "送信", .done: "完了", .next: "次へ", .join: "参加", .continue: "続ける", .route: "経路"]
    /// ゛゜小：押すたびに変わる
    private static let turn: [Character: Character] = {
        var m: [Character: Character] = [:]
        for g in ["あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど", "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "やゃ", "ゆゅ", "よょ", "わゎ"] { let a = Array(g); for (i, c) in a.enumerated() { m[c] = a[(i + 1) % a.count] } }
        return m
    }()
}
