import UIKit
import SwiftUI

// アプリ版の下のバーと右下の丸いボタンを、iPhone 本物の部品にする（iOS 26 では Liquid Glass）。
// ひび手帳の画面（Web）の上に重ね、押されたらひび手帳に伝える。中身の切り替えはひび手帳がする。

struct HibiTab: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
}

final class HibiTabState: ObservableObject {
    @Published var tabs: [HibiTab] = []
    @Published var selected = ""
    @Published var fab = "plus"
    @Published var fabLabel = "追加"
    @Published var tint: Color = Color(red: 0.88, green: 0.5, blue: 0.47)
    @Published var fabInk: Color = .white
    @Published var hidden = false
    /// 出入りのときに下へしまう（Jam・Gyoukai のバー。ひび手帳のバーと入れかわる）
    @Published var tucked = false
    /// false: no round button (灯 or an app opened inside ひび手帳 that has none)
    @Published var fabShown = true
    /// バーの幅の上限（タブが少ないアプリ：one は 200。nil なら画面いっぱい）
    @Published var maxWidth: CGFloat? = nil
    /// 読み進めているあいだ：バーを、いまのタブの丸1つに縮める
    @Published var compact = false
    /// ＋を押したままにすると、追加するものを選べる（手帳の画面だけ）
    @Published var fabHold = false
}

/// ＋：ぽんと押すと onTap。0.19 秒押したままにすると down、そのまま動かすと move、離すと up（指の場所は画面の左上から）
struct HoldFab<Label: View>: View {
    let hold: Bool
    let label: Label
    var onTap: () -> Void
    var onHold: (String, CGPoint) -> Void
    @GestureState private var pressing = false
    @State private var held = false
    @State private var moved = false
    @State private var on = false
    @State private var timer: DispatchWorkItem?

    private func begin(_ p: CGPoint) {
        on = true; moved = false; held = false; timer?.cancel()
        guard hold else { return }
        let w = DispatchWorkItem { held = true; onHold("down", p) }
        timer = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19, execute: w)
    }
    var body: some View {
        label
            .scaleEffect(pressing && !held ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: pressing)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($pressing) { _, st, _ in st = true }
                    .onChanged { v in
                        if !on { begin(v.startLocation) }
                        if held { onHold("move", v.location); return }
                        if hypot(v.translation.width, v.translation.height) > 14 { moved = true }
                    }
                    .onEnded { v in
                        timer?.cancel(); timer = nil; on = false
                        if held { held = false; onHold("up", v.location) } else if !moved { onTap() }
                    }
            )
            .onChange(of: pressing) { now in
                // 電話などで指の動きがとちゅうで切れたとき（onEnded が来ない）
                if !now { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { if !pressing && on { on = false; timer?.cancel(); timer = nil; if held { held = false; onHold("cancel", .zero) } } } }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
    }
}

/// Lets touches through everywhere except where `hit` says there is a real button.
/// (The SwiftUI host is a full-width strip; without this its empty parts, and the whole strip
/// while the bar is hidden, swallowed taps meant for ひび手帳's own buttons under it.)
final class HibiPassView: UIView {
    var hit: ((CGPoint, CGSize) -> Bool)?
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01, hit?(p, bounds.size) ?? false else { return nil }
        return super.hitTest(p, with: e)
    }
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { (hit?(p, bounds.size) ?? false) && super.point(inside: p, with: e) }
}

