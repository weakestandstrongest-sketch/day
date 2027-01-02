import SwiftUI

/// 動画の画面。映像を下へ引くと、下のバーの上の小さな1段に縮む（映像は1つのまま動くので、途切れない）
struct WaPlayer: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    let insets: EdgeInsets
    let size: CGSize
    /// 0：広げている ／ 1：小さい
    @State private var pull: CGFloat = 0
    @State private var touched = false
    @State private var touchedAt = Date()
    @State private var parts = false
    @State private var talk = false
    @State private var longText = false
    @State private var freeAt = Date.distantPast // 長押しを離したとき（そのあとのタップは数えない）
    // はしの2回タップ（右：10秒すすむ、左：10秒もどる）。続けてたたくと、20秒・30秒と足していく
    @State private var leap: WaLeap?
    @State private var leapOn = false // false にすると、ゆっくり薄れてから消える
    @State private var leapEnd: Task<Void, Never>?
    @State private var lastTap = (side: 0, at: Date.distantPast)
    @State private var single: Task<Void, Never>?
    private let miniW: CGFloat = 100

    var body: some View {
        let w = size.width, h = size.height + insets.top + insets.bottom, filmH = w * 9 / 16
        let p = model.wide ? pull : 1
        let miniH: CGFloat = 66, miniY = h - max(insets.bottom, 10) - 60 - 8 - miniH
        let s = 1 + (miniW / w - 1) * p
        ZStack(alignment: .topLeading) {
            Color.black.opacity(Double(1 - p)).frame(width: w, height: h).allowsHitTesting(p < 0.5)
            if p < 1 { page(w, filmH).frame(width: w, height: h - insets.top - filmH).offset(y: insets.top + filmH + p * 160).opacity(Double(max(0, 1 - p * 2.4))) }
            mini.frame(width: w - 36, height: miniH).offset(x: 18, y: miniY + (1 - p) * -40).opacity(Double(max(0, p * 3 - 2))).allowsHitTesting(p == 1)
            film(w, filmH, p)
                .frame(width: w, height: filmH)
                .clipShape(RoundedRectangle(cornerRadius: p * 10 / s, style: .continuous))
                .scaleEffect(s, anchor: .topLeading)
                .offset(x: p * 25, y: insets.top + (miniY + (miniH - miniW * 9 / 16) / 2 - insets.top) * p)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .onChange(of: item.id) { longText = false }
        // コメントは、映像のすぐ下まで。めくっても広がらず、映像は見えたまま
        .sheet(isPresented: $talk) { let t = model.detail?.comments ?? ""; WaCommentSheet(token: t, tall: h - insets.top - filmH - 6).id(t).environment(model) }
        .sheet(isPresented: $parts) { WaChapterSheet(item: item, tall: h - insets.top - filmH - 6).environment(model) }
        .onChange(of: model.wide) { if !model.wide { talk = false; parts = false } }
    }

    private var channelID: String { item.byId.isEmpty ? model.detail?.byId ?? "" : item.byId }

    // MARK: 映像

    private func film(_ w: CGFloat, _ h: CGFloat, _ p: CGFloat) -> some View {
        ZStack {
            Color.black
            MuScreen(engine: model.film, dense: 2)
            if !model.shown { WaArt(item: item).background(.black).transition(.opacity) }
            WaHold(on: model.wide && !item.live, gap: touched ? 260 : 0) { on in
                model.hold(on)
                if on { if model.fast { withAnimation(.easeOut(duration: 0.15)) { touched = false } } } else { freeAt = Date() }
            }
            .padding(.vertical, touched ? 48 : 0)
            if model.waiting, p < 1 { ProgressView().controlSize(.large).tint(.white) }
            // 止まったまま開いたとき（続きから戻った・読み込めなかった）は、はじめから再生ボタンを出しておく
            if p == 0, touched || model.over || !model.shown && !model.playing && !model.waiting { controls(w).transition(.opacity) }
            if p == 0, let leap { WaLeapView(leap: leap, on: leapOn).id(leap.side).transition(.identity) }
            if p == 0, model.fast { WaFast(speed: model.speed).padding(.top, 12).frame(maxHeight: .infinity, alignment: .top) }
        }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { at in guard !model.fast, Date().timeIntervalSince(freeAt) > 0.3 else { return }; if model.wide { tapped(at, at.x / w) } else { withAnimation(MuLook.spring) { model.wide = true } } }
        .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { v in if model.wide, !model.fast { touched = false; pull = min(1, max(0, v.translation.height / (size.height * 0.62))) } }
            .onEnded { v in
                if model.wide {
                    let down = pull > 0.35 || pull > 0 && v.predictedEndTranslation.height > size.height * 0.5
                    withAnimation(MuLook.spring) { if down { model.wide = false }; pull = 0 }
                    if down { Haptic.tap() }
                } else if v.translation.height < -20 { withAnimation(MuLook.spring) { model.wide = true } }
                else if v.translation.height > 30 || abs(v.translation.width) > 80 { Haptic.tap(); model.stop() }
            })
        .task(id: touchedAt) { try? await Task.sleep(for: .seconds(3.2)); if !Task.isCancelled, model.playing { withAnimation(.easeOut(duration: 0.25)) { touched = false } } }
        .accessibilityElement(children: .contain).accessibilityLabel("動画")
        .accessibilityAction(named: "操作を出す") { show(true) }
    }

    /// x：映像の左はしが 0、右はしが 1。まんなかはすぐに、はしは2回目を少し待ってから操作を出す
    private func tapped(_ at: CGPoint, _ x: CGFloat) {
        let side = item.live || model.over || !model.shown ? 0 : x < 0.35 ? -1 : x > 0.65 ? 1 : 0, now = Date()
        let again = side != 0 && side == lastTap.side && now.timeIntervalSince(lastTap.at) < (leapOn ? 0.75 : 0.32)
        lastTap = (side, now); single?.cancel()
        if again { return jump(side, at) }
        guard side != 0 else { return show(!touched) }
        single = Task { try? await Task.sleep(for: .seconds(0.28)); if !Task.isCancelled { show(!touched) } }
    }

    private func jump(_ side: Int, _ at: CGPoint) {
        Haptic.tap(); model.skip(Double(side * 10))
        let old = leapOn && leap?.side == side ? leap : nil
        withAnimation(.easeOut(duration: 0.15)) { touched = false }
        leap = WaLeap(side: side, sum: (old?.sum ?? 0) + 10, taps: (leap?.side == side ? leap?.taps.suffix(3) ?? [] : []) + [.init(at: at)]); leapOn = true
        leapEnd?.cancel()
        leapEnd = Task {
            try? await Task.sleep(for: .seconds(0.7)); guard !Task.isCancelled else { return }; leapOn = false
            try? await Task.sleep(for: .seconds(WaLeapView.fade + 0.15)); if !Task.isCancelled { leap = nil }
        }
    }

    private func show(_ on: Bool) { withAnimation(.easeOut(duration: 0.18)) { touched = on }; touchedAt = Date() }

    private func controls(_ w: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.4).allowsHitTesting(false)
            HStack(spacing: 34) {
                key("gobackward.10", "10秒もどる", 24, 54) { model.skip(-10) }
                key(model.over ? "arrow.counterclockwise" : model.playing ? "pause.fill" : "play.fill", model.over ? "もう一度" : model.playing ? "一時停止" : "再生", 28, 66) { model.toggle() }
                key("goforward.10", "10秒すすむ", 24, 54) { model.skip(10) }
            }
            VStack {
                HStack(spacing: 4) {
                    small("chevron.down", "小さくする") { withAnimation(MuLook.spring) { model.wide = false } }
                    Spacer()
                    if model.sharp > 0 { Text("\(model.sharp)p").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.8)).accessibilityLabel("いまの画質 \(model.sharp)p") }
                    if model.rate != 1 { Text("\(model.rate.formatted())×").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.8)).padding(.leading, 6).accessibilityLabel("再生の速さ \(model.rate.formatted())倍") }
                    Menu {
                        Picker("画質", selection: Binding(get: { model.quality }, set: { model.quality = $0 })) { ForEach(WaModel.Quality.allCases, id: \.self) { Text($0.label).tag($0) } }
                        speeds
                        Button("映像を出し直す", systemImage: "arrow.clockwise") { Haptic.tap(); model.again() }
                    } label: { Image(systemName: "gearshape.fill").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("画質と再生の速さ")
                }
                Spacer()
                if !model.chapters.isEmpty { chapterNow.padding(.leading, 14).padding(.bottom, -8) }
                HStack(spacing: 0) {
                    WaSeek { touchedAt = Date() }.padding(.leading, 14)
                    small("pip.enter", "小窓") { model.pictureInPicture() }
                    small("arrow.up.left.and.arrow.down.right", "全画面") { model.fullScreen() }
                }
            }
        }
        .foregroundStyle(.white)
    }

    /// いまのチャプター。押すと一覧
    private var chapterNow: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            if let c = model.chapter(at: model.time(at: time.date)) {
                Button { Haptic.tap(); parts = true } label: { HStack(spacing: 4) { Text(c.title).lineLimit(1); Image(systemName: "chevron.right").font(.caption2.bold()) }.font(.footnote.weight(.semibold)).padding(.horizontal, 11).frame(height: 30).background(.black.opacity(0.45), in: Capsule()).contentShape(Capsule()) }
                    .buttonStyle(MuPress()).accessibilityLabel("チャプター：\(c.title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 60)
    }

    private var speeds: some View {
        Menu {
            Picker("再生の速さ", selection: Binding(get: { model.rate }, set: { model.setRate($0) })) { ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { Text("\($0.formatted())×").tag($0) } }
        } label: { Label("再生の速さ（\(model.rate.formatted())×）", systemImage: "gauge.with.dots.needle.67percent") }
    }

    private func key(_ symbol: String, _ label: String, _ font: CGFloat, _ box: CGFloat, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); touchedAt = Date(); action() } label: { Image(systemName: symbol).font(.system(size: font, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: box, height: box).contentShape(Circle()) }.buttonStyle(MuPress()).glass(Circle(), interactive: true).accessibilityLabel(label)
    }
    private func small(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); touchedAt = Date(); action() } label: { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel(label)
    }

    // MARK: 説明と、次に見るもの

    private func page(_ w: CGFloat, _ filmH: CGFloat) -> some View {
        let d = model.detail
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.title2.bold()).lineLimit(longText ? nil : 3)
                    Text([d?.views ?? item.views, d?.when ?? item.when].filter { !$0.isEmpty }.joined(separator: "・")).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Button { Haptic.tap(); model.channel(channelID, item.by, item.byArt) } label: {
                        HStack(spacing: 11) {
                            WaFace(url: item.byArt, size: 40)
                            VStack(alignment: .leading, spacing: 1) { Text(item.by).font(.subheadline.weight(.semibold)).lineLimit(1); if let s = d?.subs, !s.isEmpty { Text(s.replacingOccurrences(of: "チャンネル", with: "")).font(.caption).foregroundStyle(.secondary) } }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MuPress())
                    if let d, !channelID.isEmpty {
                        Button { Haptic.tap(); model.subscribe(channelID, !d.subbed) } label: { Text(d.subbed ? "登録ずみ" : "登録").font(.subheadline.weight(.semibold)).foregroundStyle(d.subbed ? .white : .black).padding(.horizontal, 18).frame(height: 38).background(d.subbed ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(.white), in: Capsule()) }.buttonStyle(MuPress())
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        act(d?.liked == true ? "hand.thumbsup.fill" : "hand.thumbsup", d.map { $0.likes.isEmpty ? "高評価" : $0.likes } ?? "高評価", "高評価") { model.like(item.id, !(d?.liked ?? false)) }
                        if let n = model.dislikeText(item.id) { act("hand.thumbsdown", n, "低評価 およそ\(n)") { model.aboutDislikes() }.transition(.opacity) }
                        if !model.chapters.isEmpty { act("list.bullet", "チャプター", "チャプター") { parts = true } }
                        act("bubble.left", "コメント", "コメント") { talk = true }
                        act(model.isLater(item) ? "checkmark" : "plus", "あとで見る", "あとで見る") { model.toggleLater(item) }
                        ShareLink(item: item.share) { pill("square.and.arrow.up", "共有") }.buttonStyle(MuPress())
                    }
                    .padding(.horizontal, MuLook.edge)
                }
                .scrollIndicators(.hidden).padding(.horizontal, -MuLook.edge)
                if let text = d?.desc, !text.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        WaTimed(text: text).foregroundStyle(.white.opacity(0.8)).lineLimit(longText ? nil : 3).frame(maxWidth: .infinity, alignment: .leading)
                        Button { withAnimation(MuLook.spring) { longText.toggle() } } label: { Text(longText ? "閉じる" : "もっと見る").font(.subheadline.weight(.semibold)).frame(height: 36).contentShape(Rectangle()) }.buttonStyle(MuPress())
                    }
                }
                Text("次に見る").font(.title3.bold()).padding(.top, 8)
                if let d {
                    LazyVStack(spacing: 16) { ForEach(d.items.filter { $0.kind == "video" }) { WaLine(item: $0) } }
                } else { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 20) }
            }
            .padding(.horizontal, MuLook.edge).padding(.top, 18).padding(.bottom, 50)
        }
        .scrollIndicators(.hidden).id(item.id)
    }

    private func pill(_ symbol: String, _ text: String) -> some View { Label(text, systemImage: symbol).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40).background(.white.opacity(0.12), in: Capsule()) }
    private func act(_ symbol: String, _ text: String, _ label: String, action: @escaping () -> Void) -> some View { Button { Haptic.tap(); action() } label: { pill(symbol, text) }.buttonStyle(MuPress()).accessibilityLabel(label) }

    // MARK: 小さな1段

    private var mini: some View {
        HStack(spacing: 6) {
            Button { withAnimation(MuLook.spring) { model.wide = true } } label: {
                VStack(alignment: .leading, spacing: 1) { Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1); Text(item.by).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("動画の画面を開く：\(item.title)")
            small(model.playing ? "pause.fill" : "play.fill", model.playing ? "一時停止" : "再生") { model.toggle() }
            small("xmark", "閉じる") { model.stop() }
        }
        .padding(.leading, miniW + 18).padding(.trailing, 4).frame(maxHeight: .infinity)
        .glass(RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
    }
}

/// 動画の位置
struct WaSeek: View {
    @Environment(WaModel.self) private var model
    let touched: () -> Void
    @State private var held: Double?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { time in
            let total = max(model.duration, 1), now = min(held ?? model.time(at: time.date), total)
            HStack(spacing: 10) {
                Text(now.clock)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Color.white.opacity(0.35); Color.white.frame(width: g.size.width * now / total)
                        ForEach(model.chapters.filter { $0.t > 0 && $0.t < total }) { c in Color.black.frame(width: 2).offset(x: g.size.width * c.t / total - 1) }
                    }
                        .clipShape(Capsule()).frame(height: held == nil ? 5 : 11).frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -14))
                        .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { v in touched(); withAnimation(.snappy(duration: 0.2)) { held = min(max(0, v.location.x / g.size.width), 1) * total } }
                            .onEnded { _ in if let held { model.seek(held) }; withAnimation(.snappy) { held = nil }; touched() })
                }
                .frame(height: 30)
                Text(model.duration.clock)
            }
            .font(.caption.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement().accessibilityLabel("再生位置").accessibilityValue("\(model.position.clock) / \(model.duration.clock)")
        .accessibilityAdjustableAction { model.skip($0 == .increment ? 15 : -15) }
    }
}

