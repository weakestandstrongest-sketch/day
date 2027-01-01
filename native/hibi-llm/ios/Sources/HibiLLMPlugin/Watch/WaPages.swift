import SwiftUI

/// 重ねて開く画面の入れもの。左のふちから右へ引くと戻る
struct WaPane: View {
    @Environment(WaModel.self) private var model
    let path: WaPath
    @State private var pull: CGFloat = 0

    var body: some View {
        Group {
            switch path.kind {
            case .channel: WaChannelPage(path: path)
            case .list: WaListPage(path: path)
            case .history: WaHistoryPage()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.045).ignoresSafeArea())
        .overlay(alignment: .leading) {
            Color.clear.frame(width: 20).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { pull = max(0, $0.translation.width) }
                    .onEnded { v in if pull > 110 || v.predictedEndTranslation.width > 240 { Haptic.tap(); model.back() } else { withAnimation(MuLook.spring) { pull = 0 } } })
                .accessibilityHidden(true)
        }
        .offset(x: pull)
    }
}

/// 上のボタンの段。流れてきた中身と重ならないように、うしろを暗くする
private struct WaTop<Right: View>: ViewModifier {
    @Environment(WaModel.self) private var model
    @ViewBuilder let right: () -> Right
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                MuCircle(symbol: "chevron.backward", label: "もどる", size: 46) { model.back() }
                Spacer(minLength: 0)
                right()
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background { Color(white: 0.045).ignoresSafeArea() }
        }
    }
}

// MARK: 履歴

struct WaHistoryPage: View {
    private func parts(_ page: WaPage?) -> [WaSection] {
        guard let page else { return [] }
        if let s = page.sections, !s.isEmpty { return s }
        return page.items.isEmpty ? [] : [WaSection(title: "", items: page.items)]
    }

    @Environment(WaModel.self) private var model
    @State private var text = ""
    @State private var asked = ""
    @State private var clear = false
    @FocusState private var focused: Bool

    var body: some View {
        let key = "h?" + asked, page = model.rows[key], mine = !model.signedIn
        let list = mine ? model.localHistory(asked) : parts(page)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("履歴").font(.largeTitle.bold()).padding(.horizontal, MuLook.edge).padding(.top, 6).accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("再生履歴を検索", text: $text).focused($focused).submitLabel(.search).autocorrectionDisabled().onSubmit { asked = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    if !text.isEmpty { Button { text = ""; asked = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 40, height: 48).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("消す") }
                }
                .padding(.leading, 16).padding(.trailing, 6).frame(height: 48).background(.white.opacity(0.1), in: Capsule()).padding(.horizontal, MuLook.edge).padding(.top, 14)
                if mine { Text("この iPhone の Fire で見たものです。YouTube にログインすると、YouTube の履歴が出ます。").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, MuLook.edge).padding(.top, 14) }
                ForEach(list, id: \.title) { s in
                    if !s.title.isEmpty { Text(s.title).font(.title3.bold()).padding(.horizontal, MuLook.edge).padding(.top, 28).accessibilityAddTraits(.isHeader) }
                    ForEach(s.items) { i in WaSeenRow(item: i) }
                }
                if list.isEmpty {
                    if let t = model.trouble[key], !mine { WaTrouble(text: t) { Task { await model.loadHistory(asked) } }.padding(.top, -140) }
                    else if mine || page != nil { Text(asked.isEmpty ? "まだ履歴はありません" : "見つかりませんでした").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 100) }
                    else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 100) }
                }
                if !mine, let page, !page.cont.isEmpty, !list.isEmpty { WaMore(id: page.cont) { await model.more(key) } }
            }
            .padding(.bottom, 170)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        .refreshable { await model.loadHistory(asked) }
        .modifier(WaTop {
            if mine, !model.seenLog.isEmpty {
                Menu { Button("この iPhone の履歴を全部消す", systemImage: "trash", role: .destructive) { clear = true } } label: { Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).frame(width: 46, height: 46).contentShape(Circle()) }.glass(Circle(), interactive: true).accessibilityLabel("メニュー")
            }
        })
        .task(id: asked) { await model.loadHistory(asked) }
        .confirmationDialog("この iPhone の再生履歴を全部消しますか？", isPresented: $clear, titleVisibility: .visible) { Button("全部消す", role: .destructive) { model.clearSeen() } }
    }
}

