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
  await go('home', 'browse', { browseId: 'FEwhat_to_watch' });
  const s = await go('search', 'search', { query: '野球' });
  const id = (JSON.stringify(s).match(/"videoId":"([\w-]{11})"/) || [])[1];
  await go('next', 'next', { videoId: id });
  const ch = (JSON.stringify(s).match(/"browseId":"(UC[\w-]+)"/) || [])[1];
  await go('channel', 'browse', { browseId: ch, params: 'EgZ2aWRlb3PyBgQKAjoA' });
  const r = await go('reel', 'reel/reel_item_watch', { inputType: 'REEL_WATCH_INPUT_TYPE_SEEDLESS', params: 'CA8%3D', disablePlayerResponse: true });
  const seq = r && (r.sequenceContinuation || (JSON.stringify(r).match(/"sequenceParams":"([^"]+)"/) || [])[1]);
  if (seq) { const q = await go('seq', 'reel/reel_watch_sequence', { sequenceParams: seq }); const vid = (JSON.stringify(q).match(/"videoId":"([\w-]{11})"/) || [])[1]; if (vid) await go('reelone', 'reel/reel_item_watch', { playerRequest: { videoId: vid }, params: 'CAYwAg%3D%3D', disablePlayerResponse: true }); }
  await p.goto('https://m.youtube.com/watch?v=' + id, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(6000);
  console.log('INFO watch', p.url(), JSON.stringify(await p.evaluate(() => { const m = document.getElementById('movie_player'), v = document.querySelector('video'); return { m: !!m, load: !!(m && m.loadVideoById), fns: m ? Object.keys(m).filter(k => /uality|cue|load/.test(k)) : [], v: !!v, st: m && m.getPlayerResponse && (m.getPlayerResponse() || {}).playabilityStatus && m.getPlayerResponse().playabilityStatus.status }; })));
  await b.close();
})();
