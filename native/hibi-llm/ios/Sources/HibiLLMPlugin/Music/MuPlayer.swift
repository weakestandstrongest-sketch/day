import SwiftUI
import UIKit

struct MuEntry: Identifiable, Hashable { let id = UUID(); var item: MuItem; /// 自動再生で足した曲
    var auto = false }

enum MuRepeat: Int { case off, all, one }

/// ミュージックの中身：鳴っている曲・再生キュー・歌詞・お気に入り・履歴
@MainActor
@Observable
final class MuPlayer {
    @ObservationIgnored let engine = MuEngine(scripts: [MuListen.source])
    /// 曲の強弱が届いた（曲の番号、0.02秒きざみの始まり、低い音、細かい音）。レコードの画面が受け取る
    @ObservationIgnored var onSound: ((String, Int, [Int], [Int]) -> Void)?
    @ObservationIgnored private let store = OrbitEmbed.defaults

    // 再生
    private(set) var queue: [MuEntry] = []
    private(set) var index = 0
    /// 「○○から再生中」
    private(set) var source = ""
    private(set) var playing = false
    private(set) var waiting = false
    private(set) var duration = 0.0
    private(set) var position = 0.0
    @ObservationIgnored private var heardAt = Date()
    private(set) var shuffled = false
    private(set) var repeats = MuRepeat.off
    var autoplay = true { didSet { store.set(autoplay, forKey: "mu.autoplay"); if autoplay { cleared = false; topUp() } } }
    /// 「消去」した。次に何かをかけるまでは、似た曲を足さない（自動再生の設定はそのまま）
    private(set) var cleared = false
    private(set) var rate = 1.0
    /// 動画のある曲で、映像を見るか（ヘッドホンの印を選ぶとジャケットになる）
    private(set) var wantsVideo = true
    /// ひび手帳の上に出ているあいだだけ、映像を再生画面に置く（閉じたら、鳴らすだけに戻す）
    var onStage = true
    @ObservationIgnored private var paired: Set<String> = []
    var showsVideo: Bool { wantsVideo && current?.isVideo == true }
    /// 「曲／動画」の切りかえを出すか
    var hasVideo: Bool { current?.isVideo == true || current?.pair?.first?.isVideo == true }
    @ObservationIgnored private var plain: [MuEntry] = []
    @ObservationIgnored private var moreQueue = ""
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var toppingUp: UUID?
    @ObservationIgnored private var loadedID: String?
    @ObservationIgnored private var session = UUID()
    /// いま始めようとしている曲の印。用意ができる前に止めたら替えて、あとから鳴り出さないようにする
    @ObservationIgnored private var starting = UUID()

    // 歌詞
    private(set) var lyrics: [MuLine] = [] { didSet { planJapanese() } }
    private(set) var lyricsState = "" // "" 読み込み中・あり ／ それ以外は知らせる言葉
    @ObservationIgnored private var lyricsFor = ""
    /// どこの歌詞か（歌詞の下に小さく出す）
    private(set) var lyricsSource = ""
    /// auto / official / none / LRCLIB の番号
    private(set) var lyricsChoice = "auto"
    private(set) var officialLyrics = ""
    /// 歌詞の日本語訳を出すか
    private(set) var wantsJapanese = false
    /// 訳（もとの行 → 日本語）。一度訳した曲は、次から待たずに出る
    private(set) var japanese: [String: String] = [:]
    /// まだ訳のない行（空なら、頼むことはない）
    private(set) var japaneseWork: [MuTongue.Group] = []
    /// 日本語ではない歌詞か（「訳」のボタンを出すか）
    private(set) var foreign = false
    /// 訳しかた："ai"（入っていれば翻訳用のAI。kotozute と同じデータ）／"apple"（iPhoneの翻訳）
    private(set) var japaneseWay = "ai"
    var japaneseAI: Bool { japaneseWay == "ai" && Tongue.shared.ready }
    struct Japanese: Codable { var song: String; var lines: [String: String]; var ai: Bool? }
    @ObservationIgnored private var japaneseKept: [Japanese] = []
    @ObservationIgnored private var lyricPicks: [LyricPick] = []

    // 保存しておくもの
    private(set) var favorites: [MuItem] = []
    private(set) var history: [MuItem] = []
    private(set) var searches: [String] = []
    /// YouTube Music で高く評価した曲の番号（ログインしているあいだ）
    private(set) var liked: Set<String> = []
    /// この起動のあいだに、ここで付けた・外したもの（一覧や番号の控えが古くても、こちらを正しいとする）
    private var marked: [String: Bool] = [:]
    @ObservationIgnored private var likedAt = Date.distantPast

