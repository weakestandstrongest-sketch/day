import SwiftUI
import UIKit
import WebKit

/// レコードの見た目。それぞれ record/ のページが描く
enum MuRecordLook: String, CaseIterable, Identifiable {
    case water, vinyl, desk, crate
    var id: String { rawValue }
    var label: String { switch self { case .water: "水面"; case .vinyl: "大きな盤"; case .desk: "机のプレーヤー"; case .crate: "レコード店" } }
    var symbol: String { switch self { case .water: "drop"; case .vinyl: "record.circle"; case .desk: "lamp.desk"; case .crate: "square.stack.3d.up" } }
    var page: String { self == .water ? "index" : rawValue }
}

/// レコード：アルバムと、回る盤。絵は record/（ひび手帳のページ）が描く。「水面」のボタンはここで重ね、ほかの見た目のボタンはページの中にある
@MainActor
@Observable
final class MuShelfModel: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct Album: Equatable { var id: String; var title: String; var by: String; var art: String }
    private(set) var albums: [Album] = []
    /// 表紙を向けているアルバム
    private(set) var shown = ""
    private(set) var failed = false
    /// 見た目（最後に使ったもので開く）
    var look = MuRecordLook(rawValue: OrbitEmbed.defaults.string(forKey: "mu.recordLook") ?? "") ?? .water {
        didSet { guard look != oldValue else { return }; OrbitEmbed.defaults.set(look.rawValue, forKey: "mu.recordLook"); load() }
    }
    /// 「水面」の大きさ：0 棚つき、1 盤を大きく、2 さらに大きく、左にはみ出す
    var size = OrbitEmbed.defaults.object(forKey: "mu.recordSize") as? Int ?? (OrbitEmbed.defaults.bool(forKey: "mu.recordBig") ? 1 : 0) { didSet { OrbitEmbed.defaults.set(size, forKey: "mu.recordSize"); push() } }
    /// 「大きな盤」：左にはみ出すか、波を立てるか
    var spill = OrbitEmbed.defaults.object(forKey: "mu.recordSpill") as? Bool ?? true { didSet { OrbitEmbed.defaults.set(spill, forKey: "mu.recordSpill"); push() } }
    var waves = OrbitEmbed.defaults.object(forKey: "mu.recordWaves") as? Bool ?? true { didSet { OrbitEmbed.defaults.set(waves, forKey: "mu.recordWaves"); push(); listen() } }
    /// 波を、鳴っている音に合わせる
    var listens = OrbitEmbed.defaults.object(forKey: "mu.recordListen") as? Bool ?? true { didSet { OrbitEmbed.defaults.set(listens, forKey: "mu.recordListen"); listen(); if !listens { sound("", 0, [], []) } } }
    /// 盤だけの画面（下の道具を隠す）
    var big: Bool { look == .water && size > 0 }
    @ObservationIgnored private var player: MuPlayer?
    @ObservationIgnored private weak var web: WKWebView?
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var was = ""
    @ObservationIgnored private var filling = false
    @ObservationIgnored private var sentAlbums: [Album] = []
    @ObservationIgnored private var sentMarks = ""
    @ObservationIgnored private var starting: Task<Void, Never>?
    /// 名前の書かれていないアルバムの、調べた名前
    @ObservationIgnored private var names = OrbitEmbed.defaults.dictionary(forKey: "mu.albumNames") as? [String: [String]] ?? [:]

    var current: Album? { albums.first { $0.id == shown } }
    /// いま鳴っている曲の入っているアルバム
    var playing: String { player?.current.map(key) ?? "" }
    var isPlaying: Bool { !shown.isEmpty && shown == playing }

    /// アルバムがわからない曲は、同じジャケットのものにまとめる
    private func key(_ song: MuItem) -> String {
        if let id = song.album?.id, !id.isEmpty { return id }
        return albums.first { !$0.art.isEmpty && $0.art == song.art }?.id ?? "art:" + (song.art.isEmpty ? song.id : song.art)
    }

    // MARK: 棚に並べる

    func start(_ player: MuPlayer) {
        self.player = player
        collect()
        follow()
        guard !filling else { return }
        filling = true
        Task { await fill() }
    }

    private func album(_ song: MuItem) -> Album {
        let id = key(song), known = names[id], name = song.album?.name ?? ""
        return Album(id: id, title: known?.first ?? (name.isEmpty ? song.title : name), by: known?.last ?? song.artist, art: song.art)
    }

    private func add(_ list: [Album], front: Bool = false) {
        var have = Set(albums.map(\.id)), new: [Album] = []
        for a in list where !a.id.isEmpty && have.insert(a.id).inserted { new.append(a) }
        guard !new.isEmpty else { return }
        albums = front ? new + albums : Array((albums + new).prefix(80))
    }

    private func collect() {
        guard let player else { return }
        add(player.favorites.filter { $0.kind == "album" }.map { Album(id: $0.id, title: $0.title, by: $0.artist, art: $0.art) })
        for song in player.history.prefix(120) where albums.count < 60 { add([album(song)]) }
    }

    /// ログインしていれば、ライブラリのアルバムも。名前のわからないものは調べる
    private func fill() async {
        guard let player else { return }
        for _ in 0..<40 where !player.signedIn { try? await Task.sleep(for: .milliseconds(500)) }
        if player.signedIn, var page = try? await player.page("FEmusic_liked_albums") {
            for _ in 0..<4 {
                add(page.shelves.flatMap(\.items).filter { $0.kind == "album" }.map { Album(id: $0.id, title: $0.title, by: $0.artist, art: $0.art) })
                let cont = page.shelves.last { !($0.cont ?? "").isEmpty }?.cont ?? page.cont
                guard !cont.isEmpty, albums.count < 80, let next = try? await player.more(cont) else { break }
                page = next
            }
            push()
        }
        let nameless = player.history.compactMap { s -> String? in guard let a = s.album, !a.id.isEmpty, a.name.isEmpty, names[a.id] == nil else { return nil }; return a.id }
        var seen = Set<String>()
        for id in nameless.filter({ seen.insert($0).inserted }).prefix(12) {
            try? await Task.sleep(for: .milliseconds(400))
            guard let page = try? await player.page(id), !page.title.isEmpty else { continue }
            names[id] = [page.title, page.by]
            OrbitEmbed.defaults.set(names, forKey: "mu.albumNames")
            if let i = albums.firstIndex(where: { $0.id == id }) { albums[i].title = page.title; if !page.by.isEmpty { albums[i].by = page.by }; push() }
        }
    }

    // MARK: 曲に合わせる

    /// 曲が替わったら、そのアルバムを出す（ほかの盤をえらんでいるあいだは、そのまま）
    func follow() {
        guard let player else { return }
        if let song = player.current { add([album(song)], front: true) }
        let now = playing
        if shown.isEmpty || shown == was || !albums.contains(where: { $0.id == shown }) { shown = now.isEmpty ? albums.first?.id ?? "" : now }
        was = now
        push()
    }

    func push() {
        guard ready, let web, let player else { return }
        let mine = isPlaying
        var o: [String: Any] = ["shown": shown, "spin": mine && player.playing && !player.waiting, "t": mine ? player.time(at: Date()) : 0, "dur": mine ? player.duration : 0,
                                "big": look == .vinyl ? spill : big, "wide": size == 2, "waves": waves, "name": player.current?.title ?? "", "by": player.current?.artist ?? "",
                                "mine": mine, "on": mine && player.playing, "wait": mine && player.waiting, "run": player.showPlayer, "still": UIAccessibility.isReduceMotionEnabled]
        if sentAlbums != albums { sentAlbums = albums; o["albums"] = albums.map { ["id": $0.id, "title": $0.title, "by": $0.by] } }
        let mark = "\(player.current?.id ?? "")|\(player.lyrics.count)|\(mine)"
        if sentMarks != mark { sentMarks = mark; o["marks"] = mine ? player.lyrics.map(\.t).filter { $0 >= 0 } : []; o["song"] = player.current?.id ?? "" }
        Task { _ = try? await web.callAsyncJavaScript("rec.set(o)", arguments: ["o": o], contentWorld: .page) }
    }

    func frame(foot: CGFloat, head: CGFloat, side: CGFloat) {
        room = ["foot": foot, "head": head, "side": side]
        guard ready, let web else { return }
        Task { [room] in _ = try? await web.callAsyncJavaScript("rec.set(o); dispatchEvent(new Event('resize'))", arguments: ["o": room], contentWorld: .page) }
    }
    @ObservationIgnored private var room: [String: CGFloat] = [:]

    // MARK: 音に合わせる

    /// 波のある見た目を出していて、再生画面が開いているあいだだけ読む
    func listen() {
        guard let player else { return }
        let on = listens && ready && player.showPlayer && (look == .water || look == .vinyl && waves)
        player.onSound = on ? { [weak self] in self?.sound($0, $1, $2, $3) } : nil
        player.listen(on, keep: listens)
    }

    func leave() { player?.onSound = nil; player?.listen(false, keep: listens) }

    private func sound(_ song: String, _ from: Int, _ lo: [Int], _ hi: [Int]) {
        guard ready, let web else { return }
        Task { _ = try? await web.callAsyncJavaScript("window.Sound && Sound.add(o)", arguments: ["o": ["song": song, "from": from, "lo": lo, "hi": hi]], contentWorld: .page) }
    }

    // MARK: かける

    /// 盤・表紙・再生のボタン：鳴っているアルバムなら止める・続ける。ちがうアルバムなら、はじめからかける
    func press() {
        guard let player, let a = current else { return }
        if isPlaying { player.toggle(); return }
        starting?.cancel()
        starting = Task {
            if a.id.hasPrefix("art:") {
                let songs = player.history.filter { key($0) == a.id }
                player.play(songs, source: a.title)
                return
            }
            guard let page = try? await player.page(a.id), !Task.isCancelled else { if !Task.isCancelled { player.say("アルバムを開けませんでした") }; return }
            let songs = page.songs.map { s -> MuItem in var s = s; s.album = .init(name: a.title, id: a.id); if s.art.isEmpty { s.art = a.art }; return s }
            guard !songs.isEmpty else { return player.say("曲が見つかりませんでした") }
            player.play(songs, source: a.title)
        }
    }

    func turn(_ by: Int) {
        guard let i = albums.firstIndex(where: { $0.id == shown }), albums.indices.contains(i + by) else { return }
        shown = albums[i + by].id
        push()
    }

    // MARK: ページ

    func make() -> WKWebView {
        let c = WKWebViewConfiguration()
        c.userContentController.add(MuWeakHandler(self), name: "record")
        let v = WKWebView(frame: .zero, configuration: c)
        v.isOpaque = false
        v.backgroundColor = .black
        v.scrollView.backgroundColor = .black
        v.scrollView.isScrollEnabled = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        v.navigationDelegate = self
        web = v
        load()
        return v
    }

    private func load() {
        ready = false; sentAlbums = []; sentMarks = ""; note("REC \(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) load \(look) web=\(web != nil)")
        let dir = Bundle.main.bundleURL.appending(path: "public/record")
        web?.loadFileURL(dir.appending(path: look.page + ".html"), allowingReadAccessTo: dir)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let o = message.body as? [String: Any], let k = o["k"] as? String else { return }
        if k != "need" { note("REC \(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) \(k) \(o["m"] ?? "") look=\(look) alpha=\(web?.alpha ?? -1) url=\(web?.url?.lastPathComponent ?? "-")") }
        switch k {
        case "ready":
            ready = true
            if !room.isEmpty { frame(foot: room["foot"] ?? 0, head: room["head"] ?? 0, side: room["side"] ?? 0) }
            push(); listen()
        case "open": if let id = o["id"] as? String { Haptic.tick(); shown = id; push() }
        case "browse", "tick": Haptic.tick()
        case "prev": Haptic.tap(); if isPlaying { player?.previous() }
        case "next": Haptic.tap(); if isPlaying { player?.next() }
        case "drop": // 針を盤に下ろした
            Haptic.firm()
            if isPlaying, let player { if let f = o["f"] as? Double, player.duration > 0 { player.seek(f * player.duration) }; if !player.playing { player.toggle() } } else { press() }
        case "rest": if isPlaying, let player, player.playing { Haptic.firm(); player.toggle() } // 針を戻した
        case "disc": Haptic.firm(); press()
        case "seek": if let f = o["f"] as? Double, let player, isPlaying { Haptic.tap(); player.seek(f * player.duration) }
        case "need": for id in o["ids"] as? [String] ?? [] { send(id) }
        case "lost": load()
        case "fail": failed = true
        default: break
        }
    }

    private func send(_ id: String) {
        guard let url = albums.first(where: { $0.id == id }).flatMap({ MuItem.art($0.art, 544) }) else { return }
        Task {
            guard let image = await MuImages.shared.load(url) else { return }
            let text = await Task.detached { () -> String? in
                let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
                let side = min(image.size.width, image.size.height), k = 512 / max(1, side)
                let small = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: f).image { _ in
                    image.draw(in: CGRect(x: (512 - image.size.width * k) / 2, y: (512 - image.size.height * k) / 2, width: image.size.width * k, height: image.size.height * k))
                }
                return small.jpegData(compressionQuality: 0.85)?.base64EncodedString()
            }.value
            guard let text, let web else { return }
            _ = try? await web.callAsyncJavaScript("rec.art(id, 'data:image/jpeg;base64,' + d)", arguments: ["id": id, "d": text], contentWorld: .page)
        }
    }
}

