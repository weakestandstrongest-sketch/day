import SwiftUI
import WebKit
import ObjectiveC

@main
struct UITestHost: App {
    @State private var model: AppModel = {
        OrbitEmbed.embedded = true
        GestureLog.start()
        let m = AppModel()
        for (t, u) in [("Wikipedia", "https://ja.wikipedia.org/"), ("GitHub", "https://github.com/"), ("Apple", "https://www.apple.com/jp/")] { m.history.addToSpeedDial(title: t, url: URL(string: u)!) }
        if !CommandLine.arguments.contains("intro") {
        m.tabs.open(URL(string: "https://ja.wikipedia.org/wiki/%E9%B4%A8%E5%B7%9D_(%E6%B7%80%E5%B7%9D%E6%B0%B4%E7%B3%BB)")!)
        m.tabs.newTab(url: URL(string: "https://www.apple.com/jp/")!)
        }
        if CommandLine.arguments.contains("intro") { m.tabs.newTab() } else { m.introCover = false }
        return m
    }()
    var body: some Scene {
        WindowGroup {
            Group {
                if flagged("plain") { PlainPage().ignoresSafeArea() }
                else if flagged("plainedge") { PlainPage().ignoresSafeArea().overlay(alignment: .leading) { Color.clear.frame(width: 20).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { _ in }) } }
                else if flagged("tab") { TabPage(view: model.tabs.current!.webView).ignoresSafeArea() }
                else if flagged("cont") { WebViewContainer(webView: model.tabs.current!.webView).ignoresSafeArea() }
                else { BrowserView() }
            }.environment(model).tint(Theme.accent).preferredColorScheme(CommandLine.arguments.contains("light") ? .light : .dark)
                .task { if CommandLine.arguments.contains("strip") { for _ in 0..<9 { try? await Task.sleep(nanoseconds: 1_000_000_000); if let c = model.tabs.current?.webView.superview { for g in c.gestureRecognizers ?? [] { c.removeGestureRecognizer(g); GestureLog.write("removed \(type(of: g))") } } } } }
                .onAppear { if CommandLine.arguments.contains("intro") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { model.startIntro() } } }
        }
    }
}

struct TabPage: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// 何も足していない WKWebView
struct PlainPage: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { let v = WKWebView(); v.load(URLRequest(url: URL(string: "https://www.apple.com/jp/")!)); return v }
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