    // 画面
    var signedIn = false
    var account = ""
    var accountArt = ""
    var showPlayer = false
    /// ライブラリの「レコード棚」から：再生画面をレコードで開く
    var wantsRecord = false
    var toast: String?
    /// プレイリストに入れようとしている曲（入っているあいだ、選ぶ画面が出る）
    var adding: MuItem?
    /// いまプレイリストから外した曲（開いている一覧からも消す）
    struct Removed: Equatable { var list: String; var song: String; var entry: String?; var id = UUID() }
    private(set) var removed: Removed?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// スリープタイマー：この時刻に止める／この曲で止める
    private(set) var sleepAt: Date?
    private(set) var sleepAfterSong = false
    @ObservationIgnored private var sleepTask: Task<Void, Never>?

    var current: MuItem? { queue.indices.contains(index) ? queue[index].item : nil }
    /// 1曲やミックスから始めた：∞ を押していなくても、おすすめの曲がずっと続く（YouTube Music と同じ）
    private(set) var radioOn = false
    var goesOn: Bool { (autoplay || radioOn) && !cleared }
    func toggleGoesOn() { if goesOn { radioOn = false; autoplay = false } else { autoplay = true } }
    var upcoming: ArraySlice<MuEntry> { index + 1 < queue.count ? queue[(index + 1)...] : [] }

