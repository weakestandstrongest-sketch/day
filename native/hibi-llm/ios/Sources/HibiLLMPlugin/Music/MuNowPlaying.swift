import SwiftUI

/// 再生画面：ジャケットが上いっぱいに広がり、その色が下へにじむ。歌詞・再生キューに切りかえられる
struct MuNowPlaying: View {
    enum Face { case cover, lyrics, queue, record }
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    /// 時計とホームバーの分（この画面は端まで広がるので、外から受け取る）
    var insets = EdgeInsets()
    let close: () -> Void
    @State private var face = Face.cover
    /// 歌詞を読んでいるあいだ、下の操作を隠す
    @State private var quiet = false
    @State private var quietTask: Task<Void, Never>?
    @State private var filmTouched = false
    @State private var fixing = false
    @State private var opened = false
    @State private var bigRecord = false
    @Namespace private var space

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let film = face == .cover && player.showsVideo
            ZStack(alignment: .top) {
                if face == .record {
                    // 開くまでは作らない
                    if player.showPlayer || opened {
                        MuRecordFace(insets: insets, dock: 44 + max(insets.bottom, 14) + 8, big: $bigRecord, close: close, giveUp: { set(.cover) }) { menu }.onAppear { opened = true }.transition(.opacity)
                    }
                    if w <= h { // 盤を大きくしていても、下の4つはいつも押せる（明るい絵の上でも読めるよう、うしろを少し暗くする）
                        dock.shadow(color: .black.opacity(bigRecord ? 0.6 : 0), radius: 4).padding(.bottom, max(insets.bottom, 14)).padding(.top, 40)
                            .background { LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom).opacity(bigRecord ? 1 : 0).allowsHitTesting(false) }
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                } else {
                MuBackdrop(item: player.current, dim: film ? 0.78 : face == .cover ? 0.38 : 0.58)
                if face == .cover, !film { bigArt(w, min(w * 1.16, h * 0.56)).transition(.opacity) }
                VStack(spacing: 0) {
                    grabber.padding(.top, insets.top + 4)
                    switch face {
                    case .cover:
                        if player.hasVideo { kindSwitch.padding(.top, 10) }
                        Spacer(minLength: 0)
                        if film { screen(w); Spacer(minLength: 0) }
                    case .lyrics: smallHead; MuLyrics(touched: { wake() }, fix: { fixing = true }).transition(.opacity)
                    case .queue: smallHead; MuQueueList().transition(.opacity)
                    case .record: EmptyView()
                    }
                    if face == .cover { titleRow.padding(.bottom, 12); lyricLine.padding(.bottom, 10) }
                    if !(face == .lyrics && quiet) { controls(h).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    dock.padding(.bottom, max(insets.bottom, 14))
                }
                .padding(.leading, insets.leading).padding(.trailing, insets.trailing)
                }
            }
            .frame(width: w, height: h)
        }
        .modifier(MuJapanese())
        .sheet(isPresented: $fixing) { MuLyricsFix().environment(player).preferredColorScheme(.dark) }
        .onAppear { player.loadLyrics(); if OrbitEmbed.defaults.bool(forKey: "mu.record") { face = .record } }
        .onChange(of: player.wantsRecord) { if player.wantsRecord { player.wantsRecord = false; set(.record) } }
        .onChange(of: player.current?.id) { player.loadLyrics() }
        .onChange(of: player.showPlayer) { if player.showPlayer { player.findPair() } }
    }

    /// 曲（ヘッドホン）と動画の切りかえ
    private var kindSwitch: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { film in
                let on = player.showsVideo == film
                Button { guard !on else { return }; Haptic.tick(); withAnimation(MuLook.spring) { player.setVideo(film) } } label: {
                    Image(systemName: film ? "play.rectangle.fill" : "headphones").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.55))
                        .frame(width: 52, height: 34).background { if on { Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "kind", in: space) } }.contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel(film ? "動画" : "曲だけ").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(.black.opacity(0.35), in: Capsule())
    }

    /// 動画。触ると、全画面にするボタンが出る
    private func screen(_ w: CGFloat) -> some View {
        ZStack {
            Color.black
            // 再生画面が出ているあいだだけ、映像のページをここに置く
            if player.showPlayer, player.onStage { MuScreen(engine: player.engine) }
            if player.waiting { ProgressView().controlSize(.large).tint(.white) }
        }
        .frame(width: w, height: w * 9 / 16)
        .overlay {
            Color.clear.contentShape(Rectangle()).onTapGesture { withAnimation(.easeOut(duration: 0.2)) { filmTouched.toggle() } }
        }
        .overlay(alignment: .bottomTrailing) {
            if filmTouched {
                Button { Haptic.tap(); filmTouched = false; player.fullScreen() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40).background(.black.opacity(0.55), in: Circle()).padding(8) }
                    .buttonStyle(MuPress()).accessibilityLabel("全画面").transition(.opacity)
            }
        }
        .task(id: filmTouched) { if filmTouched { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation { filmTouched = false } } } }
        .accessibilityElement(children: .contain).accessibilityLabel("動画")
    }

    private func bigArt(_ w: CGFloat, _ h: CGFloat) -> some View {
        MuArt(url: player.current?.art(1080))
            .frame(width: w, height: h)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150) }
            .accessibilityHidden(true)
    }

    private var grabber: some View {
        VStack(spacing: 9) {
            Capsule().fill(.white.opacity(0.6)).frame(width: 40, height: 5)
            Text(player.source.isEmpty ? "再生中" : "「\(player.source)」から再生中").font(.caption.weight(.semibold)).lineLimit(1).opacity(face == .cover ? 0.95 : 0)
        }
        .padding(.horizontal, 60).frame(maxWidth: .infinity).contentShape(Rectangle())
        .onTapGesture { close() }
        .accessibilityElement().accessibilityLabel("再生画面を閉じる").accessibilityAddTraits(.isButton)
    }

    private var titleRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) { Text(player.current?.title ?? "").font(.title2.bold()).lineLimit(1); if player.current?.explicit == true { MuExplicit() } }
                Button { openArtist() } label: { Text(player.current?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            star; menu
        }
        .padding(.horizontal, 28)
    }

    private var smallHead: some View {
        HStack(spacing: 13) {
            Button { set(.cover) } label: { MuArt(url: player.current?.art(300)).frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(MuPress()).accessibilityLabel("ジャケットに戻る")
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) { if player.current?.explicit == true { MuExplicit() }; Text(player.current?.title ?? "").font(.headline).lineLimit(1) }
                Text(player.current?.artist ?? "").foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
            star; menu
        }
        .padding(.horizontal, 28).padding(.bottom, 8)
    }

    private var star: some View {
        let on = player.current.map(player.isFavorite) ?? false
        return Button { Haptic.tap(); if let c = player.current { player.toggleFavorite(c) } } label: { Image(systemName: on ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace)).modifier(MuDisc()) }.buttonStyle(MuPress()).accessibilityLabel(on ? "高評価を取り消す" : "高く評価")
    }

    private var menu: some View {
        Menu {
            if let song = player.current { MuMenu(item: song, inPlayer: true) }
            Divider()
            Button { fixing = true } label: { Label("歌詞がちがうとき", systemImage: "text.magnifyingglass") }
            Menu {
                ForEach([10, 20, 30, 45, 60, 90], id: \.self) { m in Button("\(m)分後") { player.sleep(minutes: m) } }
                Button("この曲が終わったら") { player.sleepAtEnd() }
                if player.sleepAt != nil || player.sleepAfterSong { Button("オフにする", role: .destructive) { player.sleep(minutes: nil) } }
            } label: { Label(player.sleepAt != nil || player.sleepAfterSong ? "スリープタイマー（オン）" : "スリープタイマー", systemImage: "moon.zzz") }
            Menu {
                Picker("速さ", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) { ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { Text("\($0.formatted())×").tag($0) } }
            } label: { Label("再生の速さ", systemImage: "gauge.with.dots.needle.67percent") }
        } label: { Image(systemName: "ellipsis").modifier(MuDisc()) }
            .accessibilityLabel("メニュー")
    }

    /// いま歌っているところ（押すと歌詞へ）
    @ViewBuilder private var lyricLine: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { time in
            let line = MuLyrics.index(player.lyrics, player.time(at: time.date)).map { player.lyrics[$0].text } ?? ""
            Button { set(.lyrics) } label: {
                HStack(spacing: 6) { Text(line.isEmpty ? "♪" : line).font(.callout.weight(.semibold)).lineLimit(1).contentTransition(.opacity); Image(systemName: "chevron.right").font(.caption2.bold()).opacity(0.6); Spacer(minLength: 0) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).animation(.easeInOut(duration: 0.25), value: line)
            .opacity(player.lyrics.first.map { $0.t >= 0 } ?? false ? 1 : 0)
        }
        .frame(height: 24).padding(.horizontal, 28)
    }

    private func controls(_ h: CGFloat) -> some View {
        VStack(spacing: h > 800 ? 30 : 16) {
            MuSlider().padding(.horizontal, 28)
            HStack {
                key("backward.fill", "前の曲", 34) { player.previous() }
                Spacer()
                ZStack {
                    if player.waiting && player.playing { ProgressView().controlSize(.large).tint(.white) }
                    else { key(player.playing ? "pause.fill" : "play.fill", player.playing ? "一時停止" : "再生", 46) { player.toggle() } }
                }
                .frame(width: 80, height: 64)
                Spacer()
                key("forward.fill", "次の曲", 34) { player.next() }
            }
            .padding(.horizontal, 48)
        }
        .padding(.top, 6).padding(.bottom, h > 800 ? 34 : 14)
    }

    private func key(_ symbol: String, _ label: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: size)).contentTransition(.symbolEffect(.replace)).frame(width: 74, height: 64).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel(label)
    }

    private var dock: some View {
        HStack {
            tool("opticaldisc", "レコード", on: face == .record) { set(face == .record ? .cover : .record) }
            Spacer()
            tool("quote.bubble", "歌詞", on: face == .lyrics) { set(face == .lyrics ? home : .lyrics) }
            Spacer()
            MuRoutes().frame(width: 44, height: 44).accessibilityLabel("出力先")
            Spacer()
            tool("list.bullet", "再生キュー", on: face == .queue) { set(face == .queue ? home : .queue) }
        }
        .padding(.horizontal, 44)
    }

    private func tool(_ symbol: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? .black : .white.opacity(0.75)).frame(width: 40, height: 34).background(on ? Color.white.opacity(0.9) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// 歌詞・再生キューを閉じたときに戻るところ（レコードから開いたら、レコードへ）
    private var home: Face { OrbitEmbed.defaults.bool(forKey: "mu.record") ? .record : .cover }
    private func set(_ to: Face) { withAnimation(MuLook.spring) { face = to; quiet = false }; if to == .cover || to == .record { OrbitEmbed.defaults.set(to == .record, forKey: "mu.record") }; if to == .lyrics { wake() } else { quietTask?.cancel() } }
    /// 操作を出し、しばらくしたら隠す
    private func wake() {
        quietTask?.cancel()
        if quiet { withAnimation(MuLook.spring) { quiet = false } }
        quietTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled, face == .lyrics, player.playing, !player.lyrics.isEmpty { withAnimation(MuLook.spring) { quiet = true } } }
    }
    private func openArtist() { if let a = player.current?.artists.first(where: { !$0.id.isEmpty }) { close(); nav.go(.item(MuItem(kind: "artist", id: a.id, title: a.name))) } }
}

