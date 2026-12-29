import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(AlarmKit)
import AlarmKit
#endif

// このファイルは、アプリ本体（プラグイン）とウィジェットの拡張機能の両方に入る（GitHub Actions が拡張機能にもコピーする）。

/// ライブアクティビティ（ダイナミックアイランド・ロック画面）：集中タイマーの残り時間と、出発までの時間。
#if canImport(ActivityKit)
@available(iOS 16.1, *)
public struct HibiActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// 終わる時刻（集中タイマーの終わり／家を出る時刻）
        public var endAt: Date
        /// 始めた時刻（進み具合のバー）
        public var startAt: Date
        /// 小さな字で出す一行（「名鉄岐阜 8:12発」など）
        public var sub: String
        public init(endAt: Date, startAt: Date, sub: String) { self.endAt = endAt; self.startAt = startAt; self.sub = sub }
    }
    /// "timer"（集中タイマー）か "leave"（出発）
    public var kind: String
    public var title: String
    /// アイコン（SF Symbols の名前）
    public var symbol: String
    public init(kind: String, title: String, symbol: String) { self.kind = kind; self.title = title; self.symbol = symbol }
}
#endif

/// アプリ・ウィジェット・キーボードで分け合う場所（App Group）。名前は AltStore が付け直すことがあるので、
/// 決め打ちにせず、入っているプロビジョニングプロファイルと Info.plist から読む。
/// いくつか見つかったとき、並ぶ順はアプリと拡張機能で違うことがあるので、使えるもの全部に書き、いちばん新しいものを読む。
public enum HibiGroup {
    public static let fallback = "group.jp.weakestandstrongest.hibi"
    public static let ids: [String] = {
        var all = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let text = String(data: data, encoding: .isoLatin1),
           let a = text.range(of: "<?xml"), let b = text.range(of: "</plist>"),
           let d = String(text[a.lowerBound..<b.upperBound]).data(using: .isoLatin1),
           let plist = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
           let ent = plist["Entitlements"] as? [String: Any] {
            all += ent["com.apple.security.application-groups"] as? [String] ?? []
            // 名前のうしろにチームの番号をつけて登録される
            for team in plist["TeamIdentifier"] as? [String] ?? [] { all.append(fallback + "." + team) }
        }
        var seen = Set<String>()
        return (all + [fallback]).filter { !$0.contains("*") && seen.insert($0).inserted }
    }()
    /// 実際に使える場所
    public static let folders: [URL] = ids.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    public static var folder: URL? { folders.first }
    public static var id: String { folders.isEmpty ? "" : ids.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil } ?? "" }

    /// どこか1か所でも書けたら true
    @discardableResult
    public static func write(_ data: Data, _ name: String) -> Bool {
        var ok = false
        for f in folders where (try? data.write(to: f.appendingPathComponent(name), options: .atomic)) != nil { ok = true }
        return ok
    }
    /// いちばん新しく書かれたもの
    public static func newest(_ name: String) -> URL? {
        func at(_ u: URL) -> Date { (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast }
        return folders.map { $0.appendingPathComponent(name) }.filter { FileManager.default.fileExists(atPath: $0.path) }.max { at($0) < at($1) }
    }
    public static func remove(_ name: String) { for f in folders { try? FileManager.default.removeItem(at: f.appendingPathComponent(name)) } }

    /// ウィジェットに出す中身（ひび手帳が書き、ウィジェットが読む）
    public static let widgetName = "hibi-widget.json"
    /// キーボードに渡すもの。App Group が使えないときのために、同じ中身を、このアプリの仲間だけが読める名前つきの置き場（ペーストボード）にも置く
    public static let keysName = "hibi-keys.json", keysPhoto = "hibi-keys.jpg", keysSeen = "hibi-keys-seen.json"
    public static let keysBoard = "jp.weakestandstrongest.hibi.keys"
    public static let keysType = "jp.weakestandstrongest.hibi.keys.json", keysPhotoType = "jp.weakestandstrongest.hibi.keys.photo", keysSeenType = "jp.weakestandstrongest.hibi.keys.seen"
}

/// アラーム（AlarmKit）につける、ひび手帳の印。アプリとウィジェット（スヌーズ中の表示）の両方で使う。
#if canImport(AlarmKit)
@available(iOS 26.0, *)
public struct HibiAlarmData: AlarmMetadata {
    public init() {}
}
#endif
