import SwiftUI
import WebKit

/// Bing のトップページの絵。設定か、そのページの人のマークのメニューで選ぶ
enum BingPicture: String, CaseIterable, Identifiable {
    case silk, water, dial, flutes, line
    var id: String { rawValue }
    var label: String {
        switch self {
        case .silk: return "黒い絹"
        case .water: return "水面"
        case .dial: return "文字盤"
        case .flutes: return "縦溝のガラス"
        case .line: return "ひとすじの光"
        }
    }
}

/// Bing のトップページに、選んだ絵と、下に並べる4つのサイトを渡す。ページのスクリプトからは見えない世界（defaultClient）だけで動く
@MainActor
final class BingBridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var app: AppModel?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        let host = message.frameInfo.securityOrigin.host
        guard let app, message.frameInfo.isMainFrame, host == "bing.com" || host.hasSuffix(".bing.com") else { return replyHandler(nil, "no") }
        let ask = message.body as? [String: Any] ?? [:]
        if let look = (ask["look"] as? String).flatMap(BingPicture.init(rawValue:)) { app.settings.bingPicture = look }
        if ask["edit"] != nil { app.showFavorites = true }
        let off = app.tabs.isPrivate
        // ブックマークの上から4つ。足りない分は、よく見るサイト（プライベートでは出さない）
        var spots = app.history.speedDial.prefix(4).map { ($0.title, $0.url) }
        if spots.count < 4, !off { spots += app.history.topSites(4 - spots.count).map { ($0.title.isEmpty ? $0.host : $0.title, $0.url) } }
        let favs: [[String: Any]] = spots.compactMap { title, link in
            guard let url = URL(string: link), url.scheme?.hasPrefix("http") == true else { return nil }
            return ["n": title, "u": link, "i": SiteIcons.candidates(for: url).map(\.absoluteString)]
        }
        let reply: [String: Any] = ["look": app.settings.bingPicture.rawValue, "favs": favs, "off": off]
        guard let data = try? JSONSerialization.data(withJSONObject: reply, options: .sortedKeys) else { return replyHandler(nil, "json") }
        replyHandler(String(decoding: data, as: UTF8.self), nil)
    }
}

