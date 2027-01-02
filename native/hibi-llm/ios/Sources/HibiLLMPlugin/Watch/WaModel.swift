import SwiftUI
import WebKit

/// 一覧に並ぶもの（動画・ショート・チャンネル）
struct WaItem: Codable, Hashable, Identifiable {
    var kind = "video"
    var id = ""
    var title = ""
    var by = ""
    var byId = ""
    var byArt = ""
    var art = ""
    var dur = ""
    var views = ""
    var when = ""
    var live = false
    // ショートを開いたときに分かること
    var liked: Bool?
    var comments: String?
    /// 見たところまで（%）・たて長か・履歴から消すための印
    var pct: Int?
    var tall: Bool?
    var forget: String?
    /// ミックスのはじめの動画 ／ 投稿についている写真（2枚以上）・アンケート・動画
    var lead: String?
    var pics: [String]?
    var poll: [String]?
    var clip: String?

    /// YouTube が自動で作る、終わりのない再生リスト
    var isMix: Bool { kind == "playlist" && id.hasPrefix("RD") }

    var share: URL {
        let to: String
        switch kind {
        case "playlist":
            if isMix, let lead, !lead.isEmpty { to = "https://www.youtube.com/watch?v=\(lead)&list=\(id)" } else { to = "https://www.youtube.com/playlist?list=\(id)" }
        case "post": to = "https://www.youtube.com/post/\(id)"
        case "channel": to = "https://www.youtube.com/channel/\(id)"
        default: to = kind == "short" || tall == true ? "https://www.youtube.com/shorts/\(id)" : "https://youtu.be/\(id)"
        }
        return URL(string: to) ?? URL(string: "https://www.youtube.com/")!
    }
    /// 「名前・3 日前・12:02」のような1行
    var line: String { [by, live ? "ライブ配信中" : when, dur].filter { !$0.isEmpty }.joined(separator: "・") }
    var isTall: Bool { kind == "short" || kind == "video" && tall == true }
    /// たて長の動画を、ショートとして
    var asShort: WaItem { var s = self; s.kind = "short"; s.dur = ""; return s }
    /// 大きい絵から順に
    var arts: [URL] {
        let all = kind == "video" ? ["https://i.ytimg.com/vi/\(id)/hq720.jpg", "https://i.ytimg.com/vi/\(id)/mqdefault.jpg", art] : kind == "short" ? [art, "https://i.ytimg.com/vi/\(id)/oardefault.jpg", "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"] : [art]
        return all.compactMap { $0.isEmpty ? nil : URL(string: $0) }
    }
}

struct WaPage: Codable {
    struct Chip: Codable, Hashable { var title: String; var token: String; var on: Bool }
    var items: [WaItem] = []
    var chips: [Chip] = []
    var cont = ""
    /// 見出しのついたまとまり（チャンネルのホーム・履歴の日付）と、見出しの前にあった数
    var sections: [WaSection]?
    var loose: Int?
    var videos: [WaItem] { items.filter { $0.kind == "video" } }
    var shorts: [WaItem] { items.filter { $0.kind == "short" } }
    /// たて長のもの（ショートの形にそろえて）
    var tallOnes: [WaItem] { items.filter(\.isTall).map { $0.kind == "short" ? $0 : $0.asShort } }
    /// ミックス・再生リスト・投稿
    var others: [WaItem] { items.filter { $0.kind == "playlist" || $0.kind == "post" } }
}

struct WaSection: Codable, Hashable { var title: String; var to = ""; var items: [WaItem] }

/// チャンネルの頭の部分
struct WaChannelInfo: Codable {
    struct Tab: Codable, Hashable { var title: String; var params: String; var kind: String; var on: Bool }
    var id = "", title = "", art = "", banner = "", handle = "", subs = "", count = "", desc = "", link = ""
    var subbed = false
    var tabs: [Tab] = []
    var page = WaPage()
}

struct WaChapter: Codable, Hashable, Identifiable { var t: Double; var title: String; var art = ""; var id: Double { t } }

/// この iPhone で見たもの（YouTube にログインしていないときの履歴）
struct WaSeen: Codable, Hashable { var item: WaItem; var at: Date }

/// 重ねて開く画面
struct WaPath: Hashable, Identifiable {
    enum Kind { case channel, list, history }
    var kind: Kind
    var to = "", title = "", art = "", lead = ""
    let id = UUID()
}

/// 動画の説明と、次に見るもの
struct WaDetail: Codable {
    var title = "", views = "", when = "", desc = "", byId = "", subs = "", likes = ""
    var liked = false, subbed = false
    var comments = ""
    var chapters: [WaChapter]?
    var items: [WaItem] = []
    var cont = ""
}

struct WaComment: Codable, Identifiable, Hashable { var id: String; var by: String; var art: String; var text: String; var when: String; var likes: String; var replies: String; var byId: String?; var more: String? }
struct WaComments: Codable { var items: [WaComment]; var cont: String }

/// ジャンル：YouTube がくれたもの（token）か、言葉で探すもの
struct WaGenre: Hashable, Identifiable {
    var title: String
    var token = ""
    var mine = false
    /// 自分の棚（新作・つづき・あとで）は、印のほうで見分ける
    var own: Bool { token.hasPrefix("#") }
    var id: String { own ? token : (mine ? "+" : "") + title }
    static let all = WaGenre(title: "すべて")
    static let fresh = WaGenre(title: "新作", token: "#new"), going = WaGenre(title: "つづき", token: "#going"), later = WaGenre(title: "あとで", token: "#later")
}

/// 途中まで見た動画
struct WaGoing: Codable, Hashable, Identifiable { var item: WaItem; var t: Double; var d: Double; var id: String { item.id } }

