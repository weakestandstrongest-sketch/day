import SwiftUI

/// 動画の絵：大きいものから順に試す
struct WaArt: View {
    let item: WaItem
    var small = false
    @State private var image: UIImage?
    var body: some View {
        Color.white.opacity(0.07)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .task(id: item.id) {
                let list = small && item.kind == "video" ? Array(item.arts.dropFirst()) : item.arts
                if let hit = list.lazy.compactMap({ MuImages.shared.ready($0) }).first(where: { $0.size.width * $0.scale > 130 }) { image = hit; return }
                image = nil
                for url in list {
                    guard let got = await MuImages.shared.load(url), !Task.isCancelled else { continue }
                    // 絵がないときは、120 の灰色の絵が返ってくる
                    if got.size.width * got.scale > 130 || item.kind == "channel" { withAnimation(.easeOut(duration: 0.2)) { image = got }; return }
                }
            }
            .accessibilityHidden(true)
    }
}

/// 絵の色だけをにじませた地（先にぼかしておいた小さな絵を広げる）
struct WaGlow: View {
    let item: WaItem
    @State private var image: UIImage?
    var body: some View {
        Color.black.overlay { if let image { Image(uiImage: image).resizable().interpolation(.high).scaledToFill().opacity(0.75).transition(.opacity) } }.clipped()
            .task(id: item.id) {
                guard let url = URL(string: "https://i.ytimg.com/vi/\(item.id)/mqdefault.jpg"), let got = await MuImages.shared.soft(url), !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) { image = got }
            }
            .accessibilityHidden(true)
    }
}

struct WaFace: View {
    let url: String
    var size: CGFloat = 36
    var body: some View { MuArt(url: URL(string: url), round: true, symbol: false).frame(width: size, height: size).clipShape(Circle()) }
}

/// 動画：映画の配信サービスのように、大きな1本と横に並ぶ列
struct WaVideos: View {
    @Environment(WaModel.self) private var model
    @State private var genre = WaGenre.all
    @State private var asking = false
    @State private var text = ""
    // 並べ替え：つかんでいるボタンと、その位置
    @State private var held: WaGenre?
    @State private var heldX: CGFloat = 0
    @State private var heldFrom: CGFloat = 0
    @State private var grab: CGFloat = 0
    @State private var carried = false
    @State private var movedAt = Date.distantPast
    @State private var spots: [String: CGRect] = [:]
    @State private var leaving: WaGenre?
    @State private var letGo = Date.distantPast

