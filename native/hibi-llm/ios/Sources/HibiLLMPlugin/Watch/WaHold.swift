import SwiftUI
import UIKit

/// 長押ししているあいだだけ速く：置いた場所の長押しを見はる、透明な印。
/// 自分では触れられず、画面のいちばん外側で長押しを受け取るので、タップ・引っぱる・ページめくりのじゃまをしない。
struct WaHold: UIViewRepresentable {
    var on: Bool
    /// まんなかの、この幅では受け取らない（操作のボタンが出ているとき）
    var gap: CGFloat = 0
    let change: @MainActor (Bool) -> Void

    func makeUIView(context: Context) -> Mark { Mark() }
    func updateUIView(_ view: Mark, context: Context) {
        view.gap = gap; view.change = change
        if view.press.isEnabled != on { view.press.isEnabled = on }
    }
    static func dismantleUIView(_ view: Mark, coordinator: ()) { view.leave() }

    final class Mark: UIView, UIGestureRecognizerDelegate {
        let press = UILongPressGestureRecognizer()
        var gap: CGFloat = 0
        var change: (@MainActor (Bool) -> Void)?
        private var held = false

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            press.minimumPressDuration = 0.35
            press.cancelsTouchesInView = false
            press.delegate = self
            press.addTarget(self, action: #selector(pressed))
        }
        required init?(coder: NSCoder) { fatalError() }

        /// 上に開いたシートの長押しは拾わないように、窓ではなく、この画面のいちばん外側に付ける
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return leave() }
            var next: UIResponder? = superview
            while let n = next, !(n is UIViewController) { next = n.next }
            guard let outer = (next as? UIViewController)?.view, press.view !== outer else { return }
            press.view?.removeGestureRecognizer(press)
            outer.addGestureRecognizer(press)
        }
        func leave() { press.view?.removeGestureRecognizer(press); tell(false) }

        @objc private func pressed() {
            switch press.state {
            case .began: tell(true)
            case .ended, .cancelled, .failed: tell(false)
            default: break
            }
        }
        /// 画面を描いている途中に呼ばれることもあるので、ひと呼吸おいて伝える
        private func tell(_ now: Bool) {
            guard now != held else { return }
            held = now
            let change = change
            Task { @MainActor in change?(now) }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let p = touch.location(in: self)
            return bounds.contains(p) && (gap == 0 || abs(p.x - bounds.midX) > gap / 2)
        }
        /// 速くしているあいだは、ページをめくらせない
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) }
    }
}

/// 速くしているときの印
struct WaFast: View {
    let speed: Double
    var body: some View {
        HStack(spacing: 5) { Text("\(speed.formatted())倍速"); Image(systemName: "forward.fill").font(.caption) }
            .font(.subheadline.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 34)
            .background(.black.opacity(0.55), in: Capsule()).transition(.opacity.combined(with: .scale(scale: 0.9))).allowsHitTesting(false)
    }
}