/// トップページを描くスクリプト（BingLook のスクリプトの中に入る）
enum BingHome {
    static let script = #"""
      // ---- トップページ：絵（5つから選ぶ）・よく使うサイト4つ・検索らん ----
      // 選んだ絵とサイトは yoi が持っている（BingHome.swift）。聞けないときは、このページに残したものを使う
      var LOOKS = [['silk', '黒い絹'], ['water', '水面'], ['dial', '文字盤'], ['flutes', '縦溝のガラス'], ['line', 'ひとすじの光']], HK = 'yoiHome', now = {};
      try { now = JSON.parse(localStorage.getItem(HK) || '{}') || {}; } catch (e) {}
      function yoi(m) { try { return webkit.messageHandlers.yoiHome.postMessage(m || {}).then(JSON.parse); } catch (e) { return Promise.reject(e); } }
      function kind(l) { for (var i = 0; i < LOOKS.length; i++) if (LOOKS[i][0] === l) return i; return 0; }
      var dark = matchMedia('(prefers-color-scheme:dark)'), calm = matchMedia('(prefers-reduced-motion:reduce)');
      var GLSL = `
      #define WARM vec3(1., .87, .66)
      float rnd(vec2 p) { vec3 q = fract(vec3(p.x, p.y, p.x) * .1031); q += dot(q, vec3(q.y, q.z, q.x) + 33.33); return fract((q.x + q.y) * q.z); }
      float noise(vec2 p) {
        vec2 i = floor(p), f = p - floor(p); f = f * f * f * (f * (f * 6. - 15.) + 10.);
        return mix(mix(rnd(i), rnd(i + vec2(1., 0.)), f.x), mix(rnd(i + vec2(0., 1.)), rnd(i + vec2(1., 1.)), f.x), f.y);
      }
      float sq(float x) { return x * x; }
      vec3 silk(vec2 u, float t) {
        vec3 o = vec3(.010, .010, .011);
        for (int i = 0; i < 5; i++) {
    float k = float(i), x = u.x, s = .018 * sin(t * 1.1 + k * 2.3);
    float y = .30 + k * .105 + (.34 - k * .035) * smoothstep(-.15, 1.1, x + s * 2.) + (.085 - .012 * k) * sin(x * (3.1 - k * .18) + k * .52 + t * .6) + s;
    float g = 1. + sq(.55 * (3.1 - k * .18) * cos(x * 3. + k * .52)) * .25;
    float d = (u.y - y) / sqrt(g);
    float a = exp(-sq((x - (.80 - k * .10 + .10 * sin(t * .9 + k))) / (.30 - .02 * k))) * (1. - k * .13);
    float w = mix(.0016, .010, smoothstep(.25, 1.05, x));
    float cr = exp(-d * d / (w * w)), so = exp(-abs(d) / mix(.075, .006, smoothstep(-.004, .004, d))), sh = smoothstep(-.012, .012, d) * exp(-max(d, 0.) / .045);
    o *= 1. - .75 * sh * smoothstep(0., .5, x);
    o += vec3(.150, .138, .122) * so * a + WARM * cr * a * .64 + vec3(.42, .33, .22) * exp(-abs(d) / .018) * a * .30;
        }
        return o * smoothstep(.20, .42, u.y);
      }
      vec3 rings(vec2 v, float r, float ph, float am) {
        vec2 e = v / max(r, .001);
        float li = .5 + .5 * dot(e, vec2(.543, .840)), s = cos(ph) * am;
        vec3 o = WARM * pow(max(s, 0.), 5.) * pow(li, 2.2) * 2.3;
        o += vec3(.4, .45, .5) * pow(max(-s, 0.), 7.) * sq(1. - li) * .35;
        return o + vec3(.05, .047, .043) * am * (.5 + .5 * sin(ph)) * li;
      }
      vec3 water(vec2 p, float t, vec2 tap, float age) {
        vec2 q = p * vec2(1., 2.5); float r = length(q);
        vec3 o = vec3(.008, .009, .010) + rings(q, r, r * (34. - r * 5.) - t * 4.5, exp(-r * .8) * smoothstep(0., .12, r));
        o += WARM * exp(-r * r / .0016) * .5;
        o *= smoothstep(-1.29, -.44, p.y);
        if (age >= 0.) {
    vec2 z = (p - tap) * vec2(1., 2.5); float l = length(z), f = age * .62;
    o += rings(z, l, (l - f) * 42., exp(-sq((l - f) / .16)) * exp(-age * 1.1) * smoothstep(0., .05, l)) * 2.2;
        }
        return o;
      }
      vec3 dial(vec2 q, float t, float R) {
        float l = length(q), a = atan(q.y, q.x) + .10 * sin(t * .5);
        float an = pow(abs(cos(a - .95)), 26.) * .30 + pow(abs(cos(a + .35)), 60.) * .12 + pow(abs(cos(a - 2.25)), 40.) * .07;
        float gr = .78 + .44 * noise(vec2(l * 420., 1.));
        vec3 o = vec3(.006) + (1. - smoothstep(R - .002, R, l)) * (vec3(.030, .029, .028) + vec3(1., .93, .82) * an * gr * smoothstep(0., .10, l));
        float rg = smoothstep(R + .004, R + .006, l) * (1. - smoothstep(R + .026, R + .028, l));
        o += rg * (vec3(.02) + WARM * (pow(abs(cos(a - 1.2)), 10.) * .62 + .05));
        return o * (1. - .8 * exp(-sq((l - R - .002) / .003)));
      }
      vec3 flutes(vec2 p, float t) {
        float c = 11., k = p.x * c, f = k - floor(k) - .5, x = (floor(k) + .5 - f * 2.6) / c;
        vec2 e = vec2(x, p.y) - vec2(.20 + .16 * sin(t * .55), .08 * cos(t * .4));
        float L = exp(-(e.x * e.x * 7. + e.y * e.y * 2.6) / .30);
        e = vec2(x + .35, p.y + .35);
        float M = exp(-(e.x * e.x * 9. + e.y * e.y * 3.) / .18) * .22;
        float ed = 1. - .80 * pow(abs(f) * 2., 5.), li = exp(-sq((f + .36) / .045)) * .30;
        return vec3(.007) + (WARM * pow(L, 2.6) * .62 + vec3(.42, .36, .30) * M + WARM * li * L * .5) * ed * smoothstep(-.95, -.15, p.y);
      }
      vec3 ray(vec2 p, float t) {
        float d = p.y, x = p.x - .05 * sin(t * .5), a = exp(-sq(x / .24));
        return vec3(.004) + vec3(1., .93, .80) * exp(-d * d / .0000035) * (a * 1.1 + .10) + WARM * exp(-abs(d) / .012) * a * .32
    + WARM * (d < 0. ? exp(d / .16) : exp(-d / .05)) * exp(-sq(x / .34)) * .13;
      }
      vec3 home(vec2 at, vec2 z, float t, float kind, float light, float cy, float R, vec2 tap, float age) {
        vec2 p = vec2(at.x - .5 * z.x, cy - at.y) / z.x;
        vec3 o;
        if (kind < .5) o = silk(vec2(at.x / z.x, 1. - at.y / z.y), t);
        else if (kind < 1.5) o = water(p, t, vec2(tap.x - .5 * z.x, cy - tap.y) / z.x, age);
        else if (kind < 2.5) o = dial(p, t, R);
        else if (kind < 3.5) o = flutes(p, t);
        else o = ray(p, t);
        o = 1. - exp(-o * 1.25);
        float g = rnd(at + floor(t * 9.)) - .5;
        if (light > .5) { float m = max(dot(o, vec3(.36, .42, .22)) - .012, 0.); return 1. - m * vec3(.50, .55, .64) + g * .012 * smoothstep(0., .1, m); }
        return o + g * (.010 + .035 * dot(o, vec3(.333)));
      }

      `;
      function painter(c) {
        var g = c.getContext('webgl', { antialias: false, preserveDrawingBuffer: true }); if (!g) return null;
        var p = g.createProgram(), U = {};
        [[g.VERTEX_SHADER, 'attribute vec2 a;void main(){gl_Position=vec4(a,0.,1.);}'],
         [g.FRAGMENT_SHADER, 'precision highp float;uniform vec2 z,tap;uniform float t,kind,light,cy,R,age;\n' + GLSL + '\nvoid main(){gl_FragColor=vec4(clamp(home(vec2(gl_FragCoord.x,z.y-gl_FragCoord.y),z,t,kind,light,cy,R,tap,age),0.,1.),1.);}']
        ].forEach(function (s) { var o = g.createShader(s[0]); g.shaderSource(o, s[1]); g.compileShader(o); g.attachShader(p, o); });
        g.linkProgram(p); if (!g.getProgramParameter(p, g.LINK_STATUS)) return null; g.useProgram(p);
        g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer()); g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), g.STATIC_DRAW); var l = g.getAttribLocation(p, 'a'); g.enableVertexAttribArray(l); g.vertexAttribPointer(l, 2, g.FLOAT, false, 0, 0);
        ['z', 'tap', 't', 'kind', 'light', 'cy', 'R', 'age'].forEach(function (n) { U[n] = g.getUniformLocation(p, n); });
        return function (k, L, t, hit) { // L：場所（画面の点）、hit：触ったところと、そこからの秒数
          var W = c.width, H = c.height, q = W / L.W; g.viewport(0, 0, W, H);
          g.uniform2f(U.z, W, H); g.uniform1f(U.t, t); g.uniform1f(U.kind, k); g.uniform1f(U.light, dark.matches ? 0 : 1); g.uniform1f(U.cy, L.cy[k] * q); g.uniform1f(U.R, L.R / L.W);
          g.uniform2f(U.tap, hit ? hit.x * q : 0, hit ? hit.y * q : 0); g.uniform1f(U.age, hit ? hit.s : -1); g.drawArrays(g.TRIANGLES, 0, 3);
        };
      }
      // 絵の中心と文字盤の半径。上は時計の下、下はサイトの列の上まで
      function places(W, top, end) {
        var room = Math.max(80, end - top), R = Math.min(W * .425, (room - 84) / 2);
        return { W: W, R: R, cy: [0, top + room * .4, top + (room - 84) / 2, top + room * .36, top + room * .5] };
      }
      function clock() {
        var N = 'http://www.w3.org/2000/svg', s = document.createElementNS(N, 'svg'), H = []; s.setAttribute('viewBox', '-100 -100 200 200'); s.setAttribute('aria-hidden', 'true');
        function line(c, a, b, r, w) { var l = document.createElementNS(N, 'line'); [['class', c], ['x1', 0], ['x2', 0], ['y1', -a], ['y2', -b], ['stroke-width', w], ['transform', 'rotate(' + r + ')']].forEach(function (x) { l.setAttribute(x[0], x[1]); }); s.appendChild(l); return l; }
        for (var i = 0; i < 12; i++) line(i % 3 ? 'k' : 'K', 86.5, i % 3 ? 80 : 74.4, i * 30, i % 3 ? .8 : 1.5);
        H = [line('H', -9.3, 46.5, 0, 2.9), line('H', -11, 72.5, 0, 1.9), line('S', -18.6, 78, 0, .6)];
        var o = document.createElementNS(N, 'circle'); o.setAttribute('r', 2.9); s.appendChild(o);
        s.set = function (d) { var S = d.getSeconds(), m = d.getMinutes() + S / 60, h = d.getHours() % 12 + m / 60; [h * 30, m * 6, S * 6].forEach(function (a, i) { H[i].setAttribute('transform', 'rotate(' + a + ')'); }); };
        return s;
      }
      function tile(f) {
        var list = (f.i || []).slice(), box = h('i'), n = 0, no = function () { box.textContent = (f.n || '?').charAt(0).toUpperCase(); };
        function next() { if (n >= list.length) return no(); var i = h('img', { src: list[n++], alt: '' }); i.addEventListener('error', next); i.addEventListener('load', function () { box.textContent = ''; box.appendChild(i); }); }
        no(); next();
        return h('a', { href: f.u }, box, h('span', { text: f.n }));
      }
      function home() {
        mount();
        var wrap = h('main', { id: 'home' }), cv = h('canvas'), cap = h('div', { id: 'cap' }), day = h('b'), week = h('span'), dial = clock(), fav = h('div', { id: 'fv' }), pick = h('div', { id: 'pk', 'class': 'gl', role: 'dialog', 'aria-label': '絵をえらぶ' });
        var q = h('input', { name: 'q', type: 'search', placeholder: '検索', autocomplete: 'off', enterkeyhint: 'search', 'aria-label': '検索する言葉' }), form = h('form', { action: '/search', 'class': 'gl' }, ic(LENS), q);
        form.addEventListener('submit', function (e) { e.preventDefault(); if (q.value.trim()) location.href = '/search?q=' + encodeURIComponent(q.value.trim()); });
        cap.appendChild(day); cap.appendChild(week);
        var lo = h('div', { id: 'lo' }, fav, form), me = menu(wrap), mn = wrap.querySelector('#mn');
        [['絵をえらぶ', function () { wrap.classList.add('pk'); chooser(); }], ['下の4つをえらぶ', edit]].reverse().forEach(function (x) { mn.insertBefore(h('button', { text: x[0], on: { click: function () { wrap.classList.remove('mn'); x[1](); } } }), mn.firstChild); });
        [cv, dial, cap, lo, me, pick].forEach(function (e) { wrap.appendChild(e); });
        if (M) M.remove(); M = wrap; root.appendChild(wrap); cover(true);

        var paint = painter(cv), L = null, hit = null, t0 = performance.now(), last = -99, k = 0, sec = -1;
        function words() {
          var d = new Date(), md = (d.getMonth() + 1) + '月' + d.getDate() + '日', w = '日月火水木金土'.charAt(d.getDay()) + '曜日';
          day.textContent = k === 4 ? d.getHours() + ':' + ('0' + d.getMinutes()).slice(-2) : md; week.textContent = now.off ? '履歴を残しません' : k === 4 ? md + '　' + w : w; dial.set(d);
        }
        function lay() {
          var W = wrap.clientWidth, H = wrap.clientHeight, q = Math.min(2, devicePixelRatio || 1); if (!W || !H) return;
          // 画面の高さ（innerHeight）は、yoi の下のバーの上まで。絵はバーの下まで描いて、検索らんはバーの上に置く
          var under = H - innerHeight; wrap.style.setProperty('--bb', (under > 40 ? under + 12 : 104) + 'px');
          var top = me.offsetTop + 44; L = places(W, top, lo.offsetTop - 30);
          if (cv.width !== Math.round(W * q) || cv.height !== Math.round(H * q)) { cv.width = Math.round(W * q); cv.height = Math.round(H * q); }
          dial.style.cssText = 'top:' + (L.cy[2] - L.R) + 'px;width:' + L.R * 2 + 'px;height:' + L.R * 2 + 'px';
          cap.style.top = (k === 0 || k === 3 ? me.offsetTop : k === 1 ? lo.offsetTop - 30 - 100 : k === 2 ? L.cy[2] + L.R + 24 : L.cy[4] - 118) + 'px';
          last = -99;
        }
        function look(l) { k = kind(l); wrap.dataset.look = LOOKS[k][0]; words(); lay(); [].forEach.call(pick.querySelectorAll('button'), function (b) { b.setAttribute('aria-pressed', b.dataset.v === LOOKS[k][0]); }); }
        function favs(l) {
          fav.textContent = ''; (l || []).slice(0, 4).forEach(function (f) { fav.appendChild(tile(f)); });
          if (fav.children.length < 4) fav.appendChild(h('button', { on: { click: edit } }, h('i', null, ic('M12 5v14M5 12h14')), h('span', { text: '追加' })));
        }
        function got(o) { now = o; try { o.off ? 0 : localStorage.setItem(HK, JSON.stringify(o)); } catch (e) {} favs(o.favs); look(o.look); }
        function sync() { return yoi().then(function (o) { if (JSON.stringify(o) !== JSON.stringify(now)) got(o); }).catch(function () {}); }
        // yoi のブックマークの画面を開く。変えたものは、閉じたらすぐ出る
        function edit() { yoi({ edit: 1 }).catch(function () {}); var n = 0, id = setInterval(function () { sync(); if (++n > 180) clearInterval(id); }, 1000); }
        function chooser() {
          if (pick.children.length) return;
          var W = 393, P = places(W, 100, 560), row = h('div'), c, p;
          // 先に出してから、見本を1枚ずつ描く（まとめて描くと、出る動きがつっかえる）
          function draw(o, i) {
            if (!o.isConnected) return; if (!c) { c = h('canvas', { width: 236, height: 512 }); p = painter(c); } if (!p) return;
            p(i, P, 1.3); var g = o.getContext('2d'); g.drawImage(c, 0, 0); if (i !== 2) return;
            g.translate(118, P.cy[2] * 236 / W); g.strokeStyle = dark.matches ? '#f6f2ea' : '#1b1a18'; g.lineCap = 'round';
            [[305, 40, 5], [54, 62, 3.5]].forEach(function (a) { g.save(); g.rotate(a[0] * Math.PI / 180); g.lineWidth = a[2]; g.beginPath(); g.moveTo(0, 8); g.lineTo(0, -a[1]); g.stroke(); g.restore(); });
          }
          LOOKS.forEach(function (x, i) {
            var o = h('canvas', { width: 236, height: 512 }); setTimeout(draw, 480 + i * 60, o, i);
            row.appendChild(h('button', { 'data-v': x[0], 'aria-pressed': i === k, on: { click: function () { now.look = x[0]; got(now); yoi({ look: x[0] }).catch(function () {}); } } }, o, h('span', { text: x[1] })));
          });
          pick.appendChild(row); pick.appendChild(h('button', { 'class': 'ok', text: '完了', on: { click: function () { wrap.classList.remove('pk'); } } }));
        }
        cv.addEventListener('click', function (e) { if (wrap.classList.contains('pk')) return wrap.classList.remove('pk'); if (k === 1 && !calm.matches) hit = { x: e.clientX, y: e.clientY, at: performance.now() }; });
        got({ look: now.look, favs: now.favs || [] }); sync();
        new ResizeObserver(lay).observe(wrap); addEventListener('resize', lay); dark.addEventListener('change', function () { last = -99; pick.textContent = ''; if (wrap.classList.contains('pk')) chooser(); });
        document.addEventListener('visibilitychange', function () { if (!document.hidden) sync(); });
        (function go(t) {
          if (given || !wrap.isConnected) return; light = requestAnimationFrame(go);
          var s = new Date().getSeconds(); if (s !== sec) { sec = s; words(); }
          if (!paint || !L || t - last < 32 || (calm.matches && last > 0)) return; last = t;
          if (hit) { hit.s = (t - hit.at) / 1000; if (hit.s > 5) hit = null; else if (hit.s < 0) hit.s = 0; }
          paint(k, L, 1.3 + (t - t0) / 9000, hit);
        })(performance.now());
      }
    """#
}
