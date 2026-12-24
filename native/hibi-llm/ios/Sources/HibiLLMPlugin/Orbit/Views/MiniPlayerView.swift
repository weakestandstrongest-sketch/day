import SwiftUI

/// 動画や音楽が鳴っているあいだ出る小さなプレーヤー。上下に動かすと画面の上か下へ、横に払うと隠れる（再生は続く）
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var app
    /// 置ける範囲の高さ
    let height: CGFloat
    @State private var drag: CGSize = .zero
    /// true なら左右、false なら上下に動かしている
    @State private var sideways: Bool?

    var body: some View {
        if let media = app.media {
            HStack(spacing: 11) {
                Button {
                    if let tab = media.tab, tab.id != app.tabs.current?.id { Haptic.tap(); app.tabs.select(tab) }
                } label: {
                    HStack(spacing: 11) {
                        SiteIcon(url: media.tab?.url, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(media.by).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                button(media.playing ? "pause.fill" : "play.fill", media.playing ? "一時停止" : "再生") { app.toggleMedia() }
                button("pip.enter", "小窓で見る") { Task { if let p = await media.tab?.togglePictureInPicture() { app.showToast(p, icon: "pip") } } }
                button("xmark", "隠す（再生は続きます）") { app.hidePlayer() }
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(height: 60)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 18)
            .offset(drag)
            .opacity(1 - Double(min(1, abs(drag.width) / 320)) * 0.7)
            .highPriorityGesture(move)
        }
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                let t = value.translation
                if sideways == nil { sideways = abs(t.width) > abs(t.height) }
                drag = sideways == true ? CGSize(width: t.width, height: 0) : CGSize(width: 0, height: t.height)
            }
            .onEnded { value in
                let across = sideways == true, far = value.predictedEndTranslation
                sideways = nil
                if across {
                    guard abs(value.translation.width) > 110 || abs(far.width) > 280 else { withAnimation(BrowserView.spring) { drag = .zero }; return }
                    Haptic.tap()
                    withAnimation(.easeOut(duration: 0.18)) { drag.width = value.translation.width > 0 ? 480 : -480 } completion: {
                        app.hidePlayer()
                        drag = .zero
                    }
                } else {
                    // 離した勢いも入れて、近いほうの端へ
                    let top = app.settings.playerOnTop, moved = value.translation.height * 0.5 + far.height * 0.5
                    let flip = top ? moved > height * 0.25 : moved < -height * 0.25
                    if flip { Haptic.tap() }
                    withAnimation(BrowserView.spring) {
                        if flip { app.settings.playerOnTop.toggle() }
                        drag = .zero
                    }
                }
            }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 38, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