/// 映像の置き場所：音を鳴らしているページを、そのままここへ移す。片づけるときは、音が切れないよう先に元の場所へ戻す
struct MuScreen: UIViewRepresentable {
    let engine: MuEngine
    /// ページの大きさを何倍にして縮めて見せるか（大きいほど、YouTube がきれいな画質を選ぶ）
    var dense: CGFloat = 1
    func makeUIView(context: Context) -> Holder { Holder(engine, dense) }
    func updateUIView(_ v: Holder, context: Context) {}

    final class Holder: UIView {
        private let engine: MuEngine
        private let dense: CGFloat
        init(_ engine: MuEngine, _ dense: CGFloat) { self.engine = engine; self.dense = dense; super.init(frame: .zero); backgroundColor = .black; clipsToBounds = true; isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            guard window != nil else { return }
            engine.front = self
            claim()
        }
        /// 映像をここへ持ってくる（ほかの置き場所に行ってしまっていたときも）
        func claim() {
            guard window != nil, engine.webView.superview !== self else { return }
            engine.webView.scrollView.contentInsetAdjustmentBehavior = .never
            fit()
            addSubview(engine.webView)
            Task { [engine] in _ = try? await engine.run("__mu.stage(true)") }
        }
        override func layoutSubviews() { super.layoutSubviews(); if engine.webView.superview === self { fit() } }
        private func fit() {
            let v = engine.webView
            v.transform = .identity
            v.bounds = CGRect(x: 0, y: 0, width: bounds.width * dense, height: bounds.height * dense)
            v.center = CGPoint(x: bounds.midX, y: bounds.midY)
            v.transform = CGAffineTransform(scaleX: 1 / dense, y: 1 / dense)
        }
        override func willMove(toWindow new: UIWindow?) { if new == nil, engine.webView.superview === self { engine.tuckAway(in: window) }; super.willMove(toWindow: new) }
    }
}

