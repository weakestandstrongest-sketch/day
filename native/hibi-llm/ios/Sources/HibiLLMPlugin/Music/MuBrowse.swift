import SwiftUI

/// 画面を読み込んで、下まで来たら続きを足していく
@MainActor
@Observable
final class MuLoader {
    var page: MuPage?
    var problem: String?
    private(set) var busy = false

    func load(force: Bool = false, _ get: () async throws -> MuPage) async {
        guard force || page == nil, !busy else { return }
        busy = true; problem = nil; defer { busy = false }
        do { page = try await get() } catch is CancellationError {} catch { if page == nil { problem = error.localizedDescription } }
    }

    /// 棚の続き、または一覧の続き
    func more(_ player: MuPlayer, search: Bool = false) async {
        guard !busy, let now = page else { return }
        let rows = now.shelves.last(where: { !($0.cont ?? "").isEmpty && ["rows", "grid"].contains($0.style) })
        let cont = rows?.cont ?? now.cont
        guard !cont.isEmpty else { return }
        busy = true; defer { busy = false }
        guard let next = try? await player.more(cont, search: search) else {
            if let rows, let i = page?.shelves.firstIndex(where: { $0.id == rows.id }) { page?.shelves[i].cont = nil } else { page?.cont = "" }
            return
        }
        if let rows, let i = page?.shelves.firstIndex(where: { $0.id == rows.id }) {
            page?.shelves[i].items += next.shelves.flatMap(\.items)
            page?.shelves[i].cont = next.shelves.first?.cont
        } else {
            page?.shelves += next.shelves; page?.cont = next.cont == cont ? "" : next.cont
        }
    }
}

struct MuWaiting: View {
    let loader: MuLoader
    let retry: () -> Void
    var body: some View {
        if let problem = loader.problem {
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                Text(problem).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("もう一度", action: retry).buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity).padding(.top, 140).padding(.horizontal, 30)
        } else if loader.page == nil { ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 180) }
    }
}

// MARK: 棚

struct MuShelfView: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    let shelf: MuShelf
    var big = false
    var source = ""
    /// 押した曲から始めて、あとはおすすめの曲を続ける（アーティストの「トップソング」）
    var radio = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !shelf.title.isEmpty { title }
            switch shelf.style {
            case "columns": columns
            case "moods": moods
            case "grid": grid
            case "rows", "top": LazyVStack(spacing: 0) { ForEach(Array(shelf.items.enumerated()), id: \.offset) { i, item in MuRow(item: item) { tap(item, i) } } }.padding(.horizontal, MuLook.edge)
            default: cards
            }
        }
    }

    @ViewBuilder private var title: some View {
        let head = VStack(alignment: .leading, spacing: 1) {
            if !shelf.sub.isEmpty { Text(shelf.sub).font(.footnote).foregroundStyle(.secondary) }
            HStack(spacing: 5) {
                Text(shelf.title).font(.title2.bold()).lineLimit(1)
                if shelf.more != nil { Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary) }
            }
        }
        Group {
            if let more = shelf.more { Button { nav.go(.page(id: more.id, params: more.params, title: shelf.title)) } label: { head.contentShape(Rectangle()) }.buttonStyle(.plain) } else { head }
        }
        .padding(.horizontal, MuLook.edge)
        .accessibilityAddTraits(.isHeader)
    }

    private func tap(_ item: MuItem, _ i: Int) {
        guard item.kind == "song" else { return item.kind == "mix" ? player.play(list: item) : nav.go(.item(item)) }
        if radio { player.play(item, source: source) } else if source.isEmpty { player.play(item, source: shelf.title.isEmpty ? "検索" : shelf.title) } else { player.play(shelf.items, from: i, source: source) }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(shelf.items.enumerated()), id: \.offset) { i, item in
                    Button { Haptic.tap(); tap(item, i) } label: { if big { MuBigCard(item: item, width: 262) } else { MuCard(item: item) } }
                        .buttonStyle(MuPress())
                        .contextMenu { MuMenu(item: item) }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, MuLook.edge, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    /// 4曲ずつの列を、横に送る
    private var columns: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(Array(stride(from: 0, to: shelf.items.count, by: 4)), id: \.self) { start in
                    VStack(spacing: 0) {
                        ForEach(start..<min(start + 4, shelf.items.count), id: \.self) { i in MuRow(item: shelf.items[i]) { tap(shelf.items[i], i) } }
                    }
                    .containerRelativeFrame(.horizontal) { w, _ in w - 24 }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, MuLook.edge, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], alignment: .leading, spacing: 20) {
            ForEach(Array(shelf.items.enumerated()), id: \.offset) { i, item in
                Button { Haptic.tap(); tap(item, i) } label: { MuGridCard(item: item) }.buttonStyle(MuPress()).contextMenu { MuMenu(item: item) }
            }
        }
        .padding(.horizontal, MuLook.edge)
    }

    private var moods: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                let c = Color(hex6: item.color.flatMap { $0 == 0 ? nil : $0 } ?? 0x4A4A52)
                Button { Haptic.tap(); nav.go(.page(id: item.id, params: item.params, title: item.title)) } label: {
                    Text(item.title).font(.subheadline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 76, alignment: .bottomLeading).padding(12)
                        .background(LinearGradient(colors: [c.opacity(0.95), c.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(MuPress())
            }
        }
        .padding(.horizontal, MuLook.edge)
    }
}

