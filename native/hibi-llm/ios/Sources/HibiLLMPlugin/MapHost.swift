import CoreLocation
import MapKit
import UIKit

/// 地図アプリ（map/）の iPhone 側：いまいる所・場所をさがす・場所の名前・ミュージックの操作。
/// 地図の絵と記録の置き場所はページ側。ここは聞かれたことに答えるだけで、何も残さない。
@MainActor
final class MapHost: NSObject {
    static let shared = MapHost()
    var tell: ([String: Any]) -> Void = { _ in }

    private let feet = MapFeet()
    private var searching: MKLocalSearch?
    private var ticker: Timer?
    private var lastMusic = ""
    private var found: [MuItem] = [], lists: [MuItem] = []

    func run(_ m: [String: Any]) async -> [String: Any] {
        let n = (m["i"] as? NSNumber)?.intValue ?? -1
        switch m["do"] as? String ?? "" {
        case "on":
            feet.tell = { [weak self] d in self?.tell(d) }
            feet.start(ask: m["ask"] as? Bool ?? false)
            _ = MuHost.ready()
            lastMusic = ""; beat()
            if ticker == nil { ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } } }
            return ["auth": PlaceRecorder.shared.authName(), "rec": PlaceRecorder.shared.forced]
        case "off":
            feet.stop(); ticker?.invalidate(); ticker = nil; searching?.cancel()
            return [:]
        case "rec":
            let ok = PlaceRecorder.shared.force(m["on"] as? Bool ?? false)
            return ["ok": ok, "rec": PlaceRecorder.shared.forced, "auth": PlaceRecorder.shared.authName()]
        case "find": return ["list": await find(m["q"] as? String ?? "", at: Self.point(m))]
        case "near": return await near(Self.point(m))
        case "mu": return music()
        case "muToggle": MuHost.ready().toggle(); beat(); return music()
        case "muNext": MuHost.ready().next(); beat(); return music()
        case "muPrev": MuHost.ready().previous(); beat(); return music()
        case "muSeek": MuHost.ready().seek((m["t"] as? NSNumber)?.doubleValue ?? 0); return music()
        case "muLike": let p = MuHost.ready(); if let c = p.current { p.toggleFavorite(c) }; beat(); return music()
        case "muQueue":
            let p = MuHost.ready(), from = max(0, p.index - 2)
            return ["from": from, "index": p.index, "list": p.queue.dropFirst(from).prefix(60).map { Self.row($0.item) }]
        case "muJump": let p = MuHost.ready(); if n == p.index { p.toggle() } else { p.jump(to: n) }; beat(); return music()
        case "muLib": return await library()
        case "muLiked":
            let p = MuHost.ready(), own = p.favorites.filter { $0.kind == "song" }
            if p.signedIn { p.play(list: MuItem(kind: "playlist", id: "VLLM", title: "高く評価した曲", playlist: "LM")) } else if !own.isEmpty { p.play(own, source: "高く評価した曲") } else { return ["err": "♡ を押した曲が、ここに入ります"] }
            return music()
        case "muHistory": let p = MuHost.ready(); if !p.history.isEmpty { p.play(p.history, source: "履歴") }; return music()
        case "muList": if lists.indices.contains(n) { MuHost.ready().play(list: lists[n]) }; return music()
        case "muFind":
            let p = MuHost.ready(), q = (m["q"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { return ["words": p.searches] }
            p.remember(q)
            do {
                let page = try await p.search(q)
                found = Array(page.shelves.flatMap(\.items).compactMap { $0.kind == "song" ? $0 : $0.ready }.prefix(40))
                return ["list": found.map(Self.row)]
            } catch { return ["err": "つながりませんでした"] }
        case "muPlay":
            guard found.indices.contains(n) else { return music() }
            if found[n].kind == "song" { MuHost.ready().play(found[n], source: "検索") } else { MuHost.ready().play(list: found[n]) }
            return music()
        case "muArt": return await cover(m["url"] as? String ?? "")
        default: return [:]
        }
    }

    private static func point(_ m: [String: Any]) -> CLLocationCoordinate2D? {
        guard let a = (m["lat"] as? NSNumber)?.doubleValue, let o = (m["lng"] as? NSNumber)?.doubleValue else { return nil }
        let c = CLLocationCoordinate2D(latitude: a, longitude: o)
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }

    // MARK: - 場所

    /// 言葉で場所をさがす（言葉と、地図に見えているあたりだけを Apple に送る）
    private func find(_ q: String, at c: CLLocationCoordinate2D?) async -> [[String: Any]] {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        searching?.cancel()
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        if let c { r.region = MKCoordinateRegion(center: c, latitudinalMeters: 30000, longitudinalMeters: 30000) }
        let s = MKLocalSearch(request: r)
        searching = s
        guard let res = try? await s.start() else { return [] }
        return res.mapItems.prefix(12).map { i in
            let p = i.placemark
            return ["n": i.name ?? "", "a": Self.address(p), "lat": p.coordinate.latitude, "lng": p.coordinate.longitude, "k": Self.sticker(i.pointOfInterestCategory)]
        }
    }

