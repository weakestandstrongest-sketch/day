import SwiftUI

/// 短い動画：YouTube のショートと、TikTok と、Instagram のリール
struct WaShorts: View {
    @Environment(WaModel.self) private var model
    let insets: EdgeInsets

    var body: some View {
        ZStack(alignment: .top) {
            if model.clip == .tiktok { tiktok.ignoresSafeArea() } else if model.reels { reels.ignoresSafeArea() } else { pager.ignoresSafeArea() }
            if !model.trail.isEmpty, !model.reels { HStack { MuCircle(symbol: "chevron.backward", label: "もどる", size: 44) { model.back() }; Spacer() }.padding(.horizontal, 16).padding(.top, 4) } else {
                HStack(spacing: 8) {
                    WaSwitch(options: kinds, now: model.clip) { to in if let to, to == model.clip { model.site(to).again() } else { model.clip = to } }
                    // サイトの下のバーのかわり
                    if model.clip == .tiktok {
                        Menu { ForEach(WaPlace.tiktok.links, id: \.0) { name, symbol, url in Button(name, systemImage: symbol) { Haptic.tap(); model.site(.tiktok).go(url) } } }
                            label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(Circle()) }.glass(Circle()).accessibilityLabel("TikTok のメニュー")
                    }
                }
                .padding(.top, 4)
            }
        }
        .task { if model.shorts.count < 3 { await model.loadShorts() }; if model.shortID == nil { model.shortID = model.shorts.first?.id } }
    }

    private var kinds: [(WaPlace?, String)] {
        let all: [(WaPlace?, String)] = [(nil, "ショート"), (.tiktok, "TikTok"), (.reels, "リール")]
        return model.hideShorts ? Array(all.dropFirst()) : all
    }

    /// TikTok：時計の下から、下のバーの上まで
    private var tiktok: some View { WaSiteView(site: model.site(.tiktok), foot: 0).padding(.top, insets.top).padding(.bottom, insets.bottom + 68) }

    /// リール：9:16 の映像が、時計の下から下のバーの上までにちょうど収まる高さで開く。
    /// （下のバーは 62。6 はすき間）サイトは画面の下をバーのために空けるので、その分（reelGap）だけ下へのばして、バーのうしろへ隠す
    private var reels: some View {
        GeometryReader { geo in
            let room = geo.size.height - insets.top - insets.bottom - 68, high = min(room, geo.size.width * 16 / 9)
            WaSiteView(site: model.site(.reels), foot: 0).frame(width: geo.size.width, height: max(200, high + model.reelGap)).padding(.top, insets.top)
        }
        .task {
            var last: CGFloat = -1, tries = 0
            while !Task.isCancelled, tries < 5 {
                try? await Task.sleep(for: .seconds(1))
                guard !model.typing, let gap = await model.site(.reels).gap() else { continue }
                if abs(gap - last) < 1.5, abs(gap - model.reelGap) > 1.5 { model.reelGap = gap; tries += 1 }
                last = gap
            }
        }
    }

    @ViewBuilder private var pager: some View {
        if model.shorts.isEmpty {
            if model.shortsState.isEmpty { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) } else { WaTrouble(text: model.shortsState) { Task { await model.loadShorts() } } }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.shorts) { s in WaShortPage(item: s, on: s.id == model.shortID, top: insets.top).containerRelativeFrame([.horizontal, .vertical]).id(s.id) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollPosition(id: Bindable(model).shortID).scrollIndicators(.hidden)
        }
    }
}

