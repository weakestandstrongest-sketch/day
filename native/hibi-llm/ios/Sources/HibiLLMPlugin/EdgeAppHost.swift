import UIKit
import SwiftUI

/// ひび手帳の上に、別のアプリを画面いっぱいに重ねる（yoi・ミュージック・動画・Jam・Gyoukai）。
/// ふだんはホーム画面（index.html の #hmApp）のアイコンから広がって開き、同じところへしまわれる（open(from:)・close(to:)）。
/// 右から出るアプリ（Gyoukai）は、左右がすべて逆（左端から右へで戻る）。
/// Orbit のコードは Orbit/（リポジトリ browser2 から scripts/sync-orbit.sh で写したもの）、Jam・Gyoukai はウェブアプリ（EdgeWebController）。
///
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
    /// どれかのアプリが開いた・閉じた（ホーム画面の3つのボタンのため、JS へ知らせる）
    static var anyChanged: (@MainActor (String, Bool) -> Void)?

    /// JS での名前（"yoi" など）
    var name = ""
    /// いつも暗いアプリ（ミュージック・動画）
    var dark = false
    /// 3つのボタンの「戻る」：アプリの中で1つ戻れたら true
    var back: (@MainActor () -> Bool)?
    /// 中身を終わらせるとき：自分の持ちもの（ページ・地図）を手放す
    var onQuit: (@MainActor () -> Void)?
    /// 使っている最中（曲が鳴っているなど）：勝手には終わらせない
    var busy: (@MainActor () -> Bool)?
    /// しまってから、この秒数たったら自動で終わらせる（nil：しない）
    var restful: TimeInterval?
    private var hiddenAt: Date?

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
    /// 閉じている途中（もう一度開くと、そこから開き直す）
    private var closing = false
    /// 開くときに流す動き。grains：ほどけて、形になって、組み上がる（MoonOpen。yoi は月、ミュージックはレコード、Fire は線香花火）／road：道がのびる（RoadOpen。michi）
    enum Show: Equatable { case none, grains(MoonOpen.Kind), road }
    var show = Show.none
    private var canShow: Bool { switch show { case .none: false; case .grains: MoonOpen.ready; case .road: RoadOpen.ready } }
    /// いま流しているもの
    private weak var playing: (any OpenShow)?
    /// 粒・道の動きで開けるか（いま開いていない・動いていない）
    var willShow: Bool { !(isOpen && !closing) && !moving && plate == nil && playing == nil && canShow }

    /// 粒にほどく「いまの画面」の写真。下で前のアプリをしまったり、ホーム画面を敷いたりしても、見えている画面は変わらない。夜空でおおわれたら外す
    private static var still: UIView?
    private static var stillShot: MoonOpen.Shot?
    static func freeze(_ root: UIView) {
        guard still == nil, let s = root.snapshotView(afterScreenUpdates: false) else { return }
        stillShot = MoonOpen.Shot(root, foot: HibiNav.shared.tall)
        s.frame = root.bounds
        root.addSubview(s)
        still = s
        HibiNav.shared.front()
        // 開く動きが始まらなかったとき、写真が残らないように
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak s] in if let s, still === s, !all.contains(where: { $0.playing != nil }) { thaw() } }
    }
    private static func thaw() { still?.removeFromSuperview(); still = nil; stillShot = nil }

    /// 動きの番号。途中で向きが変わったら、前の動きの片づけをしない
    private var turn = 0
    /// アイコンから開く・しまうときの、アイコンの場所
    private var icon: CGRect?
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
        HibiNav.shared.front()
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
    private var closePan: UIScreenEdgePanGestureRecognizer?
    private weak var vc: UIViewController?
    var controller: UIViewController? { vc }
    private(set) var isOpen = false
    /// 開いた・閉じた（ひび手帳の JS へ知らせる）
    var onChange: ((Bool) -> Void)?


    /// from：アイコンの場所（あれば、そこから広がる。なければ、まんなかで少し大きくなりながら出る）
    /// quick：長い動きを流さない（michi の上にミュージックを出すときなど）
    func open(vc: UIViewController, from: CGRect? = nil, quick: Bool = false) {
        self.vc = vc
        if isOpen, !closing { return }
        if plate != nil || playing != nil { return } // 開いている途中
        let grand = !moving && !quick && canShow
        if host == nil, let from, !grand, let root = vc.view { return first(from, in: root) }
        if grand, show == .road, let root = vc.view, drive(from, in: root) { return }
        guard let v = ensure(), let root = vc.view else { return }
        if !moving { icon = from }
        let home = grand ? EdgeAppHost.stillShot ?? MoonOpen.Shot(root, foot: HibiNav.shared.tall) : nil // 出す前に、いまの画面を写しておく
        prepareToShow(v, in: root, grand: grand)
        closePan?.isEnabled = from == nil && HibiNav.shared.extra == 0 // アイコンから開いたもの・3つのボタンがあるときは、端のスワイプでは閉じない
        if grand, case .grains(let kind) = show, rise(kind, v, in: root, home: home) { return }
        if !moving, let m = mover {
            let b = root.bounds
            if icon == nil { icon = b.insetBy(dx: b.width * 0.04, dy: b.height * 0.04) }
            m.transform = EdgeAppHost.shrunk(to: icon ?? b, in: root)
            m.alpha = 0
            m.layer.shadowOpacity = 0
            m.layer.cornerCurve = .continuous
            m.layer.cornerRadius = from == nil ? 40 : b.width / 2
            m.clipsToBounds = true
        }
        settle(open: true, velocity: 0)
    }

    /// 初めて開くとき：画面を作るのに時間がかかる（作り終わるまで動きが止まって見えた）ので、
    /// 先に同じ色の板をアイコンから広げはじめ、そのうしろで画面を作って、広がりきったら入れかえる
    private var plate: UIView?
    /// 自分で昼・夜を決めるアプリ（ドライブ）：いま暗いか
    var ground: (@MainActor () -> Bool)?
    private func first(_ from: CGRect, in root: UIView) {
        let p = UIView(frame: root.bounds)
        p.backgroundColor = (ground?() ?? dark) ? UIColor(white: 0.03, alpha: 1) : ground != nil ? UIColor(white: 0.94, alpha: 1) : UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.05, alpha: 1) : UIColor(white: 0.96, alpha: 1) }
        p.layer.cornerCurve = .continuous
        p.layer.cornerRadius = root.bounds.width / 2
        p.clipsToBounds = true
        p.alpha = 0
        p.transform = EdgeAppHost.shrunk(to: from, in: root)
        plate = p
        moving = true
        closing = false
        turn += 1
        root.endEditing(true)
        root.addSubview(p)
        EdgeAppHost.coverChanged?(true)
        HibiNav.shared.front()
        HibiNav.shared.setCovered(true, dark: dark)
        let start = CACurrentMediaTime()
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveLinear]) { p.alpha = 1 }
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.curveEaseOut]) { p.transform = .identity; p.layer.cornerRadius = 40 }
        CATransaction.flush() // 動きを先に iPhone へわたす（このあと画面を作っているあいだも、止まらずに動く）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, let v = self.ensure() else { self?.plate = nil; self?.moving = false; p.removeFromSuperview(); return }
            self.prepareToShow(v, in: root)
            self.closePan?.isEnabled = HibiNav.shared.extra == 0
            v.transform = .identity
            v.layer.shadowOpacity = 0
            root.bringSubviewToFront(p)
            HibiNav.shared.front()
            v.layoutIfNeeded()
            let wait = max(0.03, 0.42 - (CACurrentMediaTime() - start))
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                self.arrive(v, v, open: true)
                root.insertSubview(p, aboveSubview: v)
                HibiNav.shared.front()
                self.plate = nil
                UIView.animate(withDuration: 0.2) { p.alpha = 0 } completion: { _ in p.removeFromSuperview() }
            }
        }
    }

    /// 夜空と粒の下に本物の画面を用意しておき、粒が組み上がったら見せる。動かさないので、写真は使わない（バーもはじめから出しておき、いっしょに組み上げる）
    private func rise(_ kind: MoonOpen.Kind, _ v: UIView, in root: UIView, home: MoonOpen.Shot?) -> Bool {
        let b = root.bounds, from = icon ?? CGRect(x: b.midX - 30, y: b.height * 0.86, width: 60, height: 60)
        turn += 1
        let mine = turn
        guard let sky = MoonOpen(kind, frame: b, icon: from, home: home, page: v, foot: HibiNav.shared.tall, onDark: { [weak self, weak v] in
            EdgeAppHost.thaw()
            guard let self, self.turn == mine, let v else { return }
            v.alpha = 1
        }, onEnd: { [weak self, weak v] in
            guard let self, self.turn == mine, let v else { return }
            self.arrive(v, v, open: true)
        }) else { return false }
        moving = true
        closing = false
        settleUnder(v)
        root.addSubview(sky)
        playing = sky
        HibiNav.shared.front()
        return true
    }

    /// 道がのびる動き（michi）。丸が広がるのは iPhone の描画の係がするので、そのあいだに画面を作る（止まって見えない）
    private func drive(_ from: CGRect?, in root: UIView) -> Bool {
        let b = root.bounds, at = from ?? CGRect(x: b.midX - 30, y: b.height * 0.8, width: 60, height: 60), night = ground?() ?? dark
        turn += 1
        let mine = turn
        guard let sky = RoadOpen(frame: b, icon: at, night: night, onDark: { [weak self] in
            EdgeAppHost.thaw()
            guard let self, self.turn == mine, let v = self.host?.view else { return }
            v.alpha = 1
        }, onEnd: { [weak self] in
            guard let self, self.turn == mine, let v = self.host?.view else { return }
            self.arrive(v, v, open: true)
        }) else { return false }
        moving = true
        closing = false
        icon = at
        root.endEditing(true)
        root.addSubview(sky)
        playing = sky
        EdgeAppHost.coverChanged?(true)
        HibiNav.shared.front()
        sky.draw() // はじめの絵
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self, weak sky] in
            guard let self, self.turn == mine, let sky else { return }
            guard let v = self.ensure() else { self.moving = false; sky.go(); sky.skip(); return }
            self.prepareToShow(v, in: root, grand: true)
            self.closePan?.isEnabled = from == nil && HibiNav.shared.extra == 0
            self.settleUnder(v)
            root.bringSubviewToFront(sky)
            HibiNav.shared.front()
            v.layoutIfNeeded()
            sky.go()
        }
        return true
    }

    /// 動きの下に、本物の画面を見えないように用意する
    private func settleUnder(_ v: UIView) {
        snap?.removeFromSuperview()
        snap = nil
        v.alpha = 0
        v.isHidden = false
        v.transform = .identity
        v.layer.shadowOpacity = 0
        tuckBar?(false, false)
    }

    /// to：アイコンの場所（あれば、そこへ小さくなってしまわれる。なければ、その場で少し小さくなりながら消える。左右へはすべらせない）
    func close(to: CGRect? = nil) {
        playing?.skip() // 開いている途中なら、開ききってからしまう
        guard isOpen, !closing else { return }
        icon = to ?? vc?.view.map { $0.bounds.insetBy(dx: $0.bounds.width * 0.04, dy: $0.bounds.height * 0.04) }
        beginSnapshot()
        if let m = mover { m.layer.shadowOpacity = 0; m.layer.cornerCurve = .continuous; m.layer.cornerRadius = 40; m.clipsToBounds = true }
        settle(open: false, velocity: 0)
    }

    /// すぐしまう（いちばん上のアプリのうしろに重なっているもの。どうせ見えないので、写真も動きもなし）
    func closeNow() {
        guard isOpen, !closing, !moving, let v = host?.view else { return }
        turn += 1
        tuckBar?(true, false)
        arrive(v, v, open: false)
    }

    /// 中身を終わらせて、メモリを空ける（次に開くと最初から）。しまう動きの途中なら、終わるのを待つ
    @discardableResult
    func quit() async -> Bool {
        for _ in 0..<40 where moving || closing { try? await Task.sleep(for: .milliseconds(50)) }
        guard host != nil || onQuit != nil, !isOpen, !moving else { return false }
        guard reset() else { return false }
        onQuit?()
        hiddenAt = nil
        return true
    }

    /// 長く使っていないもの（low：iPhone のメモリが足りないときは、しまってあるもの全部）を終わらせる
    static func sweep(low: Bool = false) {
        for h in all where h.host != nil && !h.isOpen && !h.moving {
            guard let rest = h.restful, let at = h.hiddenAt, low || Date().timeIntervalSince(at) >= rest - 1 else { continue }
            if h.busy?() ?? false { later(); continue } // 使っている最中：終わったころに、もう一度見る
            Task { await h.quit() }
        }
    }
    private static var waitingSweep = false
    private static func later() {
        guard !waitingSweep else { return }
        waitingSweep = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { waitingSweep = false; sweep() }
    }

    /// アイコンの大きさ・場所まで縮める
    private static func shrunk(to r: CGRect, in root: UIView) -> CGAffineTransform {
        let k = max(0.12, r.width / max(1, root.bounds.width))
        return CGAffineTransform(translationX: r.midX - root.bounds.midX, y: r.midY - root.bounds.midY).scaledBy(x: k, y: k)
    }

    /// 開く動きの途中のものを、開ききらせる（途中でホームのボタンを押した・別のアプリを開いたとき）
    static func hurry(except t: EdgeAppHost?) { for h in all where h !== t { h.playing?.skip() } }

    /// 出ているアプリ（いちばん上）
    static var count: Int { all.filter { $0.isOpen && !$0.closing }.count }
    static var top: EdgeAppHost? { all.last { $0.isOpen && !$0.closing } }

    /// 中の画面を捨てる（次に開くときに作り直す。Orbit をバックアップから戻したとき）。出ている・動いているときはしない → false
    func reset() -> Bool {
        if isOpen || moving { return false }
        guard let h = host else { return true }
        h.willMove(toParent: nil)
        h.view.removeFromSuperview()
        h.removeFromParent()
        host = nil
        closing = false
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

    private func prepareToShow(_ v: UIView, in root: UIView, grand: Bool = false) {
        host?.additionalSafeAreaInsets.bottom = HibiNav.shared.extra // 3つのボタンのぶん、中身を上へよける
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
        HibiNav.shared.front()
        if !grand { HibiNav.shared.setCovered(true, dark: dark) } // 夜空のあいだは、ボタンの下に地を敷かない（空がそこで切れて見える）。開ききったら arrive で敷く
    }

    // MARK: Gestures

    @objc private func closePanned(_ g: UIScreenEdgePanGestureRecognizer) {
        guard let root = vc?.view, isOpen else { return }
        let w = max(1, root.bounds.width)
        let x = g.translation(in: root).x
        switch g.state {
        case .began:
            icon = nil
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
        closing = !open
        turn += 1
        let mine = turn, icon = icon
        if icon != nil {
            // アイコンから：影はつけない
        } else if !open {
            let fade = CABasicAnimation(keyPath: "shadowOpacity")
            fade.fromValue = v.layer.shadowOpacity
            fade.toValue = 0
            fade.duration = 0.3
            v.layer.add(fade, forKey: "fade")
            v.layer.shadowOpacity = 0
        } else {
            v.layer.shadowOpacity = EdgeAppHost.shadowOpacity
        }
        // アイコンから：はじめ（しまうときは終わり）だけ透ける
        if icon != nil {
            UIView.animate(withDuration: open ? 0.12 : 0.16, delay: open ? 0 : 0.14, options: [.beginFromCurrentState, .curveLinear]) { v.alpha = open ? 1 : 0 }
        }
        UIView.animate(withDuration: icon == nil ? 0.42 : open ? 0.4 : 0.32, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: spring,
                       options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            if let icon {
                v.transform = open ? .identity : EdgeAppHost.shrunk(to: icon, in: root)
                v.layer.cornerRadius = open || icon.width > w / 2 ? 40 : w / 2
            } else {
                v.transform = CGAffineTransform(translationX: target, y: 0)
            }
        } completion: { [weak self] _ in
            guard let self, self.turn == mine else { return }
            self.arrive(v, real, open: open)
        }
    }

    /// 開ききった・しまいきった：写真を片づけて、本物を出す（隠す）
    private func arrive(_ v: UIView, _ real: UIView, open: Bool) {
        guard let root = vc?.view else { return }
        if open { EdgeAppHost.thaw() }
        self.moving = false
        self.closing = false
        self.icon = nil
        for x in [v, real] { x.alpha = 1; x.layer.cornerRadius = 0; x.clipsToBounds = false }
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
        if open { UIAccessibility.post(notification: .screenChanged, argument: real) }
        if changed { self.onChange?(open) }
        if open {
            HibiNav.shared.front() // 本物を手前に出し直したので、3つのボタンをもう一度その上へ
            HibiNav.shared.setCovered(true, dark: self.dark)
            self.tuckBar?(false, true) // アプリのバーが下から出てくる（閉じかけて戻したときも）
        }
        else {
            EdgeAppHost.coverChanged?(EdgeAppHost.anyBusy) // すべて閉じきったら、ひび手帳のバーが下から出てくる
            let under = EdgeAppHost.top
            HibiNav.shared.setCovered(under != nil || EdgeAppHost.anyBusy, dark: under?.dark ?? false)
        }
        hiddenAt = open ? nil : Date()
        if !open, let rest = restful { DispatchQueue.main.asyncAfter(deadline: .now() + rest) { EdgeAppHost.sweep() } }
        if changed {
            // 最後に開いたものを、いちばん後ろに（top＝いちばん上に出ているもの）
            if open { EdgeAppHost.all.removeAll { $0 === self }; EdgeAppHost.all.append(self) }
            EdgeAppHost.anyChanged?(self.name, open)
            // 重なっていたものをしまったら、下のアプリがまた「いま出ているアプリ」になる（ドライブの上のミュージック）
            if !open, let under = EdgeAppHost.top { EdgeAppHost.anyChanged?(under.name, true); under.onChange?(true) }
        }
        if changed && open { self.onOpened?() }
    }

    // 画面の端からのスワイプは、ページのスクロールより先にとる
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g === closePan
    }
}

