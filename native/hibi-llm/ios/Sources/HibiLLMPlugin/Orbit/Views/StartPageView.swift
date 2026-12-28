import SwiftUI

/// ホーム（新しいタブ）。絵は設定の「ホーム画面」で選ぶ
struct StartPageView: View {
    @Environment(AppModel.self) private var app
    /// 水面では、押したところから波紋が広がる
    @State private var tap: (at: CGPoint, time: Date)?

    var body: some View {
        let look = app.settings.homeLook
        if look == .dots {
            DotsPageView()
        } else {
            GeometryReader { geo in
                let edge = geo.safeAreaInsets
                let size = CGSize(width: geo.size.width + edge.leading + edge.trailing, height: geo.size.height + edge.top + edge.bottom)
                let layout = HomeLayout(look: look, size: size, insets: edge, lift: app.playerAtBottom ? 70 : 0)
                ZStack(alignment: .topLeading) {
                    HomeFace(look: look, layout: layout, moving: !app.showDeck && !app.showShelf, hidden: app.introCover, isPrivate: app.tabs.isPrivate, tap: tap)
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { at in
                            guard look == .water else { return }
                            Haptic.tap()
                            tap = (at, Date())
                        }
                    if layout.roomy {
                        HomeFavorites(circle: look == .water)
                            .frame(width: size.width)
                            .offset(y: layout.rowTop)
                            .opacity(app.introCover ? 0 : 1)
                            .animation(.easeOut(duration: 0.4), value: app.introCover)
                    }
                }
                .animation(BrowserView.spring, value: layout.rowTop)
                .offset(x: -edge.leading, y: -edge.top)
            }
        }
    }
}

/// 点だけのホーム。押したところから点の波紋が広がる。検索は、下の文字か真ん中のボタンから。
private struct DotsPageView: View {
    @Environment(AppModel.self) private var app

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripples: [Ripple] = []
    @State private var finger = FingerDots()
    /// 指が触れているか（ほかの動きに取られて途切れたときも、false に戻る）
    @GestureState private var touching = false

    @State private var began: Date?

    var body: some View {
        GeometryReader { geo in
            DotsPicture(space: app.tabs.currentSpace, active: app.assistant.isRunning, hint: !app.introCover && !app.playerAtBottom, ripples: ripples, finger: finger)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .updating($touching) { _, on, _ in on = true }
                        .onChanged { finger.touch($0.location) }
                        .onEnded { value in
                            finger.lift()
                            // 動かさずにはなした：タップ
                            guard hypot(value.translation.width, value.translation.height) < 10, value.time.timeIntervalSince(began ?? value.time) < 0.5 else { return }
                            // 「タップして検索 ↓」のあたり
                            let words = CGRect(x: geo.size.width / 2 - 110, y: geo.frame(in: .global).maxY - 160, width: 220, height: 160)
                            if words.contains(value.location), !app.playerAtBottom { Haptic.tap(); app.showCommandBar = true } else { ripple(at: value.location) }
                        }
                )
                .onChange(of: touching) { if touching { began = Date() } else { finger.lift() } }
                .accessibilityElement()
                .accessibilityLabel("タップして検索")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { app.showCommandBar = true }
        }
    }

    private func ripple(at point: CGPoint) {
        Haptic.tap()
        guard !reduceMotion else { return }
        let new = Ripple(center: point)
        ripples = ripples.suffix(4) + [new]
        Task {
            try? await Task.sleep(for: .seconds(Ripple.duration + 0.1))
            ripples.removeAll { $0.id == new.id }
        }
    }
}

/// ホームの見た目の写し（タブの一覧や、隣のタブへ送るとき）
struct HomePicture: View {
    @Environment(AppModel.self) private var app
    let space: BrowserSpace

    var body: some View {
        let look = app.settings.homeLook
        if look == .dots {
            DotsPicture(space: space)
        } else {
            GeometryReader { geo in
                HomeFace(look: look, layout: HomeLayout(look: look, size: geo.size, insets: EdgeInsets(top: 59, leading: 0, bottom: 0, trailing: 0)), live: false, isPrivate: space.isPrivate)
            }
        }
    }
}

private struct DotsPicture: View {
    let space: BrowserSpace
    var active = false
    var hint = true
    var ripples: [Ripple] = []
    var finger: FingerDots?

    var body: some View {
        ZStack(alignment: .bottom) {
            AuroraBackground(theme: space.theme, active: active, muted: space.isPrivate, dots: true, ripples: ripples, finger: finger)
            VStack(spacing: 12) {
                if space.isPrivate { Image(systemName: "eyeglasses").font(.title3) }
                Text(space.isPrivate ? "タップして検索（履歴を残しません）" : "タップして検索").font(.subheadline)
                Image(systemName: "arrow.down").font(.footnote.weight(.medium)).opacity(0.7)
            }
            .foregroundStyle(.secondary)
            .padding(.bottom, 78) // 下に浮かぶバーの分
            .opacity(hint ? 1 : 0)
            .animation(.easeOut(duration: 0.4), value: hint)
        }
    }
}

/// サイトのアイコン。ページが教えてくれたもの → サイトの決まった場所にあるもの → 地球の絵、の順
struct SiteIcon: View {
    let url: URL?
    var size: CGFloat = 40
    var border = true

    var body: some View {
        SiteIconImage(list: SiteIcons.candidates(for: url), size: size)
            .id(url?.host)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.26))
            .overlay { if border { RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(Color.primary.opacity(0.08)) } }
    }
}

private struct SiteIconImage: View {
    let list: [URL]
    let size: CGFloat
    @State private var index = 0

    var body: some View {
        AsyncImage(url: list.indices.contains(index) ? list[index] : nil) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else if let error = phase.error {
                globe.onAppear {
                    // 途中でやめただけのとき（すばやくスクロールしたときなど）は、次の候補へ進まない
                    if (error as? URLError)?.code != .cancelled, index < list.count - 1 { index += 1 }
                }
            } else {
                globe
            }
        }
        .id(index)
    }

    private var globe: some View {
        Image(systemName: "globe")
            .font(.system(size: size * 0.62, weight: .light))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// ページが「これがアイコンです」と示した画像の場所を、サイトごとに覚えておく（プライベートでは覚えない）
@MainActor
enum SiteIcons {
    private static let key = "site.icons"
    private static var saved: [String: String] = OrbitEmbed.defaults.dictionary(forKey: key) as? [String: String] ?? [:]

    static func record(_ icon: String, for url: URL) {
        guard let host = url.host, icon.hasPrefix("https://"), icon.count < 600, saved[host] != icon else { return }
        if saved.count > 400 { saved.removeAll() }
        saved[host] = icon
        OrbitEmbed.defaults.set(saved, forKey: key)
    }

    static func candidates(for url: URL?) -> [URL] {
        guard let url, let host = url.host, let scheme = url.scheme, scheme.hasPrefix("http") else { return [] }
        return [saved[host], "\(scheme)://\(host)/apple-touch-icon.png", "\(scheme)://\(host)/favicon.ico"].compactMap { $0.flatMap(URL.init(string:)) }
    }

    static let script = #"""
    var best = '', score = -1;
    document.querySelectorAll('link[rel~="icon"], link[rel^="apple-touch-icon"]').forEach(function (l) {
      if (!/^https:/.test(l.href) || /svg/.test(l.type) || /\.svg([?#]|$)/.test(l.href)) return;
      var s = parseInt(l.getAttribute('sizes')) || (/apple/.test(l.rel) ? 180 : 32);
      if (s <= 512 && s > score) { score = s; best = l.href; }
    });
    return best;
    """#
}
