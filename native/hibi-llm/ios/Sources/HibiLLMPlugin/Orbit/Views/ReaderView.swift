import SwiftUI

/// リーダー：本文だけを、読みやすい文字で
struct ReaderView: View {
    @Environment(AppModel.self) private var app
    let article: ReaderArticle
    @AppStorage("reader.size", store: OrbitEmbed.defaults) private var size = 18.0
    @AppStorage("reader.serif", store: OrbitEmbed.defaults) private var serif = true
    @AppStorage("reader.paper", store: OrbitEmbed.defaults) private var paper = 0

    private struct Paper { let name: String; let back: Color; let ink: Color; let dark: Bool }
    private static let papers = [
        Paper(name: "夜", back: Color(red: 0.07, green: 0.08, blue: 0.085), ink: Color(red: 0.88, green: 0.9, blue: 0.9), dark: true),
        Paper(name: "白", back: .white, ink: Color(red: 0.11, green: 0.12, blue: 0.13), dark: false),
        Paper(name: "紙", back: Color(red: 0.95, green: 0.92, blue: 0.85), ink: Color(red: 0.24, green: 0.2, blue: 0.15), dark: false),
    ]

    private func font(_ scale: CGFloat = 1, _ weight: Font.Weight = .regular) -> Font {
        serif ? .custom(weight == .regular ? "HiraMinProN-W3" : "HiraMinProN-W6", size: size * scale) : .system(size: size * scale, weight: weight)
    }

    var body: some View {
        let look = Self.papers[min(max(0, paper), Self.papers.count - 1)]
        ScrollView {
            LazyVStack(alignment: .leading, spacing: size * 1.15) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(article.title).font(font(1.5, .bold)).lineSpacing(size * 0.3)
                    Text([article.host, article.byline].filter { !$0.isEmpty }.joined(separator: " ・ ")).font(.subheadline).opacity(0.6)
                }
                .padding(.bottom, 6)
                ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in view(block) }
            }
            .textSelection(.enabled)
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 110)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(look.ink)
        .background(look.back.ignoresSafeArea())
        .overlay(alignment: .bottom) { controls }
        .environment(\.colorScheme, look.dark ? .dark : .light)
    }

    @ViewBuilder
    private func view(_ block: ReaderArticle.Block) -> some View {
        switch block.t {
        case "h": Text(block.v).font(font(1.2, .bold)).lineSpacing(size * 0.3).padding(.top, 8)
        case "li":
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("・").font(font())
                Text(block.v).font(font()).lineSpacing(size * 0.6)
            }
        case "quote":
            Text(block.v).font(font(0.96)).lineSpacing(size * 0.6).opacity(0.8)
                .padding(.leading, 16)
                .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 3) }
        case "pre":
            ScrollView(.horizontal) { Text(block.v).font(.system(size: size * 0.8, design: .monospaced)).padding(12) }
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        case "img":
            AsyncImage(url: URL(string: block.v)) { phase in
                if let image = phase.image { image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14)) }
            }
        default: Text(block.v).font(font()).lineSpacing(size * 0.7)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            round("xmark", "リーダーを閉じる") { app.reader = nil }
            HStack(spacing: 0) {
                key("textformat.size.smaller", "文字を小さく", size > 13) { size -= 1 }
                key("textformat.size.larger", "文字を大きく", size < 30) { size += 1 }
            }
            .glass(Capsule())
            Menu {
                Picker("書体", selection: $serif) {
                    Text("明朝").tag(true)
                    Text("ゴシック").tag(false)
                }
                Picker("地の色", selection: $paper) {
                    ForEach(Self.papers.indices, id: \.self) { Text(Self.papers[$0].name).tag($0) }
                }
            } label: {
                Image(systemName: "paintpalette").font(.system(size: 18, weight: .medium)).frame(width: 50, height: 50).glass(Circle())
            }
            .accessibilityLabel("書体と地の色")
            round("text.badge.star", "要約する") {
                app.reader = nil
                if let skill = app.skills.skill(named: "要約") ?? app.skills.skills.first { app.run(skill) }
            }
        }
        .tint(.primary)
        .padding(.bottom, 10)
    }

    private func key(_ symbol: String, _ label: String, _ enabled: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: { Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 54, height: 50).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).accessibilityLabel(label)
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 50, height: 50).glass(Circle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}
