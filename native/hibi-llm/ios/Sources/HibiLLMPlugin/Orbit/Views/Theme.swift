import SwiftUI

/// 色と書体。白・黒・灰だけ（モノトーン）。色を持つのは、開いたサイト・自分で選んだスペースの色・危険などのお知らせだけ。
enum Theme {
    /// 地に浮かぶ、うすい明かり
    static let dawn: [Color] = [pair(0xC6C6C8, 0xA8A8AA), pair(0xB6B6B8, 0x8C8C8E), pair(0xD2D2D4, 0xBEBEC0)]
    /// 文字や記号に使う、いちばん強い色（暗い画面では白、明るい画面では黒）
    static let accent = pair(0x1A1A1C, 0xF2F2F4)
    /// accent で塗ったボタンの文字
    static let onAccent = pair(0xFFFFFF, 0x0C0C0E)
    /// スイッチの入っている色（つまみが白いので、暗い画面では灰）
    static let on = pair(0x1A1A1C, 0x8E8E93)
    /// AI が動いているときに縁を回る光
    static let rainbow: [Color] = [pair(0x1A1A1C, 0xFFFFFF), pair(0xB0B0B4, 0x4A4A4E), pair(0x6A6A6E, 0xB4B4B8), pair(0xB0B0B4, 0x4A4A4E)]
    static let paper = hex(0xF5F5F6)
    /// 暗い画面の地（ほぼ黒）
    static let black = hex(0x080809)
    /// 夜の地（開いたときの幕）
    static let night = LinearGradient(colors: [hex(0x0A0A0B), hex(0x1E1E20)], startPoint: .top, endPoint: .bottom)

    /// 明るい画面の色・暗い画面の色
    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
    static func ui(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static func hex(_ v: UInt32) -> Color { Color(uiColor: ui(v)) }

    /// 見出し用の細い書体
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .light)
    }
}

/// yoi の月の図：120×120 の図の、まわりの余白を切って枠いっぱいに置く
enum YoiMoon {
    static let box: CGFloat = 94
    static let origin = CGPoint(x: 12, y: 13)
}

/// 月と一番星をつくる粒（120×120 の図の上の場所）。いつも同じ並びになる
struct YoiGrains {
    struct Grain { let x, y, r, light: Double }
    let moon: [Grain]
    let star: [Grain]
    /// 小さく出すとき（粒が見えるよう、少なく大きく）と、大きく出すとき
    static let small = YoiGrains(count: 74, r0: 2.1, r1: 3.7, dust: 10, low: 0.68, around: 6, core: 4.6)
    static let large = YoiGrains(count: 330, r0: 0.95, r1: 2.3, dust: 70, low: 0.5, around: 16, core: 2.9)

    private struct Dice {
        var s: UInt64
        init(_ n: UInt64) { s = n &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 40) / 16_777_216 }
    }

    private init(count: Int, r0: Double, r1: Double, dust: Int, low: Double, around: Int, core: Double) {
        var r = Dice(7), out: [Grain] = []
        for _ in 0..<count { // 三日月の中で、ほかの粒から離れた場所をえらぶ
            var x = 30.0, y = 70.0, far = -1.0
            for _ in 0..<14 {
                var a = 0.0, b = 0.0
                for _ in 0..<60 {
                    a = 17 + r.next() * 86; b = 17 + r.next() * 86
                    if min(40.5 - hypot(a - 59.66, b - 59.69), hypot(a - 68.81, b - 55.06) - 28.5) > 1.5, hypot(a - 89, b - 43) > 14 { break }
                }
                let d = out.reduce(99) { min($0, hypot(a - $1.x, b - $1.y)) }
                if d > far { far = d; x = a; y = b }
            }
            let k = r.next(), lit = max(0, min(1, 0.5 + ((59.66 - x) * 0.75 + (y - 59.69) * 0.55) / 76)) // 左下ほど明るい
            out.append(Grain(x: x, y: y, r: r0 + (r1 - r0) * k * k * (0.4 + 0.6 * lit), light: low + (1 - low) * lit * (0.6 + 0.4 * r.next())))
        }
        for _ in 0..<dust { // 内がわへ、こぼれる粒
            let a = (60 + r.next() * 190) * .pi / 180, q = 27.5 - pow(r.next(), 1.8) * 17
            let size = r0 * (0.45 + 0.35 * r.next()), light = 0.25 + 0.35 * r.next()
            out.append(Grain(x: 68.81 + cos(a) * q, y: 55.06 + sin(a) * q, r: size, light: light))
        }
        moon = out
        r = Dice(3)
        star = [Grain(x: 89, y: 43, r: core, light: 1)] + (0..<around).map { i in
            let a = Double(i) * 2.39996, q = 8.5 * (Double(i + 1) / Double(around)).squareRoot()
            return Grain(x: 89 + cos(a) * q, y: 43 + sin(a) * q, r: core * (0.34 + 0.3 * r.next()) * (1 - 0.25 * q / 8.5), light: 1 - 0.5 * q / 8.5)
        }
    }
}