/// 幅いっぱいに広がるカード（格子で並べるとき）
struct MuGridCard: View {
    let item: MuItem
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { MuArt(url: item.art(400), round: item.kind == "artist") }
                .clipShape(RoundedRectangle(cornerRadius: item.kind == "artist" ? 300 : 12, style: .continuous))
                .padding(.bottom, 4)
            Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
            HStack(spacing: 4) { MuHeart(item: item); Text(item.sub.isEmpty ? item.artist : item.sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .contentShape(Rectangle())
    }
}

extension Color { init(hex6 v: Int) { self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) } }

// MARK: ホーム・見つける

struct MuHomeView: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    @State private var loader = MuLoader()
    @State private var chip = ""

    var body: some View {
        MuScroll(title: "ホーム", trailing: { MuAccountButton() }) {
            VStack(alignment: .leading, spacing: 34) {
                if let page = loader.page {
                    if !page.chips.isEmpty { chips(page.chips) }
                    if chip.isEmpty, player.history.count >= 3 { dial }
                    // 最初のカードの棚は、大きく見せる
                    let first = page.shelves.firstIndex { $0.style == "cards" && $0.items.first?.wide == false }
                    ForEach(Array(page.shelves.enumerated()), id: \.element.id) { i, shelf in MuShelfView(shelf: shelf, big: i == first) }
                    if !page.cont.isEmpty { ProgressView().frame(maxWidth: .infinity).task(id: page.shelves.count) { await loader.more(player) } }
                } else { MuWaiting(loader: loader) { Task { await load(true) } } }
            }
        }
        .task(id: player.signedIn) { await load(loader.page != nil) }
        .refreshable { await load(true) }
    }

    private func load(_ force: Bool) async { await loader.load(force: force) { try await player.page("FEmusic_home", chip) } }

    private func chips(_ list: [MuPage.Chip]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(list, id: \.title) { c in
                    let on = chip == c.params && !chip.isEmpty
                    Button(c.title) { Haptic.tick(); chip = on ? "" : c.params; Task { await load(true) } }
                        .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
                        .foregroundStyle(on ? .black : .white).background(on ? Color.white : Color.white.opacity(0.1), in: Capsule()).buttonStyle(.plain)
                }
            }
        }
        .contentMargins(.horizontal, MuLook.edge, for: .scrollContent).scrollIndicators(.hidden)
    }

    /// スピードダイヤル：最近聴いた9曲
    private var dial: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("スピードダイヤル").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(player.history.prefix(player.history.count >= 9 ? 9 : player.history.count >= 6 ? 6 : 3)) { song in
                    Button { Haptic.tap(); player.play(song, source: "スピードダイヤル") } label: {
                        Color.clear.aspectRatio(1, contentMode: .fit).overlay { MuArt(url: song.art(300)) }
                            .overlay(alignment: .bottomLeading) {
                                Text(song.title).font(.caption.weight(.semibold)).lineLimit(1).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(MuPress()).contextMenu { MuMenu(item: song) }
                }
            }
        }
        .padding(.horizontal, MuLook.edge)
    }
}

