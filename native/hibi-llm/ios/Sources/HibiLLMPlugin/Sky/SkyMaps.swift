import MapKit
import Observation
import SwiftUI
import ImageIO
import UIKit

/// 地図に重ねるもの
enum SkyLayer: String, CaseIterable, Identifiable {
    case cloud, pixel, mixed, wind, snow, space, storm
    var id: String { rawValue }
    var name: String {
        switch self {
        case .cloud: "雨雲"
        case .pixel: "ピクセル天気"
        case .mixed: "雨/雪"
        case .wind: "風"
        case .snow: "積雪"
        case .space: "衛星"
        case .storm: "台風"
        }
    }
    var symbol: String {
        switch self {
        case .cloud: "cloud.rain.fill"
        case .pixel: "square.grid.2x2.fill"
        case .mixed: "cloud.sleet.fill"
        case .wind: "wind"
        case .snow: "snowflake"
        case .space: "globe.asia.australia.fill"
        case .storm: "hurricane"
        }
    }
    /// 初めて出すときの、見える広さ（たての度数）
    var span: Double {
        switch self {
        case .cloud: 2.6
        case .pixel, .mixed: 5
        case .wind, .snow: 8
        case .space: 18
        case .storm: 26
        }
    }
    /// 色の目盛り：（小さい見出し, [色], 左の字, 右の字）
    var legend: [(String, [UInt32], String, String)] {
        switch self {
        case .cloud: [("mm/h", [0x9FD0FF, 0x6DB7FF, 0x3F93FF, 0x2A5CF0, 0xFFE07A, 0xFFAB4A, 0xFF5E4A, 0xD0408F], "1", "80")]
        case .pixel: [("晴れ", [0xFFB648], "", ""), ("くもり", [0x98A2AE], "", ""), ("雨", [0x3F7BFF], "", ""), ("雨か雪", [0x63D8D0], "", ""), ("雪", [0xF4F0FF], "", "")]
        case .mixed: [("雨", [0x9FD0FF, 0x3F93FF, 0x2A5CF0], "弱", "強"), ("みぞれ", [0xA8F0E6, 0x4FD6C8, 0x1FA79B], "弱", "強"), ("雪", [0xF3ECFF, 0xD2B8FF, 0x9A6BF0], "弱", "強")]
        case .wind: [("m/s", [0x4A7FB5, 0x46C2B4, 0xF2D66B, 0xF58B4C, 0xD84C8A], "0", "20")]
        case .snow: [("cm", [0xDDE6F2, 0xB9D2F5, 0x86B0F2, 0x5B7FE8, 0x7A5BE0, 0xA44FD6, 0xE05BC0], "5", "200")]
        case .space, .storm: []
        }
    }
    var source: String { self == .wind ? "Open-Meteo" : "気象庁" }
}

/// ある時刻の絵：タイルの場所
struct SkyFrame: Equatable {
    let at: Date
    /// これから先（予想）か
    let ahead: Bool
    /// "jmatile/data/nowc/…/surf/hrpns" のように、/z/x/y の手前まで。風では空
    let path: String
    /// 雨/雪を分けるための、気温のタイル
    var cold: String = ""
    var weather: String = ""
}

@MainActor @Observable
final class SkyMaps {
    var layer: SkyLayer = .cloud { didSet { if layer != oldValue { playing = false; Task { await load() } } } }
    private(set) var frames: [SkyLayer: [SkyFrame]] = [:]
    var index: [SkyLayer: Int] = [:]
    private(set) var now: [SkyLayer: Int] = [:]
    private(set) var trouble = false
    private(set) var busy = false
    var playing = false { didSet { if playing != oldValue { tick() } } }
    /// 見えている（地図の画面が出ている）
    var awake = false { didSet { if awake != oldValue, awake { Task { await load() } } } }
    var center: CLLocationCoordinate2D? { didSet { moves += 1 } }
    /// 場所が変わった・「現在地へ」を押した
    private(set) var moves = 0
    private(set) var storms: [SkyStorm] = []
    private(set) var stormSeen = false
    private(set) var gusts: SkyGusts?
    @ObservationIgnored private var got: [SkyLayer: Date] = [:]
    @ObservationIgnored private var player: Task<Void, Never>?
    /// いま出している絵の読み込みが終わったか（地図の側が教える）
    @ObservationIgnored var settled = true

