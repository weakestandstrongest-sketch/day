// ドライブ：計算だけの部分（画面にも iPhone にも触らない）。向き：x＝西、z＝北、yaw＝(sin, cos)
export const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), lerp = (a, b, t) => a + (b - a) * t, wrapA = a => Math.atan2(Math.sin(a), Math.cos(a));
const R = 6378137, RAD = Math.PI / 180;
export const frameAt = (lat0, lng0) => { const k = R * Math.cos(lat0 * RAD) * RAD, m = R * RAD; return { lat0, lng0, to: (lat, lng) => ({ x: -(lng - lng0) * k, z: (lat - lat0) * m }), from: (x, z) => ({ lat: lat0 + z / m, lng: lng0 - x / k }) }; };
export const yawOf = course => wrapA(-course * RAD), courseOf = yaw => ((-yaw / RAD) % 360 + 360) % 360;
export const metres = (a, b) => { const p = (b.lat - a.lat) * RAD, q = (b.lng - a.lng) * RAD, h = Math.sin(p / 2) ** 2 + Math.cos(a.lat * RAD) * Math.cos(b.lat * RAD) * Math.sin(q / 2) ** 2; return 2 * R * Math.asin(Math.sqrt(h)); };

/** 折れ線の道すじ。s＝はじめからの距離（m） */
export class Path {
  constructor(pts) { this.p = pts.filter((q, i) => !i || Math.hypot(q.x - pts[i - 1].x, q.z - pts[i - 1].z) > .05); this.c = [0]; for (let i = 1; i < this.p.length; i++) this.c.push(this.c[i - 1] + Math.hypot(this.p[i].x - this.p[i - 1].x, this.p[i].z - this.p[i - 1].z)); this.len = this.c[this.c.length - 1] || 0; }
  seg(s) { let a = 0, b = Math.max(0, this.c.length - 2); while (a < b) { const m = (a + b + 1) >> 1; if (this.c[m] <= s) a = m; else b = m - 1; } return a; }
  at(s) { const n = this.p.length; if (n < 2) return { ...(this.p[0] || { x: 0, z: 0 }) }; s = clamp(s, 0, this.len); const i = this.seg(s), t = (s - this.c[i]) / (this.c[i + 1] - this.c[i]), a = this.p[i], b = this.p[i + 1]; return { x: lerp(a.x, b.x, t), z: lerp(a.z, b.z, t) }; }
  /** 小さなぎざぎざ（tol m まで）をならした道すじ。s（はじめからの距離）は元のまま使える */
  calm(tol = 2.6) { const p = this.p, n = p.length, on = new Uint8Array(n), st = [[0, n - 1]]; on[0] = on[n - 1] = 1; while (st.length) { const [a, b] = st.pop(); if (b - a < 2) continue; const vx = p[b].x - p[a].x, vz = p[b].z - p[a].z, L = vx * vx + vz * vz; let far = 0, m = 0; for (let i = a + 1; i < b; i++) { const t = L ? clamp(((p[i].x - p[a].x) * vx + (p[i].z - p[a].z) * vz) / L, 0, 1) : 0, d = Math.hypot(p[a].x + vx * t - p[i].x, p[a].z + vz * t - p[i].z); if (d > far) { far = d; m = i; } } if (far > tol) { on[m] = 1; st.push([a, m], [m, b]); } } const q = Object.create(Path.prototype); q.p = p.filter((_, i) => on[i]); q.c = this.c.filter((_, i) => on[i]); q.len = this.len; return q; }
  yaw(s, d = 1) { const a = this.at(s - d), b = this.at(s + d); return Math.atan2(b.x - a.x, b.z - a.z); }
  /** p にいちばん近いところ。from〜to（m）の範囲だけ見る。yaw があれば、逆向きの道は選びにくくする */
  near(p, from = 0, to = Infinity, yaw = null) { let best = { d: Infinity, s: 0, cost: Infinity }; for (let i = this.seg(clamp(from, 0, this.len)); i < this.p.length - 1 && this.c[i] <= to; i++) { const a = this.p[i], b = this.p[i + 1], vx = b.x - a.x, vz = b.z - a.z, L = vx * vx + vz * vz, t = clamp(((p.x - a.x) * vx + (p.z - a.z) * vz) / L, 0, 1), d = Math.hypot(a.x + vx * t - p.x, a.z + vz * t - p.z), cost = d + (yaw === null ? 0 : 30 * (1 - Math.cos(Math.atan2(vx, vz) - yaw)) / 2); if (cost < best.cost - 1e-6) best = { d, cost, s: this.c[i] + Math.sqrt(L) * t }; } return best; }
}

