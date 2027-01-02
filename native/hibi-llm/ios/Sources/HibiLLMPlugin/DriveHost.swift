import AVFoundation
import CoreLocation
import MapKit
import SwiftUI
import UIKit
import UserNotifications
import WebKit

/// ドライブ（ホーム画面の「ドライブ」）。
/// 画面は drive/index.html（車と道の3D・文字・ボタン）。その下に、Apple の地図を同じ場所に重ねる。
/// 経路・検索・到着時刻は MapKit、位置は CoreLocation。画面とは JSON でやりとりする（window.__drive ← → messageHandlers.drive）。
/// 位置は、経路と検索のために Apple へ、電車・バスを調べるときだけ自分の乗換案内へ送る。道の形のために国土地理院へ、そのあたりの場所を問い合わせる。
@MainActor
final class DriveController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, MKMapViewDelegate, CLLocationManagerDelegate, UIGestureRecognizerDelegate {
    private static var one: DriveController?
    static var shared: DriveController {
        if let one { return one }
        let d = DriveController()
        one = d
        return d
    }
    /// 案内の途中か
    static var guiding: Bool { one?.active != nil }
    /// 終わらせる：ページと地図を手放す（次に開くと作り直す。停めた場所などは保存してある）
    static func drop() {
        guard let d = one else { return }
        one = nil
        d.shown(false)
        d.riding?.cancel(); d.searching?.cancel(); d.directing?.cancel()
        if d.isViewLoaded {
            d.web.stopLoading()
            d.web.configuration.userContentController.removeAllScriptMessageHandlers()
            d.web.navigationDelegate = nil
            d.web.removeFromSuperview()
            d.map.delegate = nil
            d.map.removeOverlays(d.map.overlays)
            d.map.removeFromSuperview()
        }
        d.manager.delegate = nil
    }
    /// ミュージックを終わらせたとき：地図の上の板も作り直せるようにする
    static func dropTune() {
        guard let d = one, let box = d.tuneBox else { return }
        if d.tune.open { d.closeTune() }
        for c in d.children where c.view.isDescendant(of: box) { c.willMove(toParent: nil); c.view.removeFromSuperview(); c.removeFromParent() }
        box.removeFromSuperview()
        (d.view as? DriveRoot)?.tune = nil
        d.tuneBox = nil
    }
    /// 上にミュージックが重なっている：見えないので、地図を動かさない
    private var covered = false

