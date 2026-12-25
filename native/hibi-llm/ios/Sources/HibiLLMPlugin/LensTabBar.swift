import UIKit
import SwiftUI

// 下のバーのタブ。iOS 26 では iPhone 純正のタブバー（UITabBar）をそのまま使う：
// 選んでいるところがガラスの粒になり、押す・指ですべらせると、レンズのようにふくらんで下の文字や色をゆがめながら動く。

struct LensTab: Equatable {
    let id: String
    var title = ""
    var symbol = ""
    /// 記号にない絵のとき
    var image: UIImage?
    var badge = 0
    var label = ""
}

@available(iOS 26.0, *)
struct LensTabs: UIViewRepresentable {
    static let height: CGFloat = 62
    let tabs: [LensTab]
    /// 選んでいるもの（どれでもなければ nil）
    let selected: String?
    var tint: Color = .accentColor
    let onPick: (String) -> Void

    func makeUIView(context: Context) -> LensBox { LensBox() }

    func updateUIView(_ v: LensBox, context: Context) {
        v.onPick = onPick
        v.show(tabs, selected, UIColor(tint), animated: !context.transaction.disablesAnimations && v.window != nil)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LensBox, context: Context) -> CGSize? {
        CGSize(width: proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: Self.height)).width, height: Self.height)
    }
}

/// 純正のタブバーは、左右にあき（21pt）をとってガラスの板を置く。そのぶん外へ広げて、板がこの枠にぴったり重なるようにする
@available(iOS 26.0, *)
final class LensBox: UIView, UITabBarDelegate {
    private let bar = UITabBar()
    private var tabs: [LensTab] = []
    private var wanted: String?
    private var side: CGFloat = 21, top: CGFloat = 0
    private var fix: DispatchWorkItem?
    var onPick: ((String) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        bar.delegate = self
        addSubview(bar)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ list: [LensTab], _ selected: String?, _ tint: UIColor, animated: Bool) {
        if bar.tintColor != tint { bar.tintColor = tint }
        if list.map(\.id) != tabs.map(\.id) || bar.items == nil {
            bar.setItems(list.enumerated().map { UITabBarItem(title: nil, image: nil, tag: $0.offset) }, animated: false)
            tabs = []
        }
        for (i, t) in list.enumerated() where i >= tabs.count || tabs[i] != t {
            guard let item = bar.items?[i] else { continue }
            item.title = t.title.isEmpty ? nil : t.title
            item.image = t.image ?? UIImage(systemName: t.symbol)
            item.badgeValue = t.badge > 0 ? "\(min(t.badge, 99))" : nil
            item.accessibilityLabel = t.label.isEmpty ? t.title : t.label
        }
        tabs = list
        wanted = selected
        sync()
    }

    /// 選んでいるものを、アプリの状態に合わせる
    private func sync() {
        fix?.cancel(); fix = nil
        let item = tabs.firstIndex { $0.id == wanted }.flatMap { bar.items?[$0] }
        if bar.selectedItem !== item { bar.selectedItem = item }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
        bar.layoutIfNeeded()
        // iPhone の種類や iOS の版で、あきが違っても合うように、板の場所を測って直す
        if let plate = bar.subviews.filter({ $0.frame.width > bar.bounds.width * 0.5 && $0.frame.height > 40 && $0.frame.height < 90 }).max(by: { $0.frame.width < $1.frame.width }),
           abs(plate.frame.minX - side) > 0.5 || abs(plate.frame.minY - top) > 0.5, plate.frame.minX < 60, plate.frame.minY < 30 {
            side = plate.frame.minX; top = plate.frame.minY
            place()
        }
    }

    private func place() {
        let f = CGRect(x: -side, y: -top, width: bounds.width + side * 2, height: bar.sizeThatFits(bounds.size).height)
        if bar.frame != f { bar.frame = f }
    }

    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { bounds.contains(p) }

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        guard tabs.indices.contains(item.tag) else { return }
        onPick?(tabs[item.tag].id)
        // 押しても画面が切りかわらなかったとき（シートを開くだけのタブなど）は、元のところへ戻す
        fix?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.sync() }
        fix = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: w)
    }
}
