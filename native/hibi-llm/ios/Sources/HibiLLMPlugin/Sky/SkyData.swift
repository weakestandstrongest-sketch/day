import CoreLocation
import Observation
import SwiftUI

// 天気（ホーム画面の「天気」・カレンダー右上の天気）。
// 予報は Open-Meteo（気象庁などの数値予報）、地図の雨雲・天気・積雪・衛星・台風と天気概況は気象庁。
// 送るのは、おおよその緯度・経度（小数3けた）だけ。

enum SkyNet {
    /// 試験のとき（起動の引数 -hibi.sky.base）：見本のデータの置き場所
    static let local: String? = UserDefaults.standard.string(forKey: "hibi.sky.base")

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 60 << 20, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("sky"))
        c.timeoutIntervalForRequest = 15
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }()

    static func jma(_ path: String) -> URL? { URL(string: (local ?? "https://www.jma.go.jp") + "/bosai/" + path) }

    static func meteo(_ q: [String: String]) -> URL? {
        var c = URLComponents(string: (local ?? "https://api.open-meteo.com") + "/v1/forecast")
        c?.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c?.url
    }

    static func data(_ u: URL?, fresh: Bool = true) async throws -> Data {
        guard let u else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.cachePolicy = fresh ? .reloadIgnoringLocalCacheData : .returnCacheDataElseLoad
        let (d, res) = try await session.data(for: r)
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    static func json(_ u: URL?) async throws -> Any { try JSONSerialization.jsonObject(with: try await data(u)) }
}

struct SkyPlace: Codable, Equatable, Identifiable {
    var name: String
    var lat: Double
    var lon: Double
    var here = false
    var id: String { here ? "here" : "\(name)|\(lat)|\(lon)" }
    var spot: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

struct SkyHour: Identifiable {
    let id: Int
    /// "2026-12-30T09:00"（その場所の時刻）
    let time: String
    let temp, feel, humid, dew, rain, chance, snow, depth, press, cloud, sight, wind, angle, gust, uv: Double
    let code: Int
    let day: Bool
    var hour: Int { Int(time.dropFirst(11).prefix(2)) ?? 0 }
    var date: String { String(time.prefix(10)) }
    var snowy: Bool { snow > 0 || (71...77).contains(code) || code == 85 || code == 86 }
}

struct SkyDay: Identifiable {
    let id: Int
    let date: String
    let high, low, rain, chance: Double
    let code: Int
    /// 日の出・日の入り（時。0〜24）
    let rise, set: Double
    let hours: [SkyHour]
    var highAt: Int { hours.max { $0.temp < $1.temp }?.hour ?? 13 }
    var lowAt: Int { hours.min { $0.temp < $1.temp }?.hour ?? 5 }

    /// なめらかに読む（時は 0〜23 の小数）
    func at(_ h: Double, _ k: KeyPath<SkyHour, Double>) -> Double {
        guard let last = hours.indices.last else { return 0 }
        let x = min(max(0, h), Double(last)), i = Int(x), f = x - Double(i)
        let a = hours[i][keyPath: k]
        return i < last ? a + (hours[i + 1][keyPath: k] - a) * f : a
    }

    func near(_ h: Double) -> SkyHour? { hours.isEmpty ? nil : hours[min(max(0, Int(h.rounded())), hours.count - 1)] }

    /// 線に使う、少しならした気温
    func smooth(_ i: Int) -> Double {
        var v = 0.0, w = 0.0
        for j in -2...2 where hours.indices.contains(i + j) { let g = Double(3 - abs(j)); v += hours[i + j].temp * g; w += g }
        return w > 0 ? v / w : 0
    }
}

struct SkyForecast {
    let days: [SkyDay]
    /// きのう（差を出すため）
    let past: SkyDay?
    let offset: Int
    var hours: [SkyHour] { days.flatMap(\.hours) }

