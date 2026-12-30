import CoreLocation
import MapKit
import Observation
import SwiftUI

// 天気の「情報」：地震・注意報と警報・気象解説情報を、新しい順に線でつないで並べる（すべて気象庁の発表）。
// 全国＝地震と、全国・地方むけの解説情報。この場所＝選んでいる市区町村の注意報・警報と、その都道府県の情報。
// 気象庁の注意報・警報のデータは「いまの状態」だけなので、見た発表・解除を iPhone の中に覚えておき、あとからも並べる。

struct SkyAlert: Equatable, Identifiable {
    let code: String
    let name: String
    /// 2 注意報、3 警報、4 危険警報、5 特別警報
    let level: Int
    let symbol: String
    var id: String { code }

    private static let kinds: [(String, String, [(String, Int)])] = [
        ("大雨", "cloud.heavyrain.fill", [("33", 5), ("43", 4), ("03", 3), ("10", 2)]), ("土砂災害", "mountain.2.fill", [("39", 5), ("49", 4), ("09", 3), ("29", 2)]), ("高潮", "water.waves", [("38", 5), ("48", 4), ("08", 3), ("19", 2)]),
        ("風", "wind", [("35", 5), ("05", 3), ("15", 2)]), ("風雪", "wind.snow", [("32", 5), ("02", 3), ("13", 2)]), ("大雪", "snowflake", [("36", 5), ("06", 3), ("12", 2)]), ("波浪", "water.waves", [("37", 5), ("07", 3), ("16", 2)]),
        ("雷", "bolt.fill", [("14", 2)]), ("融雪", "drop.fill", [("17", 2)]), ("濃霧", "cloud.fog.fill", [("20", 2)]), ("乾燥", "flame.fill", [("21", 2)]), ("なだれ", "mountain.2.fill", [("22", 2)]), ("低温", "thermometer.snowflake", [("23", 2)]), ("霜", "leaf.fill", [("24", 2)]), ("着氷", "snowflake", [("25", 2)]), ("着雪", "snowflake", [("26", 2)])]
    static let all: [String: SkyAlert] = {
        var o: [String: SkyAlert] = [:]
        for (n, s, l) in kinds { for (c, v) in l {
            let word = n == "風" ? (v > 2 ? "暴風" : "強風") : n == "風雪" ? (v > 2 ? "暴風雪" : "風雪") : n
            let steps = ["大雨", "土砂災害", "高潮"].contains(n) ? "レベル\(v) " : ""
            o[c] = SkyAlert(code: c, name: steps + word + [2: "注意報", 3: "警報", 4: "危険警報", 5: "特別警報"][v, default: ""], level: v, symbol: s)
        } }
        return o
    }()
    static func color(_ l: Int) -> Color { l >= 5 ? SkyLook.c(0xC95BFF) : l == 4 ? SkyLook.c(0xD957B8) : l == 3 ? SkyLook.c(0xFF6A5C) : SkyLook.c(0xFFD257) }
}

struct SkyQuake {
    let mag: String, most: String, place: String
    let spot: CLLocationCoordinate2D?
    /// km。0：ごく浅い
    let depth: Int?
    /// (都道府県の番号, 震度, [(市区町村の番号, 震度)])
    let areas: [(String, String, [(String, String)])]
    static func word(_ s: String) -> String { s.replacingOccurrences(of: "+", with: "強").replacingOccurrences(of: "-", with: "弱") }
    static func color(_ s: String) -> Color { switch s.prefix(1) { case "7": SkyLook.c(0xC95BFF); case "6": SkyLook.c(0xE0489A); case "5": SkyLook.c(0xFF6A5C); case "4": SkyLook.c(0xFFA24A); case "3": SkyLook.c(0xFFD257); default: SkyLook.c(0x8FB9E8) } }
}

struct SkyItem: Identifiable {
    enum Kind { case quake(SkyQuake), info(String), alert(SkyAlert, on: Bool) }
    let id: String
    let at: Date
    let title: String
    let line: String
    let kind: Kind
}

