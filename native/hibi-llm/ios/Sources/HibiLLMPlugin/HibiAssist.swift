import UIKit

/// 画面に浮かぶボタン。押すとメニュー（最大8つ）が開き、長押し・2回押しにも動きを割り当てられる。
/// yoi・ミュージックなど、ひび手帳のページの上に重なるアプリの上にも出るように、iPhone の側で描く。
/// えらばれたものは JS（asPress）に伝え、どうするかは JS が決める
@MainActor
final class HibiAssist {
    struct Item: Equatable { var key: String; var label: String; var symbol: String; var image: String }
    static let shared = HibiAssist()
    var onPick: ((String) -> Void)?
    private var stage: Stage?

    /// double・long：割り当てたもの（"" はなし、"menu" はメニューを開く）。opacity：さわっていないときの濃さ
    func set(on: Bool, items: [Item], double: String, long: String, opacity: CGFloat, in root: UIView) {
        guard on || stage != nil else { return }
        let s = stage ?? make(root)
        s.double = double; s.long = long; s.idle = min(1, max(0.15, opacity))
        s.panel.show(items)
        s.setOn(on)
        front()
    }

    /// いちばん手前へ（重ねるアプリや3つのボタンが手前に出てくるたびに呼ぶ）
    func front() { if let stage { stage.superview?.bringSubviewToFront(stage) } }

    private func make(_ root: UIView) -> Stage {
        let s = Stage(frame: root.bounds)
        s.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        s.onPick = { [weak self] key in self?.onPick?(key) }
        root.addSubview(s)
        stage = s
        return s
    }

    // MARK: 舞台：画面いっぱいの透明な板。ボタンとメニューのほかは、さわっても下へ通す