/// yoi の印：光の粒でできた月と一番星（暗い画面では白、明るい画面では黒）。AI が動いている間は、星が月のまわりを回る。
struct YoiMark: View {
    var size: CGFloat = 36
    var animating = false
    /// 粒の色
    var color: Color = .primary
    /// 月の描けたぶん・星の大きさ（開いたときのアニメーション用）
    var drawn = 1.0
    var star = 1.0
    @State private var turn = 0.0

    var body: some View {
        let k = size / YoiMoon.box, all = size < 32 ? YoiGrains.small : YoiGrains.large
        ZStack {
            dots(all.moon)
                // 上の先から、左を回って下の先へ描かれていく
                .mask {
                    Circle()
                        .trim(from: 0, to: drawn)
                        .stroke(style: StrokeStyle(lineWidth: size))
                        .scaleEffect(y: -1)
                        .rotationEffect(.degrees(-60))
                }
            dots(all.star)
                .scaleEffect(star, anchor: UnitPoint(x: (89 - YoiMoon.origin.x) * k / size, y: (43 - YoiMoon.origin.y) * k / size))
                .rotationEffect(.degrees(turn))
        }
        .frame(width: size, height: size)
        .onAppear { updateAnimation() }
        .onChange(of: animating) { updateAnimation() }
        .accessibilityHidden(true)
    }

    private func dots(_ all: [YoiGrains.Grain]) -> some View {
        Canvas { c, s in
            let k = s.width / YoiMoon.box
            for g in all {
                let r = g.r * k, x = (g.x - YoiMoon.origin.x) * k, y = (g.y - YoiMoon.origin.y) * k
                c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color.opacity(g.light)))
            }
        }
    }

    private func updateAnimation() {
        if animating {
            withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { turn = 360 }
        } else if turn != 0 {
            withAnimation(.easeOut(duration: 0.4)) { turn = 0 }
        }
    }
}

/// yoi のアイコン：夜の地に、白い光の粒の月。
struct YoiIcon: View {
    var size: CGFloat = 92
    var animating = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
        shape
            .fill(Theme.black)
            .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.12 : 0.35), lineWidth: 1))
            .overlay { YoiMark(size: size * YoiIcon.markScale, animating: animating, color: .white) }
            .frame(width: size, height: size)
            .shadow(color: Theme.dawn[1].opacity(scheme == .dark ? 0.25 : 0.4), radius: size * 0.16, y: size * 0.06)
            .accessibilityHidden(true)
    }

    static let markScale: CGFloat = 94.0 / 120
}

/// 開いたときのアニメーションの、アイコンと文字の大きさ
enum YoiLogo {
    static let icon: CGFloat = 92
    static let word: CGFloat = 38
}

