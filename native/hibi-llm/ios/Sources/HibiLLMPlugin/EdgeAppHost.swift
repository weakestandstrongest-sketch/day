import UIKit
import SwiftUI

/// ひび手帳の上に、別のアプリを画面いっぱいに重ねる（Orbit：日記の左端から／ミュージック：ふりかえりの左端から／Jam：one の左端から／Gyoukai：日記の右端から）。
/// 右から出るアプリ（Gyoukai）は、左右がすべて逆（右端から左へで開き、左端から右へで戻る）。
/// Orbit のコードは Orbit/（リポジトリ browser2 から scripts/sync-orbit.sh で写したもの）、Jam・Gyoukai はウェブアプリ（EdgeWebController）。
///
/// - 左端から右へスワイプすると、指についてアプリが左から出てくる（画面いっぱい。ひび手帳の下のバーも隠れる）
/// - Orbit のどの画面でも、右端から左へスワイプすると、Orbit が左へ戻ってひび手帳に戻る
/// - 閉じても Orbit は裏で生きているので、次に開くと同じところから。アプリを閉じたあとも、Orbit が前の
///   タブを覚えている。しばらく見ていないタブは Orbit の「自動でしまう」でしまわれ、ホームから始まる
@MainActor
final class EdgeAppHost: NSObject, UIGestureRecognizerDelegate {
    /// 中に入れる画面を作る（初めて開くときに1回だけ）
    private let build: @MainActor () -> UIViewController
    /// 開くたびに呼ぶ（Orbit：しばらく見ていないタブをしまう）
    var onShow: (@MainActor () -> Void)?
    /// 出きったときに呼ぶ（Orbit：開いたときのアニメーションを始める）
    var onOpened: (@MainActor () -> Void)?
    /// アプリの下のバー：いま見えているガラスの形（画面全体の座標）と角の丸み／下へしまう・出す（しまう, アニメーション）。
    /// 出入りのとき、ひび手帳のバーと入れかわる（開く：ひび手帳のバーが沈み、出きったらアプリのバーが下から出る。閉じる：その逆）
    var barRect: (@MainActor () -> (CGRect, CGFloat)?)?
    var tuckBar: (@MainActor (Bool, Bool) -> Void)?
    /// どれかのアプリが上に出はじめた（true）／すべて閉じきった（false）：ひび手帳のバーを沈める・戻す
    static var coverChanged: (@MainActor (Bool) -> Void)?

    /// ほかの重ねるアプリの上に開くとき：下になるアプリと、いま開いてよいか（動画：ミュージックの左端から）
    var under: EdgeAppHost?
    var canOpen: (@MainActor () -> Bool)?

    /// どちらの端から出てくるか
    let fromRight: Bool
    /// 出てくる側の符号（左から：-1、右から：+1）。閉じている位置は この符号 × 画面の幅
    private var sign: CGFloat { fromRight ? 1 : -1 }

    init(fromRight: Bool = false, build: @escaping @MainActor () -> UIViewController) {
        self.fromRight = fromRight
        self.build = build
        super.init()
        EdgeAppHost.all.append(self)
    }

    /// すべての重ねるアプリ（どれかが出ているあいだ・動いているあいだは、ほかのアプリの端のスワイプを受けない）
    private static var all: [EdgeAppHost] = []
    /// 指で動かしている・指を離して動いているとちゅう
    private var moving = false
    private static var anyBusy: Bool { all.contains { $0.isOpen || $0.moving } }
    private static let shadowOpacity: Float = 0.28

    private var host: UIViewController?
    /// 動かしているあいだだけ使う「写真」（スナップショット）。
    /// iOS 26 の Liquid Glass の部品は、画面全体を動かしても別に描かれて置いていかれる（端に残る・がくっと戻る）ので、
    /// 指で動かすあいだは写真を動かし、止まったら本物に戻す
    private var snap: UIView?
    /// 閉じたときの写真（次に開くとき、出てくるあいだに使う）
    private var lastSnap: UIView?
    /// いま動かしているもの（写真があれば写真、なければ本物）
    private var mover: UIView? { snap ?? host?.view }

    private func styleShadow(_ v: UIView) {
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowRadius = 18
        v.layer.shadowOpacity = EdgeAppHost.shadowOpacity
    }

