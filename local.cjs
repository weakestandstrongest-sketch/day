const { chromium } = require('playwright'), fs = require('fs');
(async () => {
  const b = await chromium.launch(), c = await b.newContext(), p = await c.newPage(); p.on('pageerror', e => console.log('PAGEERR', e.message));
  await p.route('**/*', r => r.fulfill({ contentType: 'text/html', body: '<!doctype html><script>var ytcfg={d:function(){return this.x||(this.x={})},set:function(a){Object.assign(this.d(),a)},get:function(k){return this.d()[k]}};ytcfg.set({WEB_PLAYER_CONTEXT_CONFIGS:{A:{serializedExperimentFlags:"a=1&uniplayer_block_pip=true&html5_block_pip_non_mse=true&html5_block_pip_safari_delay=100&b=true"}}});</script><video></video>' }));
  // Safari にしかない部分の代わり
  await p.addInitScript(() => { const H = HTMLVideoElement.prototype; window.__real = new WeakMap(); Object.defineProperty(H, 'webkitPresentationMode', { configurable: true, get() { return __real.get(this) || 'inline'; } }); H.webkitSetPresentationMode = function (m) { __real.set(this, m); this.dispatchEvent(new Event('webkitpresentationmodechanged')); }; window.__set = H.webkitSetPresentationMode; window.__n = { pause: 0, play: 0 }; HTMLMediaElement.prototype.pause = function () { __n.pause++; }; HTMLMediaElement.prototype.play = function () { __n.play++; return Promise.resolve(); }; });
  await p.addInitScript(fs.readFileSync('pip.js', 'utf8'));
  await p.goto('https://m.youtube.com/watch');
  console.log(JSON.stringify(await p.evaluate(async () => {
    const v = document.querySelector('video'), o = {}, w = t => new Promise(r => setTimeout(r, t)); let seen = 0; v.addEventListener('webkitpresentationmodechanged', () => seen++);
    v.dispatchEvent(new Event('play')); o.flags = ytcfg.get('WEB_PLAYER_CONTEXT_CONFIGS').A.serializedExperimentFlags;
    v.pause(); o.normalPause = __n.pause; __set.call(v, 'picture-in-picture'); o.pageSees = v.webkitPresentationMode; v.pause(); v.webkitSetPresentationMode('inline'); o.still = __real.get(v); o.blocked = __n.pause === 1; o.eventSeen = seen; v.disablePictureInPicture = true; v.setAttribute('disablepictureinpicture', ''); o.attr = v.hasAttribute('disablepictureinpicture'); v.setAttribute('x', '1'); o.other = v.getAttribute('x');
    await w(3200); o.revived = __n.play; v.pause(); o.laterPauseWorks = __n.pause === 2; __set.call(v, 'inline'); o.back = v.webkitPresentationMode; return o;
  })));
  await b.close();
})();
