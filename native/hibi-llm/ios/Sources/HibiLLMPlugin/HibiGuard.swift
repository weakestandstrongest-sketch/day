import UIKit
import WebKit
import Capacitor

/// iPhone の機能（プラグイン）を呼べるのを、ひび手帳の本体のページだけにする番人。
///
/// Capacitor は、ページから来た頼みごとの送り主を見ない。ひび手帳は中に外のページ（乗換案内・野球速報・凪など）を開くので、
/// そのページや、そこに混ざった広告などからも、位置・写真・アラームなどを頼めてしまう。
/// ここで送り主を確かめて、本体の画面（capacitor://localhost のいちばん外側）以外からのものは捨てる。
/// カメラ・マイク・動きのセンサーの許可も、アプリに入っているページにだけ出す。
final class HibiGuard: NSObject, WKScriptMessageHandler, WKUIDelegate {
    nonisolated(unsafe) private weak var base: NSObject?
    private weak var handler: (any WKScriptMessageHandler)?
    private(set) static var refused = 0

    private init(base: NSObject, handler: any WKScriptMessageHandler) { self.base = base; self.handler = handler; super.init() }

    /// WebView ができたあと・ページを読み込む前に1回だけ呼ぶ
    static func install(_ web: WKWebView?) {
        guard let web, !(web.uiDelegate is HibiGuard), let old = web.uiDelegate as? NSObject, let h = old as? any WKScriptMessageHandler else { return }
        let g = HibiGuard(base: old, handler: h), c = web.configuration.userContentController
        c.removeScriptMessageHandler(forName: "bridge")
        c.add(g, name: "bridge") // ここで持たれるので、消えない（uiDelegate は弱い参照）
        web.uiDelegate = g
        if #available(iOS 16.4, *) { web.isInspectable = false } // パソコンをつないで中を見ることも、できなくする
    }

    static func ours(_ o: WKSecurityOrigin) -> Bool { o.protocol == "capacitor" && o.host == "localhost" }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, Self.ours(message.frameInfo.securityOrigin) else { Self.refused += 1; return }
        handler?.userContentController(controller, didReceive: message)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(Self.ours(origin) && Self.ours(frame.securityOrigin) ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(Self.ours(origin) && Self.ours(frame.securityOrigin) ? .grant : .deny)
    }

    // そのほか（確認の窓・新しい窓など）は、もとの Capacitor にまかせる
    override func responds(to s: Selector!) -> Bool { super.responds(to: s) || (base?.responds(to: s) ?? false) }
    override func forwardingTarget(for s: Selector!) -> Any? { base?.responds(to: s) == true ? base : super.forwardingTarget(for: s) }
}

/// ロックを使っているとき、アプリの切り替え画面（iPhone が撮る縮小の絵）に、日記の中身を写さない
@MainActor
enum HibiCover {
    private static let key = "hibi.cover"
    private static var started = false
    private static var views: [UIView] = []
    static var on: Bool { get { UserDefaults.standard.bool(forKey: key) } set { UserDefaults.standard.set(newValue, forKey: key) } }

    static func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { show() } }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { hide() } }
    }
    private static func show() {
        guard on, views.isEmpty else { return }
        for s in UIApplication.shared.connectedScenes { for w in (s as? UIWindowScene)?.windows ?? [] where !w.isHidden {
            let v = UIView(frame: w.bounds); v.backgroundColor = .black; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; v.layer.zPosition = 10_000
            w.addSubview(v); views.append(v)
        } }
    }
    /// ページのほうの鍵の画面が描かれるまで、ほんの少し待ってからめくる
    private static func hide() {
        let old = views; views = []
        guard !old.isEmpty else { return }
        UIView.animate(withDuration: 0.18, delay: 0.3, options: .allowUserInteraction) { for v in old { v.alpha = 0 } } completion: { _ in for v in old { v.removeFromSuperview() } }
    }
}

/// 曲さがし・アプリさがしの問い合わせ。ページによそのスクリプトを読み込ませず、ここで受け取って文字だけを渡す
final class HibiSongs: NSObject, URLSessionTaskDelegate {
    static let hosts: Set<String> = ["itunes.apple.com", "api.deezer.com"], limit = 2_000_000
    static func ok(_ u: URL?) -> Bool { u?.scheme == "https" && hosts.contains(u?.host ?? "") && u?.user == nil && u?.port == nil }
    static func get(_ s: String) async throws -> String {
        guard let u = URL(string: s), ok(u) else { throw URLError(.badURL) }
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 12
        let session = URLSession(configuration: c, delegate: HibiSongs(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, r) = try await session.bytes(from: u)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var d = Data(); d.reserveCapacity(64_000)
        for try await b in bytes { d.append(b); if d.count > limit { throw URLError(.dataLengthExceedsMaximum) } }
        return String(decoding: d, as: UTF8.self)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.ok(request.url) ? request : nil) // 決めた相手の外へは、ついて行かない
    }
}