    /// 本物を写真に置きかえる（閉じはじめ）。
    /// アプリの下のバーは、バーの形だけの写真にして下へ沈め、残りはバーをしまった画面の写真にする
    /// （閉じた写真は次に開くときにも使うので、バーのない写真にしておくと、開いてからバーが下から出てくる）
    private func beginSnapshot() {
        guard snap == nil, let v = host?.view, let root = vc?.view, !v.isHidden else { return }
        var piece: UIView?
        if let tuck = tuckBar, let (r, radius) = barRect?(), r.width > 0, r.height > 0 {
            let local = v.convert(r, from: nil)
            if let p = v.resizableSnapshotView(from: local, afterScreenUpdates: false, withCapInsets: .zero) {
                p.frame = local
                p.layer.cornerRadius = radius
                p.layer.cornerCurve = .continuous
                p.clipsToBounds = true
                piece = p
            }
            tuck(true, false)
        }
        guard let sv = v.snapshotView(afterScreenUpdates: piece != nil) else { return }
        sv.frame = root.bounds
        sv.transform = v.transform
        styleShadow(sv)
        root.addSubview(sv)
        if let p = piece {
            sv.addSubview(p)
            UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.curveEaseIn]) {
                p.transform = CGAffineTransform(translationX: 0, y: 140)
                p.alpha = 0
            } completion: { _ in p.removeFromSuperview() }
        }
        v.alpha = 0 // 隠す（isHidden にすると、指で動かしている途中のスワイプが止まる）
        snap = sv
    }
    private var openPan: UIScreenEdgePanGestureRecognizer?
    private var closePan: UIScreenEdgePanGestureRecognizer?
    private weak var vc: UIViewController?
    var controller: UIViewController? { vc }
    private(set) var isOpen = false
    /// 開いた・閉じた（ひび手帳の JS へ知らせる）
    var onChange: ((Bool) -> Void)?

    /// 左端からのスワイプで開けるようにする（「日記」を見ているときだけ on）。
    func arm(_ on: Bool, vc: UIViewController, webView: UIView?) {
        self.vc = vc
        if openPan == nil, let web = webView {
            let g = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(openPanned(_:)))
            g.edges = fromRight ? .right : .left
            g.delegate = self
            web.addGestureRecognizer(g)
            openPan = g
        }
        openPan?.isEnabled = on && !isOpen
    }

    /// 中の画面（この上に重ねるアプリの、端のスワイプを付けるところ）
    var surface: UIView? { host?.view }

    func open(vc: UIViewController) {
        self.vc = vc
        guard let v = ensure(), let root = vc.view else { return }
        prepareToShow(v, in: root)
        settle(open: true, velocity: 0)
    }

    func close() {
        guard isOpen else { return }
        beginSnapshot()
        settle(open: false, velocity: 0)
    }

    /// 中の画面を捨てる（次に開くときに作り直す。Orbit をバックアップから戻したとき）。出ている・動いているときはしない → false
    func reset() -> Bool {
        if isOpen || moving { return false }
        guard let h = host else { return true }
        h.willMove(toParent: nil)
        h.view.removeFromSuperview()
        h.removeFromParent()
        host = nil
        closePan = nil
        lastSnap = nil
        snap = nil
        return true
    }

    // MARK: Building the Orbit screen (once; it stays alive while hidden)

    private func ensure() -> UIView? {
        if let h = host { return h.view }
        guard let vc, let root = vc.view else { return nil }
        let h = build()
        h.view.frame = root.bounds
        h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        h.view.isHidden = true
        h.view.layer.shadowColor = UIColor.black.cgColor
        h.view.layer.shadowOpacity = 0
        h.view.layer.shadowRadius = 18
        vc.addChild(h)
        root.addSubview(h.view)
        h.didMove(toParent: vc)
        let g = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(closePanned(_:)))
        g.edges = fromRight ? .left : .right
        g.delegate = self
        h.view.addGestureRecognizer(g)
        closePan = g
        host = h
        return h.view
    }

    private func prepareToShow(_ v: UIView, in root: UIView) {
        root.bringSubviewToFront(v) // ひび手帳の下のバー・ガラスのボタンより上に
        v.frame = root.bounds
        v.layer.shadowOpacity = EdgeAppHost.shadowOpacity
        if v.isHidden {
            onShow?()
            tuckBar?(true, false) // アプリのバーは、出きってから下から出す
            EdgeAppHost.coverChanged?(true) // ひび手帳のバーを沈める
            if let ls = lastSnap {
                // 前に閉じたときの写真を出し、出きったら本物に入れかえる
                ls.frame = root.bounds
                ls.transform = CGAffineTransform(translationX: sign * root.bounds.width, y: 0)
                styleShadow(ls)
                root.addSubview(ls)
                snap = ls
                lastSnap = nil
                v.transform = .identity
            } else {
                v.transform = CGAffineTransform(translationX: sign * root.bounds.width, y: 0)
                v.isHidden = false
            }
        }
        root.endEditing(true)
    }

    // MARK: Gestures

    @objc private func openPanned(_ g: UIScreenEdgePanGestureRecognizer) {
        guard let root = vc?.view else { return }
        let w = max(1, root.bounds.width)
        let x = g.translation(in: root).x
        switch g.state {
        case .began:
            guard let v = ensure() else { return }
            moving = true
            prepareToShow(v, in: root)
        case .changed:
            // 指が進んだぶんだけ、閉じた位置から出てくる（左からなら右へ、右からなら左へ）
            let moved = max(0, -sign * x)
            mover?.transform = CGAffineTransform(translationX: sign * max(0, w - moved), y: 0)
        case .ended, .cancelled, .failed:
            let vx = -sign * g.velocity(in: root).x // 開く向きをプラスに
            let moved = -sign * x
            // 取り消し（.cancelled）でも、指の位置と勢いで決める（「開く前に戻す」と、がくっと戻って見える）
            settle(open: vx > 600 || (moved > w * 0.35 && vx > -300), velocity: g.velocity(in: root).x)
        default: break
        }
    }

    @objc private func closePanned(_ g: UIScreenEdgePanGestureRecognizer) {
        guard let root = vc?.view, isOpen else { return }
        let w = max(1, root.bounds.width)
        let x = g.translation(in: root).x
        switch g.state {
        case .began:
            moving = true
            root.endEditing(true)
            beginSnapshot()
        case .changed:
            // 閉じる向き（左から出たものは左へ、右から出たものは右へ）にだけ動く
            let moved = max(0, min(w, sign * x))
            mover?.transform = CGAffineTransform(translationX: sign * moved, y: 0)
            // 影は、ほとんど閉じたところで消えていく（端に黒い帯が残って見えないように）
            mover?.layer.shadowOpacity = EdgeAppHost.shadowOpacity * Float(min(1, (w - moved) / 60))
        case .ended, .cancelled, .failed:
            let vx = sign * g.velocity(in: root).x // 閉じる向きをプラスに
            let moved = sign * x
            // iPhone が途中でスワイプを取り消すこと（.cancelled）がある。そのときも指の位置と勢いで決める
            // （前は「開いたままに戻す」にしていたので、閉じかけで少し残ってから、がくっと開き直していた）
            let close = vx > 600 || (moved > w * 0.3 && vx > -300)
            settle(open: !close, velocity: g.velocity(in: root).x)
        default: break
        }
    }

    /// 指を離したあと：開ききる／閉じきる。速さを引きついで、iPhone のシートのように止まる。
    private func settle(open: Bool, velocity: CGFloat) {
        guard let real = host?.view, let v = mover, let root = vc?.view else { return }
        let w = max(1, root.bounds.width)
        let target: CGFloat = open ? 0 : sign * w
        let distance = abs(target - v.transform.tx)
        // 指の速さを引きつぐが、残りが短いときに一瞬で消えないよう上限をつける。はね返らない（iPhone のシートと同じ）
        let spring = distance > 1 ? min(2.5, abs(velocity) / distance) : 0
        moving = true
        if !open {
            let fade = CABasicAnimation(keyPath: "shadowOpacity")
            fade.fromValue = v.layer.shadowOpacity
            fade.toValue = 0
            fade.duration = 0.3
            v.layer.add(fade, forKey: "fade")
            v.layer.shadowOpacity = 0
        } else {
            v.layer.shadowOpacity = EdgeAppHost.shadowOpacity
        }
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: spring,
                       options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            v.transform = CGAffineTransform(translationX: target, y: 0)
        } completion: { [weak self] _ in
            guard let self else { return }
            self.moving = false
            // 写真を片づけて、本物を元に戻す
            if let sv = self.snap {
                sv.removeFromSuperview()
                self.snap = nil
                if !open { sv.transform = .identity; self.lastSnap = sv }
            }
            real.alpha = 1
            real.transform = .identity
            if open { real.isHidden = false; root.bringSubviewToFront(real); real.layer.shadowOpacity = 0 }
            else { real.isHidden = true }
            let changed = self.isOpen != open
            self.isOpen = open
            self.openPan?.isEnabled = !open
            if open { UIAccessibility.post(notification: .screenChanged, argument: real) }
            if changed { self.onChange?(open) }
            if open { self.tuckBar?(false, true) } // アプリのバーが下から出てくる（閉じかけて戻したときも）
            else { EdgeAppHost.coverChanged?(EdgeAppHost.anyBusy) } // すべて閉じきったら、ひび手帳のバーが下から出てくる
            if changed && open { self.onOpened?() }
        }
    }

    /// 別のアプリが出ている・動いているあいだは、ひび手帳の端のスワイプで開かない
    /// （ひび手帳の WebView の上に重ねているので、重ねたアプリの上のスワイプも、ひび手帳の WebView に届いてしまう）
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g === openPan {
            guard canOpen?() ?? true else { return false }
            guard let under else { return !EdgeAppHost.anyBusy }
            return under.isOpen && !under.moving && !EdgeAppHost.all.contains { $0 !== under && ($0.isOpen || $0.moving) }
        }
        return true
    }

    // 画面の端からのスワイプは、ページのスクロールより先にとる
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g === openPan || g === closePan
    }
}

