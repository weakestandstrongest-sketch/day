import SwiftUI

/// ブックマーク：最後のタブのさらに先にある。足すのは右下の＋から。
struct BookshelfView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: SpeedDialItem?
    @State private var arranging = false

    var body: some View {
        let items = app.history.speedDial
        VStack(alignment: .leading, spacing: 20) {
            // 押すと並べ替え
            Button { Haptic.tap(); arranging = true } label: {
                HStack(spacing: 11) {
                    Image(systemName: "bookmark.fill").font(.system(size: 17))
                    Text("ブックマーク").font(.body.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .frame(height: 44)
                .glass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("並べ替え・削除")
            if items.isEmpty {
                Text("ページを開いて「…」の「ブックマーク」を押すと、ここに並びます。")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(items) { item in
                        Button {
                            Haptic.tap()
                            if let url = URL(string: item.url) { app.openFromShelf(url) }
                        } label: {
                            HStack(spacing: 18) {
                                SiteIcon(url: URL(string: item.url), size: 26, border: false)
                                Text(item.title).font(.body).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 10)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editing = item } label: { Label("名前を変更", systemImage: "pencil") }
                            Button(role: .destructive) { app.history.removeFromSpeedDial(item) } label: { Label("ブックマークから外す", systemImage: "trash") }
                        }
                    }
                }
                .padding(.bottom, 90)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 14)
        .padding(.trailing, 18)
        .sheet(item: $editing) { FavoriteEditor(editing: $0).environment(app) }
        .sheet(isPresented: $arranging) { FavoritesListView().environment(app) }
    }
}
