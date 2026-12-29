// 駐車料金の計算。画面にさわらない計算だけ
// rate：{ free 最初の無料（分）, day/night：{ yen 円, min 分ごと, max その時間帯の最大（0＝なし） }, night は { on, from, to（0時からの分） } も,
//         cap：{ kind 'none' | 'h'（入庫から h 時間ごと） | 'day'（夜の0時まで）, yen, h, again くり返すか } }
const M = 60000, num = (v, d, lo, hi) => { const n = Math.round(+v); return Number.isFinite(n) && v !== '' && v !== null ? Math.min(hi, Math.max(lo, n)) : d; };
export const BLANK = { free: 0, day: { yen: 200, min: 30, max: 0 }, night: { on: false, from: 1200, to: 480, yen: 100, min: 60, max: 0 }, cap: { kind: 'none', yen: 1000, h: 24, again: true } };
export function norm(r) {
  r = r || {}; const d = r.day || {}, n = r.night || {}, c = r.cap || {}, B = BLANK;
  return { free: num(r.free, 0, 0, 1440), day: { yen: num(d.yen, B.day.yen, 0, 99999), min: num(d.min, B.day.min, 1, 1440), max: num(d.max, 0, 0, 999999) },
    night: { on: !!n.on, from: num(n.from, B.night.from, 0, 1439), to: num(n.to, B.night.to, 0, 1439), yen: num(n.yen, B.night.yen, 0, 99999), min: num(n.min, B.night.min, 1, 1440), max: num(n.max, 0, 0, 999999) },
    cap: { kind: ['h', 'day'].includes(c.kind) ? c.kind : 'none', yen: num(c.yen, B.cap.yen, 0, 999999), h: num(c.h, 24, 1, 72), again: c.again !== false } };
}
const minOf = x => { const d = new Date(x); return d.getHours() * 60 + d.getMinutes(); }, atMin = (x, m) => { const d = new Date(x); d.setHours(0, m, 0, 0); return d.getTime(); };
const next = (x, m) => { let t = atMin(x, m); if (t <= x) { const d = new Date(x); d.setDate(d.getDate() + 1); t = atMin(d.getTime(), m); } return t; };
/** いまの時間帯と、それが終わるとき */
function bandAt(r, x) { const n = r.night; if (!n.on || n.from === n.to) return [r.day, Infinity]; const m = minOf(x), night = n.from < n.to ? m >= n.from && m < n.to : m >= n.from || m < n.to; return night ? [n, next(x, n.to)] : [r.day, next(x, n.from)]; }
/** 料金が上がっていくようす：[{ at そのときを過ぎると, sum ここまでの合計 }]。時間は「○分ごと」の始めの時間帯の値段で数える */
export function ladder(rate, start, until) {
  const r = norm(rate), out = [], c = r.cap; let x = start + r.free * M, sum = 0, capOn = c.kind !== 'none', left = c.yen, band = null, bEnd = 0, bSum = 0;
  const pEndOf = s => c.kind === 'h' ? s + c.h * 60 * M : next(s, 0); let pEnd = capOn ? pEndOf(start) : Infinity;
  for (let i = 0; x < until && i < 20000; i++) {
    while (x >= pEnd) { band = null; if (c.kind === 'h' && !c.again) { capOn = false; pEnd = Infinity; } else { left = c.yen; pEnd = pEndOf(pEnd); } }
    const [b, e] = bandAt(r, x); if (b !== band || e !== bEnd) { band = b; bEnd = e; bSum = 0; }
    let add = b.yen; if (b.max) add = Math.min(add, b.max - bSum); if (capOn) add = Math.min(add, left); bSum += add; left -= add; if (add > 0) { sum += add; out.push({ at: x, sum }); }
    let to = x + b.min * M; if (b.max && to > e) to = e; if (to > pEnd) to = pEnd; x = to; // 最大料金の切れ目からは、数えなおす
  }
  return out;
}
export const fee = (rate, start, at) => { const l = ladder(rate, start, at); return l.length ? l[l.length - 1].sum : 0; };
/** 次に上がるのはいつ、いくらに → { at, sum }（48時間のうちに上がらなければ null） */
export const rise = (rate, start, now) => { const a = fee(rate, start, now + 1); return ladder(rate, start, now + 48 * 3600000).find(q => q.at > now && q.sum > a) || null; };
const yen = n => `¥${n.toLocaleString('ja-JP')}`, hm = m => `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}`;
export function rateText(rate) {
  const r = norm(rate), one = b => `${b.min >= 60 && b.min % 60 === 0 ? `${b.min / 60}時間` : `${b.min}分`} ${yen(b.yen)}${b.max ? `（最大 ${yen(b.max)}）` : ''}`, o = [r.free ? `最初の${r.free}分は無料` : '', (r.night.on ? '昼 ' : '') + one(r.day)];
  if (r.night.on) o.push(`${hm(r.night.from)}〜${hm(r.night.to)} ${one(r.night)}`); if (r.cap.kind !== 'none') o.push(`${r.cap.kind === 'day' ? '当日0時まで' : `${r.cap.h}時間${r.cap.again ? 'ごと' : 'まで（1回だけ）'}`} 最大 ${yen(r.cap.yen)}`); return o.filter(Boolean);
}
