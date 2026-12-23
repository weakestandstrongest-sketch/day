import UIKit
import WebKit

/// 拡張機能を動かす（WebKit の WKWebExtension。Safari の拡張機能と同じ仕組み）。
@available(iOS 18.4, *)
@MainActor
final class ExtensionEngine: NSObject, WKWebExtensionControllerDelegate {
    struct Info { let name: String; let version: String; let summary: String; let permissions: [String]; let hosts: [String] }

    /// Safari と同じ URL の形にする。uBlock Origin Lite などは、これを見て Safari 用の動きに切り替える
    static let scheme = "safari-web-extension"

    let controller: WKWebExtensionController
    weak var tabs: TabStore?
    private var contexts: [UUID: WKWebExtensionContext] = [:]
    private var proxies: [UUID: ExtensionTab] = [:]
    private lazy var normalWindow = ExtensionWindow(engine: self, isPrivate: false)
    private lazy var privateWindow = ExtensionWindow(engine: self, isPrivate: true)
    private var focusedPrivate: Bool?
    static var probe: Set<String> = [] // TEMP

    override init() {
        WKWebExtension.MatchPattern.registerCustomURLScheme(Self.scheme)
        // 決まった番号にしておくと、拡張機能が保存した設定が次に開いたときも残る
        let id = UUID(uuidString: "0B1770E5-7E5D-4C1A-9B5E-0A4D5B1E0001")!
        controller = WKWebExtensionController(configuration: .init(identifier: id))
        super.init()
        controller.delegate = self
    }

    // MARK: 読み込む・外す

    static func inspect(_ folder: URL) async throws -> Info {
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        return Info(name: ext.displayName ?? "名前のない拡張機能", version: ext.version ?? "", summary: ext.displayDescription ?? "",
                    permissions: ext.requestedPermissions.map(\.rawValue).sorted(),
                    hosts: ext.allRequestedMatchPatterns.map(\.string).sorted())
    }

