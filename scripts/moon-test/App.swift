import SwiftUI
import MapKit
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
            // 曲の並びを先に入れておく（YouTube にはつながない）
            OrbitEmbed.embedded = true
            let songs = (0..<14).map { n in var i = MuItem(); i.id = "test\(n)"; i.title = ["夜明けの環状線", "海沿いのサービスエリア", "Slow Exit", "雨上がりの料金所"][n % 4] + " \(n + 1)"; i.artists = [.init(name: "見本の歌手", id: "")]; i.dur = 214; return i }
            OrbitEmbed.defaults.set(try? JSONEncoder().encode(songs), forKey: "mu.queue"); OrbitEmbed.defaults.set(2, forKey: "mu.index")
            OrbitEmbed.defaults.set(["ドライブ 洋楽", "作業用"], forKey: "mu.searches")
            await dumpRoutes()
            await opening(EdgeApps.drive, "drive")
            guard let web = webIn(DriveController.shared.view) else { say("no web"); say("DONE"); return }
            @MainActor func js(_ s: String) async -> String {
                do { return String(describing: try await web.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) ?? "nil") } catch { return "\(error)" }
            }
            for _ in 0..<60 { if await js("return window.__ok?1:0") == "1" { break }; await wait(0.5) }
            await wait(5)
            say("state " + (await js("return JSON.stringify(__s())"))); say("ins " + (await js("var c=getComputedStyle(document.querySelector('#ins'));return [c.paddingTop,c.paddingBottom,innerWidth,innerHeight].join()")))
            @MainActor func tap(_ q: String) async { let r = await js("var e=document.querySelector('\(q)');e&&e.click();return e?1:0"); if r != "1" { say("MISSING \(q)") } }
            @MainActor func opt() async -> String { await js("return document.querySelector('.opt')?.innerText.slice(0,300)") }
            let d = DriveController.shared, S = "JSON.stringify(__s())"
            _ = await js("document.querySelector('[data-do=find]').click();return 1"); await wait(1.5)
            _ = await js("var q=document.querySelector('#q');q.value='東京スカイツリー';q.dispatchEvent(new Event('input',{bubbles:true}));return 1"); await wait(5)
            await tap("[data-hit=\"0\"]"); await wait(4); await tap("[data-do=route]"); await wait(8); await tap("[data-do=start]"); await wait(7)
            @MainActor func focus(_ n: String) async {
                await shot(n); let r = await js("var a=document.querySelector('.eta').getBoundingClientRect(),n=document.querySelector('.nav').getBoundingClientRect();return [a.top,a.right,n.bottom,innerWidth].map(Math.round).join()")
                if let m = d.testMap, let k = m.annotations.first(where: { String(describing: type(of: $0)).contains("Puck") }) { let q = m.convert(k.coordinate, toPointTo: d.view); say("FOCUS \(n) puck \(Int(q.x)),\(Int(q.y)) eta top,right,nav bottom,width \(r)") } else { say("FOCUS none") }
            }
            await focus("navhalf"); await tap("[data-do=here]"); await wait(2); await focus("navhere"); await tap("[data-do=day]"); await wait(2); await focus("navday")
            await tap("[data-do=grow]"); await wait(2); await focus("navfull"); if let m = d.testMap { m.setCenter(CLLocationCoordinate2D(latitude: 35.72, longitude: 139.78), animated: false) }; await wait(1); await tap("[data-do=here]"); await wait(3); await focus("navfullhere")
            say("DONE"); return
            _ = await js("var q=document.querySelector('#q');q.value='東京スカイツリー';q.dispatchEvent(new Event('input',{bubbles:true}));return 1"); await wait(5)
            await tap("[data-hit=\"0\"]"); await wait(4); await tap("[data-do=route]"); await wait(8)
            say("pick " + (await opt())); await shot("car")
            await tap("[data-by=walk]"); await wait(8); await shot("walk")
            if let m = d.testMap { m.setCamera(MKMapCamera(lookingAtCenter: m.centerCoordinate, fromDistance: 2500, pitch: 0, heading: 0), animated: true); await wait(4); await shot("walknear") }
            await tap("[data-by=car]"); await wait(6); if let m = d.testMap { m.setCamera(MKMapCamera(lookingAtCenter: m.centerCoordinate, fromDistance: 2500, pitch: 0, heading: 0), animated: true); await wait(4); await shot("carnear") }
            await tap("[data-do=day]"); await wait(3); await shot("carnight"); await tap("[data-do=cancel]"); await wait(3)
            d.testTune("open"); await wait(2.5); await shot("tune"); say("tune " + (await js("return \(S)")) + " \(d.testHits())")
            for t in ["queue", "library", "search"] { d.testTune(t); await wait(2); await shot("tune-" + t) }
            say("back \(d.goBack())"); await wait(1.5); await shot("tune2"); say("back \(d.goBack())"); await wait(2); await shot("tuneoff"); say("back \(d.goBack())")
            await tap("[data-do=find]"); await tap("[data-rec=\"0\"]"); await wait(3); await tap("[data-do=route]"); await wait(6); await tap("[data-do=start]"); await wait(8)
            d.testTune("open"); await wait(3); await shot("navtune"); d.testTune("queue"); await wait(3); await shot("navqueue")
            if let s = view.window?.windowScene { s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { say("rot \($0)") } }
            await wait(4); await shot("landqueue"); d.goBack(); await wait(2); await shot("landtune")
            d.testTune("full"); await wait(3); say("top \(EdgeAppHost.top?.name ?? "-") \(EdgeAppHost.count)"); await shot("full")
            say("DONE")
        }
    }
}