/// 画面いっぱいに重ねるアプリ（Orbit・Jam）
@MainActor
enum EdgeApps {
    private static weak var yoi: AppModel?
    /// yoi を出して、リンクを開く（凪の「yoiで開く」など）。空のタブならそこで、そうでなければ新しいタブで
    static func openInYoi(_ url: URL, vc: UIViewController) {
        orbit.open(vc: vc) // 初めてなら、ここで yoi が作られる
        guard let m = yoi else { return }
        m.showDeck = false; m.showSidebar = false; m.showCommandBar = false; m.showPageMenu = false; m.showAssistant = false; m.showSettings = false
        m.showSkills = false; m.showModels = false; m.showArchive = false; m.showDownloads = false; m.reader = nil
        m.openFromShelf(url)
    }

    /// Orbit（ブラウザ）
    static let orbit: EdgeAppHost = {
        var model: AppModel?
        weak var hosting: UIViewController?
        let host = EdgeAppHost {
            OrbitEmbed.embedded = true // 設定の保存先を分ける（AppModel を作る前に）
            let m = AppModel()
            model = m
            yoi = m
            let h = UIHostingController(rootView: OrbitRoot(model: m))
            hosting = h
            h.view.backgroundColor = .black
            return h
        }
        host.onShow = { model?.becameActive() } // しばらく見ていないタブをしまう（日にちが経っていればホームから）
        host.barRect = { () -> (CGRect, CGFloat)? in
            guard let m = model, !m.barTucked, !m.introCover, !m.barFrame.isEmpty else { return nil }
            return (m.barFrame, m.barCorner)
        }
        host.tuckBar = { tucked, animated in
            guard let m = model else { return }
            if animated { m.barTucked = tucked; return }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { m.barTucked = tucked }
            if let v = hosting?.view { v.setNeedsLayout(); v.layoutIfNeeded() }
        }
        host.onOpened = { model?.startIntro() } // 初めて出きったときだけ、開いたときのアニメーション（2回目からは何もしない）
        return host
    }()

