import SwiftUI
import UIKit

/// 画面全体。ページが画面いっぱいに広がり、下に小さなガラスのバーが浮かぶ。
/// バーを左右に送ると隣のタブ、上に送るとタブの一覧。左端からはサイドバー、最後のタブの先にはブックマーク。
struct BrowserView: View {
    @Environment(AppModel.self) private var app
    /// サイドバーを引いている量
    @State private var drag: CGFloat = 0
    /// バーを左右に送っている量（隣のタブへ）
    @State private var slide: CGFloat = 0
    /// バーを上に送っている量（0…1。タブの一覧へ）
    @State private var lift: CGFloat = 0

    /// 最後にバーを送ったとき（送ったのを、押したと取りちがえないように）
    @State private var slid = SlideStamp()

    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.86)

    var body: some View {
        @Bindable var app = app
        ZStack {
            GeometryReader { geo in
                let side = min(geo.size.width * 0.84, 340)
                let progress = min(1, max(0, (app.showSidebar ? 1 : 0) + drag / side))
                ZStack(alignment: .leading) {
                    AuroraBackground(theme: app.tabs.currentSpace.theme, active: app.assistant.isRunning, muted: app.tabs.isPrivate)

                    if progress > 0 {
                        SidebarView()
                            .frame(width: side)
                            .offset(x: (progress - 1) * side * 0.35)
                            .opacity(Double(progress))
                            .allowsHitTesting(app.showSidebar)
                    }

                    stage(geo, sidebar: side, progress: progress)
                        .scaleEffect(1 - 0.08 * progress, anchor: .leading)
                        .offset(x: progress * side)

                    if !app.showSidebar && !app.showCommandBar && !app.showDeck && !app.showShelf && app.tabs.pickingTabID == nil {
                        edgeStrips(side)
                    }
                }
            }
            .ignoresSafeArea(app.showAssistant ? [] : .keyboard, edges: .bottom)

            if app.showCommandBar {
                CommandBarView()
                    .transition(.opacity)
                    .zIndex(10)
            }
            if let article = app.reader {
                ReaderView(article: article)
                    .transition(.move(edge: .bottom))
                    .zIndex(20)
            }
            if app.introCover {
                LaunchIntroView()
                    .zIndex(100)
            }
        }
        .animation(Self.spring, value: app.showSidebar)
        .animation(Self.spring, value: app.showAssistant)
        .animation(Self.spring, value: app.assistantExpanded)
        .animation(Self.spring, value: app.showDeck)
        .animation(Self.spring, value: app.showShelf)
        .animation(Self.spring, value: app.reader?.id)
        .overlay(alignment: .bottom) { toast }
        .animation(.snappy, value: app.toast)
        // 単独のアプリでは、画面が出たらすぐ開いたときのアニメーション（ひび手帳の中では、yoi が出きってから）
        .onAppear { if !OrbitEmbed.embedded { app.startIntro() } }
        .animation(.easeOut(duration: 0.2), value: app.showCommandBar)
        .animation(.snappy(duration: 0.28), value: app.tabs.chromeCollapsed)
        .sheet(isPresented: $app.showSettings) { SettingsView().environment(app) }
        .sheet(isPresented: $app.showPageMenu) {
            PageMenuSheet()
                .environment(app)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(36)
        }
        .sheet(isPresented: $app.showSkills) { SkillsView().environment(app) }
        .sheet(isPresented: $app.showDownloads) {
            NavigationStack { DownloadsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { app.showDownloads = false } } } }
                .environment(app)
        }
        .sheet(isPresented: $app.showModels) {
            NavigationStack {
                ModelManagerView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { app.showModels = false } } }
            }
            .environment(app)
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let toast = app.toast {
            Label(toast, systemImage: app.toastIcon ?? (toast.contains("外し") ? "star.slash" : "star.fill"))
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .multilineTextAlignment(.leading)
                .glass(Capsule())
                .padding(.horizontal, 20)
                .padding(.bottom, app.playerAtBottom ? 156 : 88)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    // MARK: Stage

    @ViewBuilder
    private func stage(_ geo: GeometryProxy, sidebar: CGFloat, progress: CGFloat) -> some View {
        if app.showAssistant {
            assistantStage(height: geo.size.height)
        } else {
            let width = geo.size.width
            let shelf = app.showShelf ? -width * 0.84 : 0
            let k = app.showDeck ? 1 : lift
            ZStack {
                if app.showShelf || (slide < 0 && isLast) {
                    BookshelfView()
                        .padding(.leading, width * 0.16 + 14)
                        .opacity(app.showShelf ? 1 : min(1, Double(-slide / 120)))
                        .allowsHitTesting(app.showShelf)
                }
                neighbors(width)
                page(geo)
                    // 画面の端（時計やホームバーの下）まで含めて切り抜く
                    .mask { RoundedRectangle(cornerRadius: corner(progress, k), style: .continuous).ignoresSafeArea() }
                    // 黒い地の上でも、ページの端がわかるように
                    .overlay { RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1).opacity(corner(progress, k) > 0 ? 1 : 0).ignoresSafeArea().allowsHitTesting(false) }
                    .shadow(color: .black.opacity(app.showShelf || slide != 0 || progress > 0 ? 0.35 : 0), radius: 18)
                    .scaleEffect(1 - (1 - TabDeckView.scale) * k)
                    .offset(x: slide + shelf)
                    .opacity(app.showDeck ? 0 : 1)
                    .allowsHitTesting(!app.showDeck && !app.showShelf)

                if app.showShelf { shelfHandle(width) }
                if app.showDeck {
                    TabDeckView(size: CGSize(width: width, height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom))
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                bar(width)
                    .padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 0 : 10)
            }
            .overlay {
                let top = app.settings.playerOnTop
                ZStack {
                    if app.showsPlayer && !app.introCover && !app.showDeck && !app.showShelf && !app.tabs.chromeCollapsed {
                        MiniPlayerView(height: geo.size.height)
                            .transition(.move(edge: top ? .top : .bottom).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top ? .top : .bottom)
                .padding(.top, 6)
                .padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 60 : 70) // バーの上
                .animation(Self.spring, value: app.showsPlayer)
            }
            .overlay { if app.showSidebar { sidebarCatcher(sidebar) } }
        }
    }

    private var isLast: Bool { app.tabs.currentSpaceTabs.last?.id == app.tabs.current?.id }

    private func corner(_ progress: CGFloat, _ k: CGFloat) -> CGFloat {
        slide != 0 || app.showShelf || progress > 0 || k > 0 ? 44 : 0
    }

    /// 画面いっぱいのページ
    private func page(_ geo: GeometryProxy) -> some View {
        let tab = app.tabs.current
        return ZStack {
            if let tab, !tab.isBlank {
                WebViewContainer(webView: tab.webView, insets: UIEdgeInsets(top: geo.safeAreaInsets.top, left: 0, bottom: geo.safeAreaInsets.bottom + 58, right: 0), gestures: pageGestures(tab))
                    .id(tab.id)
                    .ignoresSafeArea()
                    .overlay(alignment: .top) {
                        // 時計や電池の文字が、ページの文字と重ならないように
                        Rectangle().fill(.ultraThinMaterial)
                            .frame(height: geo.safeAreaInsets.top)
                            .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .top) { LoadBar(tab: tab).id(tab.id).padding(.top, -2) }
                    .overlay { PullDrop(pull: tab.pull, top: geo.safeAreaInsets.top).id(tab.id) }
            } else {
                StartPageView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if app.assistant.isRunning {
                GlowBorder(shape: RoundedRectangle(cornerRadius: 44, style: .continuous)).ignoresSafeArea()
            }
        }
    }

    private func pageGestures(_ tab: BrowserTab) -> PageGestures {
        var g = PageGestures()
        if app.settings.swipeAnywhere {
            g.swipe = { back in Haptic.tap(); if back { tab.goBack() } else { tab.goForward() } }
            g.canGoBack = { [weak tab] in tab?.webView.canGoBack ?? false }
            g.canGoForward = { [weak tab] in tab?.webView.canGoForward ?? false }
        }
        if app.settings.tabGestures { g.pinchIn = { openDeck() } }
        return g
    }

    private func openDeck() {
        Haptic.firm()
        Task {
            // いまのページの写真を撮る。重いページでは待ちすぎず、先に一覧を出す
            if let tab = app.tabs.current {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    var finished = false
                    let finish = { if !finished { finished = true; done.resume() } }
                    Task { @MainActor in await tab.captureThumbnail(); finish() }
                    Task { @MainActor in try? await Task.sleep(nanoseconds: 350_000_000); finish() }
                }
            }
            app.showDeck = true
            lift = 0
        }
    }

    /// 送っているあいだだけ見える、両隣のタブ
    @ViewBuilder
    private func neighbors(_ width: CGFloat) -> some View {
        let list = app.tabs.currentSpaceTabs
        if slide != 0, let i = list.firstIndex(where: { $0.id == app.tabs.current?.id }) {
            let next = slide < 0 ? i + 1 : i - 1
            if list.indices.contains(next) {
                TabPicture(tab: list[next])
                    .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
                    .offset(x: slide + (slide < 0 ? width + 12 : -width - 12))
                    .ignoresSafeArea()
            }
        }
    }

    private func bar(_ width: CGFloat) -> some View {
        FloatingBar(openDeck: openDeck, slid: slid)
            .background(GeometryReader { g in
                let f = g.frame(in: .global)
                Color.clear
                    .onAppear { app.barFrame = f; app.barCorner = f.height / 2 }
                    .onChange(of: f) { app.barFrame = f; app.barCorner = f.height / 2 }
            })
            // 出入りのとき（と、開いたときのアニメーションのあいだ）は下にしまう
            .offset(y: app.barTucked || app.introCover ? 160 : 0)
            .opacity(app.barTucked || app.introCover ? 0 : 1)
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: app.barTucked || app.introCover)
            // 送り始めたら、下のボタンは押したことにしない
            .highPriorityGesture(barDrag(width), including: app.settings.tabGestures && app.tabs.pickingTabID == nil ? .all : .subviews)
    }

    private func barDrag(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                slid.at = Date()
                guard !app.showDeck, !app.showShelf else { return }
                let x = value.translation.width, y = value.translation.height
                if lift == 0, slide != 0 || abs(x) > abs(y) {
                    let first = app.tabs.currentSpaceTabs.first?.id == app.tabs.current?.id
                    slide = x > 0 && first ? x * 0.25 : x
                } else if y < 0 || lift > 0 {
                    lift = min(1, max(0, -y / 260))
                }
            }
            .onEnded { value in
                slid.at = Date()
                guard !app.showDeck, !app.showShelf else { return }
                if lift > 0 {
                    if lift > 0.22 || value.predictedEndTranslation.height < -170 { openDeck() } else { withAnimation(Self.spring) { lift = 0 } }
                    return
                }
                let x = value.translation.width, far = value.predictedEndTranslation.width
                let step = x < -width * 0.24 || far < -width * 0.6 ? 1 : x > width * 0.24 || far > width * 0.6 ? -1 : 0
                finishSlide(step, width)
            }
    }

    /// 隣のタブへ送りきる（最後のタブの先はブックマーク）
    private func finishSlide(_ step: Int, _ width: CGFloat) {
        if step == 1, isLast {
            Haptic.tap()
            withAnimation(Self.spring) { slide = 0; app.showShelf = true }
            return
        }
        let list = app.tabs.currentSpaceTabs
        guard step != 0, let i = list.firstIndex(where: { $0.id == app.tabs.current?.id }), list.indices.contains(i + step) else {
            withAnimation(Self.spring) { slide = 0 }
            return
        }
        Haptic.tap()
        withAnimation(.easeOut(duration: 0.2)) { slide = CGFloat(-step) * (width + 12) } completion: {
            app.tabs.select(list[i + step])
            slide = 0
        }
    }

    /// ブックマークを出しているあいだの、左に残ったページ（押すか右へ送ると戻る）
    private func shelfHandle(_ width: CGFloat) -> some View {
        HStack {
            Color.black.opacity(0.001)
                .frame(width: width * 0.16)
                .overlay(alignment: .trailing) { Capsule().fill(.white.opacity(0.7)).frame(width: 5, height: 44).padding(.trailing, 7) }
                .contentShape(Rectangle())
                .onTapGesture { app.showShelf = false }
            Spacer(minLength: 0)
        }
        .gesture(DragGesture(minimumDistance: 10, coordinateSpace: .global).onEnded { if $0.translation.width > 40 { app.showShelf = false } })
        .accessibilityElement()
        .accessibilityLabel("ブックマークを閉じる")
        .accessibilityAddTraits(.isButton)
    }

    private func sidebarCatcher(_ side: CGFloat) -> some View {
        Color.black.opacity(0.001)
            .ignoresSafeArea()
            .onTapGesture { app.showSidebar = false }
            .gesture(
                // 指の動きは画面全体の座標で測る（動いているカードの座標で測ると、ガクガクする）
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { drag = min(0, $0.translation.width) }
                    .onEnded { value in
                        let close = value.translation.width < -side * 0.25 || value.predictedEndTranslation.width < -side * 0.5
                        withAnimation(Self.spring) {
                            drag = 0
                            if close { app.showSidebar = false }
                        }
                    }
            )
    }

    // MARK: AI（ページと上下に並べる・全画面）

    private func assistantStage(height: CGFloat) -> some View {
        let tab = app.tabs.current
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 8) {
            if app.assistantExpanded {
                pageStrip(tab)
            } else {
                ZStack {
                    if let tab, !tab.isBlank { WebViewContainer(webView: tab.webView).id(tab.id) } else { StartPageView() }
                }
                .frame(maxWidth: .infinity)
                .frame(height: max(140, height * 0.36))
                .clipShape(shape)
                .overlay { if app.assistant.isRunning { GlowBorder(shape: shape) } else { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1) } }
            }
            AssistantPanel()
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    /// AI を全画面にしているあいだの、ページの小さな帯。
    private func pageStrip(_ tab: BrowserTab?) -> some View {
        Button {
            app.assistantExpanded = false
        } label: {
            HStack(spacing: 10) {
                if let tab, !tab.isBlank { SiteIcon(url: tab.url, size: 22) } else { Image(systemName: "sparkles") }
                Text(tab?.displayTitle ?? "新しいタブ").font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "rectangle.split.1x2").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .glass(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: 左端・右端

    private func edgeStrips(_ side: CGFloat) -> some View {
        HStack {
            Color.clear
                .frame(width: 20)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .global)
                        .onChanged { drag = max(0, $0.translation.width) }
                        .onEnded { value in
                            let open = value.translation.width > side * 0.28 || value.predictedEndTranslation.width > side * 0.6
                            withAnimation(Self.spring) {
                                drag = 0
                                if open { app.showSidebar = true }
                            }
                        }
                )
            Spacer()
            // ひび手帳の中では、右端からのスワイプはひび手帳へ戻る動き（ひび手帳の側で受け取る）
        }
        .padding(.bottom, 90)
    }
}