    var list: [SkyFrame] { frames[layer] ?? [] }
    var spot: Int { min(max(0, index[layer] ?? 0), max(0, list.count - 1)) }
    var frame: SkyFrame? { list.isEmpty ? nil : list[spot] }

    func recenter() { moves += 1 }

    /// 選んだ時刻に、いちばん近い絵へ（「今日」で選んだ時刻のまま、地図へ）
    func jump(to d: Date) {
        guard !list.isEmpty else { return }
        index[layer] = list.indices.min { abs(list[$0].at.timeIntervalSince(d)) < abs(list[$1].at.timeIntervalSince(d)) }
    }

    private func tick() {
        player?.cancel()
        guard playing else { return }
        player = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(layer == .cloud ? 420 : 650))
                for _ in 0..<30 where !settled && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) } // 絵がそろってから次へ
                guard !Task.isCancelled, list.count > 1 else { return }
                index[layer] = (spot + 1) % list.count
            }
        }
    }

    func load(force: Bool = false) async {
        let l = layer
        if !force, frames[l] != nil || (l == .storm && stormSeen), let g = got[l], Date().timeIntervalSince(g) < (l == .wind ? 7200 : 240) { return }
        busy = true
        defer { busy = false }
        do {
            var f: [SkyFrame] = []
            switch l {
            case .cloud: f = try await cloud()
            case .pixel: f = try await pixel()
            case .mixed: f = try await mixed()
            case .snow: f = try await snow()
            case .space: f = try await space(48)
            case .wind: f = try await wind()
            case .storm: storms = try await SkyStorm.fetch(); stormSeen = true; f = (try? await space(1)) ?? []
            }
            trouble = f.isEmpty && l != .storm
            guard !f.isEmpty else { got[l] = Date(); return }
            // 読み直したとき、見ていた時刻のままにする（「現在」を見ていたら、新しい「現在」へ）
            let old = frames[l].flatMap { o in index[l].flatMap { o.indices.contains($0) ? o[$0].at : nil } }, atNow = index[l] == now[l]
            let n = f.lastIndex { !$0.ahead } ?? 0
            frames[l] = f
            now[l] = n
            if let old, !atNow { index[l] = f.indices.min { abs(f[$0].at.timeIntervalSince(old)) < abs(f[$1].at.timeIntervalSince(old)) } } else { index[l] = n }
            got[l] = Date()
        } catch { trouble = frames[l] == nil }
    }

    // MARK: 気象庁の「いま、どの時刻の絵があるか」

    private struct Slot { let base, valid, member: String; let has: Set<String>; let at: Date }

    private static func stamp(_ s: String) -> Date? {
        let n = Array(s).compactMap { $0.wholeNumberValue }
        guard n.count >= 12 else { return nil }
        func v(_ a: Int, _ c: Int) -> Int { n[a..<(a + c)].reduce(0) { $0 * 10 + $1 } }
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
        return c.date(from: DateComponents(year: v(0, 4), month: v(4, 2), day: v(6, 2), hour: v(8, 2), minute: v(10, 2)))
    }

    private static func slots(_ path: String) async throws -> [Slot] {
        guard let a = try await SkyNet.json(SkyNet.jma(path)) as? [[String: Any]] else { return [] }
        return a.compactMap { o in
            guard let b = o["basetime"] as? String, let v = o["validtime"] as? String, let t = stamp(v), b.allSatisfy(\.isNumber), v.allSatisfy(\.isNumber) else { return nil }
            let m = o["member"] as? String ?? "none"
            return Slot(base: b, valid: v, member: m.allSatisfy(\.isLetter) ? m : "none", has: Set(o["elements"] as? [String] ?? []), at: t)
        }.sorted { $0.at < $1.at }
    }

    /// 1時間前〜1時間先は5分ごと、その先15時間までは1時間ごと
    private func cloud() async throws -> [SkyFrame] {
        async let a = Self.slots("jmatile/data/nowc/targetTimes_N1.json")
        async let b = Self.slots("jmatile/data/nowc/targetTimes_N2.json")
        async let c = Self.slots("jmatile/data/rasrf/targetTimes.json")
        let past = try await a.filter { $0.has.contains("hrpns") }.suffix(13)
        let soon = ((try? await b) ?? []).filter { s in s.has.contains("hrpns") && s.at > (past.last?.at ?? .distantPast) }
        let edge = soon.last?.at ?? past.last?.at ?? Date()
        func f(_ s: Slot, _ ahead: Bool) -> SkyFrame { SkyFrame(at: s.at, ahead: ahead, path: "jmatile/data/nowc/\(s.base)/none/\(s.valid)/surf/hrpns") }
        return past.map { f($0, false) } + soon.map { f($0, true) } + Self.later((try? await c) ?? []).filter { $0.at > edge }.map { SkyFrame(at: $0.at, ahead: true, path: "jmatile/data/rasrf/\($0.base)/\($0.member)/\($0.valid)/surf/rasrf") }
    }

    /// これから15時間の雨：6時間先までは10分ごとの速報（immed）、その先は1時間ごとの発表（none）。どちらも、いちばん新しいもの
    private static func later(_ all: [Slot]) -> [Slot] {
        func top(_ m: String) -> [Slot] {
            let r = all.filter { $0.has.contains("rasrf") && $0.member == m && $0.valid > $0.base }, b = r.map(\.base).max()
            return r.filter { $0.base == b }
        }
        let soon = top("immed"), far = top("none")
        return soon + far.filter { $0.at.timeIntervalSince(soon.last?.at ?? .distantPast) > 1200 }
    }

    /// 雨/雪：6時間前〜15時間先。雪かどうかは、気象庁の天気・気温の分布から分ける
    private func mixed() async throws -> [SkyFrame] {
        async let a = Self.slots("jmatile/data/rasrf/targetTimes.json")
        async let b = Self.slots("jmatile/data/wdist/targetTimes.json")
        let all = try await a, grid = (try? await b) ?? []
        let past = all.filter { $0.has.contains("rasrf") && $0.base == $0.valid && $0.member == "none" && $0.valid.dropFirst(10).hasPrefix("00") }.suffix(7)
        let last = all.last { $0.has.contains("rasrf") && $0.base == $0.valid && $0.member == "none" }
        var now = Array(past)
        if let last, last.at > (now.last?.at ?? .distantPast) { now.append(last) }
        func f(_ s: Slot, _ ahead: Bool) -> SkyFrame {
            func near(_ e: String) -> String {
                guard let g = grid.filter({ $0.has.contains(e) }).min(by: { abs($0.at.timeIntervalSince(s.at)) < abs($1.at.timeIntervalSince(s.at)) }) else { return "" }
                return "jmatile/data/wdist/\(g.base)/none/\(g.valid)/surf/\(e)"
            }
            return SkyFrame(at: s.at, ahead: ahead, path: "jmatile/data/rasrf/\(s.base)/\(s.member)/\(s.valid)/surf/rasrf", cold: near("temp"), weather: near("wm"))
        }
        return now.map { f($0, false) } + Self.later(all).filter { $0.at > (now.last?.at ?? .distantPast) }.map { f($0, true) }
    }

    private func pixel() async throws -> [SkyFrame] {
        try await Self.slots("jmatile/data/wdist/targetTimes.json").filter { $0.has.contains("wm") }.map { SkyFrame(at: $0.at, ahead: $0.at > Date(), path: "jmatile/data/wdist/\($0.base)/none/\($0.valid)/surf/wm") }
    }

    private func snow() async throws -> [SkyFrame] {
        let all = try await Self.slots("jmatile/data/snow/targetTimes.json").filter { $0.has.contains("snowd") }
        let past = all.filter { $0.base == $0.valid }, top = past.last
        let kept = past.enumerated().filter { (past.count - 1 - $0.offset) % 3 == 0 }.map(\.element)
        return kept.map { SkyFrame(at: $0.at, ahead: false, path: "jmatile/data/snow/\($0.base)/none/\($0.valid)/surf/snowd") }
            + all.filter { $0.valid > $0.base && $0.base == top?.base }.map { SkyFrame(at: $0.at, ahead: true, path: "jmatile/data/snow/\($0.base)/none/\($0.valid)/surf/snowd") }
    }

    /// 衛星：30分ごと。n：何枚
    private func space(_ n: Int) async throws -> [SkyFrame] {
        let all = try await Self.slots("himawari/data/satimg/targetTimes_fd.json")
        let kept = all.enumerated().filter { (all.count - 1 - $0.offset) % 3 == 0 }.map(\.element).suffix(n)
        return kept.map { SkyFrame(at: $0.at, ahead: false, path: "himawari/data/satimg/\($0.base)/fd/\($0.valid)/REP/ETC") }
    }

    /// 風：3日先まで、3時間ごと
    private func wind() async throws -> [SkyFrame] {
        let g = try await SkyGusts.fetch()
        gusts = g
        let t = Date()
        guard let first = g.times.lastIndex(where: { $0 <= t }) else { return [] }
        return stride(from: first, to: min(g.times.count, first + 73), by: 3).map { SkyFrame(at: g.times[$0], ahead: $0 > first, path: "") }
    }
}