    private let voice = DriveVoice()
    private let map = MKMapView()
    private var web: WKWebView!
    private let manager = CLLocationManager()
    private let files = DriveFiles()
    private let puck = DrivePuck()
    private var puckView: MKAnnotationView?
    private var pin: MKPointAnnotation?
    private let glass = DriveGlass()
    private let bar = DriveBarState()
    /// 地図の上に出す、ミュージックの板（初めて出すときに作る）
    private let tune = DriveMusicState()
    private var tuneBox: HibiPassView?
    private var basePad = UIEdgeInsets.zero
    /// いまの道のりの線を、どの細かさで描いたか
    private var grain = 0
    /// 地図だけの画面（真上から・北が上）／進む向きを上に
    private var flat = true
    private var headUp = false
    /// 見せている1つの場所（指で動かしたらやめる）
    private var focus: CLLocationCoordinate2D?
    private var focusFar: CLLocationDistance = 1800
    private var pins: [DrivePin] = []
    private var car: DrivePin?
    /// ピン留めした場所（いつも地図に出す）
    private var saves: [DrivePin] = []
    private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
    private let tick = UIImpactFeedbackGenerator(style: .medium)
    private var speed: Double = 0
    private var routes: [MKRoute] = []
    private var lines: [MKPolyline] = []
    private var picked = 0
    private var active: MKRoute?
    private var course: CLLocationDirection = 0
    private var following = true
    private var mapOn = false
    /// 追いかけているあいだに、指でつまんで変えた大きさ（1：もと。大きいほど引いて見る）
    private(set) var zoom = 1.0 { didSet { let on = abs(zoom - 1) > 0.04; if on != zoomed { zoomed = on; send("zoomed", ["on": on]) } } }
    private var zoomed = false
    private var zoomFrom = 1.0
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
    private lazy var twice = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    private lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid(_:)))
    private var pinching: Bool { pinch.state == .began || pinch.state == .changed }
    /// 自分を追いかけて、地図を自動で動かしているか
    private var tracking: Bool { following && focus == nil && routes.isEmpty && !aiming && puck.placed }
    private var big = false
    private var on = false
    private var ready = false
    private var searching: MKLocalSearch?
    private var directing: MKDirections?
    private var ask = 0
    private var ticker: Timer?
    private var lastMusic = ""
    /// 予定（ひび手帳から）
    var events: [[String: Any]] = [] { didSet { if ready { sendInit() } } }
    /// 乗換案内（自分ののりかえ）の場所。設定に入れたもの。電車・バスを調べるときだけ使う
    var norikae: URL?
    /// ひび手帳にたのむこと：乗換案内を開く・経路を予定に入れる
    var toHibi: (([String: Any]) -> Void)?
    /// 歩いているとき：地図を近くし、自分の印を体の向き（コンパス）に合わせる
    private var foot = false
    private var heading: CLLocationDirection?
    private var riding: Task<Void, Never>?
    /// 前のカメラ（車・人・自転車を見つける）
    let sight = DriveSight()
    private var side: UIInterfaceOrientation = .portrait
    /// ミュージックを、この上に開く
    var openMusic: (() -> Void)?

    private let store = UserDefaults.standard
    private static let storeKey = "hibi.drive"

    // MARK: - 画面

    override func loadView() {
        let root = DriveRoot()
        root.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.027, green: 0.031, blue: 0.039, alpha: 1) : UIColor(red: 0.933, green: 0.941, blue: 0.949, alpha: 1) }
        view = root

        map.delegate = self
        map.clipsToBounds = true
        map.layer.cornerRadius = 22
        map.layer.cornerCurve = .continuous
        map.showsCompass = false
        map.insetsLayoutMarginsFromSafeArea = false
        map.showsUserLocation = false // 自分の印は puck
        map.selectableMapFeatures = [.pointsOfInterest]
        dress()
        map.addAnnotation(puck)
        pinch.delegate = self
        twice.numberOfTapsRequired = 2
        twice.delegate = self
        slide.maximumNumberOfTouches = 1
        slide.delegate = self
        slide.cancelsTouchesInView = false
        longPress.minimumPressDuration = 0.45
        longPress.delegate = self
        map.addGestureRecognizer(slide)
        map.addGestureRecognizer(longPress)
        map.addGestureRecognizer(pinch)
        map.addGestureRecognizer(twice)
        root.addSubview(map)
        glass.isUserInteractionEnabled = false
        glass.frame = root.bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(glass)

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(files, forURLScheme: DriveFiles.scheme)
        config.userContentController.add(MuWeakHandler(self), name: "drive")
        web = WKWebView(frame: root.bounds, configuration: config)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        root.addSubview(web)
        root.map = map
        root.bar = installBar(root)
        load()
        // 画面（文字）の用意ができる前から、地図を出しておく
        mapOn = true
        map.isHidden = false
        map.layer.cornerRadius = 0
        if let c = manager.location?.coordinate { map.camera = MKMapCamera(lookingAtCenter: c, fromDistance: 2200, pitch: 0, heading: 0) }

        sight.send = { [weak self] k, o in self?.send(k, o) }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        paint()
    }

    /// 夜の色か（画面を作る前にわかるように、保存したものを読む）
    static var night: Bool {
        guard let d = UserDefaults.standard.data(forKey: storeKey), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return true }
        return !((o["light"] as? Bool) ?? false)
    }

    /// 下のバー：ほかのアプリと同じ iPhone の部品（iOS 26 では Liquid Glass）
    private func installBar(_ root: UIView) -> UIView {
        bar.pick = { [weak self] k in guard let self else { return }; if self.bar.selected != k { self.bar.selected = k }; self.send("view", ["k": k]) }
        bar.music = { [weak self] k in self?.press(k) }
        let h = UIHostingController(rootView: DriveBar(s: bar)), box = HibiPassView()
        h.safeAreaRegions = .container // キーボードをよけない（検索のあと、バーだけ 31pt 上に残って、右下のボタンと重なっていた）
        h.view.backgroundColor = .clear
        h.view.translatesAutoresizingMaskIntoConstraints = false
        box.backgroundColor = .clear
        box.translatesAutoresizingMaskIntoConstraints = false
        let s = bar
        box.hit = { p, size in !s.hidden && !s.sunk && p.y >= 0 && p.y <= size.height && p.x >= 0 && p.x <= min(size.width, DriveBar.most) }
        addChild(h)
        root.addSubview(box)
        box.addSubview(h.view)
        let side = box.leadingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.leadingAnchor), end = box.trailingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.trailingAnchor)
        side.priority = .defaultHigh; end.priority = .defaultHigh // 端から 12pt（横向きは、画面の切り欠きをよける）
        NSLayoutConstraint.activate([
            side, end,
            box.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12),
            box.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -12),
            box.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            box.heightAnchor.constraint(equalToConstant: 62),
            h.view.leadingAnchor.constraint(equalTo: box.leadingAnchor), h.view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            h.view.topAnchor.constraint(equalTo: box.topAnchor), h.view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        h.didMove(toParent: self)
        return box
    }

    /// 地図の見た目：見て探すときは、お店なども全部。案内のときは、落ちついた色で、運転に使うものだけ
    private func dress() {
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: flat ? .default : .muted)
        look.showsTraffic = !flat
        look.pointOfInterestFilter = flat ? .includingAll : MKPointOfInterestFilter(including: [.parking, .gasStation, .evCharger, .publicTransport, .hospital, .university, .school, .store, .park])
        map.preferredConfiguration = look
    }

    private func press(_ k: String) {
        if k == "open" { return openTune() }
        if k == "full" { closeTune(); openMusic?(); covered = true; sight.set(on: false, preview: false, side: side); send("shown", ["on": false]); HibiNav.shared.coverStyle = .unspecified } else { MuHost.press(k); tellMusic(force: false) }
    }

    private func openTune() {
        let player = MuHost.ready()
        if tuneBox == nil {
            let h = UIHostingController(rootView: DriveMusic(s: tune, player: player)), box = HibiPassView()
            h.view.backgroundColor = .clear
            h.overrideUserInterfaceStyle = .dark
            box.backgroundColor = .clear
            box.frame = view.bounds
            box.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            h.view.frame = box.bounds
            h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            let s = tune
            box.hit = { [weak box] p, _ in guard let box else { return false }; return s.open && s.frame.contains(box.convert(p, to: nil)) }
            tune.moved = { [weak self] in self?.tuneMoved() }
            tune.full = { [weak self] in self?.press("full") }
            addChild(h)
            view.addSubview(box)
            box.addSubview(h.view)
            h.didMove(toParent: self)
            (view as? DriveRoot)?.tune = box
            tuneBox = box
            box.layoutIfNeeded()
        }
        tune.tab = player.current == nil ? .library : nil
        withAnimation(MuLook.spring) { tune.open = true }
        tuneMoved()
    }

    private func closeTune() {
        guard tune.open else { return }
        view.endEditing(true)
        withAnimation(MuLook.spring) { tune.open = false }
        tuneMoved()
    }

    /// 板の高さに合わせて、下のバーをしまい、地図のまんなかと、案内の文字を上へよける
    private func tuneMoved() {
        if bar.sunk != tune.open { bar.sunk = tune.open }
        let wide = view.bounds.width > view.bounds.height, room = view.safeAreaLayoutGuide.layoutFrame.height
        send("mush", ["h": !tune.open || wide ? 0 : tune.tab == nil ? DriveMusicState.low : min(max(420, room * 0.6), room - 14)])
        padMap()
    }

    private func padMap() {
        var p = basePad
        if tune.open, view.bounds.width > view.bounds.height { p.right += min(420, view.bounds.width * 0.46) + 12 }
        if map.layoutMargins != p { map.layoutMargins = p; place3D(animated: true) }
    }

    /// 案内しているあいだ・3Dを出しているあいだは、画面を消さない
    private func awake() { UIApplication.shared.isIdleTimerDisabled = on && (active != nil || !flat) }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !ready { map.frame = view.bounds }
        faced()
        if tune.open, wide != (view.bounds.width > view.bounds.height) { wide.toggle(); DispatchQueue.main.async { self.tuneMoved() } } else { wide = view.bounds.width > view.bounds.height }
    }
    private var wide = false

    /// 画面の向きが変わったら、カメラにも知らせる（横向きどうしの入れかえは、並べ直しが起きないので毎秒も見る）
    private func faced() {
        if let o = view.window?.windowScene?.interfaceOrientation, o != side { side = o; sight.turn(o) }
    }

    private func load() {
        ready = false
        if let u = URL(string: "\(DriveFiles.scheme)://app/drive/index.html") { web.load(URLRequest(url: u)) }
    }

    /// 出た・しまわれた（EdgeAppHost から）
    func shown(_ v: Bool) {
        on = v
        if covered { covered = false; if v { place3D(animated: false) } }
        paint()
        awake()
        ticker?.invalidate(); ticker = nil
        if v {
            beginLocation()
            tellMusic(force: true)
            ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.tellMusic(force: false)
                    self.faced()
                }
            }
        } else {
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
            sight.set(on: false, preview: false, side: side)
        }
        compass()
        send("shown", ["on": v])
    }

    /// 3つのボタンの「戻る」。画面の中で戻れたかは JS しか知らないので、答えを待たずに決められるよう、JS が前もって知らせてくる
    private var canBack = false
    func goBack() -> Bool {
        if tune.open { if tune.tab != nil { view.endEditing(true); withAnimation(MuLook.spring) { tune.tab = nil }; tuneMoved() } else { closeTune() }; return true }
        guard canBack else { return false }
        web.evaluateJavaScript("window.__back&&window.__back()") { _, _ in }
        return true
    }

    private func paint() {
        let light = (saved["light"] as? Bool) ?? false
        overrideUserInterfaceStyle = light ? .light : .dark
        HibiNav.shared.coverStyle = on ? (light ? .light : .dark) : .unspecified
    }

    // MARK: - やりとり

    private var saved: [String: Any] {
        guard let d = store.data(forKey: Self.storeKey), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    private func send(_ name: String, _ data: [String: Any]) {
        guard ready, let d = try? JSONSerialization.data(withJSONObject: [name, data]), let s = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.__drive&&window.__drive(\(s))") { _, _ in }
    }

    private func sendInit() { send("init", ["store": saved, "auth": authName(), "events": events]) }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "drive", message.frameInfo.isMainFrame, let m = message.body as? [String: Any], let t = m["t"] as? String else { return }
        let n: (String) -> Double = { (m[$0] as? NSNumber)?.doubleValue ?? 0 }
        let flag: (String) -> Bool = { (m[$0] as? NSNumber)?.boolValue ?? false }
        let place = CLLocationCoordinate2D(latitude: n("lat"), longitude: n("lng")), walk = (m["by"] as? String) == "walk"
        switch t {
        case "ready":
            ready = true
            sendInit()
            if on { send("shown", ["on": true]); tellMusic(force: true); if let l = manager.location, l.timestamp.timeIntervalSinceNow > -30 { tell(l) } }
        case "rect":
            mapOn = flag("on")
            // Apple のロゴと地図のまんなかを、下に出ている板のぶん上へ
            let pad = UIEdgeInsets(top: 8 + n("top"), left: 8 + n("left"), bottom: 8 + n("pad"), right: 8)
            basePad = pad
            if tune.open, view.bounds.width > view.bounds.height { padMap() } else if map.layoutMargins != pad { map.layoutMargins = pad }
            let turned = flat != flag("flat") || headUp != flag("head")
            if flat != flag("flat") { flat.toggle(); zoom = 1; dress(); awake(); compass() }
            headUp = flag("head")
            big = flag("big")
            map.isHidden = !mapOn
            if mapOn {
                let f = CGRect(x: n("x"), y: n("y"), width: max(1, n("w")), height: max(1, n("h")))
                if map.frame != f { map.frame = f }
                map.layer.cornerRadius = f.width >= view.bounds.width - 1 && f.height >= view.bounds.height - 1 ? 0 : 22
                place3D(animated: turned)
            }
            (view as? DriveRoot)?.hole = mapOn ? map.frame : .null
        case "block":
            (view as? DriveRoot)?.blocks = ((m["list"] as? [[NSNumber]]) ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0].doubleValue, y: $0[1].doubleValue, width: $0[2].doubleValue, height: $0[3].doubleValue) }
        case "canback": canBack = flag("on")
        case "glass": glass.show((m["list"] as? [[String: Any]]) ?? [])
        case "bar":
            let k = (m["sel"] as? String) ?? "run"
            if bar.selected != k { bar.selected = k }
            if bar.hidden != flag("hide") { bar.hidden = flag("hide") }
            if bar.hidden { closeTune() } // 検索などの板を出したとき
            if bar.car != flag("car") { bar.car = flag("car") }
        case "car":
            if let car { map.removeAnnotation(car); self.car = nil }
            if flag("on") { let p = DrivePin(place, "停めた場所", kind: .car, index: 0); car = p; map.addAnnotation(p) }
        case "speak": voice.say((m["text"] as? String) ?? "", now: flag("now"), voice: (m["voice"] as? String) ?? "", rate: n("rate"), vol: n("vol"))
        case "sound": if let d = Data(base64Encoded: (m["data"] as? String) ?? "") { voice.play(d, hz: Int(n("hz")), now: flag("now"), rate: n("rate"), vol: n("vol")) }
        case "hush": voice.stop()
        case "voices": send("voices", ["list": DriveVoice.list()])
        case "saved":
            map.removeAnnotations(saves)
            saves = ((m["list"] as? [[String: Any]]) ?? []).enumerated().compactMap { i, o in
                guard let a = (o["lat"] as? NSNumber)?.doubleValue, let b = (o["lng"] as? NSNumber)?.doubleValue, CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: a, longitude: b)) else { return nil }
                return DrivePin(CLLocationCoordinate2D(latitude: a, longitude: b), (o["name"] as? String) ?? "", kind: .saved, index: i)
            }
            map.addAnnotations(saves)
        case "pins": showPins((m["list"] as? [[String: Any]]) ?? [])
        case "look2": following = false; focus = place; focusFar = 900; place3D(animated: true)
        case "me": if puck.placed { focus = nil; following = false; map.setCamera(MKMapCamera(lookingAtCenter: puck.coordinate, fromDistance: 1800, pitch: 0, heading: 0), animated: true) }
        case "geo": geo(place, id: Int(n("id")))
        case "pos": move(to: place, course: n("course"), speed: n("v"))
        case "follow": following = true; focus = nil; zoom = 1; place3D(animated: true)
        case "find": find((m["q"] as? String) ?? "", id: Int(n("id")), here: flag("here"))
        case "routes": direct(to: place, name: (m["name"] as? String) ?? "", avoid: flag("avoid"), again: flag("re"), walk: walk, start: flag("go"))
        case "pick": picked = Int(n("i")); drawRoutes(); overview(animated: true)
        case "go": if routes.indices.contains(Int(n("i"))) { begin(routes[Int(n("i"))], again: false) }
        case "stop": stopRoute()
        case "eta": arrival(to: place, id: Int(n("id")), arrive: n("arrive"), walk: walk)
        case "foot": foot = flag("on"); if !foot { heading = nil }; compass(); place3D(animated: true)
        case "aim":
            if flag("held") { tick.impactOccurred() }
            aim(place, (m["name"] as? String) ?? "", near: flag("near"))
        case "transit": transit(to: place, id: Int(n("id")), date: (m["date"] as? String) ?? "", time: (m["time"] as? String) ?? "", type: (m["type"] as? String) ?? "dep")
        case "spot": spot((m["name"] as? String) ?? "", near: place, id: Int(n("id")))
        case "hibi":
            if let o = m["data"] as? [String: Any], JSONSerialization.isValidJSONObject(o) { toHibi?(o) }
        case "save":
            if let s = m["store"], JSONSerialization.isValidJSONObject(s), let d = try? JSONSerialization.data(withJSONObject: s) { store.set(d, forKey: Self.storeKey) }
        case "look": paint()
        case "see": sight.set(on: on && flag("on"), preview: flag("pre"), side: view.window?.windowScene?.interfaceOrientation ?? side)
        case "mus":
            press((m["key"] as? String) ?? "")
        case "notify": notify(id: (m["id"] as? String) ?? "", at: n("at"), title: (m["title"] as? String) ?? "", body: (m["body"] as? String) ?? "")
        case "settings": if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        default: break
        }
    }

    private func tellMusic(force: Bool) {
        let o = MuHost.now
        let k = "\(o["title"] ?? "")|\(o["artist"] ?? "")|\(o["art"] ?? "")|\(o["playing"] ?? "")"
        guard force || k != lastMusic else { return }
        lastMusic = k
        bar.title = (o["title"] as? String) ?? ""
        bar.artist = (o["artist"] as? String) ?? ""
        bar.art = (o["art"] as? String) ?? ""
        bar.playing = (o["playing"] as? Bool) ?? false
        send("mus", o)
    }

    // 決まったページのほかへは移らない
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.request.url?.scheme == DriveFiles.scheme ? .allow : .cancel
    }

    /// iPhone がページを片づけてしまったとき（メモリ不足）は、読み込み直す
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stopRoute(); sight.set(on: false, preview: false, side: side); load() }

    // MARK: - 位置

    private func authName() -> String {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return "ok"
        case .denied: return "denied"
        case .restricted: return "restricted"
        default: return "ask"
        }
    }

    private func beginLocation() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: break
        }
    }

    private func compass() {
        if on, foot || flat, CLLocationManager.headingAvailable() { manager.headingFilter = 4; manager.startUpdatingHeading() } else { manager.stopUpdatingHeading() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        guard h.headingAccuracy >= 0 else { return }
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        MainActor.assumeIsolated { heading = v; UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { if self.headUp, self.flat, self.mapOn, self.tracking, !self.pinching { self.map.camera = self.camera() }; self.turnPuck() } }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            send("auth", ["s": authName()])
            if on { beginLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 200 else { return }
        MainActor.assumeIsolated { tell(l) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func tell(_ l: CLLocation) {
        send("loc", ["lat": l.coordinate.latitude, "lng": l.coordinate.longitude, "course": l.courseAccuracy >= 0 ? l.course : -1, "speed": max(0, l.speed), "acc": l.horizontalAccuracy, "age": max(0, -l.timestamp.timeIntervalSinceNow)])
    }

    // MARK: - 地図

    /// 自分の印と地図を、次の位置が届くまでの1秒で動かす
    private func move(to c: CLLocationCoordinate2D, course: Double, speed: Double) {
        let first = !puck.placed
        puck.placed = true
        self.course = course
        self.speed = speed
        guard !first else { puck.coordinate = c; turnPuck(); place3D(animated: false); return }
        UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]) {
            self.puck.coordinate = c
            if self.mapOn, self.tracking, !self.pinching { self.map.camera = self.camera() }
            self.turnPuck()
        }
    }

    /// 自分の向き：歩いているとき・止まっているときはコンパス、走っているときは進む向き
    private var way: CLLocationDirection { foot || flat && speed < 2 ? heading ?? course : course }

    // 追いかけているあいだ、地図がもともと持っているつまむ動きは、毎秒の自動の動きに打ち消される。
    // そこで、そのあいだだけ自分でつまむ動きを受けて、車をまんなかに置いたまま大きさだけを変える。変えた大きさは、そのあとも保つ
    private var base: CLLocationDistance { flat ? (foot ? 700 : 2200) : foot ? 430 : big ? 1100 : 620 }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { g !== pinch && g !== twice && g !== slide || mapOn && tracking }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

    /// 地図がもともと持っている動きを止める・戻す
    private func hands(_ on: Bool) { map.isZoomEnabled = on; map.isScrollEnabled = on; map.isRotateEnabled = on; map.isPitchEnabled = on }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began: hands(false); zoomFrom = zoom; resize(zoomFrom / g.scale)
        case .changed: resize(zoomFrom / g.scale)
        default: hands(true)
        }
    }
    /// 1本の指でずらしたら、追いかけるのをやめる（走っているあいだは地図がいつも動いているので、地図からの知らせだけでは気づけない）
    @objc private func slid(_ g: UIPanGestureRecognizer) {
        guard g.state == .began, tracking, !pinching, g.numberOfTouches == 1 else { return }
        following = false
        map.setCamera(map.camera, animated: false) // 1秒かけて動いている途中の動きを止める
        send("free", [:])
    }
    /// 地図の長押し：その場所を開く（ピン留めできる）。道を選んでいるとき・案内しているときは何もしない
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, mapOn, routes.isEmpty, active == nil, !aiming else { return }
        let c = map.convert(g.location(in: map), toCoordinateFrom: map)
        guard CLLocationCoordinate2DIsValid(c) else { return }
        send("held", ["lat": c.latitude, "lng": c.longitude])
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        zoom = min(max(zoom / 2, 200 / base), 1)
        map.setCamera(camera(), animated: true)
    }
    /// 200m から 400km の高さまで
    private func resize(_ z: Double) {
        guard tracking, z.isFinite else { return }
        zoom = min(max(z, 200 / base), 400_000 / base)
        map.setCamera(camera(), animated: false)
        turnPuck()
    }

    private func camera() -> MKMapCamera {
        if flat { return MKMapCamera(lookingAtCenter: puck.coordinate, fromDistance: base * zoom, pitch: 0, heading: headUp ? way : 0) }
        let d = base * zoom, r = course * .pi / 180, c = puck.coordinate
        // 自分の印は、見えているところのまんなかより下。ミュージックの板で見えるところが狭いときは、かくれないようにまんなかへ寄せる
        let tall = Double(map.bounds.height), seen = tall - Double(map.layoutMargins.top + map.layoutMargins.bottom)
        // 画面で下げたい量（pt）から、地図の上の長さ（m）を、傾けたカメラの見え方で逆に求める
        // 遠くから見るほど、まっすぐ見下ろす
        let tilt = (foot ? 0.0 : big ? 30.0 : 48.0) * min(1, max(0, (9000 - d) / 6500)), a = tilt * .pi / 180, u = max(0, seen / 2 - 42) * 0.9 / (max(1, tall) * 1.866)
        let ahead = min(d * 0.17, u * d / (cos(a) + u * sin(a)))
        let k = 111_320.0
        let at = CLLocationCoordinate2D(latitude: c.latitude + cos(r) * ahead / k, longitude: c.longitude + sin(r) * ahead / (k * max(0.2, cos(c.latitude * .pi / 180))))
        return MKMapCamera(lookingAtCenter: at, fromDistance: d, pitch: tilt, heading: course)
    }

    private func place3D(animated: Bool) {
        guard mapOn, !covered, puck.placed || focus != nil else { return }
        if !routes.isEmpty || aiming { return overview(animated: animated) }
        if let focus { return map.setCamera(MKMapCamera(lookingAtCenter: focus, fromDistance: focusFar, pitch: 0, heading: 0), animated: true) }
        guard following else { return }
        map.setCamera(camera(), animated: animated)
        turnPuck()
    }

    private func turnPuck() { puckView?.transform = CGAffineTransform(rotationAngle: (way - map.camera.heading) * .pi / 180) }

    /// 道を選んでいるあいだ：全体が、下の板に隠れないように入れる
    private func overview(animated: Bool) {
        guard mapOn else { return }
        var r: MKMapRect
        if routes.indices.contains(picked) { r = routes[picked].polyline.boundingMapRect } else if aiming, let pin { r = MKMapRect(origin: MKMapPoint(pin.coordinate), size: MKMapSize(width: 1, height: 1)) } else { return }
        if puck.placed { r = r.union(MKMapRect(origin: MKMapPoint(puck.coordinate), size: MKMapSize(width: 1, height: 1))) }
        map.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: 40, left: 40, bottom: 30, right: 40), animated: animated)
    }

    private func drawRoutes() {
        let old = lines
        lines = []
        if let active { lines = [active.polyline] }
        else if routes.indices.contains(picked) {
            // 道を選んでいるあいだ：細い線に白いふちをつけて、重ねる順（ほかの道 → 選んだ道、ふち → 線）に並べる
            grain = Self.grain(map)
            let walk = routes[picked].transportType == .walking
            for (i, r) in routes.enumerated().filter({ $0.offset != picked }) + [(picked, routes[picked])] {
                let c = Self.smooth(r.polyline, grain), main = i == picked
                for edge in [true, false] {
                    let l = DriveLine(points: c, count: c.count)
                    l.main = main; l.edge = edge; l.dots = walk
                    lines.append(l)
                }
            }
        }
        map.addOverlays(lines, level: .aboveRoads)
        map.removeOverlays(old) // 新しい線を出してから、前の線を消す（ちらつかない）
    }

    /// 地図の細かさ（2倍ごとに1段）
    private static func grain(_ map: MKMapView) -> Int {
        let k = map.visibleMapRect.width / Double(max(1, map.bounds.width)) // 1pt が、地図の点いくつぶんか
        return k.isFinite && k > 0 ? Int(floor(log2(k))) : 0
    }

    /// 広く見ているときに、細かいがたつきで線が太って見えないよう、見えない大きさの曲がりをならし、角を丸める
    private static func smooth(_ line: MKPolyline, _ grain: Int) -> [MKMapPoint] {
        let n = line.pointCount
        guard n > 2 else { return Array(UnsafeBufferPointer(start: line.points(), count: n)) }
        let p = Array(UnsafeBufferPointer(start: line.points(), count: n)), far = pow(2, Double(grain)) * 1.1
        var keep = [Bool](repeating: false, count: n), todo = [(0, n - 1)]
        keep[0] = true; keep[n - 1] = true
        while let (a, b) = todo.popLast() {
            guard b - a > 1 else { continue }
            let dx = p[b].x - p[a].x, dy = p[b].y - p[a].y, len = dx * dx + dy * dy
            var most = 0.0, at = a
            for i in (a + 1)..<b {
                let ex: Double = p[i].x - p[a].x, ey: Double = p[i].y - p[a].y
                let t: Double = len > 0 ? max(0, min(1, (ex * dx + ey * dy) / len)) : 0
                let d: Double = hypot(ex - t * dx, ey - t * dy)
                if d > most { most = d; at = i }
            }
            if most > far { keep[at] = true; todo.append((a, at)); todo.append((at, b)) }
        }
        var q = p.indices.filter { keep[$0] }.map { p[$0] }
        // 角を丸める。丸めは、画面の 8pt ぶんまで（近くで見たとき、道からはみ出さない）
        let most = pow(2, Double(grain)) * 8
        for _ in 0..<3 where q.count > 2 {
            var out = [q[0]]
            for i in 1..<(q.count - 1) {
                let a = q[i - 1], b = q[i], c = q[i + 1]
                func toward(_ t: MKMapPoint) -> MKMapPoint {
                    let l = hypot(t.x - b.x, t.y - b.y), k = l > 0 ? min(0.25, most / l) : 0
                    return MKMapPoint(x: b.x + (t.x - b.x) * k, y: b.y + (t.y - b.y) * k)
                }
                out.append(toward(a)); out.append(toward(c))
            }
            out.append(q[q.count - 1])
            q = out
        }
        return q
    }

    /// 道を選んでいるときに、地図を大きく・小さくしたら、線をその細かさで描き直す
    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        if !routes.isEmpty, active == nil, grain != Self.grain(mapView) { drawRoutes() }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let p = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        if let l = p as? DriveLine { return l.renderer(dark: traitCollection.userInterfaceStyle == .dark) }
        let r = MKPolylineRenderer(polyline: p)
        r.strokeColor = UIColor(red: 0.91, green: 0.49, blue: 0.28, alpha: 1)
        r.lineWidth = 9
        r.lineCap = .round
        r.lineJoin = .round
        return r
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let p = annotation as? DrivePin {
            let v = MKMarkerAnnotationView(annotation: p, reuseIdentifier: nil)
            if p.kind == .saved { // ピン留め：探した場所（オレンジ）・停めた車（青）と見分ける
                v.markerTintColor = UIColor(red: 0.12, green: 0.52, blue: 0.46, alpha: 1)
                v.glyphImage = UIImage(systemName: "pin.fill")
                v.displayPriority = MKFeatureDisplayPriority(rawValue: 995)
                v.titleVisibility = .adaptive
                v.canShowCallout = false
                return v
            }
            v.markerTintColor = p.kind == .car ? UIColor(red: 0.16, green: 0.42, blue: 0.86, alpha: 1) : UIColor(red: 0.85, green: 0.40, blue: 0.22, alpha: 1)
            v.glyphImage = UIImage(systemName: p.kind == .car ? "car.fill" : "mappin")
            v.displayPriority = p.kind == .car ? .required : MKFeatureDisplayPriority(rawValue: Float(max(700, 990 - p.index * 10)))
            v.titleVisibility = p.kind == .car ? .visible : .adaptive
            v.canShowCallout = false
            return v
        }
        if let pin, annotation === pin {
            let v = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
            v.markerTintColor = UIColor(red: 0.85, green: 0.30, blue: 0.16, alpha: 1)
            v.displayPriority = .required
            v.zPriority = .max
            v.canShowCallout = false
            return v
        }
        guard annotation === puck else { return nil }
        let v = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
        v.image = DrivePuck.image
        v.displayPriority = .required
        v.zPriority = .max
        v.isEnabled = false
        v.isHidden = !puck.placed
        puckView = v
        return v
    }

    /// 地図の上の場所・印を押した
    func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
        if let p = annotation as? DrivePin {
            mapView.deselectAnnotation(p, animated: false)
            if p.kind == .place { send("pinned", ["i": p.index]) } else if p.kind == .saved { send("saved", ["i": p.index]) } else { send("view", ["k": "park"]) }
        } else if let f = annotation as? MKMapFeatureAnnotation {
            Task { @MainActor in
                guard let i = try? await MKMapItemRequest(mapFeatureAnnotation: f).mapItem else { return }
                mapView.deselectAnnotation(f, animated: false)
                self.send("poi", self.told(i))
            }
        }
    }

    /// 探した場所を地図に並べて、全部が見えるところへ
    private func showPins(_ list: [[String: Any]]) {
        map.removeAnnotations(pins)
        if let pin { map.removeAnnotation(pin); self.pin = nil }
        pins = list.enumerated().compactMap { i, o in
            guard let a = (o["lat"] as? NSNumber)?.doubleValue, let b = (o["lng"] as? NSNumber)?.doubleValue else { return nil }
            return DrivePin(CLLocationCoordinate2D(latitude: a, longitude: b), (o["name"] as? String) ?? "", kind: .place, index: i)
        }
        map.addAnnotations(pins)
        guard !pins.isEmpty else { return }
        following = false
        focus = nil
        // 近いものから5つと、いまの場所が入るように。1つだけなら、寄りすぎない
        var r = MKMapRect.null
        for p in pins.prefix(5) { r = r.union(MKMapRect(origin: MKMapPoint(p.coordinate), size: MKMapSize(width: 1, height: 1))) }
        let least = 700 * MKMapPointsPerMeterAtLatitude(pins[0].coordinate.latitude)
        if r.width < least, r.height < least { r = r.insetBy(dx: -(least - r.width) / 2, dy: -(least - r.height) / 2) }
        map.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: 60, left: 44, bottom: 24, right: 44), animated: true)
    }

    /// 停めた場所の名前：すぐそばの駐車場。なければ住所
    private func geo(_ c: CLLocationCoordinate2D, id: Int) {
        Task { @MainActor in
            let q = MKLocalPointsOfInterestRequest(center: c, radius: 70)
            q.pointOfInterestFilter = MKPointOfInterestFilter(including: [.parking])
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let near = ((try? await MKLocalSearch(request: q).start())?.mapItems ?? []).min { a, b in
                func d(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: here) ?? .infinity }
                return d(a) < d(b)
            }
            let p = try? await CLGeocoder().reverseGeocodeLocation(here).first
            let addr = [p?.locality, p?.subLocality, p?.subThoroughfare].compactMap { $0 }.joined()
            self.send("geo", ["id": id, "name": near?.name ?? "", "addr": addr.isEmpty ? (p?.name ?? "") : addr, "full": Self.full(p)])
        }
    }

    /// 番地までの住所（ピンの登録に入れる）
    private static func full(_ p: CLPlacemark?) -> String {
        guard let p else { return "" }
        let sub = p.subLocality ?? "", road = p.thoroughfare ?? "", town = road.hasPrefix(sub) ? road : sub.hasPrefix(road) ? sub : sub + road
        return [p.administrativeArea, p.locality, town, p.subThoroughfare].compactMap { $0 }.reduce(into: [String]()) { if !$1.isEmpty, $0.last != $1 { $0.append($1) } }.joined()
    }

    /// 指で地図を動かしたら、追いかけるのをやめる
    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        guard !pinching, following || focus != nil, routes.isEmpty, !aiming, let g = mapView.subviews.first?.gestureRecognizers, g.contains(where: { ($0.state == .began || $0.state == .changed) && !(tracking && $0.numberOfTouches > 1) }) else { return }
        focus = nil
        guard following else { return }
        following = false
        send("free", [:])
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { puckView?.isHidden = !puck.placed; turnPuck() }

    // MARK: - 検索・経路

    private var near: MKCoordinateRegion? { puck.placed ? MKCoordinateRegion(center: puck.coordinate, latitudinalMeters: 30000, longitudinalMeters: 30000) : nil }

    private func told(_ i: MKMapItem) -> [String: Any] {
        let c = i.placemark.coordinate, p = i.placemark
        let town = p.thoroughfare.flatMap { t in p.subLocality.map { t.hasPrefix($0) } } == true ? nil : p.subLocality // 「押上」＋「押上1丁目」と重ならないように
        let addr = [p.administrativeArea, p.locality, town, p.thoroughfare, p.subThoroughfare].compactMap { $0 }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined()
        var o: [String: Any] = ["name": i.name ?? addr, "addr": addr, "lat": c.latitude, "lng": c.longitude]
        if puck.placed { o["dist"] = CLLocation(latitude: puck.coordinate.latitude, longitude: puck.coordinate.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) }
        return o
    }

    /// here：いま地図に見えているあたりで探す（駐車場・コンビニなど）
    private func find(_ q: String, id: Int, here: Bool = false) {
        searching?.cancel()
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        let seen = here && mapOn ? map.region : nil
        if let seen { r.region = seen; r.resultTypes = .pointOfInterest } else if let near { r.region = near }
        let s = MKLocalSearch(request: r)
        searching = s
        Task { @MainActor in
            var out: [[String: Any]] = []
            if let res = try? await s.start() {
                var l = res.mapItems
                if let seen {
                    let c = CLLocation(latitude: seen.center.latitude, longitude: seen.center.longitude)
                    func d(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: c) ?? .infinity }
                    l = l.filter { d($0) < 20000 }.sorted { d($0) < d($1) }
                }
                out = l.prefix(15).map { self.told($0) }
            }
            if self.searching === s { self.send("found", ["id": id, "list": out]) }
        }
    }

    /// 電車・バスを選んでいるあいだ：道は引かず、行き先といまの場所だけを見せる
    private var aiming = false
    private func aim(_ c: CLLocationCoordinate2D, _ name: String, near: Bool = false) {
        ask += 1
        directing?.cancel()
        routes = []
        active = nil
        aiming = !near
        drawRoutes()
        setPin(c, name)
        if near { following = false; focus = c; focusFar = 1800; place3D(animated: true) } else { clearPins(); overview(animated: true) }
    }

    // MARK: - 電車・バス（自分の乗換案内にきく）

    private func fetch(_ path: String, _ q: [String: String]) async -> [String: Any]? {
        guard let base = norikae, var u = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else { return nil }
        u.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = u.url else { return nil }
        var r = URLRequest(url: url)
        r.timeoutInterval = 20
        guard let (d, res) = try? await URLSession.shared.data(for: r), res is HTTPURLResponse else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// いまの場所と行き先の、町名と近くの駅を乗換案内にきいてから、経路を調べる。町名で見つからなければ、近くの駅どうしで
    private func transit(to c: CLLocationCoordinate2D, id: Int, date: String, time: String, type: String) {
        guard norikae != nil else { return send("transit", ["id": id, "err": "ひび手帳の 設定 → 乗換案内 に、のりかえのURLを入れると使えます。"]) }
        guard let me = manager.location?.coordinate ?? (puck.placed ? puck.coordinate : nil) else { return send("transit", ["id": id, "err": "いまの場所がわかりません。空の見えるところで、少し待ってください。"]) }
        riding?.cancel()
        riding = Task { @MainActor in
            func q(_ p: CLLocationCoordinate2D) -> [String: String] { ["lat": String(format: "%.6f", p.latitude), "lng": String(format: "%.6f", p.longitude)] }
            func names(_ o: [String: Any]?) -> (String, String) { ((o?["address"] as? String) ?? "", ((o?["stations"] as? [[String: Any]])?.first?["name"] as? String) ?? "") }
            let qa = q(me), qb = q(c)
            async let one = fetch("api/nearest", qa)
            async let two = fetch("api/nearest", qb)
            let (a, b) = (names(await one), names(await two))
            guard !Task.isCancelled else { return }
            let from = a.0.isEmpty ? a.1 : a.0, to = b.0.isEmpty ? b.1 : b.0
            guard !from.isEmpty, !to.isEmpty else { return self.send("transit", ["id": id, "err": "乗換案内につながりませんでした。電波の状態を確かめてください。"]) }
            var tries = [(from, to)]
            if !a.1.isEmpty, !b.1.isEmpty, a.1 != b.1, (from, to) != (a.1, b.1) { tries.append((a.1, b.1)) }
            tries.removeAll { $0.0 == $0.1 }
            guard !tries.isEmpty else {
                let near = CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) < 1800
                return self.send("transit", ["id": id, "near": near, "err": near ? "近いので、歩くほうが早そうです。" : "近くの駅が同じなので、電車・バスの経路を出せませんでした。"])
            }
            var err = "電車・バスの経路が見つかりませんでした。"
            for t in tries {
                let o = await fetch("api/search", ["from": t.0, "to": t.1, "date": date, "time": time, "type": type])
                guard !Task.isCancelled else { return }
                if let l = o?["routes"] as? [[String: Any]], !l.isEmpty { return self.send("transit", ["id": id, "from": t.0, "to": t.1, "list": Array(l.prefix(5))]) }
                if o == nil { err = "乗換案内につながりませんでした。電波の状態を確かめてください。" }
            }
            self.send("transit", ["id": id, "err": err])
        }
    }

    /// 駅・バス停の場所と、そこまで歩く時間
    private func spot(_ name: String, near c: CLLocationCoordinate2D, id: Int) {
        let bus = name.contains("/"), key = String(name.split(separator: "/").first ?? "").replacingOccurrences(of: "[(（〔].*$", with: "", options: .regularExpression)
        Task { @MainActor in
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            func far(_ p: CLLocationCoordinate2D) -> Double { here.distance(from: CLLocation(latitude: p.latitude, longitude: p.longitude)) }
            var hits: [CLLocationCoordinate2D] = []
            if !bus, let l = (await fetch("api/station", ["name": key]))?["stations"] as? [[String: Any]] {
                hits = l.compactMap { s in ((s["lat"] as? NSNumber)?.doubleValue).flatMap { a in ((s["lng"] as? NSNumber)?.doubleValue).map { CLLocationCoordinate2D(latitude: a, longitude: $0) } } }.filter { far($0) < 8000 }
            }
            if hits.isEmpty {
                let r = MKLocalSearch.Request()
                r.naturalLanguageQuery = bus ? key + " バス停" : key + "駅"
                r.region = MKCoordinateRegion(center: c, latitudinalMeters: 6000, longitudinalMeters: 6000)
                hits = ((try? await MKLocalSearch(request: r).start())?.mapItems ?? []).filter { ($0.name ?? "").contains(key) }.map(\.placemark.coordinate).filter { far($0) < 8000 }
            }
            guard let p = hits.min(by: { far($0) < far($1) }) else { return self.send("spot", ["id": id, "err": "場所がわかりませんでした"]) }
            var o: [String: Any] = ["id": id, "lat": p.latitude, "lng": p.longitude]
            if let r = self.request(to: p, walk: true), let e = try? await MKDirections(request: r).calculateETA() { o["sec"] = e.expectedTravelTime; o["dist"] = e.distance }
            self.send("spot", o)
        }
    }

    private func request(to c: CLLocationCoordinate2D, walk: Bool) -> MKDirections.Request? {
        guard let from = manager.location?.coordinate ?? (puck.placed ? puck.coordinate : nil) else { return nil }
        let r = MKDirections.Request()
        r.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        r.destination = MKMapItem(placemark: MKPlacemark(coordinate: c))
        r.transportType = walk ? .walking : .automobile
        return r
    }

    private static func none(_ walk: Bool) -> String { walk ? "歩いて行ける道が見つかりませんでした。" : "車で行ける道が見つかりませんでした。" }

    private static func reason(_ e: Error, _ walk: Bool) -> String {
        let n = e as NSError
        if n.domain == MKErrorDomain, n.code == Int(MKError.Code.loadingThrottled.rawValue) { return "続けて調べすぎました。1分ほど待ってから、もう一度ためしてください。" }
        if n.domain == MKErrorDomain, n.code == Int(MKError.Code.directionsNotFound.rawValue) { return none(walk) }
        return "道を調べられませんでした。電波の状態を確かめてください。"
    }

    private func direct(to c: CLLocationCoordinate2D, name: String, avoid: Bool, again: Bool, walk: Bool, start: Bool) {
        // start：選ばずに、すぐ案内を始める（駅まで歩く など）
        directing?.cancel()
        ask += 1
        let mine = ask, quick = again || start
        guard let r = request(to: c, walk: walk) else { return send(quick ? "route" : "routes", ["err": "いまの場所がわかりません。空の見えるところで、少し待ってください。"]) }
        r.requestsAlternateRoutes = !quick
        if avoid, !walk { r.tollPreference = .avoid }
        if !again { clearPins(); focus = nil; setPin(c, name) }
        let d = MKDirections(request: r)
        directing = d
        Task { @MainActor in
            do {
                let res = try await d.calculate()
                guard mine == self.ask else { return }
                guard let best = res.routes.first else { return self.send(quick ? "route" : "routes", ["err": Self.none(walk)]) }
                if quick { return self.begin(best, again: again) }
                self.aiming = false
                self.routes = Array(res.routes.prefix(3))
                self.picked = 0
                self.drawRoutes()
                self.overview(animated: true)
                self.send("routes", ["list": self.routes.map { ["sec": $0.expectedTravelTime, "dist": $0.distance, "name": $0.name, "toll": $0.hasTolls] }])
            } catch {
                guard mine == self.ask else { return }
                self.send(quick ? "route" : "routes", ["err": Self.reason(error, walk)])
            }
        }
    }

    private func clearPins() { map.removeAnnotations(pins); pins = [] }

    private func setPin(_ c: CLLocationCoordinate2D, _ name: String) {
        if let pin { map.removeAnnotation(pin) }
        let p = MKPointAnnotation()
        p.coordinate = c
        p.title = name
        map.addAnnotation(p)
        pin = p
    }

    private func begin(_ r: MKRoute, again: Bool) {
        active = r
        routes = []
        aiming = false
        if !again { zoom = 1 }
        following = true
        focus = nil
        awake()
        drawRoutes()
        place3D(animated: true)
        var pts: [Double] = []
        for c in Self.coords(r.polyline) { pts.append(c.latitude); pts.append(c.longitude) }
        let steps: [[String: Any]] = r.steps.compactMap { s in
            guard let c = Self.coords(s.polyline).first else { return nil }
            return ["lat": c.latitude, "lng": c.longitude, "dist": s.distance, "text": s.instructions]
        }
        send("route", ["sec": r.expectedTravelTime, "dist": r.distance, "pts": pts, "steps": steps, "re": again])
    }

    private static func coords(_ p: MKPolyline) -> [CLLocationCoordinate2D] {
        guard p.pointCount > 0 else { return [] }
        var c = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: p.pointCount)
        p.getCoordinates(&c, range: NSRange(location: 0, length: p.pointCount))
        return c
    }

    private func stopRoute() {
        ask += 1
        directing?.cancel()
        riding?.cancel()
        routes = []
        active = nil
        aiming = false
        following = true
        focus = nil
        clearPins()
        awake()
        drawRoutes()
        if let pin { map.removeAnnotation(pin); self.pin = nil }
        place3D(animated: true)
    }

    /// 出発：その時刻に着くには、何分かかるか
    private func arrival(to c: CLLocationCoordinate2D, id: Int, arrive: Double, walk: Bool) {
        guard let r = request(to: c, walk: walk) else { return send("eta", ["id": id, "err": "いまの場所がわかりません"]) }
        let at = Date(timeIntervalSince1970: arrive / 1000)
        if at > Date() { r.arrivalDate = at }
        Task { @MainActor in
            do {
                let e = try await MKDirections(request: r).calculateETA()
                self.send("eta", ["id": id, "sec": e.expectedTravelTime, "dist": e.distance])
            } catch { self.send("eta", ["id": id, "err": Self.reason(error, walk)]) }
        }
    }

    // MARK: - 出る時刻の通知

    private func notify(id: String, at: Double, title: String, body: String) {
        let c = UNUserNotificationCenter.current(), key = "drive|" + id
        c.removePendingNotificationRequests(withIdentifiers: [key])
        let wait = Date(timeIntervalSince1970: at / 1000).timeIntervalSinceNow
        guard at > 0, wait > 1 else { return }
        Task { @MainActor in
            let ok = (try? await c.requestAuthorization(options: [.alert, .sound])) ?? false
            if ok {
                let n = UNMutableNotificationContent()
                n.title = title
                n.body = body
                n.sound = .default
                n.interruptionLevel = .timeSensitive
                try? await c.add(UNNotificationRequest(identifier: key, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
            self.send("notified", ["id": id, "ok": ok])
        }
    }
}

/// 地図の見えているところ（文字やボタンをのぞく）の指は、下の地図へわたす
final class DriveRoot: UIView {
    weak var map: UIView?
    weak var bar: UIView?
    weak var tune: UIView?
    var hole: CGRect = .null
    var blocks: [CGRect] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let tune, let v = tune.hitTest(convert(point, to: tune), with: event) { return v }
        if let bar, let v = bar.hitTest(convert(point, to: bar), with: event) { return v }
        if let map, !map.isHidden, hole.contains(point), !blocks.contains(where: { $0.contains(point) }) { return map.hitTest(convert(point, to: map), with: event) ?? map }
        return super.hitTest(point, with: event)
    }
}

/// 道を選ぶときの線。車は細い線、徒歩は白い道の上の点。どちらも、地図の色から浮くように細いふちをつける
final class DriveLine: MKPolyline {
    var main = false, edge = false, dots = false

    func renderer(dark: Bool) -> MKOverlayRenderer {
        let rim = dark ? UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1) : .white
        let w: CGFloat = main ? 5 : 3.5
        let r: MKPolylineRenderer
        if main, !edge, !dots {
            // 出発から着くところへ、少しずつ深くなる色
            let g = MKGradientPolylineRenderer(polyline: self)
            g.setColors([UIColor(red: 0.98, green: 0.60, blue: 0.38, alpha: 1), UIColor(red: 0.90, green: 0.40, blue: 0.20, alpha: 1)], locations: [0, 1])
            r = g
        } else {
            r = MKPolylineRenderer(polyline: self)
            r.strokeColor = edge ? rim.withAlphaComponent(main ? 1 : 0.85) : main ? UIColor(red: 0.92, green: 0.45, blue: 0.24, alpha: 1) : dark ? UIColor(red: 0.50, green: 0.53, blue: 0.58, alpha: 1) : UIColor(red: 0.62, green: 0.65, blue: 0.70, alpha: 1)
        }
        let dot = dots && main
        r.lineWidth = edge ? w + (dot ? 5 : 3.5) : dot ? w + 1 : w
        r.lineCap = .round
        r.lineJoin = .round
        if dot, !edge { r.lineDashPattern = [0, 10] } // 丸い点が並ぶ
        return r
    }
}

