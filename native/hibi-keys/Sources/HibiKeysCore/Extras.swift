import Foundation

/// アプリから受け取る設定（App Group の hibi-keys.json）
/// きせかえ。色は "RRGGBBAA"。字の色を読みやすく決めるところまで、ひび手帳の側で済ませてある
public struct KeysSkin: Codable, Equatable {
    /// 地の色（2つ以上なら、ang の向きのグラデーション）。写真のときは、その下の色
    public var bg: [String]?, ang: Double?
    public var key: String?, side: String?, sideInk: String?, ink: String?, bar: String?, down: String?, edge: String?, pop: String?, popInk: String?, acc: String?, accInk: String?
    /// 空白と改行の色（決めたときだけ）
    public var fn: String?, fnInk: String?
    /// 写真の上にかける色が黒か
    public var dark: Bool?
    /// 角のまるみ 0〜0.5（短い辺に対して）
    public var r: Double?
    /// "std" "maru" "min" "bold"
    public var font: String?
    /// 押したとき "none" "ring" "spark"
    public var fx: String?
    public init() {}
}
public struct KeysConfig: Codable, Equatable {
    public struct Plan: Codable, Equatable { public var d: String; public var t: String?; public var n: String; public init(d: String, t: String?, n: String) { self.d = d; self.t = t; self.n = n } }
    /// "flick" か "qwerty"
    public var layout: String?
    /// "dark" "light" "auto"
    public var look: String?
    public var photo: Bool?
    /// 設定の印（変わるたびに変わる）。受け取ったことを、ひび手帳に知らせるのに使う
    public var stamp: String?
    public var skin: KeysSkin?
    /// フリックの横の欄 "none" "emoji" "num" "edit" "phrase" "pick"
    public var side: String?
    /// 横の欄を左に置く
    public var left: Bool?
    /// キーの幅・高さ・文字の大きさ（1 がふつう）
    public var keyW: Double?, keyH: Double?, text: Double?
    /// 横に出す絵文字
    public var favs: [String]?
    /// 写真の上の暗さ 0〜1
    public var dim: Double?
    public var buzz: Bool?
    /// 同じキーを続けて押すと字が変わる（か→き→く）
    public var multi: Bool?
    public var learn: Bool?
    /// 変わったら、覚えたことを消す
    public var forget: String?
    /// 指のくせに合わせる／英語の候補と直し
    public var touch: Bool?, eng: Bool?
    /// 変わったら、指のくせを消す
    public var reset: String?
    public var words: [UserWord]?
    public var phrases: [String]?
    public var plans: [Plan]?
    public init() {}
}

/// 「あした」「よてい」などから出す候補
public enum Extras {
    private static func f(_ s: String, _ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ja_JP"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = s; return f.string(from: d)
    }
    static let days: [String: Int] = ["きょう": 0, "ほんじつ": 0, "あした": 1, "あす": 1, "みょうにち": 1, "あさって": 2, "しあさって": 3, "きのう": -1, "さくじつ": -1, "おととい": -2, "いっしゅうかんご": 7, "らいしゅう": 7]
    static let wdays = ["にちよう", "げつよう", "かよう", "すいよう", "もくよう", "きんよう", "どよう"]
    public static func dates(_ kana: String, now: Date = Date()) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        func day(_ n: Int) -> [String] { let d = cal.date(byAdding: .day, value: n, to: now)!; return [f("M月d日（E）", d), f("M/d", d), f("yyyy/MM/dd", d)] }
        if let n = days[kana] { return day(n) }
        if ["いま", "じかん", "じこく", "げんざい"].contains(kana) { return [f("H:mm", now), f("H時m分", now)] }
        for (i, w) in wdays.enumerated() {
            let wd = cal.component(.weekday, from: now) - 1
            if kana == w || kana == w + "び" { return Array(day((i - wd + 7) % 7).prefix(2)) }
            if kana == "らいしゅうの" + w || kana == "らいしゅうの" + w + "び" { return Array(day((i - wd) + 7 + (wd == 0 ? -7 : 0) + (i == 0 ? 7 : 0)).prefix(2)) } // 週は月曜から
        }
        return []
    }
    public static func plans(_ kana: String, _ p: [KeysConfig.Plan], now: Date = Date()) -> [String] {
        guard ["よてい", "きょうのよてい", "あしたのよてい"].contains(kana) else { return [] }
        let d = f("yyyy-MM-dd", Calendar(identifier: .gregorian).date(byAdding: .day, value: kana.hasPrefix("あした") ? 1 : 0, to: now)!)
        let t = f("HH:mm", now), up = p.filter { kana == "よてい" ? ($0.d > d || ($0.d == d && ($0.t ?? "99") >= t)) : $0.d == d }
        return up.sorted { ($0.d, $0.t ?? "") < ($1.d, $1.t ?? "") }.prefix(6).map { x in
            let g = x.d.split(separator: "-").compactMap { Int($0) }
            return (x.d == d || g.count < 3 ? "" : "\(g[1])/\(g[2]) ") + (x.t.map { $0 + " " } ?? "") + x.n
        }
    }
}