/// 下に浮かぶガラスのバー：戻る・タブ・検索・メニュー。
/// ホームではアーカイブ・検索・設定、タブの一覧では新しいタブも。ブックマークでは右下の＋だけ。
struct FloatingBar: View {
    @Environment(AppModel.self) private var app
    let openDeck: () -> Void
    let slid: SlideStamp
    @State private var adding = false
    @State private var importing = false

    var body: some View {
        let tab = app.tabs.current
        Group {
            if app.tabs.pickingTabID != nil {
                PickerBar()
            } else if app.showShelf {
                HStack { Spacer(); addBookmark(tab) }
                    .padding(.horizontal, 24)
            } else if !app.showDeck, tab?.isBlank ?? true, app.settings.tabGestures {
                // 点のホームのほかは、検索欄を横に長く
                let wide = app.settings.homeLook != .dots
                HStack(spacing: 10) {
                    round("archivebox", "アーカイブ") { app.showArchive = true }
                    if !wide { Spacer() }
                    pill(nil, wide: wide)
                    if !wide { Spacer() }
                    round("gearshape", "設定") { app.showSettings = true }
                }
                .padding(.horizontal, wide ? 18 : 24)
            } else if app.showDeck {
                HStack(spacing: 10) {
                    round("archivebox", "アーカイブ") { app.showArchive = true }
                    pill(nil)
                    round("plus", "新しいタブ") { app.openBlankTab() }
                    round("gearshape", "設定") { app.showSettings = true }
                }
            } else {
                let small = app.tabs.chromeCollapsed && app.settings.scrollBar != .stay
                HStack(spacing: 10) {
                    if !small {
                        if tab?.canGoBack ?? false { round("chevron.backward", "戻る") { tab?.goBack() }.transition(.scale.combined(with: .opacity)) }
                        round("square.on.square", "タブの一覧", action: openDeck)
                            .contextMenu {
                                Button { app.openBlankTab() } label: { Label("新しいタブ", systemImage: "plus") }
                                Button { app.tabs.newTab(in: BrowserSpace.privateID) } label: { Label("プライベートタブ", systemImage: "eyeglasses") }
                                if let tab { Button(role: .destructive) { app.tabs.close(tab) } label: { Label("このタブを閉じる", systemImage: "xmark") } }
                            }
                    }
                    pill(tab, small: small)
                    if !small { round("ellipsis", "メニュー") { app.showPageMenu = true } }
                }
                .offset(y: small && app.settings.scrollBar == .hide ? 120 : 0)
                .animation(.snappy(duration: 0.25), value: tab?.canGoBack)
            }
        }
        .sheet(isPresented: Binding(get: { app.showArchive }, set: { app.showArchive = $0 })) { ArchiveView().environment(app) }
        .sheet(isPresented: $adding) { FavoriteEditor().environment(app) }
        .sheet(isPresented: $importing) { BookmarkImportView().environment(app) }
    }

