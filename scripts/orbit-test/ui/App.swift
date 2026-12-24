import SwiftUI
import WebKit
import ObjectiveC

@main
struct UITestHost: App {
    /// early：アプリの起動の途中で作る（前のテストの作り方）。ふだんは、ひび手帳と同じように起動が終わってから作る
    @State private var made: AppModel? = flagged("early") ? UITestHost.make() : nil
    static func make() -> AppModel {
        OrbitEmbed.embedded = true
        GestureLog.start()
        let m = AppModel()
        for (t, u) in [("Wikipedia", "https://ja.wikipedia.org/"), ("GitHub", "https://github.com/"), ("Apple", "https://www.apple.com/jp/")] { m.history.addToSpeedDial(title: t, url: URL(string: u)!) }
        if !CommandLine.arguments.contains("intro") {
        m.tabs.open(URL(string: "https://ja.wikipedia.org/wiki/%E9%B4%A8%E5%B7%9D_(%E6%B7%80%E5%B7%9D%E6%B0%B4%E7%B3%BB)")!)
        if flagged("cover") || flagged("contain") {
            let html = "<meta name=viewport content='width=device-width\(flagged("cover") ? ",viewport-fit=cover" : "")'><body style='margin:0;background:#dfe8ff;font:16px sans-serif'><div style='height:3000px;padding:env(safe-area-inset-top) 0 0'>TOP LINE \(flagged("cover") ? "cover" : "contain")</div><p style='margin:0 0 50px'>END OF PAGE</p><div id=b style='position:fixed;left:0;right:0;bottom:0;height:50px;background:#c22;color:#fff;padding-bottom:env(safe-area-inset-bottom)'>x</div><script>setInterval(function(){var r=b.getBoundingClientRect();b.textContent='bar bottom '+Math.round(r.bottom)+' h '+Math.round(r.height)+' inner '+innerHeight+' y '+scrollY},300)</script>"
            m.tabs.newTab(url: URL(string: "data:text/html;charset=utf-8," + html.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)!)
        } else if flagged("youtube") { m.tabs.newTab(url: URL(string: "https://m.youtube.com/")!)
        } else if flagged("slowpage") { m.tabs.newTab(url: URL(string: "http://127.0.0.1:8123/")!)
        } else if flagged("x") { m.tabs.newTab(url: URL(string: "https://x.com/")!)
        } else if flagged("blank") { m.tabs.newTab()
        } else { m.tabs.newTab(url: URL(string: "https://www.apple.com/jp/")!) }
        }
        if flagged("player") || flagged("ownplayer") {
            let current = m.tabs.current
            m.settings.playerOnTop = false; m.settings.miniPlayer = flagged("never") ? .never : .elsewhere
            m.media = NowPlaying(tab: flagged("ownplayer") ? current : m.tabs.currentSpaceTabs.first { $0.id != current?.id }, title: "テストの曲", by: "テスト", playing: true)
        }
        if CommandLine.arguments.contains("intro") { m.tabs.newTab() } else { m.introCover = false }
        return m
    }
    var body: some Scene {
        WindowGroup {
            if let model = made { screen(model) } else { Color.black.ignoresSafeArea().task { try? await Task.sleep(nanoseconds: 700_000_000); made = Self.make() } }
        }
    }
    func screen(_ model: AppModel) -> some View {
            Group {
                if flagged("plain") { PlainPage().ignoresSafeArea() }
                else if flagged("plainedge") { PlainPage().ignoresSafeArea().overlay(alignment: .leading) { Color.clear.frame(width: 20).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { _ in }) } }
                else if flagged("tab") { TabPage(view: (flagged("wiki") ? model.tabs.tabs.first! : model.tabs.current!).webView).ignoresSafeArea() }
                else if flagged("cont") { WebViewContainer(webView: model.tabs.current!.webView).ignoresSafeArea() }
                else { BrowserView() }
            }.environment(model).tint(Theme.accent).preferredColorScheme(CommandLine.arguments.contains("light") ? .light : .dark)
                .task { if CommandLine.arguments.contains("strip") { for _ in 0..<9 { try? await Task.sleep(nanoseconds: 1_000_000_000); if let c = model.tabs.current?.webView.superview { for g in c.gestureRecognizers ?? [] { c.removeGestureRecognizer(g); GestureLog.write("removed \(type(of: g))") } } } } }
                .onAppear { if CommandLine.arguments.contains("intro") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { model.startIntro() } } }
    }
}

