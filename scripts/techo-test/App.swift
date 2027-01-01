import UIKit
import WebKit
import SwiftUI
// 試験用：本物の index.html を、本物の下のバー（HibiTabBar）といっしょに出す
@main final class AppDelegate: UIResponder, UIApplicationDelegate, WKScriptMessageHandler {
    var window: UIWindow?
    var web: WKWebView!
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let dir = Bundle.main.url(forResource: "web", withExtension: nil)!
        let seed = (try? String(contentsOf: dir.appendingPathComponent("seed.json"), encoding: .utf8)) ?? "{}"
        let mock = (try? String(contentsOf: dir.appendingPathComponent("mock.js"), encoding: .utf8)) ?? ""
        let c = WKWebViewConfiguration()
        let boot = "if(!localStorage.getItem('sd')){localStorage.setItem('sd','1');localStorage.setItem('hibi.v1',JSON.stringify(\(seed)))}\nwindow.addEventListener('error',e=>webkit.messageHandlers.bar.postMessage({n:'err',d:String(e.message)}));\n"
        c.userContentController.addUserScript(WKUserScript(source: boot + mock, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(self, name: "bar")
        web = WKWebView(frame: .zero, configuration: c)
        web.scrollView.contentInsetAdjustmentBehavior = .never; web.scrollView.bounces = false
        let vc = UIViewController(); vc.view.backgroundColor = .black
        web.frame = vc.view.bounds; web.autoresizingMask = [.flexibleWidth, .flexibleHeight]; vc.view.addSubview(web)
        window = UIWindow(frame: UIScreen.main.bounds); window!.rootViewController = vc; window!.makeKeyAndVisible()
        let b = HibiTabBar.shared
        b.onTab = { [weak self] k in self?.ev("tab", "{key:'\(k)'}") }
        b.onFab = { [weak self] in self?.ev("fab", "{}") }
        b.onFabHold = { [weak self] k, p in if k != "move" { log("hold \(k) \(Int(p.x)),\(Int(p.y))") }; self?.ev("fabHold", "{s:'\(k)',x:\(p.x),y:\(p.y)}") }
        b.onBar = { [weak self] in log("bar"); self?.ev("bar", "{}") }
        b.install(on: vc)
        web.loadFileURL(dir.appendingPathComponent("index.html"), allowingReadAccessTo: dir)
        // 固まったら分かるように、1秒より長く止まったときに書く
        var last = Date(); Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in let g = Date().timeIntervalSince(last); if g > 1 { log("STALL \(g)") }; last = Date() }
        return true
    }
    func ev(_ n: String, _ d: String) { web.evaluateJavaScript("window.__ev('\(n)',\(d))") }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let o = m.body as? [String: Any], let n = o["n"] as? String, let s = o["d"] as? String else { return }
        if n == "err" { log("JSERR " + s); return }
        guard let d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return }
        let b = HibiTabBar.shared, st = b.state
        st.tabs = (d["tabs"] as? [[String: Any]] ?? []).map { HibiTab(id: $0["key"] as? String ?? "", title: $0["title"] as? String ?? "", symbol: $0["symbol"] as? String ?? "circle") }
        st.selected = d["selected"] as? String ?? ""; st.fab = d["fab"] as? String ?? "plus"; st.fabLabel = d["fabLabel"] as? String ?? ""
        if let c = Color.hibi(d["tint"] as? String) { st.tint = c }; if let c = Color.hibi(d["fabInk"] as? String) { st.fabInk = c }
        st.compact = d["compact"] as? Bool ?? false; st.fabHold = d["fabHold"] as? Bool ?? false
        b.setScheme(d["scheme"] as? String ?? ""); b.setLift(CGFloat(d["barLift"] as? Double ?? 0)); b.setJSHidden(d["hidden"] as? Bool ?? false)
        log("bar sel=\(st.selected) compact=\(st.compact) fab=\(st.fab) hidden=\(st.hidden)")
    }
}
func log(_ s: String) { let u = URL(fileURLWithPath: "/tmp/key/log.txt"), d = (s + "\n").data(using: .utf8)!; if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) } }
