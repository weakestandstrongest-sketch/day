import SwiftUI

/// 本棚：お気に入りのサイト。最後のタブのさらに先にある。
struct BookshelfView: View {
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var editing: SpeedDialItem?
    @State private var arranging = false

    var body: some View {
        let items = app.history.speedDial
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("本棚", systemImage: "books.vertical.fill").font(.title2.weight(.bold))
                Spacer()
                Menu {
                    Button { adding = true } label: { Label("URL を入れて足す", systemImage: "plus") }
                    Button { arranging = true } label: { Label("並べ替え・削除", systemImage: "arrow.up.arrow.down") }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 40, height: 40).glass(Circle())
                }
                .accessibilityLabel("本棚の編集")
            }
            if items.isEmpty {
                Text("ページを開いて「…」の「本棚へ」を押すと、ここに並びます。")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(items) { item in
                        Button {
                            Haptic.tap()
                            if let url = URL(string: item.url) { app.openFromShelf(url) }
                        } label: {
                            HStack(spacing: 14) {
                                SiteIcon(url: URL(string: item.url), size: 36)
                                Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .frame(height: 54)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editing = item } label: { Label("名前を変更", systemImage: "pencil") }
                            Button(role: .destructive) { app.history.removeFromSpeedDial(item) } label: { Label("本棚から外す", systemImage: "trash") }
                        }
                    }
                }
                .padding(.bottom, 90)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 14)
        .padding(.trailing, 18)
        .sheet(isPresented: $adding) { FavoriteEditor().environment(app) }
        .sheet(item: $editing) { FavoriteEditor(editing: $0).environment(app) }
        .sheet(isPresented: $arranging) { FavoritesListView().environment(app) }
    }
}