/// 見ている最中の動画（途中でアプリごと終わらされたとき、次に開くところ）
struct WaNow: Codable {
    var item: WaItem; var t: Double; var d: Double; var wide: Bool; var at: Date
    func fresh(_ now: Date) -> Bool { let ago = now.timeIntervalSince(at); return !item.id.isEmpty && ago > -60 && ago < 3 * 3600 }
}

/// ホームなどで開く、本物のサイト
enum WaPlace: String, CaseIterable {
    case instagram, x, threads, dm, reels, tiktok
    static let homes: [WaPlace] = [.instagram, .x, .threads]
    var label: String { switch self { case .instagram: "Instagram"; case .x: "X"; case .threads: "Threads"; case .dm: "メッセージ"; case .reels: "リール"; case .tiktok: "TikTok" } }
    var url: URL {
        switch self {
        case .instagram: URL(string: "https://www.instagram.com/")!
        case .x: URL(string: "https://x.com/home")!
        case .threads: URL(string: "https://www.threads.com/")!
        case .dm: URL(string: "https://www.instagram.com/direct/inbox/")!
        case .reels: URL(string: "https://www.instagram.com/reels/")!
        case .tiktok: URL(string: "https://www.tiktok.com/foryou")!
        }
    }
    /// 下のバーを隠したかわりに、メニューから行けるところ
    var links: [(String, String, URL)] {
        switch self {
        case .instagram: [("お知らせ", "heart", URL(string: "https://www.instagram.com/notifications/")!), ("見つける", "magnifyingglass", URL(string: "https://www.instagram.com/explore/")!)]
        case .x: [("お知らせ", "bell", URL(string: "https://x.com/notifications")!), ("ポストする", "square.and.pencil", URL(string: "https://x.com/compose/post")!), ("ブックマーク", "bookmark", URL(string: "https://x.com/i/bookmarks")!), ("検索", "magnifyingglass", URL(string: "https://x.com/explore")!)]
        case .threads: [("お知らせ", "heart", URL(string: "https://www.threads.com/activity")!), ("検索", "magnifyingglass", URL(string: "https://www.threads.com/search")!)]
        case .tiktok: [("おすすめ", "sparkles", URL(string: "https://www.tiktok.com/foryou")!), ("フォロー中", "person.2", URL(string: "https://www.tiktok.com/following")!), ("検索", "magnifyingglass", URL(string: "https://www.tiktok.com/search")!), ("ログイン", "person.crop.circle", URL(string: "https://www.tiktok.com/login")!)]
        case .dm, .reels: []
        }
    }
    func search(_ q: String) -> URL? {
        let base: (String, [URLQueryItem])
        switch self {
        case .x: base = ("https://x.com/search", [.init(name: "q", value: q)])
        case .threads: base = ("https://www.threads.com/search", [.init(name: "q", value: q)])
        case .instagram: base = ("https://www.instagram.com/explore/search/keyword/", [.init(name: "q", value: q)])
        default: return nil
        }
        var c = URLComponents(string: base.0); c?.queryItems = base.1; return c?.url
    }
}

@MainActor
@Observable
final class WaModel {
    enum Tab: Int, CaseIterable {
        case home, video, short, dm, search
        var symbol: String { ["house", "play.rectangle", "play.rectangle.on.rectangle.angled", "paperplane", "magnifyingglass"][rawValue] }
        var label: String { ["ホーム", "動画", "短い動画", "メッセージ", "検索"][rawValue] }
    }
    enum Quality: String, CaseIterable {
        case best = "highres", full = "hd1080", hd = "hd720", save = "large"
        var label: String { switch self { case .best: "いちばんきれい"; case .full: "1080p まで"; case .hd: "720p まで"; case .save: "480p まで（通信を節約）" } }
    }
    private static let page = URL(string: "https://m.youtube.com/")!

    /// 一覧を取ってくるページと、映すページ。別々にして、一覧を読んでいても映像が止まらないようにする
    @ObservationIgnored let desk = MuEngine(home: WaModel.page, scripts: [WaScript.source])
    @ObservationIgnored let film = MuEngine(home: WaModel.page, scripts: [WaScript.source])
    @ObservationIgnored private let store = OrbitEmbed.defaults
    @ObservationIgnored private(set) var sites: [WaPlace: WaSite] = [:]

    // 画面
    var tab = Tab.video { didSet { if tab != oldValue { moved(from: oldValue) } } }
    var place = WaPlace.instagram { didSet { rest() } }
    /// 短い動画の画面に出している本物のサイト（リールか TikTok）。nil なら YouTube のショート
    var clip: WaPlace? { didSet { if clip != oldValue { rest(); if tab == .short { if reels { pause() } else if oldValue != nil { showShort() } } } } }
    var reels: Bool { clip != nil }
    /// リールのサイトが、画面の下をどれだけ空けるか（開いているあいだに測る）
    var reelGap = CGFloat(OrbitEmbed.defaults.object(forKey: "wa.reelGap") as? Double ?? 46) { didSet { OrbitEmbed.defaults.set(Double(reelGap), forKey: "wa.reelGap") } }
    /// 文字を打っている・やりとりの画面を開いているあいだは、下のバーを引っこめる
    var typing = false
    var chatting = false
    /// Instagram のストーリーを見ている（ホーム）：下に返信といいねの段があるので、こちらのバーを引っこめて、画面を広く使う
    var story = false
    var inStory: Bool { story && tab == .home && place == .instagram && path.isEmpty }
    var unread = 0
    private(set) var open = false
    private(set) var toast: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    // 一覧
    private(set) var home = WaPage()
    private(set) var homeState = "" // "" まだ ／ ok ／ それ以外は知らせる言葉
    private(set) var signedIn = false
    private(set) var given: [WaGenre] = []
    private(set) var mine: [WaGenre] = []
    private(set) var order: [String] = []
    private(set) var rows: [String: WaPage] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    private(set) var searches: [String] = []
    private(set) var going: [WaGoing] = []
    private(set) var later: [WaItem] = []
    private(set) var seenLog: [WaSeen] = []
    private(set) var channels: [String: WaChannelInfo] = [:]
    /// 読み込めなかったときの言葉（画面の印 → 言葉）
    private(set) var trouble: [String: String] = [:]

