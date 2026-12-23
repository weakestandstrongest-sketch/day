import SwiftUI

/// 開いたときのアニメーション「月が出る」：
/// 夜の空に一番星がともり、三日月が上の先からすっと描かれ、「yoi」の文字が出る。
/// そのまま始まりのページのロゴへ収まり、アイコンの地が浮かぶ（始まりのページが出ていないときは、その場で小さくなって消える）。
///
/// 幕は `app.introCover` のあいだ出ている。動きは `app.introGo` が true になってから始まる
/// （ひび手帳の中では、yoi が出きってから。単独のアプリでは、画面が出たらすぐ）。
struct LaunchIntroView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var drawn = 0.0
    @State private var star = 0.0
    @State private var glow = 0.0
    @State private var wordShown = false
    @State private var landed = false      // 始まりのページのロゴへ収まった
    @State private var coverOpacity = 1.0
    @State private var logoFrame: CGRect = .zero
    @State private var started = false

    var body: some View {
        ZStack {
            Theme.night
                .overlay {
                    RadialGradient(colors: [Theme.dawn[1].opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 260).opacity(glow)
                }
                .opacity(coverOpacity)
            logo
                .background(GeometryReader { g in
                    Color.clear.onAppear { logoFrame = g.frame(in: .global) }
                        .onChange(of: g.size) { logoFrame = g.frame(in: .global) }
                })
                .scaleEffect(landed ? 1 : 1.4)
                .opacity(logoFrame.width > 0 ? 1 : 0) // 大きさを測るまでは出さない
                .modifier(LandingEffect(landed: landed, from: logoFrame, to: app.wordmarkFrame))
        }
        .ignoresSafeArea()
        .allowsHitTesting(coverOpacity > 0.5)
        .accessibilityHidden(true)
        .onAppear { if app.introGo { play() } }
        .onChange(of: app.introGo) { if app.introGo { play() } }
    }

    /// 並びと大きさは YoiLogo と同じ（着地したときにぴったり重なるように）
    private var logo: some View {
        VStack(spacing: 12) {
            ZStack {
                YoiIcon(size: YoiLogo.icon).opacity(landed ? 1 : 0)
                YoiMark(size: YoiLogo.icon * YoiIcon.markScale, drawn: drawn, star: star).opacity(landed ? 0 : 1)
            }
            .frame(width: YoiLogo.icon, height: YoiLogo.icon)
            YoiWord()
                .foregroundStyle(landed ? Color.primary : Color.white)
                .opacity(wordShown ? 1 : 0)
                .blur(radius: wordShown ? 0 : 8)
                .offset(y: wordShown ? 0 : 8)
        }
    }

    private func play() {
        guard !started else { return }
        started = true
        if reduceMotion {
            drawn = 1; star = 1; wordShown = true
            withAnimation(.easeOut(duration: 0.35)) { coverOpacity = 0; landed = true }
            finish(after: 0.4)
            return
        }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { star = 1 }
        withAnimation(.timingCurve(0.45, 0.05, 0.25, 1, duration: 0.85).delay(0.2)) { drawn = 1 }
        withAnimation(.easeOut(duration: 1).delay(0.3)) { glow = 1 }
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5).delay(0.85)) { wordShown = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.65)) { landed = true }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(0.08)) { coverOpacity = 0 }
            finish(after: 0.7)
        }
    }

    private func finish(after seconds: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            app.introCover = false
        }
    }
}

/// 着地：幕のロゴを、始まりのページのロゴの位置・大きさへ動かす。
/// 始まりのページが出ていない（`to` が空）ときは、その場で少し小さくなって消える。
private struct LandingEffect: ViewModifier {
    let landed: Bool
    let from: CGRect
    let to: CGRect

    func body(content: Content) -> some View {
        let hasTarget = to.height > 0 && from.height > 0
        let scale = landed ? (hasTarget ? to.height / from.height : 0.8) : 1
        let dx = landed && hasTarget ? to.midX - from.midX : 0
        let dy = landed && hasTarget ? to.midY - from.midY : 0
        content
            .scaleEffect(scale)
            .offset(x: dx, y: dy)
            .opacity(landed && !hasTarget ? 0 : 1)
    }
}