/// 地図の上の印（探した場所・停めた車）
final class DrivePin: NSObject, MKAnnotation {
    enum Kind { case place, car, saved }
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let kind: Kind
    let index: Int
    init(_ c: CLLocationCoordinate2D, _ title: String, kind: Kind, index: Int) { coordinate = c; self.title = title; self.kind = kind; self.index = index }
}

/// 地図と画面（文字）のあいだに敷くガラス。形と場所は、画面のほうが知らせてくる
@MainActor
final class DriveGlass: UIView {
    private var plates: [String: UIVisualEffectView] = [:]

    private static func effect(_ sheet: Bool) -> UIVisualEffect {
        if #available(iOS 26.0, *) {
            let g = UIGlassEffect(style: .regular)
            // 板は文字が多いので、少し濃くする
            if sheet { g.tintColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 0.62) : UIColor(white: 1, alpha: 0.62) } }
            return g
        }
        return UIBlurEffect(style: sheet ? .systemMaterial : .systemThinMaterial)
    }

    private static func round(_ v: UIVisualEffectView, _ r: CGFloat) {
        if #available(iOS 26.0, *) { v.cornerConfiguration = .corners(radius: .fixed(r)) } else { v.layer.cornerRadius = r; v.layer.cornerCurve = .continuous; v.clipsToBounds = true }
    }

    func show(_ list: [[String: Any]]) {
        var seen = Set<String>()
        for o in list {
            guard let id = o["id"] as? String else { continue }
            let n: (String) -> CGFloat = { CGFloat((o[$0] as? NSNumber)?.doubleValue ?? 0) }
            let f = CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h"))
            guard f.width > 0, f.height > 0 else { continue }
            seen.insert(id)
            if let v = plates[id] {
                if v.frame != f { v.frame = f }
                if v.tag != Int(n("r") * 2) { v.tag = Int(n("r") * 2); Self.round(v, n("r")) }
                continue
            }
            let v = UIVisualEffectView(effect: nil)
            v.frame = f
            v.tag = Int(n("r") * 2)
            Self.round(v, n("r"))
            addSubview(v)
            plates[id] = v
            UIView.animate(withDuration: 0.22) { v.effect = Self.effect((o["k"] as? String) == "sheet") }
        }
        for (id, v) in plates where !seen.contains(id) {
            plates[id] = nil
            UIView.animate(withDuration: 0.16) { v.effect = nil } completion: { _ in v.removeFromSuperview() }
        }
    }
}