    /// 重ねて開いている画面（チャンネル・再生リスト・履歴）
    private(set) var path: [WaPath] = []
    /// ショートを開く前に見ていたところ（戻るで帰る）
    private(set) var trail: [WaPath] = []
    @ObservationIgnored private var trailTab = Tab.video

    // いま映しているもの
    private(set) var current: WaItem?
    var wide = false // 動画の画面を広げているか（false なら下の小さなバー）
    private(set) var detail: WaDetail?
    private(set) var chapters: [WaChapter] = []
    func chapter(at t: Double) -> WaChapter? { chapters.last { $0.t <= t + 0.3 } }
    private(set) var playing = false
    /// 小窓（ピクチャ イン ピクチャ）で出ているか
    @ObservationIgnored private(set) var small = false
    /// Fire をしまっていても、見ている最中か
    var watching: Bool { playing || small }
    private(set) var waiting = false
    /// 映像が出はじめたか（出るまでは絵を見せておく）
    private(set) var shown = false
    private(set) var over = false
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var sharp = 0 // いまの画質（たての画素数）
    var quality = Quality.full { didSet { store.set(quality.rawValue, forKey: "wa.quality"); sharpen() } }
    /// 再生の速さ（ショートはいつも等倍）。長押ししているあいだは 2 倍
    private(set) var rate = 1.0
    private(set) var fast = false
    var speed: Double { let base = tab == .short ? 1 : rate; return fast ? max(2, base) : base }
    /// 低評価の数（動画の番号 → およその数）
    private(set) var dislikes: [String: Int] = [:]
    var showDislikes = true { didSet { store.set(showDislikes, forKey: "wa.dislikes"); if showDislikes, let id = loaded { countDislikes(id) } } }
    /// ショートを出さない（短い動画の画面は、リールだけになる）
    /// 動画の画面の形：片手（false）か、一覧（true）
    var asFeed = false { didSet { if asFeed != oldValue { store.set(asFeed, forKey: "wa.asFeed") } } }
    var hideShorts = false { didSet { guard hideShorts != oldValue else { return }; store.set(hideShorts, forKey: "wa.hideShorts"); clip = hideShorts ? .reels : nil } }
    @ObservationIgnored private var line: [WaItem] = []
    @ObservationIgnored private var heardAt = Date()
    @ObservationIgnored private var loaded: String?
    @ObservationIgnored private var turn = UUID()
    @ObservationIgnored private var keptAt = Date.distantPast
    @ObservationIgnored private var redrawnAt = Date.distantPast
    @ObservationIgnored private var markedAt = Date.distantPast

    // ショート
    private(set) var shorts: [WaItem] = []
    private(set) var shortsState = ""
    var shortID: String? { didSet { if shortID != oldValue { showShort() } } }
    @ObservationIgnored private var shortsCont = ""

    init() {
        mine = (store.stringArray(forKey: "wa.genres") ?? []).map { WaGenre(title: $0, mine: true) }
        order = store.stringArray(forKey: "wa.order") ?? []
        searches = store.stringArray(forKey: "wa.searches") ?? []
        going = load("wa.going") ?? []; later = load("wa.later") ?? []; seenLog = load("wa.seen") ?? []
        quality = store.string(forKey: "wa.quality").flatMap(Quality.init) ?? .full
        if store.object(forKey: "wa.dislikes") != nil { showDislikes = store.bool(forKey: "wa.dislikes") }
        asFeed = store.bool(forKey: "wa.asFeed"); hideShorts = store.bool(forKey: "wa.hideShorts"); clip = hideShorts ? .reels : nil
        film.onEvent = { [weak self] in self?.heard($0) }
        desk.onReady = { [weak self] in self?.signedIn = $0 }
    }

    private func load<T: Decodable>(_ key: String) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func save<T: Encodable>(_ value: T, _ key: String) { if let d = try? JSONEncoder().encode(value) { store.set(d, forKey: key) } }

    func say(_ text: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { toast = text }
        toastTask = Task { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { withAnimation(.easeOut) { toast = nil } } }
    }

    // MARK: 重ねて開く画面

    func go(_ p: WaPath) {
        if tab == .short { pause() }
        withAnimation(MuLook.spring) {
            wide = false
            if path.last?.kind != p.kind || path.last?.to != p.to { path.append(p) }
        }
    }
    func channel(_ id: String, _ name: String, _ art: String = "") { if !id.isEmpty { go(WaPath(kind: .channel, to: id, title: name, art: art)) } }

    /// 1つ戻る。戻るものがなければ false
    @discardableResult func back() -> Bool {
        if inStory { let s = site(.instagram); if s.web.canGoBack { s.web.goBack() } else { s.go(WaPlace.instagram.url) }; return true }
        if !path.isEmpty {
            withAnimation(MuLook.spring) { _ = path.removeLast() }
            if path.isEmpty, tab == .short, !reels { showShort() }
            return true
        }
        guard !trail.isEmpty, tab == .short else { return false }
        pause()
        let old = trail; trail = []
        withAnimation(MuLook.spring) { path = old; if trailTab != .short { tab = trailTab } }
        return true
    }
    func leaveAll() { trail = []; if !path.isEmpty { withAnimation(MuLook.spring) { path = [] } } }

    /// 種類に合わせて開く
    func pick(_ i: WaItem, after: [WaItem] = []) {
        switch i.kind {
        case "channel": channel(i.id, i.title, i.byArt)
        case "playlist": go(WaPath(kind: .list, to: i.id, title: i.title, art: i.art, lead: i.lead ?? ""))
        case "short": openShort(i, after: after)
        case "post": break
        default: if i.tall == true { openShort(i.asShort) } else { play(i, then: after) }
        }
    }