/** 曲がる向き：文があれば文から、なければ道の角度から */
export function turnKind(text, path, s) {
  const t = text || ''; if (/Uターン|U ターン|転回/.test(t)) return 'u'; if (/到着|目的地/.test(t)) return 'end';
  const m = t.match(/(左|右)折/); if (m) return (/斜め|やや/.test(t) ? 's' : '') + (m[1] === '左' ? 'l' : 'r'); // 「左車線を使って右折」など
  const e = t.match(/\b(?:turn|keep|bear|slight) (left|right)/i); if (e) return (/keep|bear|slight/i.test(e[0]) ? 's' : '') + (e[1][0].toLowerCase());
  const l = t.indexOf('左'), r = t.indexOf('右'); if (l >= 0 || r >= 0) { const left = r < 0 || l >= 0 && l < r; const soft = /斜め|やや|側の|車線/.test(t) || /方向/.test(t) && !(path && Math.abs(wrapA(path.yaw(s + 16, 5) - path.yaw(s - 16, 5))) > .9); return (soft ? 's' : '') + (left ? 'l' : 'r'); }
  if (/直進|道なり|通過|渡る|横断/.test(t)) return 'go'; if (!path) return ''; const a = wrapA(path.yaw(s + 16, 5) - path.yaw(s - 16, 5)); return Math.abs(a) < .35 ? 'go' : (Math.abs(a) < .9 ? 's' : '') + (a > 0 ? 'l' : 'r');
}
/** 経路の区切りを、道すじの上の距離に直す（前から順に）。Apple の文は、その区切りの「おわり」の曲がり角のこと（道の曲がる向きが、はじめのほうに合うときだけ、はじめとみなす）。少しずれていれば、その向きに曲がっている所へ寄せる */
export function placeSteps(path, steps, F) {
  let s = 0; const S = steps.map((q, i) => { if (i) { const p = F.to(q.lat, q.lng), n = path.near(p, Math.max(0, s - 1), s + (steps[i - 1].dist || 0) * 1.6 + 120); s = n.d < 60 ? Math.max(s, n.s) : Math.min(path.len, s + (steps[i - 1].dist || 0)); } return s; });
  const turn = s => s < 9 || s > path.len - 9 ? 0 : wrapA(path.yaw(s + 15, 5) - path.yaw(s - 15, 5)), side = q => { const k = turnKind(q.text, null); return /^s?l$/.test(k) ? 1 : /^s?r$/.test(k) ? -1 : 0; }, fit = at => steps.reduce((n, q, i) => { const a = turn(at(i)) * side(q); return n + (a > .5 ? 1 : a < -.5 ? -1 : 0); }, 0), end = i => S[i + 1] ?? path.len, late = fit(end) >= fit(i => S[i]), at = i => late ? end(i) : S[i];
  return steps.map((q, i) => { let s = at(i); const d = side(q); if (d && !/車線/.test(q.text) && turn(s) * d < .35) { const lo = Math.max(s - 70, i ? at(i - 1) + 8 : 0), hi = Math.min(s + 70, (i < steps.length - 1 ? at(i + 1) : path.len) - 8); let best = .6, a0 = s, a1 = s; for (let x = lo; x <= hi; x += 4) { const a = turn(x) * d; if (a > best + .05) { best = a; a0 = a1 = x; } else if (a > best - .05 && x - a1 < 5) a1 = x; } s = (a0 + a1) / 2; } return { s, text: q.text || '', kind: i || late ? turnKind(q.text, path, s) : 'go' }; }).filter((q, i) => (i || late) && q.text);
}
export const distText = m => m < 15 ? 'いま' : m < 1000 ? `${Math.round(m / 10) * 10}<i>m</i>` : `${(m / 1000).toFixed(m < 9950 ? 1 : 0)}<i>km</i>`;
export const minText = sec => { const m = Math.max(1, Math.round(sec / 60)); return m < 60 ? `${m}分` : `${Math.floor(m / 60)}時間${m % 60 ? m % 60 + '分' : ''}`; };
export const kmText = m => m < 1000 ? `${Math.round(m / 10) * 10}m` : `${(m / 1000).toFixed(m < 99500 ? 1 : 0)}km`;
export const hmText = ms => { const d = new Date(ms); return `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`; };

