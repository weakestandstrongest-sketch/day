import SwiftUI
import WebKit

/// ホーム・メッセージ・リールで開く、本物のサイト。yoi と同じ場所にログインを覚える。
/// サイト自身の下のバーは、このアプリのバーと重なるので隠す（中身には手を加えない）
@MainActor
final class WaSite: NSObject, WKNavigationDelegate, WKUIDelegate {
    let place: WaPlace
    let web: WKWebView
    private weak var model: WaModel?
    private var watching: [NSKeyValueObservation] = []
    private let puller = UIRefreshControl()

    init(_ place: WaPlace, model: WaModel) {
        self.place = place
        self.model = model
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = place == .reels || place == .tiktok ? [] : .audio
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        config.userContentController.addUserScript(WKUserScript(source: Self.tidy, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        if place == .tiktok { config.userContentController.addUserScript(WKUserScript(source: Self.stay, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)) }
        let frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        web = place == .reels || place == .tiktok ? WaFlatWeb(frame: frame, configuration: config) : WKWebView(frame: frame, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.underPageBackgroundColor = .black
        web.overrideUserInterfaceStyle = .dark
        web.scrollView.contentInsetAdjustmentBehavior = .never
        if WaPlace.homes.contains(place) {
            puller.tintColor = .white
            puller.addAction(UIAction { [weak self] _ in self?.web.reload() }, for: .valueChanged)
            web.scrollView.refreshControl = puller
        }
        watching = [
            web.observe(\.url) { [weak self] web, _ in MainActor.assumeIsolated { self?.moved() } },
            web.observe(\.title) { [weak self] web, _ in MainActor.assumeIsolated { self?.count() } }
        ]
        Task { await start() }
    }

    private func start() async {
        // X は iPhone の設定ではなく、自分の印で黒い画面にする。まだ選んでいないときだけ
        if place == .x {
            let store = web.configuration.websiteDataStore.httpCookieStore
            if await !store.allCookies().contains(where: { $0.name == "night_mode" && $0.domain.hasSuffix("x.com") }),
               let c = HTTPCookie(properties: [.domain: ".x.com", .path: "/", .name: "night_mode", .value: "2", .secure: "TRUE", .expires: Date().addingTimeInterval(86400 * 365)]) { await store.setCookie(c) }
        }
        if web.url == nil { go(place.url) }
    }

    func shut() { watching = []; web.stopLoading(); web.navigationDelegate = nil; web.uiDelegate = nil; web.removeFromSuperview() }
    func go(_ url: URL) { web.load(URLRequest(url: url)) }

    /// もう一度押したとき：上へ戻る。いちばん上なら最初のページへ
    func again() {
        if web.scrollView.contentOffset.y > 40 { web.scrollView.setContentOffset(.zero, animated: true) } else { go(place.url) }
    }

    private func moved() {
        // やりとりの画面とストーリーでは、下に入力欄（といいね）があるので、こちらのバーを引っこめる
        let path = web.url?.path() ?? "", story = path.hasPrefix("/stories/")
        if place == .instagram, model?.story != story { withAnimation(MuLook.spring) { model?.story = story } }
        if place == .dm { withAnimation(MuLook.spring) { model?.chatting = story || path.hasPrefix("/direct/t/") || path.hasPrefix("/direct/new") } }
    }

    /// 題名の先頭の「(2)」：まだ読んでいない数
    private func count() {
        guard place == .dm, let t = web.title else { return }
        model?.unread = t.firstMatch(of: #/^\((\d+)/#).flatMap { Int($0.1) } ?? 0
    }

    // iPhone がメモリを空けるために片づけたとき
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { puller.endRefreshing() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        puller.endRefreshing()
        if (error as NSError).code != NSURLErrorCancelled, (error as NSError).domain == NSURLErrorDomain { model?.say("\(place.label) につながりませんでした") }
    }

    // 「アプリで開く」などの、ウェブではない行き先へは行かない
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let s = action.request.url?.scheme?.lowercased() else { return .cancel }
        return ["https", "http", "about", "blob", "data"].contains(s) ? .allow : .cancel
    }

    // 新しい窓で開くものは、同じ画面で開く
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { done in
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { _ in done.resume(returning: false) })
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume(returning: true) })
            guard var top = webView.window?.rootViewController else { return done.resume(returning: false) }
            while let next = top.presentedViewController { top = next }
            top.present(a, animated: true)
        }
    }

    /// リールの映像の下に空いている高さ。止まっている映像が見えないときは nil
    func gap() async -> CGFloat? { (try? await web.callAsyncJavaScript(Self.measure, arguments: [:], in: nil, contentWorld: .defaultClient) as? Double).map { CGFloat($0) } }

    static let measure = #"""
    var l = document.querySelectorAll('video'), H = innerHeight;
    for (var i = 0; i < l.length; i++) for (var e = l[i], n = 0; e && e !== document.body && n < 8; e = e.parentElement, n++) {
      var r = e.getBoundingClientRect();
      if (r.height < H * 0.6 || r.width < innerWidth * 0.8) { if (r.bottom < 0 || r.top > H) break; continue; }
      if (Math.abs(r.top) < 3 && H - r.bottom >= 0 && H - r.bottom <= 170) return H - r.bottom;
      break;
    }
    return null;
    """#

    /// TikTok の「アプリで開いてください」の案内。×を押して閉じる（時計の下の切りかえに×がかくれて、指では押しにくい）。
    /// 閉じないときは、案内と暗い幕だけをかくして、止められたスクロールを戻す。文字を打つ欄のあるもの（ログインなど）には触らない
    static let stay = #"""
    (function () {
      var tried = new WeakMap(), ask = ['アプリで全機能', 'アプリでさらに多く', 'TikTokを開く', 'TikTok を開く', 'TikTokアプリを開く', 'アプリで開く', 'アプリを開く', 'Get the full app experience', 'Open TikTok', 'Get the app'],
        path = '//text()[' + ask.map(function (s) { return 'contains(., "' + s + '")'; }).join(' or ') + ']';
      function big(r) { return r.width > innerWidth * 0.55 && r.height > 120 && r.bottom > 0 && r.top < innerHeight; }
      // 文字から上へたどって、浮いている板のいちばん外がわ。映像が入っている入れものまでは広げない
      function card(n) {
        var hit = null;
        for (var e = n.parentElement; e && e !== document.body && e.id !== 'app'; e = e.parentElement) {
          if (/^(SCRIPT|STYLE|NOSCRIPT)$/.test(e.tagName) || e.querySelector('video')) break;
          var p = getComputedStyle(e).position, r = e.getBoundingClientRect();
          if ((p === 'fixed' || p === 'absolute' || e.getAttribute('role') === 'dialog') && big(r)) hit = e;
        }
        return hit;
      }
      function cross(c) {
        var b = c.querySelector('[data-e2e*="close" i], [aria-label*="close" i], [aria-label*="閉じる"], [class*="close" i]'); if (b) return b;
        var l = c.querySelectorAll('button, [role="button"], svg, img'), box = c.getBoundingClientRect();
        for (var i = 0; i < l.length; i++) { var r = l[i].getBoundingClientRect(); if (r.width > 6 && r.width < 64 && r.height < 64 && r.top < box.top + box.height * 0.5 && !(l[i].textContent || '').trim() && (r.left < innerWidth * 0.2 || r.right > innerWidth * 0.8)) return l[i]; }
        var s = document.evaluate('.//*[text()="今はしない" or text()="後で" or text()="Not now"]', c, null, 9, null).singleNodeValue; return s;
      }
      function push(b) { if (b.click) b.click(); else b.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window })); }
      function free() { // 幕と、スクロールの止め
        var l = document.querySelectorAll('body > div, body > div > div, [class*="mask" i], [class*="overlay" i]');
        for (var i = 0; i < l.length; i++) { var e = l[i], s = getComputedStyle(e), r = e.getBoundingClientRect(), a = s.backgroundColor.match(/^rgba\(0, 0, 0, (0?\.\d+)\)/);
          if (s.position === 'fixed' && a && r.width >= innerWidth * 0.95 && r.height >= innerHeight * 0.8 && !e.querySelector('video, input') && !(e.textContent || '').trim()) e.setAttribute('wa-off', ''); }
        [document.documentElement, document.body].forEach(function (e) { var s = getComputedStyle(e); if (s.overflowY === 'hidden') e.style.setProperty('overflow-y', 'auto', 'important'); if (s.position === 'fixed') e.style.setProperty('position', 'static', 'important'); });
        var v = document.querySelectorAll('video'); for (var j = 0; j < v.length; j++) { var q = v[j].getBoundingClientRect(), m = innerHeight / 2; if (v[j].paused && q.top < m && q.bottom > m) { var w = v[j].play(); if (w && w.catch) w.catch(function () {}); } }
      }
      function look() {
        if (!document.body || /^\/(login|signup)/.test(location.pathname)) return;
        var got = document.evaluate(path, document.body, null, 7, null), seen = [];
        for (var i = 0; i < got.snapshotLength; i++) {
          var c = card(got.snapshotItem(i)); if (!c || seen.indexOf(c) >= 0 || c.closest('[wa-off]') || c.querySelector('input, textarea')) continue; seen.push(c);
          var n = tried.get(c) || 0, b = n < 2 && cross(c); tried.set(c, n + 1);
          if (b) push(b); else { c.setAttribute('wa-off', ''); free(); }
        }
      }
      look(); setInterval(look, 500);
    })();
    """#

    static let tidy = #"""
    (function () {
      var s = document.createElement('style'); s.textContent = '[wa-off]{display:none!important}'; document.documentElement.appendChild(s);
      // サイトの下のバー：画面のいちばん下に貼りついた、横いっぱいの低い帯のうち、決まった行き先のボタンが入っているもの
      function look() {
        var l = document.querySelectorAll('[data-testid="BottomBar"], a[href="/explore/"], a[href="/reels/"], a[href="/search"], a[href="/activity"], a[href*="/foryou"], a[href*="/explore"], [class*="BottomNav"], [class*="BottomTab"], [class*="TabBar"]');
        for (var i = 0; i < l.length; i++) for (var e = l[i], n = 0; e && e !== document.body && n < 12; e = e.parentElement, n++) {
          if (e.hasAttribute('wa-off')) break;
          var r = e.getBoundingClientRect(), p = getComputedStyle(e).position;
          if ((p === 'fixed' || p === 'sticky') && r.height > 20 && r.height < 120 && r.width > innerWidth * 0.8 && r.bottom > innerHeight - 6) { e.setAttribute('wa-off', ''); break; }
        }
      }
      look(); setInterval(look, 700);
    })();
    """#
}

/// 画面のはしの余白（iPhone のバーのところ）を、サイトに伝えないページ。
/// 伝えると、サイトがそのぶん映像を小さくして、置き場所の高さを変えるたびに空きも変わってしまう
private final class WaFlatWeb: WKWebView {
    override var safeAreaInsets: UIEdgeInsets { .zero }
}

/// サイトの置き場所
struct WaSiteView: UIViewRepresentable {
    let site: WaSite
    /// 下のバーにかくれる分
    var foot: CGFloat
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.backgroundColor = .black; return v }
    func updateUIView(_ v: UIView, context: Context) {
        if site.web.superview !== v {
            v.subviews.forEach { $0.removeFromSuperview() }
            site.web.frame = v.bounds
            site.web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.addSubview(site.web)
        }
        if site.web.scrollView.contentInset.bottom != foot { site.web.scrollView.contentInset.bottom = foot }
    }
}