    var body: some View {
        ScrollViewReader { top in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("top")
                    if genre == .all { WaFront(pick: choose) } else { WaGenrePage(genre: genre).id(genre) }
                }
                .padding(.bottom, 170)
            }
            .refreshable { await model.loadHome(force: true) }
            .ignoresSafeArea(edges: .top)
            .onChange(of: genre) { top.scrollTo("top", anchor: .top) }
        }
        .overlay(alignment: .top) {
            // 流れてきた絵が、時刻やジャンルのボタンと重ならないように、上のふちを暗くする
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.6), location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 70).ignoresSafeArea(edges: .top).allowsHitTesting(false)
        }
        .overlay(alignment: .top) { chips }
        .scrollIndicators(.hidden)
        .task { await model.loadHome() }
        .alert("ジャンルを足す", isPresented: $asking) {
            TextField("例：阪神、ギター、カフェ", text: $text)
            Button("足す") { if let g = model.addGenre(text) { choose(g) }; text = "" }
            Button("キャンセル", role: .cancel) { text = "" }
        } message: { Text("その言葉で見つかった動画が並びます。長く押して離すと外せます。長く押したまま動かすと、並べ替えられます。") }
    }

    private func choose(_ g: WaGenre) { withAnimation(MuLook.spring) { genre = g } }

    private var chips: some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.genres) { g in
                        let on = g == genre
                        Button { if held == nil, letGo.timeIntervalSinceNow < -0.4 { Haptic.tick(); choose(g) } } label: { chip(g) }
                            .buttonStyle(.plain).glass(Capsule(), interactive: true).accessibilityAddTraits(on ? .isSelected : [])
                            .opacity(held == g ? 0 : 1)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("chips")) } action: { spots[g.id] = $0 }
                            .modifier(WaChipActions(genre: g, drop: drop))
                            .id(g.id)
                    }
                    Button { Haptic.tap(); asking = true } label: { Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 42).contentShape(Circle()) }
                        .buttonStyle(.plain).glass(Circle(), interactive: true).accessibilityLabel("ジャンルを足す")
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                .overlay(alignment: .topLeading) { // つかんでいるボタン
                    if let held { chip(held).background(.white.opacity(held == genre ? 1 : 0.22), in: Capsule()).glass(Capsule()).scaleEffect(1.1).shadow(color: .black.opacity(0.4), radius: 10, y: 4).position(x: heldX, y: 27).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .background { WaCarry(begin: lift, move: carry, end: settle) }
                .coordinateSpace(.named("chips"))
            }
            .scrollIndicators(.hidden)
            .onChange(of: genre) { withAnimation { bar.scrollTo(genre.id, anchor: .center) } }
        }
        .confirmationDialog(leaving.map { "「\($0.title)」を外しますか？" } ?? "", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, titleVisibility: .visible, presenting: leaving) { g in
            Button("外す", role: .destructive) { drop(g) }
        }
    }

    private func chip(_ g: WaGenre) -> some View {
        let on = g == genre
        return Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, 17).frame(height: 42).background { if on { Capsule().fill(.white) } }.contentShape(Capsule())
    }
    private func drop(_ g: WaGenre) { if genre == g { genre = .all }; model.dropGenre(g) }

    // 長押しして、左右に並べ替える（「すべて」は動かない）
    private func lift(_ at: CGPoint) -> Bool {
        guard let g = model.genres.first(where: { $0 != .all && spots[$0.id]?.insetBy(dx: -4, dy: -8).contains(at) == true }), let spot = spots[g.id] else { return false }
        Haptic.firm()
        grab = at.x - spot.midX; heldFrom = at.x; carried = false; heldX = spot.midX
        withAnimation(.easeOut(duration: 0.12)) { held = g }
        return true
    }
    private func carry(_ x: CGFloat) {
        guard let held else { return }
        heldX = x - grab
        if abs(x - heldFrom) > 8 { carried = true }
        let all = model.genres
        guard let i = all.firstIndex(of: held) else { return }
        // となりのボタンのまんなかを越えたら、入れ替わる
        let other: WaGenre? = i + 1 < all.count && heldX > (spots[all[i + 1].id]?.midX ?? .infinity) ? all[i + 1] : i > 1 && heldX < (spots[all[i - 1].id]?.midX ?? -.infinity) ? all[i - 1] : nil
        guard let other, movedAt.timeIntervalSinceNow < -0.06 else { return } // 入れ替わったあとの位置が届くまで待つ
        movedAt = Date(); Haptic.tick()
        withAnimation(MuLook.spring) { model.moveGenre(held.id, to: other.id) }
    }
    private func settle() {
        guard let g = held else { return }
        letGo = Date()
        if !carried, g.mine { leaving = g } // 動かさずに離した：自分で足したものは外せる
        withAnimation(.easeOut(duration: 0.16)) { heldX = spots[g.id]?.midX ?? heldX } completion: { if held == g { held = nil } }
    }
}

/// 読み上げで使う人のための、並べ替えと外す操作
private struct WaChipActions: ViewModifier {
    @Environment(WaModel.self) private var model
    let genre: WaGenre
    let drop: (WaGenre) -> Void

    func body(content: Content) -> some View {
        if genre == .all { content } else {
            content
                .accessibilityAction(named: "左へ動かす") { step(-1) }
                .accessibilityAction(named: "右へ動かす") { step(1) }
                .accessibilityActions { if genre.mine { Button("外す") { drop(genre) } } }
        }
    }

