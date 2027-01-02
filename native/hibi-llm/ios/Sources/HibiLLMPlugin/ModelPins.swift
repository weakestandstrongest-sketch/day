import Foundation
import CryptoKit

/// 受け取ってよい AI のモデル。中身の指紋（SHA-256）と版を決めておき、1ビットでもちがうものは使わずに捨てる。
/// （配っている場所が乗っ取られたり、途中ですり替えられたりしても、知らないファイルを開かないように）
/// モデルを足す・新しくするときは、Hugging Face の api/models/<名前>?blobs=true の sha と lfs.sha256 を書き写す。
enum ModelPins {
    static let all: [String: (rev: String, sha: String)] = [
        "Qwen3.5-4B-Q4_K_M.gguf": ("e87f176479d0855a907a41277aca2f8ee7a09523", "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4"),
        "LFM3-VL-2B-Q4_K_M.gguf": ("1add221a5ea6c047fcf1eaaf2d247939d7cf8849", "56dac2e192ff0d9ab8507f4f1aeb4aed0463449bbbefaac79497f041c95f21eb"),
        "Ternary-Bonsai-2-9B-Q2_0.gguf": ("82265ccc78ddaac4700286a35e9badcc32376dd9", "1f884aa56aacd2bbbb2e4b7abaead2b1102b74a9c75a23fc33dab916813a384d"),
        "Hy-MT3-1.8B-Q4_K_M.gguf": ("02969629feae5b30a9c084179517a5de188f8862", "bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942"),
    ]
    /// 決めた版の住所に直す。知らないモデルは nil（受け取らない）
    static func url(_ u: URL) -> URL? {
        guard u.scheme == "https", u.host == "huggingface.co", u.query == nil, u.user == nil, u.port == nil, let pin = all[u.lastPathComponent] else { return nil }
        var parts = u.pathComponents.filter { $0 != "/" } // 持ち主 / 名前 / resolve / 版 / ファイル
        guard parts.count == 5, parts[2] == "resolve" else { return nil }
        parts[3] = pin.rev
        return URL(string: "https://huggingface.co/" + parts.joined(separator: "/"))
    }
    /// 受け取ったファイルが、決めたものと同じか
    static func check(_ file: URL, _ name: String) -> Bool {
        guard let pin = all[name], let h = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? h.close() }
        var s = SHA256()
        while true {
            let more: Bool? = autoreleasepool {
                guard let d = try? h.read(upToCount: 8 << 20) else { return nil }
                s.update(data: d)
                return !d.isEmpty
            }
            guard let more else { return false }
            if !more { break }
        }
        return s.finalize().map { String(format: "%02x", $0) }.joined() == pin.sha
    }
    static let broken = NSError(domain: "HibiLLM", code: 3, userInfo: [NSLocalizedDescriptionKey: "中身が本物と確かめられなかったので、使わずに消しました。もう一度お試しください"])
}