/* ---- 国土地理院ベクトルタイル（Mapbox Vector Tile）を読む ---- */
export const tileOf = (lat, lng, z) => { const n = 2 ** z, r = lat * RAD; return { x: Math.floor((lng + 180) / 360 * n), y: Math.floor((1 - Math.asinh(Math.tan(r)) / Math.PI) / 2 * n) }; };
export const tileLL = (x, y, z) => { const n = 2 ** z; return { lat: Math.atan(Math.sinh(Math.PI * (1 - 2 * y / n))) / RAD, lng: x / n * 360 - 180 }; };
export function readTile(buf, want) {
  const u = buf instanceof Uint8Array ? buf : new Uint8Array(buf), dv = new DataView(u.buffer, u.byteOffset, u.byteLength), td = new TextDecoder(); let i = 0;
  const vi = () => { let r = 0, m = 1, b; do { if (i >= u.length) throw new Error('tile'); b = u[i++]; r += (b & 127) * m; m *= 128; } while (b > 127); return r; }, zz = n => n % 2 ? -(n + 1) / 2 : n / 2;
  const each = (end, f) => { while (i < end) { const k = vi(), t = k & 7, n = k >>> 3; if (t === 2) { const L = vi(), e = i + L; if (e > u.length) throw new Error('tile'); f(n, e, t); i = e; } else if (t === 0) f(n, vi(), t); else if (t === 1) { f(n, i, t); i += 8; } else if (t === 5) { f(n, i, t); i += 4; } else throw new Error('tile'); } };
  const out = [];
  each(u.length, (n, end) => { if (n !== 3) return; let name = '', ext = 4096; const fs = [], keys = [], vals = [];
    each(end, (n, e, t) => { if (n === 1) name = td.decode(u.subarray(i, e)); else if (n === 2) fs.push([i, e]); else if (n === 3) keys.push(td.decode(u.subarray(i, e))); else if (n === 5 && t === 0) ext = e; else if (n === 4) { let v = null; each(e, (n, x) => { v = n === 1 ? td.decode(u.subarray(i, x)) : n === 2 ? dv.getFloat32(x, true) : n === 3 ? dv.getFloat64(x, true) : n === 6 ? zz(x) : n === 7 ? !!x : x; }); vals.push(v); } });
    if (!want(name)) return;
    for (const [a, b] of fs) { i = a; const pr = {}, rings = []; let type = 0; each(b, (n, e, t) => { if (n === 3 && t === 0) type = e; else if (n === 2) { while (i < e) { const k = keys[vi()]; pr[k] = vals[vi()]; } } else if (n === 4) { let x = 0, y = 0, cur = null; while (i < e) { const c = vi(), id = c & 7, m = c >>> 3; if (id === 7) { if (cur) cur.closed = true; continue; } for (let q = 0; q < m; q++) { x += zz(vi()); y += zz(vi()); if (id === 1) { cur = []; rings.push(cur); } cur.push([x / ext, y / ext]); } } } }); out.push({ layer: name, type, pr, rings }); } i = end; });
  return out;
}
const W4 = [2.8, 4.4, 8.4, 15, 21], WTXT = [['3m未満', 0], ['3m-5.5m', 1], ['5.5m-13m', 2], ['13m-19.5m', 3], ['19.5m', 4]];
/** 線の種類：道のまんなか（27xx）だけが道。22xx・24xx は、道や歩道の「端」の線（車道として扱わない） */
const code = pr => String(pr.ftCode ?? pr.vt_code ?? '');
export const roadKind = pr => { const c = code(pr); return !c || pr.vt_rdctg !== undefined || /^27/.test(c) ? /^27[123]/.test(c) ? 'foot' : 'road' : /^22/.test(c) ? 'edge' : ''; };
/** 道の幅（端から端まで。歩道も入っている） */
export function roadWidth(pr) { if (pr.Width >= 13) return Math.min(pr.Width, 45); const v = pr.rnkWidth ?? pr.vt_rnkwidth ?? pr.vt_width; if (typeof v === 'number') return W4[v] || 4.4; if (typeof v === 'string') { const h = WTXT.find(q => v.startsWith(q[0])); if (h) return W4[h[1]]; if (/^\d$/.test(v)) return W4[+v] || 4.4; } return 4.4; }
/** 道の幅 → 車の通るところの幅 w・片側の車線の数 n（0：線のない道）・左の車線までの横のずれ off。日本の道は、広い道ほど両側に歩道がある */
export function carriage(total, pr = {}) {
  const cat = pr.rdCtg ?? pr.vt_rdctg, fast = cat === 3 || cat === '高速自動車国道等' || pr.motorway === 1 || pr.vt_motorway === 1, main = cat === 0 || cat === 1 || cat === '国道' || cat === '都道府県道';
  if (fast) { const w = Math.min(total, 22), n = w >= 13 ? 2 : 1; return { w, n, off: w / 2 - w / 4 / n }; }
  if (total < 5.5) return { w: total, n: 0, off: 0 };
  if (total < 9) return { w: total, n: main || total >= 7.5 ? 1 : 0, off: total / 4 };
  const n = total >= 34 ? 3 : total >= 21 ? 2 : 1, w = Math.min(total - 2.4, n === 1 ? Math.max(6.6, Math.min(8, total * .62)) : n * 6.5 + (n > 2 ? 2 : .8)); return { w, n, off: w / 2 - w / 4 / n };
}
export const buildingHeight = (pr, k) => { const c = String(pr.ftCode ?? pr.vt_code ?? ''); return c === '3103' ? 26 + k * 22 : c === '3102' ? 9 + k * 6 : c === '3111' || c === '3112' ? 4 : 5 + k * 2.6; };

