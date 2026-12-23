import Foundation
import Observation
import WebKit

/// 入れてある拡張機能ひとつ分の記録
struct InstalledExtension: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var version: String
    var summary: String
    var enabled = true
    /// プライベートタブでも使う
    var allowPrivate = false
    /// manifest.json のある場所（id のフォルダからの相対。直下なら空）
    var root = ""
    var installedAt = Date()
    /// uBlock Origin Lite（自動で新しくする）
    var isUBOL = false
}

/// 拡張機能を入れる・外す・新しくする。動かすのは ExtensionEngine（iOS 18.4 から）。
@MainActor
@Observable
final class ExtensionStore {
    private(set) var items: [InstalledExtension] = []
    /// いま動いているもの
    private(set) var running: Set<UUID> = []
    private(set) var problems: [UUID: String] = [:]
    /// ルールを組み立てているところ
    private(set) var preparing: Set<UUID> = []
    private(set) var busy = false
    var errorText: String?

    @ObservationIgnored private var checking = false
    @ObservationIgnored private var settling: [UUID: UUID] = [:]
    @ObservationIgnored private var engineBox: AnyObject?
    @ObservationIgnored private var lastCheck: Date? {
        get { OrbitEmbed.defaults.object(forKey: "ext.ubol.check") as? Date }
        set { OrbitEmbed.defaults.set(newValue, forKey: "ext.ubol.check") }
    }

    static var supported: Bool { if #available(iOS 18.4, *) { return true } else { return false } }

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("OrbitExtensions", isDirectory: true)
    }()
    private static var listFile: URL { folder.appendingPathComponent("list.json") }

    init() {
        if let data = try? Data(contentsOf: Self.listFile), let list = try? JSONDecoder().decode([InstalledExtension].self, from: data) {
            items = list
        }
    }

    var hasEnabled: Bool { Self.supported && items.contains(where: \.enabled) }
    var ubol: InstalledExtension? { items.first(where: \.isUBOL) }

    @available(iOS 18.4, *)
    var engine: ExtensionEngine {
        if let e = engineBox as? ExtensionEngine { return e }
        let e = ExtensionEngine()
        engineBox = e
        return e
    }

    /// タブを作る前に、WebView の設定に拡張機能の仕組みをつなぐ
    func attach(to configuration: BrowserConfiguration, tabs: TabStore) {
        guard #available(iOS 18.4, *) else { return }
        engine.tabs = tabs
        configuration.standard.webExtensionController = engine.controller
        configuration.privateMode.webExtensionController = engine.controller
        // 広告ブロックの切り替えでページのスクリプトを入れ直すと、拡張機能のスクリプトも消えるので、読み込み直す
        configuration.onScriptsReset = { [weak self] in Task { await self?.restart() } }
    }

    /// 起動したとき：オンのものを読み込む
    func start() async {
        for item in items where item.enabled { await load(item) }
    }

    private func restart() async {
        guard #available(iOS 18.4, *) else { return }
        for id in running { engine.unload(id) }
        running = []
        await start()
    }

    private func load(_ item: InstalledExtension) async {
        guard #available(iOS 18.4, *) else { return }
        do {
            try await engine.load(item, from: location(item))
            running.insert(item.id)
            problems[item.id] = nil
            if item.isUBOL { Task { await settle(item.id) } }
        } catch {
            problems[item.id] = error.localizedDescription
        }
    }

    @available(iOS 18.4, *)
    private func settle(_ id: UUID) async {
        preparing.insert(id)
        let round = UUID()
        settling[id] = round
        let ready = await engine.settle(id)
        guard settling[id] == round else { return } // あとから読み込み直したほうにまかせる
        preparing.remove(id)
        if running.contains(id), !ready { problems[id] = "準備が終わりませんでした。いちどオフにして、オンにし直してください。" }
    }

    private func unload(_ id: UUID) {
        guard #available(iOS 18.4, *) else { return }
        engine.unload(id)
        running.remove(id)
        preparing.remove(id)
        settling[id] = nil
    }

