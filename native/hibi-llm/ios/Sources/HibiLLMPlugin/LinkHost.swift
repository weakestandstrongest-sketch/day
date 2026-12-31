import Foundation
import UIKit

/// リンク保存アプリ（links/）の iPhone 側：共有から入れたものを渡す・題名と絵を調べる・そのアプリで開く
@MainActor
enum LinkHost {
    static func run(_ m: [String: Any]) async -> [String: Any] {
        switch m["do"] as? String ?? "" {
        case "take":
            let w = LinkBox.waiting()
            return ["list": w.map { k, v in v.merging(["file": k]) { a, _ in a } }]
        case "done":
            LinkBox.drop(m["files"] as? [String] ?? []); return [:]
        case "meta":
            let d = try? JSONSerialization.data(withJSONObject: ["g": m["g"] as? [String] ?? [], "k": m["k"] as? [String] ?? []])
            return ["ok": d.map { HibiGroup.write($0, LinkBox.meta) } ?? false]
        case "look":
            guard let u = web(m) else { return [:] }
            let f = await LinkFetch.look(u); var r: [String: Any] = ["t": f.title]
            if let i = f.image, let (d, w, h) = LinkFetch.jpeg(i) { r["img"] = d.base64EncodedString(); r["w"] = w; r["h"] = h }
            return r
        case "open": // そのサイトのアプリが入っていれば、アプリで。なければ false（ひび手帳の中のブラウザで開く）
            guard let u = web(m) else { return ["ok": false] }
            let ok = await UIApplication.shared.open(u, options: [.universalLinksOnly: true])
            return ["ok": ok]
        default: return [:]
        }
    }

    private static func web(_ m: [String: Any]) -> URL? {
        guard let s = m["url"] as? String, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return u
    }
}