/// 履歴の1行：どこまで見たかの線と、右のメニュー
private struct WaSeenRow: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    private var tall: Bool { item.kind == "short" || item.tall == true }

    var body: some View {
        let done = item.pct.map { Double($0) / 100 } ?? model.share(of: item.id) ?? 0
        HStack(alignment: .top, spacing: 0) {
            Button { Haptic.tap(); model.pick(item) } label: {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        if tall { WaGlow(item: item); WaArt(item: item.asShort).aspectRatio(9 / 16, contentMode: .fit) } else { WaArt(item: item) }
                    }
                    .frame(width: 164, height: 92.3)
                    .overlay(alignment: .bottomTrailing) {
                        if tall { Image(systemName: "play.fill").font(.system(size: 11)).padding(8).background(.black.opacity(0.6), in: Circle()).padding(6) }
                        else if item.live || !item.dur.isEmpty { Text(item.live ? "ライブ" : item.dur).font(.caption2.weight(.semibold).monospacedDigit()).padding(.horizontal, 6).padding(.vertical, 2).background(item.live ? MuLook.accent : .black.opacity(0.7), in: Capsule()).padding(6).padding(.bottom, done > 0 ? 3 : 0) }
                    }
                    .overlay(alignment: .bottomLeading) { if done > 0 { ZStack(alignment: .leading) { Color.white.opacity(0.4); MuLook.accent.frame(width: 164 * min(1, done)) }.frame(height: 4) } }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title.isEmpty ? "ショート" : item.title).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                        if !item.by.isEmpty { Text(item.by).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                        if !item.views.isEmpty { Text(item.views).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MuPress())
            Menu { WaMenu(item: item); if item.forget != nil || !model.signedIn { Button("履歴から消す", systemImage: "trash", role: .destructive) { model.forgetSeen(item) } } } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("メニュー：\(item.title)")
        }
        .padding(.leading, MuLook.edge).padding(.trailing, 6).padding(.top, 16)
    }
}

// MARK: 再生リスト

struct WaListPage: View {
    @Environment(WaModel.self) private var model
    let path: WaPath
    var body: some View {
        let key = "l|" + path.to, page = model.rows[key]
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(path.title).font(.title.bold()).padding(.horizontal, MuLook.edge).padding(.top, 6)
                if let page {
                    if page.items.isEmpty { WaTrouble(text: "動画が見つかりませんでした", retry: nil).padding(.top, -140) }
                    if path.to.hasPrefix("RD") { // ミックス：押した1本から、続けて流れる
                        Text("YouTube が自動で作った再生リスト。選んだ1本から、順に続けて流れます。").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, MuLook.edge).padding(.top, 6)
                        ForEach(page.items) { i in WaLine(item: i) { model.pick(i, after: Array(page.items.drop { $0.id != i.id }.dropFirst())) }.padding(.horizontal, MuLook.edge).padding(.top, 16) }
                    } else { WaList(items: page.items) }
                    if !page.cont.isEmpty, !page.items.isEmpty { WaMore(id: page.cont) { await model.more(key) } }
                } else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 120) }
            }
            .padding(.bottom, 170)
        }
        .scrollIndicators(.hidden).modifier(WaTop { EmptyView() })
        .task { await model.loadList(path.to, lead: path.lead) }
    }
}

// MARK: チャンネル

struct WaChannelPage: View {
    @Environment(WaModel.self) private var model
    let path: WaPath
    @State private var tab: WaChannelInfo.Tab?
    @State private var sort: WaPage.Chip?
    @State private var longText = false
    @State private var finding = false
    @State private var text = ""
    @State private var asked = ""
    @FocusState private var focused: Bool
    @Namespace private var space

