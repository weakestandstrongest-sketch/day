const { webkit, devices } = require('playwright');
(async () => {
  const b = await webkit.launch(), c = await b.newContext({ ...devices['iPhone 15'], locale: 'ja-JP' }), p = await c.newPage();
  await p.goto('https://m.youtube.com/', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(6000);
  for (const id of ['TD7rfiDvTy0', 'FM1Vsa8A9kE']) {
    const l = await p.evaluate(async id => { const j = await (await fetch('/youtubei/v1/next?key=' + ytcfg.get('INNERTUBE_API_KEY'), { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ context: ytcfg.get('INNERTUBE_CONTEXT'), videoId: id }) })).json(), out = [];
      (function go(o, path) { if (!o || typeof o !== 'object') return; for (const k in o) { const q = path + '.' + k; if (/subscribed|subscriptionState|subscribeButton|isSubscribed/i.test(k)) out.push(q.slice(-230) + ' = ' + JSON.stringify(o[k]).slice(0, 160)); if (k === 'likeStatus') out.push(q.slice(-160) + ' = ' + JSON.stringify(o[k])); go(o[k], q); } })(j, ''); return out.slice(0, 40); }, id);
    l.forEach(x => console.log('INFO', id, x));
  }
  await b.close();
})();