final class DriveBarState: ObservableObject {
    @Published var selected = "run"
    @Published var hidden = false
    /// ミュージックの板が出ている
    @Published var sunk = false
    @Published var car = false
    @Published var title = ""
    @Published var artist = ""
    @Published var art = ""
    @Published var playing = false
    var pick: (String) -> Void = { _ in }
    var music: (String) -> Void = { _ in }
}

/// 下のバー：地図・出発・駐車（レンズのように動く iPhone のタブ）と、いまの曲
struct DriveBar: View {
    static let most: CGFloat = 470
    @ObservedObject var s: DriveBarState
    private static let tint = Color(red: 0.95, green: 0.55, blue: 0.38)
    private var tabs: [LensTab] { [LensTab(id: "run", title: "地図", symbol: "map"), LensTab(id: "go", title: "出発", symbol: "clock"), LensTab(id: "park", title: "駐車", symbol: s.car ? "parkingsign.circle.fill" : "parkingsign.circle")] }

    var body: some View {
        HStack(spacing: 10) {
            bar.frame(width: 214)
            music
        }
        .frame(maxWidth: Self.most, maxHeight: .infinity)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaleEffect(away ? 0.96 : 1, anchor: .bottom)
        .offset(y: away ? 84 : 0)
        .opacity(away ? 0 : 1)
        .animation(away ? HibiBarView.sink : HibiBarView.rise, value: away)
    }

