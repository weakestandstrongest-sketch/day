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

/// ドライブ：Apple の地図・検索・経路と、動く位置で試す（国土地理院のタイルは読まない：起動の引数 hibi.drive.notiles）
final class Base: UIViewController {
    var n = 10
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func shot(_ name: String) async {
        n += 1
        try? "\(n)-\(name)".write(toFile: "/tmp/moon/want", atomically: true, encoding: .utf8)
        for _ in 0..<900 where FileManager.default.fileExists(atPath: "/tmp/moon/want") { await wait(0.1) }
    }
    func webIn(_ v: UIView) -> WKWebView? { if let w = v as? WKWebView { return w }; for s in v.subviews { if let w = webIn(s) { return w } }; return nil }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemGray2
        Task { @MainActor in
            await wait(3)
            let b = view.bounds, r = CGRect(x: 40, y: b.height - 130, width: 56, height: 56)
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            EdgeAppHost.anyChanged = { say("edge \($0) \($1)") }
            let at = Date().addingTimeInterval(7200).timeIntervalSince1970 * 1000
            DriveController.shared.events = [["id": "a", "title": "待ち合わせ", "place": "上野駅", "day": "", "start": at]]
            DriveController.shared.norikae = URL(string: "http://localhost:8123"); DriveController.shared.toHibi = { say("hibi \($0["do"] ?? "") \(($0["route"] as? [String: Any])?.count ?? 0) \($0["from"] ?? "")") }
            EdgeApps.drive.open(vc: self, from: r)
            for _ in 0..<100 where !EdgeApps.drive.isOpen { await wait(0.1) }
            guard let web = webIn(DriveController.shared.view) else { say("no web"); say("DONE"); return }
            @MainActor func js(_ s: String) async -> String {
                do { return String(describing: try await web.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) ?? "nil") } catch { return "\(error)" }
            }
            for _ in 0..<60 { if await js("return window.__ok?1:0") == "1" { break }; await wait(0.5) }
            await wait(5)
            say("state " + (await js("return JSON.stringify(__s())"))); say("ins " + (await js("var c=getComputedStyle(document.querySelector('#ins'));return [c.paddingTop,c.paddingBottom,innerWidth,innerHeight].join()")))
            await shot("free")
            say("click " + (await js("document.querySelector('[data-do=find]').click();var q=document.querySelector('#q');q.value='東京スカイツリー';q.dispatchEvent(new Event('input',{bubbles:true}));return 1"))); await wait(5)
            say("found " + (await js("return document.querySelector('#fl').innerText.slice(0,300)"))); await shot("find")
            _ = await js("document.querySelector('[data-hit=\"0\"]').click()"); await wait(7)
            say("pick " + (await js("return document.querySelector('.opt').innerText"))); await shot("pick")
            _ = await js("document.querySelector('[data-do=start]').click()"); await wait(5)
            say("nav " + (await js("return JSON.stringify(__s())+document.querySelector('.nav').innerText"))); await shot("nav")
            _ = await js("document.querySelector('[data-do=end]').click()"); await wait(2)
            func again(_ by: String) async { _ = await js("document.querySelector('[data-do=find]').click();document.querySelector('[data-rec=\"0\"]').click()"); await wait(4); _ = await js("document.querySelector('[data-by=\(by)]').click()"); await wait(7); say("\(by) " + (await js("return JSON.stringify(__s())+document.querySelector('.opt').innerText"))); await shot(by) }
            await again("walk"); _ = await js("document.querySelector('[data-do=start]').click()"); await wait(5); say("walking " + (await js("return JSON.stringify(__s())+document.querySelector('.nav').innerText+' / '+document.querySelector('.eta').innerText"))); await shot("walking"); await wait(4); await shot("walking2")
            _ = await js("document.querySelector('[data-do=end]').click()"); await wait(2)
            await again("rail"); _ = await js("document.querySelector('[data-opt=\"1\"]').click()"); await wait(5); say("bus " + (await js("return document.querySelector('.opt').innerText"))); _ = await js("document.querySelector('[data-opt=\"0\"]').click()"); await wait(1)
            _ = await js("document.querySelector('[data-do=addplan]').click();document.querySelector('[data-do=norikae]').click()"); await wait(1)
            _ = await js("document.querySelector('[data-do=tostop]').click()"); await wait(6); say("tostop " + (await js("return JSON.stringify(__s())+document.querySelector('.nav')?.innerText+' / '+document.querySelector('.eta')?.innerText"))); await shot("tostop")
            say("back0 " + (await js("document.querySelector('[data-do=end]').click();return JSON.stringify(__s())"))); await wait(2); _ = await js("document.querySelector('[data-do=cancel]').click()"); await wait(2)
            _ = await js("document.querySelector('[data-view=go]').click()"); await wait(8); say("go " + (await js("return document.querySelector('.hero').innerText+' | '+document.querySelector('.pan').innerText"))); await shot("go")
            _ = await js("document.querySelector('[data-mean=rail]').click()"); await wait(7); say("gorail " + (await js("return document.querySelector('.hero').innerText+' | '+document.querySelector('.pan').innerText"))); await shot("gorail")
            say("back1 \(DriveController.shared.goBack())"); await wait(1.5); say("back2 \(DriveController.shared.goBack())")
            _ = await js("document.querySelector('[data-mus=open]').click()"); await wait(4); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)"); await shot("music")
            EdgeAppHost.top?.close(); await wait(2); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)"); await shot("after")
            _ = await js("document.querySelector('[data-do=day]').click()"); await wait(3); await shot("day")
            if let s = view.window?.windowScene { s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { say("rot \($0)") } }
            await wait(4); await shot("land"); say("land " + (await js("return [innerWidth,innerHeight,JSON.stringify(__s())].join()")))
            say("DONE")
        }
    }
}