/// 半透明の丸い地
struct MuDisc: ViewModifier {
    func body(content: Content) -> some View { content.font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.18), in: Circle()).frame(width: 40, height: 44).contentShape(Rectangle()) }
}

/// 曲の位置：つかむと太くなる
struct MuSlider: View {
    @Environment(MuPlayer.self) private var player
    @State private var held: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { time in
            let total = max(player.duration, 1), now = min(held ?? player.time(at: time.date), total)
            VStack(spacing: 7) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) { Color.white.opacity(0.28); Color.white.opacity(held == nil ? 0.8 : 1).frame(width: geo.size.width * now / total) }
                        .clipShape(Capsule()).frame(height: held == nil ? 7 : 13).frame(maxHeight: .infinity)
                        .contentShape(Rectangle().inset(by: -12))
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            if held == nil { Haptic.tick() }
                            withAnimation(.snappy(duration: 0.2)) { held = min(max(0, v.location.x / geo.size.width), 1) * total }
                        }.onEnded { _ in if let held { player.seek(held) }; withAnimation(.snappy) { held = nil } })
                }
                .frame(height: 16)
                HStack { Text(now.clock); Spacer(); Text("-" + (total - now).clock) }.font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
        }
        .accessibilityElement().accessibilityLabel("再生位置").accessibilityValue("\(player.position.clock) / \(player.duration.clock)")
        .accessibilityAdjustableAction { player.seek(min(max(0, player.position + ($0 == .increment ? 15 : -15)), player.duration)) }
    }
}

