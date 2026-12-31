// リンク保存アプリ。host（ひび手帳）がないとき（ブラウザ版）は、リンクを自分で貼りつけて足す
{
const $ = q => document.querySelector(q), esc = t => String(t ?? '').replace(/[&"<>']/g, c => '&#' + c.charCodeAt(0) + ';');
const HO = (() => { try { return parent !== window && parent.linksHost || null; } catch (e) { return null; } })(), call = o => HO && HO.native ? HO.call(o).catch(() => ({})) : Promise.resolve({}), buzz = k => { try { HO && HO.haptic(k); } catch (e) {} };
const KEY = 'hibi.links', arr = v => Array.isArray(v) ? v : [], str = (v, n = 400) => typeof v === 'string' ? v.slice(0, n) : '', uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
const web = u => { try { const x = new URL(String(u).trim()); return /^https?:$/.test(x.protocol) ? x.href : ''; } catch (e) { return ''; } };

/* ---- しまう所：文字は localStorage、絵は IndexedDB ---- */
let S = { items: [], g: ['デザイン', '読みもの', '動画', '行きたい'], k: ['あとで見る', '参考にしたい'], last: { g: '', k: [] } };
const load = () => { try { const r = JSON.parse(localStorage.getItem(KEY)); if (r && typeof r === 'object') S = { items: arr(r.items).filter(x => x && web(x.u)).map(x => ({ id: str(x.id, 40).replace(/\W/g, '') || uid(), u: web(x.u), t: str(x.t), g: str(x.g, 20), k: arr(x.k).map(v => str(v, 20)).filter(Boolean), m: str(x.m, 4000), at: +x.at || 0, r: Math.min(2.2, Math.max(.5, +x.r || 0)) || 0, im: !!x.im })), g: arr(r.g).map(v => str(v, 20)).filter(Boolean), k: arr(r.k).map(v => str(v, 20)).filter(Boolean), last: { g: str((r.last || {}).g, 20), k: arr((r.last || {}).k).map(v => str(v, 20)) } }; } catch (e) {} };
const save = () => { try { localStorage.setItem(KEY, JSON.stringify(S)); } catch (e) { say('しまえませんでした。iPhoneの空きを確かめてください'); return false; } call({ do: 'meta', g: S.g, k: S.k }); return true; };
let dbp = null; const db = () => dbp = dbp || new Promise((ok, no) => { const r = indexedDB.open('hibi-links', 1); r.onupgradeneeded = () => r.result.createObjectStore('im'); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const im = (mode, f) => db().then(d => new Promise((ok, no) => { const t = d.transaction('im', mode), q = f(t.objectStore('im')); t.oncomplete = () => ok(q && q.result); t.onerror = t.onabort = () => no(t.error); }));
const URLS = new Map(), pic = async id => { if (URLS.has(id)) return URLS.get(id); const b = await im('readonly', s => s.get(id)).catch(() => null); if (!b) return ''; const u = URL.createObjectURL(new Blob([b], { type: 'image/jpeg' })); URLS.set(id, u); return u; };
const bytes = b => Uint8Array.from(atob(b), c => c.charCodeAt(0)).buffer, unpic = id => { const u = URLS.get(id); if (u) URL.revokeObjectURL(u); URLS.delete(id); };
const setPic = async (x, r) => { if (!r || !r.img) return false; try { const b = bytes(r.img); await im('readwrite', s => s.put(b, x.id)); unpic(x.id); x.im = true; x.r = Math.min(2.2, Math.max(.5, r.w / r.h || 1)); return true; } catch (e) { return false; } };

/* ---- サイトの名前 ---- */
const SITE = [['x.com', 'X'], ['twitter.com', 'X'], ['instagram.com', 'Instagram'], ['threads.', 'Threads'], ['youtube.com', 'YouTube'], ['youtu.be', 'YouTube'], ['pinterest.', 'Pinterest'], ['pin.it', 'Pinterest'], ['tiktok.com', 'TikTok'], ['note.com', 'note'], ['wikipedia.org', 'Wikipedia'], ['amazon.', 'Amazon'], ['github.com', 'GitHub'], ['spotify.com', 'Spotify'], ['tabelog.com', '食べログ'], ['cookpad.com', 'クックパッド']];
const site = u => { let h = ''; try { h = new URL(u).hostname.replace(/^(www|m|mobile|jp)\./, ''); } catch (e) {} const s = SITE.find(([k]) => h === k || h.endsWith('.' + k) || k.endsWith('.') && (h.startsWith(k) || h.includes('.' + k))); return s ? s[1] : h; };

/* ---- 足す ---- */
const same = u => { try { const x = new URL(u); x.hash = ''; for (const k of [...x.searchParams.keys()]) if (/^(utm_|igsh|si$|s$|t$|ref|fbclid|gclid)/.test(k) && !(k === 't' || k === 's' && !/x\.com|twitter/.test(x.host))) x.searchParams.delete(k); return x.href.replace(/\/$/, ''); } catch (e) { return u; } };
async function put(r) {
  const u = web(r.u); if (!u) return null; const k = same(u); let x = S.items.find(v => same(v.u) === k); const was = !!x;
  if (!x) x = { id: uid(), u, t: '', g: '', k: [], m: '', r: 0, im: false }; else S.items.splice(S.items.indexOf(x), 1);
  if (r.t) x.t = str(r.t); if (r.g) x.g = str(r.g, 20); x.k = [...new Set([...x.k, ...arr(r.k).map(v => str(v, 20)).filter(Boolean)])]; if (r.m) x.m = x.m && x.m !== r.m ? x.m + '\n' + str(r.m, 4000) : str(r.m, 4000); x.at = +r.at || Date.now();
  if (x.g && !S.g.includes(x.g)) S.g.push(x.g); for (const v of x.k) if (!S.k.includes(v)) S.k.push(v);
  await setPic(x, r); const i = S.items.findIndex(v => v.at <= x.at); S.items.splice(i < 0 ? S.items.length : i, 0, x); return { x, was };
}
// 共有から入れたものを受け取る。しまえたものだけ、置き場から消す
let taking = false; async function take() {
  if (taking) return; taking = true; let n = 0; try { for (let k = 0; k < 20; k++) { const l = arr((await call({ do: 'take' })).list); if (!l.length) break; const ok = []; for (const r of l.sort((a, b) => a.at - b.at)) { await put(r); ok.push(r.file); n++; } if (!save()) break; await call({ do: 'done', files: ok }); } } catch (e) { console.error(e); } taking = false;
  if (n) { draw(); say(n === 1 ? '共有から1件入りました' : `共有から${n}件入りました`); } fill();
}
// 題名や絵がまだのものを、あとから調べる（1回開くたびに少しだけ）
let filling = false; const tried = new Set(); async function fill() {
  if (filling || !HO || !HO.native) return; filling = true; try { for (const x of S.items.filter(v => (!v.im || !v.t) && !tried.has(v.id)).slice(0, 4)) { tried.add(x.id); const r = await call({ do: 'look', url: x.u }); if (!S.items.includes(x)) continue; const a = !x.t && r.t; if (a) x.t = str(r.t); if (!x.im && await setPic(x, r) || a) { save(); if (!sheet) draw(); } } } finally { filling = false; }
}

/* ---- 一覧 ---- */
let F = { g: '', k: '', s: '', q: '' }, sheet = '', io = null, cur = null;
const hit = x => (!F.g || x.g === F.g) && (!F.k || x.k.includes(F.k)) && (!F.s || site(x.u) === F.s) && (!F.q || F.q.toLowerCase().split(/\s+/).every(w => (x.t + ' ' + x.m + ' ' + x.k.join(' ') + ' ' + x.g + ' ' + site(x.u) + ' ' + x.u).toLowerCase().includes(w)));
const pict = (x, st = '', c = '') => `<span class="im ${c}" style="${st}" data-im="${x.im ? x.id : ''}"><i>${esc(site(x.u))}</i></span>`;
const watch = el => el.querySelectorAll('[data-im]:not([data-im=""])').forEach(e => { if (el.id === 'ma') io.observe(e); else show(e); });
async function show(e) { const u = await pic(e.dataset.im); if (!u || !e.isConnected) return; const i = new Image(); i.alt = ''; i.onload = () => i.classList.add('ok'); i.src = u; e.append(i); }
function draw(top) {
  const used = S.g.filter(g => S.items.some(x => x.g === g)); if (F.g && !used.includes(F.g)) F.g = '';
  $('#tb .x').innerHTML = S.items.length ? ['', ...used].map(g => `<button data-g="${esc(g)}" aria-pressed="${g === F.g}">${esc(g) || 'すべて'}</button>`).join('') : '';
  const l = S.items.filter(hit), n = innerWidth > 700 ? 4 : 2, c = Array.from({ length: n }, () => []), h = Array(n).fill(0);
  for (const x of l) { const r = x.im && x.r || 1.5, j = h.indexOf(Math.min(...h)); h[j] += 1 / r + .36; c[j].push(`<button class="c" data-i="${x.id}">${pict(x, `aspect-ratio:${r}`)}<b>${esc(x.t || x.u.replace(/^https?:\/\/(www\.)?/, ''))}</b><small>${esc(site(x.u))}</small></button>`); }
  if (io) io.disconnect(); io = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { io.unobserve(e.target); show(e.target); } }), { root: $('#s'), rootMargin: '600px' });
  $('#ma').innerHTML = l.length ? c.map(x => `<div>${x.join('')}</div>`).join('') : S.items.length ? '<div class="no"><p>あてはまるものがありません</p></div>' : `<div class="no"><b>見つけたリンクを、ここに</b><p>${HO && HO.native ? 'どのアプリからでも、共有で入れられます' : '右下の＋から、リンクを貼りつけて足せます'}</p>${HO && HO.native ? '<ol><li><svg viewBox="0 0 24 24"><path d="M12 3v12M7.500 7.500 12 3l4.500 4.500"/><path d="M5 12.500V19a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6.500"/></svg>アプリの「共有」を押す</li><li><svg viewBox="0 0 24 24"><g fill="currentColor" stroke="none"><circle cx="5" cy="12" r="1.800"/><circle cx="12" cy="12" r="1.800"/><circle cx="19" cy="12" r="1.800"/></g></svg>アプリの列から「ひび手帳」</li></ol>' : ''}</div>`;
  watch($('#ma')); if (top) $('#s').scrollTop = 0; const w = [F.q, F.k && '# ' + F.k, F.s].filter(Boolean).join('・'), t = $('#fi span'); t.textContent = w || 'さがす'; $('#fi').classList.toggle('on', !!w);
}

/* ---- 下から出る板 ---- */
const open = (k, h) => { const again = sheet === k; sheet = k; $('#sh').innerHTML = h; if (!again) $('#sh').scrollTop = 0; document.body.classList.add('on'); watch($('#sh')); };
const off = () => { if (!sheet) return false; if (sheet === 'item') keepItem(); if (sheet === 'edit') keepEdit(); sheet = ''; cur = null; document.activeElement.blur(); document.body.classList.remove('on'); draw(); return true; };
const chips = (l, on, d, t, plus) => `<div class="cp ${t ? 't' : ''}">${l.map(x => `<button data-${d}="${esc(x)}" aria-pressed="${on(x)}">${t ? '# ' : ''}${esc(x)}</button>`).join('')}${plus ? `<button class="pl" data-plus="${d}" aria-label="${t ? 'タグ' : 'ジャンル'}を足す"><svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg></button>` : ''}</div>`;
const find = () => { const s = [...new Set(S.items.map(x => site(x.u)))].slice(0, 24); open('find', `<div class="hd"><button data-a="clear">もどす</button><span>さがす</span><button data-a="off">閉じる</button></div><input class="f" id="q" type="search" enterkeyhint="search" autocomplete="off" placeholder="題名・メモ・タグ" value="${esc(F.q)}" aria-label="題名・メモ・タグ">${S.k.length ? '<h3>タグ</h3>' + chips(S.k, x => x === F.k, 'fk', 1) : ''}${s.length ? '<h3>サイト</h3>' + chips(s, x => x === F.s, 'fs') : ''}<h3></h3><button class="wd go" data-a="off">${S.items.filter(hit).length}件を見る</button><div class="two" style="grid-template-columns:1fr"><button class="wd" data-a="edit">ジャンルとタグを直す</button></div>`); };
let N = null; const add = () => { N = N || { u: '', t: '', g: '', k: [], m: '', r: null, busy: false }; const L = S.last, ok = !!web(N.u); open('add', `<div class="hd"><button data-a="off">やめる</button><span>足す</span><button class="go" data-a="save" ${ok ? '' : 'disabled'}>保存</button></div><input class="f" id="u" type="url" inputmode="url" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="https://" value="${esc(N.u)}" aria-label="リンク">${ok ? '' : '<div class="two" style="grid-template-columns:1fr"><button class="wd" data-a="paste">コピーしたリンクを貼りつける</button></div>'}${ok ? `<div class="lk"><span class="im">${N.r && N.r.img ? `<img class="ok" alt="" src="data:image/jpeg;base64,${N.r.img}">` : ''}</span><span><b>${esc(N.t || (N.busy ? '調べています' : site(N.u)))}</b><small>${esc(site(N.u))}</small></span></div>` : ''}${ok && (L.g || L.k.length) ? `<div class="two" style="grid-template-columns:1fr"><button class="wd" data-a="again">前と同じところへ（${esc([L.g, ...L.k.map(x => '# ' + x)].filter(Boolean).join(' '))}）</button></div>` : ''}<h3>ジャンル</h3>${chips(S.g, x => x === N.g, 'ng', 0, 1)}<h3>タグ</h3>${chips(S.k, x => N.k.includes(x), 'nk', 1, 1)}<h3>メモ</h3><textarea class="f" id="m" rows="2" placeholder="気づいたこと" aria-label="メモ">${esc(N.m)}</textarea>`); };
async function look() { const u = web(N.u); if (!u || N.seen === u) return; N.seen = u; N.busy = true; N.r = null; N.t = ''; const n = N; add(); const r = await call({ do: 'look', url: u }); if (n !== N || n.seen !== u) return; n.busy = false; n.r = r; n.t = str(r.t); if (sheet === 'add') { const f = document.activeElement; if (f && f.id === 'm') n.m = f.value; add(); if (f && f.id === 'm') { const m = $('#m'); m.focus(); m.setSelectionRange(m.value.length, m.value.length); } } }
async function finish() { const n = N; if (!n || !web(n.u)) return; if (n.busy) n.seen = ''; S.last = { g: n.g, k: [...n.k] }; const r = await put({ u: n.u, t: n.t, g: n.g, k: n.k, m: n.m, ...(n.r && n.r.img ? { img: n.r.img, w: n.r.w, h: n.r.h } : {}) }); save(); N = null; off(); F = { g: '', k: '', s: '', q: '' }; draw(1); buzz('success'); if (r) say(r.was ? '前に保存したものを、いちばん上に出しました' : '保存しました'); fill(); }
const item = x => { cur = x; const r = x.im && x.r || 1.5; open('item', `<div class="hd"><button data-a="off">閉じる</button><span></span><button class="go" data-a="go">開く</button></div>${pict(x, `aspect-ratio:${r};width:min(100%, calc(44vh * ${r}))`, 'dt')}<textarea class="tt" id="t" rows="1" aria-label="題名" placeholder="題名">${esc(x.t)}</textarea><p class="sm">${esc(site(x.u))}　${new Date(x.at).toLocaleDateString('ja-JP')}</p><h3>ジャンル</h3>${chips(S.g, v => v === x.g, 'ig', 0, 1)}<h3>タグ</h3>${chips(S.k, v => x.k.includes(v), 'ik', 1, 1)}<h3>メモ</h3><textarea class="f" id="im" rows="2" placeholder="気づいたこと" aria-label="メモ">${esc(x.m)}</textarea><div class="two" style="margin-top:20px"><button class="wd" data-a="copy">リンクをコピー</button><button class="wd rd" data-a="del">消す</button></div>`); grow(); };
const grow = () => { for (const e of document.querySelectorAll('.tt,textarea.f')) { e.style.height = 'auto'; e.style.height = e.scrollHeight + 'px'; } };
function keepItem() { if (!cur || !S.items.includes(cur)) return; const t = $('#t').value.trim().replace(/\s*\n\s*/g, ' '), m = $('#im').value.trim(); if (t !== cur.t || m !== cur.m) { cur.t = t; cur.m = m; save(); } }
const edit = () => { const row = (k, v, i) => `<div class="gr"><input value="${esc(v)}" maxlength="20" data-e="${k}" data-was="${esc(v)}" aria-label="名前"><button data-up="${k}:${i}" aria-label="上へ" ${i ? '' : 'disabled'}><svg viewBox="0 0 24 24"><path d="m6 15 6-6 6 6"/></svg></button><button data-rm="${k}:${i}" aria-label="消す"><svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></svg></button></div>`; open('edit', `<div class="hd"><span></span><span>ジャンルとタグ</span><button data-a="off">できた</button></div><p class="sm">消しても、保存したリンクは残ります。</p><h3>ジャンル</h3>${S.g.map((v, i) => row('g', v, i)).join('')}<h3>タグ</h3>${S.k.map((v, i) => row('k', v, i)).join('')}`); };
function keepEdit() { let ch = 0; for (const e of document.querySelectorAll('[data-e]')) { const k = e.dataset.e, a = e.dataset.was, b = e.value.replace(/^[\s#＃]+|\s+$/g, ''); if (!b || a === b) continue; ch = 1; const l = S[k], i = l.indexOf(a); if (l.includes(b)) l.splice(i, 1); else l[i] = b; for (const x of S.items) if (k === 'g') { if (x.g === a) x.g = b; } else if (x.k.includes(a)) x.k = [...new Set(x.k.map(v => v === a ? b : v))]; if (k === 'g' && S.last.g === a) S.last.g = b; if (k === 'k') S.last.k = S.last.k.map(v => v === a ? b : v); if (F[k] === a) F[k] = b; e.dataset.was = b; } if (ch) save(); }

let tst = 0; function say(t, un) { const e = $('#ts'); e.textContent = t; if (un) { const b = document.createElement('button'); b.textContent = '戻す'; b.onclick = () => { un(); e.className = 'of'; }; e.append(b); } e.className = ''; clearTimeout(tst); tst = setTimeout(() => e.className = 'of', un ? 5000 : 2400); }
// 新しいジャンル・タグの名前は、その場の入力らんで
function plus(d, b) { const i = document.createElement('input'); i.className = 'f'; i.style.cssText = 'width:150px;min-height:40px;height:40px;padding:0 16px;border-radius:20px'; i.maxLength = 20; i.placeholder = '新しい名前'; i.enterKeyHint = 'done'; b.replaceWith(i); i.focus(); let done = 0; const end = () => { if (done) return; done = 1; const v = i.value.replace(/^[\s#＃]+|\s+$/g, ''), g = d[1] === 'g'; if (v) { const l = g ? S.g : S.k; if (!l.includes(v)) l.push(v); pick(d, v, 1); save(); } else again(); }; i.onblur = end; i.onkeydown = e => { if (e.key === 'Enter' && !e.isComposing) i.blur(); }; }
const again = () => sheet === 'add' ? add() : sheet === 'item' ? item(cur) : 0;
function pick(d, v, on) { if (sheet === 'item') keepItem(); else if (N && $('#m')) N.m = $('#m').value; const o = d[0] === 'n' ? N : cur; if (!o) return; if (d[1] === 'g') o.g = !on && o.g === v ? '' : v; else o.k = o.k.includes(v) && !on ? o.k.filter(x => x !== v) : [...new Set([...o.k, v])]; if (d[0] === 'i') save(); buzz('light'); const y = $('#sh').scrollTop; again(); $('#sh').scrollTop = y; }

document.addEventListener('click', async e => {
  if (e.target.id === 'dim') { if (sheet === 'add') N = null; return off(); } const b = e.target.closest('button'); if (!b) return; const d = b.dataset;
  if (b.id === 'fi') find(); else if (b.id === 'ad') { N = null; add(); } else if ('g' in d) { F.g = d.g; draw(1); buzz('light'); b.parentNode && [...$('#tb .x').children].find(x => x.dataset.g === F.g)?.scrollIntoView({ inline: 'center', block: 'nearest' }); }
  else if (d.i) { const x = S.items.find(v => v.id === d.i); if (x) item(x); }
  else if ('fk' in d || 'fs' in d) { const k = 'fk' in d ? 'k' : 's', v = k === 'k' ? d.fk : d.fs; F[k] = F[k] === v ? '' : v; F.q = $('#q').value.trim(); draw(1); find(); }
  else if (d.plus) { if (N && $('#m')) N.m = $('#m').value; plus(d.plus, b); } else for (const k of ['ng', 'nk', 'ig', 'ik']) if (k in d) return pick(k, d[k]);
  if (d.up || d.rm) { keepEdit(); const [k, i] = (d.up || d.rm).split(':'), l = S[k]; if (d.up) [l[i - 1], l[i]] = [l[i], l[i - 1]]; else { const v = l.splice(i, 1)[0]; for (const x of S.items) if (k === 'g') { if (x.g === v) x.g = ''; } else x.k = x.k.filter(t => t !== v); if (F[k] === v) F[k] = ''; if (k === 'g' && S.last.g === v) S.last.g = ''; if (k === 'k') S.last.k = S.last.k.filter(t => t !== v); } save(); const y = $('#sh').scrollTop; edit(); $('#sh').scrollTop = y; }
  switch (d.a) {
    case 'off': if (sheet === 'add') N = null; off(); break;
    case 'clear': F = { g: F.g, k: '', s: '', q: '' }; draw(1); find(); break;
    case 'edit': edit(); break;
    case 'save': if ($('#m')) N.m = $('#m').value; finish(); break;
    case 'again': if ($('#m')) N.m = $('#m').value; N.g = S.last.g; N.k = [...S.last.k]; finish(); break;
    case 'paste': try { const t = await navigator.clipboard.readText(), u = web((t.match(/https?:\/\/\S+/) || [t])[0]); if (!u) return say('コピーした中に、リンクがありません'); N.u = u; look(); if (!N.busy) add(); } catch (x) { say('上の欄を長押しして、ペーストしてください'); $('#u') && $('#u').focus(); } break;
    case 'go': { const u = cur.u; buzz('light'); if (HO) HO.open(u); else window.open(u, '_blank', 'noopener'); break; }
    case 'copy': say((HO ? await HO.copy(cur.u) : await navigator.clipboard.writeText(cur.u).then(() => 1, () => 0)) ? 'コピーしました' : 'コピーできませんでした'); break;
    case 'del': { const x = cur, i = S.items.indexOf(x); keepItem(); S.items.splice(i, 1); save(); cur = null; sheet = 'x'; off(); buzz('light'); let back = 0; say('消しました', () => { back = 1; S.items.splice(Math.min(i, S.items.length), 0, x); save(); draw(); }); setTimeout(() => { if (!back) { im('readwrite', s => s.delete(x.id)).catch(() => {}); unpic(x.id); } }, 5400); break; }
  }
});
document.addEventListener('input', e => { const t = e.target; if (t.id === 'q') { F.q = t.value.trim(); draw(1); $('#sh .wd').textContent = `${S.items.filter(hit).length}件を見る`; } else if (t.id === 'u') { const was = !!web(N.u); N.u = t.value; const m = t.value.match(/https?:\/\/\S+/); if (m && web(m[0])) { N.u = m[0]; clearTimeout(t._t); t._t = setTimeout(() => { if (N && $('#m')) N.m = $('#m').value; look(); }, 700); } if (was !== !!web(N.u)) document.querySelector('[data-a=save]').disabled = !web(N.u); } else if (t.tagName === 'TEXTAREA') grow(); });
document.addEventListener('keydown', e => { if (e.key === 'Enter' && !e.isComposing && ['q', 'u', 't'].includes(e.target.id)) { e.preventDefault(); if (e.target.id === 'q') off(); else e.target.blur(); } });
// 板を下へ引いて閉じる
{ const s = $('#sh'); let y0 = 0, t0 = 0, on = 0; s.addEventListener('touchstart', e => { on = s.scrollTop <= 0 && !e.target.closest('textarea,input') ? 1 : 0; y0 = e.touches[0].clientY; t0 = e.timeStamp; }, { passive: true }); s.addEventListener('touchmove', e => { const d = e.touches[0].clientY - y0; if (!on || on === 1 && d < 8) { if (d < -4) on = 0; return; } on = 2; e.preventDefault(); s.style.transition = 'none'; s.style.transform = `translateY(${Math.max(0, d)}px)`; }, { passive: false }); s.addEventListener('touchend', e => { if (on !== 2) return; on = 0; const d = e.changedTouches[0].clientY - y0; s.style.transition = s.style.transform = ''; if (d > 120 || d > 30 && d / (e.timeStamp - t0) > .6) { if (sheet === 'add') N = null; off(); } }); }

window.linksBack = () => { if (!sheet) return false; if (sheet === 'add') N = null; return off(); };
window.linksOn = on => { if (on) { take(); call({ do: 'meta', g: S.g, k: S.k }); } else { if (sheet) { if (sheet === 'item') keepItem(); if (sheet === 'edit') keepEdit(); } } };
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && HO && HO.shown()) take(); });
let ww = innerWidth > 700; addEventListener('resize', () => { if (ww !== innerWidth > 700) { ww = !ww; draw(); } });
load(); draw(); window.__l = { get S() { return S; }, put, draw, save };
}
