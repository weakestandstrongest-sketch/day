import Foundation

/// リーダーで読むための、ページから取り出した本文
struct ReaderArticle: Decodable, Identifiable {
    struct Block: Decodable {
        /// h（見出し）・p・li・quote・pre・img
        let t: String
        let v: String
    }
    let title: String
    let byline: String
    let host: String
    let blocks: [Block]
    var id: String { host + title }

    static func load(from tab: BrowserTab) async -> ReaderArticle? {
        guard let json = try? await tab.runJS(script), let article = try? JSONDecoder().decode(ReaderArticle.self, from: Data(json.utf8)),
              article.blocks.reduce(0, { $0 + $1.v.count }) > 120 else { return nil }
        return article
    }

    /// 本文のいちばん多い箱を選び、上から順に取り出す
    private static let script = #"""
    var clean = function (s) { return String(s || '').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim(); };
    var BAD = 'nav, aside, footer, form, script, style, noscript, button, [role=navigation], [aria-hidden=true], .comments, #comments, [class*=share], [class*=related], [class*=recommend], [class*=breadcrumb]';
    var bad = function (el) { return !!el.closest(BAD); };
    var score = function (el) {
      var n = 0; el.querySelectorAll('p, li, blockquote, h2, h3').forEach(function (p) { if (!bad(p)) { var t = clean(p.innerText); if (t.length > 20) n += t.length; } });
      var links = 0; el.querySelectorAll('a').forEach(function (a) { links += (a.innerText || '').length; });
      return n - links * 0.7;
    };
    var root = null, best = 0;
    var list = Array.from(document.querySelectorAll('article, main, [role=main], [itemprop=articleBody], section, div')).slice(0, 3000);
    list.forEach(function (el) {
      var direct = 0; for (var c = el.firstElementChild; c; c = c.nextElementSibling) if (/^(P|H2|H3|UL|OL|BLOCKQUOTE|FIGURE)$/.test(c.tagName)) direct++;
      if (!direct && !/^(ARTICLE|MAIN)$/.test(el.tagName)) return;
      var s = score(el) * (el.tagName === 'ARTICLE' ? 1.25 : 1); if (s > best * 1.05) { best = s; root = el; }
    });
    root = root || document.body;
    var out = [], seen = {}, total = 0;
    var push = function (t, v) { if (!v || seen[t + v] || total > 200000) return; seen[t + v] = 1; total += v.length; out.push({ t: t, v: v }); };
    var walk = function (el) {
      for (var n = el.firstChild; n; n = n.nextSibling) {
        if (n.nodeType === 3) { var raw = clean(n.nodeValue); if (raw.length > 30) push('p', raw); continue; }
        if (n.nodeType !== 1 || n.matches(BAD)) continue;
        var cs = getComputedStyle(n); if (cs.display === 'none' || cs.visibility === 'hidden') continue;
        var tag = n.tagName;
        if (/^H[1-6]$/.test(tag)) push('h', clean(n.innerText));
        else if (tag === 'IMG') { var r = n.getBoundingClientRect(), src = n.currentSrc || n.src; if (r.width > 160 && r.height > 90 && /^https:/.test(src)) push('img', src); }
        else if (tag === 'PRE') push('pre', n.innerText);
        else if (tag === 'BLOCKQUOTE') push('quote', clean(n.innerText));
        else if (tag === 'LI') push('li', clean(n.innerText));
        else if (tag === 'P' || tag === 'FIGCAPTION') { n.querySelectorAll('img').forEach(function (i) { if (i.width > 160 && /^https:/.test(i.currentSrc || i.src)) push('img', i.currentSrc || i.src); }); push('p', clean(n.innerText)); }
        else walk(n);
      }
    };
    walk(root);
    var h1 = document.querySelector('h1'), og = document.querySelector('meta[property="og:title"]');
    var title = clean((og && og.content) || (h1 && h1.innerText) || document.title);
    if (out[0] && out[0].t === 'h' && title.indexOf(out[0].v) >= 0) out.shift();
    var by = document.querySelector('[rel=author], [itemprop=author], .byline, .author');
    return JSON.stringify({ title: title, byline: by ? clean(by.innerText).slice(0, 80) : '', host: location.hostname.replace(/^www\./, ''), blocks: out });
    """#
}