/// 日本のまわりの風（2度ごとの点）
struct SkyGusts {
    static let south = 22.0, west = 120.0, step = 2.0, rows = 14, cols = 16
    let times: [Date]
    /// [時刻][行*cols+列] ＝ 東へ・北へ（m/s）
    let u: [[Float]], v: [[Float]]

    static func fetch() async throws -> SkyGusts {
        var la: [String] = [], lo: [String] = []
        for r in 0..<rows { for c in 0..<cols { la.append(String(Int(south + Double(r) * step))); lo.append(String(Int(west + Double(c) * step))) } }
        let q = ["latitude": la.joined(separator: ","), "longitude": lo.joined(separator: ","), "hourly": "wind_speed_10m,wind_direction_10m", "wind_speed_unit": "ms", "forecast_days": "4", "timeformat": "unixtime", "timezone": "GMT"]
        guard let a = try await SkyNet.json(SkyNet.meteo(q)) as? [[String: Any]], a.count == rows * cols, let h0 = a[0]["hourly"] as? [String: Any], let t = (h0["time"] as? [NSNumber])?.map(\.doubleValue), !t.isEmpty else { throw URLError(.cannotParseResponse) }
        var u = [[Float]](repeating: [Float](repeating: 0, count: a.count), count: t.count), v = u
        for (k, o) in a.enumerated() {
            guard let h = o["hourly"] as? [String: Any], let s = h["wind_speed_10m"] as? [Any], let d = h["wind_direction_10m"] as? [Any] else { continue }
            for i in t.indices where s.indices.contains(i) && d.indices.contains(i) {
                let w = (s[i] as? NSNumber)?.doubleValue ?? 0, g = ((d[i] as? NSNumber)?.doubleValue ?? 0) * .pi / 180
                u[i][k] = Float(-w * sin(g)); v[i][k] = Float(-w * cos(g))
            }
        }
        return SkyGusts(times: t.map { Date(timeIntervalSince1970: $0) }, u: u, v: v)
    }

