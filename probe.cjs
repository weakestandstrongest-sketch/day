(async () => {
  const t = await (await fetch('https://m.youtube.com/s/player/e03ac44d/player-plasma-es6-tcl-ja_JP.vflset/base.js')).text(); console.log('INFO len', t.length);
  // 文字の表（{ 区切り）と、その名前・番号
  const i0 = t.indexOf('webkitpresentationmodechanged{'), m = [...t.slice(0, i0).matchAll(/([\w$]+)=(["'`])/g)].pop(), q = m[2], s0 = m.index + m[0].length, e0 = t.indexOf(q + '.split("{")', s0); const tbl = t.slice(s0, e0 > 0 ? e0 : t.indexOf(q + '.split', s0)).split('{'), T = m[1];
  console.log('INFO table', T, tbl.length); const esc = T.replace(/\$/g, '\\$');
  const dec = s => s.replace(new RegExp('(?<![\\w$])' + esc + '\\[(\\d+)\\]', 'g'), (_, n) => JSON.stringify(tbl[n]));
  const at = new Set(); const show = (i, why, a = 500, b = 900) => { for (const x of at) if (Math.abs(x - i) < 500) return; at.add(i); console.log('INFO [' + why + '] ' + dec(t.slice(Math.max(0, i - a), i + b)).replace(/\s+/g, ' ')); };
  const pat = [/\.(?:Sm|Um|ln|hp|ip)\b(?=[&|)?])/g, /\.Fb\b(?=[&|)?])/g, /webkitPresentationMode|pictureInPictureElement/g];
  for (const r0 of pat) for (const r of t.matchAll(r0)) show(r.index, r[0] + '@' + r.index, 420, 620);
  tbl.forEach((x, n) => { if (/icture|resentation|pip/i.test(x)) { let c = 0; for (const r of t.matchAll(new RegExp('(?<![\\w$])' + esc + '\\[' + n + '\\]', 'g'))) { c++; show(r.index, 'T:' + x, 420, 620); } console.log('INFO word', n, x, c); } });
})();
