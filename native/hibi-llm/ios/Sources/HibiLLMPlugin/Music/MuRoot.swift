import SwiftUI
import UIKit
import WebKit

/// ミュージックのいちばん外側：4つの画面・下に浮かぶバー・再生画面
struct MuRoot: View {
    let player: MuPlayer
    @State private var nav = MuNav()
    @State private var pull: CGFloat = 0
    /// プレイリストを選ぶ画面を閉じたあと、ログインの画面を出す
    @State private var login = false
    @State private var seen: Set<MuNav.Tab> = [.home]

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ForEach(MuNav.Tab.allCases, id: \.self) { tab in
                    if seen.contains(tab) { stack(tab).opacity(nav.tab == tab ? 1 : 0).allowsHitTesting(nav.tab == tab).accessibilityHidden(nav.tab != tab) }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom).frame(height: 150).ignoresSafeArea().allowsHitTesting(false)
                MuBar(open: open).padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 0 : 10)
            }
        }
        .overlay { above }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(MuGround())
        .environment(player).environment(nav)
        .tint(.white).preferredColorScheme(.dark)
        .onChange(of: nav.tab, initial: true) { seen.insert(nav.tab); nav.small = false }
        .onAppear {
            MuHost.back = {
                if player.showPlayer { close(); return true }
                if !(nav.paths[nav.tab] ?? []).isEmpty { nav.paths[nav.tab]?.removeLast(); return true }
                return false
            }
        }
        .sheet(item: Bindable(player).adding, onDismiss: { if login { login = false; nav.showAccount = true } }) { song in
            MuAddSheet(song: song) { login = true }.environment(player).preferredColorScheme(.dark)
        }
        .sheet(isPresented: Bindable(nav).showAccount) { MuAccount().environment(player).preferredColorScheme(.dark) }
    }

    /// 再生画面とお知らせ。画面の端まで使うので、下の画面の並びに影響しないよう別の層に置く
    private var above: some View {
        GeometryReader { geo in
            let i = geo.safeAreaInsets, h = geo.size.height + i.top + i.bottom
            MuNowPlaying(insets: i, close: close)
                .frame(width: geo.size.width + i.leading + i.trailing, height: h)
                .contentShape(Rectangle())
                .clipShape(RoundedRectangle(cornerRadius: pull > 0 || !player.showPlayer ? 44 : 0, style: .continuous))
                .offset(x: -i.leading, y: (player.showPlayer ? pull : h + 20) - i.top)
                .gesture(drag(h), including: player.showPlayer ? (nav.hold ? .subviews : .all) : .none)
                .allowsHitTesting(player.showPlayer)
                .accessibilityHidden(!player.showPlayer)
            if let toast = player.toast {
                Text(toast).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 12).glass(Capsule())
                    .padding(.horizontal, 30).padding(.bottom, player.showPlayer ? 60 : 140)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                    .transition(.opacity.combined(with: .scale(scale: 0.95))).allowsHitTesting(false)
            }
        }
    }

    private func stack(_ tab: MuNav.Tab) -> some View {
        NavigationStack(path: nav.binding(tab)) {
            Group {
                switch tab {
                case .home: MuHomeView()
                case .explore: MuExploreView()
                case .library: MuLibraryView()
                case .search: MuSearchView()
                }
            }
            .navigationDestination(for: MuRoute.self) { route in
                switch route {
                case .item(let item): MuDetail(item: item)
                case .page(let id, let params, let title): MuListPage(id: id, params: params, title: title)
                case .liked: MuLocalList(liked: true)
                case .history: MuLocalList(liked: false)
                }
            }
        }
    }

    private func open() { Haptic.tap(); player.loadLyrics(); withAnimation(MuLook.spring) { player.showPlayer = true } }
    private func close() { withAnimation(MuLook.spring) { player.showPlayer = false; pull = 0 } }

    /// 下へ引いて閉じる
    private func drag(_ h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { v in if pull > 0 || (v.translation.height > abs(v.translation.width) && v.translation.height > 0) { pull = max(0, v.translation.height) } }
            .onEnded { v in if pull > 0, v.translation.height > h * 0.22 || v.predictedEndTranslation.height > h * 0.55 { Haptic.tap(); close() } else { withAnimation(MuLook.spring) { pull = 0 } } }
    }
}

