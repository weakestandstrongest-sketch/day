import SwiftUI
import UIKit

/// ページを下に引っ張って読み込み直すときの、引っ張り具合
@MainActor @Observable
final class PagePull {
    /// ここまで引っ張ると、しずくがちぎれる（はなすと読み込み直す）
    static let limit: CGFloat = 120
    /// どれだけ下がっているか
    private(set) var amount: CGFloat = 0
    /// ちぎれた（いまはなすと読み込み直す）
    private(set) var armed = false
    /// はなしたあと、しずくが上の棒になるまで
    private(set) var flying = false
    /// しずくの色（ページの上の地の色に合わせる）
    private(set) var tint: Color?
    /// 指で引っ張り始めたか（いきおいで上に当たって、はねただけのときは出さない）
    @ObservationIgnored private var live = false

    func moved(_ y: CGFloat, finger: Bool, tint page: () -> Color?) {
        guard !flying else { return }
        let y = max(0, y)
        if finger, y > 0 { live = true }
        guard live else { return }
        if amount != y { amount = y }
        if finger {
            if !armed, y >= Self.limit {
                tint = page()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) { armed = true }
                Haptic.firm()
            } else if armed, y < Self.limit * 0.45 {
                // 戻したら、やめる
                withAnimation(.snappy(duration: 0.2)) { armed = false }
                Haptic.tick()
            }
        }
        if y == 0 { live = false }
    }

    /// 指をはなした。読み込み直すなら true
    func released() -> Bool {
        guard armed else { return false }
        live = false
        withAnimation(.easeIn(duration: 0.26)) { flying = true }
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { flying = false; armed = false; amount = 0 }
        }
        return true
    }

    func cancelled() {
        guard armed, !flying else { return }
        withAnimation(.snappy(duration: 0.2)) { armed = false }
    }
}

/// ダイナミックアイランドの下から垂れる、黒いしずく。引っ張りきるとちぎれて、ガラスの玉になり、はなすと上の読み込みの棒へ変わる
struct PullDrop: View {
    let pull: PagePull
    /// 時計の高さ（安全な範囲の上）
    let top: CGFloat

    /// しずくの根もと。ダイナミックアイランドの下のふちは、どの機種でも安全な範囲の 11pt 上。ない機種では画面の上のふち
    private var root: CGFloat { top >= 59 ? top - 11 : 0 }
    private var hang: CGFloat {
        let p = min(1, pull.amount / PagePull.limit)
        return -DropShape.radius + 70 * (1 - pow(1 - p, 1.5))
    }

    var body: some View {
        GeometryReader { g in
            let x = g.size.width / 2
            ZStack(alignment: .topLeading) {
                if pull.amount > 0, !pull.armed {
                    DropShape(root: root, hang: hang).fill(.black)
                    PullSpokes(count: min(1, max(0, (pull.amount / PagePull.limit - 0.25) / 0.6))).foregroundStyle(.white).position(x: x, y: root + hang)
                }
                if pull.armed {
                    // ちぎれたあと、根もとに残った分が引っこむ
                    NubShape(root: root, length: 0).fill(.black)
                        .transition(.asymmetric(insertion: .modifier(active: NubStep(root: root, length: 15), identity: NubStep(root: root, length: 0)), removal: .identity))
                    let away = pull.flying
                    PullSpokes(count: 1).foregroundStyle(.primary).opacity(away ? 0 : 0.85)
                        .frame(width: away ? 14 : 50, height: away ? LoadBar.height : 50)
                        .background(pull.tint ?? Color.primary.opacity(0.24), in: Capsule())
                        .glass(Capsule())
                        .position(x: x, y: away ? top - 2 + LoadBar.height / 2 : root + 58)
                        .transition(.asymmetric(insertion: .modifier(active: BallStep(scale: 0.86, y: -9), identity: BallStep(scale: 1, y: 0)), removal: .opacity))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BallStep: ViewModifier {
    let scale: CGFloat, y: CGFloat
    func body(content: Content) -> some View { content.offset(y: y).scaleEffect(scale, anchor: .top) }
}

private struct NubStep: ViewModifier {
    let root: CGFloat, length: CGFloat
    func body(content: Content) -> some View { content.overlay { NubShape(root: root, length: length).fill(.black) } }
}

/// 引っ張るほど1本ずつ増える、8本の線
private struct PullSpokes: View {
    let count: CGFloat
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Capsule().frame(width: 2, height: 7).offset(y: -8).rotationEffect(.degrees(Double(i) * 45))
                    .opacity(Double(min(1, max(0, count * 8 - CGFloat(i)))))
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// 根もとからくびれてつながる、しずくの形
private struct DropShape: Shape {
    static let radius: CGFloat = 23
    let root: CGFloat
    /// 根もとから玉の中心まで
    var hang: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = Self.radius, bottom = hang + r, x = rect.midX
        guard bottom > 0.5 else { return Path() }
        // くびれの線が玉に触れるところ
        let py = 0.45 * bottom, angle = asin(max(-1, min(1, (hang - py) / r)))
        let c = cos(angle), s = sin(angle), half = r * c, k = max(0, min(1, hang / 47)), m = 0.4 * py / max(c, 0.3)
        let wide = half + 20 + 4 * k, neck = half + 10 * (1 - k) - 9 * k, inX = half - s * m, inY = root + py - c * m
        var p = Path()
        // 上は少しだけ黒い島に重ねて、すき間が見えないようにする
        p.move(to: CGPoint(x: x - wide, y: root - 3))
        p.addLine(to: CGPoint(x: x - wide, y: root))
        p.addCurve(to: CGPoint(x: x - half, y: root + py), control1: CGPoint(x: x - neck, y: root), control2: CGPoint(x: x - inX, y: inY))
        p.addRelativeArc(center: CGPoint(x: x, y: root + hang), radius: r, startAngle: .radians(.pi + angle), delta: .radians(-(.pi + 2 * angle)))
        p.addCurve(to: CGPoint(x: x + wide, y: root), control1: CGPoint(x: x + inX, y: inY), control2: CGPoint(x: x + neck, y: root))
        p.addLine(to: CGPoint(x: x + wide, y: root - 3))
        p.closeSubpath()
        return p
    }
}

/// ちぎれたあとの、根もとのとがり
private struct NubShape: Shape {
    let root: CGFloat
    var length: CGFloat
    var animatableData: CGFloat { get { length } set { length = newValue } }
    func path(in rect: CGRect) -> Path {
        guard length > 0.3 else { return Path() }
        let x = rect.midX
        var p = Path()
        p.move(to: CGPoint(x: x - 34, y: root - 3))
        p.addLine(to: CGPoint(x: x - 34, y: root))
        p.addCurve(to: CGPoint(x: x, y: root + length), control1: CGPoint(x: x - 12, y: root), control2: CGPoint(x: x - 5, y: root + length))
        p.addCurve(to: CGPoint(x: x + 34, y: root), control1: CGPoint(x: x + 5, y: root + length), control2: CGPoint(x: x + 12, y: root))
        p.addLine(to: CGPoint(x: x + 34, y: root - 3))
        p.closeSubpath()
        return p
    }
}

extension UIColor {
    /// 地の色がはっきりした色のページで、その上に浮かべるもの（しずく・読み込みの棒）の色。白・黒・灰色のページでは nil
    var lifted: Color? {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a), a > 0.5, s > 0.25, b > 0.2 else { return nil }
        return b < 0.8 ? Color(hue: h, saturation: s * 0.88, brightness: min(1, b + 0.24)) : Color(hue: h, saturation: min(1, s + 0.1), brightness: b - 0.24)
    }
}