private struct SkyLog: Codable, Equatable { let area: String, code: String; let on: Bool; let at: Double }

@MainActor @Observable
final class SkyNews {
    /// この場所（true）か、全国か
    var here = true
    /// くわしく見ているもの
    var picked: SkyItem?
    private(set) var land: [SkyItem] = []
    private(set) var near: [SkyItem] = []
    /// いま、この場所に出ているもの
    private(set) var now: [(SkyAlert, Date)] = []
    private(set) var loaded = false
    private(set) var trouble = false
    private(set) var busy = false
    /// 市区町村までわからず、都道府県のどこかに出ているものを並べた
    private(set) var wide = false
    private(set) var placed = false
    /// 注意報・警報を読めなかった（「出ていません」と言わないため）
    private(set) var blind = false
    /// 解説情報の、はじめの文（行が見えたときに読む）
    private(set) var heads: [String: String] = [:]
    @ObservationIgnored private var got: (String, Date)?
    @ObservationIgnored private var areas: [String: [String: [String: Any]]] = [:]
    private static let key = "hibi.sky.log"

    private static func date(_ a: Any?) -> Date? { (a as? String).flatMap { ISO8601DateFormatter().date(from: $0) } }

    func name(_ code: String) -> String { ((areas["class20s"]?[code] ?? areas["offices"]?[code])?["name"] as? String) ?? "" }
    /// 都道府県（番号の上2けた）
    static let prefs = ["北海道", "青森県", "岩手県", "宮城県", "秋田県", "山形県", "福島県", "茨城県", "栃木県", "群馬県", "埼玉県", "千葉県", "東京都", "神奈川県", "新潟県", "富山県", "石川県", "福井県", "山梨県", "長野県", "岐阜県", "静岡県", "愛知県", "三重県", "滋賀県", "京都府", "大阪府", "兵庫県", "奈良県", "和歌山県", "鳥取県", "島根県", "岡山県", "広島県", "山口県", "徳島県", "香川県", "愛媛県", "高知県", "福岡県", "佐賀県", "長崎県", "熊本県", "大分県", "宮崎県", "鹿児島県", "沖縄県"]
    static func pref(_ c: String) -> String { Int(c.prefix(2)).flatMap { prefs.indices.contains($0 - 1) ? prefs[$0 - 1] : nil } ?? "" }