    func at(_ i: Int, _ lat: Double, _ lon: Double) -> (Float, Float)? {
        let y = (lat - Self.south) / Self.step, x = (lon - Self.west) / Self.step
        guard y >= 0, x >= 0, y < Double(Self.rows - 1), x < Double(Self.cols - 1), u.indices.contains(i) else { return nil }
        let r = Int(y), c = Int(x), fy = Float(y - Double(r)), fx = Float(x - Double(c)), k = r * Self.cols + c
        func mix(_ a: [Float]) -> Float { (a[k] * (1 - fx) + a[k + 1] * fx) * (1 - fy) + (a[k + Self.cols] * (1 - fx) + a[k + Self.cols + 1] * fx) * fy }
        return (mix(u[i]), mix(v[i]))
    }
}

/// 台風（気象庁の台風情報）
struct SkyStorm: Identifiable {
    struct Point: Identifiable { let id: Int; let ahead: Int; let at: Date?; let spot: CLLocationCoordinate2D; let circle: Double; let gale: SkyRing?; let storm: SkyRing? }
    let id: String
    let name: String
    let points: [Point]
    let track: [CLLocationCoordinate2D]
    let press: String, wind: String, gust: String, scale: String

    static func fetch() async throws -> [SkyStorm] {
        guard let list = try await SkyNet.json(SkyNet.jma("typhoon/data/targetTc.json")) as? [[String: Any]] else { return [] }
        var out: [SkyStorm] = []
        for o in list.prefix(6) {
            guard let id = o["tropicalCyclone"] as? String, id.allSatisfy({ $0.isLetter || $0.isNumber }) else { continue }
            async let f = SkyNet.json(SkyNet.jma("typhoon/data/\(id)/forecast.json"))
            async let s = SkyNet.json(SkyNet.jma("typhoon/data/\(id)/specifications.json"))
            let spec = (try? await s) as? [[String: Any]] ?? []
            if let parts = try? await f as? [[String: Any]], let t = SkyStorm(id, parts, spec) { out.append(t) }
        }
        return out
    }

