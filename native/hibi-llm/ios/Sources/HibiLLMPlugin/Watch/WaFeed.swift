import SwiftUI

/// 「片手」：下の列を親指で動かすと、上の大きな絵がかわる
struct WaDeck: View {
    @Environment(WaModel.self) private var model
    let genre: WaGenre
    /// 下に重なるボタンの分のあき
    let foot: CGFloat
    /// いま、まんなかにある動画
    @Binding var at: String?

    var body: some View {
        let list = model.list(genre) ?? [], now = list.first { $0.id == at } ?? list.first
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                if let now {
                    Button { Haptic.tap(); model.pick(now) } label: { front(now) }.buttonStyle(MuPress()).contextMenu { WaMenu(item: now) }.layoutPriority(1)
                    Spacer(minLength: 8)
                    words(now)
                    Spacer(minLength: 10)
                } else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
                strip(list, now?.id, geo.size.width)
            }
            .padding(.bottom, foot)
        }
        .background {
            ZStack {
                Color.black
                if let now { WaGlow(item: now).id(now.id).transition(.opacity) }
                LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .black.opacity(0.35), location: 0.35), .init(color: .black.opacity(0.92), location: 0.72), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeOut(duration: 0.35), value: now?.id).ignoresSafeArea()
        }
        .onChange(of: now?.id) { if now != nil { Haptic.tick() } }
    }

    private func front(_ i: WaItem) -> some View {
        WaArt(item: i).id(i.id).transition(.opacity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) { WaLength(item: i).padding(10) }
            .overlay(alignment: .bottom) { if let s = model.share(of: i.id) { WaDone(share: s) } }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            .frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.top, 10)
            .animation(.easeOut(duration: 0.2), value: i.id).contentShape(Rectangle()).accessibilityLabel("見る：\(i.title)")
    }

    private func words(_ i: WaItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(i.title).font(.system(size: 25, weight: .heavy)).tracking(-0.3).lineLimit(3).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { Haptic.tap(); model.channel(i.byId, i.by, i.byArt) } label: {
                    HStack(spacing: 10) {
                        if !i.byArt.isEmpty { WaFace(url: i.byArt, size: 34) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(i.by).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text([i.views, i.live ? "ライブ配信中" : i.when].filter { !$0.isEmpty }.joined(separator: "・")).font(.footnote).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(MuPress()).disabled(i.byId.isEmpty).accessibilityLabel("\(i.by) のチャンネル")
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 22)
    }

    private func strip(_ list: [WaItem], _ now: String?, _ w: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(list) { i in
                    let on = i.id == now
                    Button { if on { Haptic.tap(); model.pick(i) } else { withAnimation(MuLook.spring) { at = i.id } } } label: {
                        WaArt(item: i, small: true).frame(width: 104, height: 132).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(on ? 0.9 : 0), lineWidth: 2) }
                            .scaleEffect(on ? 1 : 0.88).opacity(on ? 1 : 0.62).animation(.easeOut(duration: 0.18), value: on)
                    }
                    .buttonStyle(.plain).accessibilityLabel(i.title).accessibilityAddTraits(on ? .isSelected : [])
                    .onAppear { if i.id == list.dropLast(4).last?.id { Task { await model.moreList(genre) } } }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).scrollPosition(id: $at, anchor: .center).contentMargins(.horizontal, max(0, (w - 104) / 2), for: .scrollContent)
        .scrollIndicators(.hidden).frame(height: 132)
    }
}

/// 長さ・ライブの印
struct WaLength: View {
    let item: WaItem
    var body: some View {
        if item.live || !item.dur.isEmpty { Text(item.live ? "ライブ" : item.dur).font(.caption.weight(.semibold).monospacedDigit()).padding(.horizontal, 7).padding(.vertical, 3).background(item.live ? MuLook.accent : .black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }
    }
}

/// どこまで見たか
struct WaDone: View {
    let share: Double
    var body: some View { GeometryReader { g in ZStack(alignment: .leading) { Color.white.opacity(0.35); MuLook.accent.frame(width: g.size.width * min(1, share)) } }.frame(height: 4).accessibilityHidden(true) }
}

/// 「一覧」：大きな絵がたてに流れる、見なれた形
struct WaFeed: View {
    @Environment(WaModel.self) private var model
    let genre: WaGenre
    var body: some View {
        let list = model.list(genre)
        if let list {
            ForEach(Array(list.enumerated()), id: \.element.id) { n, i in
                WaCard(item: i)
                if n == 1, genre == .all, !model.hideShorts { shorts }
            }
            if !list.isEmpty, let c = model.cont(genre) { WaMore(id: c) { await model.moreList(genre) } }
        } else { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 260) }
    }

    @ViewBuilder private var shorts: some View {
        let s = model.home.shorts.isEmpty ? model.shorts : model.home.shorts
        if !s.isEmpty { VStack(alignment: .leading, spacing: 0) { WaTitle(text: "ショート"); WaStrip(items: Array(s.prefix(20))) }.padding(.top, -10).padding(.bottom, 26) }
    }
}

