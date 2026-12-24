import SwiftUI
import WebKit

/// ページの上の指の動き
struct PageGestures {
    /// 横へ送る：true なら戻る、false なら進む
    var swipe: ((Bool) -> Void)?
    /// つまんで小さくした
    var pinchIn: (() -> Void)?
    var canGoBack: () -> Bool = { false }
    var canGoForward: () -> Bool = { false }
}

/// Hosts an existing WKWebView (owned by a BrowserTab) inside SwiftUI.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    /// 上は時計、下は浮かぶバー（とホームバー）で隠れる分。ページの始めと終わりや、固定されたメニューが隠れないように空ける
    var insets = UIEdgeInsets.zero
    var gestures = PageGestures()

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let container = PageHost()
        container.onLayout = { [weak c = context.coordinator] in c?.updateInsets() }
        container.backgroundColor = .systemBackground
        container.clipsToBounds = true
        context.coordinator.install(on: container)
        attach(to: container, context.coordinator)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        attach(to: uiView, context.coordinator)
    }

    private func attach(to container: UIView, _ coordinator: Coordinator) {
        coordinator.gestures = gestures
        coordinator.webView = webView
        coordinator.insets = insets
        guard webView.superview !== container else { coordinator.updateInsets(); return }
        for view in container.subviews where view is WKWebView { view.removeFromSuperview() }
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.insertSubview(webView, at: 0)
        coordinator.watchInsets()
    }

    /// 大きさや安全な範囲が変わったら知らせる
    private final class PageHost: UIView {
        var onLayout: (() -> Void)?
        override func layoutSubviews() { super.layoutSubviews(); onLayout?() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); onLayout?() }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gestures = PageGestures()
        weak var webView: WKWebView?
        private weak var container: UIView?
        private let arrow = UIImageView()
        private let bubble = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        private var pan: UIPanGestureRecognizer!
        private var pinch: UIPinchGestureRecognizer!
        private var back = true
        var insets = UIEdgeInsets.zero
        private var insetWatch: NSKeyValueObservation?
        private var applied: [CGFloat] = []

        func watchInsets() {
            applied = []
            // ページによっては iPhone が自分で余白を足すので、そのたびに合わせ直す
            insetWatch = webView?.scrollView.observe(\.contentOffset, options: []) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateInsets() }
            }
            updateInsets()
        }

        /// 時計と下のバーで隠れる分を WebKit に伝える。ページの上下に固定されたメニューは、その内側へよける（iOS 26 から）
        func updateInsets() {
            guard let webView, let view = container, view.window != nil else { return }
            let scroll = webView.scrollView, now = scroll.contentInset
            // iPhone がもう足している余白は、二重にしない
            let top = max(0, insets.top - min(scroll.safeAreaInsets.top, max(0, scroll.adjustedContentInset.top - now.top)))
            let bottom = max(0, insets.bottom - min(scroll.safeAreaInsets.bottom, max(0, scroll.adjustedContentInset.bottom - now.bottom)))
            let next = [insets.top, insets.bottom, top, bottom]
            guard next != applied else { return }
            applied = next
            if #available(iOS 26.0, *) { webView.obscuredContentInsets = insets }
            let atTop = scroll.contentOffset.y <= -now.top + 1 && !scroll.isDragging
            scroll.contentInset = UIEdgeInsets(top: top, left: now.left, bottom: bottom, right: now.right)
            scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
            if atTop { scroll.contentOffset.y = -scroll.adjustedContentInset.top }
        }
        private var ready = false
        private static let size: CGFloat = 46
        private static let distance: CGFloat = 84

        func install(on view: UIView) {
            container = view
            pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
            pan.maximumNumberOfTouches = 1
            pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
            for g in [pan, pinch] as [UIGestureRecognizer] {
                g.delegate = self
                // 指の知らせをためさせない（ページの中の部品とかち合って、UIKit の中で落ちることがある）
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
                view.addGestureRecognizer(g)
            }
            bubble.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
            bubble.layer.cornerRadius = Self.size / 2
            bubble.clipsToBounds = true
            bubble.isUserInteractionEnabled = false
            arrow.frame = bubble.bounds
            arrow.contentMode = .center
            arrow.tintColor = .label
            bubble.contentView.addSubview(arrow)
            bubble.alpha = 0
            view.addSubview(bubble)
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            if g === pinch { return gestures.pinchIn != nil }
            guard gestures.swipe != nil, let view = container else { return false }
            let v = pan.velocity(in: view)
            guard abs(v.x) > abs(v.y) * 1.8 else { return false }
            return v.x > 0 ? gestures.canGoBack() : gestures.canGoForward()
        }

        /// 横に送れる一覧や表の上では、そちらの動きを優先する。画面の端はサイドバーなどに使う
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard g === pan, let view = container, let webView else { return true }
            let x = touch.location(in: view).x
            guard x > 24, x < view.bounds.width - 24, webView.scrollView.zoomScale <= webView.scrollView.minimumZoomScale + 0.01 else { return false }
            var v = touch.view
            while let current = v, current !== webView {
                if let s = current as? UIScrollView, s !== webView.scrollView, s.contentSize.width > s.bounds.width + 2 { return false }
                v = current.superview
            }
            return webView.scrollView.contentSize.width <= webView.scrollView.bounds.width + 2
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g === pinch }

        @objc private func panned() {
            guard let view = container else { return }
            let x = pan.translation(in: view).x
            switch pan.state {
            case .began:
                // 横に送り始めたら、ページの縦スクロールは止める
                if let scroll = webView?.scrollView.panGestureRecognizer { scroll.isEnabled = false; scroll.isEnabled = true }
                back = pan.velocity(in: view).x > 0
                ready = false
                arrow.image = UIImage(systemName: back ? "chevron.backward" : "chevron.forward", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
            case .changed:
                let p = max(0, min(1, (back ? x : -x) / Self.distance))
                let inset = -Self.size + p * (Self.size + 14)
                bubble.center = CGPoint(x: back ? inset + Self.size / 2 : view.bounds.width - inset - Self.size / 2, y: view.bounds.midY)
                bubble.alpha = p
                bubble.transform = CGAffineTransform(scaleX: p >= 1 ? 1.15 : 0.8 + 0.2 * p, y: p >= 1 ? 1.15 : 0.8 + 0.2 * p)
                if (p >= 1) != ready { ready = p >= 1; Haptic.tick() }
            case .ended:
                if ready { gestures.swipe?(back) }
                hide()
            case .cancelled, .failed: hide()
            default: break
            }
        }

        private func hide() {
            UIView.animate(withDuration: 0.22) { self.bubble.alpha = 0; self.bubble.transform = CGAffineTransform(scaleX: 0.7, y: 0.7) }
        }

        @objc private func pinched() {
            guard pinch.state == .ended, pinch.scale < 0.72, let s = webView?.scrollView, s.zoomScale <= s.minimumZoomScale + 0.02 else { return }
            gestures.pinchIn?()
        }
    }
}