struct WaShortPage: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    let on: Bool
    /// 時計やカメラの部分の高さ
    let top: CGFloat
    @State private var talk = false
    @State private var flash = false
    @State private var freeAt = Date.distantPast
    @State private var tall: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            // 9:16 の映像を、はしを切らずに横いっぱいまで。たて長の画面では、時計の下から始める
            let h = geo.size.height, high = min(h, geo.size.width * 16 / 9), w = high * 9 / 16, y = min(top, h - high)
            // コメントを出しているあいだは、映像を縮めて、シートの上に丸ごと見せる
            let k = talk ? max(0.2, (h * 0.4 - y - 10) / high) : 1, at = UnitPoint(x: 0.5, y: y / max(1, h))
            ZStack {
                Color.black
                WaArt(item: item).frame(width: w, height: high).frame(maxHeight: .infinity, alignment: .top).offset(y: y).scaleEffect(k, anchor: at)
                // ほかの画面へ移ったら外す（残っていると、次に開いたときに、動画の映像をこちらへ持ってきてしまう）
                if on, model.tab == .short { MuScreen(engine: model.film).frame(width: w, height: high).opacity(model.shown ? 1 : 0).frame(maxHeight: .infinity, alignment: .top).offset(y: y).scaleEffect(k, anchor: at) }
                // 右のボタンと下のバーのところでは、長押しを受け取らない
                if on { WaHold(on: true) { v in model.hold(v); if !v { freeAt = Date() } }.padding(.top, 110).padding(.bottom, 290).padding(.trailing, 70).frame(width: geo.size.width, height: h) }
                LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.18), .init(color: .clear, location: 0.62), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                if on, !model.playing, model.shown { Image(systemName: "play.fill").font(.system(size: 34)).frame(width: 84, height: 84).glass(Circle()).transition(.scale(scale: 0.8).combined(with: .opacity)).allowsHitTesting(false) }
                if on, model.waiting, !model.shown { ProgressView().controlSize(.large).tint(.white) }
                if flash { Image(systemName: "hand.thumbsup.fill").font(.system(size: 80)).shadow(radius: 12).transition(.scale(scale: 0.5).combined(with: .opacity)).allowsHitTesting(false) }
            }
            .frame(width: geo.size.width, height: h).clipped().animation(MuLook.spring, value: talk)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { like(true) }
            .onTapGesture { guard on, !model.fast, Date().timeIntervalSince(freeAt) > 0.4 else { return }; Haptic.tap(); withAnimation(MuLook.spring) { model.toggle() } }
            .overlay(alignment: .bottom) { words.padding(.bottom, 116).opacity(on && model.fast || talk ? 0 : 1) }
            .overlay(alignment: .top) { if on, model.fast { WaFast(speed: model.speed).padding(.top, 120) } }
        }
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $talk) { WaCommentSheet(token: item.comments ?? "", tall: tall * 0.6).environment(model) }
        .onChange(of: on) { if !on { talk = false } }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
    }

    private func like(_ to: Bool) {
        Haptic.tap(); model.like(item.id, to)
        guard to, model.signedIn else { return }
        withAnimation(MuLook.spring) { flash = true }
        Task { try? await Task.sleep(for: .seconds(0.7)); withAnimation(.easeOut) { flash = false } }
    }

    private var words: some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if !item.by.isEmpty {
                    Button { Haptic.tap(); model.channel(item.byId, item.by, item.byArt) } label: { HStack(spacing: 10) { WaFace(url: item.byArt, size: 36); Text(item.by).font(.subheadline.weight(.bold)).lineLimit(1) } }.buttonStyle(MuPress()).disabled(item.byId.isEmpty)
                }
                Text(item.title).font(.subheadline).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 20) {
                let liked = item.liked == true
                act(liked ? "hand.thumbsup.fill" : "hand.thumbsup", item.views.isEmpty || item.liked == nil ? "" : item.views, "高評価") { like(!liked) }
                if let n = model.dislikeText(item.id) { act("hand.thumbsdown", n, "低評価 およそ\(n)") { Haptic.tap(); model.aboutDislikes() } }
                act("bubble.right", "", "コメント") { talk = true }
                ShareLink(item: item.share) { Image(systemName: "paperplane").font(.system(size: 25)).frame(width: 46, height: 40).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel("共有")
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 6).padding(.leading, 18).padding(.trailing, 12)
    }

    private func act(_ symbol: String, _ text: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { VStack(spacing: 3) { Image(systemName: symbol).font(.system(size: 25)).contentTransition(.symbolEffect(.replace)); if !text.isEmpty { Text(text).font(.caption.weight(.semibold)) } }.frame(width: 46).frame(minHeight: 40).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel(label)
    }
}