/// 一覧の1本：絵・投稿者の顔・名前・メニュー
struct WaCard: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { Haptic.tap(); model.pick(item) } label: {
                WaArt(item: item).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { WaLength(item: item).padding(8).padding(.bottom, model.share(of: item.id) == nil ? 0 : 3) }
                    .overlay(alignment: .bottom) { if let s = model.share(of: item.id) { WaDone(share: s) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(MuPress()).accessibilityLabel(item.title)
            HStack(alignment: .top, spacing: 12) {
                Button { Haptic.tap(); model.channel(item.byId, item.by, item.byArt) } label: { WaFace(url: item.byArt, size: 40).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(MuPress()).disabled(item.byId.isEmpty).accessibilityLabel("\(item.by) のチャンネル")
                Button { Haptic.tap(); model.pick(item) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.body.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        Text([item.by, item.views, item.live ? "ライブ配信中" : item.when].filter { !$0.isEmpty }.joined(separator: "・")).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(MuPress()).accessibilityHidden(true)
                Menu { WaMenu(item: item) } label: { Image(systemName: "ellipsis").rotationEffect(.degrees(90)).font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 44).contentShape(Rectangle()) }.accessibilityLabel("メニュー：\(item.title)")
            }
            .padding(.leading, 12).padding(.trailing, 4).padding(.top, 10).padding(.bottom, 22)
        }
    }
}

/// 「新作」：投稿者の顔を選ぶと、その人の新しい動画が重なって出る
struct WaPeople: View {
    @Environment(WaModel.self) private var model
    @State private var picked: String?

    private struct Person: Identifiable { let id: String; let name: String; let art: String; var items: [WaItem] }
    private var people: [Person] {
        var out: [Person] = [], place: [String: Int] = [:]
        for i in model.list(.fresh) ?? [] where !i.byId.isEmpty {
            if let n = place[i.byId] { out[n].items.append(i) } else { place[i.byId] = out.count; out.append(Person(id: i.byId, name: i.by, art: i.byArt, items: [i])) }
        }
        return out
    }

    var body: some View {
        let all = people, now = all.first { $0.id == picked } ?? all.first
        VStack(alignment: .leading, spacing: 0) {
            Text("みんなの新作").font(.largeTitle.bold()).padding(.horizontal, MuLook.edge).padding(.top, 10).accessibilityAddTraits(.isHeader)
            if !model.signedIn { Text("YouTube にログインすると、登録した人の新作が並びます。いまは、おすすめに出ている人です。").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, MuLook.edge).padding(.top, 6) }
            if let now {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) { ForEach(all) { p in face(p, on: p.id == now.id) } }.padding(.horizontal, MuLook.edge)
                }
                .scrollIndicators(.hidden).frame(height: 112).padding(.top, 18)
                stack(now).id(now.id).transition(.opacity.combined(with: .scale(scale: 0.97)))
                ForEach(now.items.dropFirst(2)) { WaLine(item: $0).padding(.horizontal, MuLook.edge).padding(.top, 16) }
                let rest = all.filter { $0.id != now.id }.compactMap(\.items.first)
                if !rest.isEmpty { WaTitle(text: "ほかの人の新作").padding(.bottom, 14); ForEach(rest) { WaCard(item: $0) } }
            } else if model.list(.fresh) == nil { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 160) }
            else { Text("新作はまだありません").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 140) }
        }
    }

    private func face(_ p: Person, on: Bool) -> some View {
        let new = p.items.contains { i in !model.seenLog.contains { $0.item.id == i.id } }
        return Button { Haptic.tick(); withAnimation(MuLook.spring) { picked = p.id } } label: {
            VStack(spacing: 6) {
                WaFace(url: p.art, size: 68).padding(4)
                    .overlay { Circle().strokeBorder(new ? AnyShapeStyle(AngularGradient(colors: [MuLook.accent, .orange, .yellow, .orange, MuLook.accent], center: .center)) : AnyShapeStyle(.white.opacity(0.25)), lineWidth: new ? 3 : 1.5) }
                    .opacity(on ? 1 : 0.6).scaleEffect(on ? 1 : 0.94)
                Text(p.name).font(.caption).fontWeight(on ? .bold : .regular).lineLimit(1)
            }
            .frame(width: 82).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).accessibilityLabel(p.name + (new ? "、まだ見ていない新作あり" : "")).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func stack(_ p: Person) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // うしろに、もう1本がのぞく
            if p.items.count > 1 {
                Button { Haptic.tap(); model.pick(p.items[1]) } label: {
                    WaArt(item: p.items[1]).frame(height: 190).overlay(alignment: .top) { Text(p.items[1].title).font(.caption.weight(.semibold)).lineLimit(1).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36).background(.black.opacity(0.55)) }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).opacity(0.75).contentShape(Rectangle())
                }
                .buttonStyle(MuPress()).padding(.horizontal, 20).padding(.bottom, -150).accessibilityLabel(p.items[1].title)
            }
            Button { Haptic.tap(); model.pick(p.items[0]) } label: {
                WaArt(item: p.items[0]).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { WaLength(item: p.items[0]).padding(10) }
                    .overlay(alignment: .bottom) { if let s = model.share(of: p.items[0].id) { WaDone(share: s) } }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).shadow(color: .black.opacity(0.6), radius: 14, y: -4).contentShape(Rectangle())
            }
            .buttonStyle(MuPress()).contextMenu { WaMenu(item: p.items[0]) }.accessibilityLabel(p.items[0].title)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.items[0].title).font(.title3.bold()).lineLimit(2)
                    Text([p.name, p.items[0].when, p.items[0].views].filter { !$0.isEmpty }.joined(separator: "・")).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { Haptic.tap(); model.channel(p.id, p.name, p.art) } label: { Text("チャンネル").font(.subheadline.weight(.semibold)).padding(.horizontal, 15).frame(height: 44).background(.white.opacity(0.14), in: Capsule()) }.buttonStyle(MuPress())
            }
            .padding(.top, 12).padding(.horizontal, 4)
        }
        .padding(.horizontal, 16).padding(.top, 20)
    }
}
