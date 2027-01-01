import SwiftUI
import WebKit

/// 裏で開いている YouTube Music のページ。曲を鳴らすのも、一覧を取ってくるのも、このページがする。
/// yoi と同じ場所にログインを覚えるので、yoi で YouTube にログインしていれば、そのまま使える。
/// 動画のアプリ（Watch/）も、開くページと足すスクリプトを変えて、同じものを使う。
@MainActor
final class MuEngine: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// 開くページ
    var home: URL
    enum Problem: LocalizedError {
        case offline, page(String)
        var errorDescription: String? {
            switch self {
            case .offline: return "YouTube につながりませんでした"
            case .page(let why): return why
            }
        }
    }

    let webView: WKWebView
    /// 画面を閉じても鳴らし続けるしくみ（yoi と同じもの）
    private let keeper = MediaKeeper()
    var onEvent: (([String: Any]) -> Void)?
    /// ログインの状態が変わったかもしれない（ページを開き直した）
    var onReady: ((Bool) -> Void)?
    private(set) var signedIn = false
    private var opening: Task<Void, Error>?
    /// いま映像を出している置き場所
    weak var front: MuScreen.Holder?

    init(home: URL = URL(string: "https://music.youtube.com/")!, scripts: [String] = []) {
        self.home = home
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let controller = config.userContentController
        // 自分のスクリプトを先に入れる：曲が終わったことを、ページより先に受け取るため
        controller.addUserScript(WKUserScript(source: MuScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        for s in scripts { controller.addUserScript(WKUserScript(source: s, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }
        MediaKeeper.install(on: controller)
        YouTubeAds.install(on: controller)
        controller.add(keeper, contentWorld: .defaultClient, name: "orbitMedia")
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        super.init()
        controller.add(MuWeakHandler(self), contentWorld: .page, name: "muEvent")
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(returned), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    private var wasAway = false
    @objc private func left() { wasAway = true }
    /// 画面を離れて戻ると、音だけが続いて映像が黒いままになることがある：映像を出し直す
    @objc private func returned() {
        guard wasAway else { return }
        wasAway = false
        Task { try? await Task.sleep(for: .milliseconds(350)); redraw() }
    }
    func redraw() {
        guard let front, front.window != nil else { return }
        front.claim()
        Task { _ = try? await run("return window.__mu && __mu.redraw()") }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == home.host(), let info = message.body as? [String: Any] else { return }
        onEvent?(info)
    }

    // iPhone がメモリを空けるためにページを片づけたとき：次に使うときに開き直す
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        opening = nil
        onEvent?(["name": "lost"])
    }

    /// 使えるようになるまで待つ
    func open() async throws {
        if let opening { return try await opening.value }
        let task = Task { try await load() }
        opening = task
        do { try await task.value } catch { opening = nil; throw error }
    }

    /// 終わらせる：ページを片づける（このあとは使わない）
    func shut() {
        opening?.cancel()
        onEvent = nil; onReady = nil
        keeper.forget(webView)
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.configuration.userContentController.removeAllUserScripts()
        webView.removeFromSuperview()
        webView.loadHTMLString("", baseURL: nil) // 音をすぐ止める
    }

    func reopen() async throws { opening = nil; try await open() }

    private func load() async throws {
        webView.load(URLRequest(url: home, timeoutInterval: 20))
        for _ in 0..<80 {
            try await Task.sleep(for: .milliseconds(250))
            guard webView.url?.host() == home.host() else { continue }
            if (try? await run("return !!window.__mu && __mu.ready()")) as? Bool == true {
                signedIn = (try? await run("return __mu.loggedIn()")) as? Bool ?? false
                onReady?(signedIn)
                return
            }
        }
        throw Problem.offline
    }

    @discardableResult
    func run(_ body: String, _ arguments: [String: Any] = [:], world: WKContentWorld = .page) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world)
    }

    func ask<T: Decodable>(_ type: T.Type, _ body: String, _ arguments: [String: Any] = [:]) async throws -> T {
        try await open()
        guard let text = try await run(body, arguments) as? String else { throw Problem.offline }
        return try JSONDecoder().decode(T.self, from: Data(text.utf8))
    }

    /// プレーヤーを用意する。最初の画面で出てこなければ、曲のページを直接開く
    func readyPlayer(for id: String) async -> Bool {
        if await waitForPlayer() { return true }
        guard let url = URL(string: "https://\(home.host() ?? "")/watch?v=\(id)") else { return false }
        webView.load(URLRequest(url: url, timeoutInterval: 20))
        try? await Task.sleep(for: .seconds(1))
        return await waitForPlayer()
    }

    /// 音だけのときの置き場所：ひび手帳の画面のうしろ
    func tuckAway(in window: UIWindow?) {
        guard let window = window ?? webView.window else { return }
        webView.transform = .identity
        webView.frame = window.bounds
        window.insertSubview(webView, at: 0)
        Task { _ = try? await run("__mu.stage(false)") }
    }

    /// プレーヤーが出てくるまで待つ
    func waitForPlayer() async -> Bool {
        for _ in 0..<40 {
            if (try? await run("var p = document.getElementById('movie_player'); return !!(p && p.loadVideoById)")) as? Bool == true { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }
}