    private static func spot(_ a: Any?) -> CLLocationCoordinate2D? {
        guard let n = (a as? [Any])?.compactMap({ ($0 as? NSNumber)?.doubleValue ?? Double("\($0)") }), n.count >= 2, abs(n[0]) <= 90, abs(n[1]) <= 360 else { return nil }
        return CLLocationCoordinate2D(latitude: n[0], longitude: n[1])
    }
    private static func word(_ a: Any?) -> String {
        if let s = a as? String { return s }
        if let n = a as? NSNumber { return n.stringValue }
        if let o = a as? [String: Any] { return word(o["jp"] ?? o["hPa"] ?? o["m/s"]) }
        return ""
    }
    private static func ring(_ a: Any?) -> SkyRing? {
        if let l = a as? [Any] { return l.compactMap { ring($0) }.max { $0.radius < $1.radius } }
        guard let o = a as? [String: Any], let c = spot(o["center"]), let r = (o["radius"] as? NSNumber)?.doubleValue, r > 0 else { return nil }
        return SkyRing(spot: c, radius: r)
    }
    private static func hours(_ o: [String: Any]) -> Int? { (o["advancedHours"] as? NSNumber)?.intValue ?? (o["advancedHours"] as? String).flatMap { Int($0) } }

    init?(_ id: String, _ parts: [[String: Any]], _ spec: [[String: Any]]) {
        self.id = id
        let iso = ISO8601DateFormatter()
        var pts: [Point] = [], way: [CLLocationCoordinate2D] = []
        for o in parts where Self.word(o["part"]) != "title" {
            guard let c = Self.spot(o["center"]) else { continue }
            if let t = o["track"] as? [String: Any], way.isEmpty { for k in ["preTyphoon", "typhoon"] { way += (t[k] as? [Any] ?? []).compactMap { Self.spot($0) } } }
            let v = Self.word((o["validtime"] as? [String: Any])?["JST"])
            pts.append(Point(id: pts.count, ahead: Self.hours(o) ?? 0, at: iso.date(from: v), spot: c, circle: ((o["probabilityCircle"] as? [String: Any])?["radius"] as? NSNumber)?.doubleValue ?? 0, gale: Self.ring(o["galeWarningArea"]), storm: Self.ring(o["stormWarningArea"])))
        }
        guard !pts.isEmpty else { return nil }
        points = pts
        track = way
        let title = spec.first { Self.word($0["part"]) == "title" } ?? parts.first { Self.word($0["part"]) == "title" } ?? [:]
        let no = Self.word(title["typhoonNumber"]), called = Self.word(title["name"])
        name = (Int(no) != nil ? "台風\(Int(no.suffix(2)) ?? 0)号" : "熱帯低気圧") + (called.isEmpty ? "" : "　\(called)")
        let s = spec.first { Self.hours($0) == 0 } ?? [:], w = s["maximumWind"] as? [String: Any]
        press = Self.word(s["pressure"]); wind = Self.word(w?["sustained"]); gust = Self.word(w?["gust"])
        scale = [Self.word(s["scale"]), Self.word(s["intensity"])].filter { !$0.isEmpty && $0 != "-" }.joined(separator: "・")
    }
}
struct SkyRing { let spot: CLLocationCoordinate2D; let radius: Double }

