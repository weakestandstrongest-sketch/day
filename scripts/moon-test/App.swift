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
            @MainActor func opening(_ h: EdgeAppHost, _ name: String) async {
                let t = CACurrentMediaTime(); h.open(vc: self, from: r); let back = CACurrentMediaTime() - t
                await wait(0.02)
                for _ in 0..<200 where !h.isOpen { await wait(0.05) }
                say("\(name) returned \(Int(back * 1000))ms open \(h.isOpen) \(Int((CACurrentMediaTime() - t) * 1000))ms")
            }
            let gap = Gap(); say("mem start \(mem())")
            SkyHost.seed = SkyPlace(name: "東京", lat: 35.681, lon: 139.767, here: true)
            await opening(EdgeApps.sky, "sky"); await wait(4)
            guard let m = SkyHost.model else { say("NO MODEL"); say("DONE"); return }
            say("cast \(m.cast?.days.count ?? -1) past \(m.cast?.past != nil) trouble \(m.trouble ?? "-") hour \(m.hour) brief \(m.brief.count) alone \(m.alone)")
            await shot("today")
            m.hour = 16.5; await wait(0.6); await shot("rain")
            gap.reset(); for i in 0..<60 { m.hour = Double(i) / 60 * 23; await wait(0.016) }; say("PERF scrub worst \(gap.worst)ms")
            m.hour = 13; m.raised = true; await wait(1); await shot("panel")
            m.raised = false; m.day = 2; m.hour = 8; await wait(1); await shot("snowday"); m.toNow()
            m.tab = .week; await wait(2); await shot("week")
            m.picking = true; await wait(1.5); await shot("places"); m.picking = false; await wait(0.5)
            _ = try? await URLSession.shared.data(from: URL(string: "http://localhost:8124/served")!); gap.reset(); m.tab = .map; await wait(9); say("PERF map open worst \(gap.worst)ms frames \(m.maps.list.count) at \(m.maps.spot) mem \(mem())"); await shot("map-cloud")
            _ = try? await URLSession.shared.data(from: URL(string: "http://localhost:8124/served")!)
            m.maps.index[.cloud] = m.maps.list.count - 5; await wait(4); await shot("map-cloud-later")
            gap.reset(); m.maps.playing = true; let s0 = m.maps.spot; await wait(8); say("PERF play worst \(gap.worst)ms from \(s0) to \(m.maps.spot) mem \(mem())"); m.maps.playing = false
            @MainActor func served(_ n: String) async { say("tiles \(n) settled \(m.maps.settled)"); _ = try? await URLSession.shared.data(from: URL(string: "http://localhost:8124/served")!) }
            for l in [SkyLayer.pixel, .mixed, .wind, .snow, .space, .storm] {
                gap.reset(); m.maps.layer = l; await wait(8); say("layer \(l.rawValue) frames \(m.maps.list.count) at \(m.maps.spot) worst \(gap.worst)ms trouble \(m.maps.trouble) mem \(mem())"); await served(l.rawValue); await shot("map-\(l.rawValue)")
            }
            _ = try? await URLSession.shared.data(from: URL(string: "http://localhost:8124/storm")!)
            await m.maps.load(force: true); await wait(6); say("storms \(m.maps.storms.count) \(m.maps.storms.first?.name ?? "") \(m.maps.storms.first?.points.count ?? 0)"); await shot("map-typhoon")
            m.tab = .news; await wait(3); say("news near \(m.news.near.count) land \(m.news.land.count) now \(m.news.now.map { $0.0.name }) wide \(m.news.wide) blind \(m.news.blind) trouble \(m.news.trouble) titles \(m.news.near.map { $0.title })"); await shot("news")
            func tap(_ v: UIView, _ l: String) -> Bool { for e in (v.accessibilityElements ?? []) { if let o = e as? NSObject, o.accessibilityLabel?.contains(l) == true { return o.accessibilityActivate() }; if let w = e as? UIView, tap(w, l) { return true } }; for w in v.subviews where tap(w, l) { return true }; return false }
            say("tap \(tap(view, "全国"))"); await wait(1.5); await shot("news-land")
            say("tap quake \(tap(view, "見本県沖"))"); await wait(3); await shot("news-quake"); presentedViewController?.dismiss(animated: false); view.window?.rootViewController?.dismiss(animated: false); await wait(1)
            say("back \(m.back()) \(m.tab) \(m.back())")
            weak var gone = SkyHost.model
            EdgeApps.sky.close(to: r); await wait(1); await shot("closed"); let ok = await EdgeApps.sky.quit(); await wait(4); say("GONE sky \(ok) \(gone == nil) mem \(mem())")
            // 3つのボタンがないとき（カレンダーから）
            HibiNav.shared.set(on: false, light: false, height: 48, in: view)
            EdgeApps.sky.open(vc: self, from: CGRect(x: 260, y: 60, width: 60, height: 40)); await wait(5); say("alone \(SkyHost.model?.alone ?? false)"); await shot("alone")
            say("DONE")
        }
    }
}
/// いちばん長く止まった時間
final class Gap { var worst = 0, last = 0.0; var link: CADisplayLink?
    init() { let l = CADisplayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l }
    func reset() { worst = 0; last = CACurrentMediaTime() }
    @objc func tick() { let n = CACurrentMediaTime(); if last > 0 { worst = max(worst, Int((n - last) * 1000)) }; last = n } }
func mem() -> String { var i = task_vm_info_data_t(), c = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &c) } }; return "\(i.phys_footprint >> 20)MB" }