    init?(_ any: Any) {
        guard let o = any as? [String: Any], let H = o["hourly"] as? [String: Any], let D = o["daily"] as? [String: Any],
              let times = H["time"] as? [String], let dates = D["time"] as? [String] else { return nil }
        offset = (o["utc_offset_seconds"] as? NSNumber)?.intValue ?? 32400
        func col(_ s: [String: Any], _ k: String) -> [Double?] { (s[k] as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } ?? [] }
        let names = ["temperature_2m", "apparent_temperature", "relative_humidity_2m", "dew_point_2m", "precipitation", "precipitation_probability", "snowfall", "snow_depth", "pressure_msl", "cloud_cover", "visibility", "wind_speed_10m", "wind_direction_10m", "wind_gusts_10m", "uv_index", "weather_code", "is_day"]
        let c = names.map { col(H, $0) }
        func v(_ k: Int, _ i: Int) -> Double { c[k].indices.contains(i) ? c[k][i] ?? 0 : 0 }
        var all: [SkyHour] = []
        for i in times.indices where c[0].indices.contains(i) && c[0][i] != nil {
            all.append(SkyHour(id: i, time: times[i], temp: v(0, i), feel: v(1, i), humid: v(2, i), dew: v(3, i), rain: v(4, i), chance: v(5, i), snow: v(6, i), depth: v(7, i), press: v(8, i), cloud: v(9, i), sight: v(10, i), wind: v(11, i), angle: v(12, i), gust: v(13, i), uv: v(14, i), code: Int(v(15, i)), day: v(16, i) > 0))
        }
        let by = Dictionary(grouping: all, by: \.date)
        let hi = col(D, "temperature_2m_max"), lo = col(D, "temperature_2m_min"), rn = col(D, "precipitation_sum"), pr = col(D, "precipitation_probability_max"), cd = col(D, "weather_code")
        let up = D["sunrise"] as? [Any] ?? [], down = D["sunset"] as? [Any] ?? []
        func clock(_ a: [Any], _ i: Int, _ or: Double) -> Double {
            guard a.indices.contains(i), let s = a[i] as? String, s.count >= 16, let h = Double(s.dropFirst(11).prefix(2)), let m = Double(s.dropFirst(14).prefix(2)) else { return or }
            return h + m / 60
        }
        func n(_ a: [Double?], _ i: Int) -> Double? { a.indices.contains(i) ? a[i] : nil }
        let zone = TimeZone(secondsFromGMT: offset) ?? .current
        let today = SkyClock.date(Date(), zone)
        var out: [SkyDay] = [], before: SkyDay?
        for (i, d) in dates.enumerated() {
            guard let hs = by[d], hs.count > 1 else { continue }
            let day = SkyDay(id: i, date: d, high: n(hi, i) ?? hs.map(\.temp).max() ?? 0, low: n(lo, i) ?? hs.map(\.temp).min() ?? 0, rain: n(rn, i) ?? 0, chance: n(pr, i) ?? 0, code: Int(n(cd, i) ?? 0), rise: clock(up, i, 6), set: clock(down, i, 18), hours: hs)
            if d < today { before = day } else { out.append(day) }
        }
        guard !out.isEmpty else { return nil }
        days = out
        past = before
    }
}

enum SkyClock {
    static func parts(_ d: Date, _ z: TimeZone) -> DateComponents { var c = Calendar(identifier: .gregorian); c.timeZone = z; return c.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d) }
    static func date(_ d: Date, _ z: TimeZone) -> String { let p = parts(d, z); return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0) }
    static let week = ["日", "月", "火", "水", "木", "金", "土"]
    /// "2026-12-31" → (31, "木", 曜日 0〜6)
    static func split(_ s: String) -> (Int, Int, String, Int) {
        let n = s.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3 else { return (0, 0, "", 0) }
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
        let d = c.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) ?? Date(), w = c.component(.weekday, from: d) - 1
        return (n[1], n[2], week[w], w)
    }
    static func hm(_ h: Double) -> String { let m = Int((h * 60).rounded()); return String(format: "%d:%02d", m / 60, m % 60) }
}