/// ページが画面をつかんだままにならないように
private final class MuWeakHandler: NSObject, WKScriptMessageHandler {
    private weak var to: (any WKScriptMessageHandler)?
    init(_ to: any WKScriptMessageHandler) { self.to = to }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { to?.userContentController(controller, didReceive: message) }
}

private struct MuRecordPage: UIViewRepresentable {
    let model: MuShelfModel
    func makeUIView(context: Context) -> WKWebView { model.make() }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

struct MuRecordFace<More: View>: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    @Environment(\.scenePhase) private var scene
    let insets: EdgeInsets
    /// 下の道具（歌詞・出力先など）の高さ
    let dock: CGFloat
    /// 盤を大きくしているあいだは、下の道具を隠す
    @Binding var big: Bool
    let close: () -> Void
    let giveUp: () -> Void
    @ViewBuilder let more: More
    @State private var model = MuShelfModel()

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, wide = w > h, head = insets.top + 50, foot = wide ? 0 : dock
            // ページ（record.js の layout）と同じ計算：棚の下のはし
            let line = head + min(w * 0.88, h * 0.42), room = h - foot - line
            ZStack(alignment: .topLeading) {
                MuRecordPage(model: model).frame(width: w, height: h)
                    .accessibilityElement(children: model.look == .water ? .ignore : .contain).accessibilityLabel("レコード棚").accessibilityValue(model.current.map { "\($0.title)、\($0.by)" } ?? "")
                    .accessibilityAdjustableAction { model.turn($0 == .increment ? 1 : -1) }
                    .accessibilityAction { model.press() }
                top(wide)
                if model.look != .water {
                    HStack(spacing: 4) { looks; more.frame(width: 44, height: 44) }.frame(maxWidth: .infinity, alignment: .trailing).padding(.top, insets.top + 8).padding(.trailing, max(insets.trailing, 14))
                } else if wide {
                    keys(AnyLayout(VStackLayout(spacing: 9))).frame(maxHeight: .infinity).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, max(insets.trailing, 16))
                } else if model.big {
                    keys(AnyLayout(HStackLayout(spacing: 12))).frame(width: w).padding(.top, h - max(insets.bottom, 14) - 62)
                } else {
                    keys(AnyLayout(VStackLayout(spacing: max(2, min(12, (room - 276) / 5))))).frame(height: room).padding(.top, line).padding(.leading, w - 74)
                }
                if model.albums.isEmpty { Text("聴いた曲のアルバムが、ここに並びます").font(.subheadline).foregroundStyle(.white.opacity(0.6)).frame(width: w).padding(.top, h * 0.3) }
            }
            .onChange(of: geo.size, initial: true) { model.frame(foot: foot, head: head, side: 74) }
        }
        .background(.black)
        .onChange(of: model.big) { withAnimation(MuLook.spring) { big = model.big } }
        .onAppear { nav.hold = true; big = model.big; model.start(player) }