    private var info: WaChannelInfo? { model.channels[path.to] }
    private var now: WaChannelInfo.Tab? { tab ?? info?.tabs.first { $0.on } }
    private var base: String { WaModel.key(path.to, now) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                if !asked.isEmpty { found } else {
                    head
                    if let info { Section { content } header: { tabs(info.tabs) } }
                    else if let t = model.trouble[WaModel.key(path.to, nil)] { WaTrouble(text: t) { Task { await model.loadChannel(path.to) } }.padding(.top, -160) }
                    else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 80) }
                }
            }
            .padding(.bottom, 170)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        .modifier(WaTop {
            if finding {
                HStack(spacing: 8) {
                    TextField("このチャンネルを検索", text: $text).focused($focused).submitLabel(.search).autocorrectionDisabled().onSubmit { asked = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    Button { withAnimation(MuLook.spring) { finding = false }; text = ""; asked = ""; focused = false } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 40, height: 46).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("検索をやめる")
                }
                .padding(.leading, 18).padding(.trailing, 4).frame(height: 46).background(.white.opacity(0.1), in: Capsule())
            } else {
                MuCircle(symbol: "magnifyingglass", label: "このチャンネルを検索", size: 46) { withAnimation(MuLook.spring) { finding = true }; focused = true }
                ShareLink(item: URL(string: "https://www.youtube.com/channel/\(path.to)")!) { Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46).contentShape(Circle()) }.buttonStyle(.plain).glass(Circle(), interactive: true).accessibilityLabel("共有")
            }
        })
        .task { await model.loadChannel(path.to) }
    }

    // 名前・登録者数・説明・登録
    private var head: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let b = info?.banner, !b.isEmpty { WaPic(url: b).aspectRatio(3.6, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) }
            HStack(spacing: 16) {
                WaFace(url: info?.art ?? path.art, size: 76)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info?.title ?? path.title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    if let h = info?.handle, !h.isEmpty { Text(h).font(.footnote.weight(.semibold)) }
                    let line = [info?.subs ?? "", info?.count ?? ""].filter { !$0.isEmpty }.joined(separator: "・")
                    if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            if let d = info?.desc, !d.isEmpty {
                Text(d).font(.subheadline).foregroundStyle(.secondary).lineLimit(longText ? nil : 2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    .onTapGesture { withAnimation(MuLook.spring) { longText.toggle() } }.accessibilityAddTraits(.isButton).accessibilityHint("押すと全部出ます")
            }
            if let l = info?.link, !l.isEmpty { Label(l, systemImage: "link").font(.footnote.weight(.semibold)).lineLimit(1) }
            if let info {
                Button { Haptic.tap(); model.subscribe(path.to, !info.subbed) } label: {
                    Text(info.subbed ? "登録ずみ" : "チャンネル登録").font(.headline).foregroundStyle(info.subbed ? .white : .black).frame(maxWidth: .infinity).frame(height: 48)
                        .background(info.subbed ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.white), in: Capsule())
                }
                .buttonStyle(MuPress())
            }
        }
        .padding(.horizontal, MuLook.edge).padding(.top, 6).padding(.bottom, 10)
    }

    private func tabs(_ list: [WaChannelInfo.Tab]) -> some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(list, id: \.self) { t in
                        let on = t == now
                        Button { Haptic.tick(); withAnimation(MuLook.spring) { tab = t; sort = nil } } label: {
                            Text(t.title).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : .secondary).padding(.horizontal, 17).frame(height: 48)
                                .overlay(alignment: .bottom) { if on { Capsule().fill(.white).frame(height: 3).padding(.horizontal, 12).matchedGeometryEffect(id: "tab", in: space) } }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(t).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            .onChange(of: tab) { if let tab { withAnimation { bar.scrollTo(tab, anchor: .center) } } }
        }
        .background(alignment: .bottom) { Color(white: 0.045); Color.white.opacity(0.12).frame(height: 0.5) }
    }

    @ViewBuilder private var content: some View {
        let page = model.rows[base], chips = (page?.chips ?? []).filter { !$0.token.isEmpty }
        let key = sort.map { base + "|" + $0.title } ?? base, shown = model.rows[key]
        Group {
            if chips.count > 1 {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { c in
                        let on = sort.map { $0 == c } ?? c.on
                        Button { Haptic.tick(); withAnimation(.easeOut(duration: 0.15)) { sort = c.on ? nil : c } } label: { Text(c.title).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, 15).frame(height: 40).background(.white.opacity(on ? 1 : 0.12), in: Capsule()) }.buttonStyle(MuPress()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, MuLook.edge).padding(.top, 14)
            }
            if let shown {
                if shown.items.isEmpty { Text("ここには、まだ何もありません").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 80) }
                if let parts = shown.sections, !parts.isEmpty { home(shown, parts) } else { WaKinds(items: shown.items.map(owned)) }
                if !shown.cont.isEmpty, !shown.items.isEmpty { WaMore(id: shown.cont) { await model.more(key) } }
            } else if let t = model.trouble[base] { WaTrouble(text: t) { Task { await model.loadChannel(path.to, now) } }.padding(.top, -180) }
            else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 80) }
        }
        .task(id: key) { if let sort { await model.loadSort(base, sort) } else { await model.loadChannel(path.to, now) } }
    }

    /// ホーム：大きな1本と、見出しごとの列
    @ViewBuilder private func home(_ page: WaPage, _ parts: [WaSection]) -> some View {
        if (page.loose ?? 0) > 0, let lead = page.items.first, lead.kind == "video" {
            let v = owned(lead)
            Button { Haptic.tap(); model.pick(v) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    WaArt(item: v).aspectRatio(16 / 9, contentMode: .fit)
                        .overlay(alignment: .bottomTrailing) { if !v.dur.isEmpty { Text(v.dur).font(.caption.weight(.semibold).monospacedDigit()).padding(.horizontal, 8).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule()).padding(10) } }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(v.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        let line = [v.views, v.when].filter { !$0.isEmpty }.joined(separator: "・")
                        if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, MuLook.edge)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MuPress()).contextMenu { WaMenu(item: v) }
        }
        ForEach(parts, id: \.title) { s in
            let items = s.items.map(owned)
            if items.allSatisfy({ $0.kind == "short" }) { WaTitle(text: s.title); WaStrip(items: items) }
            else if items.contains(where: { $0.kind == "post" }) { WaTitle(text: s.title); WaKinds(items: items) }
            else { WaRow(title: s.title, items: items, open: s.to.isEmpty ? nil : { model.go(WaPath(kind: .list, to: s.to, title: s.title)) }) }
        }
    }

    @ViewBuilder private var found: some View {
        let key = "c|\(path.to)|?" + asked
        Group {
            if let page = model.rows[key] {
                let list = page.items.filter { $0.kind != "channel" }
                if list.isEmpty { Text("見つかりませんでした").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 100) }
                WaList(items: list.map(owned))
                if !page.cont.isEmpty, !list.isEmpty { WaMore(id: page.cont) { await model.more(key) } }
            } else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 120) }
        }
        .task(id: asked) { await model.searchChannel(path.to, asked) }
    }

    /// このチャンネルの一覧では、名前が省かれている。開いた先で使うので入れておく
    private func owned(_ i: WaItem) -> WaItem {
        guard i.kind != "playlist", i.by.isEmpty || i.byId == path.to || i.byId.isEmpty else { return i }
        var v = i; v.by = info?.title ?? path.title; v.byId = path.to; if v.byArt.isEmpty { v.byArt = info?.art ?? path.art }; return v
    }
}