struct YoiWord: View {
    var text = "yoi"
    var body: some View {
        Text(text)
            .font(.system(size: YoiLogo.word, weight: .semibold, design: .rounded))
            .tracking(-1)
    }
}

// MARK: - Halo design language (Dia の光 × Comet のサイドカー)

extension View {
    /// ガラスの面。iOS 26 では Liquid Glass、それより前はすりガラス。
    func glass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive))
    }
}

struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        }
    }
}

/// 黒い地に、スペースの色がほんの少しだけにじむ背景。AI が動いている間はゆっくり揺れる。
/// ホームには細かい点を並べる。
struct AuroraBackground: View {
    let theme: SpaceTheme
    var active = false
    var muted = false
    var dots = false
    var ripples: [Ripple] = []
    var finger: FingerDots?
    @Environment(\.colorScheme) private var scheme
    @State private var drift = false

    var body: some View {
        let k: Double = scheme == .dark ? (muted ? 0.05 : active ? 0.3 : 0.11) : (muted ? 0.1 : 0.3)
        let colors = theme.colors
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                scheme == .dark ? Theme.black : Theme.paper
                blob(colors[0], w * 1.1, x: -w * 0.35 + (drift ? 50 : 0), y: -h * 0.36, k)
                blob(colors[1], w, x: w * 0.45 - (drift ? 60 : 0), y: h * 0.02 + (drift ? 50 : 0), k)
                blob(colors.last ?? colors[1], w * 1.2, x: -w * 0.1 + (drift ? 40 : 0), y: h * 0.46, k)
                if dots { DotField(ripples: ripples, finger: finger) }
            }
        }
        .ignoresSafeArea()
        .onChange(of: active, initial: true) { _, now in
            if now {
                withAnimation(.easeInOut(duration: 3.5).repeatForever(autoreverses: true)) { drift = true }
            } else {
                withAnimation(.easeInOut(duration: 1.2)) { drift = false }
            }
        }
    }
}

private extension AuroraBackground {
    func blob(_ color: Color, _ size: CGFloat, x: CGFloat, y: CGFloat, _ opacity: Double) -> some View {
        // ぼかしより軽い、中心から消えていく円
        Circle()
            .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.55), color.opacity(0)], center: .center, startRadius: 0, endRadius: size * 0.72))
            .frame(width: size * 1.44, height: size * 1.44)
            .offset(x: x, y: y)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// ホームを押したときの波紋
struct Ripple: Identifiable {
    static let duration = 1.9
    let id = UUID()
    /// 画面全体の座標
    let center: CGPoint
    let start = Date()

    /// ある点が、いまどれだけふくらむか（0…1）
    func lift(at p: CGPoint, now: Date) -> Double {
        let t = now.timeIntervalSince(start) / Self.duration
        guard t > 0, t < 1 else { return 0 }
        let radius = 30 + 820 * (1 - pow(1 - t, 1.6))
        let band = 46 + 34 * t // 進むほど、波の幅がひろがる
        let d = (hypot(p.x - center.x, p.y - center.y) - radius) / band
        return abs(d) > 2.6 ? 0 : exp(-d * d) * min(1, t * 12) * pow(1 - t, 0.8)
    }
}

/// ホームで、指を置いたまま動かしているあいだ：指のまわりの点がふくらみ、少し遅れてついてくる
@MainActor
@Observable
final class FingerDots {
    /// 描きつづけるか（指をはなして、しぼみきるまで）
    private(set) var live = false
    /// 画面全体の座標
    @ObservationIgnored private var target: CGPoint = .zero
    @ObservationIgnored private var spot: CGPoint = .zero
    @ObservationIgnored private var speed: CGVector = .zero
    @ObservationIgnored private var level = 0.0
    @ObservationIgnored private var down = false
    @ObservationIgnored private var last: Date?