    private var away: Bool { s.hidden || s.sunk }

    @ViewBuilder private var bar: some View {
        if #available(iOS 26.0, *) {
            LensTabs(tabs: tabs, selected: s.selected, tint: Self.tint, onPick: s.pick).frame(height: LensTabs.height)
        } else {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.id) { t in
                    Button { s.pick(t.id) } label: {
                        VStack(spacing: 2) { Image(systemName: t.symbol).font(.system(size: 19, weight: .medium)).frame(height: 24); Text(t.title).font(.system(size: 10, weight: .semibold)) }
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .foregroundStyle(s.selected == t.id ? Self.tint : Color.primary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(.ultraThinMaterial, in: Capsule())
        }
    }

    private var music: some View {
        HStack(spacing: 0) {
            Button { s.music("open") } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Color.primary.opacity(0.1)
                        if let u = URL(string: s.art), !s.art.isEmpty { MuArt(url: u, symbol: false) } else { Image(systemName: "music.note").font(.system(size: 17, weight: .semibold)) }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title.isEmpty ? "ミュージック" : s.title).font(.system(size: 14, weight: .semibold, design: .rounded))
                        if !s.artist.isEmpty { Text(s.artist).font(.system(size: 12, design: .rounded)).foregroundStyle(.secondary) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 9)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("ミュージックを開く")
            if !s.title.isEmpty {
                Button { s.music("toggle") } label: { Image(systemName: s.playing ? "pause.fill" : "play.fill").font(.system(size: 19)).frame(width: 46, height: 62).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s.playing ? "止める" : "再生")
            }
        }
        .foregroundStyle(Color.primary)
        .frame(height: 62)
        .modifier(DriveCapsule())
    }
}