/// はしを2回たたいたとき：どちらへ、合わせて何秒
struct WaLeap: Equatable {
    struct Tap: Equatable, Identifiable { let id = UUID(); var at: CGPoint }
    var side: Int; var sum: Int; var taps: [Tap]
}

/// たたいた側に、丸くふくらむ光と、流れる三角と秒数。触ったところから光の輪が広がり、さいごは全体がゆっくり薄れる
struct WaLeapView: View {
    let leap: WaLeap, on: Bool
    static let fade = 0.5
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, right = leap.side > 0
            ZStack {
                let veil = Ellipse().size(width: w * 0.9, height: h * 1.9).offset(x: right ? w * 0.6 : -w * 0.5, y: -h * 0.45)
                veil.fill(.white.opacity(0.16))
                if !calm { ZStack { ForEach(leap.taps) { WaRipple(size: w * 0.95).position($0.at) } }.frame(width: w, height: h).clipShape(veil) }
                VStack(spacing: 7) {
                    TimelineView(.animation(paused: calm)) { time in
                        let t = time.date.timeIntervalSinceReferenceDate * 1.7
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                let turn = Double(right ? i : 2 - i) / 3, wave = (t - turn).truncatingRemainder(dividingBy: 1)
                                Image(systemName: right ? "arrowtriangle.right.fill" : "arrowtriangle.left.fill").opacity(calm ? 1 : 0.3 + 0.7 * max(0, 1 - abs(wave - 0.3) * 2.2))
                            }
                        }
                        .font(.system(size: 15))
                    }
                    Text("\(leap.sum)秒").font(.footnote.weight(.semibold).monospacedDigit()).contentTransition(.numericText(value: Double(leap.sum)))
                }
                .foregroundStyle(.white).position(x: right ? w * 0.83 : w * 0.17, y: h / 2)
            }
        }
        .clipped().opacity(shown ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.15)) { shown = on } }
        .onChange(of: on) { withAnimation(.easeOut(duration: on ? 0.15 : Self.fade)) { shown = on } }
    }
}

/// 触ったところから広がって、広がりながら消える輪
private struct WaRipple: View {
    let size: CGFloat
    @State private var out = false
    var body: some View {
        Circle().fill(.white.opacity(out ? 0 : 0.2)).frame(width: size, height: size).scaleEffect(out ? 1 : 0.12)
            .onAppear { withAnimation(.easeOut(duration: 0.75)) { out = true } }
    }
}
