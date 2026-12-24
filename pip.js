    (function () {
      if (!/(^|\.)(youtube|youtube-nocookie)\.com$/.test(location.hostname) || window.__orbitMedia) return;
      Object.defineProperty(window, '__orbitMedia', { value: true });
      var D = Document.prototype, get = Object.getOwnPropertyDescriptor(D, 'visibilityState').get;
      function away() { return get.call(document) === 'hidden'; }
      function fake(name, value) { try { Object.defineProperty(D, name, { configurable: true, enumerable: true, get: function () { return value; } }); } catch (e) {} }
      fake('hidden', false); fake('visibilityState', 'visible'); fake('webkitHidden', false); fake('webkitVisibilityState', 'visible');

      var leftAt = 0, last = null, pausedByPage = 0;
      var M = HTMLMediaElement.prototype, pause = M.pause, play = M.play, smallAt = 0;
      var H = HTMLVideoElement.prototype, mode = Object.getOwnPropertyDescriptor(H, 'webkitPresentationMode'), setMode = H.webkitSetPresentationMode;
      function small(v) { try { return !!mode && v instanceof HTMLVideoElement && mode.get.call(v) === 'picture-in-picture'; } catch (e) { return false; } }
      function again(v) { if (small(v) && v.paused && !v.ended && Date.now() - smallAt < 3000 && pausedByPage < smallAt) { var p = play.call(v); if (p && p.catch) p.catch(function () {}); } }
      M.pause = function () {
        // 小窓にした・画面を閉じた直後にページが止めにきたものは、聞かない（あとで自分で止めたものは、そのまま止める）
        if (this === last && !this.ended && Date.now() - Math.max(smallAt, leftAt) < 3000 && (small(this) || away())) return;
        pausedByPage = Date.now(); return pause.apply(this, arguments);
      };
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
      // YouTube は、小窓になったのを見つけると止める。小窓にしたことが、ページからは分からないようにする
      // （小窓にする・戻すのは、ページからは見えない別の世界で動くので、ここの影響を受けない）
      ['webkitpresentationmodechanged', 'enterpictureinpicture', 'leavepictureinpicture'].forEach(function (name) {
        window.addEventListener(name, function (e) {
          e.stopImmediatePropagation();
          if (small(e.target)) { smallAt = Date.now(); [150, 500, 1200].forEach(function (t) { setTimeout(function () { again(e.target); }, t); }); }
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