    final class Stage: UIView {
        let ball = Ball(), panel = Panel()
        var onPick: ((String) -> Void)?
        var double = "", long = ""
        var idle: CGFloat = 0.4 { didSet { if !awake { ball.alpha = shown ? idle : 0 } } }
        private var on = false, opened = false, awake = false, dragging = false
        private var shown: Bool { on && !opened }
        private var fade: DispatchWorkItem?, single: DispatchWorkItem?
        private var mover: UIViewPropertyAnimator?
        private var grab = CGPoint.zero
        private var keyboard: CGFloat = 0
        private let shade = UIControl()
        /// 置いてある場所：右側か・上から何割か
        private var right = true, down: CGFloat = 0.58
        private static let key = "hibi.assist.at"

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            if let at = UserDefaults.standard.array(forKey: Self.key) as? [Double], at.count == 2 { right = at[0] > 0.5; down = min(1, max(0, at[1])) }
            shade.frame = bounds
            shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            shade.isHidden = true
            shade.isAccessibilityElement = true
            shade.accessibilityLabel = "メニューを閉じる"
            shade.accessibilityTraits = .button
            shade.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchDown)
            addSubview(shade)
            panel.alpha = 0
            panel.isHidden = true
            panel.onPick = { [weak self] key in self?.close(); self?.onPick?(key) }
            addSubview(panel)
            ball.alpha = 0
            addSubview(ball)
            ball.touching = { [weak self] down in self?.touched(down) }
            ball.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            ball.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned(_:))))
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
            press.minimumPressDuration = 0.45
            ball.addGestureRecognizer(press)
            ball.accessibilityAction = { [weak self] in self?.openMenu() }
            NotificationCenter.default.addObserver(self, selector: #selector(keys(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard on, let v = super.hitTest(point, with: event), v !== self else { return nil }
            return v
        }

        func setOn(_ v: Bool) {
            guard v != on else { return }
            if !v, opened { close() }
            on = v
            ball.isUserInteractionEnabled = v
            if v { place() }
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.ball.alpha = v ? self.idle : 0 }
        }

        // MARK: 場所

        /// ボタンの中心が動ける範囲
        private var room: CGRect {
            let safe = superview?.safeAreaInsets ?? .zero, half = Ball.size / 2, gap: CGFloat = 4
            let bottom = max(safe.bottom, HibiNav.shared.on ? safe.bottom + HibiNav.shared.extra : 0, keyboard) + 6
            let left = safe.left + half + gap, top = safe.top + half + 2
            return CGRect(x: left, y: top, width: max(1, bounds.width - safe.right - half - gap - left), height: max(1, bounds.height - bottom - half - top))
        }
        private var home: CGPoint { let r = room; return CGPoint(x: right ? r.maxX : r.minX, y: r.minY + r.height * down) }
        private var middle: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

        override func layoutSubviews() {
            super.layoutSubviews()
            panel.fit(bounds.size)
            if opened { panel.center = middle } else if !dragging, mover == nil { place() }
        }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
        private func place() { ball.center = home }

        /// キーボードが出たら、かくれない高さまで上へよける
        @objc private func keys(_ n: Notification) {
            guard let end = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, window != nil else { return }
            let top = convert(end, from: nil).minY, h = max(0, bounds.height - top)
            guard h != keyboard else { return }
            keyboard = h
            guard !dragging, !opened else { return }
            mover?.stopAnimation(true); mover = nil
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.place() }
        }

        // MARK: さわる

        private func wake() {
            fade?.cancel(); awake = true
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.ball.alpha = self.shown ? 1 : 0 }
        }
        private func rest(after: Double = 2.2) {
            fade?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                awake = false
                UIView.animate(withDuration: 0.5, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.ball.alpha = self.shown ? self.idle : 0 }
            }
            fade = w
            DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
        }
        private func touched(_ down: Bool) {
            if down { wake() } else if !dragging { rest() }
            ball.press(down)
        }

        @objc private func tapped() {
            guard shown else { return }
            guard !double.isEmpty else { return openMenu() } // 2回押しを使わないときは、待たずに開く
            if let s = single { s.cancel(); single = nil; return run(double) }
            let w = DispatchWorkItem { [weak self] in self?.single = nil; self?.openMenu() }
            single = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: w)
        }

        @objc private func pressed(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, shown, !long.isEmpty else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            run(long)
        }

        private func run(_ key: String) { if key == "menu" { openMenu() } else { rest(); onPick?(key) } }

        @objc private func panned(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                dragging = true
                wake()
                // 動いている途中でつかんでも、いま見えているところから
                if let now = ball.layer.presentation()?.position, mover != nil { mover?.stopAnimation(true); mover = nil; ball.center = now }
                let t = g.translation(in: self)
                grab = CGPoint(x: ball.center.x - t.x, y: ball.center.y - t.y)
            case .changed:
                let t = g.translation(in: self), r = room
                ball.center = CGPoint(x: Self.soft(grab.x + t.x, r.minX, r.maxX), y: Self.soft(grab.y + t.y, r.minY, r.maxY))
            case .ended, .cancelled, .failed:
                dragging = false
                // 指の勢いで行き着くところに近い側の端へ
                let v = g.velocity(in: self), r = room, k: CGFloat = 0.12
                right = ball.center.x + v.x * k > bounds.midX
                down = min(1, max(0, (ball.center.y + v.y * k - r.minY) / r.height))
                UserDefaults.standard.set([right ? 1.0 : 0.0, Double(down)], forKey: Self.key)
                settle(v)
                rest()
            default: break
            }
        }
        /// 端をこえたぶんは、引っぱるほど重くなる
        private static func soft(_ x: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
            func band(_ d: CGFloat) -> CGFloat { d * 60 * 0.55 / (60 + 0.55 * d) }
            return x < lo ? lo - band(lo - x) : x > hi ? hi + band(x - hi) : x
        }
        private func settle(_ v: CGPoint) {
            let to = home, dx = to.x - ball.center.x, dy = to.y - ball.center.y
            if UIAccessibility.isReduceMotionEnabled { UIView.animate(withDuration: 0.2) { self.ball.center = to }; return }
            func rel(_ v: CGFloat, _ d: CGFloat) -> CGFloat { abs(d) < 1 ? 0 : min(18, max(-18, v / d)) }
            let a = UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: 1, stiffness: 300, damping: 28, initialVelocity: CGVector(dx: rel(v.x, dx), dy: rel(v.y, dy))))
            a.addAnimations { self.ball.center = to }
            a.addCompletion { [weak self, weak a] _ in if let self, mover === a { mover = nil } }
            mover = a
            a.startAnimation()
        }

        // MARK: メニュー：ボタンの場所から広がって、同じところへしまわれる

        private var shrunk: CGAffineTransform {
            let c = middle, k = Ball.size / max(1, panel.bounds.width)
            return CGAffineTransform(translationX: ball.center.x - c.x, y: ball.center.y - c.y).scaledBy(x: k, y: k)
        }
        private func openMenu() {
            guard on, !opened, panel.count > 0 else { return }
            opened = true
            panel.accessibilityViewIsModal = true
            fade?.cancel()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            shade.isHidden = false
            panel.fit(bounds.size)
            panel.transform = .identity
            panel.center = middle
            if panel.isHidden { panel.isHidden = false; panel.alpha = 0; panel.transform = UIAccessibility.isReduceMotionEnabled ? .identity : shrunk }
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState]) { self.ball.alpha = 0; self.panel.alpha = 1 }
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.panel.transform = .identity }
            UIAccessibility.post(notification: .screenChanged, argument: panel)
        }
        private func close() {
            guard opened else { return }
            opened = false
            panel.accessibilityViewIsModal = false
            shade.isHidden = true
            let still = UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                if !still { self.panel.transform = self.shrunk }
            } completion: { [weak self] _ in
                guard let self, !opened else { return }
                panel.isHidden = true; panel.transform = .identity
            }
            UIView.animate(withDuration: 0.16, delay: still ? 0 : 0.1, options: [.beginFromCurrentState, .allowUserInteraction]) { self.panel.alpha = 0; self.ball.alpha = self.on ? 1 : 0 }
            rest(after: 1.2)
            UIAccessibility.post(notification: .screenChanged, argument: ball)
        }
        override func accessibilityPerformEscape() -> Bool { guard opened else { return false }; close(); return true }
    }

    // MARK: ボタン

    final class Ball: UIView {
        static let size: CGFloat = 58
        var touching: ((Bool) -> Void)?
        var accessibilityAction: (() -> Void)?

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: Ball.size, height: Ball.size))
            let back = UIView(frame: bounds)
            back.backgroundColor = UIColor(white: 0.08, alpha: 0.78)
            back.layer.cornerRadius = 19
            back.layer.cornerCurve = .continuous
            back.layer.borderWidth = 0.5
            back.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
            back.isUserInteractionEnabled = false
            addSubview(back)
            for (d, a) in [(CGFloat(42), CGFloat(0.22)), (31, 0.42), (21, 0.95)] {
                let c = UIView(frame: CGRect(x: (Ball.size - d) / 2, y: (Ball.size - d) / 2, width: d, height: d))
                c.backgroundColor = UIColor(white: 1, alpha: a)
                c.layer.cornerRadius = d / 2
                c.isUserInteractionEnabled = false
                addSubview(c)
            }
            isAccessibilityElement = true
            accessibilityLabel = "メニューのボタン"
            accessibilityHint = "押すとメニューが開きます"
            accessibilityTraits = .button
            accessibilityIdentifier = "hibi-assist"
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func accessibilityActivate() -> Bool { accessibilityAction?(); return true }
        func press(_ down: Bool) {
            UIView.animate(withDuration: down ? 0.1 : 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.transform = down ? CGAffineTransform(scaleX: 0.9, y: 0.9) : .identity }
        }
        override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { touching?(true) }
        override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { touching?(false) }
        override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { touching?(false) }
    }

    // MARK: メニューの板

    final class Panel: UIView {
        var onPick: ((String) -> Void)?
        var count: Int { items.count }
        private var items: [Item] = []
        private var cells: [UIButton] = []
        private let back = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: 324, height: 324))
            back.frame = bounds
            back.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            back.contentView.backgroundColor = UIColor(white: 0.05, alpha: 0.35)
            back.layer.cornerRadius = 40
            back.layer.cornerCurve = .continuous
            back.clipsToBounds = true
            back.layer.borderWidth = 0.5
            back.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
            addSubview(back)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func fit(_ screen: CGSize) {
            let side = max(200, min(324, screen.width - 48, screen.height - 48))
            guard bounds.width != side else { return }
            bounds.size = CGSize(width: side, height: side)
            setNeedsLayout()
        }

        func show(_ list: [Item]) {
            let list = Array(list.prefix(8))
            guard list != items else { return }
            items = list
            cells.forEach { $0.removeFromSuperview() }
            cells = list.map { item in
                var c = UIButton.Configuration.plain()
                if let d = Data(base64Encoded: item.image), !d.isEmpty, let i = UIImage(data: d, scale: 3) { c.image = i.withRenderingMode(.alwaysOriginal) }
                else { c.image = UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 29, weight: .regular)) ?? UIImage(systemName: "circle") }
                c.baseForegroundColor = .white
                c.imagePlacement = .top
                c.imagePadding = 7
                c.titleAlignment = .center
                c.titleLineBreakMode = .byTruncatingTail
                c.contentInsets = .zero
                var t = AttributedString(item.label); t.font = .systemFont(ofSize: 12, weight: .medium)
                c.attributedTitle = t
                let b = UIButton(configuration: c)
                b.titleLabel?.numberOfLines = 1
                b.accessibilityLabel = item.label
                b.accessibilityIdentifier = "hibi-assist-\(item.key)"
                b.configurationUpdateHandler = { x in
                    UIView.animate(withDuration: 0.14, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                        x.transform = x.isHighlighted ? CGAffineTransform(scaleX: 0.9, y: 0.9) : .identity
                        x.alpha = x.isHighlighted ? 0.6 : 1
                    }
                }
                b.addAction(UIAction { [weak self] _ in self?.onPick?(item.key) }, for: .touchUpInside)
                addSubview(b)
                return b
            }
            setNeedsLayout()
        }

        /// 8つのときは、まんなかをあけた 3×3。少ないときは、輪に並べる
        override func layoutSubviews() {
            super.layoutSubviews()
            let w = bounds.width, cell = (w - 24) / 3, mid = CGPoint(x: w / 2, y: w / 2)
            let grid = [(0, 0), (1, 0), (2, 0), (0, 1), (2, 1), (0, 2), (1, 2), (2, 2)]
            for (i, b) in cells.enumerated() {
                let p: CGPoint
                if cells.count == 8 { p = CGPoint(x: 12 + cell * (CGFloat(grid[i].0) + 0.5), y: 12 + cell * (CGFloat(grid[i].1) + 0.5)) }
                else if cells.count == 1 { p = mid }
                else { let a = -CGFloat.pi / 2 + 2 * .pi * CGFloat(i) / CGFloat(cells.count), r = cell * 0.98; p = CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r) }
                b.bounds = CGRect(x: 0, y: 0, width: cell - 4, height: cell - 6)
                b.center = p
            }
        }
    }
}