    func load(_ item: InstalledExtension, from folder: URL) async throws {
        unload(item.id)
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let context = WKWebExtensionContext(for: ext)
        let host = item.id.uuidString.lowercased()
        context.uniqueIdentifier = host
        context.baseURL = URL(string: "\(Self.scheme)://\(host)/")!
        context.hasAccessToPrivateData = item.allowPrivate
        context.isInspectable = true
        // 入れるときに確かめたものは、まとめて許可する
        for p in ext.requestedPermissions { context.setPermissionStatus(.grantedExplicitly, for: p) }
        for m in ext.allRequestedMatchPatterns { context.setPermissionStatus(.grantedExplicitly, for: m) }
        try controller.load(context)
        contexts[item.id] = context
        // 裏で動く部分が立ち上がって、ブロックの一覧やスクリプトが入るまで待つ（時間がかかりすぎたら先へ進む）
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            let finish = { if !finished { finished = true; done.resume() } }
            context.loadBackgroundContent { _ in MainActor.assumeIsolated { finish() } }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                finish()
            }
        }
        focusedPrivate = nil
        noteFocus()
    }

    /// uBlock Origin Lite は、はじめて動くときにルールを組み立てたあと、そのまま固まることがある（WebKit の側の問題）。
    /// すると、ページの中で広告を消すスクリプトが入らず、YouTube の広告が消えない。
    /// 入るまで見守り、入らなければ読み込み直す。使えるようになったら true
    func settle(_ item: InstalledExtension, from folder: URL) async -> Bool {
        if Self.probe.contains("nosettle") { return true }
        for seconds in [15, 20, 30] {
            guard let context = contexts[item.id] else { return false }
            if await hasScripts(context, within: seconds) { return true }
            guard contexts[item.id] === context else { return false } // 待つあいだに外された・読み込み直された
            try? await load(item, from: folder)
        }
        guard let context = contexts[item.id] else { return false }
        return await hasScripts(context, within: 10)
    }

    /// ページに入れるスクリプトが登録されたか（拡張機能のページを見えないところで開いて、中から聞く）
    private func hasScripts(_ context: WKWebExtensionContext, within seconds: Int) async -> Bool {
        guard let configuration = context.webViewConfiguration, let url = context.optionsPageURL else { return false }
        let probe = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 320), configuration: configuration)
        probe.load(URLRequest(url: url))
        defer { probe.stopLoading() }
        let end = Date().addingTimeInterval(TimeInterval(seconds))
        while Date() < end {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let count = await withCheckedContinuation { (done: CheckedContinuation<Int, Never>) in
                probe.callAsyncJavaScript("return (await browser.scripting.getRegisteredContentScripts()).length", arguments: [:], in: nil, in: .page) { result in
                    done.resume(returning: (try? result.get()) as? Int ?? 0)
                }
            }
            if count > 0 { return true }
        }
        return false
    }

    func unload(_ id: UUID) {
        guard let context = contexts.removeValue(forKey: id) else { return }
        try? controller.unload(context)
    }

    /// 外すとき：保存していた設定も消す
    func erase(_ id: UUID) async {
        guard let context = contexts[id] else { return }
        let types = WKWebExtensionController.allExtensionDataTypes
        let record = await withCheckedContinuation { (done: CheckedContinuation<WKWebExtension.DataRecord?, Never>) in
            controller.fetchDataRecord(ofTypes: types, for: context) { done.resume(returning: $0) }
        }
        unload(id)
        guard let record else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            controller.removeData(ofTypes: types, from: [record]) { done.resume() }
        }
    }

    // MARK: ボタン・設定の画面

    func hasOptions(_ id: UUID) -> Bool { contexts[id]?.optionsPageURL != nil }

    func openOptions(_ id: UUID) {
        guard let context = contexts[id], let url = context.optionsPageURL else { return }
        showPage(url, of: context)
    }

    func pressButton(_ id: UUID) {
        guard let context = contexts[id] else { return }
        context.performAction(for: tabs?.current.map(proxy(for:)))
    }

    private func showPage(_ url: URL, of context: WKWebExtensionContext) {
        guard let configuration = context.webViewConfiguration, let top = Self.topViewController() else { return }
        let page = ExtensionPageController(url: url, title: context.webExtension.displayName ?? "拡張機能", configuration: configuration)
        top.present(UINavigationController(rootViewController: page), animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = (scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    private func ask(_ title: String, _ message: String, ok: String) async -> Bool {
        guard let top = Self.topViewController() else { return false }
        return await withCheckedContinuation { done in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { _ in done.resume(returning: false) })
            alert.addAction(UIAlertAction(title: ok, style: .default) { _ in done.resume(returning: true) })
            top.present(alert, animated: true)
        }
    }

    /// ファイルから入れるとき：何ができるようになるかを見せて確かめる
    func confirmInstall(_ info: Info) async -> Bool {
        let all = info.hosts.contains { $0 == "<all_urls>" || $0.contains("://*/") }
        let sites = info.hosts.isEmpty ? "サイトの中身：読みません"
            : all ? "サイトの中身：開いたすべてのページを読んだり変えたりできます"
            : "サイトの中身：" + info.hosts.prefix(5).joined(separator: "、") + (info.hosts.count > 5 ? " ほか" : "")
        let uses = info.permissions.isEmpty ? "" : "\n使う機能：" + info.permissions.joined(separator: "、")
        return await ask("「\(info.name)」を入れますか？", sites + uses + "\n\n作った人の分かるものだけを入れてください。", ok: "入れる")
    }

    // MARK: タブ

    func proxy(for tab: BrowserTab) -> ExtensionTab {
        if let p = proxies[tab.id] { return p }
        let p = ExtensionTab(tab: tab, engine: self)
        proxies[tab.id] = p
        return p
    }

    func window(isPrivate: Bool) -> ExtensionWindow { isPrivate ? privateWindow : normalWindow }

    func tabsChanged(opened: [BrowserTab], closed: [BrowserTab]) {
        for tab in opened { controller.didOpenTab(proxy(for: tab)) }
        for tab in closed {
            controller.didCloseTab(proxy(for: tab), windowIsClosing: false)
            proxies[tab.id] = nil
        }
    }

    func tabSelected(_ tab: BrowserTab?, previous: BrowserTab?) {
        guard let tab else { return }
        controller.didActivateTab(proxy(for: tab), previousActiveTab: previous.map(proxy(for:)))
        noteFocus()
    }

    func pageChanged(_ tab: BrowserTab) {
        controller.didChangeTabProperties([.URL, .title, .loading], for: proxy(for: tab))
    }

    /// ふつうのタブ／プライベートタブのどちらを見ているか（uBlock Origin Lite は、これをきっかけにブロックの一覧を入れ直す）
    private func noteFocus() {
        if Self.probe.contains("nofocus") { return }
        let isPrivate = tabs?.isPrivate ?? false
        guard focusedPrivate != isPrivate else { return }
        focusedPrivate = isPrivate
        controller.didFocusWindow(window(isPrivate: isPrivate))
    }

    // MARK: WKWebExtensionControllerDelegate

    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        let hasPrivate = tabs?.tabs.contains(where: \.isPrivate) ?? false
        let list = hasPrivate ? [normalWindow, privateWindow] : [normalWindow]
        return tabs?.isPrivate == true ? list.reversed() : list
    }

    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        window(isPrivate: tabs?.isPrivate ?? false)
    }

    func webExtensionController(_ controller: WKWebExtensionController, openNewTabUsing configuration: WKWebExtension.TabConfiguration,
                                for extensionContext: WKWebExtensionContext, completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
        // 拡張機能の中のページは、専用の画面で開く
        if let url = configuration.url, url.scheme == extensionContext.baseURL.scheme {
            showPage(url, of: extensionContext)
            completionHandler(nil, nil)
            return
        }
        guard let tabs else { completionHandler(nil, nil); return }
        let tab = tabs.newTab(url: configuration.url, select: configuration.shouldBeActive)
        completionHandler(proxy(for: tab), nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController, openOptionsPageFor extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping ((any Error)?) -> Void) {
        if let url = extensionContext.optionsPageURL { showPage(url, of: extensionContext) }
        completionHandler(nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController, presentActionPopup action: WKWebExtension.Action,
                                for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        guard let popup = action.popupViewController, let top = Self.topViewController() else { completionHandler(nil); return }
        popup.modalPresentationStyle = .pageSheet
        popup.sheetPresentationController?.detents = [.medium(), .large()]
        popup.sheetPresentationController?.prefersGrabberVisible = true
        top.present(popup, animated: true) { completionHandler(nil) }
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissions permissions: Set<WKWebExtension.Permission>,
                                in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void) {
        let list = permissions.map(\.rawValue).sorted().joined(separator: "、")
        Task { completionHandler(await allow(extensionContext, "使う機能：\(list)") ? permissions : [], nil) }
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>,
                                in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void) {
        let list = matchPatterns.map(\.string).sorted().prefix(6).joined(separator: "、")
        Task { completionHandler(await allow(extensionContext, "中身を読んだり変えたりするサイト：\(list)") ? matchPatterns : [], nil) }
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionToAccess urls: Set<URL>,
                                in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<URL>, Date?) -> Void) {
        let list = Set(urls.compactMap(\.host)).sorted().prefix(6).joined(separator: "、")
        Task { completionHandler(await allow(extensionContext, "中身を読んだり変えたりするサイト：\(list)") ? urls : [], nil) }
    }

    private func allow(_ context: WKWebExtensionContext, _ what: String) async -> Bool {
        await ask("「\(context.webExtension.displayName ?? "拡張機能")」に許可しますか？", what, ok: "許可")
    }
}