/// 画面いっぱいに重ねるアプリ（Orbit・Jam）
@MainActor
enum EdgeApps {
    private static weak var yoi: AppModel?
    /// yoi を出して、リンクを開く（凪の「yoiで開く」など）。空のタブならそこで、そうでなければ新しいタブで
    static func openInYoi(_ url: URL, vc: UIViewController, from: CGRect? = nil) {
        orbit.open(vc: vc, from: from) // 初めてなら、ここで yoi が作られる
        guard let m = yoi else { return }
        m.showDeck = false; m.showSidebar = false; m.showCommandBar = false; m.showPageMenu = false; m.showAssistant = false; m.showSettings = false
        m.showSkills = false; m.showModels = false; m.showArchive = false; m.showDownloads = false; m.reader = nil
        m.openFromShelf(url)
    }

    /// yoi を、検索の入力欄を出した状態で開く（ホーム画面の検索の棒）
    static func searchInYoi(vc: UIViewController, from: CGRect?) {
        orbit.open(vc: vc, from: from)
        guard let m = yoi else { return }
        m.showDeck = false; m.showSidebar = false; m.showAssistant = false; m.reader = nil
        Task { @MainActor in
            for _ in 0..<40 where !orbit.isOpen { try? await Task.sleep(for: .seconds(0.1)) } // 開ききるまで待つ
            try? await Task.sleep(for: .seconds(0.05))
            if orbit.isOpen { m.showCommandBar = true }
        }
    }

