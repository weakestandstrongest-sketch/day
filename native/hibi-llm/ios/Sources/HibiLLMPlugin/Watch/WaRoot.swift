import SwiftUI
import UIKit

/// 動画のアプリのいちばん外側：5つの画面・下に浮かぶバー・動画の画面
struct WaRoot: View {
    @Bindable var model: WaModel
    @State private var seen: Set<WaModel.Tab> = []

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ForEach(WaModel.Tab.allCases, id: \.self) { tab in
                    if seen.contains(tab) { screen(tab, geo.safeAreaInsets).opacity(model.tab == tab ? 1 : 0).allowsHitTesting(model.tab == tab).accessibilityHidden(model.tab != tab) }
                }
                ForEach(model.path) { p in
                    WaPane(path: p).allowsHitTesting(p.id == model.path.last?.id).accessibilityHidden(p.id != model.path.last?.id).transition(.move(edge: .trailing))
                }
                if !barAway {
                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).frame(height: 130).ignoresSafeArea().allowsHitTesting(false).transition(.opacity)
                    WaBar().padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 0 : 10).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .overlay {
            GeometryReader { geo in
                if let item = model.current, model.tab != .short, !model.typing || model.wide, !(barAway && !model.wide) {
                    WaPlayer(item: item, insets: geo.safeAreaInsets, size: geo.size).ignoresSafeArea()
                }
                if let toast = model.toast {
                    Text(toast).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 12).glass(Capsule())
                        .padding(.horizontal, 30).padding(.bottom, 150).frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                        .transition(.opacity.combined(with: .scale(scale: 0.95))).allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Color.black.ignoresSafeArea())
        .environment(model)
        .tint(.white).preferredColorScheme(.dark)
        .onChange(of: model.tab, initial: true) { seen.insert(model.tab) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in if model.open { withAnimation(MuLook.spring) { model.typing = true } } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation(MuLook.spring) { model.typing = false } }
    }

    private var barAway: Bool { (model.typing && model.tab != .search) || (model.tab == .dm && model.chatting) || model.inStory }

    @ViewBuilder private func screen(_ tab: WaModel.Tab, _ insets: EdgeInsets) -> some View {
        switch tab {
        case .home: WaHome(foot: insets.bottom + 80)
        case .video: WaVideos()
        case .short: WaShorts(insets: insets)
        case .dm: WaSiteView(site: model.site(.dm), foot: 0).padding(.bottom, model.chatting || model.typing ? 0 : 66).ignoresSafeArea(.container, edges: model.chatting ? [] : .bottom)
        case .search: WaSearch()
        }
    }
}

/// 下に浮かぶバー：アイコンだけ
struct WaBar: View {
    @Environment(WaModel.self) private var model
    @Namespace private var space

    var body: some View {
        HStack(spacing: 10) {
            tabs
            Button { pick(.search) } label: { icon(.search).frame(width: 60, height: 60).contentShape(Circle()) }
                .buttonStyle(.plain).glass(Circle(), interactive: true).accessibilityLabel("検索").accessibilityAddTraits(model.tab == .search ? .isSelected : [])
        }
        .padding(.horizontal, 18)
    }

