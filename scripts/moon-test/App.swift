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
        MoonOpen.prepare()
        Task { @MainActor in
            await wait(3)
            let b = view.bounds, r = CGRect(x: 40, y: b.height - 130, width: 56, height: 56)
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            EdgeApps.orbit.open(vc: self, from: r)
            for _ in 0..<100 where !EdgeApps.orbit.isOpen { await wait(0.1) }
            guard let m = EdgeApps.yoi else { say("no model"); say("DONE"); return }
            say("bounds=\(b)")
            await wait(3); await shot("empty")
            for (t, u) in [("GitHub", "https://github.com/"), ("Python", "https://www.python.org/"), ("Node.js", "https://nodejs.org/"), ("とても長い名前のページです", "https://pypi.org/")] { m.history.addToSpeedDial(title: t, url: URL(string: u)!) }
            await wait(2)
            // Bing には行かず、同じ組み方の小さなページを、Bing の住所のページとして出す
            @MainActor func page(_ path: String, _ html: String) async {
                guard let w = m.tabs.current?.webView else { say("no tab"); return }
                w.loadHTMLString("<html><head><title>t</title></head><body>\(html)</body></html>", baseURL: URL(string: "https://www.bing.com" + path)!); await wait(3.5)
            }
            @MainActor func js(_ s: String) async -> String {
                guard let w = m.tabs.current?.webView else { return "-" }
                do { return String(describing: try await w.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .defaultClient) ?? "nil") } catch { return "\(error)" }
            }
            m.openFromShelf(URL(string: "about:blank")!); await wait(2)
            for l in BingPicture.allCases { m.settings.bingPicture = l; await page("/", ""); await shot("bing-\(l.rawValue)")
                say("\(l.rawValue) " + (await js("var r=document.querySelector('yoi-look').shadowRoot,c=r.querySelector('canvas'),b=function(s){var e=r.querySelector(s).getBoundingClientRect();return [e.top|0,e.bottom|0]};return JSON.stringify([innerWidth,innerHeight,c.width,!!c.getContext('webgl'),r.querySelector('#home').dataset.look,b('#me'),b('#cap'),b('#fv'),b('form'),r.querySelectorAll('#fv a').length])"))) }
            say("set " + (await js("var r=document.querySelector('yoi-look').shadowRoot;r.querySelector('#me').click();r.querySelector('#mn button').click();return 1")))
            for n in 0..<3 { await wait(n == 0 ? 1.5 : 4); say("pk " + (await js("var r=document.querySelector('yoi-look').shadowRoot,e=r.querySelector('#pk'),b=e.getBoundingClientRect(),c=getComputedStyle(e);return JSON.stringify([r.querySelector('#home').className,b.top|0,b.bottom|0,c.visibility,c.transform,e.children.length])"))); await shot("pick\(n)") }
            say("pick " + (await js("var r=document.querySelector('yoi-look').shadowRoot;r.querySelector('#pk [data-v=dial]').click();return 1"))); await wait(0.6); say("now \(m.settings.bingPicture)")
            _ = await js("document.querySelector('yoi-look').shadowRoot.querySelectorAll('#mn button')[1].click()"); await wait(2.5); await shot("edit"); m.showFavorites = false; await wait(1.5)
            let li = (1...12).map { "<li class='b_algo'><div class='b_tpcn'><a class='tilk' href='https://site\($0).example/'><div class='tpic'><div class='wr_fav'><div class='cico siteicon'><div class='rms_iac' data-src='https://github.com/fluidicon.png'></div></div></div></div><div class='tptt'>サイト\($0)</div><cite>https://site\($0).example › page</cite></a></div><div class='b_algoheader'><a href='https://site\($0).example/p'><h2><strong>題名</strong>の\($0)つめ、すこし長い見出しの場合</h2></a></div><div class='b_caption'><p class='b_lineclamp3'>説明の文が入ります。説明の文が入ります。説明の文が入ります。</p></div></li>" }.joined()
            await page("/search?q=test", "<ol id='b_results'>\(li)</ol><a class='iusc' m='{&quot;turl&quot;:&quot;https://github.com/fluidicon.png&quot;}'></a><script>setTimeout(function(){scrollTo(0,60)},300);setTimeout(function(){scrollTo(0,60)},1500)</script>"); await shot("search"); say("scroll " + (await js("return String(scrollY)")))
            m.showCommandBar = true; await wait(3); await shot("command"); m.showCommandBar = false; await wait(1.5)
            say("results " + (await js("return document.querySelector('yoi-look').shadowRoot.querySelectorAll('.r').length")))
            await page("/images/search?q=test", (0..<8).map { "<a class='iusc' m='{&quot;turl&quot;:&quot;https://github.com/fluidicon.png?\($0)&quot;,&quot;purl&quot;:&quot;https://github.com/&quot;,&quot;t&quot;:&quot;とても長い題名の画像です。二行になるくらいの長さ&quot;}'></a>" }.joined())
            _ = await js("var b=document.querySelector('yoi-look').shadowRoot.querySelector('.g button');b.querySelector('img').style.cssText='height:270px';b.click()"); await wait(2); await shot("zoom")
            say("zoom " + (await js("var r=document.querySelector('yoi-look').shadowRoot;return JSON.stringify(['#im','#im img','#im div'].map(function(s){var b=r.querySelector(s).getBoundingClientRect();return [b.top|0,b.bottom|0]}).concat(innerHeight))")))
            m.showSettings = true; await wait(3); await shot("settings"); m.showSettings = false; await wait(1.5)
            m.settings.appearance = .light; m.settings.bingPicture = .silk; await page("/", ""); await shot("light-silk"); m.settings.appearance = .dark
            m.openBlankTab(); await wait(3); await shot("yoi-home")
            say("DONE")
        }
    }
}
