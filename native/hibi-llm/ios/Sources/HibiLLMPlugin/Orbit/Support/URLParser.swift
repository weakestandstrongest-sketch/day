import Foundation

enum URLParser {
    /// Returns a URL if the omnibox input looks like an address rather than a query.
    static func url(from input: String) -> URL? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(" ") else { return nil }

        if let url = URL(string: s), let scheme = url.scheme?.lowercased() {
            if ["http", "https"].contains(scheme), url.host != nil { return url }
            if scheme == "about" { return url }
        }

        let hostLike = #"^(localhost|(\d{1,3}\.){3}\d{1,3}|([A-Za-z0-9-]+\.)+[A-Za-z]{2,})(:\d+)?([/?#].*)?$"#
        if s.range(of: hostLike, options: .regularExpression) != nil {
            return URL(string: "https://" + s)
        }
        return nil
    }

    static func searchURL(for query: String, engine: SearchEngine) -> URL? {
        var components = URLComponents(string: engine.baseURL)
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }

    /// Bing の結果を見ているときの、検索した言葉
    static func searchWords(_ url: URL?) -> String? {
        guard let url, let host = url.host?.lowercased(),
              (["www.bing.com", "bing.com"].contains(host) && ["/search", "/images/search", "/videos/search"].contains(url.path))
                || (["www.google.com", "www.google.co.jp"].contains(host) && url.path == "/search"),
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value else { return nil }
        // 「+」は空白のこと
        let words = q.replacingOccurrences(of: "+", with: url.query?.contains("%2B") == true ? "+" : " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    static func displayHost(_ url: URL?) -> String {
        guard let url else { return "" }
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }
}

enum SearchEngine: String, CaseIterable, Identifiable, Codable {
    case google, duckDuckGo, bing

    var id: String { rawValue }

    var name: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        }
    }

    var baseURL: String {
        switch self {
        case .google: return "https://www.google.com/search"
        case .duckDuckGo: return "https://duckduckgo.com/"
        case .bing: return "https://www.bing.com/search"
        }
    }
}