struct MuExploreView: View {
    @Environment(MuPlayer.self) private var player
    @State private var loader = MuLoader()
    var body: some View {
        MuScroll(title: "見つける", trailing: { MuAccountButton() }) {
            VStack(alignment: .leading, spacing: 34) {
                if let page = loader.page {
                    ForEach(page.shelves) { shelf in MuShelfView(shelf: shelf) }
                } else { MuWaiting(loader: loader) { Task { await load(true) } } }
            }
        }
        .task { await load(false) }
        .refreshable { await load(true) }
    }
    private func load(_ force: Bool) async { await loader.load(force: force) { try await player.page("FEmusic_explore") } }
}

/// ほかの一覧（棚の「もっと見る」・ムード・ライブラリの中身）
struct MuListPage: View {
    @Environment(MuPlayer.self) private var player
    let id: String
    let params: String
    let title: String
    @State private var loader = MuLoader()
    var body: some View {
        MuScroll(title: title, small: true) {
            LazyVStack(alignment: .leading, spacing: 30) {
                if let page = loader.page {
                    ForEach(page.shelves) { MuShelfView(shelf: $0, source: title) }
                    if page.shelves.isEmpty { Text("まだ何もありません").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 120) }
                    MuMoreFoot(loader: loader)
                } else { MuWaiting(loader: loader) { Task { await load(true) } } }
            }
        }
        .task { await load(false) }
    }
    private func load(_ force: Bool) async { await loader.load(force: force) { try await player.page(id, params) } }
}

/// 下まで来たら続きを読む
struct MuMoreFoot: View {
    @Environment(MuPlayer.self) private var player
    let loader: MuLoader
    var search = false
    var body: some View {
        if let page = loader.page, !page.cont.isEmpty || page.shelves.contains(where: { !($0.cont ?? "").isEmpty && ["rows", "grid"].contains($0.style) }) {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
                .task(id: page.shelves.reduce(0) { $0 + $1.items.count }) { await loader.more(player, search: search) }
        }
    }
}

/// 大きな見出しのある、縦に読む画面。読み進めると下のバーが小さくなる
struct MuScroll<Trailing: View, Content: View>: View {
    @Environment(MuNav.self) private var nav
    let title: String
    var small = false
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    init(title: String, small: Bool = false, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.small = small; self.trailing = trailing; self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text(title).font(small ? .title.bold() : .largeTitle.bold()).accessibilityAddTraits(.isHeader); Spacer(); trailing() }
                    .padding(.horizontal, MuLook.edge).padding(.top, small ? 0 : 12)
                content()
            }
            .padding(.bottom, MuLook.foot)
        }
        .scrollIndicators(.hidden)
        .modifier(MuShrink())
        .toolbar(small ? .visible : .hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .overlay(alignment: .top) { // 時計の下に、流れてきた文字が重ならないように
            GeometryReader { geo in
                MuVeil()
                    .frame(height: geo.safeAreaInsets.top + 10).ignoresSafeArea(edges: .top)
            }
            .allowsHitTesting(false)
        }
        .background(MuGround())
    }
}

/// スクロールの向きで、下のバーを小さく・大きくする
struct MuShrink: ViewModifier {
    @Environment(MuNav.self) private var nav
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                let d = new - old
                if new < 40 { if nav.small { withAnimation(MuLook.spring) { nav.small = false } } } else if d > 6, !nav.small { withAnimation(MuLook.spring) { nav.small = true } } else if d < -9, nav.small { withAnimation(MuLook.spring) { nav.small = false } }
            }
        } else { content }
    }
}

struct MuAccountButton: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    var body: some View {
        Button { Haptic.tap(); nav.showAccount = true } label: {
            Group { if player.accountArt.isEmpty { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.white.opacity(0.55)) } else { MuArt(url: URL(string: player.accountArt), round: true).clipShape(Circle()) } }
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.plain).accessibilityLabel("アカウント")
    }
}

// MARK: ライブラリ

