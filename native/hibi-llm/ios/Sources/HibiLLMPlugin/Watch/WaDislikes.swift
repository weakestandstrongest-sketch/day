import Foundation

/// 低評価の数（およその数）。YouTube は数を出していないので、有志の Return YouTube Dislike（returnyoutubedislike.com）に聞く。
/// 送るのは動画の番号だけ。クッキーは使わず、何も残さない。
enum WaDislikes {
    private struct Votes: Decodable { var dislikes: Int }
    private static let net: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.timeoutIntervalForRequest = 8
        c.httpAdditionalHeaders = ["User-Agent": "video-player"]
        return URLSession(configuration: c)
    }()

    static func count(_ id: String) async -> Int? {
        var c = URLComponents(string: "https://returnyoutubedislikeapi.com/votes")
        c?.queryItems = [.init(name: "videoId", value: id)]
        guard let url = c?.url, let (data, answer) = try? await net.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONDecoder().decode(Votes.self, from: data))?.dislikes
    }

    /// 1234 → 1234、12345 → 1.2万
    static func short(_ n: Int) -> String {
        func cut(_ unit: Int, _ name: String) -> String {
            let tenths = n / (unit / 10)
            return (tenths >= 100 || tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)") + name
        }
        return n >= 100_000_000 ? cut(100_000_000, "億") : n >= 10_000 ? cut(10_000, "万") : "\(n)"
    }
}