/// 天気の番号（WMO）→ ことば・記号
enum SkyWord {
    static func name(_ c: Int) -> String {
        switch c {
        case 0, 1: "晴れ"
        case 2: "晴れ時々くもり"
        case 3: "くもり"
        case 45, 48: "霧"
        case 51...55: "霧雨"
        case 56, 57, 66, 67: "みぞれ"
        case 61, 80: "弱い雨"
        case 63, 81: "雨"
        case 65, 82: "強い雨"
        case 71, 85: "弱い雪"
        case 73, 77: "雪"
        case 75, 86: "強い雪"
        case 95...99: "雷雨"
        default: "くもり"
        }
    }
    static func icon(_ c: Int, day: Bool = true) -> String {
        switch c {
        case 0, 1: day ? "sun.max.fill" : "moon.stars.fill"
        case 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...55: "cloud.drizzle.fill"
        case 56, 57, 66, 67: "cloud.sleet.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 61, 63, 80, 81: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
    static let dirs = ["北", "北北東", "北東", "東北東", "東", "東南東", "南東", "南南東", "南", "南南西", "南西", "西南西", "西", "西北西", "北西", "北北西"]
    static func dir(_ d: Double) -> String { dirs[((Int((d / 22.5).rounded()) % 16) + 16) % 16] }
}

/// 端末に覚えておくもの：場所の一覧と、選んでいる場所
private struct SkySaved: Codable { var places: [SkyPlace]; var here: SkyPlace?; var picked: String }

@MainActor @Observable
final class SkyModel: NSObject, CLLocationManagerDelegate {
    enum Tab: String, CaseIterable { case today, map, week, news }

    var tab: Tab = .today { didSet { if tab == .map { mapSeen = true }; if tab == .news { newsSeen = true; Task { await fetchNews() } } } }
    private(set) var mapSeen = false
    private(set) var newsSeen = false
    let news = SkyNews()
    /// 予報の番号（都道府県）と、市区町村の名前。日本の外では空
    private(set) var office = ""
    @ObservationIgnored private var city = ""
    @ObservationIgnored private var found = ""
    var places: [SkyPlace] = []
    var here: SkyPlace?
    var place: SkyPlace?
    var cast: SkyForecast?
    /// 見ている日（0＝今日）と時刻
    var day = 0
    var hour = 12.0
    /// くわしい板を引き上げている
    var raised = false
    var picking = false
    var brief = ""
    var briefFrom = ""
    var trouble: String?
    var loading = false
    var denied = false
    private(set) var visible = false
    /// ひび手帳へ知らせる（カレンダー右上の天気も同じ場所にする）
    @ObservationIgnored var told: ((SkyPlace) -> Void)?
    @ObservationIgnored var close: (() -> Void)?
    /// 3つのボタンがないところから開いた：自分で閉じるボタンを出す
    var alone = false
    let maps = SkyMaps()
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var got: (String, Date)?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var asked: Date?
    private static let key = "hibi.sky"

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode(SkySaved.self, from: d) {
            places = s.places
            here = s.here
            place = ([s.here].compactMap { $0 } + s.places).first { $0.id == s.picked } ?? s.here ?? s.places.first
        }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        toNow()
    }

    /// ひび手帳が覚えている場所（初めて開いたときに、すぐ出すため）
    func seed(_ p: SkyPlace) { if here == nil { here = p; if place == nil { place = p } } }

    private func save() {
        if let d = try? JSONEncoder().encode(SkySaved(places: places, here: here, picked: place?.id ?? "here")) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    var today: SkyDay? { cast?.days.first }
    var shown: SkyDay? { guard let d = cast?.days, !d.isEmpty else { return nil }; return d[min(max(0, day), d.count - 1)] }
    var zone: TimeZone { TimeZone(secondsFromGMT: cast?.offset ?? 32400) ?? .current }
    var nowHour: Double { let p = SkyClock.parts(Date(), zone); return Double(p.hour ?? 12) + Double(p.minute ?? 0) / 60 }
    func toNow() { day = 0; hour = min(23, nowHour) }

    func show(_ on: Bool) {
        visible = on
        maps.awake = on && tab == .map
        guard on else { maps.playing = false; return }
        if let got, Date().timeIntervalSince(got.1) > 1800 { toNow() }
        if place == nil || place?.here == true { locate() }
        load()
        if tab == .news { Task { await fetchNews() } }
    }

    func locate() {
        if SkyNet.local != nil { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: denied = true
        default:
            denied = false
            if let asked, Date().timeIntervalSince(asked) < 120 { return }
            asked = Date()
            manager.requestLocation()
        }
    }

    func pick(_ p: SkyPlace) {
        if p.here { asked = nil }
        guard p.id != place?.id else { return }
        place = p
        cast = nil
        brief = ""
        office = ""; city = ""; found = ""
        toNow()
        save()
        maps.center = p.spot
        load()
        if p.here { locate() }
    }

    func add(_ p: SkyPlace) { if !places.contains(where: { $0.id == p.id }) { places.append(p) }; pick(p); save() }
    func remove(_ p: SkyPlace) { places.removeAll { $0.id == p.id }; if place?.id == p.id { if let n = here ?? places.first { pick(n) } else { place = nil; cast = nil } }; save() }

    func load(force: Bool = false) {
        guard let p = place else { return }
        let k = "\(p.lat),\(p.lon)"
        if !force, cast != nil, let got, got.0 == k, Date().timeIntervalSince(got.1) < 900 { return }
        job?.cancel()
        loading = true
        trouble = nil
        job = Task {
            do {
                let q = ["latitude": String(format: "%.3f", p.lat), "longitude": String(format: "%.3f", p.lon), "timezone": "auto", "wind_speed_unit": "ms", "forecast_days": "10", "past_days": "1",
                         "hourly": "temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,precipitation,precipitation_probability,snowfall,snow_depth,weather_code,pressure_msl,cloud_cover,visibility,wind_speed_10m,wind_direction_10m,wind_gusts_10m,uv_index,is_day",
                         "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,sunrise,sunset"]
                let o = try await SkyNet.json(SkyNet.meteo(q))
                try Task.checkCancellation()
                guard let f = SkyForecast(o) else { throw URLError(.cannotParseResponse) }
                let first = cast == nil
                withAnimation(.easeOut(duration: 0.35)) { cast = f }
                got = (k, Date())
                if first { toNow() }
                loading = false
                await tellBrief(p)
                if newsSeen { await fetchNews() }
            } catch {
                if Task.isCancelled { return }
                loading = false
                trouble = (error as? URLError)?.code == .notConnectedToInternet ? "インターネットにつながっていません" : "天気を読み込めませんでした"
            }
        }
    }

    /// 場所の都道府県と市区町村を調べる（場所が変わったときだけ）
    private func find(_ p: SkyPlace) async {
        guard found != p.id + "\(p.lat)" else { return }
        var o = SkyNet.local != nil ? "130000" : "", c = SkyNet.local != nil ? "千代田区" : ""
        if o.isEmpty {
            guard let m = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: p.lat, longitude: p.lon), preferredLocale: Locale(identifier: "ja_JP")).first else { return }
            if m.isoCountryCode == "JP" { o = SkyOffice.code(m.administrativeArea ?? "", p); c = m.locality ?? "" }
        }
        guard place?.id == p.id else { return }
        office = o; city = c; found = p.id + "\(p.lat)"
    }