    func touch(_ p: CGPoint) {
        if !down {
            down = true
            // 消えかけを触りなおしたときは、いまの場所からついてくる
            if level < 0.05 { spot = p; speed = .zero }
            if !live { last = nil; live = true }
        }
        target = p
    }

    func lift() { down = false }

    /// 1コマ進めて、いまの場所とふくらみ（0…1）を返す
    func step(_ now: Date) -> (CGPoint, Double)? {
        guard live else { return nil }
        let dt = min(1.0 / 20, max(0, now.timeIntervalSince(last ?? now)))
        last = now
        // ばね（はね返らない）：固さ 190、ブレーキ 27
        let n = max(1, Int((dt / 0.008).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n {
            speed.dx += (190 * (target.x - spot.x) - 27 * speed.dx) * h
            speed.dy += (190 * (target.y - spot.y) - 27 * speed.dy) * h
            spot.x += speed.dx * h
            spot.y += speed.dy * h
        }
        level += ((down ? 1 : 0) - level) * (1 - exp(-dt * (down ? 11 : 6)))
        if !down, level < 0.015 {
            level = 0
            // 描いている最中には変えない
            Task { @MainActor in if !self.down { self.live = false } }
        }
        return (spot, level)
    }
}

/// 等間隔に並ぶ小さな点。波紋が通ると、大きく明るくなる。指を置くと、そのまわりがふくらむ
struct DotField: View {
    var ripples: [Ripple] = []
    var finger: FingerDots?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            TimelineView(.animation(paused: ripples.isEmpty && !(finger?.live ?? false))) { time in
                let touch = finger?.step(time.date)
                Canvas { context, size in draw(context, size, origin, time.date, touch) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ origin: CGPoint, _ now: Date, _ touch: (CGPoint, Double)?) {
        let step: CGFloat = 20, r: CGFloat = 1.1
        let color = scheme == .dark ? Color(white: 0.9) : Color.black
        let rest = scheme == .dark ? 0.17 : 0.12
        let reach: CGFloat = 128 // 指のまわりの、ふくらむ範囲
        var still = Path()
        var y = step / 2
        while y < size.height {
            var x = size.width.truncatingRemainder(dividingBy: step) / 2 + step / 2
            while x < size.width {
                let p = CGPoint(x: x + origin.x, y: y + origin.y)
                let up = ripples.reduce(0.0) { max($0, $1.lift(at: p, now: now)) }
                var near = 0.0
                if let (spot, level) = touch {
                    let d = hypot(p.x - spot.x, p.y - spot.y) / reach
                    if d < 1 { let k = 1 - d * d; near = k * k * level }
                }
                if near > 0.02, near >= up {
                    // まん中ほど大きく、やわらかい灰色に
                    let big = r + 3.7 * near
                    context.fill(Path(ellipseIn: CGRect(x: x - big, y: y - big, width: big * 2, height: big * 2)), with: .color(color.opacity(rest + 0.37 * min(1, near * 1.6))))
                } else if up < 0.02 {
                    still.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                } else {
                    let big = r + 2.1 * up
                    context.fill(Path(ellipseIn: CGRect(x: x - big, y: y - big, width: big * 2, height: big * 2)), with: .color(color.opacity(rest + 0.33 * up)))
                }
                x += step
            }
            y += step
        }
        context.fill(still, with: .color(color.opacity(rest)))
    }
}

/// 縁を光が回る（AI が考えている・操作している合図）。
struct GlowBorder<S: InsettableShape>: View {
    let shape: S
    var colors: [Color] = Theme.rainbow
    var lineWidth: CGFloat = 2.5
    @State private var angle = 0.0

    var body: some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height) * 1.6
            AngularGradient(colors: colors + [colors[0]], center: .center)
                .frame(width: side, height: side)
                .rotationEffect(.degrees(angle))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .mask(shape.strokeBorder(lineWidth: lineWidth))
        .shadow(color: colors[3].opacity(0.6), radius: 7)
        .shadow(color: colors[0].opacity(0.4), radius: 14)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}
