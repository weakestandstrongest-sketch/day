import SwiftUI
import UniformTypeIdentifiers

/// 設定 → 拡張機能
struct ExtensionsView: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @State private var removing: InstalledExtension?

    private var store: ExtensionStore { app.extensions }
    private static let fileTypes = [UTType.zip] + ["xpi", "crx"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        Form {
            if !ExtensionStore.supported {
                Section { Text("拡張機能を使うには、iOS 18.4 以上が必要です。") }
            } else {
                if store.ubol == nil { featured }
                ForEach(store.items) { section($0) }
                Section {
                    Button { picking = true } label: { Label("ファイルから入れる", systemImage: "folder") }
                } footer: {
                    Text("Firefox 用の .xpi、Chrome 用の .crx、.zip を入れられます。Safari と同じ仕組みで動くので、動かないものもあります。拡張機能は開いたページの中身を読めるので、作った人の分かるものだけを入れてください。")
                }
            }
        }
        .disabled(store.busy)
        .overlay { if store.busy { ProgressView("入れています").controlSize(.large).padding(22).glass(RoundedRectangle(cornerRadius: 24, style: .continuous)) } }
        .navigationTitle("拡張機能")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.fileTypes) { result in
            guard case .success(let url) = result else { return }
            Task { if await store.install(file: url) { reload() } }
        }
        .alert("拡張機能", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) {
            Button("OK") {}
        } message: {
            Text(store.errorText ?? "")
        }
        .confirmationDialog("「\(removing?.name ?? "")」を外しますか？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("外す", role: .destructive) {
                if let item = removing { Task { await store.remove(item); reload() } }
            }
        } message: {
            Text("この拡張機能の設定も消えます。")
        }
    }

    /// 入れたり外したりしたあと、いま見ているページに反映する
    private func reload() {
        if let tab = app.tabs.current, !tab.isBlank { tab.reload() }
    }

    private var featured: some View {
        Section {
            Button {
                Task { if await store.installUBOL() { reload() } }
            } label: {
                Label("uBlock Origin Lite を入れる", systemImage: "shield.lefthalf.filled")
            }
        } header: {
            Text("おすすめ")
        } footer: {
            Text("広告をさらに強く止める、無料の拡張機能です。YouTube の動画の広告は、入れなくてもアプリの広告ブロックで消します。作者の配布ページ（GitHub）から取ってきて、週に1回新しくします。")
        }
    }

    private func section(_ item: InstalledExtension) -> some View {
        Section {
            Toggle(isOn: Binding(get: { item.enabled }, set: { on in Task { await store.setEnabled(item, on); reload() } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                    Text(item.version).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let problem = store.problems[item.id] {
                Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            if store.preparing.contains(item.id) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("ルールを準備しています（1分ほど）。このまま使えます。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if store.running.contains(item.id) {
                Button { store.pressButton(item.id) } label: { Label("このページでの動き", systemImage: "puzzlepiece.extension") }
                if store.hasOptions(item.id) {
                    Button { store.openOptions(item.id) } label: { Label("拡張機能の設定", systemImage: "slider.horizontal.3") }
                }
            }
            Toggle("プライベートタブでも使う", isOn: Binding(get: { item.allowPrivate }, set: { on in Task { await store.setAllowPrivate(item, on) } }))
            if item.isUBOL {
                Button { Task { if await store.installUBOL() { reload() } } } label: { Label("今すぐ新しくする", systemImage: "arrow.triangle.2.circlepath") }
            }
            Button(role: .destructive) { removing = item } label: { Label("外す", systemImage: "trash") }
        } footer: {
            if !item.summary.isEmpty { Text(item.summary) }
        }
    }
}