private struct DriveCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular.interactive(), in: .capsule) } else { content.background(.ultraThinMaterial, in: Capsule()) }
    }
}

/// 地図の上の自分の印
final class DrivePuck: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var placed = false

    static let image: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 48, height: 48)).image { _ in
        func arrow(_ k: CGFloat) -> UIBezierPath {
            let p = UIBezierPath()
            for (i, q) in [(0.0, -18.0), (13.5, 15.0), (0.0, 8.0), (-13.5, 15.0)].enumerated() {
                let c = CGPoint(x: 24 + q.0 * k, y: 24 + q.1 * k)
                if i == 0 { p.move(to: c) } else { p.addLine(to: c) }
            }
            p.close()
            p.lineJoinStyle = .round
            return p
        }
        let back = arrow(1)
        UIColor.white.set()
        back.lineWidth = 5
        back.fill(); back.stroke()
        UIColor(red: 0.88, green: 0.40, blue: 0.25, alpha: 1).setFill()
        arrow(0.95).fill()
    }
}

/// hibidrive://app/… ：アプリの中のファイル（www/）と、/__tile/z/x/y.pbf ＝国土地理院の道と建物の形（読んだものは iPhone の中にためる）
final class DriveFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "hibidrive"
    private var live = Set<ObjectIdentifier>()
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 120 << 20, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("drive-tiles"))
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        live.insert(id)
        guard let url = task.request.url else { return finish(task, id, 400, nil, "text/plain") }
        let part = url.path.split(separator: "/").map(String.init)
        if part.first == "__tile" {
            if UserDefaults.standard.bool(forKey: "hibi.drive.notiles") { return finish(task, id, 503, nil, "text/plain") } // 試験のとき（起動の引数）
            let n = part.dropFirst().compactMap { Int($0.replacingOccurrences(of: ".pbf", with: "")) }
            guard n.count == 3, let u = URL(string: "https://cyberjapandata.gsi.go.jp/xyz/experimental_bvmap/\(n[0])/\(n[1])/\(n[2]).pbf") else { return finish(task, id, 400, nil, "text/plain") }
            session.dataTask(with: u) { data, res, _ in
                let code = (res as? HTTPURLResponse)?.statusCode ?? 503
                DispatchQueue.main.async { self.finish(task, id, code, code == 200 ? data : nil, "application/x-protobuf") }
            }.resume()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let root = Bundle.main.bundleURL.appendingPathComponent("public", isDirectory: true).standardizedFileURL
            let file = root.appendingPathComponent(url.path).standardizedFileURL
            let data = file.path.hasPrefix(root.path + "/") ? try? Data(contentsOf: file, options: .mappedIfSafe) : nil
            let type = ["html": "text/html", "js": "text/javascript", "mjs": "text/javascript", "wasm": "application/wasm", "css": "text/css", "png": "image/png"][file.pathExtension] ?? "application/octet-stream"
            DispatchQueue.main.async { self.finish(task, id, data == nil ? 404 : 200, data, type) }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { live.remove(ObjectIdentifier(task)) }

    /// 途中でやめられた読み込みに答えると落ちるので、生きているものだけに答える
    private func finish(_ task: WKURLSchemeTask, _ id: ObjectIdentifier, _ code: Int, _ data: Data?, _ type: String) {
        guard live.remove(id) != nil, let url = task.request.url,
              let r = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type + (type.hasPrefix("text/") ? "; charset=utf-8" : ""), "Cache-Control": "no-store"]) else { return }
        task.didReceive(r)
        task.didReceive(data ?? Data())
        task.didFinish()
    }
}