    /// その場所の名前（店や施設があればその名前、なければ町の名前）
    private func near(_ c: CLLocationCoordinate2D?) async -> [String: Any] {
        guard let c else { return [:] }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let p = try? await CLGeocoder().reverseGeocodeLocation(here).first
        var o: [String: Any] = ["a": p.map(Self.address) ?? "", "town": [p?.subLocality, p?.locality].compactMap { $0 }.first ?? ""]
        if let spot = p?.areasOfInterest?.first { o["n"] = spot }
        let items = (try? await MKLocalSearch(request: MKLocalPointsOfInterestRequest(center: c, radius: 45)).start())?.mapItems ?? []
        func d(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: here) ?? .infinity }
        if let i = items.min(by: { d($0) < d($1) }), d(i) < 45, let n = i.name { o["n"] = n; o["k"] = Self.sticker(i.pointOfInterestCategory) }
        return o
    }

    private static func address(_ p: CLPlacemark) -> String {
        let sub = p.subLocality ?? "", road = p.thoroughfare ?? "", town = road.hasPrefix(sub) ? road : sub.hasPrefix(road) ? sub : sub + road
        return [p.locality, town, p.subThoroughfare].compactMap { $0 }.reduce(into: [String]()) { if !$1.isEmpty, $0.last != $1 { $0.append($1) } }.joined()
    }

    private static func sticker(_ c: MKPointOfInterestCategory?) -> String {
        guard let c else { return "note" }
        switch c {
        case .cafe, .bakery: return "cup"
        case .restaurant, .foodMarket, .winery, .brewery: return "food"
        case .library, .school, .university, .museum: return "book"
        case .store: return "bag"
        case .publicTransport, .airport: return "train"
        case .park, .nationalPark, .beach, .campground, .zoo: return "tree"
        default: return "note"
        }
    }

    // MARK: - ミュージック

    private static func row(_ i: MuItem) -> [String: Any] { ["n": i.title, "a": i.line, "art": i.art(120)?.absoluteString ?? "", "k": i.kind] }

    private func music() -> [String: Any] {
        let p = MuHost.ready()
        guard let c = p.current else { return ["on": false] }
        return ["on": true, "id": c.id, "n": c.title, "a": c.artist, "art": c.art(300)?.absoluteString ?? "", "playing": p.playing, "waiting": p.waiting && p.playing,
                "pos": p.time(at: Date()), "dur": p.duration > 0 ? p.duration : c.dur, "like": p.isFavorite(c), "index": p.index, "count": p.queue.count]
    }

    /// 曲・再生・♡・曲の並びが変わったときと、鳴っているあいだ5秒ごとに知らせる
    private var beats = 0
    private func beat() {
        let m = music(), s = ["id", "playing", "waiting", "like", "index", "count", "art"].map { "\(m[$0] ?? "")" }.joined(separator: "|")
        beats += 1
        guard s != lastMusic || (m["playing"] as? Bool == true && beats % 10 == 0) else { return }
        lastMusic = s
        tell(["t": "music", "m": m])
    }

    private func library() async -> [String: Any] {
        let p = MuHost.ready()
        if !p.signedIn { try? await p.engine.open() } // ログインしているかは、ページを開くとわかる
        var seen = Set<String>()
        if p.signedIn, let page = try? await p.page("FEmusic_liked_playlists") {
            lists = page.shelves.flatMap(\.items).compactMap { i in
                guard i.id != "VLLM", let r = i.ready, seen.insert(r.id).inserted else { return nil }
                return r
            }
        }
        return ["signed": p.signedIn, "history": p.history.count, "liked": p.favorites.filter { $0.kind == "song" }.count, "list": p.signedIn ? lists.map(Self.row) : []]
    }

    /// ジャケットの色を読むために、小さな絵をページへ渡す（いまの曲の絵だけ）
    private func cover(_ url: String) async -> [String: Any] {
        guard let u = URL(string: url), u.scheme == "https", let (d, _) = try? await URLSession.shared.data(from: u), d.count < 3_000_000,
              let i = UIImage(data: d), let j = i.preparingThumbnail(of: CGSize(width: 300, height: 300)) ?? Optional(i), let o = j.jpegData(compressionQuality: 0.86) else { return [:] }
        return ["data": "data:image/jpeg;base64," + o.base64EncodedString()]
    }
}

/// いまいる所と向き（地図を開いているあいだだけ）
private final class MapFeet: NSObject, CLLocationManagerDelegate {
    var tell: ([String: Any]) -> Void = { _ in }
    private let manager = CLLocationManager()
    private var on = false, ask = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 3
        manager.headingFilter = 6
    }

    func start(ask: Bool) {
        on = true; self.ask = ask
        go()
    }
    func stop() {
        on = false
        manager.stopUpdatingLocation(); manager.stopUpdatingHeading()
    }
    private func go() {
        guard on else { return }
        switch manager.authorizationStatus {
        case .notDetermined: if ask { ask = false; manager.requestWhenInUseAuthorization() } else { tell(["t": "auth", "auth": "notDetermined"]) }
        case .authorizedAlways, .authorizedWhenInUse:
            tell(["t": "auth", "auth": "ok"])
            if let l = manager.location { told(l) }
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        default: tell(["t": "auth", "auth": "denied"])
        }
    }
    private func told(_ l: CLLocation) {
        guard l.horizontalAccuracy >= 0 else { return }
        tell(["t": "loc", "lat": l.coordinate.latitude, "lng": l.coordinate.longitude, "acc": l.horizontalAccuracy, "speed": l.speed, "course": l.course, "age": -l.timestamp.timeIntervalSinceNow])
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { go() }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { if on, let l = locations.last { told(l) } }
    func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) { if on, h.headingAccuracy >= 0 { tell(["t": "head", "deg": h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading]) } }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
