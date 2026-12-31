import Foundation
import LinkPresentation
import UIKit
import UniformTypeIdentifiers

// このファイルは、アプリ本体（プラグイン）と共有の拡張機能 HibiShare の両方に入る（GitHub Actions が拡張機能にもコピーする）。

/// リンクの題名と絵を調べる。iPhone がそのサイトを直接読むだけで、ほかのところは通らない
@MainActor
enum LinkFetch {
    struct Found { var title = "", image: UIImage? }

    static func look(_ url: URL, wait: TimeInterval = 14) async -> Found {
        let p = LPMetadataProvider(); p.timeout = wait
        let meta: LPLinkMetadata? = await withCheckedContinuation { c in p.startFetchingMetadata(for: url) { m, _ in withExtendedLifetime(p) {}; c.resume(returning: m) } }
        guard let meta else { return Found() }
        var f = Found(title: (meta.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        if let i = meta.imageProvider { f.image = await image(i) }
        return f
    }

    private static func image(_ p: NSItemProvider) async -> UIImage? {
        guard p.canLoadObject(ofClass: UIImage.self) else { return nil }
        return await withCheckedContinuation { c in _ = p.loadObject(ofClass: UIImage.self) { o, _ in c.resume(returning: o as? UIImage) } }
    }

    /// 一覧で見る大きさの JPEG にする
    static func jpeg(_ im: UIImage, side: CGFloat = 900) -> (Data, Int, Int)? {
        let s = min(1, side / max(im.size.width, im.size.height, 1)), z = CGSize(width: max(1, (im.size.width * s).rounded()), height: max(1, (im.size.height * s).rounded()))
        guard im.size.width > 0, im.size.height > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let out = UIGraphicsImageRenderer(size: z, format: f).image { c in UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: z)); im.draw(in: CGRect(origin: .zero, size: z)) }
        guard let d = out.jpegData(compressionQuality: 0.82) else { return nil }
        return (d, Int(z.width), Int(z.height))
    }
}

/// 共有から入れたものの置き場（アプリと拡張機能で分け合う）。1件が1つのファイル link-….json
enum LinkBox {
    static let meta = "link-meta.json"

    static func put(_ m: [String: Any]) -> Bool {
        guard let d = try? JSONSerialization.data(withJSONObject: m) else { return false }
        return HibiGroup.write(d, "link-\(UUID().uuidString).json")
    }

    /// まだ受け取っていないもの：[ファイルの名前: 中身]
    static func waiting(max: Int = 20) -> [String: [String: Any]] {
        var out: [String: [String: Any]] = [:]
        for f in HibiGroup.folders {
            for u in (try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? [] {
                let n = u.lastPathComponent
                guard out.count < max, n.hasPrefix("link-"), n.hasSuffix(".json"), n != meta, out[n] == nil, let d = try? Data(contentsOf: u), let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                out[n] = m
            }
        }
        return out
    }

    static func drop(_ names: [String]) {
        for n in names where n.hasPrefix("link-") && !n.contains("/") && n != meta { for f in HibiGroup.folders { try? FileManager.default.removeItem(at: f.appendingPathComponent(n)) } }
    }
}
