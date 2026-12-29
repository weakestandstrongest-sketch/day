import SwiftUI
import UIKit

/// ドライブの地図の上に出す、ミュージックの板（地図を見たまま、曲を選んで聴ける）。
/// 鳴らしているのはミュージックと同じ MuPlayer なので、キューも ♡ も同じもの。
@MainActor
final class DriveMusicState: ObservableObject {
    enum Tab: String, CaseIterable { case queue, library, search
        var label: String { self == .queue ? "キュー" : self == .library ? "ライブラリ" : "検索" }
        var symbol: String { self == .queue ? "list.bullet" : self == .library ? "music.note.square.stack.fill" : "magnifyingglass" }
    }
    @Published var open = false
    /// 一覧を出しているか（nil は、曲と操作だけの低い板）
    @Published var tab: Tab?
    /// 板の場所（画面全体の座標）。ここの指だけを受ける
    var frame = CGRect.zero
    var moved: () -> Void = {}
    var full: () -> Void = {}
    static let low: CGFloat = 252
}

struct DriveMusic: View {
    @ObservedObject var s: DriveMusicState
    let player: MuPlayer
    @State private var pull: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let land = geo.size.width > geo.size.height
            let tall = land ? geo.size.height - 20 : min(max(420, geo.size.height * 0.6), geo.size.height - 14)
            let low = min(DriveMusicState.low, geo.size.height - 14), h = s.tab == nil ? low : tall
            if s.open {
                panel
                    .frame(height: max(low * 0.8, h - min(0, pull) * 0.35), alignment: .top)
                    .frame(maxWidth: land ? min(420, geo.size.width * 0.46) : 520)
                    .background { MuBackdrop(item: player.current, dim: 0.52) }
                    .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 6)
                    .background { GeometryReader { g in Color.clear.onChange(of: g.frame(in: .global), initial: true) { _, f in s.frame = f } } }
                    .offset(y: max(0, pull))
                    .padding(.horizontal, 12).padding(.bottom, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: land ? .bottomTrailing : .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(player)
        .environment(\.colorScheme, .dark)
        .tint(.white).foregroundStyle(.white)
    }

    private var panel: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Capsule().fill(.white.opacity(0.5)).frame(width: 38, height: 5)
                head
            }
            .padding(.top, 9).contentShape(Rectangle()).gesture(drag)
            if s.tab == nil {
                if player.current != nil { MuSlider().padding(.horizontal, 22).padding(.top, 6) }
                keys.frame(maxHeight: .infinity)
            }
            tabs.padding(.top, s.tab == nil ? 0 : 10).padding(.bottom, s.tab == nil ? 14 : 6)
            if let tab = s.tab {
                Group {
                    switch tab {
                    case .queue: DriveQueue()
                    case .library: DriveLibrary { s.full() }
                    case .search: DriveFind()
                    }
                }
                .frame(maxHeight: .infinity).transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = player.toast {
                Text(toast).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.78), in: Capsule()).padding(.horizontal, 20).padding(.bottom, 64).transition(.opacity).allowsHitTesting(false)
            }
        }
    }

    private var head: some View {
        HStack(spacing: 12) {
            MuArt(url: player.current?.art(300)).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.title ?? "曲を選んでください").font(.headline).lineLimit(1)
                if let c = player.current { Text(c.artist).font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if s.tab != nil, player.current != nil {
                small(player.playing ? "pause.fill" : "play.fill", player.playing ? "一時停止" : "再生") { player.toggle() }
                small("forward.fill", "次の曲") { player.next() }
            } else {
                if let c = player.current {
                    let on = player.isFavorite(c)
                    small(on ? "heart.fill" : "heart", on ? "高評価を取り消す" : "高く評価") { player.toggleFavorite(c) }
                }
                small("arrow.up.left.and.arrow.down.right", "ミュージックを画面いっぱいに開く") { s.full() }
            }
            small("chevron.down", s.tab == nil ? "閉じる" : "一覧をしまう") { back() }
        }
        .padding(.leading, 16).padding(.trailing, 8)
    }

    private var keys: some View {
        HStack(spacing: 0) {
            key("backward.fill", "前の曲", 27) { player.previous() }
            ZStack {
                if player.waiting && player.playing { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity) }
                else { key(player.playing ? "pause.fill" : "play.fill", player.playing ? "一時停止" : "再生", 38) { player.toggle() } }
            }
            key("forward.fill", "次の曲", 27) { player.next() }
        }
        .padding(.horizontal, 30).disabled(player.current == nil).opacity(player.current == nil ? 0.35 : 1)
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(DriveMusicState.Tab.allCases, id: \.self) { t in
                let on = s.tab == t
                Button { Haptic.tick(); go(on ? nil : t) } label: {
                    Label(t.label, systemImage: t.symbol).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? .black : .white).frame(maxWidth: .infinity).frame(height: 44)
                        .background(on ? Color.white.opacity(0.92) : .white.opacity(0.14), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(MuPress()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
    }

    private func small(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 42, height: 48).contentShape(Rectangle()) }
            .buttonStyle(MuPress()).accessibilityLabel(label)
    }
    private func key(_ symbol: String, _ label: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: size)).contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity).frame(height: 60).contentShape(Rectangle()) }
            .buttonStyle(MuPress()).accessibilityLabel(label)
    }

    private func go(_ t: DriveMusicState.Tab?) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(MuLook.spring) { s.tab = t; pull = 0 }
        s.moved()
    }
    private func back() { if s.tab != nil { go(nil) } else { close() } }
    private func close() { withAnimation(MuLook.spring) { s.open = false; pull = 0 }; s.moved() }

    /// 上のつまみ：下へ引くと、一覧をしまう・閉じる。上へ引くと、キューが出る
    private var drag: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { v in pull = v.translation.height < 0 && s.tab != nil ? v.translation.height * 0.15 : v.translation.height }
            .onEnded { v in
                let far = v.predictedEndTranslation.height
                if far > 110 { Haptic.tap(); back() } else if far < -80, s.tab == nil { Haptic.tap(); go(.queue) } else { withAnimation(MuLook.spring) { pull = 0 } }
            }
    }
}

