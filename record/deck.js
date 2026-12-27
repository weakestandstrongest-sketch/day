/* レコードの見た目「机のプレーヤー」「レコード店」が共有する部分：アプリとのやりとり、ジャケットの絵、曲名とボタンの札。
   アプリから：rec.set({ albums, shown, name, by, on, mine, wait, spin, t, dur, run, still, foot, head, … }) ・ rec.art(id, dataURL)
   アプリへ：open・disc・drop（針を下ろした）・rest（針を戻した）・prev・next・seek・tick・need・ready */
const S = { albums: [], shown: '', name: '', by: '', on: false, mine: false, wait: false, spin: false, t: 0, dur: 0, run: true, still: false, foot: 90, head: 60 };
const tell = (k, o) => { try { webkit.messageHandlers.record.postMessage(Object.assign({ k }, o)); } catch (e) { (window.__sent ||= []).push(Object.assign({ k }, o)); } };
const $ = s => document.querySelector(s), mix = (a, b, k) => a + (b - a) * k, clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const arts = new Map(); // id → { img, url, col }
let tAt = performance.now(); const now = () => Math.min(S.dur || 1e9, S.t + (S.spin ? (performance.now() - tAt) / 1000 : 0));
const played = () => S.dur > 0 ? clamp(now() / S.dur, 0, 1) : 0;
const album = id => S.albums.find(a => a.id === id), clock = s => { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
const hashOf = s => { let h = 2166136261; for (const c of s) h = Math.imul(h ^ c.codePointAt(0), 16777619); return h >>> 0; };
function colorOf(id) { const a = arts.get(id); if (a && a.col) return a.col; const h = hashOf(id) % 360, f = n => { const q = (n + h / 30) % 12; return Math.round(255 * (.27 - .1 * Math.max(-1, Math.min(q - 3, 9 - q, 1)))); }; return [f(0), f(8), f(4)]; }
function pick(img) { // いちばん広い色（あざやかな色を少しひいきする）
  const c = document.createElement('canvas'); c.width = c.height = 24; const g = c.getContext('2d'); g.drawImage(img, 0, 0, 24, 24); const d = g.getImageData(0, 0, 24, 24).data, m = new Map(); let best = null;
  for (let i = 0; i < d.length; i += 4) { const k = (d[i] >> 5) << 6 | (d[i + 1] >> 5) << 3 | d[i + 2] >> 5, w = .4 + (Math.max(d[i], d[i + 1], d[i + 2]) - Math.min(d[i], d[i + 1], d[i + 2])) / 255; let e = m.get(k); if (!e) m.set(k, e = [0, 0, 0, 0]); e[0] += d[i] * w; e[1] += d[i + 1] * w; e[2] += d[i + 2] * w; e[3] += w; if (!best || e[3] > best[3]) best = e; }
  return best.slice(0, 3).map(x => x / best[3] | 0);
}
const asked = new Set(); function need(ids) { const n = ids.filter(i => i && !asked.has(i)); n.forEach(i => asked.add(i)); if (n.length) tell('need', { ids: n }); }

// ---- 曲名・時間・ボタン
const ICON = { prev: 'M6 5h2.4v14H6zM20 5.6v12.8a.8.8 0 0 1-1.25.66L9.4 12.7a.85.85 0 0 1 0-1.4l9.35-6.36A.8.8 0 0 1 20 5.6z', next: 'M15.6 5H18v14h-2.4zM4 5.6v12.8a.8.8 0 0 0 1.25.66l9.35-6.36a.85.85 0 0 0 0-1.4L5.25 4.94A.8.8 0 0 0 4 5.6z', play: 'M7 4.9v14.2a.9.9 0 0 0 1.38.76l11-7.1a.9.9 0 0 0 0-1.52l-11-7.1A.9.9 0 0 0 7 4.9z', pause: 'M7 4.5h3.4v15H7zM13.6 4.5H17v15h-3.4z' };
const svg = k => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${ICON[k]}"/></svg>`;
function buildCard(el) {
  el.innerHTML = `<div class="nm" id="nm"></div><div class="by" id="by"></div><div class="bar" id="bar" role="slider" aria-label="再生位置" tabindex="0"><i id="t0">0:00</i><span id="tr"><b id="fl"></b></span><i id="t1">0:00</i></div>
<div class="bt"><button id="prev" aria-label="前の曲">${svg('prev')}</button><button id="play" aria-label="再生">${svg('play')}</button><button id="next" aria-label="次の曲">${svg('next')}</button></div>`;
  $('#prev').onclick = () => tell('prev'); $('#next').onclick = () => tell('next'); $('#play').onclick = () => tell('disc');
  const bar = $('#bar'); let hold = false; const at = e => { const r = $('#tr').getBoundingClientRect(); return clamp((e.clientX - r.left) / r.width, 0, 1); };
  bar.onpointerdown = e => { if (!S.mine || !S.dur) return; hold = true; bar.setPointerCapture(e.pointerId); bar.classList.add('on'); S.hand = at(e); time(); };
  bar.onpointermove = e => { if (hold) { S.hand = at(e); time(); } };
  bar.onpointerup = bar.onpointercancel = e => { if (!hold) return; hold = false; bar.classList.remove('on'); if (e.type === 'pointerup') { tell('seek', { f: S.hand }); S.t = S.hand * S.dur; tAt = performance.now(); } S.hand = null; time(); };
  bar.onkeydown = e => { const d = e.key === 'ArrowRight' ? 10 : e.key === 'ArrowLeft' ? -10 : 0; if (d && S.mine && S.dur) tell('seek', { f: clamp((now() + d) / S.dur, 0, 1) }); };
}
let cardKey = ''; function card() {
  const a = album(S.shown), nm = S.mine ? S.name : a ? a.title : '', by = S.mine ? S.by : a ? a.by : '', k = [nm, by, S.on, S.mine, S.wait].join('|'); if (k === cardKey) return; cardKey = k;
  $('#nm').textContent = nm || ' '; $('#by').textContent = by || ' '; const p = $('#play'); p.innerHTML = svg(S.on ? 'pause' : 'play'); p.setAttribute('aria-label', S.on ? '一時停止' : S.mine ? '再生' : 'このレコードをかける'); p.classList.toggle('wait', S.wait && S.on);
  $('#prev').disabled = $('#next').disabled = !S.mine; $('#bar').classList.toggle('off', !S.mine); time();
}
let timeKey = ''; function time() { const f = S.hand ?? (S.mine ? played() : 0), t = f * (S.mine ? S.dur : 0), k = Math.floor(t) + '|' + f.toFixed(3) + S.dur; if (k === timeKey) return; timeKey = k; $('#fl').style.transform = `scaleX(${f})`; $('#tr').style.setProperty('--f', f); $('#t0').textContent = clock(t); $('#t1').textContent = '-' + clock((S.mine ? S.dur : 0) - t); $('#bar').setAttribute('aria-valuetext', clock(t)); }

window.rec = { hooks: { set() {}, art() {} },
  set(o) { if ('t' in o) tAt = performance.now(); Object.assign(S, o); card(); this.hooks.set(o); },
  art(id, src) { const im = new Image(); im.onload = () => { arts.set(id, { img: im, url: src, col: pick(im) }); this.hooks.art(id); }; im.src = src; } };

addEventListener('error',e=>tell('err',{m:e.message+' '+e.lineno}));let _f=0;(function f(){_f++;requestAnimationFrame(f)})();setInterval(()=>tell('beat',{m:_f+' vis='+document.visibilityState+' '+innerWidth+'x'+innerHeight}),4000);
