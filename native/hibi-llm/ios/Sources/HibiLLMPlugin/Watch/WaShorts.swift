import SwiftUI

/// 短い動画：YouTube のショートと、Instagram のリール
struct WaShorts: View {
    @Environment(WaModel.self) private var model

    var body: some View {
        ZStack(alignment: .top) {
            if model.reels {
                WaSiteView(site: model.site(.reels), foot: 0).padding(.top, 52).ignoresSafeArea(.container, edges: .bottom)
            } else { pager.ignoresSafeArea() }
            WaSwitch(options: [(false, "ショート"), (true, "リール")], now: model.reels) { model.reels = $0 }.padding(.top, 4)
        }
        .task { if model.shorts.count < 3 { await model.loadShorts() }; if model.shortID == nil { model.shortID = model.shorts.first?.id } }
    }

    @ViewBuilder private var pager: some View {
        if model.shorts.isEmpty {
            if model.shortsState.isEmpty { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) } else { WaTrouble(text: model.shortsState) { Task { await model.loadShorts() } } }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.shorts) { s in WaShortPage(item: s, on: s.id == model.shortID).containerRelativeFrame([.horizontal, .vertical]).id(s.id) }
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
    @State private var talk = false
    @State private var channel = false
    @State private var flash = false

    var body: some View {
        GeometryReader { geo in
            // 9:16 の映像を画面いっぱいに（左右がほんの少しはみ出す）
            let h = geo.size.height, w = max(geo.size.width, h * 9 / 16)
            ZStack {
                Color.black
                WaArt(item: item).frame(width: w, height: h)
                if on { MuScreen(engine: model.film).frame(width: w, height: h).opacity(model.shown ? 1 : 0) }
                LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.18), .init(color: .clear, location: 0.62), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                if on, !model.playing, model.shown { Image(systemName: "play.fill").font(.system(size: 34)).frame(width: 84, height: 84).glass(Circle()).transition(.scale(scale: 0.8).combined(with: .opacity)).allowsHitTesting(false) }
                if on, model.waiting, !model.shown { ProgressView().controlSize(.large).tint(.white) }
                if flash { Image(systemName: "hand.thumbsup.fill").font(.system(size: 80)).shadow(radius: 12).transition(.scale(scale: 0.5).combined(with: .opacity)).allowsHitTesting(false) }
            }
            .frame(width: geo.size.width, height: h).clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { like(true) }
            .onTapGesture { guard on else { return }; Haptic.tap(); withAnimation(MuLook.spring) { model.toggle() } }
            .overlay(alignment: .bottom) { words.padding(.bottom, 116) }
        }
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $talk) { WaCommentSheet(token: item.comments ?? "").environment(model) }
        .sheet(isPresented: $channel) { WaChannel(id: item.byId, name: item.by).environment(model) }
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
                    Button { Haptic.tap(); channel = true } label: { HStack(spacing: 10) { WaFace(url: item.byArt, size: 36); Text(item.by).font(.subheadline.weight(.bold)).lineLimit(1) } }.buttonStyle(MuPress()).disabled(item.byId.isEmpty)
                }
                Text(item.title).font(.subheadline).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 20) {
                let liked = item.liked == true
                act(liked ? "hand.thumbsup.fill" : "hand.thumbsup", item.views.isEmpty || item.liked == nil ? "" : item.views, "高評価") { like(!liked) }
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
