import UIKit
final class Main: UIViewController {
    let l = UILabel()
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        func b(_ t: String, _ y: CGFloat, _ i: [Any]) { let b = UIButton(type: .system, primaryAction: UIAction(title: t) { [weak self] _ in self?.present(UIActivityViewController(activityItems: i, applicationActivities: nil), animated: true) }); b.frame = CGRect(x: 20, y: y, width: 300, height: 50); view.addSubview(b) }
        b("share-url", 120, [URL(string: "https://github.com/apple/swift")!]); b("share-text", 180, ["この記事よかった https://github.com/nodejs/node 読んで"])
        l.frame = CGRect(x: 20, y: 240, width: 380, height: 300); l.numberOfLines = 0; l.accessibilityIdentifier = "state"; view.addSubview(l)
        _ = HibiGroup.write(try! JSONSerialization.data(withJSONObject: ["g": ["デザイン", "読みもの", "動画", "行きたい"], "k": ["あとで見る", "参考にしたい", "冬"]]), LinkBox.meta)
        LinkBox.drop(Array(LinkBox.waiting().keys))
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in
            let r = await LinkHost.run(["do": "take"])["list"] as? [[String: Any]] ?? []
            self?.l.text = "n=\(r.count) " + r.map { "[\($0["u"] ?? "")|\($0["t"] ?? "")|\($0["g"] ?? "")|\($0["k"] ?? "")|\($0["m"] ?? "")|img \(($0["img"] as? String)?.count ?? 0) \($0["w"] ?? "")x\($0["h"] ?? "")]" }.joined(separator: "\n") } }
    }
}
@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Main(); w.makeKeyAndVisible(); window = w; return true }
}