// MARK: - タイル

/// 気象庁の絵の色を、この地図の色に塗りかえながら出す。細かいところは、もとの点の形のまま大きくする
final class SkyTiles: MKTileOverlay {
    let frame: SkyFrame
    let layer: SkyLayer
    private let deep: Int
    private let lock = NSLock()
    private var waiting = 0
    var pending: Int { lock.lock(); defer { lock.unlock() }; return waiting }
    private static let memory: NSCache<NSString, NSData> = { let c = NSCache<NSString, NSData>(); c.totalCostLimit = 18 << 20; return c }()
    static func forget() { memory.removeAllObjects() }

    init(_ f: SkyFrame, _ l: SkyLayer) {
        frame = f
        layer = l
        deep = l == .space || l == .storm ? 5 : l == .cloud ? 10 : l == .mixed ? 9 : 8
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = 2
        maximumZ = 16
        // 気象庁の点は 250m〜5km。iPhone の細かさに合わせると読む枚数が4倍になるだけなので、大きめのタイルで受ける
        tileSize = l == .space || l == .storm ? CGSize(width: 256, height: 256) : CGSize(width: 512, height: 512)
    }

    override func loadTile(at p: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let low = layer == .space || layer == .storm ? 3 : 4
        guard p.z >= low else { return result(Self.clear, nil) }
        let z = min(p.z, deep), up = p.z - z, x = p.x >> up, y = p.y >> up
        let key = "\(frame.path)|\(frame.cold)|\(layer.rawValue)/\(p.z)/\(p.x)/\(p.y)" as NSString
        if let d = Self.memory.object(forKey: key) { return result(d as Data, nil) }
        lock.lock(); waiting += 1; lock.unlock()
        let f = frame, l = layer, ext = l == .space || l == .storm ? "jpg" : "png"
        Task.detached(priority: .userInitiated) {
            func get(_ path: String) async -> Data? { path.isEmpty ? nil : try? await SkyNet.data(SkyNet.jma("\(path)/\(z)/\(x)/\(y).\(ext)"), fresh: false) }
            async let a = get(f.path)
            async let b = get(l == .mixed ? f.cold : "")
            async let c = get(l == .mixed ? f.weather : "")
            let out = SkyPaint.make(await a, cold: await b, weather: await c, l, up: up, px: p.x - (x << up), py: p.y - (y << up))
            if let out { Self.memory.setObject(out as NSData, forKey: key, cost: out.count) }
            self.done()
            result(out ?? Self.clear, nil)
        }
    }
    private static let clear: Data = { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4), format: f).pngData { _ in } }()
    private func done() { lock.lock(); waiting -= 1; lock.unlock() }
}