/// 歌詞：いまの行が明るく、離れた行ほどぼける。押した行へ飛ぶ
struct MuLyrics: View {
    @Environment(MuPlayer.self) private var player
    let touched: () -> Void
    let fix: () -> Void
    @State private var now: Int?
    /// 指で読んでいるあいだは、勝手に動かさない
    @State private var freeUntil = Date.distantPast

    static func index(_ lines: [MuLine], _ t: Double) -> Int? {
        guard let first = lines.first, first.t >= 0 else { return nil }
        return lines.lastIndex { $0.t <= t + 0.25 }
    }

    var body: some View {
        let timed = player.lyrics.first.map { $0.t >= 0 } ?? false
        ScrollViewReader { reader in
            ScrollView {
                if player.lyrics.isEmpty {
                    VStack(spacing: 18) {
                        Text(player.lyricsState).font(.title3.bold()).foregroundStyle(.white.opacity(0.5))
                        if player.lyricsState != "歌詞を探しています" { fixButton("自分で探す") }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 160)
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(player.lyrics) { line in row(line, timed) }
                        Text("歌詞：\(player.lyricsSource)").font(.caption).foregroundStyle(.white.opacity(0.35))
                        fixButton("歌詞がちがうとき")
                    }
                    .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 260).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in freeUntil = Date().addingTimeInterval(3); touched() })
            .simultaneousGesture(TapGesture().onEnded { touched() })
            .background { TimelineView(.periodic(from: .now, by: 0.1)) { time in Color.clear.onChange(of: Self.index(player.lyrics, player.time(at: time.date)), initial: true) { _, i in follow(i, reader) } } }
            .id(player.current?.id)
        }
        .overlay(alignment: .bottomTrailing) { if player.foreign { japaneseButton } }
    }

    private var japaneseButton: some View {
        let on = player.wantsJapanese, busy = on && !player.japaneseWork.isEmpty
        let ai = Tongue.shared, has = ai.ready
        // 押すと訳を出す・しまう。長押しで、訳しかたを選ぶ
        return Menu {
            Section("訳しかた") {
                Button { Haptic.tap(); if has { player.setJapanese("ai") } else if ai.progress == nil { player.fetchJapaneseAI() } } label: {
                    if let p = ai.progress { Text("AIを入れています \(Int(p * 100))%") } else if !has { Label("AIを入れる（約1.35GB）", systemImage: "arrow.down.circle") } else if player.japaneseAI { Label("AI（自然な訳）", systemImage: "checkmark") } else { Text("AI（自然な訳）") }
                }
                Button { Haptic.tap(); player.setJapanese("apple") } label: { if player.japaneseAI { Text("iPhoneの翻訳（すぐ出る）") } else { Label("iPhoneの翻訳（すぐ出る）", systemImage: "checkmark") } }
            }
        } label: {
            ZStack { if busy { ProgressView().tint(.black) } else { Text("訳").font(.system(size: 17, weight: .bold)) } }
                .foregroundStyle(on ? .black : .white).frame(width: 44, height: 44).background(on ? Color.white.opacity(0.92) : .white.opacity(0.18), in: Circle())
        } primaryAction: { Haptic.tap(); touched(); withAnimation(.easeInOut(duration: 0.25)) { player.toggleJapanese() } }
        .buttonStyle(MuPress()).padding(.trailing, 24).padding(.bottom, 16)
        .accessibilityLabel("日本語訳").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func fixButton(_ title: String) -> some View {
        Button { Haptic.tap(); fix() } label: { Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 44).background(.white.opacity(0.15), in: Capsule()) }.buttonStyle(MuPress())
    }

    private func follow(_ i: Int?, _ reader: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.35)) { now = i }
        guard let i, Date() > freeUntil else { return }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.9)) { reader.scrollTo(i, anchor: UnitPoint(x: 0, y: 0.28)) }
    }

    private func row(_ line: MuLine, _ timed: Bool) -> some View {
        let away = now.map { abs($0 - line.id) } ?? 1, on = now == line.id, reading = Date() < freeUntil
        let ja = player.wantsJapanese ? player.japanese[line.text.trimmingCharacters(in: .whitespacesAndNewlines)] : nil
        return VStack(alignment: .leading, spacing: 6) {
            Text(line.text.isEmpty ? (timed ? "♪" : " ") : line.text).font(.system(size: ja != nil ? (timed ? 28 : 22) : timed ? 32 : 24, weight: .bold)).lineSpacing(3)
            if let ja, ja != line.text { Text(ja).font(.system(size: timed ? 19 : 17, weight: .semibold)).opacity(0.78).transition(.opacity) }
        }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white.opacity(!timed ? 0.9 : on ? 1 : 0.38))
            .blur(radius: timed && !on && !reading ? min(Double(away) * 0.7, 3.5) : 0)
            .scaleEffect(timed && !on ? 0.97 : 1, anchor: .leading)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            .onTapGesture { if timed { Haptic.tap(); freeUntil = .distantPast; player.seek(line.t) }; touched() }
            .id(line.id)
    }
}

