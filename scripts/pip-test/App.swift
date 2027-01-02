import SwiftUI
import WebKit

@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.makeKeyAndVisible(); window = w; return true
    }
}
func log(_ s: String) { let u = URL(fileURLWithPath: "/tmp/pip/log.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
func check(_ n: String, _ ok: Bool) { log((ok ? "OK   " : "FAIL ") + n) }

final class Base: UIViewController {
    var m: WaModel? { WaHost.model }
    var has: Bool { OrbitEmbed.defaults.data(forKey: "wa.now") != nil }
    func nap(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func open() async { EdgeApps.watch.open(vc: self); for _ in 0..<50 where !EdgeApps.watch.isOpen { await nap(0.1) }; await nap(0.8) }
    func close() async { EdgeApps.watch.close(); for _ in 0..<50 where EdgeApps.watch.isOpen { await nap(0.1) }; await nap(1) }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemIndigo; OrbitEmbed.embedded = true
        let args = ProcessInfo.processInfo.arguments
        Task { @MainActor in
            await nap(1)
            if args.contains("one") {
                OrbitEmbed.defaults.removeObject(forKey: "wa.now"); await open()
                check("はじめて開くとホーム", m?.current == nil)
                m?.testWatch("aaa"); m?.testBeat(t: 100, on: true, pip: true); check("見ているあいだ印がある", has)
                m?.toggle(); check("自分で止めると印が消える", !has)
                m?.testBeat(t: 101, on: true, pip: true); check("再開で印が戻る", has)
                m?.testBeat(t: 102, on: false, pip: true); check("小窓の一時停止で消える", !has)
                m?.testBeat(t: 103, on: true, pip: true); m?.stop(); check("×で閉じると消える", !has && m?.current == nil)
                m?.testWatch("aaa"); m?.testBeat(t: 590, on: true, pip: false); m?.testEnd(); check("見終わると消える", !has)
                m?.testWatch("aaa"); m?.testBeat(t: 100, on: true, pip: true)
                await close(); check("Fire を閉じると消える", !has)
                m?.testBeat(t: 110, on: true, pip: true); check("しまったまま小窓で再生", m?.watching == true && has)
                EdgeAppHost.sweep(low: true); await nap(1.5); check("小窓の再生中は片づけない", m != nil)
                m?.testBeat(t: 111, on: true, pip: false); check("しまったまま小窓を閉じたら止まる", m?.playing == false && !has)
                EdgeAppHost.sweep(low: true); await nap(1.5); check("見ていなければ、いままでどおり片づける", m == nil)
                await open(); check("片づけたあとはホーム", m?.current == nil && m?.wide == false)
                m?.testWatch("aaa"); m?.testBeat(t: 100, on: true, pip: true)
                NotificationCenter.default.post(name: UIApplication.willTerminateNotification, object: nil); check("切り替え画面ではらうと消える", !has)
                _ = m?.site(.instagram); _ = m?.site(.tiktok); m?.tab = .home; m?.lighten(); check("見えているサイトだけ残す", m?.sites.keys.map(\.rawValue) == ["instagram"])
                m?.tab = .video; m?.lighten(); check("見えていないサイトを片づける", m?.sites.isEmpty == true)
                await nap(6); m?.testBeat(t: 234, on: true, pip: true); check("強制終了の直前", has); log("KILL ME")
            } else if args.contains("two") {
                await open(); check("続きの画面に戻る", m?.current?.id == "aaa" && m?.position == 234 && m?.duration == 600 && m?.wide == true); check("勝手に鳴らない", m?.playing == false); check("印は1回だけ", !has); await nap(2); log("SHOT"); await nap(4)
                log("KILL ME")
            } else if args.contains("three") {
                await open(); check("止まったまま終わったら、もう戻らない", m?.current == nil)
                m?.testWatch("aaa"); m?.testOld(hours: 4); log("KILL ME")
            } else {
                await open(); check("4時間前のものには戻らない", m?.current == nil && !has); await nap(1); log("SHOT"); await nap(4); log("KILL ME")
            }
        }
    }
}
