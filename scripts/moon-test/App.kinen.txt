import SwiftUI
import WebKit

@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.makeKeyAndVisible(); window = w; return true
    }
}
/// kinen を、ひび手帳と同じように WKWebView の中の iframe で開く
final class Base: UIViewController {
    let web = WKWebView(frame: .zero)
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; web.frame = view.bounds; web.autoresizingMask = [.flexibleWidth, .flexibleHeight]; web.scrollView.contentInsetAdjustmentBehavior = .never; view.addSubview(web)
        web.load(URLRequest(url: URL(string: "http://localhost:8126/scripts/moon-test/kinen.html")!))
        Task { @MainActor in
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            while true { try? await Task.sleep(for: .seconds(0.4))
                let s = (try? await web.evaluateJavaScript("window.report?report():'-'")) as? String ?? "?"
                try? s.write(toFile: "/tmp/moon/state.txt", atomically: true, encoding: .utf8) }
        }
    }
}