    func fetchNews(force: Bool = false) async {
        guard let p = place else { return }
        await find(p)
        await news.load(office: office, city: city, force: force)
    }

    /// 気象庁の天気概況（都道府県ごと）。日本の外・見つからないときは出さない
    private func tellBrief(_ p: SkyPlace) async {
        await find(p)
        let code = office
        guard !code.isEmpty, let o = try? await SkyNet.json(SkyNet.jma("forecast/data/overview_forecast/\(SkyOffice.brief(code)).json")) as? [String: Any], place?.id == p.id else { return }
        brief = [o["headlineText"], o["text"]].compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n").replacingOccurrences(of: "\n　", with: "\n")
        let at = (o["reportDatetime"] as? String).map { String($0.dropFirst(11).prefix(5)) } ?? ""
        briefFrom = [(o["publishingOffice"] as? String) ?? "気象庁", at.isEmpty ? "" : "\(at) 発表"].filter { !$0.isEmpty }.joined(separator: "　")
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated { if visible, place == nil || place?.here == true, manager.authorizationStatus != .notDetermined { locate() } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let c = l.last else { return }
        MainActor.assumeIsolated {
            if let h = here, !h.name.isEmpty, CLLocation(latitude: h.lat, longitude: h.lon).distance(from: c) < 900 { return }
            Task {
                let m = try? await CLGeocoder().reverseGeocodeLocation(c, preferredLocale: Locale(identifier: "ja_JP")).first
                let name = [m?.locality, m?.administrativeArea].compactMap { $0 }.first ?? "現在地"
                let p = SkyPlace(name: name, lat: (c.coordinate.latitude * 1000).rounded() / 1000, lon: (c.coordinate.longitude * 1000).rounded() / 1000, here: true)
                here = p
                told?(p)
                if place == nil || place?.here == true { place = p; save(); maps.center = p.spot; load(force: true) } else { save() }
            }
        }
    }

    /// 「戻る」：1つ戻れたら true
    func back() -> Bool {
        if news.picked != nil { news.picked = nil; return true }
        if picking { picking = false; return true }
        if raised { withAnimation(SkyLook.spring) { raised = false }; return true }
        if tab != .today { withAnimation(SkyLook.spring) { tab = .today }; return true }
        return false
    }
}

/// 都道府県 → 気象庁の予報の番号
enum SkyOffice {
    static let list: [(String, String)] = [("青森", "020000"), ("岩手", "030000"), ("宮城", "040000"), ("秋田", "050000"), ("山形", "060000"), ("福島", "070000"), ("茨城", "080000"), ("栃木", "090000"), ("群馬", "100000"), ("埼玉", "110000"), ("千葉", "120000"), ("東京", "130000"), ("神奈川", "140000"), ("新潟", "150000"), ("富山", "160000"), ("石川", "170000"), ("福井", "180000"), ("山梨", "190000"), ("長野", "200000"), ("岐阜", "210000"), ("静岡", "220000"), ("愛知", "230000"), ("三重", "240000"), ("滋賀", "250000"), ("京都", "260000"), ("大阪", "270000"), ("兵庫", "280000"), ("奈良", "290000"), ("和歌山", "300000"), ("鳥取", "310000"), ("島根", "320000"), ("岡山", "330000"), ("広島", "340000"), ("山口", "350000"), ("徳島", "360000"), ("香川", "370000"), ("愛媛", "380000"), ("高知", "390000"), ("福岡", "400000"), ("佐賀", "410000"), ("長崎", "420000"), ("熊本", "430000"), ("大分", "440000"), ("宮崎", "450000"), ("鹿児島", "460100")]
    /// 北海道と沖縄は広いので、近いところを選ぶ
    private static let wide: [(String, Double, Double)] = [("011000", 45.4, 141.7), ("012000", 43.8, 142.4), ("013000", 44.0, 144.3), ("014030", 42.9, 143.2), ("014100", 43.0, 144.4), ("015000", 42.3, 141.0), ("016000", 43.1, 141.3), ("017000", 41.8, 140.7), ("471000", 26.2, 127.7), ("472000", 25.8, 131.2), ("473000", 24.8, 125.3), ("474000", 24.3, 124.2)]
    /// 天気概況は、となりとまとめて出しているところがある
    static func brief(_ c: String) -> String { c == "014030" ? "014100" : c == "460040" ? "460100" : c }
    static func code(_ pref: String, _ p: SkyPlace) -> String {
        if pref.contains("北海道") || pref.contains("沖縄") {
            return wide.min { hypot($0.1 - p.lat, ($0.2 - p.lon) * 0.8) < hypot($1.1 - p.lat, ($1.2 - p.lon) * 0.8) }?.0 ?? ""
        }
        if pref.contains("鹿児島"), p.lat < 29.2 { return "460040" }
        return list.first { pref.contains($0.0) }?.1 ?? ""
    }
}
