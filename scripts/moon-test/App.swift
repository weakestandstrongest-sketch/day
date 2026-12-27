import SwiftUI
import WebKit

func say(_ t: String) {
    let u = URL(fileURLWithPath: "/tmp/moon/log.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
    try? (old + t + "\n").write(to: u, atomically: true, encoding: .utf8)
}

@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.makeKeyAndVisible(); window = w; return true
    }
}

/// ひび手帳のかわり：灰色の地に、アイコンの場所だけ白い四角
final class Base: UIViewController {
    var lastTick: CFTimeInterval = 0, gaps: [Int] = []
    @objc func tick(_ l: CADisplayLink) { let n = CACurrentMediaTime(); if lastTick > 0 { gaps.append(Int((n - lastTick) * 1000)) }; lastTick = n }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemGray2
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
        MoonOpen.prepare()
        Task { @MainActor in
            await wait(4)
            let b = view.bounds, r = CGRect(x: 40, y: b.height - 130, width: 56, height: 56)
            let i = UIView(frame: r); i.backgroundColor = .white; view.addSubview(i)
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            say("ready=\(MoonOpen.ready) bounds=\(b)")
            @MainActor func open(_ n: String) async {
                gaps = []; let t = CACurrentMediaTime(); EdgeApps.orbit.open(vc: self, from: r)
                say("\(n) call=\(Int((CACurrentMediaTime() - t) * 1000))ms open=\(EdgeApps.orbit.isOpen)")
                while !EdgeApps.orbit.isOpen, CACurrentMediaTime() - t < 8 { await wait(0.02) }
                let v = EdgeApps.orbit.surface
                say("\(n) opened after \(Int((CACurrentMediaTime() - t) * 1000))ms worst=\(gaps.sorted().suffix(4)) frames=\(gaps.count) hidden=\(v?.isHidden ?? true) alpha=\(v?.alpha ?? -1) t=\(v?.transform ?? .identity) subs=\(self.view.subviews.map { String(describing: type(of: $0)) })")
            }
            await open("first"); await wait(1.5)
            EdgeApps.orbit.close(to: r); await wait(1.2); say("closed open=\(EdgeApps.orbit.isOpen)")
            await open("second"); await wait(1.2)
            EdgeApps.orbit.close(to: r); await wait(1.2)
            EdgeApps.orbit.open(vc: self, from: r); await wait(0.7); EdgeApps.orbit.close(to: r); await wait(1.2)
            say("home during opening: open=\(EdgeApps.orbit.isOpen) hidden=\(EdgeApps.orbit.surface?.isHidden ?? false) subs=\(self.view.subviews.map { String(describing: type(of: $0)) })")
            EdgeApps.searchInYoi(vc: self, from: r); await wait(4); say("search open=\(EdgeApps.orbit.isOpen)")
            say("DONE")
        }
    }
}
