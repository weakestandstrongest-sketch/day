(async () => {
  const t = await (await fetch('https://m.youtube.com/s/player/e03ac44d/player-plasma-es6-tcl-ja_JP.vflset/base.js')).text(); console.log('INFO len', t.length);
  // 文字の表（{ 区切り）と、その名前・番号
  const i0 = t.indexOf('webkitpresentationmodechanged{'), m = [...t.slice(0, i0).matchAll(/([\w$]+)=(["'`])/g)].pop(), q = m[2], s0 = m.index + m[0].length, e0 = t.indexOf(q + '.split("{")', s0); const tbl = t.slice(s0, e0 > 0 ? e0 : t.indexOf(q + '.split', s0)).split('{'), T = m[1];
  console.log('INFO table', T, tbl.length); const esc = T.replace(/\$/g, '\\$');
  const dec = s => s.replace(new RegExp('(?<![\\w$])' + esc + '\\[(\\d+)\\]', 'g'), (_, n) => JSON.stringify(tbl[n]));
  const at = new Set(); const show = (i, why, a = 500, b = 900) => { for (const x of at) if (Math.abs(x - i) < 500) return; at.add(i); console.log('INFO [' + why + '] ' + dec(t.slice(Math.max(0, i - a), i + b)).replace(/\s+/g, ' ')); };
  for (const k of ['uniplayer_block_pip', 'html5_block_pip_non_mse', 'html5_block_pip_with_events', 'html5_block_pip_safari_delay', 'html5_prevent_mobile_background_play', 'webkitpresentationmodechanged', 'enterpictureinpicture', 'leavepictureinpicture', 'webkitPresentationMode', 'disablePictureInPicture']) {
    const n = tbl.findIndex(x => x === k || x.startsWith(k)); if (n >= 0) for (const r of t.matchAll(new RegExp('(?<![\\w$])' + esc + '\\[' + n + '\\]', 'g'))) show(r.index, k + '#');
    for (const r of t.matchAll(new RegExp('"' + k, 'g'))) show(r.index, k);
  }
})();