    /// ミュージック（Music/）：ふりかえりの左端から。閉じても鳴り続ける
    static let music: EdgeAppHost = {
        let h = EdgeAppHost { MuHost.make() }
        h.onShow = { MuHost.stage(true) }
        // 開いているあいだだけ、もう一度の左端からのスワイプで動画のアプリが開く
        h.onOpened = { if let vc = h.controller, let v = h.surface { watch.arm(true, vc: vc, webView: v) } }
        return h
    }()

    /// 動画（Watch/）：ミュージックの左端から。右端から左へでミュージックに戻る
    static let watch: EdgeAppHost = {
        let h = EdgeAppHost { WaHost.make() }
        h.under = music
        h.canOpen = { !MuHost.deep }
        h.onChange = { open in
            MuHost.stage(!open && music.isOpen)
            if open { WaHost.model?.opened() } else { WaHost.model?.closed() }
        }
        return h
    }()

    /// Jam（リポジトリ communication のウェブアプリ）
    static let jam = withBar(EdgeAppHost { EdgeWebController.jam }, EdgeWebController.jam)

    /// Gyoukai（業界研究。リポジトリ gyoukai の GitHub Pages）：日記の右端から
    static let gyoukai = withBar(EdgeAppHost(fromRight: true) { EdgeWebController.gyoukai }, EdgeWebController.gyoukai)

    /// Dine（ごはん探し）：日記のフォークとナイフのボタンで、右から画面いっぱいに出る。左端から右へで戻る
    static let dine = EdgeAppHost(fromRight: true) { EdgeWebController.dine }

    /// ウェブアプリの下のバー（HibiTabBar）を、出入りのときにしまう・出す
    private static func withBar(_ host: EdgeAppHost, _ web: EdgeWebController) -> EdgeAppHost {
        host.barRect = { web.bar?.capsule }
        host.tuckBar = { tucked, animated in web.bar?.setTucked(tucked, animated: animated) }
        return host
    }
}

/// Orbit の画面（単独のアプリの OrbitApp と同じ組み方）。
struct OrbitRoot: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        BrowserView()
            .environment(model)
            .tint(Theme.accent)
            .preferredColorScheme(model.settings.appearance == .system ? nil : (model.settings.appearance == .dark ? .dark : .light))
            .onChange(of: scenePhase) {
                if scenePhase == .active { model.becameActive() }
            }
    }
}
