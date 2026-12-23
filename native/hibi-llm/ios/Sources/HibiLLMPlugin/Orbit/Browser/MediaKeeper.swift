import AVFoundation
import UIKit
import WebKit

/// YouTube・YouTube Music を、画面を閉じても鳴らし続け、小窓（ピクチャ イン ピクチャ）で見られるようにする。
@MainActor
final class MediaKeeper: NSObject, WKScriptMessageHandler {
    /// 裏にいても、これだけ鳴っていなければ待つのをやめる（電池のため）
    private static let idleLimit: TimeInterval = 5 * 60

    private weak var playing: WKWebView?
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
        guard let on = message.body as? Bool else { return }
        if on {
            playing = message.webView
            stoppedAt = nil
        } else if message.webView === playing {
            stoppedAt = Date()
        }
    }

    /// 裏へ回ったとき：曲と曲の間の無音でアプリごと止められないように、聞こえない音を流しておく
    @objc private func leaving() {
        // 閉じた拍子に iPhone がいったん止めるので、直前まで鳴っていたものも数える
        guard playing != nil, stoppedAt.map({ Date().timeIntervalSince($0) < 5 }) ?? true else { return }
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
      Object.defineProperty(window, '__orbitMedia', { value: true });
      var D = Document.prototype, get = Object.getOwnPropertyDescriptor(D, 'visibilityState').get;
      function away() { return get.call(document) === 'hidden'; }
      function fake(name, value) { try { Object.defineProperty(D, name, { configurable: true, enumerable: true, get: function () { return value; } }); } catch (e) {} }
      fake('hidden', false); fake('visibilityState', 'visible'); fake('webkitHidden', false); fake('webkitVisibilityState', 'visible');

      var leftAt = 0, last = null, pausedByPage = 0;
      var M = HTMLMediaElement.prototype, pause = M.pause, play = M.play;
      M.pause = function () { pausedByPage = Date.now(); return pause.apply(this, arguments); };
      function revive() {
        // 閉じた拍子に iPhone が止めたものだけ。ロック画面などで自分で止めたものは、そのままにする
        if (!last || !away() || !last.paused || last.ended || pausedByPage > leftAt || Date.now() - leftAt > 4000) return;
        var p = play.call(last); if (p && p.catch) p.catch(function () {});
      }
      window.addEventListener('play', function (e) { if (e.target instanceof HTMLMediaElement) last = e.target; }, true);
      window.addEventListener('pause', function (e) { if (e.target === last) { revive(); setTimeout(revive, 150); } }, true);
      ['visibilitychange', 'webkitvisibilitychange'].forEach(function (name) {
        window.addEventListener(name, function (e) {
          e.stopImmediatePropagation();
          if (away()) { leftAt = Date.now(); [0, 200, 600, 1500, 3000].forEach(function (t) { setTimeout(revive, t); }); }
        }, true);
      });
      // 小窓にしたのを YouTube が見つけて戻さないように
      window.addEventListener('webkitpresentationmodechanged', function (e) { e.stopImmediatePropagation(); }, true);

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
      if (!/(^|\.)(youtube|youtube-nocookie)\.com$/.test(location.hostname)) return;
      function tell(on) { try { window.webkit.messageHandlers.orbitMedia.postMessage(on); } catch (e) {} }
      function heard(e) { var v = e.target; return v instanceof HTMLMediaElement && !v.muted; }
      window.addEventListener('playing', function (e) { if (heard(e)) tell(true); }, true);
      window.addEventListener('volumechange', function (e) { if (heard(e) && !e.target.paused) tell(true); }, true);
      ['pause', 'ended'].forEach(function (n) { window.addEventListener(n, function (e) { if (heard(e)) tell(false); }, true); });
    })();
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
