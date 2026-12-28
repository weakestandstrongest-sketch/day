import SwiftUI

/// アルバム・プレイリスト・アーティストの画面
struct MuDetail: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    let item: MuItem
    @State private var loader = MuLoader()
    @State private var wholeText = false

    private var artist: Bool { item.kind == "artist" }
    private var page: MuPage? { loader.page }
    private var title: String { page.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? item.title }
    private var art: String { page.map(\.art).flatMap { $0.isEmpty ? nil : $0 } ?? item.art }
    /// お気に入りやメニューで使う、情報のそろったもの
    private var full: MuItem {
        var i = item; i.title = title; i.art = art
        if let page { if !page.playlist.isEmpty { i.playlist = page.playlist }; i.radio = page.radio; if !artist { i.artists = page.artists }; if i.sub.isEmpty { i.sub = page.sub } }
        return i
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if artist { hero } else { cover }
                buttons.padding(.top, artist ? 6 : 20).padding(.bottom, 26)
                if let page {
                    VStack(alignment: .leading, spacing: 30) {
                        ForEach(page.shelves) { shelf in
                            if shelf.style == "rows", !artist { tracks(shelf) } else { MuShelfView(shelf: shelf, source: shelf.style == "rows" ? title : "", radio: true) }
                        }
                        MuMoreFoot(loader: loader)
                        about(page)
                    }
                } else { MuWaiting(loader: loader) { Task { await load(true) } }.padding(.top, -100) }
            }
            .padding(.bottom, MuLook.foot)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .modifier(MuShrink())
        .background {
            ZStack(alignment: .top) {
                MuGround()
                // ジャケットの色が、上からうっすらにじむ
                MuBackdrop(item: MuItem(art: art), dim: artist ? 0.66 : 0.5).frame(height: 620).mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
            }
            .ignoresSafeArea()
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { MuMenu(item: full) } label: { Image(systemName: "ellipsis").foregroundStyle(Color.primary) }.accessibilityLabel("メニュー") } }
        .task { await load(false) }
        .onChange(of: player.removed) {
            guard let r = player.removed, item.id == "VL" + r.list || item.id == r.list, let shelves = page?.shelves else { return }
            withAnimation(.snappy) { for i in shelves.indices { loader.page?.shelves[i].items.removeAll { r.entry == nil ? $0.id == r.song : $0.entry == r.entry } } }
        }
    }

    private func load(_ force: Bool) async { await loader.load(force: force) { try await player.page(item.id, item.params) } }

    /// アーティスト：写真を上いっぱいに
    private var hero: some View {
        GeometryReader { geo in
            let pull = max(0, geo.frame(in: .scrollView).minY)
            MuArt(url: MuItem.art(art, 1080), round: true)
                .frame(width: geo.size.width, height: geo.size.height + pull)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).frame(height: 170) } // 白い写真でも、時計と上のボタンが見えるように
                .offset(y: -pull)
        }
        .frame(height: 460)
        .overlay(alignment: .bottom) {
            Text(title).font(.system(size: 42, weight: .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).shadow(color: .black.opacity(0.5), radius: 14)
                .padding(.horizontal, MuLook.edge).padding(.bottom, 16).accessibilityAddTraits(.isHeader)
        }
    }

    private var cover: some View {
        VStack(spacing: 6) {
            MuArt(url: MuItem.art(art, 720)).frame(width: 256, height: 256).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).shadow(color: .black.opacity(0.45), radius: 26, y: 14).padding(.bottom, 16)
            HStack(spacing: 6) { Text(title).font(.title2.bold()).multilineTextAlignment(.center); if page?.explicit == true { MuExplicit() } }
            if let page, !page.by.isEmpty {
                let by = page.artists.first { !$0.id.isEmpty }
                Button { if let by { nav.go(.item(MuItem(kind: "artist", id: by.id, title: by.name))) } } label: { Text(page.by).font(.title3).foregroundStyle(by == nil ? Color.white.opacity(0.7) : MuLook.accent) }.buttonStyle(.plain).disabled(by == nil)
            }
            Text(page?.sub ?? item.sub).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30).padding(.top, 118).frame(maxWidth: .infinity)
    }

    /// シャッフル・再生・お気に入り
    private var buttons: some View {
        HStack(spacing: 26) {
            MuCircle(symbol: "shuffle", label: "シャッフル", size: 56) { start(shuffle: true) }
            Button { Haptic.firm(); start(shuffle: false) } label: {
                Image(systemName: "play.fill").font(.system(size: 30)).foregroundStyle(.black).offset(x: 2).frame(width: 76, height: 76).background(.white, in: Circle())
            }
            .buttonStyle(MuPress()).accessibilityLabel("再生")
            MuCircle(symbol: player.isFavorite(full) ? "star.fill" : "star", label: "お気に入り", size: 56) { player.toggleFavorite(full) }
        }
        .frame(maxWidth: .infinity)
    }

    private func start(shuffle: Bool) {
        let songs = page?.songs ?? []
        // 続きのある長いプレイリストと、アーティストは、まとめて取り寄せる
        let partial = page?.shelves.contains { !($0.cont ?? "").isEmpty } ?? true
        if !full.playlist.isEmpty, artist || partial || songs.isEmpty { player.play(list: full, shuffle: shuffle) }
        else if !songs.isEmpty { player.play(songs, source: title, shuffle: shuffle) }
        else if !full.radio.isEmpty { player.radio(full) }
    }

    private func removal(_ song: MuItem) -> (() -> Void)? {
        guard page?.mine == true, let entry = song.entry, !entry.isEmpty else { return nil }
        return { Task { player.say(await player.remove(song, from: item.id, entry: entry) ?? "「\(title)」から外しました") } }
    }

    private func tracks(_ shelf: MuShelf) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(shelf.items.enumerated()), id: \.offset) { i, song in
                MuRow(item: song, number: item.kind == "album" ? i + 1 : nil, remove: removal(song)) { song.kind == "song" ? player.play(shelf.items, from: i, source: title) : nav.go(.item(song)) }
                    .overlay(alignment: .bottom) { Color.white.opacity(0.07).frame(height: 0.5).padding(.leading, item.kind == "album" ? 38 : 62) }
            }
        }
        .padding(.horizontal, MuLook.edge)
    }

    @ViewBuilder private func about(_ page: MuPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !page.sub2.isEmpty { Text(page.sub2).font(.footnote).foregroundStyle(.secondary) }
            if !page.desc.isEmpty {
                Text(page.desc).font(.footnote).foregroundStyle(.secondary).lineLimit(wholeText ? nil : 4)
                Button(wholeText ? "閉じる" : "もっと読む") { withAnimation { wholeText.toggle() } }.font(.footnote.bold()).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, MuLook.edge)
    }
}
