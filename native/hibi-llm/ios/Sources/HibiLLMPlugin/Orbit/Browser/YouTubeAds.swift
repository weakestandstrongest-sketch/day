import WebKit

/// YouTube・YouTube Music の広告を消す（Brave と同じ考え方で、拡張機能にたよらず、アプリがページに直接スクリプトを入れる）。
/// 動画の広告は本編と同じサーバーから届くので、通信を止めるだけでは消えない。
/// ページが受け取る動画の情報から「広告の予定」を取りのぞき、それでも始まった広告は最後まで飛ばす。
enum YouTubeAds {
    static func install(on controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
    }

    static let source = #"""
    (function () {
      if (!/(^|\.)(youtube|youtube-nocookie)\.com$/.test(location.hostname)) return;
      var KEYS = ['adPlacements', 'playerAds', 'adSlots', 'adBreakHeartbeatParams'];
      function clean(o) {
        try {
          if (!o || typeof o !== 'object') return o;
          if (Array.isArray(o)) { if (o.length < 20) for (var i = 0; i < o.length; i++) if (o[i] && (o[i].playerResponse || o[i].playabilityStatus)) clean(o[i]); return o; }
          if (o.playabilityStatus || o.videoDetails || o.streamingData) for (var k = 0; k < KEYS.length; k++) if (KEYS[k] in o) delete o[KEYS[k]];
          if (o.playerResponse) clean(o.playerResponse);
        } catch (e) {}
        return o;
      }
      // ページに最初から書いてある動画の情報
      var first;
      try {
        Object.defineProperty(window, 'ytInitialPlayerResponse', { configurable: true, enumerable: true, get: function () { return first; }, set: function (v) { first = clean(v); } });
      } catch (e) {}
      // あとから届く動画の情報（次の動画へ進んだとき、YouTube Music の次の曲など）
      function wrap(owner, name, after) {
        var old = owner && owner[name]; if (typeof old !== 'function') return;
        owner[name] = new Proxy(old, { apply: function (f, self, args) { return after(Reflect.apply(f, self, args)); } });
      }
      wrap(JSON, 'parse', clean);
      wrap(window.Response && Response.prototype, 'json', function (p) { return p.then(clean); });
      try {
        var d = Object.getOwnPropertyDescriptor(XMLHttpRequest.prototype, 'response');
        Object.defineProperty(XMLHttpRequest.prototype, 'response', { configurable: true, enumerable: d.enumerable, get: function () { var r = d.get.call(this); return this.responseType === 'json' ? clean(r) : r; } });
      } catch (e) {}
      // 一覧や動画の下に出る広告の枠
      function style() {
        if (document.getElementById('yoi-yt')) return;
        var root = document.head || document.documentElement; if (!root) return;
        var s = document.createElement('style'); s.id = 'yoi-yt';
        s.textContent = 'ad-slot-renderer,ytm-promoted-sparkles-web-renderer,ytm-promoted-video-renderer,ytm-companion-slot,ytm-paid-content-overlay-renderer,ytd-ad-slot-renderer,ytd-promoted-sparkles-web-renderer,ytd-display-ad-renderer,ytd-companion-slot-renderer,ytd-in-feed-ad-layout-renderer,ytd-banner-promo-renderer,ytmusic-mealbar-promo-renderer,#masthead-ad,#player-ads,.ytp-ad-overlay-container{display:none!important}';
        root.appendChild(s);
      }
      // 取りのぞけずに始まってしまった広告：音を消して最後まで飛ばす
      var hushed = null;
      function skip() {
        style();
        var p = document.querySelector('.html5-video-player.ad-showing, .html5-video-player.ad-interrupting');
        var v = p && p.querySelector('video');
        if (v) {
          if (!hushed) { hushed = { v: v, muted: v.muted }; v.muted = true; }
          if (isFinite(v.duration) && v.duration > 0 && v.currentTime < v.duration - 0.2) v.currentTime = v.duration - 0.1;
          var b = p.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button'); if (b) b.click();
        } else if (hushed) { hushed.v.muted = hushed.muted; hushed = null; }
      }
      style(); setInterval(skip, 400);
    })();
    """#
}
