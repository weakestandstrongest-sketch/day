/* レコード店：箱に立てかけたジャケットを、手前へ・奥へめくってえらぶ。まんなかを押すと、盤がのぞいて回りだす */
(() => {
buildCard($('#card')); const box = $('#box'), stage = $('#stage'); const TAG = 25, cells = new Map();
let W, H, s = 280, pos = 0, vel = 0, goal = null, drag = null, raf = 0, last = 0, out = 0, ang = 0, lastTick = 0, shownWas = '', settled = true;
const idx = id => S.albums.findIndex(a => a.id === id), top_ = () => Math.max(0, S.albums.length - 1);
function layout() {
  W = innerWidth; H = innerHeight; const wide = W > H, c = $('#card'), head = S.head || 60, foot = S.foot || 0;
  if (wide) { s = Math.min(H * .56, W * .36); stage.style.cssText = `top:0;height:${H}px;right:42%;left:0`; c.style.cssText = `right:90px;width:${W * .36}px;top:50%;transform:translateY(-50%)`; box.style.top = H * .8 + 'px'; }
  else { const area = H - foot - 172 - head; s = Math.min(W * .68, area * .53); stage.style.cssText = `top:${head}px;height:${area}px;left:0;right:0`; c.style.cssText = `left:32px;right:32px;bottom:${foot + 4}px`; box.style.top = Math.min(area - s * .34, area * .5 + s * .62) + 'px'; }
  $('#fade').style.height = wide ? 0 : foot + 250 + 'px'; stage.style.perspective = s * 4.2 + 'px'; box.style.transform = 'rotateX(-20deg)'; for (const c of cells.values()) c.el.remove(); cells.clear(); draw();
}
const lum = c => (c[0] * .3 + c[1] * .59 + c[2] * .11) / 255;
function dress(c, id) { const a = album(id), k = colorOf(id), art = arts.get(id); c.el.style.setProperty('--c', `rgb(${k})`); c.el.style.setProperty('--i', lum(k) > .55 ? '#141416' : '#fff'); for (const x of c.el.querySelectorAll('.tag')) { x.firstChild.textContent = a.title; x.lastChild.textContent = a.by; } if (art) { c.im.style.backgroundImage = `url(${art.url})`; c.lb.style.backgroundImage = `url(${art.url})`; } }
function cell(id) {
  let c = cells.get(id); if (c) return c; const el = document.createElement('div'); el.className = 'lp'; const h = s + TAG; el.style.cssText = `width:${s}px;height:${h}px;margin-left:${-s / 2}px;margin-top:${-h}px`;
  el.innerHTML = `<div class="dc" style="width:${s * .95}px;left:${s * .025}px;bottom:${s * .025}px"><u></u></div><div class="f"><div class="im" style="height:${s}px"></div><div class="tag"><span></span><em></em></div></div><div class="b"><div class="tag"><span></span><em></em></div></div>`;
  c = { el, im: el.querySelector('.im'), lb: el.querySelector('u'), dc: el.querySelector('.dc') }; cells.set(id, c); box.append(el); dress(c, id); return c;
}
const ease = x => x * x * (3 - 2 * x);
function draw() {
  const lo = Math.max(0, Math.floor(pos) - 4), hi = Math.min(top_(), Math.ceil(pos) + 7), live = new Set(), ask = [];
  for (let i = lo; i <= hi && S.albums.length; i++) {
    const id = S.albums[i].id, d = i - pos, c = cell(id); live.add(id); ask.push(id); let rx, z, dim;
    if (d >= 0) { const e = Math.min(1, d); rx = mix(17, 13, e); z = -(e * s * .27 + Math.max(0, d - 1) * s * .2); dim = Math.min(.7, d * .12); } // 奥：少しずつ後ろに立っている
    else { const e = ease(Math.min(1, -d)); rx = mix(17, -96, e); z = e * s * .06 + Math.max(0, -d - 1) * s * .045; dim = .3 * e + Math.min(.4, Math.max(0, -d - 1) * .2); }
    c.el.style.transform = `translate3d(0,${d < 0 ? Math.max(0, -d - 1) * 5 : 0}px,${z}px) rotateX(${rx}deg)`; c.el.style.setProperty('--d', dim.toFixed(3)); c.el.style.opacity = d > 6 ? 7 - d : d < -3 ? 4 + d : 1;
    const near = Math.abs(d) < .5 && id === S.shown ? out : 0; c.dc.style.visibility = near > .01 ? 'visible' : 'hidden'; if (near > .01) c.dc.style.transform = `translateX(${near * s * .2}px) translateZ(-1px) rotate(${ang}deg)`;
  }
  for (const [id, c] of cells) if (!live.has(id)) { c.el.remove(); cells.delete(id); } need(ask);
  const m = S.albums[Math.round(clamp(pos, 0, top_()))]; if (m) $('#bg').style.backgroundColor = `rgb(${colorOf(m.id)})`;
}
function frame(t) {
  raf = 0; if (!S.run || document.hidden) return; const dt = Math.min(.04, (t - last) / 1000 || .016); last = t; let busy = !!drag;
  if (!drag && goal !== null) { const w = 13, x = pos - goal, a = -w * w * x - 2 * w * .92 * vel; vel += a * dt; pos += vel * dt; if (Math.abs(pos - goal) < .001 && Math.abs(vel) < .01) { pos = goal; vel = 0; goal = null; } else busy = true; }
  const n = Math.round(clamp(pos, 0, top_())); if (n !== lastTick) { lastTick = n; if (!settled) tell('tick'); }
  if (!drag && !settled && goal === null) { settled = true; const a = S.albums[n]; if (a && a.id !== S.shown) { S.shown = shownWas = a.id; tell('open', { id: a.id }); card(); } }
  const to = S.on && S.mine && !drag && Math.abs(pos - idx(S.shown)) < .3 ? 1 : 0; out += (to - out) * (1 - Math.exp(-dt * 6)); if (Math.abs(to - out) > .004) busy = true; else out = to;
  if (S.spin && out && !S.still) { ang = (ang + dt * 200) % 360; busy = true; } draw(); time(); if (S.spin) busy = true; if (busy) go();
}
const go = () => { if (!raf && S.run && !document.hidden) { if (performance.now() - last > 100) last = performance.now(); raf = requestAnimationFrame(frame); } };
stage.addEventListener('pointerdown', e => { if (drag || !S.albums.length) return; stage.setPointerCapture(e.pointerId); drag = { id: e.pointerId, y0: e.clientY, x0: e.clientX, y: e.clientY, p: pos, v: 0, t: performance.now(), on: false }; vel = 0; goal = goal ?? null; go(); });
stage.addEventListener('pointermove', e => { if (!drag || e.pointerId !== drag.id) return; const t = performance.now(), dy = e.clientY - drag.y; if (!drag.on && Math.abs(e.clientY - drag.y0) < 8) return; if (!drag.on) { drag.on = true; settled = false; goal = null; drag.y = e.clientY; return; }
  const k = 1 / (s * .3); let to = pos + dy * k; if (to < 0 || to > top_()) to = pos + dy * k * .3; drag.v = mix(drag.v, dy * k / Math.max(.004, (t - drag.t) / 1000), .45); pos = clamp(to, -.6, top_() + .6); drag.y = e.clientY; drag.t = t; go(); });
const end = e => { if (!drag || e.pointerId !== drag.id) return; const d = drag; drag = null; go();
  if (d.on) { const v = performance.now() - d.t < 70 ? clamp(d.v, -26, 26) : 0; vel = v; goal = clamp(Math.round(pos + v * .16), 0, top_()); return; } if (e.type !== 'pointerup') { goal = Math.round(pos); return; }
  // 手前にあるものから順に、押した所に見えているものを探す
  const n = Math.round(clamp(pos, 0, top_())), order = [...cells.keys()].map(id => [idx(id), id]).filter(x => x[0] >= n).sort((a, b) => a[0] - b[0]).concat([...cells.keys()].map(id => [idx(id), id]).filter(x => x[0] < n).sort((a, b) => b[0] - a[0]));
  for (const [i, id] of order) { const r = cells.get(id).el.querySelector(i < n ? '.b' : '.f').getBoundingClientRect(); if (d.x0 < r.left || d.x0 > r.right || d.y0 < r.top || d.y0 > r.bottom) continue; if (i === n) { goal = i; tell('disc'); } else { settled = false; goal = i; } return; } goal = n; };
stage.addEventListener('pointerup', end); stage.addEventListener('pointercancel', end);
rec.hooks.set = o => {
  if (o.albums) { const have = new Set(S.albums.map(a => a.id)); for (const [id, c] of cells) if (have.has(id)) dress(c, id); else { c.el.remove(); cells.delete(id); } }
  if (o.head !== undefined || o.foot !== undefined) layout();
  if (o.albums || (o.shown !== undefined && o.shown !== shownWas)) { const i = idx(S.shown), jump = !shownWas || o.albums; if (i >= 0 && !drag && settled) { if (jump && Math.abs(i - pos) > 0 && (!shownWas || o.shown === shownWas)) { pos = i; lastTick = i; goal = null; } else goal = i; } shownWas = S.shown; } go(); };
rec.hooks.art = id => { const c = cells.get(id); if (c) dress(c, id); go(); };
rec.state = () => ({ pos, goal, out, shown: S.shown, n: S.albums.length });
addEventListener('resize', () => { layout(); go(); }); document.addEventListener('visibilitychange', go); layout(); card(); tell('ready');
})();
