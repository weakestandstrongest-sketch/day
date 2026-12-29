// 前のカメラで見つけた車・人・自転車を、自分の車から見た位置（右に x、前に z、メートル）に直して追いかける。
// 映像そのものはここには来ない。iPhone の側（DriveSight.swift）が見つけた四角だけが届く。
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), HALF = Math.PI / 2;
/** 種類：0 人 1 自転車 2 車 3 バイク 4 バス 5 トラック。h・w は実物のおよその高さと幅、l は長さの半分 */
export const KINDS = [{ h: 1.65, w: .55, l: .2 }, { h: 1.05, w: .6, l: .85 }, { h: 1.55, w: 1.75, l: 2.1 }, { h: 1.35, w: .8, l: 1 }, { h: 3.1, w: 2.45, l: 5 }, { h: 2.7, w: 2.1, l: 3.2 }];
const EYE = 1.22, SEAT = .55, wheels = k => k >= 2 && k !== 3; // iPhone の高さ、車のまんなかから前へどれだけの所にあるか
/** 画面の点 → まっすぐ前を z＝1 とした向き（カメラの傾きと、取りつけの左右のずれを戻す） */
export function ray(u, v, c) {
  const a = (u - c.cx) / c.f, b = -(v - c.cy) / c.f, r = c.roll || 0, p = c.pitch || 0, y = c.yaw || 0;
  const x = a * Math.cos(r) - b * Math.sin(r), y0 = a * Math.sin(r) + b * Math.cos(r), up = y0 * Math.cos(p) + Math.sin(p), z0 = Math.cos(p) - y0 * Math.sin(p);
  const z = z0 * Math.cos(y) - x * Math.sin(y); return z < .05 ? null : { x: (x * Math.cos(y) + z0 * Math.sin(y)) / z, y: up / z };
}
/** 四角 [種類, たしかさ, 左, 上, 右, 下] → 位置。わからなければ null */
export function locate(q, c, rider) {
  const [k, s, l, t, r, b] = q, K = KINDS[k]; if (!K) return null; const m = (l + r) / 2, B = ray(m, b, c), T = ray(m, t, c), L = ray(l, (t + b) / 2, c), Q = ray(r, (t + b) / 2, c); if (!B || !T || !L || !Q) return null;
  const cutB = b > c.h - 4, cutT = t < 4, cutS = l < 4 || r > c.w - 4, a = (r - l) / Math.max(1, b - t), side = wheels(k) ? a > (k === 2 ? 1.95 : 1.6) : k !== 0 && a > 1.05;
  // 自分の車のボンネットやダッシュボードの写りこみ
  if (cutB && r - l > c.w * .8) return null;
  const est = [], H = rider ? 1.7 : K.h; if (!cutB && !cutT) est.push([H / Math.max(.004, T.y - B.y), k === 5 ? .45 : 1]);
  if (!cutB && B.y < -.02) est.push([EYE / -B.y, B.y < -.045 ? 1 : .4]);
  if (!est.length) { if (cutS || side) return null; est.push([K.w / Math.max(.004, Q.x - L.x), 1]); }
  let d; if (est.length === 2 && Math.abs(Math.log(est[0][0] / est[1][0])) > .7) d = k === 5 ? est[1][0] : est[0][0]; else { let n = 0, w = 0; for (const [z, g] of est) { n += Math.log(z) * g; w += g; } d = Math.exp(n / w); }
  if (!(d > .6 && d < 75)) return null;
  const x = (L.x + Q.x) / 2 * d; return { k, s, x, z: d + (side ? K.w / 2 : K.l) + SEAT, side, cut: cutS };
}
/** 自転車・バイクに乗っている人は、1つにまとめる */
export function mount(list) {
  const out = [], used = new Set(), over = (p, q) => { const w = Math.min(p[4], q[4]) - Math.max(p[2], q[2]), h = Math.min(p[5], q[5]) - Math.max(p[3], q[3]); return w > 0 && h > 0 ? w * h / Math.max(1, (p[4] - p[2]) * (p[5] - p[3])) : 0; };
  for (const q of list) if (q[0] === 1 || q[0] === 3) { let best = -1, m = .3; list.forEach((p, i) => { if (p[0] === 0 && !used.has(i) && p[5] < q[5] + (q[5] - q[3]) * .25) { const o = over(p, q); if (o > m) { m = o; best = i; } } }); if (best >= 0) { used.add(best); const p = list[best]; out.push([[q[0], q[1], Math.min(p[2], q[2]), Math.min(p[3], q[3]), Math.max(p[4], q[4]), Math.max(p[5], q[5])], true]); } else out.push([q, false]); }
  list.forEach((q, i) => { if (q[0] !== 1 && q[0] !== 3 && !used.has(i)) out.push([q, false]); }); return out;
}
let ids = 0;
export class Sight {
  constructor() { this.all = []; this.t = null; this.gone = 0; }
  clear() { this.all = []; this.t = null; this.gone = 0; }
  /** m：{ list, w, h, f, cx, cy, pitch, roll, yaw }、t：秒、ego：{ v, turn（左が＋、ラジアン/秒） } */
  see(m, t, ego = {}) {
    const dt = this.t === null ? .1 : clamp(t - this.t, .02, .6); this.t = t; const v = ego.v || 0, rest = clamp(dt - this.gone, -.2, .6); this.gone = 0; for (const o of this.all) this.move(o, rest, ego); // 毎コマの動きで進めたぶんは引く
    const got = mount(m.list || []).map(([q, r]) => { const p = locate(q, m, r); if (p) p.rider = r; return p; }).filter(Boolean), pairs = [];
    this.all.forEach((o, i) => got.forEach((p, j) => { if (wheels(o.k) !== wheels(p.k)) return; const d = Math.hypot((p.x - o.x) / (1.1 + .05 * o.z), (p.z - o.z) / (1.8 + .28 * o.z)); if (d < 1.5) pairs.push([d, i, j]); }));
    pairs.sort((a, b) => a[0] - b[0]); const A = new Set(), B = new Set();
    for (const [, i, j] of pairs) { if (A.has(i) || B.has(j)) continue; A.add(i); B.add(j); const o = this.all[i], p = got[j], far = clamp(p.z / 40, 0, 1), g = o.hits < 3 ? .6 : .5 - .25 * far, gx = o.hits < 3 ? .6 : .5 - .15 * far, ez = p.z - o.z, ex = p.x - o.x;
      o.z += ez * g; if (!p.cut) o.x += ex * gx; o.vz = clamp(o.vz + ez * (.16 - .1 * far) / dt * .5, -60, 40); if (!p.cut) o.vx = clamp(o.vx + ex * .12 / dt * .5, -15, 15); o.hits++; o.miss = 0; this.kind(o, p); this.face(o, p, v); }
    got.forEach((p, j) => { if (!B.has(j) && this.all.length < 24) { const o = { id: ++ids, x: p.x, z: p.z, vx: 0, vz: p.k === 0 || wheels(p.k) ? -v * .5 : 0, hits: 1, miss: 0, a: 0, vote: [0, 0, 0, 0, 0, 0], k: p.k, dir: { same: 0, on: 0, side: 0 }, yaw: null, rider: 0, step: 0 }; this.kind(o, p); this.face(o, p, v); this.all.push(o); } });
  }
  kind(o, p) { for (let i = 0; i < 6; i++) o.vote[i] *= .9; o.vote[p.k] += p.s; let b = o.k; for (let i = 0; i < 6; i++) if (o.vote[i] > o.vote[b] * 1.3) b = i; o.k = b; o.rider = o.rider * .85 + (p.rider ? .15 : 0); if (o.hits <= 2 && p.rider) o.rider = 1; }
  /** 向き：横から見えているか、近づく速さから、同じ向き・向かい・横を決める */
  face(o, p, v) {
    for (const k in o.dir) o.dir[k] *= .88; const w = v + o.vz; if (p.side && !p.cut) o.dir.side += 1; else if (o.hits > 5 && w < -2.5) o.dir.on += 1; else if (o.hits > 5 && w > 2) o.dir.same += 1; else o.dir[o.x > 2.4 && wheels(p.k) ? 'on' : 'same'] += .35;
    const d = o.dir, now = o.way || 'same', best = Object.keys(d).reduce((a, b) => d[b] > d[a] ? b : a, now); if (d[best] > d[now] * 1.35 || !o.way) o.way = best;
    if (o.way === 'side') { const r = Math.abs(o.vx) > .8 ? Math.sign(o.vx) : o.right || (o.x < 0 ? 1 : -1); o.right = r; } o.want = o.way === 'on' ? Math.PI : o.way === 'side' ? -HALF * o.right : 0; if (o.yaw === null) o.yaw = o.want;
  }
  move(o, dt, ego) { o.x += o.vx * dt + o.z * (ego.turn || 0) * dt; o.z += o.vz * dt; }
  /** 毎コマ：なめらかに動かし、見えなくなったものは薄くして消す */
  step(dt, ego) {
    this.gone += dt; for (const o of this.all) { this.move(o, dt, ego); o.miss += dt; const keep = o.hits > 8 ? 1 : .55, show = o.hits >= 3 && o.miss < keep && o.z > .5; o.a = clamp(o.a + (show ? dt / .25 : -dt / .35), 0, 1); if (o.miss > .3) { o.vx *= 1 - dt; o.vz *= 1 - dt; }
      if (o.yaw !== null) { let e = o.want - o.yaw; e = Math.atan2(Math.sin(e), Math.cos(e)); o.yaw += e * Math.min(1, dt * 4); } const s = o.sx === undefined || o.a < .02 ? 1 : 1 - Math.exp(-dt * 9), K = KINDS[o.k];
      // 自分の車に重ならないように
      let z = o.z; if (Math.abs(o.x) < 1.2 + K.w / 2) z = Math.max(z, 2.3 + (o.way === 'side' ? K.w / 2 : K.l)); o.sx = o.sx === undefined ? o.x : o.sx + (o.x - o.sx) * s; o.sz = o.sz === undefined ? z : o.sz + (z - o.sz) * s; o.go = Math.hypot(o.vx, o.vz + (ego.v || 0)); o.step += dt * o.go; }
    this.all = this.all.filter(o => o.miss < 1.6 && !(o.miss > .5 && o.a <= 0)); return this.all.filter(o => o.a > 0);
  }
}