struct TabPage: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// 何も足していない WKWebView
struct PlainPage: UIViewRepresentable {
    @Environment(AppModel.self) private var app
    static var keep: AnyObject?
    func makeUIView(context: Context) -> WKWebView {
        var c = WKWebViewConfiguration()
        if flagged("cfg") { c = app.tabs.configuration.standard }
        if flagged("ua") { c.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1" }
        if flagged("inline") { c.allowsInlineMediaPlayback = true }
        if flagged("fraud") { c.preferences.isFraudulentWebsiteWarningEnabled = true; c.preferences.javaScriptCanOpenWindowsAutomatically = false }
        if flagged("media") { MediaKeeper.install(on: c.userContentController) }
        if flagged("sec") { c.userContentController.addUserScript(WKUserScript(source: SecurityScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)) }
        if flagged("yt") { YouTubeAds.install(on: c.userContentController) }
        if #available(iOS 18.4, *), flagged("ext") { let e = WKWebExtensionController(configuration: .nonPersistent()); Self.keep = e; c.webExtensionController = e }
        let v = WKWebView(frame: .zero, configuration: c)
        if flagged("find") { v.isFindInteractionEnabled = true }
        if flagged("inspect") { v.isInspectable = true }
        if flagged("refresh") { v.scrollView.refreshControl = UIRefreshControl() }
        let go = { _ = v.load(URLRequest(url: URL(string: flagged("wiki") ? "https://ja.wikipedia.org/wiki/%E9%B4%A8%E5%B7%9D_(%E6%B7%80%E5%B7%9D%E6%B0%B4%E7%B3%BB)" : "https://www.apple.com/jp/")!)) }
        if flagged("rules") { Task { await app.tabs.configuration.prepare(.standard); app.tabs.configuration.applyBlocking(.standard, to: v); go() } } else { go() }
        return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// 落ちる直前に、どの部品が指の知らせをためようとしたかを残す
enum GestureLog {
    static var last = ""
    static func write(_ s: String) {
        let u = URL(fileURLWithPath: "/tmp/orbit-shots/gesture.txt")
        let line = "[\(CommandLine.arguments.dropFirst().joined(separator: ","))] " + s + "\n"
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() } else { try? line.write(to: u, atomically: true, encoding: .utf8) }
    }
    static func start() {
        NSSetUncaughtExceptionHandler { e in GestureLog.write("EXCEPTION \(e.name.rawValue) \(e.reason ?? "") LAST \(GestureLog.last)") }
        let sel = #selector(UIWindow.sendEvent(_:))
        let m = class_getInstanceMethod(UIWindow.self, sel)!
        typealias F = @convention(c) (UIWindow, Selector, UIEvent) -> Void
        let old = unsafeBitCast(method_getImplementation(m), to: F.self)
        let new: @convention(block) (UIWindow, UIEvent) -> Void = { w, e in
            last = (e.allTouches ?? []).map { t in
                "touch phase=\(t.phase.rawValue) view=\(t.view.map { String(describing: type(of: $0)) } ?? "nil") :: " + (t.gestureRecognizers ?? []).map { g in
                    "\(type(of: g))(\(g.name ?? "-")) on \(g.view.map { String(describing: type(of: $0)) } ?? "nil") s\(g.state.rawValue)\(g.delaysTouchesBegan ? " BEGAN" : "")\(g.delaysTouchesEnded ? " ended" : "")"
                }.joined(separator: " | ")
            }.joined(separator: " // ")
            old(w, sel, e)
        }
        method_setImplementation(m, imp_implementationWithBlock(new))
    }
}
