import CoreLocation
import MapKit
import UIKit
import UserNotifications
import WebKit

/// ドライブ（ホーム画面の「ドライブ」）。
/// 画面は drive/index.html（車と道の3D・文字・ボタン）。その下に、Apple の地図を同じ場所に重ねる。
/// 経路・検索・到着時刻は MapKit、位置は CoreLocation。画面とは JSON でやりとりする（window.__drive ← → messageHandlers.drive）。
/// 位置は、経路と検索のために Apple へ、電車・バスを調べるときだけ自分の乗換案内へ送る。道の形のために国土地理院へ、そのあたりの場所を問い合わせる。
@MainActor
final class DriveController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, MKMapViewDelegate, CLLocationManagerDelegate {
    static let shared = DriveController()

    private let map = MKMapView()
    private var web: WKWebView!
    private let manager = CLLocationManager()
    private let files = DriveFiles()
    private let puck = DrivePuck()
    private var puckView: MKAnnotationView?
    private var pin: MKPointAnnotation?
    private var routes: [MKRoute] = []
    private var lines: [MKPolyline] = []
    private var picked = 0
    private var active: MKRoute?
    private var course: CLLocationDirection = 0
    private var following = true
    private var mapOn = false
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
        map.isHidden = true
        map.clipsToBounds = true
        map.layer.cornerRadius = 22
        map.layer.cornerCurve = .continuous
        map.showsCompass = false
        map.insetsLayoutMarginsFromSafeArea = false
        map.showsUserLocation = false // 自分の印は puck
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.showsTraffic = true
        look.pointOfInterestFilter = MKPointOfInterestFilter(including: [.parking, .gasStation, .evCharger, .publicTransport, .hospital, .university, .school, .store, .park])
        map.preferredConfiguration = look
        map.addAnnotation(puck)
        root.addSubview(map)

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(files, forURLScheme: DriveFiles.scheme)
        config.userContentController.add(self, name: "drive")
        web = WKWebView(frame: root.bounds, configuration: config)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        root.addSubview(web)
        root.web = web
        root.map = map
        load()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        paint()
    }

    private func load() {
        ready = false
        if let u = URL(string: "\(DriveFiles.scheme)://app/drive/index.html") { web.load(URLRequest(url: u)) }
    }

    /// 出た・しまわれた（EdgeAppHost から）
    func shown(_ v: Bool) {
        on = v
        paint()
        UIApplication.shared.isIdleTimerDisabled = v // 走っているあいだ、画面を消さない
        ticker?.invalidate(); ticker = nil
        if v {
            beginLocation()
            tellMusic(force: true)
            ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tellMusic(force: false) }
            }
        } else {
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
        }
        compass()
        send("shown", ["on": v])
    }

    /// 3つのボタンの「戻る」。画面の中で戻れたかは JS しか知らないので、答えを待たずに決められるよう、JS が前もって知らせてくる
    private var canBack = false
    func goBack() -> Bool {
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
            let pad = UIEdgeInsets(top: 8, left: 8, bottom: 8 + n("pad"), right: 8)
            if map.layoutMargins != pad { map.layoutMargins = pad }
            big = flag("big")
            map.isHidden = !mapOn
            if mapOn {
                let f = CGRect(x: n("x"), y: n("y"), width: max(1, n("w")), height: max(1, n("h")))
                if map.frame != f { map.frame = f }
                place3D(animated: false)
            }
            (view as? DriveRoot)?.hole = mapOn ? map.frame : .null
        case "block":
            (view as? DriveRoot)?.blocks = ((m["list"] as? [[NSNumber]]) ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0].doubleValue, y: $0[1].doubleValue, width: $0[2].doubleValue, height: $0[3].doubleValue) }
        case "canback": canBack = flag("on")
        case "pos": move(to: place, course: n("course"), speed: n("v"))
        case "follow": following = true; place3D(animated: true)
        case "find": find((m["q"] as? String) ?? "", id: Int(n("id")))
        case "routes": direct(to: place, name: (m["name"] as? String) ?? "", avoid: flag("avoid"), again: flag("re"), walk: walk, start: flag("go"))
        case "pick": picked = Int(n("i")); drawRoutes(); overview(animated: true)
        case "go": if routes.indices.contains(Int(n("i"))) { begin(routes[Int(n("i"))], again: false) }
        case "stop": stopRoute()
        case "eta": arrival(to: place, id: Int(n("id")), arrive: n("arrive"), walk: walk)
        case "foot": foot = flag("on"); if !foot { heading = nil }; compass(); place3D(animated: true)
        case "aim": aim(place, (m["name"] as? String) ?? "")
        case "transit": transit(to: place, id: Int(n("id")), date: (m["date"] as? String) ?? "", time: (m["time"] as? String) ?? "", type: (m["type"] as? String) ?? "dep")
        case "spot": spot((m["name"] as? String) ?? "", near: place, id: Int(n("id")))
        case "hibi":
            if let o = m["data"] as? [String: Any], JSONSerialization.isValidJSONObject(o) { toHibi?(o) }
        case "save":
            if let s = m["store"], JSONSerialization.isValidJSONObject(s), let d = try? JSONSerialization.data(withJSONObject: s) { store.set(d, forKey: Self.storeKey) }
        case "look": paint()
        case "mus":
            let k = (m["key"] as? String) ?? ""
            if k == "open" { openMusic?(); send("shown", ["on": false]); HibiNav.shared.coverStyle = .unspecified } else { MuHost.press(k); tellMusic(force: false) }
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
        send("mus", o)
    }

    // 決まったページのほかへは移らない
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.request.url?.scheme == DriveFiles.scheme ? .allow : .cancel
    }

    /// iPhone がページを片づけてしまったとき（メモリ不足）は、読み込み直す
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stopRoute(); load() }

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
        if on, foot, CLLocationManager.headingAvailable() { manager.headingFilter = 4; manager.startUpdatingHeading() } else { manager.stopUpdatingHeading() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        guard h.headingAccuracy >= 0 else { return }
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        MainActor.assumeIsolated { heading = v; UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.turnPuck() } }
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
        guard !first else { puck.coordinate = c; turnPuck(); place3D(animated: false); return }
        UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]) {
            self.puck.coordinate = c
            if self.mapOn, self.following, self.routes.isEmpty, !self.aiming { self.map.camera = self.camera() }
            self.turnPuck()
        }
    }

    private func camera() -> MKMapCamera {
        let d: CLLocationDistance = foot ? 430 : big ? 1100 : 620, r = course * .pi / 180, ahead = d * 0.17, c = puck.coordinate
        let k = 111_320.0
        let at = CLLocationCoordinate2D(latitude: c.latitude + cos(r) * ahead / k, longitude: c.longitude + sin(r) * ahead / (k * max(0.2, cos(c.latitude * .pi / 180))))
        return MKMapCamera(lookingAtCenter: at, fromDistance: d, pitch: foot ? 0 : big ? 30 : 48, heading: course)
    }

    private func place3D(animated: Bool) {
        guard mapOn, puck.placed else { return }
        if !routes.isEmpty || aiming { return overview(animated: animated) }
        guard following else { return }
        map.setCamera(camera(), animated: animated)
        turnPuck()
    }

    private func turnPuck() { puckView?.transform = CGAffineTransform(rotationAngle: ((foot ? heading ?? course : course) - map.camera.heading) * .pi / 180) }

    /// 道を選んでいるあいだ：全体が、下の板に隠れないように入れる
    private func overview(animated: Bool) {
        guard mapOn else { return }
        var r: MKMapRect
        if routes.indices.contains(picked) { r = routes[picked].polyline.boundingMapRect } else if aiming, let pin { r = MKMapRect(origin: MKMapPoint(pin.coordinate), size: MKMapSize(width: 1, height: 1)) } else { return }
        if puck.placed { r = r.union(MKMapRect(origin: MKMapPoint(puck.coordinate), size: MKMapSize(width: 1, height: 1))) }
        map.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: 40, left: 40, bottom: 30, right: 40), animated: animated)
    }

    private func drawRoutes() {
        map.removeOverlays(lines)
        lines = []
        if let active { lines = [active.polyline] }
        else if routes.indices.contains(picked) { lines = routes.enumerated().filter { $0.offset != picked }.map { $0.element.polyline } + [routes[picked].polyline] }
        map.addOverlays(lines, level: .aboveRoads)
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let p = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let r = MKPolylineRenderer(polyline: p), main = p === lines.last
        r.strokeColor = main ? UIColor(red: 0.91, green: 0.49, blue: 0.28, alpha: 1) : UIColor(white: 0.55, alpha: 0.8)
        r.lineWidth = main ? 9 : 6
        r.lineCap = .round
        r.lineJoin = .round
        return r
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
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

    /// 指で地図を動かしたら、追いかけるのをやめる
    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        guard following, routes.isEmpty, !aiming, let g = mapView.subviews.first?.gestureRecognizers, g.contains(where: { $0.state == .began || $0.state == .changed }) else { return }
        following = false
        send("free", [:])
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { puckView?.isHidden = !puck.placed; turnPuck() }

    // MARK: - 検索・経路

    private var near: MKCoordinateRegion? { puck.placed ? MKCoordinateRegion(center: puck.coordinate, latitudinalMeters: 30000, longitudinalMeters: 30000) : nil }

    private func find(_ q: String, id: Int) {
        searching?.cancel()
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        if let near { r.region = near }
        let s = MKLocalSearch(request: r)
        searching = s
        Task { @MainActor in
            var out: [[String: Any]] = []
            if let res = try? await s.start() {
                let me = self.puck.placed ? CLLocation(latitude: self.puck.coordinate.latitude, longitude: self.puck.coordinate.longitude) : nil
                out = res.mapItems.prefix(15).map { i in
                    let c = i.placemark.coordinate, p = i.placemark
                    let town = p.thoroughfare.flatMap { t in p.subLocality.map { t.hasPrefix($0) } } == true ? nil : p.subLocality // 「押上」＋「押上1丁目」と重ならないように
                    let addr = [p.administrativeArea, p.locality, town, p.thoroughfare, p.subThoroughfare].compactMap { $0 }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined()
                    var o: [String: Any] = ["name": i.name ?? addr, "addr": addr, "lat": c.latitude, "lng": c.longitude]
                    if let me { o["dist"] = me.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) }
                    return o
                }
            }
            if self.searching === s { self.send("found", ["id": id, "list": out]) }
        }
    }

    /// 電車・バスを選んでいるあいだ：道は引かず、行き先といまの場所だけを見せる
    private var aiming = false
    private func aim(_ c: CLLocationCoordinate2D, _ name: String) {
        ask += 1
        directing?.cancel()
        routes = []
        active = nil
        aiming = true
        drawRoutes()
        setPin(c, name)
        overview(animated: true)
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
        if !again { setPin(c, name) }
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
        following = true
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
    weak var web: UIView?
    weak var map: UIView?
    var hole: CGRect = .null
    var blocks: [CGRect] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let map, !map.isHidden, hole.contains(point), !blocks.contains(where: { $0.contains(point) }) { return map.hitTest(convert(point, to: map), with: event) ?? map }
        return super.hitTest(point, with: event)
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
            let type = ["html": "text/html", "js": "text/javascript", "css": "text/css", "png": "image/png"][file.pathExtension] ?? "application/octet-stream"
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