    /// たて長の動画の形（記号にないので、描いて作る）
    private static let short: UIImage = {
        let size = CGSize(width: 20, height: 26)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.set()
            let frame = UIBezierPath(roundedRect: CGRect(x: 2.5, y: 1.5, width: 15, height: 23), cornerRadius: 4.5)
            frame.lineWidth = 2
            frame.stroke()
            let play = UIBezierPath()
            play.move(to: CGPoint(x: 8, y: 9.5)); play.addLine(to: CGPoint(x: 8, y: 16.5)); play.addLine(to: CGPoint(x: 13.6, y: 13)); play.close()
            play.fill()
        }.withRenderingMode(.alwaysTemplate)
    }()

    @ViewBuilder private var tabs: some View {
        let list: [WaModel.Tab] = [.home, .video, .short, .dm]
        if #available(iOS 26.0, *) {
            LensTabs(tabs: list.map { t in
                let n = t == .dm ? model.unread : 0
                return LensTab(id: t.label, symbol: t.symbol, image: t == .short ? Self.short : nil, badge: n, label: n > 0 ? "メッセージ、未読\(n)" : t.label)
            }, selected: model.tab.label, tint: .white) { id in if let t = list.first(where: { $0.label == id }) { pick(t) } }
            .frame(height: LensTabs.height)
        } else {
            HStack(spacing: 0) { ForEach(list, id: \.self) { button($0) } }
                .padding(4).glass(Capsule(), interactive: true)
        }
    }

    private func pick(_ tab: WaModel.Tab) {
        Haptic.tick()
        let away = !model.path.isEmpty
        model.leaveAll()
        if model.tab == tab {
            if away { return }
            if tab == .home { model.site(model.place).again() } else if tab == .dm { model.site(.dm).again() }
            return
        }
        withAnimation(MuLook.spring) { model.tab = tab }
    }

    @ViewBuilder private func icon(_ tab: WaModel.Tab) -> some View {
        let on = model.tab == tab
        if tab == .short {
            // たて長の動画の形
            RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white, lineWidth: on ? 2.6 : 1.8).frame(width: 17, height: 24)
                .overlay { Image(systemName: "play.fill").font(.system(size: 8)) }
        } else {
            Image(systemName: tab.symbol).font(.system(size: 21, weight: on ? .bold : .regular))
        }
    }

    private func button(_ tab: WaModel.Tab) -> some View {
        let on = model.tab == tab
        return Button { pick(tab) } label: {
            icon(tab).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 52)
                .overlay(alignment: .topTrailing) {
                    if tab == .dm, model.unread > 0 {
                        Text("\(min(model.unread, 99))").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(MuLook.accent, in: Capsule()).padding(.trailing, 14).padding(.top, 6)
                    }
                }
                .background { if on { Capsule().fill(.white.opacity(0.14)).matchedGeometryEffect(id: "tab", in: space) } }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel(tab == .dm && model.unread > 0 ? "メッセージ、未読\(model.unread)" : tab.label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 上に浮かぶ、横並びの切りかえ
struct WaSwitch<T: Hashable>: View {
    let options: [(T, String)]
    let now: T
    let pick: (T) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, label in
                let on = value == now
                Button { Haptic.tick(); withAnimation(MuLook.spring) { pick(value) } } label: {
                    Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, 18).frame(height: 36)
                        .background { if on { Capsule().fill(.white).matchedGeometryEffect(id: "on", in: space) } }.contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4).glass(Capsule())
    }
}

/// ホーム：Instagram・X・Threads
struct WaHome: View {
    @Environment(WaModel.self) private var model
    let foot: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            if !model.inStory { HStack(spacing: 8) {
                WaSwitch(options: WaPlace.homes.map { ($0, $0.label) }, now: model.place) { p in if p == model.place { model.site(p).again() } else { model.place = p } }
                Menu {
                    ForEach(model.place.links, id: \.0) { l in Button(l.0, systemImage: l.1) { model.site(model.place).go(l.2) } }
                    Divider()
                    Button("戻る", systemImage: "chevron.backward") { model.site(model.place).web.goBack() }
                    Button("最初のページ", systemImage: "house") { model.site(model.place).go(model.place.url) }
                    Button("読み込み直す", systemImage: "arrow.clockwise") { model.site(model.place).web.reload() }
                } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle()) }
                    .glass(Circle(), interactive: true).accessibilityLabel("メニュー")
            }
            .padding(.vertical, 6).transition(.opacity) }
            ZStack {
                ForEach(WaPlace.homes, id: \.self) { p in
                    if p == model.place { WaSiteView(site: model.site(p), foot: model.inStory ? 0 : foot) }
                }
            }
            .ignoresSafeArea(.container, edges: model.inStory ? [] : .bottom)
        }
    }
}

/// ミュージックの上に重ねる画面
@MainActor
enum WaHost {
    private(set) static weak var model: WaModel?
    /// 終わらせる（次に開くと最初から）
    static func quit() { model?.shut(); model = nil }
    /// 3つのボタンの「戻る」：広げた動画を小さくできたら true
    static func goBack() -> Bool {
        guard let m = model else { return false }
        guard m.wide else { return m.back() }
        withAnimation(MuLook.spring) { m.wide = false }
        return true
    }
    private static var started = false
    private static func watchLeaving() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        // アプリの切り替え画面で上へはらって閉じた：自分で閉じたので、続きには戻らない
        nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { model?.unmark() } }
        // 動画を流したまま別のアプリへ移って1分：見えていないものを片づけて、iPhone に終わらされにくくする
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard model?.watching == true else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(60))
                    guard UIApplication.shared.applicationState == .background, let m = model, m.watching else { return }
                    m.lighten(); EdgeAppHost.sweep(low: true)
                }
            }
        }
    }
    static func make() -> UIViewController {
        OrbitEmbed.embedded = true
        let m = WaModel()
        model = m
        watchLeaving()
        m.revive()
        let h = UIHostingController(rootView: WaRoot(model: m))
        h.view.backgroundColor = .black
        h.overrideUserInterfaceStyle = .dark
        return h
    }
}