    private func step(_ d: Int) {
        let all = model.genres
        guard let i = all.firstIndex(of: genre), i + d > 0, i + d < all.count else { return }
        withAnimation(MuLook.spring) { model.moveGenre(genre.id, to: all[i + d].id) }
    }
}

/// 横にめくれる列の中で、長押しからそのまま指の動きを受け取る。つかんだあとは、めくる動き・ボタンの押しは起きない。はしに寄せると列が流れる
private struct WaCarry: UIViewRepresentable {
    let begin: (CGPoint) -> Bool
    let move: (CGFloat) -> Void
    let end: () -> Void

    func makeUIView(context: Context) -> Hands { Hands() }
    func updateUIView(_ v: Hands, context: Context) { v.begin = begin; v.move = move; v.end = end }

    final class Hands: UIView, UIGestureRecognizerDelegate {
        var begin: ((CGPoint) -> Bool)?
        var move: ((CGFloat) -> Void)?
        var end: (() -> Void)?
        private weak var row: UIScrollView?
        private lazy var press: UILongPressGestureRecognizer = {
            let g = UILongPressGestureRecognizer(target: self, action: #selector(pressed)); g.minimumPressDuration = 0.35; g.delegate = self; return g
        }()
        private var link: CADisplayLink?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            press.view?.removeGestureRecognizer(press); link?.invalidate(); link = nil; row = nil
            guard window != nil else { return }
            var v = superview
            while let now = v, !(now is UIScrollView) { v = now.superview }
            row = v as? UIScrollView
            row?.addGestureRecognizer(press)
        }

        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { g !== press || begin?(press.location(in: self)) == true }
        /// ボタン（SwiftUI）が先に指を受け取っていても、長押しは始まる
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

        @objc private func pressed() {
            switch press.state {
            case .began:
                row?.panGestureRecognizer.isEnabled = false // つかんでいるあいだは、列をめくらない
                let l = CADisplayLink(target: self, selector: #selector(flow)); l.add(to: .main, forMode: .common); link = l
            case .changed: move?(press.location(in: self).x)
            case .ended, .cancelled, .failed: link?.invalidate(); link = nil; row?.panGestureRecognizer.isEnabled = true; end?()
            default: break
            }
        }

        @objc private func flow() {
            guard let row else { return }
            let x = press.location(in: row).x - row.contentOffset.x, w = row.bounds.width, side: CGFloat = 46
            let pull = x < side ? (x - side) / side : x > w - side ? (x - w + side) / side : 0
            let most = max(0, row.contentSize.width - w), to = min(most, max(0, row.contentOffset.x + max(-1, min(1, pull)) * 9))
            guard pull != 0, to != row.contentOffset.x else { return }
            row.contentOffset.x = to
            move?(press.location(in: self).x)
        }
    }
}

/// 「すべて」
private struct WaFront: View {
    @Environment(WaModel.self) private var model
    let pick: (WaGenre) -> Void
    /// おすすめがもらえないとき（ログインなしなど）は、最初のジャンルの1本を大きく出す
    private var first: WaGenre { model.genres.dropFirst().first ?? WaGenre(title: "音楽") }

    var body: some View {
        let feed = model.home.videos, lead = feed.first ?? model.rows[first.id]?.videos.first
        if model.homeState != "ok", !model.homeState.isEmpty {
            WaTrouble(text: model.homeState) { Task { await model.loadHome(force: true) } }
        } else {
            WaHero(item: lead)
            if !model.going.isEmpty { WaRow(title: "続きを見る", items: model.going.map(\.item), going: true) }
            if feed.count > 1 { WaRow(title: "あなたへ", items: Array(feed.dropFirst().prefix(12))) }
            if !model.later.isEmpty { WaRow(title: "あとで見る", items: model.later) }
            if !model.hideShorts { shorts }
            if let subs = model.rows["subs"]?.videos, !subs.isEmpty { WaRow(title: "登録チャンネルの新作", items: Array(subs.prefix(20))) }
            if model.homeState == "ok" {
                ForEach(model.genres.dropFirst().prefix(8)) { g in WaGenreRow(genre: g, skip: feed.isEmpty && g == first ? lead?.id : nil) { pick(g) } }
                if feed.count > 13 {
                    WaTitle(text: "もっと見る")
                    WaList(items: Array(feed.dropFirst(13)))
                    WaMore(id: model.home.cont) { await model.more("home") }
                }
            }
            Color.clear.frame(height: 0).task(id: model.homeState) { if model.homeState == "ok", feed.isEmpty { await model.loadGenre(first) } }
        }
    }