    // MARK: 開く・閉じる

    /// 見ている最中の印。見ているあいだだけ置き、自分で止めた・閉じた・見終わったときは、すぐに消す。
    /// だから次に開いたときに残っていれば、見ている途中でアプリごと終わらされた、ということ
    private func mark() {
        guard tab != .short, let item = current, loaded == item.id else { return unmark() }
        guard Date().timeIntervalSince(markedAt) > 5 else { return }
        markedAt = Date()
        save(WaNow(item: item, t: item.live ? 0 : position, d: item.live ? 0 : duration, wide: wide || small, at: markedAt), "wa.now")
    }
    func unmark() { markedAt = .distantPast; store.removeObject(forKey: "wa.now") }

    /// 途中で終わらされていたら、その動画の画面から始める。鳴らすのは、再生を押してから。戻すのは1回だけで、3時間より前のものには戻らない
    func revive() {
        let old: WaNow? = load("wa.now"); unmark()
        guard let old, old.fresh(Date()) else { return }
        current = old.item; position = old.t; duration = old.d; wide = old.wide
        learn(old.item)
    }

    /// 動画を流したまま別のアプリへ移って、しばらくたったとき：見えていないサイトのページを片づけて、メモリを空ける
    func lighten() {
        let front: WaPlace? = tab == .home ? place : tab == .dm ? .dm : tab == .short ? clip : nil
        for (p, s) in sites where p != front { s.shut(); sites[p] = nil }
    }

    func opened() { open = true; rest(); if tab == .short, !reels { showShort() } }
    func shut() {
        closed()
        desk.shut(); film.shut()
        for s in sites.values { s.shut() }
        sites = [:]
    }
    func closed() { open = false; rest(); pause() }

    private func moved(from old: Tab) {
        typing = false
        if old == .short { pause(); loaded = nil; shown = false; if hideShorts, clip == nil { clip = .reels } }
        if tab == .short { keep(); pause(); if !reels { showShort() } }
        rest()
    }

    /// 見えていないサイトは、音と映像を止めておく
    private func rest() {
        let front: WaPlace? = !open ? nil : tab == .home ? place : tab == .dm ? .dm : tab == .short ? clip : nil
        for (p, s) in sites { s.web.setAllMediaPlaybackSuspended(p != front) }
        if front == .reels || front == .tiktok { MuHost.halt() }
    }

    func site(_ p: WaPlace) -> WaSite {
        if let s = sites[p] { return s }
        let s = WaSite(p, model: self); sites[p] = s; return s
    }

    func look(_ q: String, on p: WaPlace) {
        guard let url = p.search(q) else { return }
        place = p; tab = .home; site(p).go(url)
    }

    // MARK: 一覧

    /// ジャンルのボタン：自分で足したもの・YouTube がくれたもの。くれないときは、よくあるもの
    var genres: [WaGenre] {
        let usual = ["音楽", "ニュース", "野球", "ゲーム", "料理", "旅行", "アニメ", "動物"].map { WaGenre(title: $0) }
        let mid = given.count >= 3 ? given : given + usual.filter { u in !given.contains { $0.title == u.title } }
        let list = mine + mid.filter { g in !mine.contains { $0.title == g.title } }
        guard !order.isEmpty else { return [.all] + list }
        // 並べ替えたあと：覚えている順に。はじめて出てきたものは、もともとの場所のあたりに入れる
        var out = order.compactMap { id in list.first { $0.id == id } }
        for (i, g) in list.enumerated() where !out.contains(where: { $0.id == g.id }) { out.insert(g, at: min(i, out.count)) }
        return [.all] + out
    }

    var firstGenre: WaGenre { genres.dropFirst().first ?? WaGenre(title: "音楽") }
    /// 中身のある棚だけ
    var shelves: [WaGenre] { [.fresh] + (going.isEmpty ? [] : [.going]) + (later.isEmpty ? [] : [.later]) }
    /// おすすめが読めなかったときの言葉
    var badHome: String? { homeState == "ok" || homeState.isEmpty ? nil : homeState }

    /// そのボタンで並ぶ動画。まだ読んでいるときは nil
    func list(_ g: WaGenre) -> [WaItem]? {
        switch g {
        case .going: return going.map(\.item)
        case .later: return later
        case .fresh where signedIn:
            guard let s = rows["subs"] else { return nil }
            return s.videos
        case .all, .fresh:
            if !home.videos.isEmpty { return home.videos }
            return homeState == "ok" ? rows[firstGenre.id]?.videos : nil
        default: return rows[g.id]?.videos
        }
    }
    /// 動画ではないものが並ぶジャンル（ミックス・投稿）。動画が主なら nil
    func others(_ g: WaGenre) -> [WaItem]? {
        guard g != .all, !g.own, let p = rows[g.id], p.others.count > p.videos.count else { return nil }
        return p.items.filter { $0.kind != "channel" && $0.kind != "short" }
    }
    private func key(_ g: WaGenre) -> String? { g == .fresh ? "subs" : g.own ? nil : g == .all ? (home.videos.isEmpty ? firstGenre.id : "home") : g.id }
    func cont(_ g: WaGenre) -> String? { key(g).flatMap { $0 == "home" ? home.cont : rows[$0]?.cont }.flatMap { $0.isEmpty ? nil : $0 } }
    func moreList(_ g: WaGenre) async { if let k = key(g) { await more(k) } }

    /// 長押しして動かした：id のボタンを、target のボタンの場所へ（「すべて」はいつも左はし）
    func moveGenre(_ id: String, to target: String) {
        var now = genres.dropFirst().map(\.id)
        guard id != target, let from = now.firstIndex(of: id), let to = now.firstIndex(of: target) else { return }
        now.insert(now.remove(at: from), at: to)
        // いまは出ていないもの（YouTube が日によって変える）の場所も、手前のものに続けて覚えておく
        for (i, old) in order.enumerated() where !now.contains(old) {
            let at = i > 0 ? now.firstIndex(of: order[i - 1]).map { $0 + 1 } : 0
            now.insert(old, at: at ?? now.count)
        }
        order = Array(now.prefix(80))
        store.set(order, forKey: "wa.order")
    }