struct MuLibraryView: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav

    var body: some View {
        MuScroll(title: "ライブラリ", trailing: { MuAccountButton() }) {
            VStack(alignment: .leading, spacing: 0) {
                row("heart.fill", "高く評価した曲") { nav.go(player.signedIn ? .item(MuItem(kind: "playlist", id: "VLLM", title: "高く評価した曲", playlist: "LM")) : .liked) }
                row("clock.arrow.circlepath", "履歴") { nav.go(.history) }
                row("opticaldisc.fill", "レコード棚") { player.wantsRecord = true; player.loadLyrics(); withAnimation(MuLook.spring) { player.showPlayer = true } }
                if player.signedIn {
                    row("music.note.list", "プレイリスト") { nav.go(.page(id: "FEmusic_liked_playlists", params: "", title: "プレイリスト")) }
                    row("music.mic", "アーティスト") { nav.go(.page(id: "FEmusic_library_corpus_track_artists", params: "", title: "アーティスト")) }
                    row("square.stack.fill", "アルバム") { nav.go(.page(id: "FEmusic_liked_albums", params: "", title: "アルバム")) }
                    row("music.note", "曲") { nav.go(.page(id: "FEmusic_liked_videos", params: "", title: "曲")) }
                } else {
                    Button { nav.showAccount = true } label: {
                        Label("YouTube にログインすると、プレイリストや登録したアーティストもここに出ます", systemImage: "person.crop.circle.badge.plus").font(.subheadline).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain).padding(MuLook.edge)
                }
                if !player.strays.isEmpty {
                    Button { Haptic.tap(); player.sendStrays() } label: {
                        Label("この iPhone だけで ♡ を付けた \(player.strays.count)曲を、「高く評価した曲」に入れる", systemImage: "heart.circle").font(.subheadline).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain).padding(MuLook.edge)
                }
                let kept = player.favorites.filter { $0.kind != "song" }
                if !kept.isEmpty { MuShelfView(shelf: MuShelf(title: "お気に入りのアルバム・アーティスト", items: kept, style: "grid")).padding(.top, 30) }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.title3).foregroundStyle(MuLook.accent).frame(width: 30)
                Text(title).font(.title3); Spacer(); Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .frame(height: 54).padding(.horizontal, MuLook.edge).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Color.white.opacity(0.08).frame(height: 0.5).padding(.leading, 66) }
        }
        .buttonStyle(.plain)
    }
}

/// 高く評価した曲（ログインしていないとき）・履歴（この iPhone に残しているもの）
struct MuLocalList: View {
    @Environment(MuPlayer.self) private var player
    let liked: Bool
    @State private var asks = false
    var body: some View {
        let songs = liked ? player.favorites.filter { $0.kind == "song" } : player.history, name = liked ? "高く評価した曲" : "履歴"
        MuScroll(title: name, small: true, trailing: { if !liked, !songs.isEmpty { Button("消去") { asks = true }.foregroundStyle(MuLook.accent) } }) {
            if songs.isEmpty {
                Text(liked ? "♡ を押した曲がここに入ります" : "まだ何も再生していません").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 120)
            } else {
                HStack(spacing: 12) {
                    MuWide(symbol: "play.fill", title: "再生") { player.play(songs, source: name) }
                    MuWide(symbol: "shuffle", title: "シャッフル") { player.play(songs, source: name, shuffle: true) }
                }
                .padding(.horizontal, MuLook.edge)
                LazyVStack(spacing: 0) { ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in MuRow(item: song) { player.play(songs, from: i, source: name) } } }.padding(.horizontal, MuLook.edge)
            }
        }
        .confirmationDialog("この iPhone の再生履歴を消しますか？", isPresented: $asks, titleVisibility: .visible) { Button("消去", role: .destructive) { player.clearHistory() } }
    }
}

struct MuWide: View {
    let symbol: String, title: String
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: { Label(title, systemImage: symbol).font(.headline).foregroundStyle(MuLook.accent).frame(maxWidth: .infinity).frame(height: 50).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(MuPress())
    }
}

// MARK: 検索

