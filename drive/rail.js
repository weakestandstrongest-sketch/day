// 電車・バスの経路（乗換案内の答え）を、画面で使う形にする。画面にさわらない計算だけ
const D = 86400000, clockOf = t => { const m = /^(\d{1,2}):(\d{2})$/.exec(t || ''); return m ? +m[1] * 60 + +m[2] : null; };
/** base より後（または前）で、時計が t になるいちばん近いとき */
export function near(t, base, back = false) { const m = clockOf(t); if (m === null) return null; const d = new Date(base); d.setHours(0, 0, 0, 0); let x = d.getTime() + m * 60000; if (back) { while (x > base) x -= D; while (x <= base - D) x += D; } else { while (x < base) x += D; while (x >= base + D) x -= D; } return x; }
/** when：{ type: 'dep' | 'arr', at } */
export function parseRoute(r, when) {
  const s = r && r.summary, st = (r && r.steps) || []; if (!s || !clockOf(s.dep) && clockOf(s.dep) !== 0 || clockOf(s.arr) === null) return null;
  let dep, arr; if (when.type === 'arr') { arr = near(s.arr, when.at + 59000, true); dep = near(s.dep, arr, true); } else { dep = near(s.dep, when.at - 600000); arr = near(s.arr, dep); }
  const legs = []; let t = dep, from = null, open = null;
  for (const x of st) {
    if (x.kind === 'station') { const a = near(x.arr || x.dep, t); if (open) { open.to = x.name; open.arr = a ?? t; legs.push(open); open = null; } if (a !== null) t = a; const b = near(x.dep || x.arr, t); if (b !== null) t = b; from = { name: x.name, dep: b ?? t }; }
    else if (x.kind === 'access' && from) open = { walk: !!x.walk, min: x.walkMinutes ?? null, line: x.line || '', dest: x.destination || '', color: /^#[0-9a-f]{6}$/i.test(x.color || '') ? x.color : '', platform: x.platform || '', stops: x.stops || '', alert: x.alertText || (x.alert ? '運行情報あり' : ''), stopList: x.stopList || [], bus: /バス/.test(x.line || '') || /\//.test(from.name), from: from.name, dep: from.dep };
  }
  const ride = legs.filter(l => !l.walk); return { dep, arr, sec: (arr - dep) / 1000, trans: s.transfers ?? Math.max(0, ride.length - 1), fare: s.fare ?? null, legs, board: ride[0] || null, last: ride[ride.length - 1] || null, raw: r };
}
export const stopName = n => String(n || '').split('/')[0];
/** ここを出る時刻：乗る駅までの、実際に歩く時間がわかっていればそれで */
export const leaveAt = t => t.board && t.walk ? t.board.dep - Math.ceil(t.walk / 60) * 60000 : t.dep;
/** 「出発」用：間に合うもののうち、いちばん遅く出られるもの */
export const latest = (list, by) => list.filter(t => t.arr <= by + 59000).sort((a, b) => leaveAt(b) - leaveAt(a) || a.arr - b.arr)[0] || null;
const p2 = n => String(n).padStart(2, '0');
export const dayText = ms => { const d = new Date(ms); return `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`; }, timeText = ms => { const d = new Date(ms); return `${p2(d.getHours())}:${p2(d.getMinutes())}`; };
/** ひび手帳の予定に入れる形（乗換案内が送るものと同じ） */
export function payload(t) {
  const s = t.raw.summary, st = t.raw.steps, n = st.filter(x => x.kind === 'station');
  return { v: 1, from: n[0]?.name || '', to: n[n.length - 1]?.name || '', via: '', date: dayText(t.dep), dep: s.dep, arr: s.arr, duration: s.duration || '', transfers: s.transfers ?? null, fare: s.fare ?? null, fareNote: s.fareNote || '', tags: s.tags || [], steps: st.map(x => x.kind === 'station' ? { k: 's', name: x.name, arr: x.arr || '', dep: x.dep || '', code: x.code || '' } : { k: 'a', line: x.line || '', dest: x.destination || '', color: x.color || '', walk: !!x.walk, platform: x.platform || '', stops: x.stops || '', stopList: (x.stopList || []).map(q => ({ time: q.time, name: q.name })) }) };
}