    /// office：予報の番号（"130000"）。city：市区町村の名前
    func load(office: String, city: String, force: Bool = false) async {
        let k = office + city
        if !force, let got, got.0 == k, Date().timeIntervalSince(got.1) < 120 { return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        async let q = try? SkyNet.json(SkyNet.jma("quake/data/list.json"))
        async let i = try? SkyNet.json(SkyNet.jma("information/data/r8/information.json"))
        async let w: Any? = office.isEmpty ? nil : try? SkyNet.json(SkyNet.jma("warning/data/r8/\(office).json"))
        if areas.isEmpty, let d = try? await SkyNet.data(SkyNet.jma("common/const/area.json"), fresh: false), let o = try? JSONSerialization.jsonObject(with: d) as? [String: [String: [String: Any]]] { areas = o }
        let quakes = (await q as? [[String: Any]]).map(Self.quakes), infos = await i as? [[String: Any]], warn = await w as? [[String: Any]]
        trouble = quakes == nil && infos == nil
        let codes = office.isEmpty ? [] : cities(office, city), pre = String(office.prefix(2)), center = areas["offices"]?[office]?["parent"] as? String ?? ""

        let far = Date().addingTimeInterval(-7 * 86400)
        func item(_ o: [String: Any]) -> SkyItem? {
            guard let n = o["jsonName"] as? String, n.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), let t = Self.date(o["reportDatetime"]), t > far, let h = o["headTitle"] as? String else { return nil }
            return SkyItem(id: n, at: t, title: h, line: "", kind: .info(n))
        }
        func newest(_ l: [[String: Any]]) -> [SkyItem] { // 同じ情報の第2号・第3号は、いちばん新しいものだけ
            var seen = Set<String>()
            return l.sorted { ($0["reportDatetime"] as? String ?? "") > ($1["reportDatetime"] as? String ?? "") }.filter { seen.insert(($0["eventId"] as? String ?? "") + ($0["headTitle"] as? String ?? "")).inserted }.compactMap(item)
        }
        let all = infos ?? []
        land = Self.sorted((quakes ?? []) + newest(all.filter { ($0["areaType"] as? String) != "offices" || ($0["controlTitle"] as? String)?.contains("解説") == false }))

        placed = !office.isEmpty
        blind = placed && warn == nil
        var logs = Self.logs()
        if let warn, placed { read(warn, codes, office, &logs) } else { now = [] }
        let area = codes.first ?? office
        let mine = logs.filter { $0.area == area }.compactMap { l -> SkyItem? in
            guard let a = SkyAlert.all[l.code] else { return nil }
            return SkyItem(id: "\(l.area)\(l.code)\(l.on)\(l.at)", at: Date(timeIntervalSince1970: l.at), title: a.name, line: "", kind: .alert(a, on: l.on))
        }
        let shook = (quakes ?? []).compactMap { x -> SkyItem? in
            guard case .quake(let e) = x.kind, let p = e.areas.first(where: { $0.0 == pre }) else { return nil }
            let c = p.2.first { codes.contains($0.0) }
            return SkyItem(id: x.id, at: x.at, title: x.title, line: c.map { "\(e.place)　\(city)は震度\(SkyQuake.word($0.1))" } ?? "\(e.place)　\(Self.pref(pre))は最大震度\(SkyQuake.word(p.1))", kind: x.kind)
        }
        near = placed ? Self.sorted(mine + shook + newest(all.filter { let a = $0["areaCodes"] as? [String] ?? []; return a.contains(office) || (!center.isEmpty && a.contains(center)) })) : []
        loaded = loaded || !trouble
        if !trouble { got = (k, Date()) }
    }

    private static func sorted(_ l: [SkyItem]) -> [SkyItem] { Array(l.sorted { $0.at > $1.at }.prefix(120)) }

    /// 市区町村の番号（横浜市のように、2つに分かれているところは両方）
    private func cities(_ office: String, _ city: String) -> [String] {
        guard !city.isEmpty, let c20 = areas["class20s"], let c15 = areas["class15s"], let c10 = areas["class10s"] else { return [] }
        return c20.filter { _, v in
            guard let n = v["name"] as? String, n == city || n.hasPrefix(city), let a = v["parent"] as? String, let b = c15[a]?["parent"] as? String else { return false }
            return c10[b]?["parent"] as? String == office
        }.map(\.key).sorted()
    }

    private func read(_ list: [[String: Any]], _ codes: [String], _ office: String, _ logs: inout [SkyLog]) {
        var out: [String: Date] = [:]
        wide = codes.isEmpty
        for o in list {
            guard let t = Self.date(o["reportDatetime"]), let w = o["warning"] as? [String: Any] else { continue }
            let rows = (w[codes.isEmpty ? "class10Items" : "class20Items"] as? [[String: Any]] ?? []).filter { codes.isEmpty || codes.contains($0["areaCode"] as? String ?? "") }
            var on = Set<String>(), fresh = Set<String>(), off = Set<String>()
            for r in rows { for k in r["kinds"] as? [[String: Any]] ?? [] {
                guard let c = k["code"] as? String, SkyAlert.all[c] != nil else { continue }
                let s = k["status"] as? String ?? ""
                if s.contains("解除") { off.insert(c) } else { on.insert(c); if !s.contains("継続") { fresh.insert(c) } }
            } }
            off.subtract(on)
            for c in on { out[c] = max(out[c] ?? .distantPast, t) }
            let area = codes.first ?? office
            for (c, v) in fresh.map({ ($0, true) }) + off.map({ ($0, false) }) {
                let l = SkyLog(area: area, code: c, on: v, at: t.timeIntervalSince1970)
                if !logs.contains(l) { logs.append(l) }
            }
        }
        // 「継続」だけが届いているもの：はじめに見た発表の時刻があれば、それを出す
        let area = codes.first ?? office
        now = out.compactMap { c, t in SkyAlert.all[c].map { a in (a, logs.filter { $0.area == area && $0.code == c && $0.on }.map { Date(timeIntervalSince1970: $0.at) }.max() ?? t) } }.sorted { ($0.0.level, $0.1) > ($1.0.level, $1.1) }
        logs = Array(logs.filter { $0.at > Date().timeIntervalSince1970 - 14 * 86400 }.sorted { $0.at > $1.at }.prefix(200))
        if let d = try? JSONEncoder().encode(logs) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
    private static func logs() -> [SkyLog] { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([SkyLog].self, from: $0) } ?? [] }

