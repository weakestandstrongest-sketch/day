import Foundation
import Observation
import WebKit

struct DownloadItem: Identifiable, Equatable {
    enum State: Equatable { case running, done, failed(String) }
    let id = UUID()
    var name: String
    var file: URL?
    var progress = 0.0
    var state = State.running
}

/// ページからのダウンロード。書類フォルダの「Orbit」に入れる。
@MainActor
@Observable
final class DownloadStore: NSObject, WKDownloadDelegate {
    private(set) var items: [DownloadItem] = []
    /// 始まった・終わったの知らせ
    @ObservationIgnored var onNotice: ((String, String) -> Void)?
    @ObservationIgnored private var active: [ObjectIdentifier: (download: WKDownload, id: UUID, watch: NSKeyValueObservation?)] = [:]

    static let folder: URL = {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbit", isDirectory: true)
    }()

    override init() {
        super.init()
        reload()
    }

    /// 前に落としたもの（フォルダにあるファイル）を並べる
    func reload() {
        let running = items.filter { $0.state != .done }
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let busy = Set(running.compactMap { $0.file?.lastPathComponent })
        items = running + files.filter { !busy.contains($0.lastPathComponent) }.sorted { date($0) > date($1) }
            .map { DownloadItem(name: $0.lastPathComponent, file: $0, progress: 1, state: .done) }
    }

    func start(_ download: WKDownload) {
        let item = DownloadItem(name: download.originalRequest?.url?.lastPathComponent ?? "ファイル")
        items.insert(item, at: 0)
        download.delegate = self
        let watch = download.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] p, _ in
            let value = p.fractionCompleted
            Task { @MainActor in self?.update(item.id) { $0.progress = value } }
        }
        active[ObjectIdentifier(download)] = (download, item.id, watch)
    }

    func remove(_ item: DownloadItem) {
        if let hit = active.first(where: { $0.value.id == item.id }) {
            hit.value.download.cancel { _ in }
            active[hit.key] = nil
        }
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        items.removeAll { $0.id == item.id }
    }

    private func update(_ id: UUID, _ change: (inout DownloadItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    // MARK: WKDownloadDelegate

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let clean = suggestedFilename.replacingOccurrences(of: "/", with: "_")
        let base = (clean as NSString).deletingPathExtension, ext = (clean as NSString).pathExtension
        var url = Self.folder.appendingPathComponent(clean.isEmpty ? "ファイル" : clean)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = Self.folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        if let id = active[ObjectIdentifier(download)]?.id { update(id) { $0.name = url.lastPathComponent; $0.file = url } }
        onNotice?("ダウンロードしています：\(url.lastPathComponent)", "arrow.down.circle")
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let id = active.removeValue(forKey: ObjectIdentifier(download))?.id else { return }
        update(id) { $0.progress = 1; $0.state = .done }
        onNotice?("ダウンロードしました：\(items.first { $0.id == id }?.name ?? "")", "checkmark.circle")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let id = active.removeValue(forKey: ObjectIdentifier(download))?.id else { return }
        if let file = items.first(where: { $0.id == id })?.file { try? FileManager.default.removeItem(at: file) }
        update(id) { $0.state = .failed(error.localizedDescription); $0.file = nil }
        onNotice?("ダウンロードできませんでした", "exclamationmark.triangle")
    }
}
