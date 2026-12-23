import Compression
import Foundation

/// 拡張機能のファイル（.zip / .xpi / .crx）を取ってきて、フォルダに広げる。
enum ExtensionPackage {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// 広げたあとの大きさの上限（壊れたファイルや、わざと大きくふくらむファイルでいっぱいにならないように）
    static let maxTotal = 200 * 1024 * 1024
    static let maxFiles = 20_000

    // MARK: uBlock Origin Lite

    struct Release { let version: String; let url: URL }

    /// 作者（uBlockOrigin/uBOL-home）が配っている、いちばん新しい Safari 用のファイル
    static func latestUBOL() async throws -> Release {
        if let release = try? await latestFromAPI() { return release }
        // API は回数の制限で断られることがある。そのときは、最新版のページの行き先（…/releases/tag/<版>）から組み立てる
        var request = URLRequest(url: URL(string: "https://github.com/uBlockOrigin/uBOL-home/releases/latest")!)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 25
        let (_, response) = try await fetch(request)
        guard let page = response.url, page.path.contains("/releases/tag/"),
              page.lastPathComponent.range(of: #"^[0-9.]+$"#, options: .regularExpression) != nil,
              let url = URL(string: "https://github.com/uBlockOrigin/uBOL-home/releases/download/\(page.lastPathComponent)/uBOLite_\(page.lastPathComponent).safari.zip") else {
            throw Failure("配布ページにつながりませんでした。時間をおいて試してください。")
        }
        return Release(version: page.lastPathComponent, url: url)
    }

    private static func latestFromAPI() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/uBlockOrigin/uBOL-home/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 25
        let (data, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else {
            throw Failure("配布ページにつながりませんでした。時間をおいて試してください。")
        }
        let found = assets.compactMap { $0["browser_download_url"] as? String }.first { $0.hasSuffix(".safari.zip") }
        guard let found, let url = URL(string: found), url.host == "github.com" else { throw Failure("Safari 用のファイルが見つかりませんでした。") }
        return Release(version: tag, url: url)
    }

    static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        let (data, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("ダウンロードできませんでした。") }
        return data
    }

    /// 通信が切れたときは、少し待ってやり直す（3回まで）
    private static func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        var tries = 0
        while true {
            do { return try await URLSession.shared.data(for: request) } catch {
                tries += 1
                if tries >= 3 || error is CancellationError || (error as? URLError)?.code == .notConnectedToInternet { throw error }
                try await Task.sleep(nanoseconds: UInt64(tries) * 1_500_000_000)
            }
        }
    }

    // MARK: 広げる

    /// data を folder に広げ、manifest.json のあるフォルダを返す。
    static func unpack(_ data: Data, to folder: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var total = 0
        for entry in try entries(stripCRX(data)) {
            // フォルダの外へ書き出そうとする名前は受け付けない
            let parts = entry.name.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !parts.isEmpty, !entry.name.hasPrefix("/"), !entry.name.contains("\\"), !parts.contains("..") else {
                throw Failure("このファイルは開けません（中のファイル名が正しくありません）。")
            }
            let target = parts.reduce(folder) { $0.appendingPathComponent($1) }
            if entry.name.hasSuffix("/") {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            total += entry.size
            guard total <= maxTotal else { throw Failure("ファイルが大きすぎます。") }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try entry.contents().write(to: target)
        }
        return try manifestFolder(in: folder)
    }

    static func manifestFolder(in folder: URL) throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) { return folder }
        // GitHub の zip のように、1つのフォルダに包まれているもの
        let subs = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if let hit = subs.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }) { return hit }
        throw Failure("拡張機能のファイルではないようです（manifest.json がありません）。")
    }

    /// Chrome の .crx は、zip の前に署名がついている
    static func stripCRX(_ data: Data) throws -> Data {
        let b = [UInt8](data.prefix(16))
        guard b.count == 16, b[0] == 0x43, b[1] == 0x72, b[2] == 0x32, b[3] == 0x34 else { return data }
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 }
        let start = u32(4) == 2 ? 16 + u32(8) + u32(12) : 12 + u32(8)
        guard start < data.count else { throw Failure("この .crx ファイルは壊れています。") }
        return Data(data.dropFirst(start))
    }

    // MARK: zip

    struct Entry {
        let name: String
        let method: Int
        let size: Int
        let packed: Data

        func contents() throws -> Data {
            if method == 0 { return packed }
            guard method == 8 else { throw Failure("この形式の圧縮には対応していません。") }
            if size == 0 { return Data() }
            var out = Data(count: size)
            let written = out.withUnsafeMutableBytes { dst in
                packed.withUnsafeBytes { src -> Int in
                    guard let d = dst.bindMemory(to: UInt8.self).baseAddress, let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(d, size, s, packed.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard written == size else { throw Failure("ファイルが壊れています（\(name)）。") }
            return out
        }
    }

    /// zip の目次（末尾にある）を読む
    static func entries(_ data: Data) throws -> [Entry] {
        let bad = Failure("zip として開けませんでした。")
        let n = data.count
        return try data.withUnsafeBytes { raw -> [Entry] in
            func u16(_ i: Int) -> Int { Int(raw[i]) | Int(raw[i + 1]) << 8 }
            func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
            guard n >= 22 else { throw bad }
            var end = n - 22
            let limit = max(0, n - 22 - 65_535)
            while end >= limit, u32(end) != 0x0605_4b50 { end -= 1 }
            guard end >= limit else { throw bad }
            let count = u16(end + 10)
            var p = u32(end + 16)
            guard count <= maxFiles else { throw Failure("ファイルの数が多すぎます。") }
            var list: [Entry] = []
            for _ in 0..<count {
                guard p + 46 <= n, u32(p) == 0x0201_4b50 else { throw bad }
                let flags = u16(p + 8), method = u16(p + 10), packedSize = u32(p + 20), size = u32(p + 24)
                let nameLength = u16(p + 28), local = u32(p + 42)
                guard p + 46 + nameLength <= n, local + 30 <= n, u32(local) == 0x0403_4b50 else { throw bad }
                guard flags & 1 == 0 else { throw Failure("パスワードのかかったファイルは開けません。") }
                guard size <= maxTotal else { throw Failure("ファイルが大きすぎます。") }
                let start = local + 30 + u16(local + 26) + u16(local + 28)
                guard start + packedSize <= n else { throw bad }
                let name = String(decoding: raw[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
                list.append(Entry(name: name, method: method, size: size, packed: Data(raw[start..<(start + packedSize)])))
                p += 46 + nameLength + u16(p + 30) + u16(p + 32)
            }
            return list
        }
    }
}