/// 音声の案内：iPhone に入っている声で読む。音の出口をアプリと分けて、案内のあいだだけ、鳴っている曲を iPhone が小さくする
@MainActor
final class DriveVoice: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?, waiting: [(Data, Float)] = [], turn = 0
    private let synth = AVSpeechSynthesizer()

    override init() { super.init(); synth.usesApplicationAudioSession = false }

    /// michi の中で作った声（16ビット・モノラル）を鳴らす。続けて来たものは、順に
    func play(_ pcm: Data, hz: Int, now: Bool, rate: Double, vol: Double) {
        guard pcm.count > 1, (8000...96000).contains(hz) else { return }
        if now { drop() }
        waiting.append((Self.wav(Self.loud(pcm, vol), hz), Float(rate > 0 ? min(1.5, max(0.7, rate)) : 1)))
        if player == nil { next() }
    }

    private func drop() {
        turn += 1
        waiting = []; player?.stop(); player = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    /// 声の大きさ（1 がもとの大きさ）。大きくするときは、割れないように山をまるめる
    static func loud(_ pcm: Data, _ vol: Double) -> Data {
        let g = Float(vol > 0 ? min(2.5, max(0.1, vol)) : 1)
        if abs(g - 1) < 0.01 { return pcm }
        var o = pcm
        o.withUnsafeMutableBytes { b in
            let q = b.bindMemory(to: Int16.self)
            for i in 0..<q.count {
                var x = Float(Int16(littleEndian: q[i])) / 32768 * g
                let a = abs(x)
                if a > 0.7 { x = (x < 0 ? -1 : 1) * (0.7 + 0.29 * tanh((a - 0.7) / 0.29)) }
                q[i] = Int16(x * 32767).littleEndian
            }
        }
        return o
    }

    private func next() {
        let s = AVAudioSession.sharedInstance()
        while !waiting.isEmpty {
            let (d, r) = waiting.removeFirst()
            guard let p = try? AVAudioPlayer(data: d) else { continue }
            if !VoiceNotes.busy { try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]); try? s.setActive(true) }
            p.delegate = self
            p.enableRate = true
            p.rate = r
            player = p
            if p.play() { return }
            player = nil
        }
        if VoiceNotes.busy { return }
        // 小さくしていた曲を、もとの大きさへ
        try? s.setActive(false, options: .notifyOthersOnDeactivation)
        try? s.setCategory(.playback, options: .mixWithOthers)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(p)
        DispatchQueue.main.async { MainActor.assumeIsolated { if let q = self.player, ObjectIdentifier(q) == id { self.player = nil; self.next() } } }
    }

    private static func wav(_ pcm: Data, _ hz: Int) -> Data {
        var d = Data()
        func n(_ v: Int, _ size: Int) { for i in 0..<size { d.append(UInt8((v >> (8 * i)) & 255)) } }
        d.append(contentsOf: Array("RIFF".utf8)); n(36 + pcm.count, 4); d.append(contentsOf: Array("WAVEfmt ".utf8))
        n(16, 4); n(1, 2); n(1, 2); n(hz, 4); n(hz * 2, 4); n(2, 2); n(16, 2)
        d.append(contentsOf: Array("data".utf8)); n(pcm.count, 4); d.append(pcm)
        return d
    }

    func say(_ text: String, now: Bool, voice id: String, rate: Double, vol: Double) {
        guard !text.isEmpty else { return }
        if now { drop() }
        let u = AVSpeechUtterance(string: text)
        u.voice = (id.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: id)) ?? Self.voices().first ?? AVSpeechSynthesisVoice(language: "ja-JP")
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(rate > 0 ? rate : 1))
        if vol <= 1.01 { u.volume = vol > 0 ? Float(vol) : 1; synth.speak(u); return }
        // iPhone の声は、もとより大きくできない。いったん音にしてから大きくする。できなければ、そのまま読む
        let k = turn, w = AVSpeechSynthesizer(), all = Pile()
        writer = w
        w.write(u) { b in
            guard let b = b as? AVAudioPCMBuffer else { return }
            if b.frameLength > 0 { all.add(b); return }
            let (d, hz) = all.take()
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard self.turn == k else { return }
                if self.writer === w { self.writer = nil }
                if d.isEmpty { let v = AVSpeechUtterance(string: text); v.voice = u.voice; v.rate = u.rate; self.synth.speak(v) } else { self.play(d, hz: hz, now: false, rate: 1, vol: vol) }
            } }
        }
    }
    private var writer: AVSpeechSynthesizer?

    /// できた音をためる（16ビットにそろえる）
    private final class Pile: @unchecked Sendable {
        private let lock = NSLock()
        private var d = Data(), hz = 22050
        func add(_ b: AVAudioPCMBuffer) {
            lock.lock(); defer { lock.unlock() }
            hz = Int(b.format.sampleRate)
            let n = Int(b.frameLength)
            if let p = b.int16ChannelData?[0] { d.append(UnsafeBufferPointer(start: p, count: n)) } else if let p = b.floatChannelData?[0] {
                var o = [Int16](repeating: 0, count: n)
                for i in 0..<n { o[i] = Int16(max(-1, min(1, p[i])) * 32767) }
                o.withUnsafeBufferPointer { d.append($0) }
            } else if let p = b.int32ChannelData?[0] {
                var o = [Int16](repeating: 0, count: n)
                for i in 0..<n { o[i] = Int16(truncatingIfNeeded: p[i] >> 16) }
                o.withUnsafeBufferPointer { d.append($0) }
            }
        }
        func take() -> (Data, Int) { lock.lock(); defer { lock.unlock(); d = Data() }; return (d, hz) }
    }

    func stop() {
        turn += 1
        synth.stopSpeaking(at: .immediate)
        waiting = []
        if player != nil { player?.stop(); player = nil; next() }
    }

    /// 日本語の声。質のよいものから
    private static func voices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ja") && !$0.voiceTraits.contains(.isNoveltyVoice) }.sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    static func list() -> [[String: Any]] { voices().map { ["id": $0.identifier, "name": $0.name, "q": $0.quality.rawValue] } }
}
