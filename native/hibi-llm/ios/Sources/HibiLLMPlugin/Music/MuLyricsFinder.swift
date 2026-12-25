import SwiftUI

/// 歌詞をえらぶ：曲名だけ同じ別の曲や、でたらめに登録された歌詞を出さないように、名前・長さ・中身のつき合わせで決める
enum MuLyricsFinder {
    /// LRCLIB（だれでも使える歌詞の集まり）の1件
    struct Hit: Decodable, Identifiable, Sendable {
        var id: Int
        var trackName: String?, artistName: String?, albumName: String?
        var duration: Double?
        var syncedLyrics: String?, plainLyrics: String?
        var timed: Bool { MuLyricsFinder.lrc(syncedLyrics ?? "").count >= 4 }
        /// 時刻なしの本文
        var words: String { let p = MuLyricsFinder.clean(plainLyrics ?? ""); return p.isEmpty ? MuLyricsFinder.clean(syncedLyrics ?? "") : p }
    }
    struct Song: Sendable { var title: String; var artists: [String]; var dur: Double }
    struct Found: Sendable { var text: String; var timed: Bool }

    // MARK: 探す

    /// 送るのは曲名・アーティスト名だけ。つながらなかったときは nil
    static func search(_ query: [(String, String)]) async -> [Hit]? {
        guard var c = URLComponents(string: "https://lrclib.net/api/search") else { return nil }
        c.queryItems = query.map { .init(name: $0.0, value: $0.1) }
        guard let url = c.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("music-player", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONDecoder().decode([Hit].self, from: data)
    }

    static func hits(_ song: Song) async -> [Hit]? {
        guard let artist = song.artists.first else { return [] }
        let found = await search([("track_name", song.title), ("artist_name", artist)])
        let short = base(song.title)
        guard found?.isEmpty == true, short != song.title else { return found }
        return await search([("track_name", short), ("artist_name", artist)])
    }

    // MARK: えらぶ

    /// - official: YouTube Music が持っている歌詞（時刻なし）。つき合わせに使う
    static func choose(_ song: Song, _ hits: [Hit], official: String) -> Found? {
        let same = hits.filter { sameTitle($0.trackName ?? "", song.title) && sameArtist($0.artistName ?? "", song.artists) }
        let near = same.filter { close($0, song) }
        let words = same.map { ($0.id, grams($0.words)) }.filter { !$0.1.isEmpty }, ref = grams(official)
        func pick(_ list: [Hit]) -> (hit: Hit, votes: Int, ref: Double)? {
            // 同じ曲にローマ字のものと日本語のものがあれば、日本語のほう
            let kana = list.filter { hasKana($0.words) }
            return (kana.isEmpty ? list : kana).map { h -> (Hit, Int, Double, Double) in
                let mine = grams(h.words), others = words.filter { $0.0 != h.id }.map { alike(mine, $0.1) }
                let mean = others.isEmpty ? 0 : others.reduce(0, +) / Double(others.count), r = alike(mine, ref)
                let away = song.dur > 0 ? abs((h.duration ?? 0) - song.dur) : 0
                return (h, others.filter { $0 > 0.5 }.count, r, mean + 2 * r - 0.02 * away - (h.words.contains(" → ") ? 0.5 : 0))
            }.max { $0.3 < $1.3 }.map { ($0.0, $0.1, $0.2) }
        }
        if let best = pick(near.filter(\.timed)) {
            let odd = !ref.isEmpty && best.ref < 0.3 // YouTube Music の歌詞とまるで違う
            let romaji = hasKana(official) && !hasKana(best.hit.words)
            // YouTube Music の側を支える登録がひとつもなく、こちらに同じものが2件以上あれば、こちらを信じる
            let backed = words.contains { alike($0.1, ref) >= 0.5 }
            if !romaji, !odd || (best.votes >= 2 && !backed) { return Found(text: best.hit.syncedLyrics ?? "", timed: true) }
        }
        if ref.isEmpty, let best = pick(near.filter { !$0.words.isEmpty }) { return Found(text: best.hit.words, timed: false) }
        return nil
    }

    /// アーティスト名の書き方が違って見つからないとき：曲名と長さが同じで、中身が YouTube Music の歌詞と同じものだけ使う
    static func chooseByWords(_ song: Song, _ hits: [Hit], official: String) -> Found? {
        let ref = grams(official)
        guard !ref.isEmpty else { return nil }
        let best = hits.filter { $0.timed && sameTitle($0.trackName ?? "", song.title) && close($0, song) }.map { ($0, alike(grams($0.words), ref)) }.max { $0.1 < $1.1 }
        guard let best, best.1 >= 0.5 else { return nil }
        return Found(text: best.0.syncedLyrics ?? "", timed: true)
    }

    private static func close(_ h: Hit, _ song: Song) -> Bool { song.dur == 0 || abs((h.duration ?? 0) - song.dur) < 4 }

    // MARK: くらべる

    /// 全角・大文字・記号・空白の違いをなくす
    static func plain(_ s: String) -> String {
        // かなの濁点は残す（「が」と「か」は別の字）
        var folded = s.precomposedStringWithCompatibilityMapping.lowercased()
        if !hasKana(folded) { folded = folded.folding(options: .diacriticInsensitive, locale: nil) } // é と e は同じ
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "ー" }))
    }
    /// かっこの中（feat. など）と「 - 2019 Mix」のような付け足しを除く
    static func base(_ title: String) -> String {
        let t = title.replacingOccurrences(of: #"\s*[\(（\[［【].*?[\)）\]］】]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(feat\.?|ft\.?)\s.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+[-–—~〜]\s.*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }
    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let x = plain(base(a)), y = plain(base(b))
        // 記号だけの題名は、そのまま比べる
        return x.isEmpty || y.isEmpty ? a == b : x == y
    }
    static func sameArtist(_ a: String, _ names: [String]) -> Bool {
        let mine = Set(names.flatMap(parts)), other = Set(parts(a))
        return !mine.isDisjoint(with: other)
    }
    /// 「A、B」「A feat. B」をひとりずつに
    private static func parts(_ name: String) -> [String] {
        let cut = name.replacingOccurrences(of: #"\s+(feat\.?|ft\.?|with|x|×)\s+|[,、;/／&＆×\(（\)）\[\]]| - Topic$"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        return ([name] + cut.components(separatedBy: "\n")).map(plain).filter { !$0.isEmpty }
    }
    static func hasKana(_ s: String) -> Bool { s.contains(#/[ぁ-んァ-ヶ]/#) }

    /// 4文字ずつの並びの集まり。歌詞どうしがどれだけ同じかを見る
    static func grams(_ text: String) -> Set<String> {
        let c = Array(plain(String(text.prefix(4000))))
        return c.count < 12 ? [] : Set((0...(c.count - 4)).map { String(c[$0..<($0 + 4)]) })
    }
    static func alike(_ a: Set<String>, _ b: Set<String>) -> Double { a.isEmpty || b.isEmpty ? 0 : Double(a.intersection(b).count) / Double(min(a.count, b.count)) }

    // MARK: 読む

    private static func credit(_ line: String) -> Bool { line.range(of: #"^\s*(\[(ti|ar|al|by|offset|length|re|ve):|(作词|作詞|作曲|编曲|編曲|制作人|lyrics by|composed by|arranged by)\s*[:：])"#, options: [.regularExpression, .caseInsensitive]) != nil }
    /// 時刻・題名などの行を除いた本文
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").filter { !credit($0) }
            .map { $0.replacingOccurrences(of: #"\[\d+:\d+(\.\d+)?\]|<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func lines(_ f: Found) -> [MuLine] {
        if f.timed { return lrc(f.text) }
        let t = clean(f.text)
        return t.isEmpty ? [] : t.components(separatedBy: "\n").enumerated().map { MuLine(id: $0.offset, t: -1, text: $0.element) }
    }
    static func lrc(_ text: String) -> [MuLine] {
        var out: [(Double, String)] = []
        for line in text.components(separatedBy: .newlines) {
            var rest = Substring(line), times: [Double] = []
            while let m = rest.firstMatch(of: #/^\s*\[(\d+):(\d+(?:\.\d+)?)\]/#) { times.append((Double(m.1) ?? 0) * 60 + (Double(m.2) ?? 0)); rest = rest[m.range.upperBound...] }
            let words = rest.replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            if credit(words) { continue }
            for t in times { out.append((t, words)) }
        }
        return out.sorted { $0.0 < $1.0 }.enumerated().map { MuLine(id: $0.offset, t: $0.element.0, text: $0.element.1) }
    }

    /// 動画の題名から曲名を取り出す：「YOASOBI「アイドル」 Official Music Video」→「アイドル」
    static func songName(_ title: String, artist: String) -> String {
        if let m = title.firstMatch(of: #/[「『](.+?)[」』]/#) { return String(m.1) }
        let t = title.replacingOccurrences(of: #"[\(（\[【]?\s*(official\s*)?(music\s*video|lyric\s*video|mv|m/v|audio|video)\s*[\)）\]】]?"#, with: " ", options: [.regularExpression, .caseInsensitive])
        let bits = t.replacingOccurrences(of: #"\s+[-–—/|]\s+|\s*／\s*"#, with: "\n", options: .regularExpression).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !sameArtist($0, [artist]) }
        return bits.first ?? title
    }
}

/// 歌詞がちがうとき：自分でえらぶ・出さない。えらんだものは曲ごとに覚える
struct MuLyricsFix: View {
    @Environment(MuPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    /// 開いたときの曲。えらんでいるあいだに次の曲へ進んでも、変わらない
    @State private var song = ""
    @State private var title = ""
    @State private var dur = 0.0
    @State private var official = ""
    @State private var choice = "auto"
    @State private var words = ""
    @State private var hits: [MuLyricsFinder.Hit] = []
    @State private var state = ""

    var body: some View {
        NavigationStack {
            List {
                Section(title) {
                    row("自動でえらぶ", on: choice == "auto") { player.choose(nil, for: song) }
                    if !official.isEmpty { row("YouTube Music の歌詞", on: choice == "official") { player.choose(.init(id: "official", text: official, timed: false), for: song) } }
                    row("この曲では歌詞を出さない", on: choice == "none") { player.choose(.init(id: "none", text: "", timed: false), for: song) }
                }
                Section("LRCLIB で探す") {
                    HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("曲名とアーティスト", text: $words).submitLabel(.search).autocorrectionDisabled().onSubmit { Task { await find() } } }
                    ForEach(hits) { h in
                        Button { player.choose(.init(id: "\(h.id)", text: h.timed ? h.syncedLyrics ?? "" : h.words, timed: h.timed), for: song); Haptic.tap(); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack { Text(h.trackName ?? "").lineLimit(1); Spacer(minLength: 8); if choice == "\(h.id)" { Image(systemName: "checkmark").foregroundStyle(.white) } }
                                Text([h.artistName ?? "", (h.duration ?? 0).clock, h.timed ? "曲に合わせて動く" : ""].filter { !$0.isEmpty }.joined(separator: " ・ ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Text(h.words.replacingOccurrences(of: "\n", with: " / ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .contentShape(Rectangle())
                        }
                        .foregroundStyle(.primary)
                    }
                    if !state.isEmpty { Text(state).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("歌詞をえらぶ").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } } }
        }
        .tint(.white)
        .onChange(of: player.officialLyrics) { if player.current?.id == song { official = player.officialLyrics } }
        .task {
            guard song.isEmpty, let now = player.current else { return }
            let s = player.lyricsSong
            song = now.id; title = MuLyricsFinder.base(s.title); dur = s.dur; official = player.officialLyrics; choice = player.lyricsChoice(for: now.id)
            words = [s.title, s.artists.first ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces)
            await find()
        }
    }

    private func row(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action(); Haptic.tap(); dismiss() } label: { HStack { Text(title); Spacer(); if on { Image(systemName: "checkmark") } }.contentShape(Rectangle()) }.foregroundStyle(.primary).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func find() async {
        let asked = words.trimmingCharacters(in: .whitespaces)
        guard !asked.isEmpty else { return }
        hits = []; state = "探しています"
        var found = await MuLyricsFinder.search([("q", asked)])
        // はじめの言葉で何もなければ、曲名だけで
        if found?.isEmpty == true, asked.hasPrefix(title), asked != title { found = await MuLyricsFinder.search([("track_name", title)]) }
        guard asked == words.trimmingCharacters(in: .whitespaces) else { return }
        // 長さの近い順
        hits = (found ?? []).filter { !$0.words.isEmpty }.sorted { dur > 0 && abs(($0.duration ?? 0) - dur) < abs(($1.duration ?? 0) - dur) }
        state = found == nil ? "つながりませんでした" : hits.isEmpty ? "見つかりませんでした。言葉を変えて探せます" : ""
    }
}