/// 種類に合わせた並べかた：ショートは3列・投稿は1つずつ・ほかは1行ずつ
struct WaKinds: View {
    @Environment(WaModel.self) private var model
    let items: [WaItem]
    var body: some View {
        if items.first?.kind == "short" {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(items) { s in
                    Button { Haptic.tap(); model.pick(s, after: Array(items.drop { $0.id != s.id }.dropFirst().prefix(40))) } label: {
                        WaArt(item: s).aspectRatio(9 / 16, contentMode: .fit)
                            .overlay(alignment: .bottomLeading) { if !s.views.isEmpty { Text(s.views).font(.caption.weight(.semibold)).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MuPress()).accessibilityLabel(s.title.isEmpty ? "ショート" : s.title)
                }
            }
            .padding(.top, 14)
        } else {
            ForEach(items) { i in
                if i.kind == "post" { WaPost(item: i) } else if i.isMix { WaMix(item: i) } else { WaLine(item: i).padding(.horizontal, MuLook.edge).padding(.top, 16) }
            }
        }
    }
}

/// 横に並ぶショート
struct WaStrip: View {
    @Environment(WaModel.self) private var model
    let items: [WaItem]
    /// 続きがあれば、右の端まで来たときに読む
    var cont = ""
    var more: (() async -> Void)?
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(items) { s in
                    Button { Haptic.tap(); model.pick(s, after: Array(items.drop { $0.id != s.id }.dropFirst())) } label: {
                        WaArt(item: s).frame(width: 132, height: 234)
                            .overlay(alignment: .bottomLeading) { Text(s.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)) }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(MuPress()).accessibilityLabel(s.title.isEmpty ? "ショート" : s.title)
                    .onAppear { if s.title.isEmpty { model.fillShort(s.id) } }
                }
                if let more, !cont.isEmpty { ProgressView().tint(.white).frame(width: 80, height: 234).task(id: cont) { await more() } }
            }
            .padding(.horizontal, MuLook.edge)
        }
        .scrollIndicators(.hidden).frame(height: 234).padding(.top, 12)
    }
}

