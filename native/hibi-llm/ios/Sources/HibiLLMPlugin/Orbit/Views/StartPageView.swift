import SwiftUI

/// 新しいタブ（Comet / Perplexity のホームのように）：ワードマーク、うっすらした印、本棚のサイト。
/// 入力は下のバーから。
struct StartPageView: View {
    @Environment(AppModel.self) private var app
    @State private var showImport = false
    @State private var addingFavorite = false
    @State private var editingFavorite: SpeedDialItem?
    @State private var editingList = false

    var body: some View {
        let space = app.tabs.currentSpace
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Wordmark(text: space.isPrivate ? "private" : "orbit", muted: space.isPrivate)
                    // 開いたときのアニメーションが、このロゴの位置へ収まる
                    .background(GeometryReader { g in
                        Color.clear
                            .onAppear { app.wordmarkFrame = g.frame(in: .global) }
                            .onChange(of: g.frame(in: .global)) { app.wordmarkFrame = g.frame(in: .global) }
                    })
                    .onDisappear { app.wordmarkFrame = .zero }
                    // 開いたときのアニメーションのあいだは出さない（アニメーションのロゴがここへ収まり、終わったら入れかわる）
                    .opacity(app.introCover ? 0 : 1)
                Spacer()
                circleButton("eyeglasses", "プライベートタブ") { app.tabs.newTab(in: BrowserSpace.privateID) }
                circleButton("sidebar.left", "サイドバー") { app.showSidebar = true }
            }
            .padding(.top, 14)

            Spacer(minLength: 12)
            OrbView(size: 64, animating: app.assistant.isRunning)
                .opacity(0.28)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !space.isPrivate {
                        favorites
                            .padding(.bottom, 14)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 400)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 78) // 下に浮かぶバーの分
        .sheet(isPresented: $showImport) { BookmarkImportView().environment(app) }
        .sheet(isPresented: $addingFavorite) { FavoriteEditor().environment(app) }
        .sheet(item: $editingFavorite) { item in FavoriteEditor(editing: item).environment(app) }
        .sheet(isPresented: $editingList) { FavoritesListView().environment(app) }
    }

    // MARK: Favorites (Safari のお気に入りの代わり)

    private let favoriteColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    @ViewBuilder
    private var favorites: some View {
        let items = app.history.speedDial
        if items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("本棚").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "bookmark")
                        .foregroundStyle(Theme.accent)
                    Text("ページを開いて「…」の「本棚へ」を押すと、ここに並びます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                favoriteAction("plus", "URLを入力して追加") { addingFavorite = true }
            }
        } else {
            LazyVGrid(columns: favoriteColumns, spacing: 14) {
                ForEach(items) { item in
                    SiteTile(title: item.title, url: URL(string: item.url)) {
                        if let url = URL(string: item.url) { app.tabs.open(url) }
                    }
                    .contextMenu {
                        Button {
                            editingFavorite = item
                        } label: { Label("名前を変更", systemImage: "pencil") }
                        Button {
                            editingList = true
                        } label: { Label("並べ替え", systemImage: "arrow.up.arrow.down") }
                        Button(role: .destructive) {
                            app.history.removeFromSpeedDial(item)
                        } label: { Label("削除", systemImage: "trash") }
                    }
                }
                if true {
                    Button {
                        addingFavorite = true
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .frame(width: 54, height: 54)
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4])))
                            Text("追加").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            editingList = true
                        } label: { Label("並べ替え・削除", systemImage: "arrow.up.arrow.down") }
                        Button {
                            showImport = true
                        } label: { Label("ブックマークのファイルを読み込む", systemImage: "square.and.arrow.down") }
                    }
                }
            }
        }
    }

    private func favoriteAction(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .frame(height: 40)
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func circleButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .frame(width: 46, height: 46)
                .glass(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// サイトのアイコン（favicon が取れなければ頭文字）。
struct SiteTile: View {
    let title: String
    let url: URL?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                SiteIcon(url: url, size: 54)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}

struct SiteIcon: View {
    let url: URL?
    var size: CGFloat = 40

    private var letter: String {
        String(URLParser.displayHost(url).prefix(1)).uppercased()
    }

    private var iconURL: URL? {
        guard let url, let scheme = url.scheme, let host = url.host else { return nil }
        return URL(string: "\(scheme)://\(host)/apple-touch-icon.png")
    }

    var body: some View {
        AsyncImage(url: iconURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Text(letter.isEmpty ? "?" : letter)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26))
        .overlay(RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(Color.primary.opacity(0.08)))
    }
}