struct HibiBarView: View {
    /// 沈む：0.28 秒（ease-in-out）。出てくる：0.5 秒でやわらかく止まる（ease-out）
    static let sinkTime = 0.28
    static let sink = Animation.timingCurve(0.45, 0, 0.75, 0.6, duration: sinkTime)
    static let rise = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.5)
    @ObservedObject var s: HibiTabState
    var onTab: (String) -> Void
    var onFab: () -> Void
    var onFabHold: (String, CGPoint) -> Void = { _, _ in }
    var onBar: () -> Void = {}
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 10) {
            if s.compact {
                compactBar.transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
                Spacer(minLength: 0)
            } else {
                bar.frame(maxWidth: s.maxWidth).transition(.scale(scale: 0.5, anchor: .leading).combined(with: .opacity))
            }
            if s.fabShown { fabButton.transition(.scale.combined(with: .opacity)) }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: s.fabShown)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: s.compact)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: s.maxWidth)
        // 沈む・出てくる：沈むときはすっと速く（なめらかに加速）、出てくるときはふわっと減速して止まる（はね返らない）。
        // 動く距離・縮みを小さめにして（ぼかしは、本物のガラスの部品が消えるので使わない）、目で追いやすい動きにする
        .scaleEffect(s.hidden || s.tucked ? 0.96 : 1, anchor: .bottom)
        .offset(y: s.hidden || s.tucked ? 84 : 0)
        .opacity(s.hidden || s.tucked ? 0 : 1)
        .animation(s.hidden || s.tucked ? HibiBarView.sink : HibiBarView.rise, value: s.hidden || s.tucked)
    }

    private var items: some View {
        HStack(spacing: 0) {
            ForEach(s.tabs) { t in
                Button { onTab(t.id) } label: {
                    VStack(spacing: 2) {
                        // アイコンの形（家・吹き出し・カレンダー）で高さが変わると文字の高さもずれるので、枠の高さをそろえる
                        Image(systemName: t.symbol).font(.system(size: 19, weight: .medium))
                            .frame(height: 24)
                        Text(t.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundColor(s.selected == t.id ? s.tint : Color.primary)
                    .background {
                        if s.selected == t.id {
                            Capsule().fill(Color.primary.opacity(0.1)).matchedGeometryEffect(id: "sel", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(s.selected == t.id ? .isSelected : [])
            }
        }
        .padding(5)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: s.selected) // 選んだタブの丸：すべるように移る（はね返りは控えめ）
    }

    /// 縮んだバー：いまのタブの丸1つ。押すと元のバーに戻る
    @ViewBuilder private var compactBar: some View {
        let t = s.tabs.first { $0.id == s.selected }
        let label = Image(systemName: t?.symbol ?? "circle").font(.system(size: 22, weight: .medium)).foregroundColor(s.tint).frame(width: 62, height: 62).contentShape(Circle())
        if #available(iOS 26.0, *) {
            Button(action: onBar) { label }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("下のバーを出す（いまは\(t?.title ?? "")）")
        } else {
            Button(action: onBar) { label.background(.ultraThinMaterial, in: Circle()) }.buttonStyle(.plain)
                .accessibilityLabel("下のバーを出す（いまは\(t?.title ?? "")）")
        }
    }

    @ViewBuilder private var bar: some View {
        if #available(iOS 26.0, *) {
            LensTabs(tabs: s.tabs.map { LensTab(id: $0.id, title: $0.title, symbol: $0.symbol) }, selected: s.selected, tint: s.tint, onPick: onTab)
                .frame(height: LensTabs.height)
        } else {
            items.background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder private var fabButton: some View {
        let label = Image(systemName: s.fab).font(.system(size: 25, weight: .semibold)).foregroundColor(s.fabInk).frame(width: 62, height: 62).contentShape(Circle())
        if #available(iOS 26.0, *) {
            HoldFab(hold: s.fabHold, label: label, onTap: onFab, onHold: onFabHold)
                .glassEffect(.regular.tint(s.tint).interactive(), in: .circle)
                .accessibilityLabel(s.fabLabel)
        } else {
            HoldFab(hold: s.fabHold, label: label.background(s.tint, in: Circle()), onTap: onFab, onHold: onFabHold).accessibilityLabel(s.fabLabel)
        }
    }
}

/// Puts the bar over ひび手帳's page (once) and keeps its state.
final class HibiTabBar {
    static let shared = HibiTabBar()
    let state = HibiTabState()
    private var host: UIHostingController<HibiBarView>?
    private var box: HibiPassView?
    /// 下からの位置（ふだんは画面の下のあき＋10。one はホーム画面から開いたときと同じ高さまで上げる）
    private var bottom: NSLayoutConstraint?
    var onTab: ((String) -> Void)?
    var onFab: (() -> Void)?
    var onFabHold: ((String, CGPoint) -> Void)?
    var onBar: (() -> Void)?

    func install(on vc: UIViewController) {
        guard host == nil, let root = vc.view else { return }
        let h = UIHostingController(rootView: HibiBarView(s: state, onTab: { [weak self] k in self?.onTab?(k) }, onFab: { [weak self] in self?.onFab?() },
                                                            onFabHold: { [weak self] k, p in self?.onFabHold?(k, p) }, onBar: { [weak self] in self?.onBar?() }))
        if #available(iOS 16.4, *) { h.safeAreaRegions = .container } // キーボードをよけない
        h.view.backgroundColor = .clear
        h.view.translatesAutoresizingMaskIntoConstraints = false
        let b = HibiPassView()
        b.backgroundColor = .clear
        b.translatesAutoresizingMaskIntoConstraints = false
        let st = state
        // the capsule: 12pt in from each side; the round button: the last 62pt before the right margin
        b.hit = { p, size in
            if st.hidden || st.tucked || p.y < 0 || p.y > size.height { return false }
            if let mw = st.maxWidth, !st.fabShown { return abs(p.x - size.width / 2) <= mw / 2 } // 真ん中の小さいバー
            let right = size.width - 12
            if st.fabShown && p.x >= right - 62 && p.x <= right { return true }
            if st.compact { return p.x >= 12 && p.x <= 74 }
            return p.x >= 12 && p.x <= (st.fabShown ? right - 72 : right)
        }
        vc.addChild(h)
        root.addSubview(b)
        b.addSubview(h.view)
        NSLayoutConstraint.activate([
            b.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            b.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            {
                let c = b.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor, constant: -10)
                self.bottom = c
                return c
            }(),
            b.heightAnchor.constraint(equalToConstant: 62),
            h.view.leadingAnchor.constraint(equalTo: b.leadingAnchor),
            h.view.trailingAnchor.constraint(equalTo: b.trailingAnchor),
            h.view.topAnchor.constraint(equalTo: b.topAnchor),
            h.view.bottomAnchor.constraint(equalTo: b.bottomAnchor),
        ])
        h.didMove(toParent: vc)
        host = h; box = b
    }

    /// バーを、ふだんの位置からさらに上げる（pt）
    /// バーの下のあき（iPhone のバーのところ）。手帳のボタンをバーとそろえるのに使う
    var safeBottom: CGFloat { box?.superview?.safeAreaInsets.bottom ?? 0 }
    func setLift(_ lift: CGFloat, animated: Bool = true) {
        guard let bottom, bottom.constant != -10 - lift else { return }
        bottom.constant = -10 - lift
        if animated { UIView.animate(withDuration: 0.25) { self.box?.superview?.layoutIfNeeded() } }
        else { box?.superview?.layoutIfNeeded() }
    }

    /// 少しあとにする（沈みきってから中身を変える）。nil でやめる。新しく頼むと前のはやめる
    private var pending: DispatchWorkItem?
    func later(_ seconds: Double?, _ work: (() -> Void)? = nil) {
        pending?.cancel(); pending = nil
        guard let seconds, let work else { return }
        let w = DispatchWorkItem { [weak self] in self?.pending = nil; work() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    /// while hidden, nothing on the strip takes a touch at all
    func setHidden(_ v: Bool) { state.hidden = v; box?.isUserInteractionEnabled = !v }

    // ひび手帳のバー：ページ（JS）が隠したいときと、Orbit・Jam・Gyoukai が上に出ているとき（covered）に隠す。
    // 出ているあいだは下へ沈み、閉じきったらまた下から出てくる（one を開くときと同じ動き）
    private var jsHidden = false
    private var covered = false
    func setJSHidden(_ v: Bool) { jsHidden = v; applyHidden() }
    func setCovered(_ v: Bool) { covered = v; applyHidden() }
    private func applyHidden() { let h = jsHidden || covered; if h != state.hidden { setHidden(h) } }

    /// 下へしまう／出す。animated が false なら、すぐに（その場で写真を撮るため、画面にもすぐ反映する）
    func setTucked(_ v: Bool, animated: Bool) {
        guard state.tucked != v else { return }
        if animated { state.tucked = v; return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { state.tucked = v }
        host?.view.setNeedsLayout(); host?.view.layoutIfNeeded()
    }

    /// いま見えているバーのガラスの形（画面全体の座標）と角の丸み。隠れているときは nil
    var capsule: (CGRect, CGFloat)? {
        guard let b = box, b.window != nil, !state.hidden, !state.tucked else { return nil }
        let r = b.convert(b.bounds, to: nil)
        if state.compact { return (CGRect(x: r.minX + 12, y: r.minY, width: 62, height: r.height), r.height / 2) }
        let f = state.maxWidth.map { CGRect(x: r.midX - $0 / 2, y: r.minY, width: $0, height: r.height) }
            ?? CGRect(x: r.minX + 12, y: r.minY, width: r.width - 24 - (state.fabShown ? 72 : 0), height: r.height)
        return (f, f.height / 2)
    }

    /// "light" / "dark" / "" (the iPhone's own)
    func setScheme(_ s: String) {
        host?.overrideUserInterfaceStyle = s == "dark" ? .dark : s == "light" ? .light : .unspecified
    }

    func remove() {
        host?.willMove(toParent: nil); host?.view.removeFromSuperview(); host?.removeFromParent(); host = nil
        box?.removeFromSuperview(); box = nil
    }
}

// MARK: - Liquid Glass の丸いボタン（予定の編集画面の ×・…・パレット、灯の × と ＋ など）
// ひび手帳が、ページの中のボタンの場所（画面の左上からの位置と大きさ）を毎回知らせ、その上に本物を重ねる。
// 押されたらひび手帳に伝え、ひび手帳がページのボタンを押したことにする。

struct HibiMenuItem: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
    let destructive: Bool
}

struct HibiGlassItem: Identifiable, Equatable {
    let id: String
    let frame: CGRect
    let symbol: String
    let ink: Color
    let tint: Color?
    /// "btn"（押すだけ）・"menu"（押すとメニュー）・"time"（時刻のホイール）
    var kind: String = "btn"
    /// "time": "HH:MM"
    var value: String = ""
    var menu: [HibiMenuItem] = []
    /// 文字のボタン（Mathspace の「▶ 2ⁿ DROP」など）。空でなければ、丸ではなくカプセルの形に文字（と記号）を出す
    var title: String = ""
}

/// 時刻を選ぶ iPhone 本物のホイール（アラームの時刻）
struct HibiTimeWheel: View {
    let item: HibiGlassItem
    var onChange: (String, String) -> Void
    @State private var d = Date()
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f }()
    private func parse(_ s: String) -> Date {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 7, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    var body: some View {
        DatePicker("", selection: Binding(get: { d }, set: { v in d = v; onChange(item.id, Self.fmt.string(from: v)) }), displayedComponents: .hourAndMinute)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "en_GB")) // 24 時間
            .frame(width: item.frame.width, height: item.frame.height)
            .clipped()
            .onAppear { d = parse(item.value) }
            .onChange(of: item.value) { v in if Self.fmt.string(from: d) != v { d = parse(v) } }
    }
}

final class HibiGlassState: ObservableObject {
    @Published var items: [HibiGlassItem] = []
}

struct HibiGlassLayer: View {
    @ObservedObject var s: HibiGlassState
    var onTap: (String) -> Void
    var onMenu: (String, String) -> Void = { _, _ in }
    var onTime: (String, String) -> Void = { _, _ in }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(s.items) { it in
                Group {
                    if it.kind == "time" { HibiTimeWheel(item: it, onChange: onTime) } else { button(it) }
                }
                .frame(width: it.frame.width, height: it.frame.height)
                .position(x: it.frame.midX, y: it.frame.midY)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private func label(_ it: HibiGlassItem) -> some View {
        if it.title.isEmpty {
            Image(systemName: it.symbol)
                .font(.system(size: max(13, min(it.frame.width, it.frame.height) * 0.42), weight: .semibold))
                .foregroundStyle(it.ink)
                .frame(width: it.frame.width, height: it.frame.height)
                .contentShape(Circle())
        } else {
            HStack(spacing: 5) {
                if !it.symbol.isEmpty { Image(systemName: it.symbol).font(.system(size: 12, weight: .semibold)) }
                Text(it.title).font(.system(size: min(15, it.frame.height * 0.4), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(it.ink)
            .padding(.horizontal, 8)
            .frame(width: it.frame.width, height: it.frame.height)
            .contentShape(Capsule())
        }
    }

    /// a round glass button that opens a real menu from itself (like "…" in iPhone's own apps)
    @ViewBuilder private func menuButton(_ it: HibiGlassItem) -> some View {
        let m = Menu {
            ForEach(it.menu) { x in
                Button(role: x.destructive ? .destructive : nil) { onMenu(it.id, x.id) } label: {
                    if x.symbol.isEmpty { Text(x.title) } else { Label(x.title, systemImage: x.symbol) }
                }
            }
        } label: { label(it) }
        .buttonStyle(.plain)
        if #available(iOS 26.0, *) {
            m.glassEffect(.regular.interactive(), in: .circle)
        } else {
            m.background(.ultraThinMaterial, in: Circle())
        }
    }

    @ViewBuilder private func button(_ it: HibiGlassItem) -> some View {
        let lb = label(it)
        if it.kind == "menu" {
            menuButton(it)
        } else if !it.title.isEmpty {
            // 文字のボタン：カプセルのガラス
            if #available(iOS 26.0, *) {
                if let t = it.tint {
                    Button { onTap(it.id) } label: { lb }.buttonStyle(.plain).glassEffect(.regular.tint(t).interactive(), in: .capsule)
                } else {
                    Button { onTap(it.id) } label: { lb }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                }
            } else {
                Button { onTap(it.id) } label: { lb.background(it.tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: Capsule()) }.buttonStyle(.plain)
            }
        } else if #available(iOS 26.0, *) {
            if let t = it.tint {
                Button { onTap(it.id) } label: { lb }.buttonStyle(.plain).glassEffect(.regular.tint(t).interactive(), in: .circle)
            } else {
                Button { onTap(it.id) } label: { lb }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
            }
        } else {
            Button { onTap(it.id) } label: { lb.background(it.tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: Circle()) }.buttonStyle(.plain)
        }
    }
}

final class HibiGlass {
    static let shared = HibiGlass()
    let state = HibiGlassState()
    private var host: UIHostingController<HibiGlassLayer>?
    private var box: HibiPassView?
    var onTap: ((String) -> Void)?
    var onMenu: ((String, String) -> Void)?
    var onTime: ((String, String) -> Void)?

    func install(on vc: UIViewController) {
        guard host == nil, let root = vc.view else { return }
        let h = UIHostingController(rootView: HibiGlassLayer(s: state, onTap: { [weak self] id in self?.onTap?(id) },
                                                             onMenu: { [weak self] id, p in self?.onMenu?(id, p) },
                                                             onTime: { [weak self] id, v in self?.onTime?(id, v) }))
        h.view.backgroundColor = .clear
        h.view.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.4, *) { h.safeAreaRegions = [] }
        let b = HibiPassView()
        b.backgroundColor = .clear
        b.translatesAutoresizingMaskIntoConstraints = false
        let st = state
        b.hit = { p, _ in st.items.contains { $0.frame.insetBy(dx: -4, dy: -4).contains(p) } }
        vc.addChild(h)
        // under the tab bar (if it is there), over the page
        if let bar = root.subviews.first(where: { $0 is HibiPassView }) { root.insertSubview(b, belowSubview: bar) } else { root.addSubview(b) }
        b.addSubview(h.view)
        NSLayoutConstraint.activate([
            b.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            b.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            b.topAnchor.constraint(equalTo: root.topAnchor),
            b.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            h.view.leadingAnchor.constraint(equalTo: b.leadingAnchor),
            h.view.trailingAnchor.constraint(equalTo: b.trailingAnchor),
            h.view.topAnchor.constraint(equalTo: b.topAnchor),
            h.view.bottomAnchor.constraint(equalTo: b.bottomAnchor),
        ])
        h.didMove(toParent: vc)
        host = h; box = b
    }

    func setScheme(_ s: String) {
        host?.overrideUserInterfaceStyle = s == "dark" ? .dark : s == "light" ? .light : .unspecified
    }
}

extension Color {
    /// "#RRGGBB" or "rgb(r, g, b)"
    static func hibi(_ s: String?) -> Color? {
        guard var t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if t.hasPrefix("#"), t.count == 7, let v = Int(t.dropFirst(), radix: 16) {
            return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
        }
        if t.hasPrefix("rgb") {
            t = t.replacingOccurrences(of: "rgba(", with: "").replacingOccurrences(of: "rgb(", with: "").replacingOccurrences(of: ")", with: "")
            let p = t.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if p.count >= 3 { return Color(red: p[0] / 255, green: p[1] / 255, blue: p[2] / 255) }
        }
        return nil
    }
}
