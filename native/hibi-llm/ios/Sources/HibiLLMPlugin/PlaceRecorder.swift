import CoreLocation
import Foundation
import UIKit

/// ひび手帳を閉じているあいだも、行った場所と通った道を記録する。
/// ・いつも：iOS の「訪問」と「大きな移動」（電池をほとんど使わない）
/// ・動いているあいだだけ：GPS で通った道。5分止まったら切り、そこに円を置いて、出たらまた始める
/// 記録はこのアプリのファイルに置き、ひび手帳が開いたときに受け取る。
final class PlaceRecorder: NSObject, CLLocationManagerDelegate {
    static let shared = PlaceRecorder()
    private let manager = CLLocationManager()
    private var onAuth: ((String) -> Void)?
    private let store = UserDefaults.standard
    private let flagKey = "hibi.bgloc", trailKey = "hibi.bgloc.trail", restKey = "hibi.bgloc.rest"

    /// 止まったとみなすまでの時間（秒）と、動いたとみなす距離（m）
    var restAfter: TimeInterval = 300
    private let restRadius: CLLocationDistance = 80, leaveRadius: CLLocationDistance = 150

    var enabled: Bool {
        get { store.bool(forKey: flagKey) }
        set { store.set(newValue, forKey: flagKey) }
    }
    var trailWanted: Bool {
        get { store.object(forKey: trailKey) as? Bool ?? true }
        set { store.set(newValue, forKey: trailKey); if !newValue, !forced { endTrail() } }
    }
    private(set) var trailing = false
    /// 地図アプリの「記録」ボタンを押しているあいだ：止まっても切らない（やめるまで続ける）
    private(set) var forced = false
    private var mark = false
    private var anchor: CLLocation?, last: CLLocation?, saved: CLLocation?
    private var clock: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    // MARK: - 許可

    func authName() -> String {
        switch manager.authorizationStatus {
        case .authorizedAlways: return "always"
        case .authorizedWhenInUse: return "whenInUse"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    func askAlways(_ done: @escaping (String) -> Void) {
        let st = manager.authorizationStatus
        if st == .authorizedAlways || st == .denied || st == .restricted { return done(authName()) }
        onAuth = done
        if st == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestAlwaysAuthorization() }
        // iOS may not answer (already asked before): do not wait for ever
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if let f = self?.onAuth { self?.onAuth = nil; f(self?.authName() ?? "unknown") }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let st = manager.authorizationStatus
        if st == .authorizedWhenInUse && onAuth != nil {
            // the first answer is 「使用中のみ」: ask for 「常に」 right after, as iOS wants
            manager.requestAlwaysAuthorization()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                if let f = self?.onAuth { self?.onAuth = nil; f(self?.authName() ?? "unknown") }
            }
            return
        }
        if st != .notDetermined, let f = onAuth { onAuth = nil; f(authName()) }
        if st != .authorizedAlways, !(forced && st == .authorizedWhenInUse) { forced = false; endTrail() }
        if enabled { start() }
    }

    // MARK: - 始める・やめる

    func start() {
        let st = manager.authorizationStatus
        guard enabled, st == .authorizedAlways || st == .authorizedWhenInUse else { return }
        if CLLocationManager.significantLocationChangeMonitoringAvailable() { manager.startMonitoringSignificantLocationChanges() }
        manager.startMonitoringVisits()
        if rest == nil, !trailing { manager.requestLocation() } // はじめの1回：いまの場所を「止まっている場所」にする
    }

    func stop() {
        if !forced { endTrail() }
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
        for r in manager.monitoredRegions where r.identifier == restKey { manager.stopMonitoring(for: r) }
        store.removeObject(forKey: restKey)
    }

    // MARK: - 通った道

    /// 最後に止まっていた場所
    private var rest: CLLocation? {
        guard let a = store.array(forKey: restKey) as? [Double], a.count == 2 else { return nil }
        return CLLocation(latitude: a[0], longitude: a[1])
    }

