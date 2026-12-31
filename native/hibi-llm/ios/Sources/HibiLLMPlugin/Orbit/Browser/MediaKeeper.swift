import AVFoundation
import UIKit
import WebKit

/// YouTube・YouTube Music を、画面を閉じても鳴らし続け、小窓（ピクチャ イン ピクチャ）で見られるようにする。
@MainActor
final class MediaKeeper: NSObject, WKScriptMessageHandler {
    /// 裏にいても、これだけ鳴っていなければ待つのをやめる（電池のため）
    private static let idleLimit: TimeInterval = 5 * 60

    private weak var playing: WKWebView?
    /// 鳴り始めた・止まった（ミニプレーヤー用）
    var onChange: ((WKWebView, Bool, String, String) -> Void)?
    private var stoppedAt: Date?
    private var silence: AVAudioPlayer?
    private var timer: Timer?

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(leaving), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(returned), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let info = message.body as? [String: Any], let on = info["on"] as? Bool, let webView = message.webView else { return }
        onChange?(webView, on, info["title"] as? String ?? "", info["by"] as? String ?? "")
        if on {
            playing = message.webView
            stoppedAt = nil
        } else if message.webView === playing {
            stoppedAt = Date()
        }
    }

    /// タブを閉じた
    func forget(_ webView: WKWebView) {
        guard playing === webView else { return }
        playing = nil
        stoppedAt = nil
        stopSilence()
    }

    /// 裏へ回ったとき：曲と曲の間の無音でアプリごと止められないように、聞こえない音を流しておく
    @objc private func leaving() {
        // 閉じた拍子に iPhone がいったん止めるので、直前まで鳴っていたものも数える
        guard !VoiceNotes.busy, playing != nil, stoppedAt.map({ Date().timeIntervalSince($0) < 5 }) ?? true else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: .mixWithOthers)
        try? session.setActive(true)
        silence = try? AVAudioPlayer(data: Self.silentWAV)
        silence?.numberOfLoops = -1
        silence?.play()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let at = self.stoppedAt, Date().timeIntervalSince(at) > Self.idleLimit else { return }
                self.stopSilence()
            }
        }
    }

    @objc private func returned() { stopSilence() }

    private func stopSilence() {
        timer?.invalidate()
        timer = nil
        silence?.stop()
        silence = nil
    }

    /// 1秒の無音（8kHz・16bit・モノラル）
    static let silentWAV: Data = {
        let size = 16_000
        var d = Data()
        func text(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func number(_ v: Int, bytes: Int) { for i in 0..<bytes { d.append(UInt8((v >> (8 * i)) & 0xff)) } }
        text("RIFF"); number(36 + size, bytes: 4); text("WAVEfmt "); number(16, bytes: 4)
        number(1, bytes: 2); number(1, bytes: 2); number(8_000, bytes: 4); number(16_000, bytes: 4); number(2, bytes: 2); number(16, bytes: 2)
        text("data"); number(size, bytes: 4); d.append(Data(count: size))
        return d
    }()

    // MARK: ページのスクリプト

    static func install(on controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        controller.addUserScript(WKUserScript(source: watchScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
    }

    /// YouTube のページの中で動く：画面を閉じたことを知らせず、閉じた拍子に止まったものを鳴らし直す
    static let pageScript = #"""
    (function () {
      if (!/(^|\.)(youtube|youtube-nocookie)\.com$/.test(location.hostname) || window.__orbitMedia) return;
      // 自分で止めたとき（ロック画面のボタン・ミュージックの一時停止）：鳴らし直さない
      var stoppedAt = 0, alive = false, aliveSmall = false, haltedAt = 0, byPage = false;
      function stop() { stoppedAt = Date.now(); alive = aliveSmall = false; }
      Object.defineProperty(window, '__orbitMedia', { value: { stop: stop } });
      try { var MS = MediaSession.prototype, act = MS.setActionHandler; MS.setActionHandler = function (n, f) { return act.call(this, n, f && (n === 'pause' || n === 'stop') ? function () { stop(); return f.apply(this, arguments); } : f); }; } catch (e) {}
      var D = Document.prototype, get = Object.getOwnPropertyDescriptor(D, 'visibilityState').get;
      function away() { return get.call(document) === 'hidden'; }
      function fake(name, value) { try { Object.defineProperty(D, name, { configurable: true, enumerable: true, get: function () { return value; } }); } catch (e) {} }
      fake('hidden', false); fake('visibilityState', 'visible'); fake('webkitHidden', false); fake('webkitVisibilityState', 'visible');

      var leftAt = 0, last = null, pausedByPage = 0;
      var M = HTMLMediaElement.prototype, pause = M.pause, play = M.play, smallAt = 0;
      var H = HTMLVideoElement.prototype, mode = Object.getOwnPropertyDescriptor(H, 'webkitPresentationMode'), setMode = H.webkitSetPresentationMode;
      function small(v) { try { return !!mode && v instanceof HTMLVideoElement && mode.get.call(v) === 'picture-in-picture'; } catch (e) { return false; } }
      function again(v) { if (aliveSmall && small(v) && v.paused && !v.ended && Date.now() - smallAt < 3000 && pausedByPage < smallAt) { var p = play.call(v); if (p && p.catch) p.catch(function () {}); } }
      M.pause = function () {
        // 小窓にした・画面を閉じた直後にページが止めにきたものは、聞かない（あとで自分で止めたものは、そのまま止める）
        if (this === last && !this.ended && Date.now() - stoppedAt > 500 && Date.now() - Math.max(smallAt, leftAt) < 3000 && (small(this) || away())) return;
        pausedByPage = Date.now(); return pause.apply(this, arguments);
      };
      function revive() {
        // 閉じた拍子に iPhone が止めたものだけ。ロック画面などで自分で止めたものは、そのままにする
        if (!alive || !last || !away() || !last.paused || last.ended || pausedByPage > leftAt || Date.now() - leftAt > 4000) return;
        var p = play.call(last); if (p && p.catch) p.catch(function () {});
      }
      window.addEventListener('play', function (e) { if (e.target instanceof HTMLMediaElement) last = e.target; }, true);
      window.addEventListener('pause', function (e) { if (e.target === last) { haltedAt = Date.now(); byPage = haltedAt - pausedByPage < 400; revive(); setTimeout(revive, 150); } }, true);
      ['visibilitychange', 'webkitvisibilitychange'].forEach(function (name) {
        window.addEventListener(name, function (e) {
          e.stopImmediatePropagation();
          // 閉じたときに鳴っていたもの（閉じる直前に iPhone が止めたものも）だけを、鳴らし直す。前から止めてあったものは、そのまま
          if (away()) { leftAt = Date.now(); alive = !!last && !last.ended && Date.now() - stoppedAt > 1000 && (!last.paused || (leftAt - haltedAt < 1000 && !byPage)); [0, 200, 600, 1500, 3000].forEach(function (t) { setTimeout(revive, t); }); }
        }, true);
      });
      // YouTube は、小窓になったのを見つけると止める。小窓にしたことが、ページからは分からないようにする
      // （小窓にする・戻すのは、ページからは見えない別の世界で動くので、ここの影響を受けない）
      ['webkitpresentationmodechanged', 'enterpictureinpicture', 'leavepictureinpicture'].forEach(function (name) {
        window.addEventListener(name, function (e) {
          e.stopImmediatePropagation();
          if (small(e.target)) { smallAt = Date.now(); aliveSmall = smallAt - stoppedAt > 1000 && (!e.target.paused || smallAt - haltedAt < 1000); [150, 500, 1200].forEach(function (t) { setTimeout(function () { again(e.target); }, t); }); }
        }, true);
      });
      window.addEventListener('resize', function (e) { if (small(e.target)) e.stopImmediatePropagation(); }, true);
      if (mode) Object.defineProperty(H, 'webkitPresentationMode', { configurable: true, enumerable: true, get: function () { var m = mode.get.call(this); return m === 'picture-in-picture' ? 'inline' : m; } });
      if (setMode) H.webkitSetPresentationMode = function (to) { if (small(this) && to === 'inline') return; return setMode.apply(this, arguments); };
      try { Object.defineProperty(D, 'pictureInPictureElement', { configurable: true, enumerable: true, get: function () { return null; } }); } catch (e) {}
      if (D.exitPictureInPicture) D.exitPictureInPicture = function () { return Promise.resolve(); };
      try { Object.defineProperty(H, 'disablePictureInPicture', { configurable: true, enumerable: true, get: function () { return false; }, set: function () {} }); } catch (e) {}
      H.setAttribute = function (n) { if (String(n).toLowerCase() === 'disablepictureinpicture') return; return Element.prototype.setAttribute.apply(this, arguments); };
      // ページの設定のうち、小窓を止めるものを切る
      function calm(o, depth) {
        if (!o || typeof o !== 'object' || depth > 4) return;
        for (var k in o) { if (k === 'serializedExperimentFlags' && typeof o[k] === 'string') o[k] = o[k].replace(/\b(uniplayer_block_pip|html5_block_pip\w*|html5_picture_in_picture_blocking\w*|html5_prevent_mobile_background_play\w*)=true/g, '$1=false'); else calm(o[k], depth + 1); }
      }
      try {
        var cfg = window.ytcfg;
        var hook = function (c) { if (!c || typeof c.set !== 'function' || c.__calm) return c; var set = c.set; c.__calm = true; c.set = function () { try { for (var i = 0; i < arguments.length; i++) calm(arguments[i], 0); } catch (e) {} return set.apply(this, arguments); }; return c; };
        hook(cfg);
        Object.defineProperty(window, 'ytcfg', { configurable: true, enumerable: true, get: function () { return hook(cfg); }, set: function (v) { cfg = hook(v); } });
      } catch (e) {}

      // 「まだ見ていますか？」で止まらないように
      setInterval(function () {
        window._lact = Date.now();
        if (!last || !last.paused) return;
        var b = document.querySelector('ytmusic-you-there-renderer button, ytmusic-you-there-renderer yt-button-renderer, ytmusic-you-there-renderer tp-yt-paper-button');
        if (b) b.click();
      }, 5000);
    })();
    """#

    /// 鳴っているかどうかを Orbit に知らせる（ページからは見えない別の世界で動く）
    static let watchScript = #"""
    (function () {
      function tell(on) {
        var m = null; try { m = navigator.mediaSession && navigator.mediaSession.metadata; } catch (e) {}
        try { window.webkit.messageHandlers.orbitMedia.postMessage({ on: on, title: (m && m.title) || document.title || '', by: (m && m.artist) || location.hostname.replace(/^(www|m)\./, '') }); } catch (e) {}
      }
      // 音の出ないもの・数秒の効果音は数えない
      function heard(e) { var v = e.target; return v instanceof HTMLMediaElement && !v.muted && v.volume > 0 && !(v.duration < 8); }
      window.addEventListener('loadedmetadata', function (e) { if (heard(e) && !e.target.paused) setTimeout(function () { tell(!e.target.paused); }, 1500); }, true);
      window.addEventListener('playing', function (e) { if (heard(e)) tell(true); }, true);
      window.addEventListener('volumechange', function (e) { if (heard(e) && !e.target.paused) tell(true); }, true);
      ['pause', 'ended'].forEach(function (n) { window.addEventListener(n, function (e) { if (heard(e)) tell(false); }, true); });
    })();
    """#

    /// 止める・続ける。結果は on / off / none
    static let toggle = #"""
    var list = Array.from(document.querySelectorAll('video, audio')).filter(function (v) { return v.readyState > 0; });
    var v = list.find(function (x) { return !x.paused; }) || list.sort(function (a, b) { return b.currentTime - a.currentTime; })[0];
    if (!v) return 'none';
    if (v.paused) { try { await v.play(); } catch (e) {} return v.paused ? 'off' : 'on'; }
    v.pause(); return 'off';
    """#

    /// いちばん大きく映っている動画を小窓にする／戻す。結果は on / off / none / unsupported
    static let pictureInPicture = #"""
    var list = Array.from(document.querySelectorAll('video')).filter(function (v) { return v.readyState > 0; });
    list.sort(function (a, b) { return b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight; });
    var v = list[0];
    if (!v) return 'none';
    v.disablePictureInPicture = false; v.removeAttribute('disablepictureinpicture');
    if (!v.webkitSupportsPresentationMode || !v.webkitSupportsPresentationMode('picture-in-picture')) return 'unsupported';
    if (v.webkitPresentationMode === 'picture-in-picture') { v.webkitSetPresentationMode('inline'); return 'off'; }
    v.webkitSetPresentationMode('picture-in-picture');
    return 'on';
    """#
}