    func loadHome(force: Bool = false) async {
        guard force || homeState != "ok", !asking.contains("home") else { return }
        asking.insert("home"); defer { asking.remove("home") }
        homeState = ""
        do {
            if force { try await desk.reopen() }
            let p = try await desk.ask(WaPage.self, "return await __wa.home()")
            home = p; rows = [:]
            given = p.chips.filter { !$0.token.isEmpty && !$0.on }.map { WaGenre(title: $0.title, token: $0.token) }
            homeState = "ok"
        } catch { homeState = error.localizedDescription }
        if signedIn { await row("subs") { try await self.desk.ask(WaPage.self, "return await __wa.browse('FEsubscriptions', '')") } }
    }

    private func row(_ key: String, _ get: () async throws -> WaPage) async {
        guard rows[key] == nil, asking.insert(key).inserted else { return }
        defer { asking.remove(key) }
        if let p = try? await get() { rows[key] = p } else if !Task.isCancelled { rows[key] = WaPage() }
    }

    func loadGenre(_ g: WaGenre) async {
        await row(g.id) {
            if !g.token.isEmpty, let p = try? await self.desk.ask(WaPage.self, "return await __wa.more('browse', t)", ["t": g.token]), !p.videos.isEmpty || !p.others.isEmpty { return p }
            // 「ミックス」「投稿」は種類の名前なので、その言葉で探しても別のものになる
            if !g.token.isEmpty, ["ミックス", "投稿", "Mixes", "Posts"].contains(g.title) { return WaPage() }
            return try await self.search(g.title)
        }
    }

    // チャンネル：いちばん最初に開いたタブ（ふつうはホーム）は params なし
    static func key(_ id: String, _ tab: WaChannelInfo.Tab?) -> String { "c|\(id)|" + (tab.map { $0.on ? "" : $0.params } ?? "") }

    func loadChannel(_ id: String, _ tab: WaChannelInfo.Tab? = nil) async {
        let key = Self.key(id, tab)
        guard rows[key] == nil, asking.insert(key).inserted else { return }
        defer { asking.remove(key) }
        trouble[key] = nil
        do {
            let c = try await desk.ask(WaChannelInfo.self, "return await __wa.channel(id, p, '')", ["id": id, "p": tab.map { $0.on ? "" : $0.params } ?? ""])
            rows[key] = c.page
            if channels[id] == nil { withAnimation(.easeOut(duration: 0.2)) { channels[id] = c } }
        } catch { trouble[key] = error.localizedDescription }
    }
    /// 新しい順・人気・古い順
    func loadSort(_ key: String, _ chip: WaPage.Chip) async { await row(key + "|" + chip.title) { try await self.desk.ask(WaPage.self, "return await __wa.more('browse', t)", ["t": chip.token]) } }
    func searchChannel(_ id: String, _ q: String) async { await row("c|\(id)|?" + q) { try await self.desk.ask(WaChannelInfo.self, "return await __wa.channel(id, '', q)", ["id": id, "q": q]).page } }
    func loadList(_ id: String, lead: String = "") async {
        if id.hasPrefix("RD") { return await row("l|" + id) { try await self.desk.ask(WaPage.self, "return await __wa.mix(id, v, '')", ["id": id, "v": lead]) } }
        await row("l|" + id) { try await self.desk.ask(WaPage.self, "return await __wa.browse(id, '')", ["id": id.hasPrefix("VL") ? id : "VL" + id]) }
    }

    // 履歴：ログインしていれば YouTube のもの。していなければ、この iPhone で見たもの
    func loadHistory(_ q: String) async {
        let key = "h?" + q
        guard asking.insert(key).inserted else { return }
        defer { asking.remove(key) }
        trouble[key] = nil
        do {
            try await desk.open()
            guard signedIn else { return }
            rows[key] = try await desk.ask(WaPage.self, "return await __wa.history(q)", ["q": q])
        } catch { if rows[key] == nil { trouble[key] = error.localizedDescription } }
    }