/// 再生キュー：長押しで並べかえ、左へ払って外す
struct MuQueueList: View {
    @Environment(MuPlayer.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                mode("shuffle", "シャッフル", player.shuffled) { player.toggleShuffle() }
                mode(player.repeats == .one ? "repeat.1" : "repeat", "リピート", player.repeats != .off) { player.toggleRepeat() }
                mode("infinity", "自動再生", player.goesOn) { player.toggleGoesOn() }
            }
            .padding(.horizontal, 28).padding(.vertical, 8)
            HStack {
                VStack(alignment: .leading, spacing: 1) { Text("再生キュー").font(.headline); if !player.source.isEmpty { Text(player.source).font(.subheadline).foregroundStyle(.white.opacity(0.55)).lineLimit(1) } }
                Spacer()
                if !player.upcoming.isEmpty { Button("次を消去") { Haptic.tap(); withAnimation { player.clearUpcoming() } }.font(.subheadline.bold()).foregroundStyle(.white.opacity(0.8)) }
            }
            .padding(.horizontal, 28).padding(.vertical, 8)
            // YouTube Music と同じ：聴き終わった曲も上に残る。いまの曲を明るくして、そこから見せる
            ScrollViewReader { see in
                List {
                    ForEach(player.queue) { entry in row(entry) }
                        .onMove { player.move($0, $1) }
                }
                .listStyle(.plain).scrollContentBackground(.hidden).scrollIndicators(.hidden).environment(\.defaultMinListRowHeight, 10)
                .overlay { if player.queue.isEmpty { Text("次の曲はまだありません").foregroundStyle(.white.opacity(0.5)) } }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .task { try? await Task.sleep(for: .milliseconds(60)); show(see, false) }
                .onChange(of: now) { show(see, true) }
            }
        }
    }

    private var now: UUID? { player.queue.indices.contains(player.index) ? player.queue[player.index].id : nil }
    /// いまの曲を上のほうに。ひとつ前の曲も少し見えるので、上に続きがあると分かる
    private func show(_ see: ScrollViewProxy, _ slide: Bool) {
        guard let now else { return }
        withAnimation(slide ? .snappy : nil) { see.scrollTo(now, anchor: UnitPoint(x: 0.5, y: player.index > 0 ? 0.16 : 0)) }
    }

    private func row(_ entry: MuEntry) -> some View {
        let i = player.queue.firstIndex { $0.id == entry.id } ?? 0, on = i == player.index, past = i < player.index
        return VStack(alignment: .leading, spacing: 8) {
            if entry.auto, i > 0, !player.queue[i - 1].auto { Text("自動再生（似た曲）").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.6)).padding(.top, 8) }
            Button { Haptic.tap(); if on { player.toggle() } else { player.jump(to: i) } } label: {
                HStack(spacing: 12) {
                    MuArt(url: entry.item.art(160)).frame(width: 46, height: 46)
                        .overlay { if on { ZStack { Color.black.opacity(0.5); Image(systemName: "waveform").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).symbolEffect(.variableColor.iterative, isActive: player.playing) } } }
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) { Text(entry.item.title).fontWeight(on ? .semibold : .regular).lineLimit(1); HStack(spacing: 4) { MuHeart(item: entry.item); Text(entry.item.artist).font(.subheadline).foregroundStyle(.white.opacity(0.55)).lineLimit(1) } }
                    Spacer(minLength: 0)
                    Image(systemName: "line.3.horizontal").foregroundStyle(.white.opacity(0.35)).accessibilityHidden(true)
                }
                .opacity(past ? 0.55 : 1).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityHint(on ? "いま流れている曲" : past ? "前に流れた曲" : "")
        }
        .id(entry.id)
        .padding(.vertical, 5).padding(.horizontal, 28)
        .listRowBackground(on ? Color.white.opacity(0.13) : .clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets())
        .swipeActions { if !on { Button("外す", role: .destructive) { player.remove(entry) } } }
    }

    private func mode(_ symbol: String, _ label: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); withAnimation(.snappy) { action() } } label: { Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(on ? .black : .white).frame(maxWidth: .infinity).frame(height: 36).background(on ? Color.white.opacity(0.92) : Color.white.opacity(0.15), in: Capsule()) }
            .buttonStyle(MuPress()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}
