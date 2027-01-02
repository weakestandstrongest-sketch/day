import UIKit

/// ホーム画面と、そこから開いたアプリの下に出す3つのボタン（戻る・ホーム・最近使ったアプリ）。
/// yoi・ミュージックなど、ひび手帳のページの上に重なるアプリの上にも出るように、iPhone の側で描く。
/// 押されたら JS（hmNavPress）に伝え、どうするかは JS が決める
@MainActor
final class HibiNav {
    static let shared = HibiNav()
    var onTap: ((String, String?) -> Void)?
    private(set) var on = false
    private var light = false
    private var covered = false
    private var coveredDark = false
    private weak var root: UIView?
    private var bar: Bar?

    /// 画面の下のあき（iPhone のバーのところ）に足す高さ。重ねるアプリは、このぶん中身を上へよける
    private(set) var extra: CGFloat = 0
    /// 3つのボタンの段の高さ（出ていなければ 0）
    var tall: CGFloat { on ? bar?.bounds.height ?? 0 : 0 }

    func set(on: Bool, light: Bool, height: CGFloat, in root: UIView) {
        self.root = root
        let b = bar ?? make(root)
        b.tall.constant = height
        extra = on ? max(0, height - root.safeAreaInsets.bottom) : 0
        self.light = light
        if on != self.on {
            self.on = on
            b.isUserInteractionEnabled = on
            UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState]) { b.alpha = on ? 1 : 0 }
        }
        paint(animated: true)
        front()
    }

    /// 重ねるアプリが上に出ている：ページがどんな色でも見えるように、うしろをぼかす。dark：いつも暗いアプリ（ミュージック・動画）
    /// 出ているアプリが自分で明るさを決めるとき（ドライブの昼・夜）
    var coverStyle: UIUserInterfaceStyle = .unspecified { didSet { if oldValue != coverStyle { paint(animated: false) } } }
    func setCovered(_ v: Bool, dark: Bool) { covered = v; coveredDark = dark; paint(animated: true) }

    /// いちばん手前へ（重ねるアプリが手前に出てくるたびに呼ぶ）
    func front() {
        if let bar, on { bar.superview?.bringSubviewToFront(bar) }
        HibiAssist.shared.front() // 浮かぶボタンは、さらにその上
    }

    private func paint(animated: Bool) {
        guard let bar else { return }
        bar.overrideUserInterfaceStyle = covered ? (coveredDark ? .dark : coverStyle) : (light ? .light : .dark)
        let work = { bar.back.alpha = self.covered ? 1 : 0 }
        if animated { UIView.animate(withDuration: 0.25, animations: work) } else { work() }
    }

    private func make(_ root: UIView) -> Bar {
        let b = Bar()
        b.alpha = 0
        b.isUserInteractionEnabled = false
        b.translatesAutoresizingMaskIntoConstraints = false
        b.onTap = { [weak self] k in
            guard let self else { return }
            self.onTap?(k, k == "back" ? nil : self.shot())
        }
        root.addSubview(b)
        b.tall = b.heightAnchor.constraint(equalToConstant: 56)
        NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: root.leadingAnchor), b.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                                     b.bottomAnchor.constraint(equalTo: root.bottomAnchor), b.tall])
        bar = b
        return b
    }

    /// 最近使ったアプリの一覧に出す、いまの画面の小さな写真（3つのボタンはのぞく。保存はしない）→ JPEG の base64
    private func shot() -> String? {
        guard let root, let bar, root.bounds.width > 0 else { return nil }
        let k = 300 / root.bounds.width
        let size = CGSize(width: 300, height: (root.bounds.height - bar.bounds.height) * k)
        guard size.height > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            root.drawHierarchy(in: CGRect(x: 0, y: 0, width: 300, height: root.bounds.height * k), afterScreenUpdates: false)
        }
        return img.jpegData(compressionQuality: 0.6)?.base64EncodedString()
    }

    final class Bar: UIView {
        let back = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        var tall: NSLayoutConstraint!
        var onTap: ((String) -> Void)?

        init() {
            super.init(frame: .zero)
            back.frame = bounds
            back.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            back.alpha = 0
            addSubview(back)
            let row = UIStackView()
            row.distribution = .fillEqually
            row.translatesAutoresizingMaskIntoConstraints = false
            for (key, label) in [("back", "戻る"), ("home", "ホーム"), ("recents", "最近使ったアプリ")] {
                let b = UIButton(type: .custom)
                b.setImage(Bar.glyph(key), for: .normal)
                b.tintColor = UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(white: 0.1, alpha: 1) }
                b.contentVerticalAlignment = .top
                b.accessibilityLabel = label
                b.accessibilityIdentifier = "hibinav-\(key)"
                var c = UIButton.Configuration.plain()
                c.image = Bar.glyph(key)
                c.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 20, bottom: 4, trailing: 20)
                b.configuration = c
                b.configurationUpdateHandler = { x in
                    UIView.animate(withDuration: 0.14, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                        x.imageView?.transform = x.isHighlighted ? CGAffineTransform(scaleX: 0.8, y: 0.8) : .identity
                    }
                }
                b.addAction(UIAction { [weak self] _ in self?.onTap?(key) }, for: .touchUpInside)
                row.addArrangedSubview(b)
            }
            addSubview(row)
            NSLayoutConstraint.activate([row.centerXAnchor.constraint(equalTo: centerXAnchor), row.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.81),
                                         row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        /// 三角・丸・四角（ページの #hmNav と同じ形）
        private static func glyph(_ key: String) -> UIImage {
            let k: CGFloat = 26.0 / 24
            return UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { _ in
                UIColor.black.set()
                let p: UIBezierPath
                switch key {
                case "back":
                    p = UIBezierPath()
                    p.move(to: CGPoint(x: 17 * k, y: 5.5 * k)); p.addLine(to: CGPoint(x: 17 * k, y: 18.5 * k)); p.addLine(to: CGPoint(x: 5.8 * k, y: 12 * k)); p.close()
                case "home": p = UIBezierPath(arcCenter: CGPoint(x: 13, y: 13), radius: 6.8 * k, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                default: p = UIBezierPath(roundedRect: CGRect(x: 5.8 * k, y: 5.8 * k, width: 12.4 * k, height: 12.4 * k), cornerRadius: 0.8 * k)
                }
                p.lineWidth = 2.4 * k; p.lineJoinStyle = .round
                p.fill(); p.stroke()
            }.withRenderingMode(.alwaysTemplate)
        }
    }
}
