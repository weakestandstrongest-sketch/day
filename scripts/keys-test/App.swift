import UIKit
import HibiKeysCore

final class Field: UITextView {
    lazy var own: KeyboardController = { let k = KeyboardController(); k.view.translatesAutoresizingMaskIntoConstraints = false; return k }()
    override var inputViewController: UIInputViewController? { ProcessInfo.processInfo.arguments.contains("-real") ? nil : own }
}
final class Main: UIViewController {
    let f = Field()
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        for i in 0..<24 { let s = UIView(frame: CGRect(x: 0, y: CGFloat(i) * 40, width: 500, height: 20)); s.backgroundColor = [.systemRed, .systemYellow, .systemGreen, .systemBlue][i % 4]; view.addSubview(s) }
        if ProcessInfo.processInfo.arguments.contains("-share") { // キーボードから返ってきた印も出す
            let t = UILabel(frame: CGRect(x: 16, y: 360, width: 380, height: 60)); t.numberOfLines = 0; t.font = .systemFont(ofSize: 12); t.accessibilityIdentifier = "state"; view.addSubview(t)
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in t.text = (UserDefaults.standard.string(forKey: "shared") ?? "") + " seen=" + (HibiGroup.newest(HibiGroup.keysSeen).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "-") }
        }
        if ProcessInfo.processInfo.arguments.contains("-bar") { let t = UIToolbar(frame: CGRect(x: 0, y: 0, width: 420, height: 44)); t.items = [UIBarButtonItem(title: "bar", style: .plain, target: nil, action: nil)]; f.inputAccessoryView = t }
        f.font = .systemFont(ofSize: 22); f.accessibilityIdentifier = "field"; f.autocorrectionType = ProcessInfo.processInfo.arguments.contains("eng") ? .default : .no; view.addSubview(f)
    }
    override func viewWillLayoutSubviews() { f.frame = CGRect(x: 16, y: 80, width: view.bounds.width - 32, height: 260) }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); f.becomeFirstResponder() }
}
@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let g = ProcessInfo.processInfo.arguments; var c = KeysConfig()
        c.layout = g.contains("-qwerty") ? "qwerty" : "flick"; c.look = g.contains("-light") ? "light" : "dark"; c.phrases = ["いまから帰る", "ありがとうございます！", "少し遅れます"]; c.words = [UserWord(w: "応用数理ゼミ", r: "おうようすうりぜみ")]; c.learn = false
        c.plans = [.init(d: "2099-01-05", t: "14:00", n: "ゼミ")]
        if let i = g.firstIndex(of: "-side") { c.side = g[i + 1]; c.left = g.contains("-left"); c.keyW = 0.74; c.favs = ["😂", "👍", "😊", "🙏", "❤️", "✨", "😭", "🎉"]
            var s = KeysSkin(); s.bg = ["24221FFF"]; s.key = "EFEAE0FF"; s.side = "FFFFFF26"; s.sideInk = "FFFFFFFF"; s.ink = "000000FF"; s.bar = "FFFFFFFF"; s.down = "E3B7BA6B"; s.edge = "FFFFFF00"; s.pop = "FFFFFFFF"; s.popInk = "000000FF"; s.acc = "E3B7BAFF"; s.accInk = "000000FF"; s.fn = "E3B7BAFF"; s.fnInk = "000000FF"; s.dark = true; s.r = 0.14; c.skin = s }
        if g.contains("-big") { c.keyH = 1.2; c.text = 1.2 }
        if g.contains("-skin1") { // グラデーション・明朝・輪
            var s = KeysSkin(); s.bg = ["F3ECDDFF", "E6DAC3FF"]; s.ang = 0; s.key = "FFFAF0CC"; s.side = "FFFAF066"; s.ink = "000000FF"; s.bar = "000000FF"; s.down = "8C3B2A6B"; s.edge = "A09A8C4D"; s.pop = "EAE4D8FF"; s.popInk = "000000FF"; s.acc = "8C3B2AFF"; s.accInk = "FFFFFFFF"; s.dark = false; s.r = 0.08; s.font = "min"; s.fx = "ring"; c.skin = s
        }
        if g.contains("-skin2") { // 写真・丸ゴシック・粒
            var s = KeysSkin(); s.bg = ["40304AFF"]; s.key = "FFFFFF2E"; s.side = "FFFFFF17"; s.ink = "FFFFFFFF"; s.bar = "FFFFFFFF"; s.down = "FFF1D86B"; s.edge = "FFFFFF42"; s.pop = "606777FF"; s.popInk = "FFFFFFFF"; s.acc = "FFF1D8FF"; s.accInk = "000000FF"; s.dark = true; s.r = 0.5; s.font = "maru"; s.fx = "spark"; c.skin = s
        }
        if g.contains("-photo") {
            c.photo = true; c.dim = 0.3
            let im = UIGraphicsImageRenderer(size: CGSize(width: 1260, height: 1000)).image { x in
                let s = CGGradient(colorsSpace: nil, colors: [UIColor.systemOrange.cgColor, UIColor.systemPurple.cgColor, UIColor.systemTeal.cgColor] as CFArray, locations: nil)!
                x.cgContext.drawLinearGradient(s, start: .zero, end: CGPoint(x: 1260, y: 1000), options: [])
            }
            if let d = im.jpegData(compressionQuality: 0.8) { HibiGroup.write(d, HibiGroup.keysPhoto) }
            KeyboardController.testPhoto = im
        }
        if !g.contains("-share") { HibiGroup.remove(HibiGroup.keysName) } // 前の試験の設定を残さない
        // ひび手帳と同じ道すじ：App Group に置いたものを、本物のキーボードが読むか
        if let i = g.firstIndex(of: "-share") {
            c.stamp = g[i + 1]; var o = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c))) as? [String: Any] ?? [:]; o["at"] = Date().timeIntervalSince1970
            if c.photo != true { HibiGroup.remove(HibiGroup.keysPhoto) }
            let ok = (try? JSONSerialization.data(withJSONObject: o)).map { HibiGroup.write($0, HibiGroup.keysName) } ?? false
            UserDefaults.standard.set("groups=\(HibiGroup.folders.count) wrote=\(ok)", forKey: "shared")
        }
        if !g.contains("-qwerty") { UserDefaults.standard.removeObject(forKey: "scale"); UserDefaults.standard.removeObject(forKey: "alone") }
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: "config")
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Main(); if c.look == "dark" { w.overrideUserInterfaceStyle = .dark } else { w.overrideUserInterfaceStyle = .light }; w.makeKeyAndVisible(); window = w
        return true
    }
}
