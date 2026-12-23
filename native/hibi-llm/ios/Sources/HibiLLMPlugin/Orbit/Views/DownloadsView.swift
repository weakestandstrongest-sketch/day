import QuickLook
import SwiftUI

/// 落としたファイルの一覧
struct DownloadsView: View {
    @Environment(AppModel.self) private var app
    @State private var preview: URL?

    var body: some View {
        let store = app.tabs.downloads
        List {
            ForEach(store.items) { item in
                Button { if item.state == .done { preview = item.file } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: icon(item)).font(.title3).foregroundStyle(Theme.accent).frame(width: 30)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).lineLimit(2)
                            switch item.state {
                            case .running: ProgressView(value: item.progress)
                            case .done: Text(size(item.file)).font(.caption).foregroundStyle(.secondary)
                            case .failed(let why): Text(why).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer(minLength: 0)
                        if item.state == .done, let file = item.file {
                            ShareLink(item: file) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions { Button("削除", role: .destructive) { store.remove(item) } }
            }
        }
        .overlay {
            if store.items.isEmpty {
                ContentUnavailableView("まだありません", systemImage: "arrow.down.circle", description: Text("ページから保存したファイルがここに並びます。"))
            }
        }
        .navigationTitle("ダウンロード")
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($preview)
        .onAppear { store.reload() }
    }

    private func icon(_ item: DownloadItem) -> String {
        switch (item.name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "gif", "heic", "webp": return "photo"
        case "mp3", "m4a", "wav": return "music.note"
        case "mp4", "mov": return "film"
        case "zip": return "doc.zipper"
        default: return "doc"
        }
    }

    private func size(_ file: URL?) -> String {
        let bytes = (try? file?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