    @ViewBuilder private var shorts: some View {
        let list = model.home.shorts.isEmpty ? model.shorts : model.home.shorts
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .lastTextBaseline) {
                    WaTitle(text: "ショート")
                    Spacer()
                    Menu { Button("ショートを隠す", systemImage: "eye.slash") { withAnimation(MuLook.spring) { model.hideShorts = true }; model.say("ショートを隠しました。検索の画面の、右上の人のマークから戻せます") } } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(.secondary).frame(width: 44, height: 30).contentShape(Rectangle()) }
                        .padding(.trailing, 10).accessibilityLabel("ショートのメニュー")
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(list.prefix(20)) { s in
                            Button { Haptic.tap(); model.openShort(s) } label: {
                                WaArt(item: s).frame(width: 132, height: 234)
                                    .overlay(alignment: .bottomLeading) {
                                        Text(s.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(MuPress()).accessibilityLabel(s.title.isEmpty ? "ショート" : s.title)
                            .onAppear { if s.title.isEmpty { model.fillShort(s.id) } }
                        }
                    }
                    .padding(.horizontal, MuLook.edge)
                }
                .scrollIndicators(.hidden)
            }
        }
        Color.clear.frame(height: 0).task(id: model.homeState) { if model.homeState == "ok", model.home.shorts.isEmpty, model.shorts.isEmpty { await model.loadShorts() } }
    }
}

private struct WaGenreRow: View {
    @Environment(WaModel.self) private var model
    let genre: WaGenre
    var skip: String?
    let open: () -> Void
    var body: some View {
        let list = (model.rows[genre.id]?.videos ?? []).filter { $0.id != skip }
        Group {
            if model.rows[genre.id] == nil || !list.isEmpty { WaRow(title: genre.title, items: Array(list.prefix(15)), open: open) } else { Color.clear.frame(height: 0) }
        }
        .task { await model.loadGenre(genre) }
    }
}

struct WaGenrePage: View {
    @Environment(WaModel.self) private var model
    let genre: WaGenre
    var body: some View {
        let page = model.rows[genre.id], list = page?.videos ?? []
        Group {
            if let page, list.isEmpty { WaTrouble(text: "「\(genre.title)」の動画が見つかりませんでした", retry: nil).id(page.items.count) } else {
                WaHero(item: list.first)
                WaList(items: Array(list.dropFirst()))
                if !(page?.cont ?? "").isEmpty { WaMore(id: page?.cont ?? "") { await model.more(genre.id) } }
            }
        }
        .task { await model.loadGenre(genre) }
    }
}

struct WaTrouble: View {
    let text: String
    let retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "play.slash").font(.largeTitle).foregroundStyle(.secondary)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let retry { Button("もう一度", action: retry).buttonStyle(.bordered).buttonBorderShape(.capsule) }
        }
        .padding(.horizontal, 40).padding(.top, 260).frame(maxWidth: .infinity)
    }
}

/// 下まで来たら続きを読む
struct WaMore: View {
    let id: String
    let load: () async -> Void
    var body: some View { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 20).task(id: id) { await load() } }
}

struct WaTitle: View { let text: String; var body: some View { Text(text).font(.title3.bold()).padding(.horizontal, MuLook.edge).padding(.top, 30).accessibilityAddTraits(.isHeader) } }