    private static func quakes(_ l: [[String: Any]]) -> [SkyItem] {
        var seen = Set<String>(), out: [SkyItem] = []
        let far = Date().addingTimeInterval(-7 * 86400)
        // 同じ地震：くわしい情報（震源・震度）を先に、なければ速報
        let rank = { (o: [String: Any]) -> Int in let t = o["ttl"] as? String ?? ""; return t.contains("震源・震度") ? 0 : t.contains("震度速報") ? 1 : t.contains("震源") ? 2 : 3 }
        for o in l.enumerated().sorted(by: { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }).map(\.element) {
            guard let e = o["eid"] as? String, seen.insert(e).inserted, let t = date(o["at"]), t > far else { continue }
            let place = o["anm"] as? String ?? "", most = o["maxi"] as? String ?? "", ttl = o["ttl"] as? String ?? "地震情報"
            let areas = (o["int"] as? [[String: Any]] ?? []).map { a in (a["code"] as? String ?? "", a["maxi"] as? String ?? "", (a["city"] as? [[String: Any]] ?? []).map { ($0["code"] as? String ?? "", $0["maxi"] as? String ?? "") }) }
            let n = spot(o["cod"] as? String ?? "")
            let q = SkyQuake(mag: o["mag"] as? String ?? "", most: most, place: place.isEmpty ? "震源を調べています" : place, spot: n.0, depth: n.1, areas: areas)
            let line = [place.isEmpty ? areas.map { pref($0.0) }.prefix(3).joined(separator: "・") : place, most.isEmpty ? "" : "最大震度\(SkyQuake.word(most))", q.mag.isEmpty ? "" : "M\(q.mag)"].filter { !$0.isEmpty }.joined(separator: "　")
            out.append(SkyItem(id: "q" + e, at: t, title: rank(o) == 3 ? ttl : rank(o) == 1 ? "地震（速報）" : "地震", line: line, kind: .quake(q)))
        }
        return out
    }
    /// "+40.6+140.8-10000/" → 場所と深さ
    static func spot(_ s: String) -> (CLLocationCoordinate2D?, Int?) {
        var n: [Double] = [], cur = ""
        for c in s { if "+-/".contains(c) { if let v = Double(cur) { n.append(v) }; cur = c == "/" ? "" : String(c) } else { cur.append(c) } }
        if let v = Double(cur) { n.append(v) }
        guard n.count >= 2, abs(n[0]) <= 90, abs(n[1]) <= 180 else { return (nil, nil) }
        return (CLLocationCoordinate2D(latitude: n[0], longitude: n[1]), n.count > 2 ? Int(abs(n[2]) / 1000) : nil)
    }

    // MARK: 解説情報の本文