/// 下に浮かぶバー：ふだんは「ミニプレーヤー」と「4つのタブ」。読み進めているあいだは1段にまとまる
struct MuBar: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    let open: () -> Void
    @Namespace private var space

    var body: some View {
        let small = nav.small && player.current != nil
        VStack(spacing: 8) {
            if !small, player.current != nil { mini(false).matchedGeometryEffect(id: "mini", in: space) }
            HStack(spacing: 8) {
                if small {
                    MuCircle(symbol: nav.tab.symbol, label: "バーを広げる", size: 52) { withAnimation(MuLook.spring) { nav.small = false } }
                    mini(true).matchedGeometryEffect(id: "mini", in: space)
                } else {
                    tabs
                }
                MuCircle(symbol: "magnifyingglass", label: "検索", size: small ? 52 : 60, on: nav.tab == .search) { pick(.search) }
            }
        }
        .padding(.horizontal, 18)
        .animation(MuLook.spring, value: player.current == nil)
    }

    @ViewBuilder private var tabs: some View {
        let list: [MuNav.Tab] = [.home, .explore, .library]
        if #available(iOS 26.0, *) {
            LensTabs(tabs: list.map { LensTab(id: $0.label, title: $0.label, symbol: $0.symbol) }, selected: nav.tab.label, tint: MuLook.accent) { id in
                guard let tab = list.first(where: { $0.label == id }) else { return }
                Haptic.tick()
                withAnimation(MuLook.spring) { pick(tab) }
            }
            .frame(height: LensTabs.height)
        } else {
            HStack(spacing: 0) { ForEach(list, id: \.self) { tab in button(tab) } }
                .padding(4).glass(Capsule(), interactive: true)
        }
    }

    private func pick(_ tab: MuNav.Tab) { if nav.tab == tab { nav.paths[tab] = [] } else { nav.tab = tab } }

    private func button(_ tab: MuNav.Tab) -> some View {
        let on = nav.tab == tab
        return Button { Haptic.tick(); withAnimation(MuLook.spring) { pick(tab) } } label: {
            VStack(spacing: 3) { Image(systemName: tab.symbol).font(.system(size: 20)); Text(tab.label).font(.system(size: 10, weight: .semibold)) }
                .foregroundStyle(on ? MuLook.accent : .white).frame(maxWidth: .infinity).frame(height: 52)
                .background { if on { Capsule().fill(.white.opacity(0.12)).matchedGeometryEffect(id: "tab", in: space) } }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func mini(_ small: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    MuArt(url: player.current?.art(160)).frame(width: small ? 32 : 40, height: small ? 32 : 40).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                        if !small { Text(player.current?.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("再生画面を開く：\(player.current?.title ?? "")")
            key(player.playing ? "pause.fill" : "play.fill", player.playing ? "一時停止" : "再生") { player.toggle() }
            if !small { key("forward.fill", "次の曲") { player.next() } }
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(height: small ? 52 : 58).glass(Capsule(), interactive: true)
        .simultaneousGesture(DragGesture(minimumDistance: 14).onEnded { v in
            if v.translation.height < -20 { open() } else if v.translation.width < -50 { Haptic.tap(); player.next() } else if v.translation.width > 50 { Haptic.tap(); player.previous() }
        })
    }

    private func key(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: 19)).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 44).contentShape(Rectangle()) }.buttonStyle(MuPress()).accessibilityLabel(label)
    }
}

/// ログイン（yoi と同じ場所に覚えるので、yoi で済んでいればそのまま）
struct MuAccount: View {
    @Environment(MuPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var web = false

    var body: some View {
        NavigationStack {
            Group {
                if web { MuLogin() } else {
                    VStack(spacing: 18) {
                        Group { if player.accountArt.isEmpty { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary) } else { MuArt(url: URL(string: player.accountArt), round: true).clipShape(Circle()) } }.frame(width: 84, height: 84)
                        Text(player.signedIn ? (player.account.isEmpty ? "ログインしています" : player.account) : "ログインしていません").font(.title2.bold())
                        Text(player.signedIn ? "おすすめとライブラリは、この YouTube のアカウントのものです。♡ を押した曲は、YouTube Music の「高く評価した曲」に入ります。" : "ログインしなくても聴けます。ログインすると、あなたのプレイリストやおすすめが出ます。yoi で YouTube にログインしていれば、そのまま使えます。").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if !player.signedIn { Button("YouTube にログイン") { web = true }.buttonStyle(.borderedProminent).tint(MuLook.accent).foregroundStyle(MuLook.ink).controlSize(.large).buttonBorderShape(.capsule) }
                        Button("読み込み直す") { Task { try? await player.engine.reopen() }; dismiss() }.foregroundStyle(.secondary)
                    }
                    .padding(28)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { if web { Task { try? await player.engine.reopen() } }; dismiss() } } }
            .toolbarTitleDisplayMode(.inline)
        }
        .presentationDetents(web ? [.large] : [.medium, .large])
    }
}

struct MuLogin: UIViewRepresentable {
    var to = "https://music.youtube.com/"
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let v = WKWebView(frame: .zero, configuration: config)
        var c = URLComponents(string: "https://accounts.google.com/ServiceLogin")!
        c.queryItems = [.init(name: "service", value: "youtube"), .init(name: "continue", value: to)]
        v.load(URLRequest(url: c.url!))
        return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// ひび手帳に重ねる画面
@MainActor
enum MuHost {
    private static var player: MuPlayer?
    /// プレーヤー。ミュージックを開く前でも、ドライブの板から使える
    static func ready() -> MuPlayer {
        if let player { return player }
        OrbitEmbed.embedded = true // 保存先は yoi と同じ（ひび手帳のバックアップにも入る）
        let p = MuPlayer()
        player = p
        return p
    }
    /// 終わらせる：音を止めて、裏のページを片づける。いまの曲の並びは保存してあるので、次に開くと続きから
    static func quit() {
        guard let p = player else { return }
        p.halt()
        DriveController.dropTune()
        p.engine.shut()
        back = nil
        player = nil
    }
    static func stage(_ on: Bool) { player?.onStage = on }
    static func halt() { player?.halt() }
    static var playing: Bool { player?.playing ?? false }
    /// 再生画面を出す（曲があるときだけ）
    static func reveal() { if let p = player, p.current != nil { p.showPlayer = true } }
    /// いまの曲（ホーム画面の通知に出す）。何もなければ空
    static var now: [String: Any] {
        guard let p = player, let song = p.current else { return [:] }
        return ["title": song.title, "artist": song.artist, "art": song.art, "playing": p.playing]
    }
    static func press(_ key: String) {
        guard let p = player, p.current != nil else { return }
        switch key { case "toggle": p.toggle(); case "next": p.next(); case "prev": p.previous(); default: break }
    }
    /// 3つのボタンの「戻る」：再生画面・奥の画面を1つ戻れたら true
    static var back: (() -> Bool)?

    static func make() -> UIViewController {
        let p = ready()
        let h = UIHostingController(rootView: MuRoot(player: p))
        h.view.backgroundColor = .black
        h.overrideUserInterfaceStyle = .dark
        return h
    }
}
