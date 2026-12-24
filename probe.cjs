const { webkit, devices } = require('playwright'), zlib = require('zlib');
function out(n, o) { const s = zlib.gzipSync(JSON.stringify(o)).toString('base64'); console.log('JSONBEGIN ' + n); for (let i = 0; i < s.length; i += 4000) console.log('JSONDATA ' + s.slice(i, i + 4000)); console.log('JSONEND'); }
(async () => {
  const b = await webkit.launch(), c = await b.newContext({ ...devices['iPhone 15'], locale: 'ja-JP' }), p = await c.newPage();
  await p.goto('https://m.youtube.com/', { waitUntil: 'domcontentloaded' });
  for (let i = 0; i < 40; i++) { await p.waitForTimeout(500); if (await p.evaluate(() => !!(window.ytcfg && ytcfg.get && ytcfg.get('INNERTUBE_CONTEXT'))).catch(() => false)) break; }
  console.log('INFO', p.url(), await p.title());
  console.log('INFO', JSON.stringify(await p.evaluate(() => ({ c: ytcfg.get('INNERTUBE_CONTEXT').client.clientName, v: ytcfg.get('INNERTUBE_CONTEXT').client.clientVersion, gl: ytcfg.get('INNERTUBE_CONTEXT').client.gl, li: ytcfg.get('LOGGED_IN'), mp: !!document.getElementById('movie_player') }))));
  const call = (path, body) => p.evaluate(async ([path, body]) => { const ctx = JSON.parse(JSON.stringify(ytcfg.get('INNERTUBE_CONTEXT'))); ctx.client.hl = 'ja'; ctx.client.gl = 'JP'; const h = { 'Content-Type': 'application/json' }; if (ytcfg.get('VISITOR_DATA')) h['X-Goog-Visitor-Id'] = ytcfg.get('VISITOR_DATA'); const r = await fetch('/youtubei/v1/' + path + '?prettyPrint=false', { method: 'POST', headers: h, body: JSON.stringify(Object.assign({ context: ctx }, body)) }); const t = await r.text(); try { return Object.assign({ __s: r.status }, JSON.parse(t)); } catch (e) { return { __s: r.status, t: t.slice(0, 300) }; } }, [path, body]);
  const go = async (n, path, body) => { try { const j = await call(path, body); delete j.responseContext; delete j.frameworkUpdates; console.log('INFO', n, j.__s, Object.keys(j).join(',')); out(n, j); return j; } catch (e) { console.log('INFO', n, 'ERR', String(e).slice(0, 200)); } };
  const T0 = Date.now(), fs = require('fs'); const inject = async () => { await p.evaluate(fs.readFileSync('mu.js', 'utf8')); await p.evaluate(fs.readFileSync('wa.js', 'utf8')); };
  await inject();
  const W = async (n, js) => { try { const r = JSON.parse(await p.evaluate('(async()=>' + js + ')()')); out(n, r); console.log('INFO', n, r.items && r.items.length, JSON.stringify(r).slice(0, 420)); return r; } catch (e) { console.log('INFO', n, 'ERR', String(e).slice(0, 300)); } };
  const s = await W('wsearch', "__wa.search('野球')"); await W('wmore', '__wa.more("search",' + JSON.stringify(s.cont) + ')');
  const d = await W('wwatch', '__wa.watch("' + s.items[0].id + '")'); await W('wcomments', '__wa.comments(' + JSON.stringify(d.comments) + ')'); await W('wrelated', '__wa.more("next",' + JSON.stringify(d.cont) + ')');
  const h = await W('wshorts', '__wa.shorts("")'); await W('wshorts2', '__wa.shorts(' + JSON.stringify(h.cont) + ')'); const o = await W('wshort', '__wa.short("' + h.items[1].id + '")'); await go('scom', 'browse', { continuation: o.comments }); await go('scom2', 'next', { continuation: o.comments });
  await go('shsearch', 'search', { query: 'ねこ ショート' });
  await p.goto('https://m.youtube.com/watch?v=' + s.items[0].id, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(9000);
  console.log('INFO q', JSON.stringify(await p.evaluate(() => { const m = document.getElementById('movie_player'), v = document.querySelector('#movie_player video'); return { st: m.getPlayerResponse().playabilityStatus.status, l: m.getAvailableQualityLevels(), t: v && v.currentTime, w: v && v.videoWidth }; }))));
  await p.goto('https://m.youtube.com/', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3000); await go('home2', 'browse', { browseId: 'FEwhat_to_watch' });
  await b.close();
})();
