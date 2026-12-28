import WebKit

/// Bing の検索結果を、枠のない静かな一覧に描き直す。
/// もとのページは消さずに後ろへ残すので、ログイン・ポイント・検索の履歴はふだんどおり Bing が扱う。
/// 結果を取り出せなかったとき（ページの作りが変わった、確認の画面が出た、など）は、もとのページをそのまま見せる。
enum BingLook {
    static func install(on controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: source.replacingOccurrences(of: "//HOME//", with: BingHome.script), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
    }

    static let source = #"""
    (function () {
      if (window.__yoiBing || !/^(www\.|cn\.)?bing\.com$/.test(location.hostname)) return;
      var P = location.pathname.replace(/\/+$/, ''), Q = new URLSearchParams(location.search).get('q') || '';
      var KIND = P === '' ? 'home' : !Q ? '' : P === '/search' ? 'all' : P === '/images/search' ? 'img' : P === '/videos/search' ? 'mov' : '';
      if (!KIND) return;
      window.__yoiBing = 1;
      var KEY = 'yoiPlain', plain = false;
      try { plain = localStorage.getItem(KEY) === '1'; } catch (e) {}

      // ---- 部品 ----
      function h(tag, p) {
        var e = document.createElement(tag), i, k;
        for (k in p || {}) { if (k === 'on') for (i in p.on) e.addEventListener(i, p.on[i]); else if (k === 'text') e.textContent = p.text; else if (p[k] != null) e.setAttribute(k, p[k]); }
        for (i = 2; i < arguments.length; i++) [].concat(arguments[i]).forEach(function (c) { if (c) e.appendChild(c); });
        return e;
      }
      function ic(ds) {
        var N = 'http://www.w3.org/2000/svg', s = document.createElementNS(N, 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true');
        ds.split('|').forEach(function (d) { var p = document.createElementNS(N, 'path'); p.setAttribute('d', d); s.appendChild(p); }); return s;
      }
      var LENS = 'M17 10.500a6.500 6.500 0 1 1-13 0 6.500 6.500 0 0 1 13 0|m15.500 15.500 5 5', DOWN = 'm6 9 6 6 6-6', NEXT = 'm9 5 7 7-7 7', MAN = 'M16 8.500a4 4 0 1 1-8 0 4 4 0 0 1 8 0|M4.500 20c1-4 4-5.500 7.500-5.500s6.500 1.500 7.500 5.500';
      function txt(e) { return e ? (e.textContent || '').replace(/\s+/g, ' ').trim() : ''; }
      function web(u) { try { var x = new URL(u, location.href); return /^https?:$/.test(x.protocol) ? x.href : ''; } catch (e) { return ''; } }
      // Bing のリンクは自分のところを1回通る形なので、行き先を取り出してまっすぐ開く
      function real(u) {
        u = web(u); if (!u) return '';
        try {
          var x = new URL(u);
          if (/(^|\.)bing\.com$/.test(x.hostname) && x.pathname.indexOf('/ck/') === 0) {
            var v = x.searchParams.get('u') || '';
            if (v.slice(0, 2) === 'a1') {
              var b = atob(v.slice(2).replace(/-/g, '+').replace(/_/g, '/')), a = new Uint8Array(b.length);
              for (var i = 0; i < b.length; i++) a[i] = b.charCodeAt(i);
              return web(new TextDecoder().decode(a)) || u;
            }
          }
        } catch (e) {}
        return u;
      }
      function host(u) { try { return new URL(u).hostname.replace(/^www\./, ''); } catch (e) { return ''; } }
      function pic(i) {
        if (!i) return '';
        // iPhone 用のページは、画像を後から入れる空の箱（data-src つき）を置いている
        var s = i.getAttribute('data-src-hq') || i.getAttribute('data-src') || i.currentSrc || i.getAttribute('src') || '';
        return /^data:image\/(png|jpe?g|webp)/.test(s) && s.length > 400 ? s : /^data:/.test(s) ? '' : web(s);
      }
      function meta(e, k) { try { return JSON.parse(e.getAttribute(k)) || {}; } catch (x) { return {}; } }

      // ---- ページから取り出す ----
      function images(root) {
        var seen = {}, o = [];
        root.querySelectorAll('.iusc[m]').forEach(function (a) {
          var m = meta(a, 'm'), t = web(m.turl || ''), f = web(m.murl || '');
          if (!t || seen[t]) return; seen[t] = 1;
          o.push({ t: t, f: f, p: web(m.purl || ''), n: String(m.t || '').replace(/[\ue000\ue001]/g, '') });
        });
        return o;
      }
      function videos(root) {
        var seen = {}, o = [];
        root.querySelectorAll('.vrhdata[vrhm]').forEach(function (v) {
          var m = meta(v, 'vrhm'), u = real(m.murl || m.pgurl || ''), box = v.closest('[id*="mc_vtvc_video"]') || v.parentElement;
          if (!u || !m.vt || seen[u]) return; seen[u] = 1;
          o.push({ u: u, n: String(m.vt), d: String(m.du || ''), t: pic(box && box.querySelector('img')), s: txt(box && box.querySelector('.mc_vtvc_meta_block')) });
        });
        // iPhone 用のページ
        root.querySelectorAll('.mc_vtvc[mmeta]').forEach(function (v) {
          var m = meta(v, 'mmeta'), u = real(m.murl || m.pgurl || ''), n = v.querySelector('.mc_vtvc_title'), t = n && (n.getAttribute('title') || txt(n));
          if (!u || !t || seen[u]) return; seen[u] = 1;
          var s = []; v.querySelectorAll('.mc_vtvc_meta_row span').forEach(function (x) { var w = txt(x); if (w && !x.querySelector('span')) s.push(w); });
          o.push({ u: u, n: t, d: txt(v.querySelector('.mc_bc_rc.items, .mc_bc_rc')), t: pic(v.querySelector('.mc_vtvc_th img, .mc_vtvc_th .rms_iac')) || web(m.turl || ''), s: s.slice(-2).concat(s.slice(0, -2)).join('・') });
        });
        return o;
      }
      function results(D) {
        D = D || document;
        var o = { r: [], q: [], w: [], im: [], a: '', au: '', has: false, next: '' }, seen = {}, L = D.querySelectorAll('#b_results > li.b_algo');
        if (!L.length) L = D.querySelectorAll('#b_results li.b_algo');
        if (!L.length) L = D.querySelectorAll('#b_results > li:not(.b_ad)');
        L.forEach(function (li) {
          if (li.closest('.b_ad')) return;
          // 題名とリンクの組み方は、パソコン用（題名の中にリンク）と iPhone 用（リンクの中に題名）で逆になっている
          var t = li.querySelector('h2'), a = t && (t.querySelector('a[href]') || t.closest('a[href]') || li.querySelector('.b_algoheader a[href], a.tilk[href]')), u = a && real(a.getAttribute('href')), n = txt(t);
          if (!u || /(^|\.)bing\.com$/.test(host(u)) || !n || seen[u]) return; seen[u] = 1;
          var p = li.querySelector('.b_caption p, p[class*="lineclamp"], p'), s = '';
          if (p) { p = p.cloneNode(true); p.querySelectorAll('.algoSlug_icon, script, style').forEach(function (x) { x.remove(); }); s = txt(p); }
          var fav = li.querySelector('.tpic img, .wr_fav img, .tilk img, .b_tpcn img, .tpic .rms_iac, .wr_fav .rms_iac'), im = '';
          li.querySelectorAll('img, .rms_iac').forEach(function (i) { if (im || i === fav || i.closest('.tpic, .wr_fav, .tilk, .b_tpcn')) return; var w = +(i.getAttribute('width') || i.getAttribute('data-width')) || i.naturalWidth || 0; if (w >= 60) im = pic(i); });
          o.r.push({ u: u, n: n, s: s, h: txt(li.querySelector('.tptt')) || host(u), c: txt(li.querySelector('cite')).replace(/^https?:\/\/(www\.)?/, '') || host(u), i: pic(fav), im: im });
        });
        // 短い答え（Bing が大きく出している言葉だけ。ないときは作らない）
        var top = D.querySelector('#b_results > li.b_ans.b_top, #b_results > li.b_ans:first-child, #b_pole .b_ans'), f = top && top.querySelector('.b_focusTextLarge, .b_focusTextMedium, .b_focusTextSmall, .rwrl');
        if (f) { o.a = txt(f).slice(0, 220); var l = top.querySelector('a[href*="/ck/"], cite'); o.au = l && l.getAttribute('href') ? real(l.getAttribute('href')) : ''; if (/(^|\.)bing\.com$/.test(host(o.au))) o.au = ''; }
        o.has = !o.a && !!top && txt(top).length > 20;
        var qs = {};
        D.querySelectorAll('#relatedQnAListDisplay .slide, .df_qnacontent').forEach(function (d) {
          var q = txt(d.querySelector('.df_qntext')), a = txt(d.querySelector('.rwrl, .df_ansatt'));
          if (q && a && !qs[q] && o.q.length < 5) { qs[q] = 1; o.q.push([q, a.slice(0, 400)]); }
        });
        var ws = {};
        D.querySelectorAll('.b_rs a[href], .b_rrsr a[href], #brsv3 a[href]').forEach(function (a) {
          var w = ''; try { w = new URL(a.href, location.href).searchParams.get('q') || ''; } catch (e) {}
          if (w && w !== Q && !ws[w] && o.w.length < 8) { ws[w] = 1; o.w.push(w); }
        });
        o.im = images(D).slice(0, 12);
        var nx = D.querySelector('a.sb_pagN[href], a[class*="sb_pagN"][href]'); o.next = nx ? web(nx.getAttribute('href')) : '';
        return o;
      }

      // ---- ログイン（Bing がページに置いている入口をそのまま使う） ----
      function account() {
        var n = txt(document.querySelector('#id_n')), a = null;
        document.querySelectorAll('a[href]').forEach(function (x) { if (!a && /\/fd\/auth\/signin|login\.live\.com|login\.microsoftonline\.com/i.test(x.getAttribute('href'))) a = x; });
        return { name: n, url: a ? web(a.getAttribute('href')) : 'https://www.bing.com/fd/auth/signin?action=interactive&provider=windows_live_id&return_url=' + encodeURIComponent(location.href) };
      }

      // ---- 見た目 ----
      var CSS = [
        ':host{all:initial;display:block;position:relative;z-index:1;color-scheme:light dark;--bg:light-dark(#fff,#000);--ink:light-dark(#0c0c0d,#f5f5f7);--dim:light-dark(#6e6e73,#98989d);--line:light-dark(rgba(0,0,0,.13),rgba(255,255,255,.13));--ph:light-dark(#f0f0f2,#161618);--lk:light-dark(#1a3fae,#a8c7fa);--sp:cubic-bezier(.32,.72,0,1);background:var(--bg);color:var(--ink);font:17px/1.55 -apple-system,"Hiragino Sans",sans-serif;-webkit-text-size-adjust:100%}',
        ':host([hidden]){display:none}*{box-sizing:border-box;min-width:0;-webkit-tap-highlight-color:transparent}a{color:inherit;text-decoration:none}button,input{font:inherit;color:inherit;background:none;border:0;padding:0;margin:0}button{text-align:left}input{outline:none;-webkit-appearance:none}img{display:block;width:100%;height:100%;object-fit:cover}',
        'svg{flex:none;width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}a:focus-visible,button:focus-visible{outline:2px solid currentColor;outline-offset:3px}',
        'main{min-height:100vh;padding-bottom:40px;overflow-x:clip}',
        '.gl{background:light-dark(rgba(255,255,255,.72),rgba(40,40,44,.62));-webkit-backdrop-filter:blur(26px) saturate(180%);backdrop-filter:blur(26px) saturate(180%);box-shadow:inset 0 1px 0 light-dark(rgba(255,255,255,.95),rgba(255,255,255,.28)),inset 0 0 0 .5px var(--line),0 14px 40px -12px light-dark(rgba(0,0,0,.22),rgba(0,0,0,.7))}',
        'nav{position:sticky;top:0;z-index:3;display:flex;gap:26px;padding:0 12px 0 20px;background:light-dark(rgba(255,255,255,.92),rgba(0,0,0,.88));-webkit-backdrop-filter:blur(24px) saturate(180%);backdrop-filter:blur(24px) saturate(180%);border-bottom:.5px solid var(--line)}nav::before{content:"";position:absolute;left:0;right:0;bottom:100%;height:90px;background:inherit}',
        'nav a{position:relative;line-height:48px;color:var(--dim);font-size:16px}nav a[aria-current]{color:var(--ink);font-weight:600}nav a[aria-current]::after{content:"";position:absolute;left:0;right:0;bottom:0;height:2.500px;border-radius:2px 2px 0 0;background:var(--ink)}#me{margin-left:auto;width:48px;height:48px;display:grid;place-items:center;color:var(--dim)}#me.in{color:var(--ink)}',
        '#mn{position:fixed;z-index:6;right:12px;top:0;width:264px;border-radius:26px;padding:8px 0;opacity:0;visibility:hidden;transform:scale(.3);transform-origin:calc(100% - 24px) -20px;filter:blur(8px);transition:.36s var(--sp)}.mn #mn{opacity:1;visibility:visible;transform:none;filter:none}#mn a,#mn button{display:block;width:100%;padding:13px 20px;line-height:1.45}#mn small{display:block;font-size:13px;color:var(--dim)}#mn :active{opacity:.5}#sc{position:fixed;inset:0;z-index:5;display:none}.mn #sc{display:block}',
        '.in>*{animation:in .5s var(--sp) backwards;animation-delay:calc(var(--n,0)*40ms)}@keyframes in{from{opacity:0;transform:translateY(22px)}}',
        '.ph{display:grid;grid-template-columns:2fr 1fr;grid-template-rows:103px 103px;gap:3px;margin:18px 20px 0;border-radius:18px;overflow:hidden}.ph button{background:var(--ph)}.ph button:first-child{grid-row:span 2}',
        '.an{padding:20px 20px 4px}.an p{margin:0;font-size:23px;line-height:1.5;font-weight:600;letter-spacing:-.012em;overflow-wrap:anywhere}.an a{display:block;line-height:44px;color:var(--dim);font-size:14px}.sp{color:var(--dim);font-size:15px;margin:0;padding:18px 20px 0}',
        '.r{display:block;padding:19px 20px}.r:active,.w a:active,.v:active{opacity:.55}.h{display:flex;align-items:center;gap:12px}.h>div{flex:1;line-height:1.35}.h em{display:block;font-style:normal;font-size:15px}.h small{display:block;font-size:12.500px;color:var(--dim)}.h em,.h small{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}',
        '.ic{flex:none;position:relative;display:grid;place-items:center;width:34px;height:34px;border-radius:50%;overflow:hidden;background:light-dark(#f3f3f5,#f3f3f5);color:#1c1c1e;font-size:15px;font-weight:600}.ic img{width:20px;height:20px;object-fit:contain}.ic::after{content:"";position:absolute;inset:0;border-radius:inherit;box-shadow:inset 0 0 0 .5px var(--line)}.ic.no{background:light-dark(#1c1c1e,#2c2c2e);color:#fff}',
        '.d{display:flex;gap:16px;margin-top:10px}.d>div{flex:1}.d b{display:block;font-size:20px;line-height:1.4;font-weight:500;letter-spacing:-.008em;color:var(--lk);overflow-wrap:anywhere}.d span{display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden;margin-top:6px;font-size:14.500px;line-height:1.62;color:var(--dim);overflow-wrap:anywhere}.d img{flex:none;width:96px;height:96px;border-radius:14px;margin-top:4px;background:var(--ph)}',
        'h2{margin:30px 20px 12px;font-size:22px;line-height:1.2;font-weight:700;letter-spacing:-.015em}',
        '.qa>div{border-top:.5px solid var(--line);margin-left:20px}.qa button{display:flex;align-items:center;gap:14px;width:100%;min-height:58px;padding:8px 20px 8px 0;line-height:1.45}.qa svg{width:18px;height:18px;margin-left:auto;opacity:.5;transition:transform .35s var(--sp)}.qa [aria-expanded=true] svg{transform:rotate(180deg)}.qa p{margin:0;height:0;overflow:hidden;visibility:hidden;font-size:15px;line-height:1.7;color:var(--dim);padding-right:20px;transition:height .4s var(--sp),visibility .4s}.qa [aria-expanded=true]+p{visibility:visible}.qa p span{display:block;padding-bottom:18px}',
        '.s{display:flex;gap:10px;overflow-x:auto;scroll-snap-type:x mandatory;scroll-padding:0 20px;padding:0 20px;scrollbar-width:none}.s::-webkit-scrollbar{display:none}.s button{flex:none;width:150px;height:150px;border-radius:14px;overflow:hidden;scroll-snap-align:start;background:var(--ph)}.s{position:relative}.s.bn{padding-top:34px;padding-bottom:34px;background:var(--bg)}.s.bn button{opacity:0}.ps h2{position:relative;z-index:1}.sw{position:relative;margin:-20px 0 -14px}.bd{position:absolute;left:0;top:0;width:100%;height:100%;pointer-events:none}',
        '.w a{display:flex;align-items:center;gap:14px;padding:0 20px;min-height:54px}.w svg{width:18px;height:18px;opacity:.45}.nx{display:flex;align-items:center;justify-content:center;gap:8px;height:54px;margin:26px 20px 0;border-radius:27px;box-shadow:inset 0 0 0 1px var(--line);font-weight:600}.nx svg{width:17px;height:17px}',
        '.g{columns:2;column-gap:4px;padding:16px 12px 0}.g button{display:block;width:100%;margin-bottom:4px;border-radius:10px;overflow:hidden;background:var(--ph);min-height:90px;break-inside:avoid}.g img{height:auto}',
        '.v{display:block;margin:18px 20px 26px}.v i{display:block;position:relative;aspect-ratio:16/9;border-radius:16px;overflow:hidden;background:var(--ph)}.v em{position:absolute;right:12px;bottom:12px;font-style:normal;font-size:13px;line-height:26px;padding:0 10px;border-radius:13px;background:rgba(0,0,0,.6);color:#fff;font-variant-numeric:tabular-nums}.v b{display:block;margin:11px 0 4px;font-size:18px;line-height:1.4;font-weight:600;overflow-wrap:anywhere}.v small{font-size:14px;color:var(--dim)}',
        '.zo>:not(#im){opacity:0}:where(main>:not(#im)){transition:opacity .3s}#im{position:fixed;left:0;right:0;top:0;height:100vh;height:100lvh;overflow:hidden;touch-action:pinch-zoom;z-index:9;background:rgba(0,0,0,0);color:#fff;visibility:hidden;transition:background .35s,visibility 0s .4s}#im.o{background:#000;visibility:visible;transition:background .35s}#im img{position:absolute;object-fit:contain;transition:.42s var(--sp)}#im div{position:absolute;left:20px;right:20px;bottom:104px;display:flex;gap:12px;align-items:center;opacity:0;transition:opacity .25s}#im.o div{opacity:1;transition-delay:.2s}#im span{flex:1;font-size:15px;line-height:1.45;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}#im a{flex:none;line-height:44px;padding:0 20px;border-radius:22px;background:#fff;color:#000;font-weight:600;font-size:15px}',
        '#home{position:fixed;left:0;right:0;top:0;height:100vh;height:100lvh;min-height:480px;padding:0;overflow:hidden;background:var(--bg)}#home>canvas{position:absolute;inset:0;width:100%;height:100%}#home #me{position:absolute;right:14px;top:max(58px,calc(env(safe-area-inset-top) + 8px));color:var(--ink);opacity:.8}',
        '#cap{position:absolute;left:28px;right:28px;pointer-events:none}#cap b{display:block;font-weight:500;font-size:50px;line-height:1.1;letter-spacing:-.04em}#cap span{display:block;margin-top:8px;font-size:17px;line-height:1.4;color:light-dark(#6f6a61,#a19a8e)}#home>svg{position:absolute;left:50%;transform:translateX(-50%);pointer-events:none;visibility:hidden}',
        '[data-look=water] #cap,[data-look=dial] #cap,[data-look=line] #cap{text-align:center}[data-look=water] #cap b{font-size:40px;font-weight:400;letter-spacing:-.02em}[data-look=water] #cap span{margin-top:4px}[data-look=dial] #cap b{font-size:26px;letter-spacing:-.01em}[data-look=dial] #cap span{font-size:15px;margin-top:2px}[data-look=line] #cap b{font-size:min(108px,27vw);font-weight:200;letter-spacing:-.04em;line-height:120px}[data-look=line] #cap span{margin-top:48px;font-size:16px}#home[data-look=dial]>svg{visibility:visible}',
        '#home line{stroke-linecap:round;stroke:light-dark(#1b1a18,#f6f2ea)}#home line.k{stroke-linecap:butt;stroke:light-dark(#8a857b,#8d8779)}#home line.K{stroke-linecap:butt;stroke:light-dark(#1b1a18,#f3e3c4)}#home line.S{stroke:light-dark(#9a7436,#d9b981)}#home circle{fill:var(--bg);stroke:light-dark(#9a7436,#d9b981);stroke-width:.9}',
        '#lo{position:absolute;left:0;right:0;bottom:var(--bb,104px);padding:0 20px}#fv{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin-bottom:22px;min-height:86px}#fv>*{display:block;text-align:center;font-size:12px;line-height:1.4}#fv>:active i{transform:scale(.93)}#fv span{display:block;margin-top:8px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;opacity:.85}',
        '#fv i{display:grid;place-items:center;width:62px;height:62px;margin:0 auto;border-radius:18px;overflow:hidden;font:500 22px -apple-system,sans-serif;transition:transform .3s var(--sp);background:light-dark(linear-gradient(150deg,#fff,#f4f3f1),#0a0a0b);background:linear-gradient(150deg,light-dark(#fff,#1b1b1d),light-dark(#f4f3f1,#0a0a0b));box-shadow:inset 0 .7px 0 light-dark(#fff,rgba(255,240,214,.42)),inset 0 0 0 .7px light-dark(rgba(0,0,0,.09),rgba(255,255,255,.1)),0 8px 22px -6px light-dark(rgba(0,0,0,.16),rgba(0,0,0,.8))}[data-look=water] #fv i{border-radius:50%}#fv img{width:36px;height:36px;border-radius:9px;filter:grayscale(1)}#fv svg{opacity:.6;stroke-width:1.500}',
        '#lo form{display:flex;align-items:center;gap:12px;height:54px;border-radius:27px;padding:0 20px}#lo form svg{opacity:.7}#lo input{flex:1;height:54px;font-size:17px}#lo input::placeholder{color:var(--ink);opacity:.6}',
        '#pk{position:absolute;z-index:4;overflow:hidden;left:10px;right:10px;bottom:calc(var(--bb,104px) - 6px);border-radius:30px;padding:16px 0 8px;visibility:hidden;transform:translateY(120%);transition:transform .45s var(--sp),visibility .45s}.pk #pk{visibility:visible;transform:none}#pk div{display:flex;gap:10px;overflow-x:auto;padding:4px 16px;scrollbar-width:none}#pk div::-webkit-scrollbar{display:none}#pk div button{flex:none;width:96px;text-align:center;font-size:12px;line-height:1.4;color:var(--dim)}#pk canvas{display:block;width:88px;height:191px;margin:0 auto 7px;border-radius:15px;box-shadow:0 0 0 .5px var(--line)}#pk [aria-pressed=true]{color:var(--ink);font-weight:600}#pk [aria-pressed=true] canvas{box-shadow:0 0 0 2px var(--bg),0 0 0 4px var(--ink)}#pk .ok{display:block;margin:4px auto 0;padding:0 30px;line-height:44px;font-weight:600}',
        '@media(prefers-reduced-motion:reduce){*{animation-duration:.01s!important;animation-delay:0s!important;transition-duration:.01s!important}}'
      ].join('\n');
      function sheet(t) { var s = new CSSStyleSheet(); s.replaceSync(t); return s; }

      // もとのページは後ろに残す（中身は読めるまま。見えず、触れないだけ）
      var veil = sheet('html{background:light-dark(#fff,#000)!important;color-scheme:light dark!important;height:auto!important;overflow:hidden auto!important}body{position:absolute!important;top:0!important;left:0!important;width:100%!important;height:0!important;min-height:0!important;overflow:hidden!important;opacity:0!important;pointer-events:none!important}');
      function cover(on) {
        var l = [].filter.call(document.adoptedStyleSheets, function (s) { return s !== veil; });
        document.adoptedStyleSheets = on ? l.concat(veil) : l;
        if (document.body) document.body.inert = on;
        // 画面の幅の指定がないページは、スマホの幅に合わせる（もとのページに戻すときは外す）
        if (on && document.head && !document.querySelector('meta[name=viewport]')) document.head.appendChild(vp = h('meta', { name: 'viewport', content: 'width=device-width,initial-scale=1,viewport-fit=cover' }));
        if (!on && vp) { vp.setAttribute('content', 'width=980'); vp.remove(); vp = null; }
      }
      var root = null, box = null, M = null, shown = '', given = false, light = 0, vp = null, strips = null;
      function mount() {
        if (box) return;
        box = h('yoi-look'); root = box.attachShadow({ mode: 'open' }); root.adoptedStyleSheets = [sheet(CSS)];
        document.documentElement.appendChild(box);
      }
      function remember(v) { try { v ? localStorage.setItem(KEY, '1') : localStorage.removeItem(KEY); } catch (e) {} }
      // もとのページを見せる
      function original() {
        given = true; cover(false); cancelAnimationFrame(light); if (box) box.hidden = true;
        pill();
      }
      function pill() {
        if (document.getElementById('yoi-back')) return;
        var b = h('div', { id: 'yoi-back' }), s = b.attachShadow({ mode: 'open' });
        s.adoptedStyleSheets = [sheet(':host{all:initial;position:fixed;z-index:2147483000;right:12px;bottom:calc(env(safe-area-inset-bottom) + 84px)}button{font:600 14px -apple-system,sans-serif;height:44px;padding:0 18px;border:0;border-radius:22px;background:rgba(20,20,22,.88);color:#fff;box-shadow:0 8px 24px -6px rgba(0,0,0,.5)}')];
        s.appendChild(h('button', { text: 'yoi の見た目にもどす', on: { click: function () { remember(false); location.reload(); } } }));
        document.documentElement.appendChild(b);
      }

      function menu(wrap) {
        var a = account(), T = function (on) { wrap.classList.toggle('mn', on); };
        var b = h('button', { id: 'me', 'class': a.name ? 'in' : null, 'aria-label': 'アカウントと表示', 'aria-haspopup': 'menu', on: { click: function () { m.style.top = Math.round(b.getBoundingClientRect().bottom + 8) + 'px'; T(!wrap.classList.contains('mn')); } } }, ic(MAN));
        var m = h('div', { id: 'mn', 'class': 'gl' },
          a.name ? h('a', { href: 'https://account.microsoft.com/' }, h('small', { text: 'ログイン中' }), h('span', { text: a.name })) : h('a', { href: a.url }, h('span', { text: 'Microsoftにログイン' })),
          h('button', { text: 'もとのページで見る', on: { click: original } }),
          h('button', { on: { click: function () { remember(true); original(); } } }, h('span', { text: 'いつももとのページにする' })));
        wrap.appendChild(h('div', { id: 'sc', on: { click: function () { T(false); } } })); wrap.appendChild(m);
        return b;
      }
      function link(k) { return (k === 'all' ? '/search' : k === 'img' ? '/images/search' : '/videos/search') + '?q=' + encodeURIComponent(Q); }
      function face(r) {
        var no = function () { var s = h('span', { 'class': 'ic no', text: (r.h || '?').charAt(0).toUpperCase() }); return s; };
        if (!r.i) return no();
        var i = h('img', { src: r.i, alt: '' }), s = h('span', { 'class': 'ic' }, i);
        i.addEventListener('error', function () { s.replaceWith(no()); }); return s;
      }
      function shot(x, all) {
        var i = h('img', { src: x.t, alt: x.n || '画像', loading: 'lazy', decoding: 'async' }), b = h('button', { 'aria-label': (x.n || '画像') + 'を大きく見る', on: { click: function () { zoom(x, i); } } }, i);
        i.addEventListener('error', function () { b.remove(); }); return b;
      }
      // 大きく見ているあいだは、後ろの一覧を消す（yoi の下のバーの所まではおおえないので、透けて見える）
      function behind(on) { var s = document.documentElement.style; M.classList.toggle('zo', on); on ? s.setProperty('background', '#000', 'important') : s.removeProperty('background'); }
      function zoom(x, from) {
        var o = root.getElementById('im'), a = from.getBoundingClientRect(), big = h('img', { src: x.t, alt: x.n || '' });
        function at(l, y, w, h2, c) { big.style.cssText = 'left:' + l + 'px;top:' + y + 'px;width:' + w + 'px;height:' + h2 + 'px;border-radius:' + c + 'px;object-fit:' + (c ? 'cover' : 'contain'); }
        at(a.left, a.top, a.width, a.height, 12); o.textContent = '';
        o.appendChild(big); o.appendChild(h('div', null, h('span', { text: x.n || host(x.p) }), x.p ? h('a', { href: x.p, text: 'ページをひらく' }) : null));
        // 題名とボタンは yoi の下のバーの上。画像は、その題名の上までに収める
        var cap = o.lastChild, full = o.clientHeight, under = full - innerHeight; cap.style.bottom = (under > 40 ? under + 16 : 104) + 'px';
        var W = o.clientWidth, H = cap.offsetTop - 28, r = (from.naturalWidth || 4) / (from.naturalHeight || 3), w = Math.min(W, H * r), t = w / r;
        big.getBoundingClientRect(); o.classList.add('o'); behind(true); at((W - w) / 2, 12 + (H - t) / 2, w, t, 0);
        if (x.f) { var f = new Image(); f.onload = function () { big.src = x.f; }; f.src = x.f; }
        o.onclick = function (e) { if (e.target.closest('a')) return; var b = from.getBoundingClientRect(); o.classList.remove('o'); behind(false); at(b.left, b.top, b.width, b.height, 12); setTimeout(function () { if (!o.classList.contains('o')) o.textContent = ''; }, 420); };
      }
      function sec(c, t) { var s = h('section', { 'class': c || null }); if (t) s.appendChild(h('h2', { text: t })); return s; }
      function row(r) {
        var i = r.im ? h('img', { src: r.im, alt: '', loading: 'lazy' }) : null; if (i) i.addEventListener('error', function () { i.remove(); });
        return h('a', { 'class': 'r', href: r.u }, h('div', { 'class': 'h' }, face(r), h('div', null, h('em', { text: r.h }), h('small', { text: r.c }))), h('div', { 'class': 'd' }, h('div', null, h('b', { text: r.n }), r.s ? h('span', { text: r.s }) : null), i));
      }
      function frame(kids) {
        mount(); var wrap = h('main'), nav = h('nav', { 'aria-label': '種類' });
        [['all', 'すべて'], ['img', '画像'], ['mov', '動画']].forEach(function (k) { nav.appendChild(h('a', { href: link(k[0]), text: k[1], 'aria-current': k[0] === KIND ? 'page' : null })); });
        nav.appendChild(menu(wrap)); wrap.appendChild(nav);
        var b = h('div', { 'class': shown ? null : 'in' }); kids.forEach(function (k, i) { if (k) { k.style.setProperty('--n', Math.min(i, 8)); b.appendChild(k); } });
        wrap.appendChild(b); wrap.appendChild(h('section', { id: 'im', role: 'dialog', 'aria-label': '画像' }));
        if (M) M.remove(); M = wrap; root.appendChild(wrap); cover(true); return b;
      }

      // 横にすべる写真の列：端に近づくほど、レンズのように上下へ引き伸ばされ、ふちに色がにじむ
      function bend(strip) {
        if (matchMedia('(prefers-reduced-motion:reduce)').matches) return;
        var cv = document.createElement('canvas'), F = document.createElement('canvas'), L = document.createElement('canvas'), Z = 76, on = false, last = 0, vel = 0, px = 0, amp = 1;
        cv.setAttribute('aria-hidden', 'true'); cv.className = 'bd'; strip.parentNode.insertBefore(cv, strip.nextSibling); strip.classList.add('bn');
        function draw() {
          var W = strip.clientWidth, H = strip.clientHeight, q = Math.min(2, devicePixelRatio || 1); if (!W || !cv.isConnected) return false;
          [cv, F].forEach(function (c) { if (c.width !== Math.round(W * q) || c.height !== Math.round(H * q)) { c.width = Math.round(W * q); c.height = Math.round(H * q); } });
          var zw = Math.round(Z * q); if (L.width !== zw || L.height !== F.height) { L.width = zw; L.height = F.height; }
          var f = F.getContext('2d'), x = cv.getContext('2d'), l = L.getContext('2d'), s0 = strip.getBoundingClientRect(), bg = getComputedStyle(strip).backgroundColor;
          f.setTransform(1, 0, 0, 1, 0, 0); f.globalCompositeOperation = 'source-over'; f.fillStyle = bg; var dir = /^rgba?\(0/.test(bg) ? 1 : -1; f.fillRect(0, 0, F.width, F.height); f.setTransform(q, 0, 0, q, 0, 0);
          [].forEach.call(strip.children, function (b) {
            var r = b.getBoundingClientRect(), X = r.left - s0.left, Y = r.top - s0.top, e = b.firstElementChild; if (X > W || X + r.width < 0 || !e) return;
            var w = e.naturalWidth || e.width, h = e.naturalHeight || e.height; if (e.complete === false || !w || !h) w = 0;
            f.save(); f.beginPath(); f.roundRect(X, Y, r.width, r.height, 14); f.clip(); f.fillStyle = 'rgba(128,128,128,.18)'; f.fillRect(X, Y, r.width, r.height);
            if (w) { var k = Math.max(r.width / w, r.height / h), a = r.width / k, c = r.height / k; try { f.drawImage(e, (w - a) / 2, (h - c) / 2, a, c, X, Y, r.width, r.height); } catch (_) {} }
            f.restore();
          });
          x.globalCompositeOperation = 'source-over'; x.drawImage(F, 0, 0);
          var left = strip.scrollLeft, rest = strip.scrollWidth - W - left, hh = F.height;
          [[0, Math.min(1, left / 70)], [1, Math.min(1, rest / 70)]].forEach(function (sd) {
            var g = sd[1] * amp, x0 = sd[0] ? F.width - zw : 0; if (g < .01) return;
            x.globalCompositeOperation = 'source-over'; x.fillStyle = '#000'; x.fillRect(x0, 0, zw, hh); x.globalCompositeOperation = 'lighter';
            ['rgb(128,0,0)', 'rgb(85,28,0)', 'rgb(42,56,0)', 'rgb(0,87,0)', 'rgb(0,56,42)', 'rgb(0,28,85)', 'rgb(0,0,128)'].forEach(function (c, n) {
              n = (n / 3 - 1) * dir;
              l.globalCompositeOperation = 'source-over'; l.drawImage(F, x0, 0, zw, hh, 0, 0, zw, hh); l.globalCompositeOperation = 'multiply'; l.fillStyle = c; l.fillRect(0, 0, zw, hh);
              for (var i = 0; i < zw; i += 2) {
                var u = (i + 1) / zw, d = sd[0] ? u : 1 - u, e = d * d * (3 - 2 * d), up = 1 + g * e * (.34 + n * .045), sx = i + (sd[0] ? -1 : 1) * g * e * zw * (.28 + n * .05);
                sx = Math.max(0, Math.min(zw - 2, sx)); x.drawImage(L, sx, 0, 2, hh, x0 + i, hh / 2 - hh * up / 2, 2, hh * up);
              }
            });
          });
          return true;
        }
        // すべる速さで少しだけ強く曲がり、止まるとなめらかに戻る
        function tick(t) {
          var s = strip.scrollLeft, v = Math.abs(s - px); px = s; var to = 1 + Math.min(.25, v * .02); vel = vel * .72 + (to - amp) * .16; amp += vel;
          if (!draw()) { on = false; return; }
          if (v > .1) last = t; if (t - last > 700 && Math.abs(amp - 1) < .003) { on = false; amp = 1; draw(); return; } requestAnimationFrame(tick);
        }
        function go() { if (!on) { on = true; last = performance.now(); requestAnimationFrame(tick); } }
        strip.addEventListener('scroll', go, { passive: true }); strip.addEventListener('load', go, true);
        new ResizeObserver(go).observe(strip); matchMedia('(prefers-color-scheme:dark)').addEventListener('change', go); go();
      }
      function all(o) {
        var k = [], s;
        if (o.im.length >= 3) k.push(h('div', { 'class': 'ph' }, o.im.slice(0, 3).map(shot)));
        if (o.a) k.push(h('section', { 'class': 'an' }, h('p', { text: o.a }), o.au ? h('a', { href: o.au, text: host(o.au) }) : null));
        else if (o.has) k.push(h('button', { 'class': 'sp', text: 'Bingの答えのらんがあります。もとのページで見る ›', on: { click: original } }));
        o.r.slice(0, 2).forEach(function (r) { k.push(row(r)); });
        if (o.q.length) {
          s = sec('qa', 'ほかの人はこちらも質問');
          o.q.forEach(function (q) {
            var p = h('p', null, h('span', { text: q[1] }));
            s.appendChild(h('div', null, h('button', { 'aria-expanded': 'false', on: { click: function () { var on = this.getAttribute('aria-expanded') !== 'true'; this.setAttribute('aria-expanded', on); p.style.height = on ? p.scrollHeight + 'px' : 0; } } }, h('span', { text: q[0] }), ic(DOWN)), p));
          });
          k.push(s);
        }
        o.r.slice(2).forEach(function (r) { k.push(row(r)); });
        function strip(s, l) { var st = h('div', { 'class': 's' }, l.map(shot)); s.appendChild(h('div', { 'class': 'sw' }, st)); bend(st); }
        if (o.im.length > 5) { s = sec('ps', '画像'); strip(s, o.im.slice(3)); k.push(s); }
        else if (!o.im.length) { var ps = sec('ps'); k.push(ps); }
        if (o.w.length) { s = sec('w', 'つづけて調べる'); o.w.forEach(function (w) { s.appendChild(h('a', { href: '/search?q=' + encodeURIComponent(w) }, ic(LENS), h('span', { text: w }))); }); k.push(s); }
        if (o.next) k.push(h('a', { 'class': 'nx', href: o.next }, h('span', { text: 'つぎの結果' }), ic(NEXT)));
        frame(k);
        // iPhone 用のページには画像が入っていないので、画像の検索から少しだけもらう
        if (ps) (strips || (strips = moreImg(1))).then(function (l) { if (l.length > 5 && ps.isConnected) { ps.appendChild(h('h2', { text: '画像' })); strip(ps, l.slice(0, 12)); } }).catch(function () {});
        if (!o.next && o.r.length > 3) further(o.r);
      }
      // 下まで来たら、つぎの結果を足す
      function further(had) {
        var end = h('div', { style: 'height:1px' }), wrap = M, seen = {}, n = 11, busy = false; had.forEach(function (r) { seen[r.u] = 1; });
        wrap.appendChild(end);
        var ob = new IntersectionObserver(function (e) {
          if (!e[0].isIntersecting || busy) return; busy = true;
          ask('/search?q=' + encodeURIComponent(Q) + '&first=' + n + '&FORM=PERE', results).then(function (o) {
            var c = 0; o.r.forEach(function (r) { if (seen[r.u]) return; seen[r.u] = 1; c++; wrap.insertBefore(row(r), end); }); if (!c) throw 0; n += 10; busy = false; ob.unobserve(end); ob.observe(end);
          }).catch(function () { ob.disconnect(); });
        }, { rootMargin: '700px' }); ob.observe(end);
      }
      // 画像・動画は、下まで来たら続きを足す（Bing 自身の「続き」を同じように頼む）
      function grid(list, make, cls, more) {
        var g = h('div', { 'class': cls }), end = h('div', { style: 'height:1px' }), seen = {}, n = 1, busy = false, done = false;
        function add(l) { var c = 0; l.forEach(function (x) { var k = x.t || x.u; if (seen[k]) return; seen[k] = 1; c++; g.appendChild(make(x)); }); return c; }
        add(list); n += list.length; frame([g, end]);
        new IntersectionObserver(function (e) {
          if (!e[0].isIntersecting || busy || done) return; busy = true;
          more(n).then(function (l) { n += 35; if (!add(l)) done = true; }).catch(function () { done = true; }).then(function () { busy = false; });
        }, { rootMargin: '900px' }).observe(end);
      }
      function ask(u, read) { return fetch(u, { credentials: 'same-origin' }).then(function (r) { if (!r.ok) throw 0; return r.text(); }).then(function (t) { return read(new DOMParser().parseFromString(t, 'text/html')); }); }
      function moreImg(n) { return ask('/images/async?q=' + encodeURIComponent(Q) + '&mmasync=1&first=' + n + '&count=35', images); }
      function moreMov(n) { return ask('/videos/asyncv2?q=' + encodeURIComponent(Q) + '&async=content&first=' + n + '&count=35', videos); }
      function film(v) {
        var i = v.t ? h('img', { src: v.t, alt: '', loading: 'lazy' }) : null; if (i) i.addEventListener('error', function () { i.remove(); });
        return h('a', { 'class': 'v', href: v.u }, h('i', null, i, v.d ? h('em', { text: v.d }) : null), h('b', { text: v.n }), h('small', { text: v.s || host(v.u) }));
      }

      //HOME//

      // ---- 進めかた ----
      if (plain) { addEventListener('DOMContentLoaded', pill); return; }
      cover(true);
      // Bing は、自分の検索らんを隠すために、開いた直後のページを少し下へ送る。人が触るまでは、いちばん上に置いておく
      (function () {
        var nav = performance.getEntriesByType('navigation')[0], back = nav && nav.type === 'back_forward', touched = false;
        function top() { if (!touched && !given && scrollY > 0 && (!back || scrollY < 200)) scrollTo(0, 0); }
        ['touchstart', 'wheel', 'keydown'].forEach(function (n) { addEventListener(n, function () { touched = true; }, { capture: true, passive: true, once: true }); });
        addEventListener('scroll', top, { passive: true }); addEventListener('load', top);
      })();
      function attempt(last) {
        if (given || !document.body) return false;
        document.body.inert = true;
        try {
          if (KIND === 'home') { if (!shown) home(); shown = '1'; return true; }
          if (KIND === 'all') {
            var o = results(), key = JSON.stringify(o);
            if (!o.r.length || key === shown) return !!shown;
            if (shown && (scrollY > 40 || M.querySelector('.o,[aria-expanded=true]') || M.classList.contains('mn'))) return true;
            all(o); shown = key; return true;
          }
          if (shown) return true;
          var l = KIND === 'img' ? images(document) : videos(document);
          if (l.length >= 4) { shown = '1'; grid(l, KIND === 'img' ? function (x) { return shot(x); } : film, KIND === 'img' ? 'g' : '', KIND === 'img' ? moreImg : moreMov); return true; }
          if (last) { shown = 'wait'; (KIND === 'img' ? moreImg : moreMov)(1).then(function (l) { if (l.length < 4) throw 0; shown = ''; grid(l, KIND === 'img' ? function (x) { return shot(x); } : film, KIND === 'img' ? 'g' : '', KIND === 'img' ? moreImg : moreMov); shown = '1'; }).catch(original); return true; }
        } catch (e) { original(); return true; }
        return !!shown;
      }
      function ready() {
        attempt(false);
        setTimeout(function () { attempt(false); }, 900);
        setTimeout(function () { if (!attempt(true) && !given) original(); }, 2200);
      }
      if (document.readyState === 'loading') addEventListener('DOMContentLoaded', ready); else ready();
      // 何があっても、まっ白のまま待たせない
      setTimeout(function () { if (!shown && !given) original(); }, 9000);
    })();
    """#
}

/// Microsoft などのログインのページ。広告を消すしくみや、ほかのアプリへの切り替えで邪魔をしない
enum SignInPages {
    static let hosts: Set<String> = ["login.live.com", "account.live.com", "login.microsoftonline.com", "login.microsoft.com", "account.microsoft.com", "signup.live.com"]
    static func contains(_ host: String?) -> Bool { host.map { hosts.contains($0.lowercased()) } ?? false }
}
