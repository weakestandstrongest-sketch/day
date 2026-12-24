const { webkit, devices } = require('playwright'), fs = require('fs');
(async () => {
  const b = await webkit.launch();
  await Promise.all([false, true].map(async on => {
    const c = await b.newContext({ ...devices['iPhone 15'], locale: 'ja-JP' }), p = await c.newPage(), errs = []; p.on('pageerror', e => errs.push(e.message.slice(0, 120)));
    if (on) await p.addInitScript(fs.readFileSync('pip.js', 'utf8'));
    await p.goto('https://m.youtube.com/watch?v=FM1Vsa8A9kE', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(9000);
    console.log('INFO fix=' + on, JSON.stringify(await p.evaluate(() => { const w = decodeURIComponent(JSON.stringify(ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS') || {})), m = document.getElementById('movie_player'), v = document.querySelector('video'); return { flags: [...new Set(w.match(/[a-z0-9_]*(?:block_pip|picture_blocking|background_play)[a-z0-9_]*=[^&"]*/g) || [])], player: !!(m && m.loadVideoById), video: !!v, inPage: /webkitPresentationMode/.test('' + Object.getOwnPropertyDescriptor(HTMLVideoElement.prototype, 'webkitPresentationMode')), mode: v && v.webkitPresentationMode, title: document.title.slice(0, 30), related: document.querySelectorAll('ytm-video-with-context-renderer').length }; })), 'errors', errs.length, errs.slice(0, 3));
  }));
  await b.close();
})();