/// いちばん上の大きな1本
struct WaHero: View {
    @Environment(WaModel.self) private var model
    let item: WaItem?
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            if let item {
                WaGlow(item: item).id(item.id).transition(.opacity)
                WaArt(item: item).aspectRatio(16 / 9, contentMode: .fit)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 116).id(item.id).transition(.opacity)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0), .init(color: .clear, location: 0.25), .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.7), location: 0.82), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 10) {
                if let item {
                    Text(item.title).font(.system(size: 27, weight: .heavy)).tracking(-0.4).lineLimit(3).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    Text(item.line).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    HStack(spacing: 10) {
                        Button { Haptic.tap(); model.play(item) } label: { Label("再生", systemImage: "play.fill").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(.white, in: Capsule()) }.buttonStyle(MuPress())
                        let on = model.isLater(item)
                        Button { Haptic.tap(); model.toggleLater(item) } label: { Label("あとで見る", systemImage: on ? "checkmark" : "plus").font(.headline).frame(maxWidth: .infinity).frame(height: 50).contentShape(Capsule()) }.buttonStyle(.plain).glass(Capsule(), interactive: true)
                    }
                    .padding(.top, 6)
                } else { ProgressView().controlSize(.large).tint(.white).padding(.bottom, 90) }
            }
            .padding(.horizontal, MuLook.edge)
        }
        .frame(maxWidth: .infinity).frame(height: 570).clipped()
        .contentShape(Rectangle()).onTapGesture { if let item { Haptic.tap(); model.play(item) } }
    }
}

/// 横に並ぶ列
struct WaRow: View {
    @Environment(WaModel.self) private var model
    let title: String
    let items: [WaItem]
    var going = false
    var open: (() -> Void)?
    private let w: CGFloat = 236

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let open { Button(action: open) { HStack(spacing: 5) { Text(title).font(.title3.bold()); Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary) }.padding(.horizontal, MuLook.edge).padding(.top, 30).contentShape(Rectangle()) }.buttonStyle(.plain) } else { WaTitle(text: title) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    if items.isEmpty { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.06)).frame(width: w, height: w * 9 / 16) } }
                    ForEach(items) { item in
                        Button { Haptic.tap(); model.play(item) } label: { card(item) }.buttonStyle(MuPress())
                            .contextMenu { WaMenu(item: item); if going { Button("一覧から外す", systemImage: "minus.circle", role: .destructive) { model.dropGoing(item.id) } } }
                    }
                }
                .padding(.horizontal, MuLook.edge)
            }
            .scrollIndicators(.hidden).frame(height: w * 9 / 16 + 62)
        }
    }

    private func card(_ item: WaItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            WaArt(item: item).frame(width: w, height: w * 9 / 16)
                .overlay(alignment: .bottom) { if let s = model.share(of: item.id) { bar(s).padding(10) } }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.bottom, 4)
            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(item.line).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: w, alignment: .leading).contentShape(Rectangle())
    }
    private func bar(_ s: Double) -> some View { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.35)); Capsule().fill(.white).frame(width: g.size.width * min(1, s)) } }.frame(height: 4).accessibilityHidden(true) }
}

/// たてに並ぶ一覧（動画とチャンネル）
struct WaList: View {
    let items: [WaItem]
    var body: some View { ForEach(items) { WaLine(item: $0).padding(.horizontal, MuLook.edge).padding(.top, 16) } }
}

