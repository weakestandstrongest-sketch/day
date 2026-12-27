import SwiftUI

/// 開いたときのアニメーション「月が出る」：
/// 夜の空に一番星がともり、三日月が上の先からすっと描かれ、「yoi」の文字が出る。
/// 最後は、その場で少し小さくなって消え、ホームやページが現れる。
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
    @State private var landed = false      // 描き終わって、消えていく
    @State private var coverOpacity = 1.0
    @State private var started = false

    var body: some View {
        ZStack {
            cover
                .overlay {
                    RadialGradient(colors: [HibiSky.shared.on ? .white.opacity(0.12) : Theme.dawn[1].opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 260).opacity(glow)
                }
                .opacity(coverOpacity)
            logo
                .scaleEffect(landed ? 0.8 : 1.4)
                .opacity(landed ? 0 : 1)
        }
        .ignoresSafeArea()
        .allowsHitTesting(coverOpacity > 0.5)
        .accessibilityHidden(true)
        .onAppear { if app.introGo { play() } }
        .onChange(of: app.introGo) { if app.introGo { play() } }
    }

    /// 幕の地。ひび手帳の「光」では、いまの時刻の夜の空
    @ViewBuilder private var cover: some View {
        if HibiSky.shared.on { HibiSkyView() } else { Theme.night }
    }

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
