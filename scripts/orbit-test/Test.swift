import SwiftUI
import UIKit
import WebKit

@main
struct Main { static func main() { UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self)) } }

func say(_ s: String) { print("TEST " + s); fflush(stdout) }

final class App: UIResponder, UIApplicationDelegate {
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: s.role); c.delegateClass = Scene.self; return c
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let store = TabStore()
    let ext = ExtensionStore()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let w = UIWindow(windowScene: scene as! UIWindowScene)
        w.rootViewController = UIViewController(); w.makeKeyAndVisible(); window = w
        store.extensions = ext
        ext.attach(to: store.configuration, tabs: store)
        store.restoreSession()
        Task { await run(); say("DONE"); exit(0) }
    }

    func show() {
        guard let v = store.current?.webView, let root = window?.rootViewController?.view else { return }
        root.subviews.forEach { $0.removeFromSuperview() }
        v.frame = root.bounds; root.addSubview(v)
    }

    func page(_ url: String, wait: Double) async {
        store.open(URL(string: url)!); show()
        await store.current?.waitForLoad(timeout: 40)
        try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
    }

    func js(_ body: String) async -> String {
        guard let v = store.current?.webView else { return "no view" }
        return await withCheckedContinuation { c in
            v.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { r in
                switch r { case .success(let x): c.resume(returning: "\(x)"); case .failure(let e): c.resume(returning: "ERR \(e)") }
            }
        }
    }

    let fetches = """
      const urls = ['https://securepubads.g.doubleclick.net/tag/js/gpt.js','https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js','https://static.criteo.net/js/ld/ld.js','https://www.gstatic.com/generate_204'];
      const out = [];
      for (const u of urls) { try { await fetch(u, {mode:'no-cors'}); out.push('ok'); } catch (e) { out.push('BLOCKED'); } }
      return out.join(' ');
    """
    let yt = """
      const r = window.ytInitialPlayerResponse; const v = document.querySelector('video');
      return JSON.stringify({ url: location.href, title: document.title, player: !!r, status: r && r.playabilityStatus && r.playabilityStatus.status,
        adPlacements: r && r.adPlacements ? r.adPlacements.length : 0, playerAds: r && r.playerAds ? r.playerAds.length : 0, adSlots: r && r.adSlots ? r.adSlots.length : 0,
        adShowing: !!document.querySelector('.ad-showing'), video: !!v, t: v ? v.currentTime : -1,
        promoted: document.querySelectorAll('ytm-promoted-sparkles-web-renderer, ytm-companion-slot, ad-slot-renderer, ytd-ad-slot-renderer').length });
    """
    let video = "https://m.youtube.com/watch?v=dQw4w9WgXcQ"

    func round(_ name: String) async {
        await page("https://example.com/", wait: 1)
        say("\(name) fetch: " + (await js(fetches)))
        await page(video, wait: 10)
        say("\(name) youtube: " + (await js(yt)))
        await page("https://www.youtube.com/watch?v=9bZkp7q19f0&app=desktop", wait: 8)
        say("\(name) youtube2: " + (await js(yt)))
    }

    func run() async {
        await round("before")
        let ok = await ext.installUBOL()
        say("install ok=\(ok) error=\(ext.errorText ?? "-") items=\(ext.items) running=\(ext.running.count) problems=\(ext.problems)")
        guard #available(iOS 18.4, *) else { return }
        for c in ext.engine.controller.extensionContexts {
            say("context base=\(c.baseURL) errors=\(c.errors) unsupported=\(c.unsupportedAPIs ?? []) allURLs=\(c.hasAccessToAllURLs) rules=\(c.hasContentModificationRules) injected=\(c.hasInjectedContent)")
        }
        try? await Task.sleep(nanoseconds: 15_000_000_000)
        await round("after")
        for c in ext.engine.controller.extensionContexts { say("errors later=\(c.errors.map { $0.localizedDescription })") }
        // Orbit の広告ブロックを切り替えても、拡張機能の一覧が残るか
        await store.setAdBlock(.strong); await store.setAdBlock(.off)
        try? await Task.sleep(nanoseconds: 12_000_000_000)
        await page("https://example.org/", wait: 1)
        say("after toggling: " + (await js(fetches)))
        // 画面
        if let id = ext.ubol?.id {
            ext.pressButton(id)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            say("SHOT popup presented=\(String(describing: window?.rootViewController?.presentedViewController))")
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            window?.rootViewController?.dismiss(animated: false)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            ext.openOptions(id)
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            say("SHOT options presented=\(String(describing: window?.rootViewController?.presentedViewController)) has=\(ext.hasOptions(id))")
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            window?.rootViewController?.dismiss(animated: false)
        }
        // オフにすると止まらなくなるか、もう一度オンにできるか
        if let item = ext.ubol {
            await ext.setEnabled(item, false)
            await page("https://example.net/", wait: 1); say("off: " + (await js(fetches)))
            await ext.setEnabled(ext.ubol!, true)
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            await page("https://example.com/?2", wait: 1); say("on again: " + (await js(fetches)))
            let second = ExtensionStore(); say("reloaded list: \(second.items.map(\.name))")
            await ext.remove(ext.ubol!); say("removed: \(ext.items.count)")
        }
    }
}
