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

final class Base: UIViewController {
    var n = 10
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func shot(_ name: String) async {
        n += 1
        try? "\(n)-\(name)".write(toFile: "/tmp/moon/want", atomically: true, encoding: .utf8)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: "/tmp/moon/want") { await wait(0.1) }
    }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemGray2
        MoonOpen.prepare(); HomePaint.prepare()
        Task { @MainActor in
            await wait(3)
            let b = view.bounds, r = CGRect(x: 40, y: b.height - 130, width: 56, height: 56)
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            EdgeApps.orbit.open(vc: self, from: r)
            for _ in 0..<100 where !EdgeApps.orbit.isOpen { await wait(0.1) }
            guard let m = EdgeApps.yoi else { say("no model"); say("DONE"); return }
            say("bounds=\(b) look=\(m.settings.homeLook)")
            await wait(3); await shot("empty")
            for (t, u) in [("GitHub", "https://github.com/"), ("Python", "https://www.python.org/"), ("Node.js", "https://nodejs.org/"), ("とても長い名前のページです", "https://pypi.org/")] { m.history.addToSpeedDial(title: t, url: URL(string: u)!) }
            await wait(8)
            for l in HomeLook.allCases { m.settings.homeLook = l; await wait(2); await shot(l.rawValue) }
            m.settings.homeLook = .dial; await wait(1)
            m.showSettings = true; await wait(4); await shot("settings"); m.showSettings = false; await wait(1.5)
            m.showDeck = true; await wait(2); await shot("deck"); m.showDeck = false; await wait(1)
            m.tabs.newTab(in: BrowserSpace.privateID); await wait(2); await shot("private")
            m.settings.appearance = .light
            for l in [HomeLook.silk, .dial, .line] { m.settings.homeLook = l; await wait(2); await shot("light-\(l.rawValue)") }
            say("DONE")
        }
    }
}
