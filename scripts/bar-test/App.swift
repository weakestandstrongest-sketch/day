import SwiftUI
import UIKit

func note(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/mu/log.txt"), l = s + "\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(l.data(using: .utf8)!); try? h.close() } else { try? l.write(to: u, atomically: true, encoding: .utf8) }
}
@main struct BarApp: App { var body: some Scene { WindowGroup { Raw().ignoresSafeArea() } } }

struct Raw: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> RawVC { RawVC() }
    func updateUIViewController(_ v: RawVC, context: Context) {}
}
final class RawVC: UIViewController, UITabBarDelegate {
    var bars: [UITabBar] = []
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        for i in 0..<30 {
            let l = UILabel(frame: CGRect(x: 10, y: CGFloat(60 + i * 28), width: 400, height: 26)); l.text = "2026年 予定 \(i) 大阪 冬休み セブンイレブン 比叡山坂本"; l.textColor = .black
            l.backgroundColor = i % 3 == 0 ? UIColor(red: 0.96, green: 0.8, blue: 0.78, alpha: 1) : i % 3 == 1 ? .white : UIColor(red: 0.8, green: 0.86, blue: 0.95, alpha: 1); view.addSubview(l)
        }
        let frames = [CGRect(x: 0, y: 100, width: 420, height: 83), CGRect(x: 12, y: 230, width: 324, height: 62), CGRect(x: 12, y: 340, width: 324, height: 49), CGRect(x: 110, y: 440, width: 200, height: 62), CGRect(x: 0, y: 912 - 83, width: 420, height: 83)]
        for (k, f) in frames.enumerated() {
            let b = UITabBar(frame: f); b.delegate = self
            let names = k == 3 ? [("今日", "house"), ("予定", "calendar")] : [("カレンダー", "calendar"), ("タイムライン", "list.bullet"), ("日記", "book"), ("ふりかえり", "waveform")]
            b.items = names.enumerated().map { UITabBarItem(title: $1.0, image: UIImage(systemName: $1.1), tag: $0) }
            b.selectedItem = b.items?[0]; b.tintColor = UIColor(red: 0.88, green: 0.5, blue: 0.47, alpha: 1)
            view.addSubview(b); bars.append(b)
        }
    }
    override func viewDidAppear(_ a: Bool) {
        super.viewDidAppear(a)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            for (k, b) in self.bars.enumerated() { note("BAR \(k) frame=\(b.frame) fits=\(b.sizeThatFits(CGSize(width: 420, height: 100))) intrinsic=\(b.intrinsicContentSize) margins=\(b.layoutMargins) safe=\(b.safeAreaInsets)"); if k < 4 { self.dump(b, 1) } }
        }
    }
    func dump(_ v: UIView, _ d: Int) { for s in v.subviews { note(String(repeating: "  ", count: d) + "\(type(of: s)) \(s.frame) a=\(s.alpha) h=\(s.isHidden) clip=\(s.clipsToBounds) r=\(s.layer.cornerRadius) ui=\(s.isUserInteractionEnabled) g=\(s.gestureRecognizers?.map { "\(type(of: $0))" } ?? [])"); if d < 6 { dump(s, d + 1) } } }
    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) { note("PICK bar=\(bars.firstIndex(of: tabBar) ?? -1) \(item.tag)") }
}
