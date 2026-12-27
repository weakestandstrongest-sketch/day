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

/// レコード：これから流れる曲の盤と、回る盤。絵は record/（ひび手帳のページ）が描く。「水面」のボタンはここで重ね、ほかの見た目のボタンはページの中にある
@MainActor
@Observable
final class MuShelfModel: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct Album: Equatable { var id: String; var title: String; var by: String; var art: String }
    private(set) var albums: [Album] = []
    /// 表紙を向けている盤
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
    @ObservationIgnored private var sentAlbums: [Album] = []
    @ObservationIgnored private var sentMarks = ""
    /// 棚の盤が、再生キューの何番目か
    @ObservationIgnored private var places: [String: Int] = [:]

    var current: Album? { albums.first { $0.id == shown } }
    /// いま鳴っている曲
    private(set) var playing = ""
    var isPlaying: Bool { !shown.isEmpty && shown == playing }

    // MARK: 棚に並べる

    func start(_ player: MuPlayer) { self.player = player; follow() }

    /// 棚は「次に再生」と同じ並び：まんなかがいまの曲、右へ次の曲から順に。左は、その前の曲
    /// 曲が替わったら、その盤を出す（ほかの盤をえらんでいるあいだは、そのまま）
    func follow() {
        guard let player else { return }
        var times: [String: Int] = [:], list: [Album] = [], at: [String: Int] = [:], now = ""
        for (i, e) in player.queue.enumerated() {
            let n = times[e.item.id, default: 0]; times[e.item.id] = n + 1 // 同じ曲が2回入っていることもある
            let id = n == 0 ? e.item.id : "\(e.item.id)#\(n)"
            if i == player.index { now = id }
            guard i >= player.index - 20, i <= player.index + 60 else { continue }
            list.append(Album(id: id, title: e.item.title, by: e.item.artist, art: e.item.art)); at[id] = i
        }
        if albums != list { albums = list }
        places = at; playing = now
        if shown.isEmpty || shown == was || at[shown] == nil { shown = now }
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

    /// 盤・表紙・再生のボタン：鳴っている曲なら止める・続ける。ちがう曲なら、並びはそのままで、そこへ飛ぶ
    func press() {
        guard let player else { return }
        if isPlaying { player.toggle() } else if let i = places[shown] { player.jump(to: i) }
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
        ready = false; sentAlbums = []; sentMarks = ""
        let dir = Bundle.main.bundleURL.appending(path: "public/record")
        web?.loadFileURL(dir.appending(path: look.page + ".html"), allowingReadAccessTo: dir)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let o = message.body as? [String: Any], let k = o["k"] as? String else { return }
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
                if model.albums.isEmpty { Text("これから流れる曲が、ここに並びます").font(.subheadline).foregroundStyle(.white.opacity(0.6)).frame(width: w).padding(.top, h * 0.3) }
            }
            .onChange(of: geo.size, initial: true) { model.frame(foot: foot, head: head, side: 74) }
        }
        .background(.black)
        .onChange(of: model.big) { withAnimation(MuLook.spring) { big = model.big } }
        .onAppear { nav.hold = true; big = model.big; model.start(player) }
        .onDisappear { nav.hold = false; model.leave() }
        .onChange(of: player.queue) { model.follow() }
        .onChange(of: player.index) { model.follow() }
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
            key(on ? "pause.fill" : "play.fill", on ? "一時停止" : model.isPlaying ? "再生" : "この曲をかける", 52) { model.press() }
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