/** 道の線分を、場所からすぐ引けるようにしまう */
export class Roads {
  constructor(cell = 40) { this.k = cell; this.g = new Map(); }
  add(id, a, b, w, off = 0) { const s = { id, a, b, w, off }, k = this.k; for (let x = Math.floor(Math.min(a.x, b.x) / k); x <= Math.floor(Math.max(a.x, b.x) / k); x++) for (let z = Math.floor(Math.min(a.z, b.z) / k); z <= Math.floor(Math.max(a.z, b.z) / k); z++) { const q = x + ',' + z; let l = this.g.get(q); if (!l) this.g.set(q, l = []); l.push(s); } }
  drop(id) { for (const [q, l] of this.g) { const m = l.filter(s => s.id !== id); if (m.length) this.g.set(q, m); else this.g.delete(q); } }
  /** p の近くで、yaw の向きに合う道 → { x, z, yaw, w, d } */
  match(p, yaw = null, max = 22) { const k = this.k, seen = new Set(); let best = null, bc = Infinity; for (let x = Math.floor((p.x - max) / k); x <= Math.floor((p.x + max) / k); x++) for (let z = Math.floor((p.z - max) / k); z <= Math.floor((p.z + max) / k); z++) for (const s of this.g.get(x + ',' + z) || []) { if (seen.has(s)) continue; seen.add(s); const vx = s.b.x - s.a.x, vz = s.b.z - s.a.z, L = vx * vx + vz * vz; if (L < .01) continue; const t = clamp(((p.x - s.a.x) * vx + (p.z - s.a.z) * vz) / L, 0, 1), qx = s.a.x + vx * t, qz = s.a.z + vz * t, d = Math.hypot(qx - p.x, qz - p.z); if (d > max) continue; let h = Math.atan2(vx, vz), off = 0; if (yaw !== null) { const e = wrapA(h - yaw); if (Math.abs(e) > Math.PI / 2) h = wrapA(h + Math.PI); off = Math.abs(wrapA(h - yaw)); if (off > .8) continue; } const c = d + off * 14 - Math.min(s.w, 9) * .25; if (c < bc) { bc = c; best = { x: qx, z: qz, yaw: h, w: s.w, off: s.off, d }; } } return best; }
  /** p の真横にある、yaw と同じ向きの道すべて → [{ o（左が＋、m）, w, off }] */
  beside(p, yaw, max = 15) { const k = this.k, seen = new Set(), out = [], nx = Math.cos(yaw), nz = -Math.sin(yaw); for (let x = Math.floor((p.x - max) / k); x <= Math.floor((p.x + max) / k); x++) for (let z = Math.floor((p.z - max) / k); z <= Math.floor((p.z + max) / k); z++) for (const s of this.g.get(x + ',' + z) || []) { if (seen.has(s)) continue; seen.add(s); const vx = s.b.x - s.a.x, vz = s.b.z - s.a.z, L = Math.hypot(vx, vz); if (L < .5) continue; const e = Math.abs(wrapA(Math.atan2(vx, vz) - yaw)); if (Math.min(e, Math.PI - e) > .42) continue; const den = nx * vz - nz * vx, t = (nx * (p.z - s.a.z) - nz * (p.x - s.a.x)) / den; if (t < -2 / L || t > 1 + 2 / L) continue; const o = (s.a.x + vx * t - p.x) * nx + (s.a.z + vz * t - p.z) * nz; if (Math.abs(o) > max || out.some(q => Math.abs(q.o - o) < .4)) continue; out.push({ o, w: s.w, off: s.off }); } return out; }
}