/// Apple の経路の区切り：文が、区切りの「はじめ」の曲がり角か「おわり」の曲がり角かを確かめる
@MainActor func dumpRoutes() async {
    func rad(_ a: Double) -> Double { atan2(sin(a), cos(a)) }
    for (a, b) in [((35.6840, 139.7745), (35.7101, 139.8107)), ((34.7025, 135.4959), (34.6524, 135.5063)), ((35.1709, 136.8815), (35.1552, 136.9660))] {
        let r = MKDirections.Request(); r.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: a.0, longitude: a.1))); r.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: b.0, longitude: b.1))); r.transportType = .automobile
        guard let route = try? await MKDirections(request: r).calculate().routes.first else { say("STEP none"); continue }
        func pts(_ l: MKPolyline) -> [MKMapPoint] { (0..<l.pointCount).map { l.points()[$0] } }
        let P = pts(route.polyline), k = MKMapPointsPerMeterAtLatitude(a.0); var c = [0.0]; for i in 1..<P.count { c.append(c[i - 1] + P[i].distance(to: P[i - 1])) }
        func at(_ s: Double) -> MKMapPoint { let i = max(1, c.firstIndex { $0 >= s } ?? P.count - 1), t = c[i] > c[i - 1] ? max(0, min(1, (s - c[i - 1]) / (c[i] - c[i - 1]))) : 0; return MKMapPoint(x: P[i - 1].x + (P[i].x - P[i - 1].x) * t, y: P[i - 1].y + (P[i].y - P[i - 1].y) * t) }
        func turn(_ s: Double) -> Int { let p = at(s - 25), q = at(s - 6), u = at(s + 6), v = at(s + 25); return Int(rad(atan2(v.y - u.y, v.x - u.x) - atan2(q.y - p.y, q.x - p.x)) * 180 / .pi) }
        func pos(_ m: MKMapPoint) -> Double { c[P.indices.min { P[$0].distance(to: m) < P[$1].distance(to: m) }!] }
        say("STEP route \(Int(route.distance))m points \(P.count) k \(Int(k)) steps \(route.steps.count)")
        for (i, t) in route.steps.enumerated() { let q = pts(t.polyline); guard let f = q.first, let l = q.last else { say("STEP \(i) empty \(t.instructions)"); continue }; let x = pos(f), y = pos(l); say("STEP \(i) dist \(Int(t.distance)) from \(Int(x)) to \(Int(y)) turnAtStart \(turn(x)) turnAtEnd \(turn(y)) | \(t.instructions)") }
    }
}