struct MuSearchView: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    @State private var text = ""
    @State private var shown = "" // 結果を出している言葉
    @State private var filter = ""
    @State private var chips: [MuPage.Chip] = []
    @State private var hints: [String] = []
    @State private var loader = MuLoader()
    @FocusState private var typing: Bool

    var body: some View {
        MuScroll(title: "検索") {
            field
            if shown.isEmpty || typing { suggestions } else { results }
        }
        .task(id: text) {
            guard typing, !text.isEmpty else { hints = []; return }
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { let got = await player.suggest(text); if !Task.isCancelled { hints = got } }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("アーティスト、曲、アルバムなど", text: $text).focused($typing).submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never).onSubmit { go(text) }
            if !text.isEmpty { Button { text = ""; shown = ""; typing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("消す") }
        }
        .padding(.horizontal, 14).frame(height: 46)
        .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, MuLook.edge)
    }

    @ViewBuilder private var suggestions: some View {
        let list = text.isEmpty ? player.searches : hints
        LazyVStack(alignment: .leading, spacing: 0) {
            if text.isEmpty, !list.isEmpty { HStack { Text("最近の検索").font(.title3.bold()); Spacer(); Button("消去") { player.forget(nil) }.foregroundStyle(MuLook.accent) }.padding(.bottom, 6) }
            ForEach(list, id: \.self) { word in
                Button { go(word) } label: {
                    HStack(spacing: 14) { Image(systemName: text.isEmpty ? "clock" : "magnifyingglass").foregroundStyle(.secondary); Text(word).lineLimit(1); Spacer() }.frame(height: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { if text.isEmpty { Button("履歴から消す", systemImage: "trash", role: .destructive) { player.forget(word) } } }
            }
            if text.isEmpty, list.isEmpty { Text("聴きたい曲やアーティストを検索できます").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 100) }
        }
        .padding(.horizontal, MuLook.edge)
    }

    @ViewBuilder private var results: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("すべて", "")
                ForEach(chips, id: \.title) { chip($0.title, $0.params) }
            }
        }
        .contentMargins(.horizontal, MuLook.edge, for: .scrollContent).scrollIndicators(.hidden)
        LazyVStack(alignment: .leading, spacing: 26) {
            if let page = loader.page {
                ForEach(Array(page.shelves.enumerated()), id: \.element.id) { _, shelf in
                    if shelf.style == "top", let first = shelf.items.first { top(first); if shelf.items.count > 1 { MuShelfView(shelf: MuShelf(items: Array(shelf.items.dropFirst()), style: "rows")) } } else { MuShelfView(shelf: shelf) }
                }
                if page.shelves.isEmpty { Text("見つかりませんでした").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 100) }
                MuMoreFoot(loader: loader, search: true)
            } else { MuWaiting(loader: loader) { go(shown) } }
        }
    }

    private func chip(_ title: String, _ params: String) -> some View {
        Button(title) { Haptic.tick(); filter = params; run() }
            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(filter == params ? .black : .white).background(filter == params ? Color.white : Color.white.opacity(0.1), in: Capsule()).buttonStyle(.plain)
    }

    /// いちばん合うもの
    private func top(_ item: MuItem) -> some View {
        Button { Haptic.tap(); item.kind == "song" ? player.play(item, source: "検索") : nav.go(.item(item)) } label: {
            HStack(spacing: 16) {
                MuArt(url: item.art(300), round: item.kind == "artist").frame(width: 92, height: 92).clipShape(RoundedRectangle(cornerRadius: item.kind == "artist" ? 46 : 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) { Text("トップの検索結果").font(.caption).foregroundStyle(.secondary); Text(item.title).font(.title3.bold()).lineLimit(2); Text(item.sub).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                Spacer(minLength: 0)
            }
            .padding(14).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).contextMenu { MuMenu(item: item) }.padding(.horizontal, MuLook.edge)
    }

    private func go(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespaces); guard !word.isEmpty else { return }
        typing = false; text = word; shown = word; filter = ""; chips = []; player.remember(word); run()
    }
    private func run() {
        loader = MuLoader(); let now = loader, word = shown, f = filter
        Task { await now.load { try await player.search(word, f) }; if f.isEmpty, now === loader, let page = now.page { chips = page.chips.filter { !$0.on && !$0.params.isEmpty } } }
    }
}
