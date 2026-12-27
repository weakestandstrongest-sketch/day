import SwiftUI

/// 色と書体。夜明けの空の「あけぼの」（青 → 紫 → ピンク）を基調にする。
enum Theme {
    static let dawn: [Color] = [hex(0x8FA8FF), hex(0xB79CF5), hex(0xF29AD0)]
    /// 文字や記号に使う紫（明るい画面では、読めるように濃くする）
    /// ひび手帳の「光」では、色はページの中身だけにして、白と黒に
    @MainActor static var accent: Color { HibiSky.shared.on ? .primary : violet }
    /// accent で塗ったボタンの文字
    @MainActor static var onAccent: Color { HibiSky.shared.on ? Color(uiColor: .systemBackground) : .white }
    private static let violet = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(0xBFA6FA) : ui(0x7C54D6) })
    /// AI が動いているときに縁を回る光
    @MainActor static var rainbow: [Color] { HibiSky.shared.on ? [.white, hex(0xBFD2FF), hex(0xFFE2C2), hex(0xBFD2FF)] : [dawn[0], dawn[1], dawn[2], dawn[1]] }
    static let gradient = LinearGradient(colors: dawn, startPoint: .topLeading, endPoint: .bottomTrailing)
    static let paper = hex(0xF6F4FD)
    /// 暗い画面の地（ほぼ黒）
    static let black = hex(0x080809)
    /// 夜の地（アイコンと、開いたときの幕）
    static let night = LinearGradient(colors: [hex(0x15122A), hex(0x33254F)], startPoint: .top, endPoint: .bottom)

    static func ui(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static func hex(_ v: UInt32) -> Color { Color(uiColor: ui(v)) }

    /// 見出し用の細い書体
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .light)
    }
}

/// yoi の月：右上がひらいた輪の太さを変えて、三日月にしたもの。
/// 120×120 の図を、まわりの余白を切って枠いっぱいに置く。
struct YoiMoon: Shape {
    static let box: CGFloat = 94
    static let origin = CGPoint(x: 12, y: 13)

    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / Self.box
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + (x - Self.origin.x) * k, y: rect.minY + (y - Self.origin.y) * k) }
        var p = Path()
        p.addArc(center: at(59.66, 59.69), radius: 38 * k, startAngle: .degrees(-67.83), endAngle: .degrees(14.18), clockwise: true)
        p.addArc(center: at(68.81, 55.06), radius: 31 * k, startAngle: .degrees(26.72), endAngle: .degrees(-80.36), clockwise: false)
        p.closeSubpath()
        // 先を丸くする
        return p.union(p.strokedPath(StrokeStyle(lineWidth: 5 * k, lineJoin: .round)))
    }
}

/// yoi の印：月と一番星。AI が動いている間は、星が月のまわりを回る。
struct YoiMark: View {
    var size: CGFloat = 36
    var animating = false
    /// 一色にするとき（白い印など）
    var color: Color?
    /// 月の描けたぶん・星の大きさ（開いたときのアニメーション用）
    var drawn = 1.0
    var star = 1.0
    @State private var turn = 0.0

    var body: some View {
        let k = size / YoiMoon.box
        ZStack {
            YoiMoon()
                .fill(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.gradient))
                // 上の先から、左を回って下の先へ描かれていく
                .mask {
                    Circle()
                        .trim(from: 0, to: drawn)
                        .stroke(style: StrokeStyle(lineWidth: size))
                        .scaleEffect(y: -1)
                        .rotationEffect(.degrees(-60))
                }
            Circle()
                .fill(color ?? Theme.dawn[2])
                .frame(width: 17 * k, height: 17 * k)
                .scaleEffect(star)
                .offset(x: (89 - YoiMoon.origin.x) * k - size / 2, y: (43 - YoiMoon.origin.y) * k - size / 2)
                .rotationEffect(.degrees(turn))
        }
        .frame(width: size, height: size)
        .onAppear { updateAnimation() }
        .onChange(of: animating) { updateAnimation() }
        .accessibilityHidden(true)
    }

    private func updateAnimation() {
        if animating {
            withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { turn = 360 }
        } else if turn != 0 {
            withAnimation(.easeOut(duration: 0.4)) { turn = 0 }
        }
    }
}

/// yoi のアイコン：明るい画面では色の地に白い月、暗い画面では夜の地に色の月。
struct YoiIcon: View {
    var size: CGFloat = 92
    var animating = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
        shape
            .fill(scheme == .dark ? AnyShapeStyle(Theme.night) : AnyShapeStyle(Theme.gradient))
            .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.12 : 0.35), lineWidth: 1))
            .overlay { YoiMark(size: size * YoiIcon.markScale, animating: animating, color: scheme == .dark ? nil : .white) }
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
                if HibiSky.shared.on {
                    // ひび手帳の「光」：時刻の空。AI が動いているあいだは、白い光がゆっくり揺れる
                    HibiSkyView(dark: scheme == .dark)
                    if muted { Color.black.opacity(scheme == .dark ? 0.45 : 0.06) }
                    if active { blob(.white, w * 1.1, x: -w * 0.2 + (drift ? 70 : 0), y: -h * 0.2 + (drift ? 40 : 0), scheme == .dark ? 0.12 : 0.6) }
                } else {
                    scheme == .dark ? Theme.black : Theme.paper
                    blob(colors[0], w * 1.1, x: -w * 0.35 + (drift ? 50 : 0), y: -h * 0.36, k)
                    blob(colors[1], w, x: w * 0.45 - (drift ? 60 : 0), y: h * 0.02 + (drift ? 50 : 0), k)
                    blob(colors.last ?? colors[1], w * 1.2, x: -w * 0.1 + (drift ? 40 : 0), y: h * 0.46, k)
                }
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
        let color = scheme == .dark ? Color(red: 0.86, green: 0.88, blue: 0.96) : Color.black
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
                    // まん中ほど大きく、やわらかい青みの灰色に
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