    private func setRest(_ l: CLLocation) {
        store.set([l.coordinate.latitude, l.coordinate.longitude], forKey: restKey)
        guard manager.authorizationStatus == .authorizedAlways, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let r = CLCircularRegion(center: l.coordinate, radius: leaveRadius, identifier: restKey)
        r.notifyOnEntry = false; r.notifyOnExit = true
        manager.startMonitoring(for: r) // 同じ名前の前の円は、置きかわる
    }

    /// 「記録」ボタン。許可は「使用中のみ」でもよい（画面を閉じても、やめるまで続く）
    func force(_ on: Bool) -> Bool {
        let st = manager.authorizationStatus
        if on {
            guard st == .authorizedAlways || st == .authorizedWhenInUse else { return false }
            guard !forced else { return true }
            forced = true
            if trailing { manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters } else { mark = true; beginTrail(leftAt: Date()) }
            return trailing
        }
        guard forced else { return true }
        forced = false; mark = false
        endTrail()
        return true
    }

    private var canTrail: Bool {
        if forced { return (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true }
        guard enabled, trailWanted, manager.authorizationStatus == .authorizedAlways,
              (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true else { return false }
        // 電池が少ないときは、訪問と大きな移動だけにする
        let d = UIDevice.current; d.isBatteryMonitoringEnabled = true
        return d.batteryState != .unplugged || d.batteryLevel < 0 || d.batteryLevel > 0.15
    }

    private func beginTrail(leftAt: Date) {
        guard !trailing, canTrail else { return }
        trailing = true; last = nil; saved = nil; anchor = nil
        // 止まっていた場所に、出た時刻も残す
        if !forced, let r = rest { append(["t": ms(leftAt), "lat": round5(r.coordinate.latitude), "lng": round5(r.coordinate.longitude), "acc": 50, "src": "leave"]) }
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        // 距離で間引く設定にすると、iOS は裏にいるアプリを眠らせてしまう。全部受け取って、follow で間引く
        manager.distanceFilter = kCLDistanceFilterNone
        manager.startUpdatingLocation()
        let begun = Date()
        clock = Timer.scheduledTimer(withTimeInterval: min(30, restAfter / 4), repeats: true) { [weak self] _ in
            guard let self, !self.forced else { return }
            if Date().timeIntervalSince(self.anchor?.timestamp ?? begun) > self.restAfter || !self.canTrail { self.endTrail() }
        }
    }

    private func endTrail() {
        guard trailing else { return }
        trailing = false; clock?.invalidate(); clock = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        // 着いた場所（止まり始めた時刻で）
        if let a = anchor, let l = last {
            append(["t": ms(a.timestamp), "lat": round5(l.coordinate.latitude), "lng": round5(l.coordinate.longitude), "acc": Int(l.horizontalAccuracy), "src": "stay", "until": max(ms(a.timestamp), ms(l.timestamp))])
            if enabled { setRest(l) }
        }
    }

    private func follow(_ l: CLLocation) {
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 65, abs(l.timestamp.timeIntervalSinceNow) < 60 else { return }
        last = l
        if mark { mark = false; append(["t": ms(l.timestamp), "lat": round5(l.coordinate.latitude), "lng": round5(l.coordinate.longitude), "acc": Int(l.horizontalAccuracy), "src": "start"]) } // 記録を始めた場所
        if let a = anchor { if l.distance(from: a) > restRadius { anchor = l } } else { anchor = l }
        // 電車や車のときは、少し間をあけて残す
        if let s = saved, l.distance(from: s) < (l.speed > 12 ? 80 : 20) { return }
        saved = l
        writeTrail(l)
    }

    // MARK: - iOS からの知らせ

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        var p: [String: Any] = ["lat": round5(visit.coordinate.latitude), "lng": round5(visit.coordinate.longitude), "acc": Int(visit.horizontalAccuracy), "src": "visit"]
        let arr = visit.arrivalDate, dep = visit.departureDate
        // a visit can be told twice: on arriving (no departure yet) and on leaving
        p["t"] = ms(arr == .distantPast ? Date() : arr)
        if dep != .distantFuture { p["until"] = ms(dep) }
        append(p)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        if region.identifier == restKey { beginTrail(leftAt: Date()) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if trailing { for l in locations { follow(l) }; return }
        let good = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy < 1500 }
        // アプリを開いただけのときも1回届く。止まっていた場所から離れたときだけ、道の記録を始める
        if let l = good.last, abs(l.timestamp.timeIntervalSinceNow) < 300 {
            if let r = rest {
                if l.distance(from: r) > max(leaveRadius, l.horizontalAccuracy) {
                    beginTrail(leftAt: l.timestamp.addingTimeInterval(-1))
                    if trailing { follow(l); return }
                }
            } else { setRest(l) }
        }
        for l in good {
            append(["t": ms(l.timestamp), "lat": round5(l.coordinate.latitude), "lng": round5(l.coordinate.longitude), "acc": Int(l.horizontalAccuracy), "src": "move"])
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func ms(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970 * 1000) }
    private func round5(_ x: Double) -> Double { (x * 100000).rounded() / 100000 }

    // MARK: - まだ渡していない記録

    private func file(_ name: String) -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return base.appendingPathComponent(name)
    }
    private var fileURL: URL? { file("hibi-bgloc.json") }
    private func read() -> [[String: Any]] {
        guard let u = fileURL, let d = try? Data(contentsOf: u), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return a
    }
    private func write(_ a: [[String: Any]]) {
        guard let u = fileURL, let d = try? JSONSerialization.data(withJSONObject: a) else { return }
        try? d.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func append(_ p: [String: Any]) {
        var a = read()
        a.append(p)
        if a.count > 3000 { a.removeFirst(a.count - 3000) }
        write(a)
    }
    func count() -> Int { read().count }
    func take() -> [[String: Any]] { let a = read(); write([]); return a }

    // 通った道は点が多いので、1行ずつ書き足す（時刻,緯度,経度）
    private var trailURL: URL? { file("hibi-trail.csv") }
    private func writeTrail(_ l: CLLocation) {
        guard let u = trailURL, let d = "\(ms(l.timestamp)),\(round5(l.coordinate.latitude)),\(round5(l.coordinate.longitude))\n".data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: u) {
            defer { try? h.close() }
            guard let end = try? h.seekToEnd(), end < 3_000_000 else { return } // 長いあいだ開いていないとき
            try? h.write(contentsOf: d)
        } else {
            try? d.write(to: u, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
    }
    func takeTrail() -> String {
        guard let u = trailURL, let s = try? String(contentsOf: u, encoding: .utf8) else { return "" }
        try? FileManager.default.removeItem(at: u)
        return s
    }
}

/// いまの場所を1回だけ取る
final class PlaceNow: NSObject, CLLocationManagerDelegate {
    private static var live: Set<PlaceNow> = []
    private let manager = CLLocationManager()
    private var done: ((CLLocation?, String) -> Void)?
    private var asked = false

    static func get(maxAge: TimeInterval, fine: Bool, _ done: @escaping (CLLocation?, String) -> Void) {
        let x = PlaceNow()
        x.done = done
        live.insert(x)
        x.manager.desiredAccuracy = fine ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyHundredMeters
        if let l = x.manager.location, l.horizontalAccuracy >= 0, -l.timestamp.timeIntervalSinceNow < maxAge { return x.finish(l, "") }
        x.manager.delegate = x // 許可の状態がすぐ届くので、そこから始める
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { x.finish(nil, "timeout") }
    }

    private func finish(_ l: CLLocation?, _ why: String) {
        guard let f = done else { return }
        done = nil; manager.delegate = nil; Self.live.remove(self); f(l, why)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: if !asked { asked = true; manager.requestLocation() }
        default: finish(nil, "denied")
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { if let l = locations.last { finish(l, "") } }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(nil, "unavailable") }
}
