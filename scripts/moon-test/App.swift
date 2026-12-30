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
            say("mem start \(mem())"); let gap = Gap()
            @MainActor func shoot(_ n: String) { var l: [Int] = []; for _ in 0..<3 { let t = CACurrentMediaTime(); let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; let k = 300 / view.bounds.width; _ = UIGraphicsImageRenderer(size: CGSize(width: 300, height: view.bounds.height * k), format: f).image { _ in view.drawHierarchy(in: CGRect(x: 0, y: 0, width: 300, height: view.bounds.height * k), afterScreenUpdates: false) }.jpegData(compressionQuality: 0.6); l.append(Int((CACurrentMediaTime() - t) * 1000)) }; say("PERF shot \(n) \(l)ms") }
            for round in 1...2 {
                await opening(EdgeApps.drive, "drive"); await wait(8); shoot("drive"); await shot("drive\(round)")
                weak var d = DriveController.shared; weak var dw = webIn(DriveController.shared.view)
                gap.reset(); DriveController.shared.testTune("open"); await wait(2); DriveController.shared.testTune("full"); await wait(6); say("PERF open music over drive worst \(gap.worst)ms count \(EdgeAppHost.count)"); shoot("music"); await shot("music\(round)")
                weak var p = MuHost.ready(), pw = MuHost.ready().engine.webView
                say("mem both \(mem())")
                // 四角のボタンと同じ順で、しまう
                gap.reset(); let t = CACurrentMediaTime(); let front = EdgeAppHost.top; front?.close(to: r); for h in [EdgeApps.watch, EdgeApps.music, EdgeApps.drive] where h !== front { h.closeNow() }
                say("PERF close call \(Int((CACurrentMediaTime() - t) * 1000))ms"); await wait(0.6); say("PERF close worst \(gap.worst)ms open \(EdgeAppHost.count) \(EdgeApps.drive.isOpen) \(EdgeApps.music.isOpen)"); await shot("closed\(round)")
                gap.reset(); for n in ["drive", "music"] { let ok = await EdgeApps.host(n)!.quit(); say("quit \(n) \(ok)"); await wait(0.06) }; await wait(1); say("PERF quit worst \(gap.worst)ms")
                await wait(4); say("GONE drive \(d == nil) web \(dw == nil) player \(p == nil) web \(pw == nil) mem \(mem())")
            }
            for n in ["watch", "yoi", "jam", "gyoukai"] {
                let h = EdgeApps.host(n)!
                for k in 1...2 {
                    await opening(h, n); await wait(5); await shot("\(n)\(k)")
                    weak var w = self.view.subviews.compactMap { webIn($0) }.last
                    say("\(n) web \(w != nil) mem \(mem())"); h.close(to: r); let ok = await h.quit(); await wait(4); say("GONE \(n) \(ok) web \(w == nil) mem \(mem())")
                }
            }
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