    /// この iPhone で見たもの：日付ごとに
    func localHistory(_ q: String) -> [WaSection] {
        let cal = Calendar.current, words = q.lowercased()
        let hit = seenLog.filter { words.isEmpty || $0.item.title.lowercased().contains(words) || $0.item.by.lowercased().contains(words) }
        var out: [WaSection] = []
        for s in hit {
            let day = cal.isDateInToday(s.at) ? "今日" : cal.isDateInYesterday(s.at) ? "昨日" : s.at.formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "ja_JP")))
            if out.last?.title == day { out[out.count - 1].items.append(s.item) } else { out.append(WaSection(title: day, items: [s.item])) }
        }
        return out
    }

    func forgetSeen(_ item: WaItem) {
        withAnimation(MuLook.spring) {
            seenLog.removeAll { $0.item.id == item.id }
            for key in rows.keys where key.hasPrefix("h?") {
                rows[key]?.items.removeAll { $0.id == item.id }
                rows[key]?.sections = rows[key]?.sections?.compactMap { (part: WaSection) -> WaSection? in var s = part; s.items.removeAll { $0.id == item.id }; return s.items.isEmpty ? nil : s }
            }
        }
        save(seenLog, "wa.seen")
        guard let token = item.forget else { return }
        Task { do { try await desk.open(); _ = try await desk.run("return await __wa.forget(t)", ["t": token]); say("履歴から消しました") } catch { say("消せませんでした") } }
    }
    func clearSeen() { withAnimation { seenLog = [] }; save(seenLog, "wa.seen") }
    private func log(_ item: WaItem) {
        seenLog = Array(([WaSeen(item: item, at: Date())] + seenLog.filter { $0.item.id != item.id }).prefix(400))
        save(seenLog, "wa.seen")
    }

    func search(_ q: String) async throws -> WaPage { try await desk.ask(WaPage.self, "return await __wa.search(q, '')", ["q": q]) }

    /// 検索のショートだけの列（YouTube の「種類：ショート」）。取れなければ空で、ふつうの結果に混ざっていたものだけを使う
    func resultShorts(_ q: String) async {
        guard !hideShorts else { return }
        await row("?s|" + q) { var p = try await self.desk.ask(WaPage.self, "return await __wa.search(q, 'EgIQCQ==')", ["q": q]); if p.tallOnes.isEmpty { p = WaPage() }; return p }
    }
    /// 検索の結果を、上の列に出すショートと、下に並べるそのほかに分ける。ショートは nil のあいだ探している
    func sorted(_ q: String) -> (shorts: [WaItem]?, rest: [WaItem]) {
        let main = rows["?" + q] ?? WaPage(), rest = main.items.filter { !$0.isTall }
        guard !hideShorts else { return ([], rest) }
        guard let s = rows["?s|" + q] else { return (nil, rest) }
        var have = Set<String>(); return ((s.tallOnes + main.tallOnes).filter { have.insert($0.id).inserted }, rest)
    }
    func results(_ q: String) async { await row("?" + q) { try await self.search(q) } }

    /// 下まで来たので続きを。最初が検索なら検索の続き
    func more(_ key: String) async {
        let now = key == "home" ? home : rows[key] ?? WaPage()
        guard !now.cont.isEmpty, asking.insert(key + "…").inserted else { return }
        defer { asking.remove(key + "…") }
        var got: WaPage?
        for path in ["browse", "search"] {
            if let p = try? await desk.ask(WaPage.self, "return await __wa.more(p, t)", ["p": path, "t": now.cont]), !p.items.isEmpty { got = p; break }
        }
        var next = now; next.cont = got?.cont ?? ""
        let have = Set(now.items.map(\.id)); next.items += (got?.items ?? []).filter { !have.contains($0.id) }
        for s in got?.sections ?? [] { // 日付の続き
            var parts = next.sections ?? []
            if let last = parts.last, last.title == s.title {
                let old = Set(last.items.map(\.id)); parts[parts.count - 1].items += s.items.filter { !old.contains($0.id) }
            } else { parts.append(s) }
            next.sections = parts
        }
        if key == "home" { home = next } else { rows[key] = next }
    }

    func addGenre(_ text: String) -> WaGenre? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let g = WaGenre(title: t, mine: true)
        if !mine.contains(g) { mine.append(g); store.set(mine.map(\.title), forKey: "wa.genres") }
        return g
    }
    func dropGenre(_ g: WaGenre) { mine.removeAll { $0 == g }; rows[g.id] = nil; store.set(mine.map(\.title), forKey: "wa.genres") }

    func remember(_ q: String) { searches = Array(([q] + searches.filter { $0 != q }).prefix(12)); store.set(searches, forKey: "wa.searches") }
    func forget(_ q: String?) { searches = q == nil ? [] : searches.filter { $0 != q }; store.set(searches, forKey: "wa.searches") }

    /// 打っている途中の候補（送るのは打った言葉だけ）
    static func suggest(_ q: String) async -> [String] {
        var c = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")
        c?.queryItems = [.init(name: "client", value: "firefox"), .init(name: "ds", value: "yt"), .init(name: "hl", value: "ja"), .init(name: "oe", value: "utf-8"), .init(name: "q", value: q)]
        guard let url = c?.url, let (data, _) = try? await URLSession.shared.data(from: url), let all = try? JSONSerialization.jsonObject(with: data) as? [Any], all.count > 1 else { return [] }
        return all[1] as? [String] ?? []
    }

    func isLater(_ i: WaItem) -> Bool { later.contains { $0.id == i.id } }
    func toggleLater(_ i: WaItem) {
        let on = !isLater(i)
        later = on ? [i] + later : later.filter { $0.id != i.id }
        save(later, "wa.later"); say(on ? "あとで見るに入れました" : "あとで見るから外しました")
    }
    func dropGoing(_ id: String) { going.removeAll { $0.id == id }; save(going, "wa.going") }
    func share(of id: String) -> Double? { going.first { $0.id == id }.map { $0.d > 0 ? $0.t / $0.d : 0 } }

    // MARK: 動画

    /// then：ミックスから開いたとき、このあとに続く動画
    func play(_ item: WaItem, then: [WaItem] = []) {
        guard item.kind == "video" else { return }
        line = then.filter { $0.kind == "video" }
        if tab == .short { tab = .video }
        if item.id == current?.id, loaded == item.id { withAnimation(MuLook.spring) { wide = true }; if !playing { toggle() }; return }
        keep()
        current = item; detail = nil; chapters = []
        withAnimation(MuLook.spring) { wide = true }
        start(item, at: going.first { $0.id == item.id }?.t ?? 0)
        learn(item)
    }

    /// 説明・関連する動画・チャプター
    private func learn(_ item: WaItem) {
        Task {
            let d = try? await desk.ask(WaDetail.self, "return await __wa.watch(id)", ["id": item.id])
            guard current?.id == item.id else { return }
            withAnimation(.easeOut(duration: 0.2)) { detail = d ?? WaDetail(); chapters = WaTime.chapters(detail) }
        }
    }

    func stop() { keep(); pause(); small = false; withAnimation(MuLook.spring) { current = nil; wide = false }; loaded = nil; shown = false; line = [] }

    /// 映像を出し直す：いまの場所から読み込み直す
    func again() {
        guard let item = tab == .short ? shorts.first(where: { $0.id == shortID }) : current else { return }
        redrawnAt = Date(); film.front?.claim()
        start(item, at: tab == .short || item.live ? 0 : time(at: Date()), loop: tab == .short)
    }

    private func start(_ item: WaItem, at: Double, loop: Bool = false) {
        MuHost.halt()
        let mark = UUID(); turn = mark; fast = false; unmark()
        countDislikes(item.id); log(item)
        loaded = item.id; playing = true; waiting = true; shown = false; over = false; position = at; duration = 0; sharp = 0; heardAt = Date()
        let info: [String: Any] = ["id": item.id, "title": item.title, "artist": item.by, "album": "", "art": item.arts.first?.absoluteString ?? ""]
        Task {
            do {
                // 最初の1本は、その動画のページを直接開く（いちばん確実）
                if film.webView.url == nil { film.home = URL(string: "https://m.youtube.com/watch?v=\(item.id)")! }
                try await film.open()
                guard mark == turn else { return }
                guard await film.readyPlayer(for: item.id), mark == turn else { if mark == turn { throw MuEngine.Problem.page("プレーヤーを開けませんでした") }; return }
                // 閉じた・止めたあとに始まらないように
                guard playing else { waiting = false; loaded = nil; return }
                if film.webView.superview is MuScreen.Holder { try await film.run("__mu.stage(true)") } // 映像の置き場所のほうが、ページより先にできている
                try await film.run("__mu.rate(r)", ["r": speed])
                try await film.run("__mu.play(it, after, at)", ["it": info, "after": loop ? Array(repeating: info, count: 5) : [], "at": at])
            } catch { if mark == turn { playing = false; waiting = false; loaded = nil; say(error.localizedDescription) } }
        }
    }

    func toggle() {
        let item = tab == .short ? shorts.first { $0.id == shortID } : current
        guard let item else { return }
        if loaded != item.id { return start(item, at: tab == .short ? 0 : position, loop: tab == .short) }
        if over { over = false; seek(0) }
        playing.toggle(); let on = playing
        if on { MuHost.halt() } else { unmark() }
        Task { try? await film.run(on ? "__mu.resume()" : "__mu.pause()") }
    }

    func pause() { unmark(); guard playing || waiting else { return }; playing = false; waiting = false; Task { try? await film.run("window.__mu && __mu.pause()") } }
    func seek(_ t: Double) { position = max(0, t); heardAt = Date(); over = false; let to = position; Task { try? await film.run("__mu.seek(t)", ["t": to]) } }
    /// コメントや説明の時刻・チャプターを押した：その場面へ
    func jump(_ t: Double) {
        Haptic.tap()
        guard loaded != nil else { position = t; return toggle() }
        seek(duration > 0 ? min(t, max(0, duration - 1)) : t)
        if !playing { toggle() }
    }
    func skip(_ by: Double) { guard duration > 0 else { return }; seek(min(max(0, time(at: Date()) + by), max(0, duration - 1))) }
    func fullScreen() { Task { try? await film.run("__mu.full()") } }
    func pictureInPicture() {
        Task { let r = try? await film.run(MediaKeeper.pictureInPicture, world: .defaultClient) as? String; if r != "on", r != "off" { say("小窓にできませんでした") } }
    }
    func time(at now: Date) -> Double { playing && !waiting ? min(position + max(0, now.timeIntervalSince(heardAt)) * speed, max(duration, position)) : position }

    // MARK: 速さ

    func setRate(_ r: Double) { pace { rate = r } }
    /// 長押しの始まりと終わり
    func hold(_ on: Bool) {
        guard on != fast, !on || (playing && shown) else { return }
        if on { Haptic.firm() }
        withAnimation(.easeOut(duration: 0.15)) { pace { fast = on } }
    }
    private func pace(_ change: () -> Void) {
        let now = Date(); position = time(at: now); heardAt = now
        change()
        let r = speed
        Task { _ = try? await film.run("window.__mu && __mu.rate(r)", ["r": r]) }
    }

    // MARK: 低評価の数

    private func countDislikes(_ id: String) {
        guard showDislikes, dislikes[id] == nil, asking.insert("d" + id).inserted else { return }
        Task {
            defer { asking.remove("d" + id) }
            guard let n = await WaDislikes.count(id) else { return }
            withAnimation(.easeOut(duration: 0.2)) { dislikes[id] = n }
        }
    }
    /// 出すことにしていて、数が分かっているときだけ
    func dislikeText(_ id: String) -> String? { showDislikes ? dislikes[id].map(WaDislikes.short) : nil }
    func aboutDislikes() { say("低評価は、有志のデータ（Return YouTube Dislike）からのおよその数です") }

    private func sharpen() {
        guard let id = loaded else { return }
        let max = quality.rawValue
        Task {
            struct Look: Decodable { var size: Int }
            for wait in [0.0, 2.5, 6] {
                try? await Task.sleep(for: .seconds(wait))
                guard loaded == id, let text = try? await film.run("return __wa.quality(m)", ["m": max]) as? String, let l = try? JSONDecoder().decode(Look.self, from: Data(text.utf8)) else { return }
                if loaded == id, l.size > 0 { sharp = l.size }
            }
        }
    }

    /// どこまで見たかを残す（見終わったもの・見はじめたばかりのものは残さない）
    private func keep() {
        guard let item = current, loaded == item.id, duration > 60, !item.live else { return }
        keptAt = Date()
        going.removeAll { $0.id == item.id }
        if position > 15, position < duration * 0.95 { going = Array(([WaGoing(item: item, t: position, d: duration)] + going).prefix(30)) }
        save(going, "wa.going")
    }

    /// ミックスの次の1本へ。続きがなければ false
    @discardableResult private func follow() -> Bool {
        guard let n = line.first else { return false }
        let big = wide
        play(n, then: Array(line.dropFirst())); if !big { wide = false }
        return true
    }

    private func heard(_ e: [String: Any]) {
        switch e["name"] as? String ?? "" {
        case "moved": over = false; Task { await reloop() }
        case "ended": if tab != .short { over = true; playing = false; waiting = false; position = duration; unmark(); keep(); follow() }
        case "next": if tab == .short { nextShort() } else if !follow(), let n = detail?.items.first(where: { $0.kind == "video" }) { play(n) }
        case "previous": seek(0)
        case "dark": // 映像だけ止まっている：同じところから開き直す（続けては、しない）
            guard e["want"] as? String == loaded, playing, Date().timeIntervalSince(redrawnAt) > 60 else { return }
            again()
        case "lost": loaded = nil; small = false; playing = false; waiting = false; shown = false
        case "fail":
            guard e["want"] as? String == loaded else { return }
            unmark(); playing = false; waiting = false; say("再生できませんでした" + ((e["why"] as? String).map { "（\($0)）" } ?? ""))
        default:
            let was = small; small = e["pip"] as? Bool ?? false
            guard e["want"] as? String == loaded, e["ad"] as? Bool != true else { return }
            if let id = e["id"] as? String, !id.isEmpty, id != loaded { return }
            let t = e["t"] as? Double ?? 0
            position = t; heardAt = Date(); if let d = e["d"] as? Double, d > 0 { duration = d }
            playing = e["on"] as? Bool ?? false; waiting = e["wait"] as? Bool ?? false
            if !shown, t > 0.05 { withAnimation(.easeOut(duration: 0.15)) { shown = true }; sharpen() }
            // 画面を離れたあとに始まってしまったもの
            if playing, !open, !shown { pause() }
            // Fire をしまったまま、小窓だけを閉じた：見えないところで鳴り続けないように
            if playing, !open, was, !small { pause() }
            if playing { mark() } else { unmark() }
            if Date().timeIntervalSince(keptAt) > 8 { keep() }
        }
    }

    // MARK: 説明・登録・高評価

    func like(_ id: String, _ on: Bool) {
        guard signedIn else { return say("高評価は、YouTube にログインすると使えます") }
        if current?.id == id { detail?.liked = on }
        if let i = shorts.firstIndex(where: { $0.id == id }) { shorts[i].liked = on }
        Task { do { try await desk.open(); try await desk.run("return await __mu.like(id, on)", ["id": id, "on": on]) } catch { say("送れませんでした") } }
    }
    func subscribe(_ id: String, _ on: Bool) {
        guard signedIn else { return say("チャンネル登録は、YouTube にログインすると使えます") }
        if detail?.byId == id { detail?.subbed = on }
        channels[id]?.subbed = on
        Task { do { try await desk.open(); try await desk.run("return await __wa.subscribe(id, on)", ["id": id, "on": on]) } catch { say("送れませんでした") } }
    }
    func comments(_ token: String) async throws -> WaComments { try await desk.ask(WaComments.self, "return await __wa.comments(t)", ["t": token]) }

    // MARK: ショート

    func loadShorts() async {
        guard !hideShorts, asking.insert("shorts").inserted else { return }
        defer { asking.remove("shorts") }
        if shorts.isEmpty { shortsState = "" }
        do {
            let p = try await desk.ask(WaPage.self, "return await __wa.shorts(t)", ["t": shortsCont])
            let have = Set(shorts.map(\.id)); shorts += p.items.filter { !have.contains($0.id) }; shortsCont = p.cont
            shortsState = shorts.isEmpty ? "ショートが見つかりませんでした" : "ok"
            if shortID == nil, tab == .short { shortID = shorts.first?.id }
        } catch { if shorts.isEmpty { shortsState = error.localizedDescription } }
    }

    /// 並んだショートから開く。チャンネルの一覧からなら、そのチャンネルのほかのショートが続く
    func openShort(_ item: WaItem, after: [WaItem] = []) {
        if !path.isEmpty { trail = path; trailTab = tab; path = [] } else { trail = [] }
        let next = [item] + after.filter { $0.id != item.id }, have = Set(next.map(\.id)), same = shortID == item.id
        shorts = next + shorts.filter { !have.contains($0.id) }; shortsState = "ok"
        wide = false
        shortID = item.id; clip = nil
        if tab != .short { tab = .short } else if same { showShort() }
    }

    private func showShort() {
        guard open, path.isEmpty, tab == .short, !reels, let id = shortID, let i = shorts.firstIndex(where: { $0.id == id }) else { return }
        if loaded == id { if !playing { toggle() }; return } // リールから戻ったとき
        start(shorts[i], at: 0, loop: true)
        if i >= shorts.count - 4 { Task { await loadShorts() } }
        for n in [i, i + 1] where shorts.indices.contains(n) && shorts[n].comments == nil { fillShort(shorts[n].id) }
    }

    /// 題名・チャンネル・コメントの印など
    func fillShort(_ id: String) {
        guard asking.insert("s" + id).inserted else { return }
        Task {
            defer { asking.remove("s" + id) }
            guard let got = try? await desk.ask(WaItem.self, "return await __wa.short(id)", ["id": id]), let i = shorts.firstIndex(where: { $0.id == id }) else { return }
            var it = got; if it.art.isEmpty { it.art = shorts[i].art }; if it.title.isEmpty { it.title = shorts[i].title }; it.comments = got.comments ?? ""
            shorts[i] = it
            if let k = seenLog.firstIndex(where: { $0.item.id == id }) { seenLog[k].item = it; save(seenLog, "wa.seen") }
        }
    }

    func nextShort() { if let i = shorts.firstIndex(where: { $0.id == shortID }), shorts.indices.contains(i + 1) { withAnimation { shortID = shorts[i + 1].id } } }

    /// ショートは同じものをくり返す
    private func reloop() async {
        guard tab == .short, let it = shorts.first(where: { $0.id == loaded }) else { return }
        let info = ["id": it.id, "title": it.title, "artist": it.by, "album": "", "art": it.arts.first?.absoluteString ?? ""]
        _ = try? await film.run("__mu.next(list, now)", ["list": Array(repeating: info, count: 5), "now": it.id])
    }
}
