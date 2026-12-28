import SwiftUI

/// 曲・アルバム・アーティスト・プレイリストなど、一覧に並ぶもの
struct MuItem: Codable, Hashable, Identifiable {
    struct Link: Codable, Hashable { var name: String; var id: String }
    /// song / album / artist / playlist / mix / mood
    var kind = "song"
    var id = ""
    var title = ""
    var sub = ""
    var artists: [Link] = []
    var album: Link?
    var art = ""
    var dur: Double = 0
    var explicit = false
    var playlist = ""
    var params = ""
    var radio = ""
    var wide = false
    var color: Int?
    var gone: Bool?
    /// YouTube Music で「高く評価」しているか（一覧に書いてあったときだけ）
    var liked: Bool?
    /// プレイリストの中での、この1曲の番号（外すときに使う）
    var entry: String?
    /// 動く映像がある（ミュージックビデオなど）
    var video: Bool?
    /// 同じ曲の、もう一方（曲なら動画、動画なら曲）。入っていても1つだけ
    var pair: [MuItem]?
    var isVideo: Bool { video == true }
    /// しまっておくときの形（♥ は変わるので、いっしょにしまわない）
    var plain: MuItem { var x = self; x.liked = nil; return x }

    var artist: String {
        let names = artists.map(\.name).filter { !$0.isEmpty }
        if !names.isEmpty { return names.joined(separator: "、") }
        // 「曲 • 名前 • 4:05」のような並びから、種類と時間を除いた最初のもの
        let skip = #"^(曲|動画|ミュージック ビデオ|エピソード|アルバム|シングル|EP|プレイリスト|アーティスト|Song|Video|Album|Single|\d+(:\d\d)+|\d{4}年?)$|再生回数|回視聴|月間視聴者|登録者|views|plays"#
        return sub.components(separatedBy: " • ").first { !$0.isEmpty && $0.range(of: skip, options: .regularExpression) == nil } ?? ""
    }
    /// 行の2段目
    var line: String { kind == "song" ? artist : sub }
    var share: URL? {
        switch kind {
        case "song": return URL(string: "https://music.youtube.com/watch?v=\(id)")
        case "mix": return URL(string: "https://music.youtube.com/playlist?list=\(playlist)")
        default: return URL(string: "https://music.youtube.com/browse/\(id)")
        }
    }

    /// 大きさを選んだ絵のアドレス
    func art(_ size: Int) -> URL? { Self.art(art, size) }
    static func art(_ url: String, _ size: Int) -> URL? {
        guard url.contains("googleusercontent.com") || url.contains("ggpht.com"), let cut = url.range(of: #"=[wsh]\d[^/]*$"#, options: .regularExpression) else { return URL(string: url) }
        return URL(string: url[..<cut.lowerBound] + "=w\(size)-h\(size)-l90-rj")
    }
}

struct MuShelf: Codable, Hashable, Identifiable {
    struct More: Codable, Hashable { var id: String; var params: String }
    var id = UUID()
    var title = ""
    var sub = ""
    var items: [MuItem] = []
    var more: More?
    /// cards / columns / rows / grid / moods / top
    var style = "cards"
    var cont: String?
    private enum CodingKeys: String, CodingKey { case title, sub, items, more, style, cont }
}

struct MuPage: Codable, Hashable {
    struct Chip: Codable, Hashable { var title: String; var id: String; var params: String; var on: Bool }
    var title = ""
    var sub = ""
    var sub2 = ""
    var by = ""
    var art = ""
    var desc = ""
    var year = ""
    var explicit = false
    var artists: [MuItem.Link] = []
    var playlist = ""
    var radio = ""
    var shelves: [MuShelf] = []
    var cont = ""
    var chips: [Chip] = []
    /// 自分で作ったプレイリスト（曲を外せる）
    var mine: Bool?

    var songs: [MuItem] { shelves.filter { $0.style == "rows" }.flatMap(\.items).filter { $0.kind == "song" && $0.gone != true } }
}

struct MuQueuePage: Codable { var title: String; var items: [MuItem]; var lyrics: String; var cont: String }

/// 曲を入れる先になる、自分のプレイリスト
struct MuPick: Codable, Identifiable { var id: String; var title: String; var sub: String; var art: String; var has: Bool }

/// 開く先
enum MuRoute: Hashable {
    case item(MuItem)
    case page(id: String, params: String, title: String)
    case liked, history
}

/// 歌詞の1行（時刻がないときは t < 0）
struct MuLine: Hashable, Identifiable { var id: Int; var t: Double; var text: String }

extension Double {
    var clock: String {
        guard isFinite else { return "0:00" }
        let s = Int(Swift.max(0, self)), h = s / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