/// 色の塗りかえ（1枚 256×256）
enum SkyPaint {
    typealias RGBA = (UInt8, UInt8, UInt8, UInt8)
    private static let rain: [(Int, Int, Int)] = [(242, 242, 255), (160, 210, 255), (33, 140, 255), (0, 65, 255), (250, 245, 0), (255, 153, 0), (255, 40, 0), (180, 0, 104)]
    private static let wet: [(UInt32, Double)] = [(0x9FD0FF, 0.42), (0x6DB7FF, 0.66), (0x3F93FF, 0.8), (0x2A5CF0, 0.88), (0xFFE07A, 0.9), (0xFFAB4A, 0.92), (0xFF5E4A, 0.94), (0xD0408F, 0.95)]
    private static let slush: [(UInt32, Double)] = [(0xA8F0E6, 0.45), (0x7DE4D8, 0.68), (0x4FD6C8, 0.8), (0x1FA79B, 0.88), (0x1FA79B, 0.92), (0x127F78, 0.94), (0x127F78, 0.95), (0x127F78, 0.95)]
    private static let white: [(UInt32, Double)] = [(0xF3ECFF, 0.5), (0xE4D4FF, 0.72), (0xD2B8FF, 0.84), (0xB792FA, 0.9), (0x9A6BF0, 0.93), (0x7C49DE, 0.95), (0x7C49DE, 0.95), (0x7C49DE, 0.95)]
    private static let depth: [(UInt32, Double)] = [(0xDDE6F2, 0.3), (0xDDE6F2, 0.5), (0xB9D2F5, 0.66), (0x86B0F2, 0.78), (0x5B7FE8, 0.84), (0x7A5BE0, 0.88), (0xA44FD6, 0.92), (0xE05BC0, 0.95)]
    /// 天気の分布：晴れ・くもり・雨・雨か雪・雪
    private static let sky: [(Int, Int, Int)] = [(255, 170, 0), (170, 170, 170), (0, 65, 255), (160, 210, 255), (242, 242, 255)]
    private static let pixel: [(UInt32, Double)] = [(0xFFB648, 0.52), (0x98A2AE, 0.5), (0x3F7BFF, 0.7), (0x63D8D0, 0.68), (0xF4F0FF, 0.74)]
    /// 気温の分布：5度ごと（低いほうから）。0〜3 が 0度より下、4 が 0〜5度
    private static let warm: [(Int, Int, Int)] = [(119, 111, 164), (77, 68, 113), (0, 32, 128), (0, 65, 255), (0, 150, 255), (185, 235, 255), (255, 255, 240), (255, 255, 150), (250, 245, 0), (255, 153, 0), (255, 40, 0), (180, 0, 104)]