    private func location(_ item: InstalledExtension) -> URL {
        let base = Self.folder.appendingPathComponent(item.id.uuidString, isDirectory: true)
        return item.root.isEmpty ? base : base.appendingPathComponent(item.root, isDirectory: true)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: Self.listFile, options: .atomic) }
    }

    // MARK: 入れる・外す

    func installUBOL() async -> Bool {
        await work {
            let release = try await ExtensionPackage.latestUBOL()
            let data = try await ExtensionPackage.download(release.url)
            try await self.add(data, replacing: self.ubol, isUBOL: true)
            self.lastCheck = Date()
        }
    }

    /// 手もとの uBlock Origin Lite の Safari 用ファイルから入れる（テスト用）
    func installUBOL(data: Data) async -> Bool {
        await work { try await self.add(data, replacing: self.ubol, isUBOL: true) }
    }

    func install(file: URL) async -> Bool {
        await work {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            try await self.add(Data(contentsOf: file), replacing: nil, isUBOL: false)
        }
    }

    /// 週に1回、uBlock Origin Lite を新しくする（YouTube は広告の出し方をよく変えるので、古いままだと効かなくなる）
    func updateIfStale() async {
        guard Self.supported, let current = ubol, current.enabled, !busy, !checking else { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < 7 * 24 * 3600 { return }
        checking = true
        defer { checking = false }
        guard let release = try? await ExtensionPackage.latestUBOL() else { return }
        lastCheck = Date()
        guard release.version != current.version, let data = try? await ExtensionPackage.download(release.url) else { return }
        try? await add(data, replacing: current, isUBOL: true)
    }

    private func work(_ job: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        busy = true
        errorText = nil
        defer { busy = false }
        do { try await job(); return true } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func add(_ data: Data, replacing old: InstalledExtension?, isUBOL: Bool) async throws {
        guard #available(iOS 18.4, *) else { throw ExtensionPackage.Failure("iOS 18.4 以上が必要です。") }
        let fm = FileManager.default
        let id = old?.id ?? UUID()
        let work = Self.folder.appendingPathComponent("new-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        let root = try await Task.detached(priority: .userInitiated) { try ExtensionPackage.unpack(data, to: work) }.value
        // 入れる前に、この iPhone で読めるものか確かめる（読めないものは、今のものを残したままやめる）
        let info = try await ExtensionEngine.inspect(root)
        if !isUBOL {
            guard await engine.confirmInstall(info) else { throw ExtensionPackage.Failure("入れるのをやめました。") }
        }
        var item = old ?? InstalledExtension(id: id, name: "", version: "", summary: "")
        item.name = info.name
        item.version = info.version
        item.summary = info.summary
        item.root = root.standardizedFileURL == work.standardizedFileURL ? "" : root.lastPathComponent
        item.isUBOL = isUBOL
        if old != nil { unload(id) }
        let home = Self.folder.appendingPathComponent(id.uuidString, isDirectory: true)
        try? fm.removeItem(at: home)
        try fm.moveItem(at: work, to: home)
        if let i = items.firstIndex(where: { $0.id == id }) { items[i] = item } else { items.append(item) }
        save()
        if item.enabled { await load(item) }
    }

    func setEnabled(_ item: InstalledExtension, _ on: Bool) async {
        guard let i = items.firstIndex(where: { $0.id == item.id }), items[i].enabled != on else { return }
        items[i].enabled = on
        save()
        if on { await load(items[i]) } else { unload(item.id) }
    }

    func setAllowPrivate(_ item: InstalledExtension, _ on: Bool) async {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].allowPrivate = on
        save()
        guard items[i].enabled else { return }
        unload(item.id)
        await load(items[i])
    }

    func remove(_ item: InstalledExtension) async {
        if #available(iOS 18.4, *) { await engine.erase(item.id) }
        running.remove(item.id)
        problems[item.id] = nil
        items.removeAll { $0.id == item.id }
        save()
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(item.id.uuidString, isDirectory: true))
    }

    // MARK: 開く

    func hasOptions(_ id: UUID) -> Bool {
        guard #available(iOS 18.4, *), running.contains(id) else { return false }
        return engine.hasOptions(id)
    }

    func openOptions(_ id: UUID) {
        if #available(iOS 18.4, *) { engine.openOptions(id) }
    }

    /// 拡張機能のボタンを押した（いま見ているページに対して）
    func pressButton(_ id: UUID) {
        if #available(iOS 18.4, *) { engine.pressButton(id) }
    }

    // MARK: タブの知らせ（TabStore から）

    func tabsChanged(opened: [BrowserTab], closed: [BrowserTab]) {
        if #available(iOS 18.4, *) { engine.tabsChanged(opened: opened, closed: closed) }
    }

    func tabSelected(_ tab: BrowserTab?, previous: BrowserTab?) {
        if #available(iOS 18.4, *) { engine.tabSelected(tab, previous: previous) }
    }

    func pageChanged(_ tab: BrowserTab) {
        if #available(iOS 18.4, *) { engine.pageChanged(tab) }
    }
}