/// 拡張機能から見えるタブ
@available(iOS 18.4, *)
@MainActor
final class ExtensionTab: NSObject, WKWebExtensionTab {
    private weak var tab: BrowserTab?
    private weak var engine: ExtensionEngine?

    init(tab: BrowserTab, engine: ExtensionEngine) {
        self.tab = tab
        self.engine = engine
    }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { tab.flatMap { engine?.window(isPrivate: $0.isPrivate) } }
    func indexInWindow(for context: WKWebExtensionContext) -> Int {
        guard let tab, let list = engine?.tabs?.tabs.filter({ $0.isPrivate == tab.isPrivate }) else { return NSNotFound }
        return list.firstIndex { $0.id == tab.id } ?? NSNotFound
    }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { tab?.webView }
    func title(for context: WKWebExtensionContext) -> String? { tab?.title }
    func url(for context: WKWebExtensionContext) -> URL? { tab?.url }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !(tab?.isLoading ?? false) }
    func isPinned(for context: WKWebExtensionContext) -> Bool { tab?.isPinned ?? false }
    func isSelected(for context: WKWebExtensionContext) -> Bool { tab != nil && engine?.tabs?.current?.id == tab?.id }
    func size(for context: WKWebExtensionContext) -> CGSize { tab?.webView.bounds.size ?? .zero }

    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if let tab { engine?.tabs?.select(tab) }
        completionHandler(nil)
    }
    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if let tab { engine?.tabs?.close(tab) }
        completionHandler(nil)
    }
    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        tab?.load(url)
        completionHandler(nil)
    }
    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if fromOrigin { tab?.webView.reloadFromOrigin() } else { tab?.reload() }
        completionHandler(nil)
    }
    func goBack(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        tab?.goBack()
        completionHandler(nil)
    }
    func goForward(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        tab?.goForward()
        completionHandler(nil)
    }
}

/// 拡張機能から見えるウインドウ（ふつうのタブの入れものと、プライベートタブの入れもの）
@available(iOS 18.4, *)
@MainActor
final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    private weak var engine: ExtensionEngine?
    private let privateTabs: Bool

    init(engine: ExtensionEngine, isPrivate: Bool) {
        self.engine = engine
        privateTabs = isPrivate
    }

    private var list: [BrowserTab] { engine?.tabs?.tabs.filter { $0.isPrivate == privateTabs } ?? [] }

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { list.compactMap { engine?.proxy(for: $0) } }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        let current = engine?.tabs?.current
        let tab = current?.isPrivate == privateTabs ? current : list.max { $0.lastViewed < $1.lastViewed }
        return tab.flatMap { engine?.proxy(for: $0) }
    }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { .normal }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { privateTabs }
}

/// 拡張機能の設定などのページを開く画面
@available(iOS 18.4, *)
@MainActor
final class ExtensionPageController: UIViewController {
    private let webView: WKWebView

    init(url: URL, title: String, configuration: WKWebViewConfiguration) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nil, bundle: nil)
        self.title = title
        webView.load(URLRequest(url: url))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    override func loadView() { view = webView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    }
}
