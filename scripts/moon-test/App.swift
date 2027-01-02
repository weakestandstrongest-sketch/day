import SwiftUI
import MapKit
import WebKit

let opts = ProcessInfo.processInfo.arguments
let slowK: Float = opts.contains("slow") ? 0.09 : 1
@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.makeKeyAndVisible(); window = w; return true
    }
}
let page = """
<!doctype html><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover"><style>body{margin:0;background:#111;color:#fff;font:16px -apple-system;height:100vh;overflow:hidden}#h{padding:80px 24px;display:grid;grid-template-columns:repeat(4,1fr);gap:34px 20px}#h i{width:60px;height:60px;border-radius:30px;background:#333;display:grid;place-items:center;font-style:normal;font-size:28px}h1{grid-column:1/5;font-size:56px;margin:0 0 20px}#m{position:fixed;inset:0;background:#d6dde2;color:#222;opacity:0}#m svg{width:100%;height:100%}#m b{position:absolute;left:20px;right:20px;top:70px;height:52px;border-radius:26px;background:#fff;display:grid;place-items:center}</style>
<div id=h><h1>Friday</h1><i>●</i><i>▲</i><i>■</i><i>♪</i><i>●</i><i>▲</i><i>■</i><i>♪</i><i>●</i><i>▲</i><i>■</i><i>♪</i><i>●</i><i>▲</i><i>■</i><i>♪</i></div>
<div id=m><svg viewBox="0 0 420 912" preserveAspectRatio="none"><g stroke="#fff" stroke-width=12 fill=none><path d="M0 200L420 300M0 500L420 430M120 0L90 912M300 0L340 912M0 760L420 700"/></g><path d="M90 800Q110 500 200 470T330 200" stroke="#2b6f8f" stroke-width=7 fill=none /></svg><b>さがす</b></div>
"""
final class Base: UIViewController {
    var web: WKWebView?
    override func loadView() { if opts.contains("tadori") { let w = WKWebView(); web = w; view = w } else { view = UIView() } }
    var last = CACurrentMediaTime(), gap = 0.0, watching = false, lines: [String] = []
    @objc func tick() { let n = CACurrentMediaTime(); if watching { gap = max(gap, n - last) }; last = n }
    func say(_ s: String) { lines.append(s); try? lines.joined(separator: "\n").write(toFile: "/tmp/moon/log-\(opts.last ?? "").txt", atomically: true, encoding: .utf8) }
    func home() {
        view.backgroundColor = UIColor(white: 0.07, alpha: 1)
        let l = UILabel(frame: CGRect(x: 28, y: 90, width: 300, height: 70)); l.text = "Friday"; l.font = .systemFont(ofSize: 56, weight: .bold); l.textColor = .white; view.addSubview(l)
        for i in 0..<24 { let b = UILabel(frame: CGRect(x: CGFloat(i % 4) * 96 + 36, y: CGFloat(i / 4) * 92 + 240, width: 60, height: 60)); b.layer.cornerRadius = 30; b.clipsToBounds = true; b.backgroundColor = UIColor(white: 0.2, alpha: 1); b.text = "●▲■♪"[i % 4]; b.textAlignment = .center; b.textColor = .white; b.font = .systemFont(ofSize: 26); view.addSubview(b) }
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        if let web { web.loadHTMLString(page, baseURL: nil) } else { home() }
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
        if opts.contains("light") { UserDefaults.standard.set(Data("{\"light\":true}".utf8), forKey: DriveController.storeKey) } else { UserDefaults.standard.removeObject(forKey: DriveController.storeKey) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            self.view.window?.overrideUserInterfaceStyle = .dark
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            MoonOpen.prepare(); RoadOpen.prepare()
            let t0 = CACurrentMediaTime(); while !(MoonOpen.ready && RoadOpen.ready) && CACurrentMediaTime() - t0 < 60 { try? await Task.sleep(for: .milliseconds(100)) }
            say("ready moon=\(MoonOpen.ready) road=\(RoadOpen.ready) after \(CACurrentMediaTime() - t0)")
            try? await Task.sleep(for: .seconds(6))
            let icon = CGRect(x: 324, y: 700, width: 60, height: 60)
            if opts.contains("over") { // ミュージックを開いたまま、Fire を開く（ショートカットと同じ順）
                let m = EdgeApps.host("music")!, w = EdgeApps.host(opts.contains("drive") ? "drive" : "watch")!
                m.open(vc: self, quick: true); while !m.isOpen { try? await Task.sleep(for: .milliseconds(50)) }
                try? await Task.sleep(for: .seconds(8))
                try? "go".write(toFile: "/tmp/moon/go.txt", atomically: true, encoding: .utf8)
                try? await Task.sleep(for: .seconds(3))
                let t = CACurrentMediaTime(); gap = 0; watching = true
                EdgeAppHost.freeze(view); let f = CACurrentMediaTime() - t
                try? await Task.sleep(for: .milliseconds(60)); m.closeNow(); view.backgroundColor = .red // 下が変わっても見えないはず
                try? await Task.sleep(for: .milliseconds(1000)); w.open(vc: self)
                while !w.isOpen && CACurrentMediaTime() - t < 60 { try? await Task.sleep(for: .milliseconds(20)) }
                say("over freeze \(f) open=\(w.isOpen) after \(CACurrentMediaTime() - t) stop \(gap) music=\(m.isOpen)")
                try? await Task.sleep(for: .seconds(4)); w.close(); try? await Task.sleep(for: .seconds(2)); say("closed \(!w.isOpen)"); return
            }
            try? "go".write(toFile: "/tmp/moon/go.txt", atomically: true, encoding: .utf8)
            for round in 0..<2 {
                let t = CACurrentMediaTime(); gap = 0; watching = true
                if let web {
                    var dark = 0.0
                    PageRise.open(web, in: view, from: icon) { ok in dark = CACurrentMediaTime() - t; self.say("dark ok=\(ok) \(dark)"); web.evaluateJavaScript("document.getElementById('m').style.opacity=1") }
                    PageRise.after { self.say("tadori end \(CACurrentMediaTime() - t) gap \(self.gap)") }
                    try? await Task.sleep(for: .seconds(slowK < 1 ? 45 : 5)); return
                }
                let h = EdgeApps.host(opts.contains("music") ? "music" : opts.contains("watch") ? "watch" : "drive")!
                h.open(vc: self, from: opts.contains("bare") ? nil : icon, quick: opts.contains("quick"))
                say("open call took \(CACurrentMediaTime() - t)")
                while !h.isOpen && CACurrentMediaTime() - t < 60 { try? await Task.sleep(for: .milliseconds(20)) }
                watching = false; say("round \(round) open=\(h.isOpen) after \(CACurrentMediaTime() - t) longest stop \(gap) subviews \(view.subviews.map { String(describing: type(of: $0)).prefix(22) })")
                if slowK < 1 { return }
                try? await Task.sleep(for: .seconds(3)); h.close(to: icon); try? await Task.sleep(for: .seconds(2)); say("closed \(!h.isOpen)")
            }
        }
    }
}
extension String { subscript(_ i: Int) -> String { String(self[index(startIndex, offsetBy: i)]) } }