    private static func pixels(_ d: Data?) -> [UInt8]? {
        guard let d, let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        var b = [UInt8](repeating: 0, count: 256 * 256 * 4)
        let ok = b.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: i.colorSpace?.model == .rgb ? i.colorSpace! : CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .none
            c.draw(i, in: CGRect(x: 0, y: 0, width: 256, height: 256))
            return true
        }
        return ok ? b : nil
    }

    /// いちばん近い色の番号（透明なら -1）
    private struct Finder {
        let list: [(Int, Int, Int)]
        var last: UInt32 = 0, hit = -1, any = false
        init(_ l: [(Int, Int, Int)]) { list = l }
        mutating func find(_ b: [UInt8], _ k: Int) -> Int {
            if b[k + 3] < 128 { return -1 }
            let key = UInt32(b[k]) << 16 | UInt32(b[k + 1]) << 8 | UInt32(b[k + 2])
            if any, key == last { return hit }
            let r = Int(b[k]), g = Int(b[k + 1]), l = Int(b[k + 2])
            var best = Int.max
            for (i, c) in list.enumerated() { let q = (c.0 - r) * (c.0 - r) + (c.1 - g) * (c.1 - g) + (c.2 - l) * (c.2 - l); if q < best { best = q; hit = i } }
            last = key; any = true
            return hit
        }
    }

    private static func ink(_ t: [(UInt32, Double)]) -> [RGBA] {
        t.map { c, a in (UInt8(Double(c >> 16 & 255) * a), UInt8(Double(c >> 8 & 255) * a), UInt8(Double(c & 255) * a), UInt8(a * 255)) }
    }

    /// up：もとのタイルより何段こまかいか。px, py：その中の何番目か
    static func make(_ d: Data?, cold: Data?, weather: Data?, _ l: SkyLayer, up: Int, px: Int, py: Int) -> Data? {
        guard let d else { return nil }
        let picture = l == .space || l == .storm
        if picture, up == 0 { return d }
        guard let src = pixels(d) else { return nil }
        let size = 256 >> min(up, 8), x0 = px * size, y0 = py * size
        guard size >= 1 else { return nil }
        if picture { return zoom(src, x0, y0, size) }
        var out = [UInt8](repeating: 0, count: 256 * 256 * 4), seen = false
        let inks: [[RGBA]] = l == .mixed ? [ink(wet), ink(slush), ink(white)] : l == .snow ? [ink(depth)] : l == .pixel ? [ink(pixel)] : [ink(wet)]
        var main = Finder(l == .pixel ? sky : rain), cf = Finder(warm), wf = Finder(sky)
        let cb = l == .mixed ? pixels(cold) : nil, wb = l == .mixed ? pixels(weather) : nil
        for y in 0..<size {
            var kept = 0 // 気温のわからない海の上は、いちばん近い陸（同じ横の列）に合わせる
            if let cb { for x in 0..<256 { let k = ((y0 + y) * 256 + x) * 4; if cb[k + 3] > 127 { let c = cf.find(cb, k); kept = c < 4 ? 2 : c == 4 ? 1 : 0; if x >= x0 { break } } } }
            for x in 0..<size {
                let k = ((y0 + y) * 256 + x0 + x) * 4
                if let cb, cb[k + 3] > 127 { let c = cf.find(cb, k); kept = c < 4 ? 2 : c == 4 ? 1 : 0 }
                let n = main.find(src, k)
                if n < 0 { continue }
                seen = true
                var kind = 0
                if l == .mixed {
                    kind = kept
                    if let wb { switch wf.find(wb, k) { case 2: kind = 0; case 3: kind = 1; case 4: kind = 2; default: break } }
                }
                let c = inks[kind][min(n, inks[kind].count - 1)], w = 1 << min(up, 8)
                for yy in 0..<w {
                    var o = ((y * w + yy) * 256 + x * w) * 4
                    for _ in 0..<w { out[o] = c.0; out[o + 1] = c.1; out[o + 2] = c.2; out[o + 3] = c.3; o += 4 }
                }
            }
        }
        return seen ? png(&out) : nil
    }

    private static func zoom(_ b: [UInt8], _ x: Int, _ y: Int, _ size: Int) -> Data? {
        var b = b
        guard let whole = image(&b), let part = whole.cropping(to: CGRect(x: x, y: y, width: size, height: size)),
              let c = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(part, in: CGRect(x: 0, y: 0, width: 256, height: 256))
        guard let i = c.makeImage() else { return nil }
        return UIImage(cgImage: i).jpegData(compressionQuality: 0.85)
    }
    private static func image(_ b: inout [UInt8]) -> CGImage? {
        b.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
    private static func png(_ b: inout [UInt8]) -> Data? { image(&b).flatMap { UIImage(cgImage: $0).pngData() } }
}