/// 1行：押すとすぐ鳴る（運転の合間に押しやすいよう、大きめ）
private struct DriveSong: View {
    @Environment(MuPlayer.self) private var player
    var item: MuItem?
    var symbol = ""
    var title = ""
    var line = ""
    var faint = false
    let action: () -> Void
    var body: some View {
        let on = item != nil && item?.kind == "song" && player.current?.id == item?.id
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 13) {
                if let item {
                    MuArt(url: item.art(160), round: item.kind == "artist")
                        .overlay { if on { ZStack { Color.black.opacity(0.5); Image(systemName: "waveform").font(.system(size: 18, weight: .semibold)).symbolEffect(.variableColor.iterative, isActive: player.playing) } } }
                        .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: item.kind == "artist" ? 24 : 9, style: .continuous))
                } else {
                    Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).frame(width: 48, height: 48).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item?.title ?? title).font(.system(size: 17, weight: on ? .bold : .medium)).lineLimit(1)
                    let sub = item?.line ?? line
                    if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if let item, item.kind != "song" { Image(systemName: "play.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.6)) }
            }
            .padding(.horizontal, 16).frame(height: 62).opacity(faint ? 0.55 : 1).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// これからの曲。いまの曲から見せる（前の曲は、上へ戻すと出る）
private struct DriveQueue: View {
    @Environment(MuPlayer.self) private var player
    var body: some View {
        if player.queue.isEmpty {
            DriveNote("まだ曲がありません。ライブラリか検索から選べます。")
        } else {
            ScrollViewReader { see in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(player.queue) { e in
                            let i = player.queue.firstIndex { $0.id == e.id } ?? 0
                            DriveSong(item: e.item, faint: i < player.index) { if i == player.index { player.toggle() } else { player.jump(to: i) } }.id(e.id)
                        }
                    }
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
                .task { try? await Task.sleep(for: .milliseconds(60)); show(see) }
                .onChange(of: player.index) { withAnimation(.snappy) { show(see) } }
            }
        }
    }
    private func show(_ see: ScrollViewProxy) { if player.queue.indices.contains(player.index) { see.scrollTo(player.queue[player.index].id, anchor: .top) } }
}

