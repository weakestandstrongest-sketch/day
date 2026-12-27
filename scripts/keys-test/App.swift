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
        f.font = .systemFont(ofSize: 22); f.accessibilityIdentifier = "field"; f.autocorrectionType = .no; view.addSubview(f)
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
        if g.contains("-photo") {
            c.photo = true; c.dim = 0.3
            let im = UIGraphicsImageRenderer(size: CGSize(width: 1260, height: 1000)).image { x in
                let s = CGGradient(colorsSpace: nil, colors: [UIColor.systemOrange.cgColor, UIColor.systemPurple.cgColor, UIColor.systemTeal.cgColor] as CFArray, locations: nil)!
                x.cgContext.drawLinearGradient(s, start: .zero, end: CGPoint(x: 1260, y: 1000), options: [])
            }
            if let u = HibiGroup.folder { try? im.jpegData(compressionQuality: 0.8)?.write(to: u.appendingPathComponent("hibi-keys.jpg")) }
            KeyboardController.testPhoto = im
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: "config")
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Main(); if c.look == "dark" { w.overrideUserInterfaceStyle = .dark } else { w.overrideUserInterfaceStyle = .light }; w.makeKeyAndVisible(); window = w
        return true
    }
}
