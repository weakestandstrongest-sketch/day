const { webkit, devices } = require('playwright');
(async () => {
  const b = await webkit.launch(), c = await b.newContext({ ...devices['iPhone 15'], locale: 'ja-JP' }), p = await c.newPage(), seen = [];
  p.on('response', async r => { const u = r.url(); if (/\.js(\?|$)|\/js\/|kevlar|mweb|player/.test(u) && /javascript/.test(r.headers()['content-type'] || '')) { try { seen.push([u, await r.text()]); } catch (e) {} } });
  await p.goto('https://m.youtube.com/watch?v=FM1Vsa8A9kE', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(12000);
  for (const [u, t] of seen) {
    console.log('INFO', u.slice(0, 110), t.length); const done = [];
    for (const k of ['presentationmodechanged', 'enterpictureinpicture', 'leavepictureinpicture', 'webkitPresentationMode', 'webkitSetPresentationMode', 'pictureInPictureElement', 'autoPictureInPicture', 'disablePictureInPicture', 'background_playback', 'backgroundability', 'pagehide', '"freeze"'])
      for (let i = t.indexOf(k), n = 0; i >= 0 && n < 7; i = t.indexOf(k, i + 1)) { if (done.some(x => Math.abs(x - i) < 180)) continue; done.push(i); n++; console.log('INFO  [' + k + '] ' + t.slice(Math.max(0, i - 260), i + 260).replace(/\s+/g, ' ')); }
  }
  console.log('INFO flags', JSON.stringify(await p.evaluate(() => { const f = (window.ytcfg && ytcfg.get('EXPERIMENT_FLAGS')) || {}, w = JSON.stringify(ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS') || {}); return { f: Object.keys(f).filter(k => /pip|picture|background/i.test(k)).map(k => k + '=' + f[k]), w: (decodeURIComponent(w).match(/[a-z_0-9]*(?:pip|picture_in|background)[a-z_0-9]*=[^&"]*/gi) || []).slice(0, 40) }; })));
  await b.close();
})();