<<<<<<< HEAD
        .onDisappear { nav.hold = false }
        .task {
            guard flagged("auto") else { return }
            for l in [MuRecordLook.desk, .vinyl, .crate, .water, .desk] { try? await Task.sleep(for: .seconds(16)); note("AUTO -> \(l)"); withAnimation(MuLook.spring) { model.look = l } }
        }
=======
        .onDisappear { nav.hold = false; model.leave() }
>>>>>>> a96fa89 (3.6.0 レコードの波を、鳴っている曲の音に合わせる)
        .onChange(of: player.current) { model.follow() }
        .onChange(of: player.playing) { model.push() }
        .onChange(of: player.waiting) { model.push() }
        .onChange(of: player.showPlayer) { model.push(); model.listen() }
        .onChange(of: scene) { if scene == .active { model.push(); model.listen() } }
        .onChange(of: player.lyrics.count) { model.push() }
        .onChange(of: Int(player.position / 5)) { model.push() }
        .onChange(of: model.failed) { if model.failed { player.say("この iPhone では、レコードの画面を出せませんでした"); giveUp() } }
    }

    /// 見た目・大きさ・波をえらぶ
    private var looks: some View {
        Menu {
            Picker("見た目", selection: Binding { model.look } set: { v in withAnimation(MuLook.spring) { model.look = v } }) {
                ForEach(MuRecordLook.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
            if model.look == .water {
                Picker("大きさ", selection: Binding { model.size } set: { v in withAnimation(MuLook.spring) { model.size = v } }) {
                    Label("棚と盤", systemImage: "books.vertical").tag(0); Label("大きい", systemImage: "circle").tag(1); Label("はみ出す", systemImage: "circle.lefthalf.filled").tag(2)
                }
                .pickerStyle(.inline)
            }
            if model.look == .vinyl {
                Picker("大きさ", selection: Binding { model.spill } set: { model.spill = $0 }) {
                    Label("はみ出す", systemImage: "circle.lefthalf.filled").tag(true); Label("全体", systemImage: "circle").tag(false)
                }
                .pickerStyle(.inline)
                Toggle(isOn: Binding { model.waves } set: { model.waves = $0 }) { Label("波", systemImage: "water.waves") }
            }
            if model.look == .water || model.look == .vinyl && model.waves {
                Toggle(isOn: Binding { model.listens } set: { model.listens = $0 }) { Label("音に合わせる", systemImage: "waveform") }
            }
        } label: {
            Image(systemName: "paintpalette.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 38, height: 38).glass(Circle(), interactive: true).frame(width: 44, height: 44).contentShape(Circle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("レコードの見た目")
    }

    private func top(_ wide: Bool) -> some View {
        let mine = model.isPlaying || model.current == nil
        return VStack(spacing: 9) {
            Capsule().fill(.white.opacity(0.6)).frame(width: 40, height: 5)
            if !wide, model.look == .water {
                Text(mine ? [player.current?.title, player.current?.artist].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ・ ") : [model.current?.title, model.current?.by].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ・ "))
                    .font(.footnote.weight(.semibold)).lineLimit(1).foregroundStyle(.white.opacity(0.92)).shadow(color: .black.opacity(0.7), radius: 5).contentTransition(.opacity)
            }
        }
        .padding(.top, 4).padding(.horizontal, 30).padding(.bottom, 8).frame(maxWidth: .infinity).contentShape(Rectangle())
        .onTapGesture { close() }
        .gesture(DragGesture(minimumDistance: 14).onEnded { if $0.translation.height > 30 { Haptic.tap(); close() } })
        .accessibilityElement().accessibilityLabel("再生画面を閉じる").accessibilityAddTraits(.isButton)
        .padding(.top, insets.top)
    }

    private func keys(_ layout: AnyLayout) -> some View {
        let on = model.isPlaying && player.playing
        return layout {
            looks
            key(model.size == 2 ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", ["盤を大きくする", "盤をさらに大きくする", "棚を出す"][min(2, max(0, model.size))], 44) { withAnimation(MuLook.spring) { model.size = (model.size + 1) % 3 } }
            more.frame(width: 44, height: 44)
            key("backward.end.fill", "前の曲", 44) { player.previous() }.disabled(!model.isPlaying).opacity(model.isPlaying ? 1 : 0.4)
            key(on ? "pause.fill" : "play.fill", on ? "一時停止" : model.isPlaying ? "再生" : "このアルバムをかける", 52) { model.press() }
                .overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5) }
                .overlay { if model.isPlaying, player.waiting, player.playing { ProgressView().tint(.white).scaleEffect(1.7) } }
            key("forward.end.fill", "次の曲", 44) { player.next() }.disabled(!model.isPlaying).opacity(model.isPlaying ? 1 : 0.4)
        }
    }

    private func key(_ symbol: String, _ label: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).frame(width: size > 44 ? size : 38, height: size > 44 ? size : 38).glass(Circle(), interactive: true).frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(MuPress()).accessibilityLabel(label)
    }
}
