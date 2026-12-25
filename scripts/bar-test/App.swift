import SwiftUI
import UIKit

func flagged(_ f: String) -> Bool { CommandLine.arguments.contains(f) }

@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.overrideUserInterfaceStyle = flagged("dark") ? .dark : .light; w.makeKeyAndVisible(); window = w; return true
    }
}
/// ひび手帳のかわりの画面
final class Base: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad(); let dark = flagged("dark"); view.backgroundColor = dark ? .black : .white
        for i in 0..<31 {
            let l = UILabel(frame: CGRect(x: 10, y: CGFloat(60 + i * 28), width: 400, height: 26)); l.text = "2026年 予定 \(i) 大阪 冬休み セブンイレブン 比叡山坂本"; l.textColor = dark ? .white : .black
            l.backgroundColor = i % 3 == 0 ? UIColor(red: 0.88, green: 0.5, blue: 0.47, alpha: 0.35) : i % 3 == 1 ? .clear : UIColor(red: 0.36, green: 0.55, blue: 0.94, alpha: 0.3); view.addSubview(l)
        }
        let b = HibiTabBar.shared; b.install(on: self)
        b.state.tabs = [HibiTab(id: "a", title: "カレンダー", symbol: "calendar"), HibiTab(id: "b", title: "タイムライン", symbol: "list.bullet"), HibiTab(id: "c", title: "日記", symbol: "book"), HibiTab(id: "d", title: "ふりかえり", symbol: "waveform")]
        b.state.selected = "a"
        b.onTab = { k in if k != "b" { b.state.selected = k } } // b は切りかわらないタブ（元に戻るか）
        EdgeAppHost.coverChanged = { b.setCovered($0) }
        let after: (Double, @escaping @MainActor () -> Void) -> Void = { t, f in Task { @MainActor in try? await Task.sleep(for: .seconds(t)); f() } }
        if flagged("hide") { after(4) { b.setJSHidden(true) }; after(6) { b.setJSHidden(false) }; after(8) { b.state.maxWidth = 200; b.state.fabShown = false; b.state.tabs = [HibiTab(id: "a", title: "今日", symbol: "house"), HibiTab(id: "c", title: "予定", symbol: "calendar")] } }
        if flagged("yoi") { after(1) { EdgeApps.orbit.open(vc: self) } }
        if flagged("link") { after(1) { EdgeApps.openInYoi(URL(string: "https://example.com/?from=nagi")!, vc: self) } }
        if flagged("link2") { after(1) { EdgeApps.orbit.open(vc: self) }; after(8) { EdgeApps.openInYoi(URL(string: "https://example.com/?from=nagi")!, vc: self) } }
        if flagged("pull") { after(1) { EdgeApps.openInYoi(URL(string: "https://example.com/")!, vc: self) } }
        if flagged("pull2") { after(1) { EdgeApps.openInYoi(URL(string: "data:text/html;charset=utf-8,%3Cmeta%20name=viewport%20content='width=device-width'%3E%3Cbody%20style='margin:0;background:%23b9006e'%3E%3Cp%20style='color:white;text-align:center'%3Etop%3C/p%3E%3Cdiv%20style='background:white;height:2400px'%3E%3Ch1%3Epage%3C/h1%3E%3Cscript%3Edocument.write(Date.now())%3C/script%3E%3C/div%3E")!, vc: self) } }
        if flagged("home") {
            let at = CGRect(x: 30, y: 725, width: 60, height: 60), pic = UIImageView(frame: CGRect(x: 280, y: 420, width: 120, height: 250)); view.addSubview(pic)
            let n = HibiNav.shared
            n.onTap = { k, shot in
                if let shot, let d = Data(base64Encoded: shot) { pic.image = UIImage(data: d) }
                if k == "back", EdgeAppHost.top?.back?() == true { return }
                EdgeAppHost.top?.close(to: k == "recents" ? CGRect(x: 84, y: 270, width: 252, height: 252) : at)
            }
            after(0.5) { n.set(on: true, light: !dark, height: self.view.safeAreaInsets.bottom + 22, in: self.view); b.setJSHidden(true) }
            var names = CommandLine.arguments.filter { $0.hasPrefix("app:") }.map { String($0.dropFirst(4)) }
            let next = { [weak self] in
                guard let self, !names.isEmpty else { return }
                let a = names.removeFirst()
                if a == "search" { EdgeApps.searchInYoi(vc: self, from: at) } else if a == "page" { EdgeApps.openInYoi(URL(string: "https://example.com/")!, vc: self, from: at) } else { EdgeApps.host(a)?.open(vc: self, from: at) }
            }
            // 写真を撮るのにかかる時間を測る（ミリ秒）
            let ms = UILabel(frame: CGRect(x: 10, y: 60, width: 380, height: 20)); ms.font = .systemFont(ofSize: 11); ms.accessibilityIdentifier = "ms"; ms.text = "-"; view.addSubview(ms)
            let clock: (() -> Void) -> Int = { f in let t = CACurrentMediaTime(); f(); return Int((CACurrentMediaTime() - t) * 1000) }
            let measure = { [weak self] (k: String) in
                guard let self, let v = self.view else { return }
                let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
                let h = 300 / v.bounds.width * v.bounds.height, size = CGSize(width: 300, height: h)
                let small = clock { _ = UIGraphicsImageRenderer(size: size, format: f).image { _ in v.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false) } }
                let full = clock { _ = UIGraphicsImageRenderer(size: v.bounds.size, format: f).image { _ in v.drawHierarchy(in: v.bounds, afterScreenUpdates: false) } }
                let layer = clock { _ = UIGraphicsImageRenderer(size: size, format: f).image { c in c.cgContext.scaleBy(x: 300 / v.bounds.width, y: 300 / v.bounds.width); v.layer.render(in: c.cgContext) } }
                let snap = clock { _ = v.snapshotView(afterScreenUpdates: false) }
                ms.text = (ms.text ?? "") + " | \(k) small \(small) full \(full) layer \(layer) snap \(snap)"
                NSLog("MSLOG %@", ms.text ?? "")
            }
            let tap0 = n.onTap
            let tap: (String, String?) -> Void = { k, shot in measure(k); tap0?(k, shot) }
            // しまったあと 4 秒で、次のアプリを開く
            n.onTap = { k, shot in tap(k, shot); if k != "back" { after(4) { next() } } }
            after(2) { next() }
        }
        if flagged("music") { after(1) { EdgeApps.music.open(vc: self) } }
    }
}