    func head(_ n: String) async {
        guard heads[n] == nil, let o = await doc(n) else { return }
        heads[n] = (o["headlineText"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func doc(_ n: String) async -> [String: Any]? {
        guard let d = try? await SkyNet.data(SkyNet.jma("information/data/r8/denbun/\(n).json"), fresh: false) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
    /// 見出しと、本文の文章だけを順に取り出す
    func text(_ n: String) async -> [String]? {
        guard let o = await doc(n) else { return nil }
        var out = [o["headlineText"] as? String ?? ""]
        func walk(_ a: Any) {
            if let l = a as? [Any] { l.forEach(walk) }
            guard let d = a as? [String: Any] else { return }
            for k in ["textHonbun", "textKaisetsu", "textHosoku", "text"] { if let s = d[k] as? String { out.append(s) } }
            for k in d.keys.sorted() where !(d[k] is String) { walk(d[k]!) }
        }
        for k in ["meteorologicalInfos", "comment", "body"] { if let b = o[k] { walk(b) } }
        var seen = Set<String>()
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

// MARK: - 画面

struct SkyTimeline: View {
    @Bindable var model: SkyModel
    let safe: EdgeInsets

    var body: some View {
        @Bindable var news = model.news
        let here = news.here, list = here ? news.near : news.land
        ZStack(alignment: .top) {
            LinearGradient(colors: [SkyLook.c(0x0B1428), SkyLook.c(0x14284A), SkyLook.c(0x0A1122)], startPoint: .top, endPoint: .bottom)
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: safe.top + 66)
                    if here { current(news) }
                    if !news.loaded { waiting(news) }
                    else if list.isEmpty { Text(here && !news.placed ? "この場所の情報は見つかりませんでした。日本の外では出ません" : "この7日間の情報はありません").font(.system(size: 15)).opacity(0.75).frame(maxWidth: .infinity).padding(.top, 50) }
                    else {
                        let days = Self.days(list)
                        ForEach(days, id: \.0) { d, l in
                            Text(d).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).frame(height: 32).background(.white.opacity(0.1), in: Capsule()).frame(maxWidth: .infinity).padding(.top, 20).padding(.bottom, 8).background(alignment: .leading) { rail }
                            ForEach(l) { row($0) }
                        }
                    }
                    Text("気象庁の発表をまとめて表示しています。通知は出ません。避難の判断は、市区町村の発表も確かめてください。").font(.system(size: 13)).lineSpacing(3).opacity(0.65).padding(.horizontal, 24).padding(.top, 28)
                    Color.clear.frame(height: max(safe.bottom, 12) + 100)
                }
            }
            .refreshable { await model.fetchNews(force: true) }
            top
        }
        .sheet(item: $news.picked) { SkyDetail(item: $0, news: news).presentationDetents([.medium, .large]).presentationBackground(.ultraThinMaterial).presentationCornerRadius(36).preferredColorScheme(.dark) }
    }

    private var rail: some View { Rectangle().fill(.white.opacity(0.2)).frame(width: 1.5).padding(.leading, 91) }

    private var top: some View {
        HStack(spacing: 4) {
            pick(model.place?.name ?? "この場所", true)
            pick("全国", false)
        }
        .padding(4).glass(Capsule()).environment(\.colorScheme, .dark).frame(maxWidth: 260).padding(.top, safe.top + 4)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { LinearGradient(colors: [SkyLook.c(0x0B1428), SkyLook.c(0x0B1428, 0)], startPoint: .center, endPoint: .bottom).frame(height: safe.top + 84).allowsHitTesting(false) }
    }
    private func pick(_ t: String, _ v: Bool) -> some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); withAnimation(SkyLook.spring) { model.news.here = v } } label: {
            Text(t).font(.system(size: 15, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity).frame(height: 44).background(model.news.here == v ? Color.white.opacity(0.2) : .clear, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(model.news.here == v ? .isSelected : [])
    }

    @ViewBuilder private func current(_ n: SkyNews) -> some View {
        if n.loaded, n.placed {
            VStack(alignment: .leading, spacing: 10) {
                Text(n.blind ? "注意報・警報を読み込めませんでした" : n.now.isEmpty ? "いま、注意報・警報は出ていません" : n.wide ? "\(SkyNews.pref(model.office))のどこかに出ています" : "いま出ています").font(.system(size: 17, weight: .semibold))
                ForEach(n.now, id: \.0.id) { a, t in
                    HStack(spacing: 12) {
                        Image(systemName: a.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.black.opacity(0.85)).frame(width: 40, height: 40).background(SkyAlert.color(a.level), in: Circle())
                        Text(a.name).font(.system(size: 18, weight: .semibold))
                        Spacer()
                        Text("\(Self.stamp(t))から").font(.system(size: 13)).opacity(0.8)
                    }.accessibilityElement(children: .combine)
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 4)
        }
    }

    @ViewBuilder private func waiting(_ n: SkyNews) -> some View {
        if n.trouble, !n.busy {
            VStack(spacing: 14) {
                Text("情報を読み込めませんでした").font(.system(size: 17, weight: .semibold))
                Button { Task { await model.fetchNews(force: true) } } label: { Text("もう一度").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 26).frame(height: 48).contentShape(Capsule()) }.buttonStyle(.plain).glass(Capsule(), interactive: true)
            }.frame(maxWidth: .infinity).padding(.top, 120)
        } else { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 140) }
    }

    private func row(_ i: SkyItem) -> some View {
        let news = model.news, info: String? = { if case .info(let n) = i.kind { return n }; return nil }()
        let quiet: Bool = { if case .alert = i.kind { return true }; return false }()
        return Button { if !quiet { news.picked = i } } label: {
            HStack(alignment: .top, spacing: 0) {
                Text(Self.clock(i.at)).font(.system(size: 15, weight: .medium)).opacity(0.8).frame(width: 66, alignment: .trailing).padding(.top, 17)
                badge(i).padding(.top, 8).padding(.horizontal, 8).frame(width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        if case .alert(_, let on) = i.kind { Text(on ? "発表" : "解除").font(.system(size: 12, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 2).background(.white.opacity(on ? 0.22 : 0.1), in: Capsule()) }
                        Text(i.title).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.leading)
                    }
                    let sub = info.map { news.heads[$0] ?? " " } ?? i.line
                    if !sub.isEmpty { Text(sub).font(.system(size: 14)).lineSpacing(2).lineLimit(3).opacity(0.82).multilineTextAlignment(.leading) }
                }
                .padding(.vertical, quiet ? 14 : 13).padding(.horizontal, quiet ? 4 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { if !quiet { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.08)) } }
            }
            .padding(.trailing, 14).padding(.vertical, 4).contentShape(Rectangle())
            .background(alignment: .leading) { rail }
        }
        .buttonStyle(.plain)
        .task { if let info { await news.head(info) } }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func badge(_ i: SkyItem) -> some View {
        let base = Circle().fill(SkyLook.c(0x0F1C36))
        switch i.kind {
        case .quake(let q):
            Text(q.most.isEmpty ? "–" : SkyQuake.word(q.most)).font(.system(size: q.most.count > 1 ? 13 : 18, weight: .bold)).foregroundStyle(.black.opacity(0.85)).frame(width: 36, height: 36).background(SkyQuake.color(q.most), in: Circle()).background(base.padding(-3))
        case .info: Image(systemName: "text.alignleft").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).background(SkyLook.c(0x2B4A7C), in: Circle()).background(base.padding(-3))
        case .alert(let a, let on):
            Image(systemName: on ? a.symbol : "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(on ? .black.opacity(0.85) : .white.opacity(0.8)).frame(width: 36, height: 36).background(on ? AnyShapeStyle(SkyAlert.color(a.level)) : AnyShapeStyle(SkyLook.c(0x2A3A58)), in: Circle()).background(base.padding(-3))
        }
    }

