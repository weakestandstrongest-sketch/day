// 経路の見せかた：自分の乗換案内と同じ、丸いカプセルをつないだ形（norikae/public/app.js の xItems・xItem・xGap と同じ組み方）
import { leaveAt, stopName } from './rail.js';
const esc = t => String(t ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const ic = p => `<svg viewBox="0 0 24 24" aria-hidden="true">${p}</svg>`;
const ICON = {
  pin: ic('<path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11z"/><circle cx="12" cy="10" r="2.3"/>'),
  walk: ic('<circle class="solid" cx="13" cy="4.2" r="1.9"/><path d="M9.5 21l2.2-6.200M11.7 14.800l2.6 2.4.9 3.800M8 11.400l2.4-3.2 3.4.6 1.4 3 2.6 1.200M10.4 8.200l1.3 6.6"/>'),
  train: ic('<rect x="5.5" y="3.5" width="13" height="14" rx="4"/><path d="M5.5 10.500h13M9 14.300h.01M15 14.300h.01M8.5 21l1.8-3.500M15.5 21l-1.8-3.5"/>'),
  bus: ic('<rect x="4.5" y="3.5" width="15" height="14" rx="3"/><path d="M4.5 11h15M8.2 14.500h.01M15.8 14.500h.01M7.5 17.500V20M16.5 17.500V20"/>'),
  car: ic('<path d="M4 17v-4.500l2-5.500h12l2 5.500V17zM4 12.500h16M6.5 17v2M17.5 17v2M7.5 14.800h.01M16.5 14.800h.01"/>'),
  flag: ic('<path d="M6 21V4"/><path class="solid" d="M6 4.500h11.500l-2.6 4 2.6 4H6z"/>'),
  plane: ic('<path d="M10.5 21l2-6.500L5 12.500V11l7.5.5L14 4.500h1.500l-.5 7.5 5 1v1.500l-5 .5 1.5 5H15l-2.5-3.5"/>'),
};
export const hmOf = ms => { const d = new Date(ms); return `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`; };
const mix = (a, b) => `color-mix(in srgb, ${a} 50%, ${b})`, mins = (a, b) => Math.round((b - a) / 60000), C = { start: 'var(--ink)', walk: 'var(--walk)', end: 'var(--cu)', ride: 'var(--cu)' };
const plat = p => { const m = /\[発\]\s*([^\s→]+)/.exec(p || ''); return m ? m[1] : /→/.test(p || '') ? '' : p || ''; };
/** 電車・バスの経路 → 並べるもの。name：行き先の名前 */
export function railItems(t, name) {
  const L = t.legs, out = [], first = L[0], end = L[L.length - 1], w0 = t.board && first.walk, leave = leaveAt(t);
  out.push({ type: 'start', time: hmOf(leave), title: 'いまの場所', sub: '出発' });
  if (t.board && (w0 || t.walk)) out.push({ type: 'walk', time: hmOf(leave), title: `歩く ${Math.max(1, Math.round(t.walk ? t.walk / 60 : first.min ?? mins(first.dep, first.arr)))}分`, sub: `${stopName(t.board.from)}まで` });
  L.forEach((l, i) => {
    if (i === 0 && w0) return; const a = L[i - 1], change = a && !a.walk && !l.walk || a && a.walk && i > 1;
    if (l.walk) { const n = l.min ?? mins(l.dep, l.arr); out.push({ type: 'walk', time: hmOf(l.dep), title: `歩く ${n}分`, sub: i === L.length - 1 ? `${name}まで` : `${stopName(l.to)}まで` }); return; }
    const m = mins(l.dep, l.arr), wait = a ? mins(a.arr, l.dep) : 0;
    out.push({ type: 'ride', note: change ? `${stopName(l.from)}で乗り換え${wait > 0 ? ` · ${wait}分待ち` : ''}` : '', time: hmOf(l.dep), end: hmOf(l.arr), minutes: m, color: l.color, icon: l.bus ? 'bus' : /空港|航空|ANA|JAL|便$/.test(l.line) ? 'plane' : 'train', title: l.line, small: l.dest, sub: `${stopName(l.from)} → ${stopName(l.to)}`, meta: [`${m}分`, plat(l.platform)].filter(Boolean), stops: l.bus ? l.stops.replace('駅', '停留所') : l.stops, list: [{ time: hmOf(l.dep), name: stopName(l.from), edge: 1 }, ...(l.stopList || []), { time: hmOf(l.arr), name: stopName(l.to), edge: 1 }], alert: l.alert, key: i });
  });
  out.push({ type: 'end', time: hmOf(t.arr), title: end && !end.walk && t.last ? stopName(t.last.to) : name, sub: end && !end.walk && t.last ? `到着。${name}まで歩く` : '到着' }); return out;
}
/** 車・徒歩（出発の画面） */
export const moveItems = (by, leave, arr, name, addr, text) => [{ type: 'start', time: hmOf(leave), title: 'いまの場所', sub: '出発' }, { type: 'ride', time: hmOf(leave), end: hmOf(arr), minutes: mins(leave, arr), icon: by, title: by === 'car' ? '車' : '歩く', sub: '', meta: text, list: [], key: 0 }, { type: 'end', time: hmOf(arr), title: name, sub: addr || '到着' }];
export function timeline(items, open = new Set(), id = '') {
  const col = (i, s) => { for (; i >= 0 && i < items.length; i += s) if (items[i].type === 'ride') return items[i].color || C.ride; return null; };
  items.forEach((x, i) => { x.c = x.color || C[x.type]; if (x.type === 'ride' || x.type === 'end') x.lc = x.c; else { const b = col(i - 1, -1), a = col(i + 1, 1) || C.end; x.lc = b ? mix(b, a) : a; } });
  return `<ol class="x-tl">${items.map((x, i) => {
    const p = items[i - 1], n = items[i + 1], h = x.type === 'ride' && x.minutes != null ? Math.max(72, Math.min(180, 40 + x.minutes * 3)) : 48, k = `${id}:${x.key}`, more = x.type === 'ride' && (x.list.length > 2 || x.stops), on = more && open.has(k);
    return (p ? `<li class="x-gap"><span></span><span class="x-dots" style="--from:${mix(p.lc, x.lc)};--to:${x.lc}"></span>${x.note ? `<p class="x-note">${esc(x.note)}</p>` : ''}</li>` : '') +
      `<li class="x-item ${x.type}${on ? ' open' : ''}" style="--c:${x.c}"><div class="x-t" style="height:${h}px"><span>${x.time || ''}</span>${x.end ? `<span class="end">${x.end}</span>` : ''}</div><div class="x-rail"><div class="x-pill" style="height:${h}px">${ICON[x.type === 'ride' ? x.icon : x.type === 'start' ? 'pin' : x.type === 'end' ? 'flag' : 'walk']}</div>${n ? `<span class="x-tail" style="--from:${x.lc};--to:${mix(x.lc, n.lc)}"></span>` : ''}</div>
      <div class="x-body"${more ? ` data-open="${esc(k)}" role="button" tabindex="0" aria-expanded="${on}"` : ''}><p class="x-title">${esc(x.title)}${x.small ? `<small>${esc(x.small)}</small>` : ''}</p>${x.sub ? `<p class="x-sub">${esc(x.sub)}</p>` : ''}${x.type === 'ride' ? `<ul class="x-meta">${x.meta.map(m => `<li>${esc(m)}</li>`).join('')}${x.alert ? `<li class="warn">${esc(x.alert)}</li>` : ''}${more ? `<li class="chip-btn">${esc(x.stops || `${x.list.length - 1}駅`)}<span class="chev">⌄</span></li>` : ''}</ul>${more ? `<ol class="x-stops">${x.list.map(s => `<li${s.edge ? ' class="edge"' : ''}><span class="x-stop-time">${esc(s.time || '')}</span><span>${esc(stopName(s.name))}</span></li>`).join('')}</ol>` : ''}` : ''}</div></li>`;
  }).join('')}</ol>`;
}
/** あと何分で出発 */
export function badge(at, now = Date.now()) { const l = Math.floor((at - now) / 60000); return l < -1 || l >= 1440 ? '' : l <= 0 ? '<span class="x-badge now">今すぐ出発</span>' : `<span class="x-badge${l <= 3 ? ' now' : ''}">あと${l >= 60 ? `${Math.floor(l / 60)}時間${l % 60 ? `${l % 60}分` : ''}` : `${l}分`}で出発</span>`; }
export const facts = a => `<ul class="x-facts">${a.filter(Boolean).map(t => `<li${/^!/.test(t) ? ' class="warn"' : ''}><b>${esc(t.replace(/^!/, ''))}</b></li>`).join('')}</ul>`;
/** 1行の候補（押すと、それに変わる） */
export const other = (i, colors, time, tags, meta) => `<button class="x-other" data-opt="${i}"><span class="x-stripe" style="--stripe:${(colors.length > 1 ? colors : [colors[0] || 'var(--cu)', colors[0] || 'var(--cu)']).join(', ')}"></span><span class="x-other-time">${time}</span>${tags ? `<span class="x-other-tags">${esc(tags)}</span>` : ''}<span class="x-other-meta">${esc(meta)}</span></button>`;
