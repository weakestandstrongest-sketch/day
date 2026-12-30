import SwiftUI
import MapKit
import WebKit

@main final class Delegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = Base(); w.makeKeyAndVisible(); window = w; return true
    }
}
final class Base: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemGray2
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            HibiNav.shared.set(on: true, light: false, height: 48, in: view)
            EdgeApps.drive.open(vc: self, from: CGRect(x: 40, y: 700, width: 56, height: 56))
            var pad: UIView?
            while true {
                try? await Task.sleep(for: .seconds(0.25))
                guard let m = DriveController.shared.testMap else { continue }
                if pad == nil { let v = UIView(frame: CGRect(x: 60, y: 260, width: 300, height: 240)); v.isAccessibilityElement = true; v.accessibilityLabel = "PAD"; v.accessibilityTraits = .button; m.superview?.addSubview(v); v.backgroundColor = .clear; m.addSubview(v); pad = v }
                let p = m.annotations.first { $0 is DrivePuck }?.coordinate, s = p.map { m.convert($0, toPointTo: m) } ?? .zero
                try? "\(Int(m.camera.centerCoordinateDistance)) \(String(format: "%.2f", DriveController.shared.zoom)) \(Int(s.x)) \(Int(s.y)) \(p.map { String(format: "%.5f", $0.latitude) } ?? "-") \(Int(m.bounds.width))x\(Int(m.bounds.height)) p\(Int(m.camera.pitch)) z\(m.isZoomEnabled)".write(toFile: "/tmp/moon/state.txt", atomically: true, encoding: .utf8)
            }
        }
    }
}