    private static let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .current
    static func clock(_ d: Date) -> String { let p = SkyClock.parts(d, tokyo); return String(format: "%d:%02d", p.hour ?? 0, p.minute ?? 0) }
    static func day(_ d: Date) -> String {
        let k = SkyClock.date(d, tokyo)
        if k == SkyClock.date(Date(), tokyo) { return "今日" }
        if k == SkyClock.date(Date().addingTimeInterval(-86400), tokyo) { return "昨日" }
        let s = SkyClock.split(k)
        return "\(s.0)月\(s.1)日（\(s.2)）"
    }
    static func stamp(_ d: Date) -> String { let a = day(d); return (a == "今日" ? "" : a + " ") + clock(d) }
    private static func days(_ l: [SkyItem]) -> [(String, [SkyItem])] {
        var o: [(String, [SkyItem])] = []
        for i in l { let d = day(i.at); if o.last?.0 == d { o[o.count - 1].1.append(i) } else { o.append((d, [i])) } }
        return o
    }
}

private struct SkyDetail: View {
    let item: SkyItem
    let news: SkyNews
    @State private var text: [String]?
    @State private var failed = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 23, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text("\(SkyTimeline.day(item.at)) \(SkyTimeline.clock(item.at))　気象庁").font(.system(size: 14)).opacity(0.75)
                }
                switch item.kind {
                case .quake(let q): quake(q)
                case .info(let n):
                    if let text { ForEach(Array(text.enumerated()), id: \.offset) { i, t in Text(t).font(.system(size: i == 0 ? 17 : 16, weight: i == 0 ? .semibold : .regular)).lineSpacing(6).fixedSize(horizontal: false, vertical: true) } }
                    else if failed { Text("本文を読み込めませんでした").opacity(0.8) }
                    else { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 30).task { text = await news.text(n); failed = text == nil } }
                case .alert: EmptyView()
                }
            }.padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(.white).monospacedDigit()
    }

    @ViewBuilder private func quake(_ q: SkyQuake) -> some View {
        HStack(alignment: .top, spacing: 0) {
            big("最大震度", q.most.isEmpty ? "–" : SkyQuake.word(q.most))
            big("マグニチュード", q.mag.isEmpty ? "–" : q.mag)
            big("深さ", q.depth.map { $0 == 0 ? "ごく浅い" : "\($0)km" } ?? "–")
        }
        Text("震源　\(q.place)").font(.system(size: 17, weight: .semibold))
        if let s = q.spot {
            Map(initialPosition: .region(MKCoordinateRegion(center: s, span: MKCoordinateSpan(latitudeDelta: 3, longitudeDelta: 3))), interactionModes: [.pan, .zoom]) {
                Annotation("", coordinate: s) { Image(systemName: "xmark").font(.system(size: 22, weight: .black)).foregroundStyle(SkyLook.c(0xFF5E4A)).shadow(color: .white, radius: 1.5) }
            }.mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll)).frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        ForEach(Array(q.areas.enumerated()), id: \.offset) { _, a in
            VStack(alignment: .leading, spacing: 5) {
                Text("\(SkyNews.pref(a.0))　最大\(SkyQuake.word(a.1))").font(.system(size: 16, weight: .semibold))
                ForEach(groups(a.2), id: \.0) { s, names in
                    HStack(alignment: .top, spacing: 10) {
                        Text(SkyQuake.word(s)).font(.system(size: 14, weight: .bold)).foregroundStyle(.black.opacity(0.85)).frame(width: 34, height: 24).background(SkyQuake.color(s), in: Capsule())
                        Text(names).font(.system(size: 15)).lineSpacing(3).opacity(0.9)
                    }
                }
            }.padding(.top, 6)
        }
    }
    private func groups(_ l: [(String, String)]) -> [(String, String)] {
        ["7", "6+", "6-", "5+", "5-", "4", "3", "2", "1"].compactMap { s in
            let n = l.filter { $0.1 == s }.map { news.name($0.0) }.filter { !$0.isEmpty }
            return n.isEmpty ? nil : (s, n.joined(separator: "・"))
        }
    }
    private func big(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(k).font(.system(size: 13)).opacity(0.75); Text(v).font(.system(size: 27, weight: .light)).lineLimit(1).minimumScaleFactor(0.6) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
