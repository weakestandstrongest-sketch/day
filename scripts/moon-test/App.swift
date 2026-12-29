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
            // 初めて開くとき：板が先に広がり、そのうしろで画面を作る
            @MainActor func opening(_ h: EdgeAppHost, _ name: String) async {
                let t = CACurrentMediaTime(); h.open(vc: self, from: r); let back = CACurrentMediaTime() - t
                await wait(0.02)
                for _ in 0..<200 where !h.isOpen { await wait(0.05) }
                say("\(name) returned \(Int(back * 1000))ms open \(h.isOpen) \(Int((CACurrentMediaTime() - t) * 1000))ms")
            }
            await opening(EdgeApps.music, "music"); await wait(1); await shot("mu"); EdgeApps.music.close(to: r); await wait(1.2)
            await opening(EdgeApps.music, "music2"); await wait(0.6); EdgeApps.music.close(to: r); await wait(1.2); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)")
            await opening(EdgeApps.drive, "drive")
            guard let web = webIn(DriveController.shared.view) else { say("no web"); say("DONE"); return }
            @MainActor func js(_ s: String) async -> String {
                do { return String(describing: try await web.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) ?? "nil") } catch { return "\(error)" }
            }
            for _ in 0..<60 { if await js("return window.__ok?1:0") == "1" { break }; await wait(0.5) }
            await wait(5)
            say("state " + (await js("return JSON.stringify(__s())"))); say("ins " + (await js("var c=getComputedStyle(document.querySelector('#ins'));return [c.paddingTop,c.paddingBottom,innerWidth,innerHeight].join()")))
            await shot("free")
            let S = "JSON.stringify(__s())"
            @MainActor func tap(_ q: String) async { let r = await js("var e=document.querySelector('\(q)');e&&e.click();return e?1:0"); if r != "1" { say("MISSING \(q)") } }
            @MainActor func opt() async -> String { await js("return document.querySelector('.opt')?.innerText.slice(0,500)") }
            await tap("[data-cat=\"0\"]"); await wait(6); say("cat " + (await opt())); await shot("cat")
            await tap("[data-pin]"); await wait(5); say("place " + (await opt())); await shot("place")
            say("b1 \(DriveController.shared.goBack())"); await wait(2.5); say(await js("return \(S)")); say("b2 \(DriveController.shared.goBack())"); await wait(2.5); say(await js("return \(S)"))
            _ = await js("document.querySelector('[data-do=find]').click();var q=document.querySelector('#q');q.value='東京スカイツリー';q.dispatchEvent(new Event('input',{bubbles:true}));return 1"); await wait(5)
            say("found " + (await js("return document.querySelector('#fl').innerText.slice(0,200)"))); await shot("find")
            await tap("[data-hit=\"0\"]"); await wait(4); await tap("[data-do=route]"); await wait(7)
            say("pick " + (await opt())); await shot("pick")
            await tap("[data-do=start]"); await wait(9)
            say("nav " + (await js("return \(S)+document.querySelector('.nav')?.innerText"))); await shot("nav"); await tap("[data-do=grow]"); await wait(3); await shot("navbig")
            await tap("[data-do=end]"); await wait(2)
            @MainActor func again(_ by: String) async { await tap("[data-do=find]"); await tap("[data-rec=\"0\"]"); await wait(3); await tap("[data-do=route]"); await wait(3); await tap("[data-by=\(by)]"); await wait(7); say("\(by) " + (await js("return \(S)")) + (await opt())); await shot(by) }
            await again("walk"); await tap("[data-do=start]"); await wait(6); say("walking " + (await js("return \(S)+document.querySelector('.nav')?.innerText+' / '+document.querySelector('.eta')?.innerText"))); await shot("walking")
            await tap("[data-do=end]"); await wait(2)
            await again("rail"); _ = await js("document.querySelector('.bd').scrollTop=330"); await wait(1); await shot("rail2")
            await tap("[data-do=addplan]"); await tap("[data-do=norikae]"); await wait(1)
            await tap("[data-do=tostop],[data-do=tolast]"); await wait(6); say("tostop " + (await js("return \(S)")))
            await tap("[data-do=end]"); await wait(2); await tap("[data-do=cancel]"); await wait(2)
            _ = await js("__drive(['view',{k:'park'}])"); await wait(1.5); await shot("park0"); await tap("[data-do=parkhere]"); await wait(6); say("park " + (await opt())); await tap("[data-do=rate]"); await wait(1); await tap("[data-rs=night]"); await tap("[data-cap=h]"); await shot("rate")
            await tap("[data-do=ratesave]"); await wait(1); await tap("[data-lv=\"15\"]"); await wait(2); say("fee " + (await opt())); await shot("park")
            _ = await js("__drive(['view',{k:'run'}])"); await wait(2); await tap("[data-do=d3]"); await wait(5); await shot("d3"); await tap("[data-do=see]"); await wait(1)
            if let u = Bundle.main.url(forResource: "see", withExtension: "jpg", subdirectory: "public") { let t = CACurrentMediaTime(); DriveController.shared.sight.test(u, focal: 760) { say("see one \($0)") }; for _ in 0..<60 { await wait(0.5); if (await js("return !!document.querySelector('#seest') && /[0-9]/.test(document.querySelector('#seest').innerText)")) == "1" { break } }; say("see first \(Int((CACurrentMediaTime() - t) * 1000))ms"); await wait(1); say("see " + (await js("return document.querySelector('#seest').innerText"))); await shot("seeset")
                _ = await js("if(document.querySelector('[data-do=seeon]').getAttribute('aria-checked')!=='true')document.querySelector('[data-do=seeon]').click();window.__raw=[];const d=window.__drive;window.__drive=a=>{if(a[0]==='see')window.__raw=a[1];d(a)}"); await tap("[data-do=close]"); await wait(1)
                let v = Bundle.main.url(forResource: "see2", withExtension: "jpg", subdirectory: "public") ?? u
                for _ in 0..<12 { await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in DriveController.shared.sight.test(v, focal: 760) { say("see more \($0)"); c.resume() } }; await wait(0.1) }
                say("see raw " + (await js("return JSON.stringify({...window.__raw,img:0})"))); say("see 3d " + (await js("return JSON.stringify(window.__s().see)")))
                let keep = Task { @MainActor in while !Task.isCancelled { DriveController.shared.sight.test(v, focal: 760) { _ in }; await wait(0.4) } }
                await wait(4); await shot("seeon"); keep.cancel(); await wait(1)
            } else { say("see no picture") }
 await tap("[data-do=d3]"); await wait(2)
            _ = await js("__drive(['view',{k:'go'}])"); await wait(8); say("go " + (await js("return document.querySelector('.hero')?.innerText+' | '+document.querySelector('.pan')?.innerText"))); await shot("go")
            say("back1 \(DriveController.shared.goBack())"); await wait(2.5); say("back2 \(DriveController.shared.goBack())")
            DriveController.shared.openMusic?(); await wait(3); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)"); EdgeAppHost.top?.close(); await wait(2); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)")
            await tap("[data-do=day]"); await wait(3); await shot("day")
            if let s = view.window?.windowScene { s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { say("rot \($0)") } }
            await wait(4); await tap("[data-cat=\"0\"]"); await wait(5); await shot("land"); say("land " + (await js("return [innerWidth,innerHeight,\(S)].join()")))
            say("DONE")
        }
    }
}
