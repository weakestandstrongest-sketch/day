import SwiftUI

/// 動画や音楽が鳴っているあいだ、バーの上に出る小さなプレーヤー
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var app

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
                button("xmark", "閉じる") { app.dismissMedia() }
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(height: 60)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 18)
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
