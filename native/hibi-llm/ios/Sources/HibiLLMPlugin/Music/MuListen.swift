/// 曲の強弱を読む：プレーヤーに届いた音のデータの写しを取っておき、レコードの画面を出しているあいだだけ、いま鳴っているあたりをほどいて、
/// 0.02秒ごとの低い音（lo）と細かい音（hi）の大きさにして、アプリへ知らせる（name: sound）。
/// 鳴らす仕組みには触らない。写しは曲が替わると捨て、保存も送信もしない。読めない形なら何も知らせず、波はいつものリズムに戻る。
/// MuScript のあとに入れる（`__mu.now` を使う）
enum MuListen {
    static let source = #"""
(function () {
  if (!window.__mu || __mu.listen) return;
  var on = false, keep = true, busy = false, all = [], urls = new Map(), ctx = null, bad = 0, MAX = 14e6;
  function cat(a, b) { var r = new Uint8Array(a.length + b.length); r.set(a); r.set(b, a.length); return r; }
  function num(b, at, n) { var v = 0; for (var i = 0; i < n; i++) v = v * 256 + b[at + i]; return v; }
  function vint(b, p, raw) {
    var f = b[p], l = 1; while (l <= 8 && !(f & (0x100 >> l))) l++; if (l > 8 || p + l > b.length) return null;
    var v = raw ? f : f & ((0x100 >> l) - 1), open = v === ((0x100 >> l) - 1); for (var i = 1; i < l; i++) { v = v * 256 + b[p + i]; if (b[p + i] !== 255) open = false; }
    return { v: v, l: l, open: open };
  }
  function tag(b, i, s) { return b[i] === s.charCodeAt(0) && b[i + 1] === s.charCodeAt(1) && b[i + 2] === s.charCodeAt(2) && b[i + 3] === s.charCodeAt(3); }
  function put(s, bytes, t) {
    t += s.shift; s.segs = s.segs.filter(function (g) { var same = Math.abs(g.t - t) <= 0.05; if (same && g.bytes) s.size -= g.bytes.length; return !same; }); s.segs.push({ t: t, init: s.init, bytes: bytes }); s.segs.sort(function (a, b) { return a.t - b.t; });
    s.size += bytes.length; while (s.size > MAX && s.segs.length > 2) { var old = s.segs.shift(); if (old.bytes) s.size -= old.bytes.length; }
  }
  function mp4(s) {
    for (;;) {
      var b = s.rest; if (b.length < 8) return; var n = num(b, 0, 4); if (n === 1) { if (b.length < 16) return; n = num(b, 8, 8); } if (n < 8) { s.rest = new Uint8Array(0); return; } if (b.length < n) return;
      var x = b.slice(0, n), i; s.rest = b.slice(n);
      if (tag(x, 4, 'ftyp')) s.init = x;
      else if (tag(x, 4, 'moov')) { s.init = cat(s.init || new Uint8Array(0), x); for (i = 0; i < x.length - 28; i++) if (tag(x, i, 'mdhd')) { s.scale = x[i + 4] ? num(x, i + 24, 4) : num(x, i + 16, 4); break; } }
      else if (tag(x, 4, 'moof')) { s.moof = x; s.t = 0; for (i = 0; i < x.length - 16; i++) if (tag(x, i, 'tfdt')) { s.t = (x[i + 4] ? num(x, i + 8, 8) : num(x, i + 8, 4)) / (s.scale || 48000); break; } }
      else if (tag(x, 4, 'mdat') && s.moof && s.init) { put(s, cat(s.moof, x), s.t); s.moof = null; }
    }
  }
  function webm(s) {
    for (;;) {
      var b = s.rest, id = b.length > 4 && vint(b, 0, true), z = id && vint(b, id.l, false); if (!z) return; var h = id.l + z.l;
      if (id.v === 0x18538067) { var u = b.slice(0, id.l + 1); u[id.l] = 0xff; s.init = cat(s.init || new Uint8Array(0), u); s.rest = b.slice(h); continue; }
      if (z.open || b.length < h + z.v) return; var x = b.slice(0, h + z.v); s.rest = b.slice(h + z.v);
      if (id.v === 0x1F43B675) { var a = vint(x, h, true), c = vint(x, h + a.l, false); if (s.init && a.v === 0xE7) put(s, x, num(x, h + a.l + c.l, c.v) / 1000); }
      else if (id.v === 0x1A45DFA3) s.init = x; else if (s.init && (id.v === 0x1549A966 || id.v === 0x1654AE6B)) s.init = cat(s.init, x);
    }
  }
  // 低い音は 150Hz くらいまで、細かい音はそこから上。8つずつまとめて軽くする
  function measure(a) {
    var d = a.getChannelData(0), sr = a.sampleRate / 8, k = 1 - Math.exp(-2 * Math.PI * 150 / sr), n = Math.floor(a.duration * 50), lo = [], hi = [], p = 0, q = 0, j = 0;
    for (var i = 0; i < n; i++) {
      var end = Math.floor((i + 1) * sr / 50), L = 0, H = 0, c = 0;
      for (; j < end; j++) { var m = 0, e = 0; for (var o = j * 8, r = o + 8; o < r; o++) { m += d[o]; e += d[o] * d[o]; } m /= 8; p += k * (m - p); q += k * (p - q); L += q * q; H += Math.max(0, e / 8 - q * q); c++; }
      lo.push(Math.min(255, Math.round(Math.sqrt(L / c) * 510))); hi.push(Math.min(255, Math.round(Math.sqrt(H / c) * 510)));
    }
    return { lo: lo, hi: hi };
  }
  function source(v) { // いま鳴っているプレーヤーの分
    var m = v.srcObject || urls.get(v.currentSrc || v.src), l = all.filter(function (s) { return s.ms === m || s.ms && s.ms.handle && s.ms.handle === m; }); return l[l.length - 1] || (m ? null : all[all.length - 1]);
  }
  function tick() {
    if (!on || !keep || bad > 5 || busy) return; var w = __mu.now(), v = w.v; if (!v || !w.id || w.ad || w.since < 700 || v.readyState < 3) return;
    var s = source(v); if (!s) return; if (!s.id) { if (v.paused) return; s.id = w.id; } if (s.id !== w.id) return;
    var t = v.currentTime, g = null;
    for (var i = 0; i < s.segs.length; i++) { var x = s.segs[i], to = i + 1 < s.segs.length ? s.segs[i + 1].t : x.t + 12; if (to < t - 0.5 || x.t > t + 12) continue; if (x.env && !x.sent) { send(s, x); } else if (!x.env && !x.bad && !g) g = x; }
    if (!g) return; busy = true;
    try {
      ctx = ctx || new (window.OfflineAudioContext || window.webkitOfflineAudioContext)(1, 48000, 48000);
      ctx.decodeAudioData(cat(g.init, g.bytes).buffer).then(function (a) { busy = false; bad = 0; g.env = measure(a); if (g.bytes) s.size -= g.bytes.length; g.bytes = null; if (on) send(s, g); setTimeout(tick, 60); }, function () { busy = false; g.bad = true; bad++; });
    } catch (e) { busy = false; g.bad = true; bad++; }
  }
  function send(s, g) { g.sent = true; try { window.webkit.messageHandlers.muEvent.postMessage({ name: 'sound', id: s.id, from: Math.round(g.t * 50), lo: g.env.lo, hi: g.env.hi }); } catch (e) {} }
  setInterval(tick, 400);
  // 画面を出した・閉じた。keeping が false なら写しも取らない
  __mu.listen = function (want, keeping) { on = !!want; keep = !!keeping; if (!keep) all.forEach(function (s) { s.segs = []; s.size = 0; s.rest = new Uint8Array(0); }); all.forEach(function (s) { s.segs.forEach(function (g) { g.sent = false; }); }); if (on) tick(); };
  __mu.heard = function () { return JSON.stringify({ on: on, keep: keep, bad: bad, all: all.map(function (s) { return { id: s.id, mime: s.mime, segs: s.segs.length, done: s.segs.filter(function (g) { return g.env; }).length, size: s.size }; }) }); };

  function copy(s, d, b) {
    if (!keep) return; var u = d instanceof ArrayBuffer ? new Uint8Array(d) : new Uint8Array(d.buffer, d.byteOffset, d.byteLength);
    if (u.length > 8 && (num(u, 0, 4) === 0x1A45DFA3 || tag(u, 4, 'ftyp'))) s.rest = new Uint8Array(0);
    s.shift = b.timestampOffset || 0; s.rest = cat(s.rest, u); s.read(s); if (s.rest.length > 6e6) s.rest = new Uint8Array(0);
  }
  function hook(b) {
    var P = Object.getPrototypeOf(b); while (P && !Object.prototype.hasOwnProperty.call(P, 'appendBuffer')) P = Object.getPrototypeOf(P); if (!P || P.__mu) return; Object.defineProperty(P, '__mu', { value: 1 });
    var add = P.appendBuffer, stop = P.abort;
    P.appendBuffer = function (d) { try { if (this.__muS) copy(this.__muS, d, this); } catch (e) {} return add.apply(this, arguments); };
    if (stop) P.abort = function () { if (this.__muS) { this.__muS.rest = new Uint8Array(0); this.__muS.moof = null; } return stop.apply(this, arguments); };
  }
  [window.MediaSource, window.ManagedMediaSource].forEach(function (C) {
    if (!C) return; var P = C.prototype, add = P.addSourceBuffer; if (add.__mu) return;
    P.addSourceBuffer = function (m) {
      var b = add.apply(this, arguments);
      try { hook(b); if (/^audio/.test(m)) { var s = { ms: this, mime: m, read: /webm/.test(m) ? webm : mp4, rest: new Uint8Array(0), segs: [], size: 0, shift: 0 }; Object.defineProperty(b, '__muS', { value: s }); all.push(s); all = all.slice(-3); } } catch (e) {}
      return b;
    };
    P.addSourceBuffer.__mu = 1;
  });
  var make = URL.createObjectURL; URL.createObjectURL = function (o) { var u = make.apply(URL, arguments); try { if ([window.MediaSource, window.ManagedMediaSource].some(function (C) { return C && o instanceof C; })) { urls.set(u, o); if (urls.size > 4) urls.delete(urls.keys().next().value); } } catch (e) {} return u; };
})();
"""#
}