/// ショートの列を探しているあいだの場所
struct WaStripWait: View {
    var body: some View {
        HStack(spacing: 10) { ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)).frame(width: 132, height: 234) } }
            .padding(.leading, MuLook.edge).frame(maxWidth: .infinity, alignment: .leading).frame(height: 234).clipped().padding(.top, 12).accessibilityLabel("ショートを探しています")
    }
}

/// ミックス：大きな絵と、再生リストの印
private struct WaMix: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    var body: some View {
        Button { Haptic.tap(); model.pick(item) } label: {
            VStack(alignment: .leading, spacing: 10) {
                WaArt(item: item).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { Label("ミックス", systemImage: "list.bullet").font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.7), in: Capsule()).padding(10) }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    if !item.by.isEmpty { Text(item.by).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                }
                .padding(.horizontal, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).contextMenu { WaMenu(item: item) }.padding(.horizontal, 14).padding(.top, 18)
    }
}

/// 投稿
private struct WaPost: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    @State private var long = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { Haptic.tap(); model.channel(item.byId, item.by, item.byArt) } label: {
                    HStack(spacing: 10) {
                        WaFace(url: item.byArt, size: 34)
                        VStack(alignment: .leading, spacing: 1) { Text(item.by).font(.subheadline.weight(.semibold)).lineLimit(1); Text(item.when).font(.caption).foregroundStyle(.secondary) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(MuPress()).disabled(item.byId.isEmpty).accessibilityLabel("\(item.by) のチャンネル")
                Spacer(minLength: 0)
                ShareLink(item: item.share) { Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel("共有")
            }
            if !item.title.isEmpty { Text(item.title).font(.subheadline).lineLimit(long ? nil : 6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { withAnimation(MuLook.spring) { long.toggle() } } }
            attached
            HStack(spacing: 18) {
                if !item.views.isEmpty { Label(item.views, systemImage: "hand.thumbsup") }
                if !item.dur.isEmpty { Label(item.dur, systemImage: "bubble.left") }
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 14).padding(.top, 14)
    }

    // 動画・何枚かの写真（横にめくる）・1枚の写真・アンケート
    @ViewBuilder private var attached: some View {
        if let id = item.clip, !id.isEmpty {
            Button { Haptic.tap(); model.play(WaItem(id: id, title: item.title, by: item.by, byId: item.byId, byArt: item.byArt, art: item.art)) } label: {
                WaArt(item: WaItem(id: id, art: item.art)).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Image(systemName: "play.fill").font(.system(size: 22)).frame(width: 56, height: 56).background(.black.opacity(0.6), in: Circle()) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }
            .buttonStyle(MuPress()).accessibilityLabel("動画を見る")
        } else if let pics = item.pics, pics.count > 1 {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(pics.enumerated()), id: \.offset) { n, url in
                        WaPic(url: url).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topTrailing) { Text("\(n + 1)/\(pics.count)").font(.caption2.weight(.semibold).monospacedDigit()).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.6), in: Capsule()).padding(8) }
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).aspectRatio(1, contentMode: .fit)
        } else if !item.art.isEmpty {
            WaPic(url: item.art).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        if let poll = item.poll, !poll.isEmpty {
            VStack(spacing: 8) { ForEach(Array(poll.enumerated()), id: \.offset) { _, c in Text(c).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 11).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous)) } }
        }
    }
}