    init() {
        func read<T: Decodable>(_ key: String, _ type: T.Type) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) } }
        favorites = read("mu.favorites", [MuItem].self) ?? []
        history = read("mu.history", [MuItem].self) ?? []
        liked = Set(store.stringArray(forKey: "mu.liked") ?? [])
        lyricPicks = read("mu.lyricPicks", [LyricPick].self) ?? []
        japaneseKept = read("mu.japanese", [Japanese].self) ?? []; wantsJapanese = store.bool(forKey: "mu.wantsJapanese"); japaneseWay = store.string(forKey: "mu.japaneseWay") ?? "ai"
        searches = store.stringArray(forKey: "mu.searches") ?? []
        autoplay = store.object(forKey: "mu.autoplay") as? Bool ?? true
        wantsVideo = store.object(forKey: "mu.video") as? Bool ?? true
        // 前に聴いていたところ（鳴らしはしない）
        if let saved = read("mu.queue", [MuItem].self), !saved.isEmpty {
            queue = saved.map { MuEntry(item: $0.plain) }
            index = min(max(0, store.integer(forKey: "mu.index")), saved.count - 1)
            source = store.string(forKey: "mu.source") ?? ""
            duration = current?.dur ?? 0
        }
        engine.onEvent = { [weak self] in self?.heard($0) }
        engine.onReady = { [weak self] on in
            guard let self else { return }
            signedIn = on
            if on { Task { await self.loadAccount(); await self.loadLiked() } }
            else { account = ""; accountArt = ""; if !liked.isEmpty { liked = []; store.removeObject(forKey: "mu.liked") } }
        }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) { if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: key) } }
    private func saveQueue() {
        // 長いキューは、いまの曲の前後だけ
        let from = max(0, index - 100), to = min(queue.count, index + 100)
        guard from < to else { return }
        save(queue[from..<to].map(\.item), "mu.queue"); store.set(index - from, forKey: "mu.index"); store.set(source, forKey: "mu.source")
    }

    private func loadAccount() async {
        struct Me: Decodable { var name: String; var art: String }
        guard let me = try? await engine.ask(Me.self, "return await __mu.account()") else { return }
        account = me.name; accountArt = me.art
    }

    /// 高く評価した曲の番号を集める（♥ を出すため）。全部そろったときだけ入れかえる
    private func loadLiked() async {
        guard Date().timeIntervalSince(likedAt) > 600 else { return }
        likedAt = Date()
        do {
            var page = try await self.page("VLLM"), ids: [String] = [], seen: Set<String> = []
            for _ in 0..<40 {
                ids += page.shelves.flatMap(\.items).filter { $0.kind == "song" }.map(\.id)
                let cont = page.shelves.last { !($0.cont ?? "").isEmpty }?.cont ?? page.cont
                guard !cont.isEmpty, seen.insert(cont).inserted, signedIn else { break }
                try await Task.sleep(for: .milliseconds(300))
                page = try await more(cont)
            }
            guard signedIn else { return }
            liked = Set(ids); store.set(ids, forKey: "mu.liked")
        } catch { likedAt = .distantPast }
    }

    func say(_ text: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { toast = text }
        toastTask = Task { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { withAnimation(.easeOut) { toast = nil } } }
    }

    // MARK: 一覧

    func page(_ id: String, _ params: String = "") async throws -> MuPage { try await engine.ask(MuPage.self, "return await __mu.page(id, params)", ["id": id, "params": params]) }
    func more(_ cont: String, search: Bool = false) async throws -> MuPage { try await engine.ask(MuPage.self, search ? "return await __mu.moreSearch(c)" : "return await __mu.more(c)", ["c": cont]) }
    func search(_ text: String, _ params: String = "") async throws -> MuPage { try await engine.ask(MuPage.self, "return await __mu.search(q, params)", ["q": text, "params": params]) }
    func suggest(_ text: String) async -> [String] { (try? await engine.ask([String].self, "return await __mu.suggest(q)", ["q": text])) ?? [] }
    func remember(_ text: String) { searches = Array(([text] + searches.filter { $0 != text }).prefix(12)); store.set(searches, forKey: "mu.searches") }
    func forget(_ text: String?) { searches = text == nil ? [] : searches.filter { $0 != text }; store.set(searches, forKey: "mu.searches") }

    // MARK: 自分のプレイリスト

    func ownLists(for song: MuItem) async throws -> [MuPick] { try await engine.ask([MuPick].self, "return await __mu.own(id)", ["id": song.id]) }
    /// 入れられたら nil、だめなら知らせる言葉
    func add(_ song: MuItem, to list: MuPick) async -> String? {
        switch (try? await engine.run("return await __mu.add(list, id)", ["list": list.id, "id": song.id])) as? String {
        case "ok": return nil
        case "dup": return "「\(list.title)」には、もう入っています"
        default: return "追加できませんでした"
        }
    }
    /// entry がないときは、同じ曲をプレイリストの中から探して外す
    func remove(_ song: MuItem, from list: String, entry: String? = nil) async -> String? {
        let id = list.hasPrefix("VL") ? String(list.dropFirst(2)) : list
        guard (try? await engine.run("return await __mu.remove(list, id, entry)", ["list": id, "id": song.id, "entry": entry ?? ""])) as? String == "ok" else { return "外せませんでした" }
        removed = Removed(list: id, song: song.id, entry: entry)
        return nil
    }
    func createList(_ title: String, with song: MuItem) async -> String? {
        (try? await engine.run("return await __mu.create(title, id)", ["title": title, "id": song.id])) as? String == "ok" ? nil : "作れませんでした"
    }

    // MARK: 再生を始める

    /// 並んでいる曲を、選んだところから
    func play(_ songs: [MuItem], from start: Int = 0, source: String, shuffle: Bool = false) {
        let list = songs.filter { $0.kind == "song" && $0.gone != true }
        guard !list.isEmpty else { return }
        if list.count == 1, repeats == .off { return play(list[0], source: source) } // シングルも、1曲のときと同じように似た曲へ続ける
        let first = songs.indices.contains(start) ? list.firstIndex(of: songs[start]) ?? 0 : 0
        var entries = list.map { MuEntry(item: $0) }
        plain = entries
        shuffled = shuffle
        if shuffle { entries.shuffle(); index = 0 } else { index = first }
        begin(entries, source)
    }

    /// 1曲から始める：似た曲がそのまま続く
    func play(_ song: MuItem, source: String) {
        plain = []; shuffled = false; index = 0
        begin([MuEntry(item: song)], source, radio: true)
        let mark = session
        Task {
            guard let found = await similar(to: song.id, mark) else { return }
            let have = Set(queue.map(\.item.id))
            queue += found.items.filter { !have.contains($0.id) }.map { MuEntry(item: $0) }
            fill(song.id, from: found.items.first { $0.id == song.id })
            moreQueue = found.cont
            queueChanged()
        }
    }

    /// アルバム・プレイリスト・ミックス・アーティストを、開かずにそのまま
    func play(list item: MuItem, shuffle: Bool = false) {
        guard !item.playlist.isEmpty else { return }
        let mark = UUID(); session = mark
        waiting = true
        Task {
            do {
                let found = try await queuePage(list: item.playlist, params: item.kind == "mix" ? item.params : "")
                guard mark == session else { return }
                guard !found.items.isEmpty else { throw MuEngine.Problem.page("曲が見つかりませんでした") }
                play(found.items, source: item.title, shuffle: shuffle)
                moreQueue = found.cont
                if item.kind == "mix" { radioOn = true; topUp() }
            } catch { waiting = false; say(error.localizedDescription) }
        }
    }

    func radio(_ item: MuItem) {
        if item.kind == "song" { play(item, source: "\(item.title) のラジオ") } else if !item.radio.isEmpty { var i = item; i.playlist = item.radio; i.kind = "mix"; i.params = ""; play(list: i) }
    }

    private func queuePage(video: String = "", list: String, params: String = "") async throws -> MuQueuePage {
        try await engine.ask(MuQueuePage.self, "return await __mu.queue(video, list, params)", ["video": video, "list": list, "params": params])
    }

    /// 一覧にはなかった情報（アルバム・長さなど）を足す
    private func fill(_ id: String, from other: MuItem?) {
        guard let other, let i = queue.firstIndex(where: { $0.item.id == id }) else { return }
        if queue[i].item.album?.name.isEmpty ?? true { queue[i].item.album = other.album ?? queue[i].item.album }
        if queue[i].item.dur == 0 { queue[i].item.dur = other.dur }
        if queue[i].item.video != true { queue[i].item.video = other.video }
        if queue[i].item.pair == nil { queue[i].item.pair = other.pair }
        if queue[i].item.artists.allSatisfy(\.name.isEmpty) { queue[i].item.artists = other.artists }
    }

    private func begin(_ entries: [MuEntry], _ name: String, radio: Bool = false) {
        session = UUID(); cleared = false; radioOn = radio; queue = entries; source = name; moreQueue = ""; failures = 0
        start()
    }

    /// ページに渡す曲の情報（ロック画面にも出る）
    private func payload(_ s: MuItem) -> [String: Any] { ["id": s.id, "title": s.title, "artist": s.artist, "album": s.album?.name ?? "", "art": s.art(544)?.absoluteString ?? ""] }

    /// 順番から見た次の場所
    private func following(auto: Bool) -> Int? {
        if auto, repeats == .one { return index }
        if index + 1 < queue.count { return index + 1 }
        return repeats == .all && !queue.isEmpty ? 0 : nil
    }

    /// ページに預けておく、先の5曲
    private var ahead: [[String: Any]] {
        guard !sleepAfterSong, let song = current else { return [] }
        if repeats == .one { return Array(repeating: payload(song), count: 5) }
        var list = Array(queue.dropFirst(index + 1).prefix(5))
        if repeats == .all { while list.count < 5, !queue.isEmpty { list += queue.prefix(5 - list.count) } }
        return list.map { payload($0.item) }
    }

    private func start(at time: Double = 0) {
        guard let song = current else { return }
        settle(on: song)
        position = time; playing = true; waiting = true
        let mark = UUID(); starting = mark
        Task {
            do {
                try await engine.open()
                attach()
                guard await engine.readyPlayer(for: song.id) else { throw MuEngine.Problem.page("プレーヤーを開けませんでした") }
                guard mark == starting, current?.id == song.id else { return }
                if engine.webView.superview is MuScreen.Holder { try await engine.run("__mu.stage(true)") } // ページを開き直していたとき
                guard mark == starting, current?.id == song.id else { return }
                loadedID = song.id
                try await engine.run("return __mu.play(song, after, at)", ["song": payload(song), "after": ahead, "at": time])
                if rate != 1 { try await engine.run("__mu.rate(r)", ["r": rate]) }
            } catch { if mark == starting { playing = false; waiting = false; say(error.localizedDescription) } }
        }
        topUp()
    }

    /// 曲が替わったときの後始末
    private func settle(on song: MuItem) {
        position = 0; heardAt = Date(); duration = song.dur
        history = Array(([song] + history.filter { $0.id != song.id }).prefix(200))
        save(history, "mu.history"); saveQueue()
        if showPlayer { loadLyrics(); findPair() } else { lyrics = []; lyricsFor = "" }
    }

    /// 音を出すページは、ひび手帳の画面のうしろに置いておく（閉じても鳴り続けるように）
    private func attach() {
        guard engine.webView.window == nil, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return }
        engine.webView.frame = window.bounds
        window.insertSubview(engine.webView, at: 0)
    }

    // MARK: 曲と動画

    /// 同じ曲のもう一方（動画・曲）があるかを聞いておく。一覧から選んだ曲には付いていないことがある
    func findPair() {
        guard let song = current, song.pair == nil, paired.insert(song.id).inserted else { return }
        Task {
            guard let found = try? await queuePage(video: song.id, list: "RDAMVM" + song.id) else { paired.remove(song.id); return }
            fill(song.id, from: found.items.first { $0.id == song.id })
        }
    }

    func setVideo(_ on: Bool) {
        wantsVideo = on; store.set(on, forKey: "mu.video")
        guard var song = current, song.isVideo != on, var other = song.pair?.first, queue.indices.contains(index) else { return }
        // もう一方に入れかえて、同じところから続ける
        let at = other.dur > 0 && position > other.dur - 5 ? 0 : position
        song.pair = nil
        other.pair = [song]
        if other.artists.allSatisfy(\.name.isEmpty) { other.artists = song.artists }
        if other.album == nil { other.album = song.album }
        history.removeAll { $0.id == song.id }
        if let i = plain.firstIndex(where: { $0.id == queue[index].id }) { plain[i].item = other }
        queue[index].item = other
        start(at: at)
    }

    func fullScreen() { engine.webView.evaluateJavaScript("__mu.full()", in: nil, in: .page) }

    // MARK: 操作

    func toggle() {
        guard let song = current else { return }
        if loadedID != song.id {
            if playing { return halt() } // まだ用意しているところ：始めずにやめる
            return start(at: position)
        }
        playing.toggle()
        let on = playing
        Task { try? await engine.run(on ? "__mu.resume()" : "__mu.pause()") }
    }

    /// ほかの音（動画など）を鳴らすので止める
    func halt() {
        guard playing || waiting else { return }
        stop()
    }
    /// 曲と曲のあいだでも、かならず止める
    private func stop() {
        playing = false; waiting = false; starting = UUID()
        Task { try? await engine.run("window.__mu && __mu.pause()") }
    }

    func next() {
        guard let i = following(auto: false) else {
            if autoplay || radioOn, current != nil { Task { let mark = session; while toppingUp == mark { try? await Task.sleep(for: .milliseconds(200)) }; guard mark == session else { return }; if index + 1 >= queue.count { await fetchMore() }; guard mark == session else { return }; if index + 1 < queue.count { jump(to: index + 1) } else { say("次の曲がありません") } } }
            return
        }
        jump(to: i)
    }

    func previous() {
        if position > 4 || index == 0 { seek(0) } else { jump(to: index - 1) }
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i; failures = 0
        start()
    }

    func seek(_ t: Double) {
        position = t; heardAt = Date()
        guard loadedID == current?.id else { return }
        Task { try? await engine.run("__mu.seek(t)", ["t": t]) }
    }

    func setRate(_ r: Double) { rate = r; Task { try? await engine.run("__mu.rate(r)", ["r": r]) } }

    func toggleShuffle() {
        guard let now = queue.indices.contains(index) ? queue[index] : nil else { return }
        if shuffled {
            // 元の順に戻す（あとから足した曲は最後に）
            let extra = queue.filter { e in !plain.contains { $0.id == e.id } }
            queue = plain.filter { e in queue.contains { $0.id == e.id } } + extra
            index = queue.firstIndex(of: now) ?? 0
        } else {
            plain = queue
            queue = [now] + (queue[..<index] + queue[(index + 1)...]).shuffled()
            index = 0
        }
        shuffled.toggle(); queueChanged()
    }

    func toggleRepeat() { repeats = MuRepeat(rawValue: (repeats.rawValue + 1) % 3) ?? .off; syncNext() }

    // MARK: キュー

    func playNext(_ item: MuItem) { insert(item, at: queue.isEmpty ? 0 : index + 1); say("次に再生します") }
    func playLast(_ item: MuItem) { insert(item, at: queue.count); say("キューに追加しました") }
    private func insert(_ item: MuItem, at i: Int) {
        if queue.isEmpty { play(item, source: "キュー") } else { queue.insert(MuEntry(item: item), at: i); queueChanged() }
    }

    func remove(_ entry: MuEntry) {
        guard let i = queue.firstIndex(of: entry), i != index else { return }
        queue.remove(at: i); if i < index { index -= 1 }
        queueChanged()
    }

    /// 並べかえ（聴き終わった曲も入れた、いちばん上から数える）。いまの曲は鳴ったまま
    func move(_ from: IndexSet, _ to: Int) {
        guard queue.indices.contains(index) else { return }
        let now = queue[index].id
        queue.move(fromOffsets: from, toOffset: to)
        index = queue.firstIndex { $0.id == now } ?? 0
        queueChanged()
    }

    func clearUpcoming() { queue = Array(queue.prefix(index + 1)); moreQueue = ""; cleared = true; queueChanged() }

    private func queueChanged() { saveQueue(); syncNext(); topUp() }

    private func syncNext() {
        guard let now = loadedID, now == current?.id else { return }
        let list = ahead
        Task { try? await engine.run("__mu.next(list, now)", ["list": list, "now": now]) }
    }

    /// 残りが少なくなったら、似た曲を足しておく
    private func topUp() {
        guard goesOn, repeats == .off, toppingUp != session, queue.count - index <= 10, current != nil else { return }
        Task { await fetchMore() }
    }

    /// 似た曲。つながらなければ少し待ってもう一度。そのあいだに別のものをかけたら、やめる
    private func similar(to id: String, _ mark: UUID) async -> MuQueuePage? {
        for wait in [0, 2, 6] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard mark == session else { return nil }
            if let found = try? await queuePage(video: id, list: "RDAMVM" + id), !found.items.isEmpty { return mark == session ? found : nil }
        }
        return nil
    }

    private func fetchMore() async {
        guard toppingUp != session, let last = queue.last?.item else { return }
        let mark = session
        toppingUp = mark; defer { if toppingUp == mark { toppingUp = nil } }
        guard let found = await similar(to: last.id, mark) else { return }
        let have = Set(queue.map(\.item.id))
        let fresh = found.items.filter { !have.contains($0.id) }.map { MuEntry(item: $0, auto: true) }
        guard !fresh.isEmpty else { return }
        queue += fresh
        saveQueue(); syncNext()
    }

    // MARK: ページからの知らせ

    /// レコードの画面を出しているあいだだけ、曲の強弱を読んでもらう
    func listen(_ on: Bool, keep: Bool) { Task { _ = try? await engine.run("window.__mu && __mu.listen && __mu.listen(on, keep)", ["on": on, "keep": keep]) } }

    private func heard(_ e: [String: Any]) {
        if e["name"] as? String == "sound" {
            if let id = e["id"] as? String, id == current?.id, let from = e["from"] as? Int, let lo = e["lo"] as? [Int], let hi = e["hi"] as? [Int], lo.count == hi.count { onSound?(id, from, lo, hi) }
            return
        }
        let t = e["t"] as? Double ?? 0, d = e["d"] as? Double ?? 0
        switch e["name"] as? String ?? "" {
        case "moved":
            // 終わったのでページが次の曲を始めた。こちらの順番も合わせる
            guard let id = e["id"] as? String, let i = following(auto: true), queue.indices.contains(i), queue[i].item.id == id else { return start() }
            index = i; loadedID = id; settle(on: queue[i].item); syncNext(); topUp()
        case "ended":
            if sleepAfterSong { sleepAfterSong = false; stop(); return } // 止めたことをページにも伝える（キューを変えたときに鳴り出さないように）
            if following(auto: true) == nil { playing = false; waiting = false; topUp() }
        case "next": next()
        case "previous": previous()
        case "lost": loadedID = nil; playing = false; waiting = false
        case "dark": break // 映像だけが止まっている（音は続いているので、曲はそのまま）
        case "fail":
            guard e["want"] as? String == current?.id else { return }
            failures += 1
            say("この曲は鳴らせませんでした" + ((e["why"] as? String).map { "（\($0)）" } ?? ""))
            if failures < 4, let i = following(auto: false), i != index { index = i; start() } else { playing = false; waiting = false }
        default:
            guard e["want"] as? String == current?.id, e["ad"] as? Bool != true else { return }
            if let id = e["id"] as? String, !id.isEmpty, id != current?.id { return }
            position = t; heardAt = Date(); if d > 0 { duration = d }
            playing = e["on"] as? Bool ?? false; waiting = e["wait"] as? Bool ?? false
            if t > 1 { failures = 0 }
        }
    }

    /// いまの位置（知らせと知らせの間も、なめらかに進む）
    func time(at now: Date) -> Double { playing && !waiting ? min(position + max(0, now.timeIntervalSince(heardAt)) * rate, max(duration, position)) : position }

    // MARK: 高く評価した曲・お気に入りのアルバムとアーティスト

    /// ログインする前に ♡ を付けるなどして、YouTube Music の「高く評価した曲」にまだ入っていない曲
    var strays: [MuItem] { signedIn && !liked.isEmpty ? favorites.filter { $0.kind == "song" && !liked.contains($0.id) } : [] }
    /// それを、まとめて入れる
    func sendStrays() {
        let songs = strays
        guard !songs.isEmpty else { return }
        say("\(songs.count)曲を「高く評価した曲」に入れています")
        Task {
            for s in songs.reversed() {
                guard signedIn else { return }
                guard (try? await engine.run("return await __mu.like(id, on)", ["id": s.id, "on": true])) != nil else { return say("とちゅうで止まりました。もう一度ためしてください") }
                liked.insert(s.id); store.set(Array(liked), forKey: "mu.liked")
                try? await Task.sleep(for: .milliseconds(400))
            }
            say("「高く評価した曲」に入れました")
        }
    }

    func isFavorite(_ item: MuItem) -> Bool {
        if let v = marked[item.id] { return v }
        if favorites.contains(where: { $0.id == item.id }) { return true }
        return item.kind == "song" && (item.liked ?? liked.contains(item.id))
    }
    func toggleFavorite(_ item: MuItem) {
        let on = !isFavorite(item)
        marked[item.id] = on
        favorites = (on ? [item.plain] : []) + favorites.filter { $0.id != item.id }
        if item.kind == "song", signedIn { if on { liked.insert(item.id) } else { liked.remove(item.id) }; store.set(Array(liked), forKey: "mu.liked") }
        save(favorites, "mu.favorites")
        if signedIn, item.kind == "song" { Task { _ = try? await engine.run("return await __mu.like(id, on)", ["id": item.id, "on": on]) } }
    }
    func clearHistory() { history = []; save(history, "mu.history") }

    // MARK: スリープタイマー

    func sleep(minutes: Int?) {
        sleepTask?.cancel(); sleepAt = nil; sleepAfterSong = false; syncNext()
        guard let minutes else { return }
        let end = Date().addingTimeInterval(Double(minutes) * 60); sleepAt = end
        say("\(minutes)分後に止めます")
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard let self, !Task.isCancelled else { return }
            stop(); sleepAt = nil
        }
    }
    func sleepAtEnd() { sleep(minutes: nil); sleepAfterSong = true; syncNext(); say("この曲が終わったら止めます") }

    // MARK: 歌詞

    /// 自分でえらんだ歌詞（曲ごと）
    struct LyricPick: Codable { var song = ""; var id: String; var text: String; var timed: Bool }

    /// 探すときに使う名前。動画の題名には飾りが多いので、曲のほうの名前があればそれ
    var lyricsSong: MuLyricsFinder.Song {
        guard let song = current else { return .init(title: "", artists: [], dur: 0) }
        return Self.naming(song, dur: song.dur > 0 ? song.dur : duration)
    }
    private static func naming(_ song: MuItem, dur: Double) -> MuLyricsFinder.Song {
        let named = song.isVideo ? song.pair?.first ?? song : song
        let names = named.artists.map(\.name).filter { !$0.isEmpty }, artists = names.isEmpty ? [named.artist].filter { !$0.isEmpty } : names
        return .init(title: named.isVideo ? MuLyricsFinder.songName(named.title, artist: artists.first ?? "") : named.title, artists: artists, dur: dur)
    }

    func loadLyrics() {
        guard let song = current, lyricsFor != song.id else { return }
        lyricsFor = song.id; lyrics = []; lyricsState = "歌詞を探しています"; officialLyrics = ""; lyricsSource = ""; lyricsChoice = "auto"
        let picked = lyricPicks.first { $0.song == song.id }
        if let picked { show(picked) }
        Task {
            final class Box { var done = false; var item: MuItem?; var text = ""; var from = "" }
            // YouTube Music が持っている歌詞と、曲の正しい名前・長さ
            let box = Box()
            let asking = Task { @MainActor in
                if let q = try? await queuePage(video: song.id, list: "RDAMVM" + song.id) {
                    box.item = q.items.first { $0.id == song.id }
                    struct Plain: Decodable { var text: String; var from: String }
                    if !q.lyrics.isEmpty, let p = try? await engine.ask(Plain.self, "return await __mu.lyrics(id)", ["id": q.lyrics]) { box.text = p.text; box.from = p.from }
                }
                box.done = true
            }
            var name = Self.naming(song, dur: song.dur)
            let early = name
            async let first = MuLyricsFinder.hits(early)
            for _ in 0..<50 where !box.done { try? await Task.sleep(for: .milliseconds(100)) }
            var hits = await first
            if let item = box.item {
                if name.dur == 0 { name.dur = item.dur }
                let better = Self.naming(item, dur: name.dur)
                if hits?.isEmpty ?? true, !better.artists.isEmpty, better.title != name.title || better.artists != name.artists { name = better; hits = await MuLyricsFinder.hits(better) }
            }
            let list = hits ?? [], text = box.text, asked = name
            var found = await Task.detached { MuLyricsFinder.choose(asked, list, official: text) }.value
            if found == nil, !text.isEmpty, let more = await MuLyricsFinder.search([("track_name", MuLyricsFinder.base(asked.title))]) {
                found = await Task.detached { MuLyricsFinder.chooseByWords(asked, more, official: text) }.value
            }
            if found == nil, !box.done { await asking.value }
            guard lyricsFor == song.id else { return }
            officialLyrics = box.text
            guard lyricsChoice == "auto" else { return } // 自分でえらんだもの
            lyricsSource = found == nil ? "YouTube Music" + (box.from.isEmpty ? "" : "（\(box.from)）") : "LRCLIB"
            lyrics = MuLyricsFinder.lines(found ?? .init(text: box.text, timed: false))
            lyricsState = lyrics.isEmpty ? "この曲の歌詞は見つかりませんでした" : ""
            if lyrics.isEmpty, hits == nil { lyricsFor = "" } // つながらなかった：開きなおしたら、もう一度探す
        }
    }

    // 日本語訳
    func toggleJapanese() {
        // 訳しそこねたあとに押したときは、消さずにもう一度頼む
        if wantsJapanese, japanese.isEmpty, japaneseWork.isEmpty { planJapanese(); if !japaneseWork.isEmpty { return } }
        wantsJapanese.toggle(); store.set(wantsJapanese, forKey: "mu.wantsJapanese"); planJapanese()
    }
    /// 訳しかたを変える。前の訳も残してあるので、戻せばすぐ出る
    func setJapanese(_ way: String) {
        japaneseWay = way; store.set(way, forKey: "mu.japaneseWay")
        if !wantsJapanese { wantsJapanese = true; store.set(true, forKey: "mu.wantsJapanese") }
        planJapanese()
    }
    func fetchJapaneseAI() {
        guard let p = HibiLLMPlugin.live else { return }
        say("AIのデータを入れています（約1.35GB）。入るまでは、iPhoneの翻訳で訳します")
        p.fetch(Tongue.link, Tongue.file) { why, code in Task { @MainActor in
            if let why { self.say(code == "CANCELLED" ? "やめました" : why) } else { self.say("AIが入りました"); self.setJapanese("ai") }
        } }
    }
    func planJapanese() {
        guard let song = current?.id, !lyrics.isEmpty else { japanese = [:]; japaneseWork = []; foreign = false; return }
        let all = MuTongue.groups(lyrics), ai = japaneseAI, kept = japaneseKept.first { $0.song == song && ($0.ai ?? false) == ai }?.lines ?? [:]
        foreign = !all.isEmpty; japanese = wantsJapanese ? kept : [:]
        if wantsJapanese, ai { // AI は言葉がまざっていてもよい。前後がわかるように、歌の順のまま少しずつ
            let need = Set(all.flatMap(\.lines)); var seen = Set<String>(), left: [String] = []
            for l in lyrics { let t = l.text.trimmingCharacters(in: .whitespacesAndNewlines); if need.contains(t), kept[t] == nil, seen.insert(t).inserted { left.append(t) } }
            japaneseWork = left.isEmpty ? [] : [.init(from: "ai", lines: left)]; return
        }
        japaneseWork = !wantsJapanese ? [] : all.compactMap { g in let left = g.lines.filter { kept[$0] == nil }; return left.isEmpty ? nil : .init(from: g.from, lines: left) }
    }
    func gotJapanese(_ song: String, _ lines: [String: String], ai: Bool = false) {
        let same = { (k: Japanese) in k.song == song && (k.ai ?? false) == ai }
        var had = japaneseKept.first(where: same) ?? .init(song: song, lines: [:], ai: ai); had.lines.merge(lines) { $1 }
        japaneseKept.removeAll(where: same); japaneseKept = Array(([had] + japaneseKept).prefix(120)); save(japaneseKept, "mu.japanese")
        if current?.id == song { planJapanese() }
    }
    func noJapanese(_ why: String) { japaneseWork = []; say(why) }

    private func show(_ p: LyricPick) {
        lyricsChoice = p.id
        lyrics = MuLyricsFinder.lines(.init(text: p.text, timed: p.timed))
        lyricsSource = p.id == "official" ? "YouTube Music" : "LRCLIB"
        lyricsState = lyrics.isEmpty ? "歌詞を出さない設定にしています" : ""
    }

    /// えらんだ歌詞をその曲に覚えさせる。nil なら自動に戻す（えらんでいるあいだに次の曲へ進んでいても、元の曲につける）
    func choose(_ pick: LyricPick?, for id: String) {
        lyricPicks.removeAll { $0.song == id }
        var pick = pick; pick?.song = id
        if let pick { lyricPicks = Array(([pick] + lyricPicks).prefix(300)) }
        save(lyricPicks, "mu.lyricPicks")
        guard current?.id == id else { return }
        if let pick { show(pick) } else { lyricsFor = ""; loadLyrics() }
    }
    func lyricsChoice(for id: String) -> String { lyricPicks.first { $0.song == id }?.id ?? "auto" }
}
