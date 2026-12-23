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
            Group { if CommandLine.arguments.contains("plain") { PlainPage().ignoresSafeArea() } else { BrowserView() } }.environment(model).tint(Theme.accent).preferredColorScheme(CommandLine.arguments.contains("light") ? .light : .dark)
                .task { if CommandLine.arguments.contains("strip") { for _ in 0..<9 { try? await Task.sleep(nanoseconds: 1_000_000_000); if let c = model.tabs.current?.webView.superview { for g in c.gestureRecognizers ?? [] { c.removeGestureRecognizer(g); GestureLog.write("removed \(type(of: g))") } } } } }
                .onAppear { if CommandLine.arguments.contains("intro") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { model.startIntro() } } }
        }
    }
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
        let sel = NSSelectorFromString("_delayTouchesForEvent:inPhase:")
        guard let m = class_getInstanceMethod(UIGestureRecognizer.self, sel) else { write("no selector"); return }
        write("types " + (method_getTypeEncoding(m).map { String(cString: $0) } ?? "?"))
        typealias F = @convention(c) (UIGestureRecognizer, Selector, AnyObject?, Int) -> Int
        let old = unsafeBitCast(method_getImplementation(m), to: F.self)
        let new: @convention(block) (UIGestureRecognizer, AnyObject?, Int) -> Int = { g, e, phase in
            let touches = (e as? UIEvent)?.touches(for: g)?.map { "\(type(of: $0)) view=\($0.view.map { String(describing: type(of: $0)) } ?? "nil") win=\($0.window != nil) phase=\($0.phase.rawValue)" } ?? []
            last = "\(type(of: g)) name=\(g.name ?? "-") on=\(g.view.map { String(describing: type(of: $0)) } ?? "nil") began=\(g.delaysTouchesBegan) ended=\(g.delaysTouchesEnded) state=\(g.state.rawValue) phase=\(phase) touches=\(touches) super=\(g.view?.superview.map { String(describing: type(of: $0)) } ?? "nil") inWindow=\(g.view?.window != nil)"
            return old(g, sel, e, phase)
        }
        method_setImplementation(m, imp_implementationWithBlock(new))
    }
}