/** 走っているあいだの位置。1秒に1回くらいの GPS を、なめらかな動きに直す */
export class Rider {
  constructor(roads) { this.roads = roads; this.path = null; this.base = null; this.steps = []; this.s = 0; this.fix = null; this.v = 0; this.yaw = 0; this.x = 0; this.z = 0; this.off = 0; this.lost = 0; this.ready = false; this.w = 0; this.track = null; this.on = false; }
  setPath(path, steps, near = true) { this.path = path; this.base = path && path.calm(); this.steps = steps || []; this.track = null; this.lost = 0; this.on = false; if (path && this.fix && near) { const n = path.near(this.fix, 0, Infinity, this.fix.v > 2 ? this.fix.yaw : null); this.s = n.s; this.on = n.d < 45; } }
  /** q：{ x, z, yaw（なければ null）, v（m/秒）, acc, t（秒） } */
  gps(q) {
    const yaw = q.yaw !== null && q.v > 1.4 ? q.yaw : this.fix ? this.fix.yaw : q.yaw ?? this.yaw; this.fix = { ...q, yaw }; if (!this.ready) { this.x = q.x; this.z = q.z; this.yaw = yaw; this.v = q.v; }
    if (this.path) { const n = this.path.near(q, this.s - 60, this.s + 60 + q.v * 12, q.v > 2 ? yaw : null), tol = 32 + Math.min(40, q.acc || 0) * .6; let hit = n; if (n.d > tol) { const m = this.path.near(q, 0, Infinity, q.v > 2 ? yaw : null); if (m.d < tol * .7) hit = m; } if (hit.d <= tol) { this.fix.s = hit.s; this.on = true; this.lost = 0; if (Math.abs(hit.s - this.s) > 60) this.s = hit.s; } else { this.lost += (q.acc || 0) < 45 ? 1 : 0; if (this.lost >= 2) this.on = false; else if (this.on) this.fix.s = this.s; } }
    if (!this.on) this.fix.m = this.roads.match(q, q.v > 1.4 ? yaw : null); this.ready = true;
  }
  /** 道すじを、描いてある道に合わせた細かい点の列にする。並んだ別の道へ飛び移らないように、前後のつながりがよい道を通しで選び、横のずれはゆっくりだけ変える */
  build() {
    const B = this.base || this.path, D = 4, a = Math.max(0, Math.floor(this.s / D) * D - 60), n = 100, raw = [];
    for (let i = 0; i < n; i++) { const s = a + i * D, p = B.at(s), yaw = B.yaw(s, 5), bend = Math.abs(wrapA(B.yaw(s + 9, 4) - B.yaw(s - 9, 4))) > .35; raw.push({ ...p, yaw, c: bend ? [] : this.roads.beside(p, yaw, 15) }); }
    // 横のずれ（左が＋）を、通しでいちばん安くなるように選ぶ
    let prev = []; for (const q of raw) { if (!q.c.length) continue; q.b = q.c.map(e => { let best = 0, from = null; if (prev.length) { best = Infinity; for (const f of prev) { const j = f.t + Math.min(9, Math.abs(f.o - e.o)) * 3; if (j < best) { best = j; from = f; } } } return { ...e, t: best + Math.abs(e.o), from }; }); prev = q.b; }
    let e = prev.length ? prev.reduce((x, y) => x.t <= y.t ? x : y) : null; for (let i = n - 1; i >= 0; i--) if (raw[i].b && e) { raw[i].hit = e; e = e.from; }
    const fill = (key, none) => { const v = raw.map(q => q.hit ? q.hit[key] : null); let last = -1; for (let i = 0; i < n; i++) if (v[i] !== null) { for (let m = last + 1; m < i; m++) v[m] = last < 0 ? v[i] : lerp(v[last], v[i], (m - last) / (i - last)); last = i; } return v.map((x, i) => x !== null ? x : last < 0 ? none : v[last]); };
    const med = (v, r) => v.map((_, i) => { const m = []; for (let j = -r; j <= r; j++) m.push(v[clamp(i + j, 0, n - 1)]); return m.sort((x, y) => x - y)[r]; }), slow = (v, k) => { v = v.slice(); for (let i = 1; i < n; i++) v[i] = clamp(v[i], v[i - 1] - k, v[i - 1] + k); for (let i = n - 2; i >= 0; i--) v[i] = clamp(v[i], v[i + 1] - k, v[i + 1] + k); return v; }, soft = (v, r) => v.map((_, i) => { let x = 0, k = 0; for (let j = -r; j <= r; j++) { const g = r + 1 - Math.abs(j); x += v[clamp(i + j, 0, n - 1)] * g; k += g; } return x / k; });
    const o = soft(slow(med(fill('o', 0), 6), .22), 5), off = soft(slow(med(fill('off', 0), 8), .16), 5), w = med(fill('w', 0), 6), at = raw.map((q, i) => ({ x: q.x + Math.cos(q.yaw) * o[i], z: q.z - Math.sin(q.yaw) * o[i] })), X = soft(at.map(q => q.x), 4), Q = soft(at.map(q => q.z), 4);
    this.track = { a, pts: at.map((_, i) => ({ x: X[i], z: Q[i], w: w[i], off: off[i] })), born: this.s };
  }
  tr(s) { const t = this.track, f = clamp((s - t.a) / 4, 0, t.pts.length - 1.001), i = Math.floor(f), k = f - i, a = t.pts[i], b = t.pts[i + 1]; return { x: lerp(a.x, b.x, k), z: lerp(a.z, b.z, k), w: lerp(a.w, b.w, k), off: lerp(a.off, b.off, k) }; }
  /** 道の上の点（左側の車線に寄せる） → { x, z, yaw } */
  lane(s) { const p = this.tr(s), a = this.tr(s - 4), b = this.tr(s + 4), yaw = Math.atan2(b.x - a.x, b.z - a.z), o = p.off; return { x: p.x + Math.cos(yaw) * o, z: p.z - Math.sin(yaw) * o, yaw }; }
  step(dt, now) {
    if (!this.ready) return; const f = this.fix, age = clamp(now - f.t, 0, 2.6), v0 = this.v; this.v += (f.v - this.v) * Math.min(1, dt * 2.2); if (f.v < .4 && this.v < .5) this.v = 0; this.acc = dt > 0 ? lerp(this.acc || 0, (this.v - v0) / dt, .15) : 0;
    let tx, tz, ty;
    if (this.on && this.path) { const want = Math.min(this.path.len, (f.s ?? this.s) + f.v * age), e = want - this.s; this.s += Math.abs(e) > 45 ? e : Math.max(0, this.v * dt + e * Math.min(1, dt * 1.3)); if (!this.track || this.s - this.track.born > 40 || this.s < this.track.born - 1) this.build(); const q = this.lane(this.s); tx = q.x; tz = q.z; ty = q.yaw; this.w = this.tr(this.s).w; }
    else { const m = f.m, yaw = m && f.v > 1.4 ? m.yaw : m && Math.abs(wrapA(m.yaw - f.yaw)) < .8 ? m.yaw : f.yaw, o = m ? m.off : 0, b = m || f; tx = b.x + Math.sin(yaw) * f.v * age + Math.cos(yaw) * o; tz = b.z + Math.cos(yaw) * f.v * age - Math.sin(yaw) * o; ty = yaw; this.w = m ? m.w : 0; }
    this.x += Math.sin(this.yaw) * this.v * dt; this.z += Math.cos(this.yaw) * this.v * dt; const far = Math.hypot(tx - this.x, tz - this.z), k = far > 60 ? 1 : 1 - Math.exp(-dt * (this.v < .5 ? 1.6 : 3)); this.x += (tx - this.x) * k; this.z += (tz - this.z) * k; const dy = wrapA(ty - this.yaw); this.rate = dt > 0 ? dy * (1 - Math.exp(-dt * 4.5)) / dt : 0; this.yaw = wrapA(this.yaw + dy * (far > 60 ? 1 : 1 - Math.exp(-dt * 4.500)));
  }
  /** m 先までに、道がはっきり曲がる向き（左＋1・右−1・まっすぐ 0）。ウインカーは、案内の文ではなく、道の形で決める */
  bend(m) { const B = this.base || this.path; if (!B) return 0; for (let s = this.s + 4; s < Math.min(B.len - 12, this.s + m); s += 4) { const a = wrapA(B.yaw(s + 14, 5) - B.yaw(s - 14, 5)); if (Math.abs(a) > .7) return a > 0 ? 1 : -1; } return 0; }
  next(k = 0) { const i = this.steps.findIndex(q => q.s > this.s - 6); return i < 0 || !this.steps[i + k] ? null : { ...this.steps[i + k], d: Math.max(0, this.steps[i + k].s - this.s) }; }
  get left() { return this.path ? Math.max(0, this.path.len - this.s) : 0; }
}