    private func addBookmark(_ tab: BrowserTab?) -> some View {
        Menu {
            Button { importing = true } label: { Label("ファイルから読み込む", systemImage: "square.and.arrow.down") }
            Button { adding = true } label: { Label("URL を入れて追加", systemImage: "link") }
            if let tab, !tab.isBlank, !app.history.isFavorite(tab.url) {
                Button { app.toggleFavoriteForCurrentPage() } label: { Label("いまのページを追加", systemImage: "bookmark") }
            }
        } label: {
            Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.primary)
                .frame(width: 50, height: 50).contentShape(Circle())
                .glass(Circle(), interactive: true)
        }
        .accessibilityLabel("ブックマークを追加")
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            guard !slid.recent else { return }
            Haptic.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 50, height: 50)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }

    /// 真ん中の長いボタン。小さくなったときはサイトの名前を出す
    private func pill(_ tab: BrowserTab?, small: Bool = false, wide: Bool = false) -> some View {
        Button {
            guard !slid.recent else { return }
            if small { app.tabs.chromeCollapsed = false } else { Haptic.tap(); app.showCommandBar = true }
        } label: {
            ZStack {
                if small {
                    HStack(spacing: 5) {
                        if tab?.url?.scheme == "http" { Image(systemName: "lock.open.fill").foregroundStyle(.orange) }
                        Text(URLParser.searchWords(tab?.url) ?? URLParser.displayHost(tab?.url)).lineLimit(1)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                } else {
                    HStack(spacing: 11) {
                        Image(systemName: app.tabs.isPrivate ? "eyeglasses" : "magnifyingglass").font(.system(size: wide ? 17 : 19, weight: .medium))
                        if wide { Text("検索").font(.system(size: 17)); Spacer(minLength: 0) }
                    }
                    .padding(.horizontal, wide ? 18 : 0)
                    .opacity(wide ? 0.7 : 1)
                }
            }
            .foregroundStyle(.primary)
            .frame(minWidth: small ? 90 : 128, maxWidth: small ? 210 : wide ? .infinity : 128)
            .fixedSize(horizontal: small, vertical: false)
            .frame(height: small ? 30 : 50)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .overlay { if app.assistant.isRunning { GlowBorder(shape: Capsule(), lineWidth: 2) } }
        .contextMenu {
            if let url = tab?.url {
                Button { UIPasteboard.general.url = url; app.showToast("URL をコピーしました", icon: "link") } label: { Label("URL をコピー", systemImage: "link") }
                Button { tab?.reload() } label: { Label("再読み込み", systemImage: "arrow.clockwise") }
            }
            Button {
                if let text = UIPasteboard.general.string { app.openOrSearch(text) }
            } label: { Label("ペーストして開く", systemImage: "doc.on.clipboard") }
        }
        .accessibilityLabel(small ? URLParser.displayHost(tab?.url) : "検索")
    }
}

/// バーを送ったときの時刻
@MainActor
final class SlideStamp {
    var at = Date.distantPast
    var recent: Bool { Date().timeIntervalSince(at) < 0.3 }
}

/// 「要素を隠す」で項目を選んでいるあいだのバー
struct PickerBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.slash").foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("隠す項目をタップ").font(.subheadline.weight(.semibold))
                Text("このサイトで \(app.tabs.hiddenCountForCurrent) 件を隠しています").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("元に戻す") { app.tabs.undoLastHidden() }.disabled(app.tabs.hiddenCountForCurrent == 0)
            Button("完了") { app.tabs.stopPicking() }.fontWeight(.semibold)
        }
        .font(.subheadline)
        .padding(.horizontal, 18)
        .frame(height: 64)
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.horizontal, 14)
    }
}