/// 高く評価した曲・履歴・自分のプレイリスト。押すと、開かずにそのまま鳴る
private struct DriveLibrary: View {
    @Environment(MuPlayer.self) private var player
    @State private var loader = MuLoader()
    let full: () -> Void
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                DriveSong(symbol: "heart.fill", title: "高く評価した曲") {
                    let own = player.favorites.filter { $0.kind == "song" }
                    if player.signedIn { player.play(list: MuItem(kind: "playlist", id: "VLLM", title: "高く評価した曲", playlist: "LM")) }
                    else if own.isEmpty { player.say("♡ を押した曲が、ここに入ります") } else { player.play(own, source: "高く評価した曲") }
                }
                if !player.history.isEmpty { DriveSong(symbol: "clock.arrow.circlepath", title: "最近聴いた曲") { player.play(player.history, source: "履歴") } }
                if player.signedIn {
                    ForEach(lists) { p in DriveSong(item: p) { player.play(list: p) } }
                    if loader.page == nil { if let why = loader.problem { DriveNote(why) } else { ProgressView().tint(.white).padding(.top, 20) } }
                    else if more { DriveSong(symbol: "ellipsis", title: "続きを見る") { Task { await loader.more(player) } } }
                } else {
                    DriveSong(symbol: "person.crop.circle.badge.plus", title: "ログインすると、プレイリストも出ます", line: "ミュージックを開きます", action: full)
                }
            }
            .padding(.bottom, 14)
        }
        .scrollIndicators(.hidden)
        .task(id: player.signedIn) {
            if !player.signedIn { try? await player.engine.open() } // ログインしているかは、ページを開くとわかる
            if player.signedIn { await loader.load { try await player.page("FEmusic_liked_playlists") } }
        }
    }
    private var more: Bool { loader.page.map { !$0.cont.isEmpty || $0.shelves.contains { !($0.cont ?? "").isEmpty } } ?? false }
    private var lists: [MuItem] {
        var seen = Set<String>()
        return (loader.page?.shelves ?? []).flatMap(\.items).compactMap { i in
            guard i.id != "VLLM", let p = i.ready, seen.insert(p.id).inserted else { return nil }
            return p
        }
    }
}

private struct DriveFind: View {
    @Environment(MuPlayer.self) private var player
    @State private var text = ""
    @State private var shown = ""
    @State private var loader = MuLoader()
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
                TextField("", text: $text, prompt: Text("アーティスト、曲、アルバムなど").foregroundStyle(.white.opacity(0.5))).focused($typing).submitLabel(.search)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).onSubmit { go(text) }
                if !text.isEmpty { Button { text = ""; shown = ""; typing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)).frame(width: 36, height: 44) }.accessibilityLabel("消す") }
            }
            .padding(.leading, 16).padding(.trailing, 6).frame(height: 46).background(.white.opacity(0.14), in: Capsule()).padding(.horizontal, 14)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if shown.isEmpty || typing {
                        ForEach(player.searches, id: \.self) { w in DriveSong(symbol: "clock", title: w) { go(w) } }
                    } else if let page = loader.page {
                        let found = page.shelves.flatMap(\.items).compactMap { $0.kind == "song" ? $0 : $0.ready }
                        ForEach(Array(found.prefix(40).enumerated()), id: \.offset) { _, i in DriveSong(item: i) { play(i) } }
                        if found.isEmpty { DriveNote("見つかりませんでした") }
                    } else if let why = loader.problem { DriveNote(why) } else { ProgressView().tint(.white).padding(.top, 30) }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
    }

    private func go(_ word: String) {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        text = w; shown = w; typing = false; player.remember(w)
        let l = MuLoader(); loader = l
        Task { await l.load { try await player.search(w) } }
    }
    private func play(_ i: MuItem) { if i.kind == "song" { player.play(i, source: "検索") } else { player.play(list: i) } }
}

private struct DriveNote: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center).padding(28).frame(maxWidth: .infinity) }
}

private extension MuItem {
    /// 開かずに鳴らせる形（プレイリストの番号がわかるもの）
    var ready: MuItem? {
        guard ["playlist", "album", "artist", "mix"].contains(kind) else { return nil }
        if !playlist.isEmpty { return self }
        guard kind == "playlist", id.hasPrefix("VL"), id.count > 2 else { return nil }
        var x = self; x.playlist = String(id.dropFirst(2)); return x
    }
}