    /// Orbit（ブラウザ）
    static let orbit: EdgeAppHost = {
        var model: AppModel?
        weak var hosting: UIViewController?
        let host = EdgeAppHost {
            OrbitEmbed.embedded = true // 設定の保存先を分ける（AppModel を作る前に）
            let m = AppModel()
            m.introCover = false // 開くときの動きは MoonOpen が流す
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
        host.name = "yoi"
        host.back = {
            guard let m = model else { return false }
            if m.showCommandBar { m.showCommandBar = false; return true }
            if m.showSidebar { withAnimation(.snappy) { m.showSidebar = false }; return true }
            if m.showAssistant { withAnimation(.snappy) { m.showAssistant = false }; return true }
            if m.reader != nil { m.reader = nil; return true }
            if m.showDeck { withAnimation(.snappy) { m.showDeck = false }; return true }
            if let t = m.tabs.current, t.canGoBack { t.goBack(); return true }
            return false
        }
        host.onQuit = { model?.tabs.shut(); model = nil; yoi = nil; hosting = nil }
        host.show = .grains(.moon)
        return host
    }()

    /// ミュージック（Music/）：ふりかえりの左端から。閉じても鳴り続ける
    static let music: EdgeAppHost = {
        let h = EdgeAppHost { MuHost.make() }
        h.onShow = { MuHost.stage(true) }
        h.name = "music"; h.dark = true; h.show = .grains(.music)
        h.back = { MuHost.back?() ?? false }
        h.onQuit = { MuHost.quit() }
        h.busy = { MuHost.playing }
        return h
    }()

    /// 動画（Watch/）
    static let watch: EdgeAppHost = {
        let h = EdgeAppHost { WaHost.make() }
        h.name = "watch"; h.dark = true; h.show = .grains(.fire)
        h.back = { WaHost.goBack() }
        h.onQuit = { WaHost.quit() }
        h.busy = { WaHost.model?.watching ?? false } // 小窓で見ているあいだは、片づけない
        h.restful = 600
        h.onChange = { open in
            MuHost.stage(!open && music.isOpen)
            if open { WaHost.model?.opened() } else { WaHost.model?.closed() }
        }
        return h
    }()

    /// ドライブ（DriveHost.swift ＋ drive/）
    static let drive: EdgeAppHost = {
        weak var me: EdgeAppHost?
        let h = EdgeAppHost {
            // 地図は作るのに時間がかかるので、ドライブを初めて開くときまで、さわらない
            DriveController.shared.openMusic = { if let vc = me?.controller { music.open(vc: vc, quick: true) } } // 運転中なので、長い動きは流さない
            return DriveController.shared
        }
        me = h
        h.ground = { DriveController.night }
        h.name = "drive"; h.show = .road
        h.back = { DriveController.shared.goBack() }
        h.onQuit = { DriveController.drop() }
        h.busy = { DriveController.guiding }
        h.restful = 300
        h.onChange = { DriveController.shared.shown($0) }
        return h
    }()

    /// 天気（Sky/）
    static let sky: EdgeAppHost = {
        weak var me: EdgeAppHost?
        let h = EdgeAppHost { SkyHost.make() }
        me = h
        h.name = "weather"; h.dark = true
        h.back = { SkyHost.model?.back() ?? false }
        h.onQuit = { SkyHost.quit() }
        h.restful = 900
        h.onChange = { open in
            guard let m = SkyHost.model else { return }
            if open {
                m.alone = HibiNav.shared.extra == 0 // 3つのボタンが出ていないところ（カレンダー）から開いた
                m.close = { me?.close(to: SkyHost.from) }
            }
            m.show(open)
        }
        return h
    }()

    /// Jam（リポジトリ communication のウェブアプリ）
    static let jam = named("jam", withBar(EdgeAppHost { EdgeWebController.jam }, EdgeWebController.jam), EdgeWebController.jam)

    /// Gyoukai（業界研究。リポジトリ gyoukai の GitHub Pages）：日記の右端から
    static let gyoukai = named("gyoukai", withBar(EdgeAppHost(fromRight: true) { EdgeWebController.gyoukai }, EdgeWebController.gyoukai), EdgeWebController.gyoukai)

    private static func named(_ name: String, _ h: EdgeAppHost, _ web: EdgeWebController) -> EdgeAppHost {
        h.name = name
        h.back = { web.goBack() }
        h.onQuit = { web.unload() }
        h.restful = 600
        return h
    }

    static func host(_ name: String) -> EdgeAppHost? {
        switch name {
        case "yoi": orbit
        case "music": music
        case "watch": watch
        case "jam": jam
        case "gyoukai": gyoukai
        case "drive": drive
        case "weather": sky
        default: nil
        }
    }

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
            .toggleStyle(SwitchToggleStyle(tint: Theme.on))
            .preferredColorScheme(model.settings.appearance == .system ? nil : (model.settings.appearance == .dark ? .dark : .light))
            .onChange(of: scenePhase) {
                if scenePhase == .active { model.becameActive() }
            }
    }
}