struct WaLine: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    var action: (() -> Void)?
    var body: some View {
        Button { Haptic.tap(); if let action { action() } else { model.play(item) } } label: {
            HStack(spacing: 12) {
                if item.kind == "channel" { WaArt(item: item).frame(width: 64, height: 64).clipShape(Circle()).frame(width: 150) } else {
                    WaArt(item: item).frame(width: 150, height: 84.4)
                        .overlay(alignment: .bottomTrailing) { if item.live || !item.dur.isEmpty { Text(item.live ? "ライブ" : item.dur).font(.caption2.weight(.semibold).monospacedDigit()).padding(.horizontal, 6).padding(.vertical, 2).background(item.live ? MuLook.accent : .black.opacity(0.65), in: Capsule()).padding(6) } }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(item.kind == "channel" ? item.views : [item.by, item.views, item.when].filter { !$0.isEmpty }.joined(separator: "・")).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).contextMenu { WaMenu(item: item) }
    }
}

struct WaMenu: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    var body: some View {
        if item.kind == "video" { Button(model.isLater(item) ? "あとで見るから外す" : "あとで見る", systemImage: model.isLater(item) ? "minus.circle" : "plus.circle") { model.toggleLater(item) } }
        ShareLink(item: item.share) { Label("共有", systemImage: "square.and.arrow.up") }
    }
}

/// チャンネルの動画
struct WaChannel: View {
    @Environment(WaModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    let name: String
    var body: some View {
        NavigationStack {
            ScrollView {
                let page = model.rows[id]
                if let page, page.videos.isEmpty { WaTrouble(text: "動画が見つかりませんでした", retry: nil) } else if let page {
                    LazyVStack(spacing: 16) { ForEach(page.videos) { v in WaLine(item: v) { var it = v; if it.by.isEmpty { it.by = name; it.byId = id }; dismiss(); model.play(it) } } }.padding(MuLook.edge)
                    if !page.cont.isEmpty { WaMore(id: page.cont) { await model.more(id) } }
                } else { ProgressView().controlSize(.large).padding(.top, 120).frame(maxWidth: .infinity) }
            }
            .navigationTitle(name).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
        .task { await model.loadChannel(id) }
        .preferredColorScheme(.dark)
    }
}

/// コメント
struct WaCommentSheet: View {
    @Environment(WaModel.self) private var model
    let token: String
    /// 画面の下からの高さ（映像が隠れない、いちばん高いところ）
    var tall: CGFloat = 0
    /// 高さの指定には、画面のいちばん下のあき（iPhone のバーのところ）を含めない
    private var foot: CGFloat { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }.first ?? 0 }
    @State private var list: [WaComment] = []
    @State private var cont = ""
    @State private var state = "読み込んでいます"
    var body: some View {
        NavigationStack {
            ScrollView {
                if list.isEmpty { Text(state).foregroundStyle(.secondary).padding(.top, 80).frame(maxWidth: .infinity) }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(list) { c in
                        HStack(alignment: .top, spacing: 12) {
                            WaFace(url: c.art)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.by + (c.when.isEmpty ? "" : "・" + c.when)).font(.footnote).foregroundStyle(.secondary)
                                Text(c.text).font(.subheadline).textSelection(.enabled)
                                if !c.likes.isEmpty || !c.replies.isEmpty { HStack(spacing: 14) { if !c.likes.isEmpty { Label(c.likes, systemImage: "hand.thumbsup") }; if !c.replies.isEmpty { Label(c.replies, systemImage: "bubble.left") } }.font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    if !list.isEmpty, !cont.isEmpty { WaMore(id: cont) { await load(cont) } }
                }
                .padding(MuLook.edge)
            }
            .navigationTitle("コメント").toolbarTitleDisplayMode(.inline)
        }
        .presentationDetents(tall > 260 ? [.height(tall - foot)] : [.medium, .large]).presentationBackgroundInteraction(tall > 260 ? .enabled : .automatic)
        .presentationDragIndicator(.visible).preferredColorScheme(.dark)
        .task { if list.isEmpty { await load(token) } }
    }
    private func load(_ t: String) async {
        guard !t.isEmpty else { state = "コメントはありません"; return }
        guard let got = try? await model.comments(t) else { if !Task.isCancelled { cont = ""; state = "コメントを読み込めませんでした" }; return }
        let have = Set(list.map(\.id)); list += got.items.filter { !have.contains($0.id) }; cont = got.items.isEmpty ? "" : got.cont
        if list.isEmpty { state = "コメントはありません" }
    }
}
