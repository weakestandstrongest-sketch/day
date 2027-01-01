// kotozute（翻訳）。host（ひび手帳）がないとき（ブラウザ版）は、訳すところだけ使えない
{
const $ = q => document.querySelector(q), esc = t => String(t ?? '').replace(/[&"<>']/g, c => '&#' + c.charCodeAt(0) + ';'), calm = matchMedia('(prefers-reduced-motion:reduce)').matches;
const HO = (() => { try { return parent !== window && parent.wordHost || null; } catch (e) { return null; } })(), dev = o => HO && HO.native ? HO.dev(o) : Promise.reject(new Error('none')), buzz = k => { try { HO && HO.haptic(k); } catch (e) {} };
const KEY = 'hibi.words', str = (v, n = 6000) => typeof v === 'string' ? v.slice(0, n) : '';
// 言葉：[記号, 日本語の名前, AI に渡す英語の名前]
const LG = [['ja', '日本語', 'Japanese'], ['en', '英語', 'English'], ['ko', '韓国語', 'Korean'], ['zh', '中国語（簡体字）', 'Chinese'], ['zh-Hant', '中国語（繁体字）', 'Traditional Chinese'], ['fr', 'フランス語', 'French'], ['es', 'スペイン語', 'Spanish'], ['de', 'ドイツ語', 'German'], ['it', 'イタリア語', 'Italian'], ['pt', 'ポルトガル語', 'Portuguese'], ['ru', 'ロシア語', 'Russian'], ['th', 'タイ語', 'Thai'], ['vi', 'ベトナム語', 'Vietnamese'], ['id', 'インドネシア語', 'Indonesian'], ['ar', 'アラビア語', 'Arabic'], ['hi', 'ヒンディー語', 'Hindi'], ['tr', 'トルコ語', 'Turkish'], ['uk', 'ウクライナ語', 'Ukrainian'], ['pl', 'ポーランド語', 'Polish'], ['nl', 'オランダ語', 'Dutch']];
const nm = c => (LG.find(l => l[0] === c) || [0, ''])[1], ok = c => LG.some(l => l[0] === c), short = c => nm(c).replace(/（.*/, c === 'zh-Hant' ? '（繁体）' : '');
const AI = { file: 'Hy-MT3-1.8B-Q4_K_M.gguf', url: 'https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/main/Hy-MT3-1.8B-Q4_K_M.gguf', gb: '約1.35GB' };

let W = { from: 'auto', to: 'ja', other: 'en', keep: [], ai: true, tip: true, text: '' };
try { const r = JSON.parse(localStorage.getItem(KEY)); if (r && typeof r === 'object') W = { from: ok(r.from) ? r.from : 'auto', to: ok(r.to) ? r.to : 'ja', other: ok(r.other) && r.other !== 'ja' ? r.other : 'en', keep: (Array.isArray(r.keep) ? r.keep : []).filter(x => x && str(x.s) && str(x.d)).map(x => ({ s: str(x.s), d: str(x.d, 12000), f: ok(x.f) ? x.f : 'en', t: ok(x.t) ? x.t : 'ja', at: +x.at || 0 })), ai: r.ai !== false, tip: r.tip !== false, text: str(r.text) }; } catch (e) {}
const save = () => { try { localStorage.setItem(KEY, JSON.stringify(W)); return true; } catch (e) { say('しまえませんでした。iPhoneの空きを確かめてください'); return false; } };
let tsT; const say = t => { $('#ts').textContent = t; $('#ts').classList.remove('of'); clearTimeout(tsT); tsT = setTimeout(() => $('#ts').classList.add('of'), 3200); };

/* ---- どの言葉か ---- */
let seen = 'en';
function script(t) {
  const n = r => (t.match(r) || []).length; if (n(/[\u3041-\u30ff]/g)) return 'ja'; if (n(/[\uac00-\ud7a3\u3131-\u318e]/g)) return 'ko';
  if (n(/[\u4e00-\u9fff]/g)) return W.to === 'ja' ? /[們這說國學會對時個來為過還請嗎麼點電話]/.test(t) ? 'zh-Hant' : 'zh' : 'ja'; // かなのない漢字だけの文は、訳す先が日本語なら中国語
  if (n(/[\u0e00-\u0e7f]/g)) return 'th'; if (n(/[\u0600-\u06ff]/g)) return 'ar'; if (n(/[\u0900-\u097f]/g)) return 'hi'; if (n(/[\u0400-\u04ff]/g)) return /[іїєґ]/i.test(t) ? 'uk' : 'ru'; return '';
}
async function guess(t) { if (W.from !== 'auto') return W.from; const s = script(t); if (s) return s; if (t.trim().length < 4) return W.other === 'ko' || W.other.startsWith('zh') ? 'en' : W.other; try { const r = await dev({ do: 'guess', text: t.slice(0, 400) }); if (ok(r.lang)) return r.lang; } catch (e) {} return 'en'; }
// 訳す先と同じ言葉を打ったら、向きが自動で変わる（日本語を打てば、さっきまでの相手の言葉へ）
const goal = f => f === W.to ? (f === 'ja' ? W.other : 'ja') : W.to;

/* ---- 訳す ---- */
let seq = 0, timer = 0, busy = false, out = '', way = ['', ''], has = { ai: false, apple: '' }, load = null, need = false, cache = new Map();
const src = $('#sr'), dst = $('#dt'), aiOn = () => has.ai && W.ai;
const size = () => { let n = 0; for (const c of src.value.length > out.length * 1.4 ? src.value : out) n += /[\u2e80-\uffef]/.test(c) ? 1 : .55; return n < 15 ? 38 : n < 30 ? 33 : n < 56 ? 28 : n < 110 ? 23 : 19; };
function fit() { const z = size(); dst.style.fontSize = z + 'px'; src.style.fontSize = Math.max(17, Math.round(z * (src.value ? .84 : .9))) + 'px'; src.style.height = 'auto'; src.style.height = src.scrollHeight + 'px'; }
function soon(ms = 420) { clearTimeout(timer); timer = setTimeout(go, ms); }
async function go() {
  clearTimeout(timer); const me = ++seq, t = src.value.trim(); W.text = src.value; save(); need = false; hush();
  if (busy) { if (HO && HO.native) HO.ai({ do: 'stop' }).catch(() => {}); }
  if (!t) { out = ''; busy = false; dst.textContent = ''; dst.classList.remove('old'); way = ['', '']; draw(); return; }
  const f = await guess(t); if (me !== seq) return; const to = goal(f); way = [f, to]; if (f !== 'ja') W.other = f; else if (to !== 'ja') W.other = to; draw();
  const key = [aiOn() ? 'ai' : 'ap', f, to, t].join('\n'); if (cache.has(key)) { out = cache.get(key); busy = false; dst.classList.remove('old'); dst.textContent = out; draw(); return; }
  busy = true; dst.classList.toggle('old', !!out); draw();
  try {
    const r = aiOn() ? await byAI(me, t, f, to) : await byApple(t, f, to); if (me !== seq) return;
    if (!r) throw new Error('empty'); out = r; cache.set(key, r); if (cache.size > 40) cache.delete(cache.keys().next().value); dst.classList.remove('old'); if (dst.textContent !== r) dst.innerHTML = `<i>${esc(r)}</i>`;
  } catch (e) { if (me !== seq) return; out = ''; dst.textContent = ''; dst.classList.remove('old'); if (e.message === 'data') need = 'data'; else need = e.message && !/^(none|empty)$/.test(e.message) ? e.message : HO && HO.native ? 'いまは訳せませんでした。もう一度ためしてください' : '訳せるのは、iPhoneのアプリ版だけです'; }
  busy = false; draw();
}
async function byApple(t, f, to) { if (has.apple === 'old') throw new Error('iPhoneの翻訳は、iOS 18から使えます。下の「AIを入れる」なら、いまのままで訳せます'); const r = await dev({ do: 'apple', text: t, from: f, to }); if (r.need) throw new Error('data'); if (r.err) throw new Error(r.err); return str(r.text, 20000); }
// 長い文は、段落の切れ目で分けて順番に
const parts = t => { const o = []; for (const l of t.split('\n')) { const p = l.length > 900 ? l.match(/[^。．.!?！？]+[。．.!?！？]*\s*/g) || [l] : [l]; p.forEach((x, i) => { const n = i ? '' : '\n'; if (o.length && (o[o.length - 1] + n + x).length < 700) o[o.length - 1] += n + x; else o.push(x); }); } return o.filter(x => x.trim()); };
const ask = (t, f, to) => `<｜hy_begin▁of▁sentence｜><｜hy_User｜>Translate the following text into ${LG.find(l => l[0] === to)[2]}. Note that you should only output the translated result without any additional explanation:\n\n${t.replace(/<｜[^｜]*｜>/g, '')}<｜hy_Assistant｜>`;
let live = null;
async function byAI(me, t, f, to) {
  load = load || HO.ai({ do: 'load', file: AI.file }).finally(() => { load = null; }); await load; if (me !== seq) return '';
  let all = '';
  for (const p of parts(t)) {
    let got = ''; const id = me + '.' + all.length; live = { id, add: x => { got += x; if (me !== seq) return; out = (all ? all + '\n' : '') + got.trimStart(); dst.classList.remove('old'); dst.textContent = out; fit(); } };
    await HO.ai({ do: 'ask', id, prompt: ask(p, f, to), maxTokens: Math.min(1800, Math.round(p.length * 3) + 80) }); if (me !== seq) return ''; all += (all ? '\n' : '') + got.trim();
  }
  live = null; return all;
}

/* ---- 画面 ---- */
const IX = { spk: '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500zM15.500 9a4.200 4.200 0 0 1 0 6M18 6.500a8 8 0 0 1 0 11"/>', stop: '<rect x="7" y="7" width="10" height="10" rx="2.500" fill="currentColor"/>', cp: '<rect x="8.500" y="8.500" width="11" height="11.500" rx="2.500"/><path d="M15.500 5.500a2 2 0 0 0-2-2H6.500a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2"/>', st: '<path d="m12 4 2.500 5.200 5.700.800-4.100 4 1 5.700-5.100-2.700-5.100 2.700 1-5.700-4.100-4 5.700-.800z"/>', mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.500 11.500a6.500 6.500 0 0 0 13 0M12 18v3"/>', ck: '<path d="m5 12.500 4.500 4.500L19 7.500"/>', x: '<path d="M7 7l10 10M17 7 7 17"/>' }, ic = n => `<svg viewBox="0 0 24 24" aria-hidden="true">${IX[n]}</svg>`;
let talking = false, hear = '', dl = null, sheet = '';
const kept = () => W.keep.find(k => k.s === src.value.trim() && k.d === out);
function draw() {
  const t = src.value.trim(), ty = document.activeElement === src; document.body.classList.toggle('has', !!t); document.body.classList.toggle('ty', ty); document.body.classList.toggle('he', !!hear);
  $('#cp').textContent = t && way[0] ? nm(way[0]) : ''; $('#kb').hidden = ty || !!t; $('#cl').hidden = !t; $('#dn').hidden = !ty;
  const f = W.from === 'auto' ? (t && way[0] ? way[0] : '') : W.from; $('#la').textContent = f ? short(f) : '自動'; $('#lz').textContent = short(t && way[1] ? way[1] : W.to === W.from ? goal(W.from) : W.to);
  $('#ac').innerHTML = out && !busy ? `<button data-a="say">${ic(talking ? 'stop' : 'spk')}${talking ? '止める' : '聞く'}</button><button data-a="copy">${ic('cp')}コピー</button><button data-a="keep" class="${kept() ? 'on' : ''}">${ic('st')}${kept() ? '残した' : '残す'}</button>` : '';
  $('#no').innerHTML = need === 'data' ? `${esc(nm(way[0]))}と${esc(nm(way[1]))}の言葉のデータが、まだ入っていません。1回入れれば、電波がなくても訳せます。<br><button data-a="data">データを入れる</button>` : need ? esc(need) : !t && !hear ? (has.ai || !W.tip || !HO || !HO.native ? '' : `いまは、iPhoneの翻訳で訳します。AIを入れると、会話や歌詞がもっと自然な訳になります（${AI.gb}）。<br><button data-a="ai">${dl ? '入れています' : 'AIを入れる'}</button><button data-a="tip">いまはいい</button>`) : '';
  $('#mi').innerHTML = ic(hear ? 'stop' : 'mic'); $('#mi').setAttribute('aria-label', hear ? '聞くのをやめる' : '話す'); $('#ty').textContent = hear ? short(hear) + 'を聞いています' : '文字を入れる'; fit();
}
src.oninput = () => { draw(); soon(aiOn() ? 520 : 300); }; src.onfocus = draw; src.onblur = () => setTimeout(draw, 40);
$('#ty').onclick = () => { if (hear) return deaf(); src.focus(); src.setSelectionRange(src.value.length, src.value.length); };
$('#dn').onclick = () => src.blur(); $('#cl').onpointerdown = e => e.preventDefault(); $('#cl').onclick = () => { src.value = ''; out = ''; go(); };
$('#pg').onclick = e => { if (e.target === $('#pg') && !hear) src.value ? src.blur() : src.focus(); };
// 入れかえ：自動のときは、日本語とのあいだなら、訳した文を上へ移すだけで向きが変わる
let turn = 0; $('#sw').onclick = () => {
  buzz('light'); turn += 180; $('#sw svg').style.transform = `rotate(${turn}deg)`; const f = way[0] || (W.from === 'auto' ? W.other : W.from), to = way[1] || goal(f);
  const a = $('#la'), z = $('#lz'), d = z.offsetLeft - a.offsetLeft; if (W.from === 'auto' && src.value.trim() && (f === 'ja' || to === 'ja')) W.to = 'ja'; else { W.to = f; W.from = W.from === 'auto' && src.value.trim() ? 'auto' : to; } if (f !== 'ja') W.other = f; else if (to !== 'ja') W.other = to; if (out && !busy) src.value = out; out = ''; way = ['', '']; go(); draw();
  if (!calm) for (const [b, x] of [[a, d], [z, -d]]) b.animate([{ transform: `translateX(${x}px)` }, { transform: 'none' }], { duration: 420, easing: 'cubic-bezier(.32,.72,0,1)' });
};
const hush = () => { if (talking) { talking = false; dev({ do: 'hush' }).catch(() => {}); } };
const act = {
  say: () => { if (talking) { hush(); return draw(); } talking = true; draw(); dev({ do: 'say', text: out, lang: way[1] }).then(r => { if (r && r.err) { talking = false; draw(); say(r.err); } }).catch(() => { talking = false; draw(); }); },
  copy: () => { try { HO ? HO.copy(out) : navigator.clipboard.writeText(out); buzz('light'); say('コピーしました'); } catch (e) { say('コピーできませんでした'); } },
  keep: () => { const k = kept(); if (k) W.keep = W.keep.filter(x => x !== k); else W.keep.unshift({ s: src.value.trim(), d: out, f: way[0], t: way[1], at: Date.now() }); if (save()) buzz('light'); draw(); },
  data: async () => { const w = way; try { const r = await dev({ do: 'data', from: w[0], to: w[1] }); if (r.ok) go(); else if (r.err) say(r.err); } catch (e) { say('入れられませんでした'); } },
  ai: () => getAI(), tip: () => { W.tip = false; save(); draw(); say('あとから入れるときは、下の言葉の名前を押してください'); },
  drop: async () => { await HO.ai({ do: 'off' }).catch(() => {}); await HO.remove(AI.file).catch(() => {}); has.ai = false; cache.clear(); open(sheet); go(); say('AIのデータを消しました'); },
  useai: () => { if (!has.ai) return getAI(); W.ai = true; save(); open(sheet); go(); }, useap: () => { W.ai = false; save(); open(sheet); go(); }, stop: () => HO.cancel(AI.file).catch(() => {}),
};
document.addEventListener('click', e => { const b = e.target.closest('[data-a]'); if (b && act[b.dataset.a]) act[b.dataset.a](b); });
async function getAI() { if (dl || !HO || !HO.native) return; dl = { p: 0 }; draw(); if (sheet && sheet !== 'keep') open(sheet); try { await HO.download({ url: AI.url, file: AI.file }); has.ai = true; W.ai = true; save(); say('AIが入りました'); cache.clear(); if (src.value.trim()) go(); } catch (e) { say(e && e.code === 'CANCELLED' ? 'やめました' : e && e.message || '入れられませんでした'); } dl = null; draw(); if (sheet && sheet !== 'keep') open(sheet); }

/* ---- 下から出る紙 ---- */
const sh = $('#sh'), dm = $('#dm'); let y = 0, H = 1, raf = 0;
const put = n => { y = n; sh.style.transform = `translateY(${n < 0 ? n * .22 : n}px)`; dm.style.opacity = Math.max(0, Math.min(1, 1 - n / H)) * .5; };
function spring(to, v, end) { cancelAnimationFrame(raf); if (calm) { put(to); return end && end(); } let x = y - to, w = 2 * Math.PI / .36, t0 = performance.now(); raf = requestAnimationFrame(function f(t) { const dt = Math.min(.032, (t - t0) / 1000) / 4; t0 = t; for (let k = 0; k < 4; k++) { v += (-w * w * x - 2 * w * v) * dt; x += v * dt; } put(to + x); if (Math.abs(x) > .5 || Math.abs(v) > 6) raf = requestAnimationFrame(f); else { put(to); end && end(); } }); }
let more = false;
function open(k) {
  const first = !sheet; sheet = k;
  if (k === 'keep') sh.innerHTML = '<header><h2>残した訳</h2></header>' + (W.keep.length ? `<div class="gp">${W.keep.map((x, i) => `<div class="kp"><span role="button" tabindex="0" data-k="${i}"><b>${esc(x.d)}</b><small>${esc(x.s)}</small></span><button class="x" data-x="${i}" aria-label="消す">${ic('x')}</button></div>`).join('')}</div>` : '<h3>訳の下の「残す」を押すと、ここに並びます。</h3>');
  else {
    const cur = k === 'from' ? W.from : W.to, l = [...LG].sort((a, b) => (b[0] === 'ja') - (a[0] === 'ja') || (b[0] === W.other) - (a[0] === W.other)), top = more ? l : l.slice(0, 6); if (cur !== 'auto' && !top.some(x => x[0] === cur)) top.push(l.find(x => x[0] === cur));
    const row = (c, n, s = '') => `<button data-l="${c}" aria-pressed="${c === cur}"><span>${n}${s && `<small>${s}</small>`}</span>${c === cur ? ic('ck') : ''}</button>`;
    sh.innerHTML = `<header><h2>${k === 'from' ? '元の言葉' : '訳す先'}</h2></header><div class="gp">${k === 'from' ? row('auto', '自動', '打った文から見分けます') : ''}${top.map(x => row(x[0], x[1])).join('')}${more ? '' : '<button data-m><span class="k">ほかの言葉</span></button>'}</div>` + (HO && HO.native ? `<h3>訳しかた</h3><div class="gp"><button data-a="useap"><span>iPhoneの翻訳<small>すぐ出ます</small></span>${aiOn() ? '' : ic('ck')}</button><button data-a="useai"><span>AI（Hy-MT3）<small>${has.ai ? '会話や歌詞も自然に訳します' : `会話や歌詞も自然に訳します。${AI.gb}`}</small>${dl ? `<progress max="1" value="${dl.p}"></progress>` : ''}</span>${dl ? `<b class="k" data-a="stop">やめる</b>` : has.ai ? (aiOn() ? ic('ck') : '') : '<b class="k">入れる</b>'}</button>${has.ai ? '<button data-a="drop"><span class="k" style="color:#ff453a">AIのデータを消す</span></button>' : ''}</div><h3>どちらも、訳すのは iPhone の中だけです。文はどこにも送りません。</h3>` : '');
  }
  sh.style.visibility = 'visible'; dm.style.pointerEvents = 'auto'; H = sh.offsetHeight; if (first) { src.blur(); put(H); spring(0, 0); }
}
function shut(v = 0) { if (!sheet) return false; sheet = ''; dm.style.pointerEvents = 'none'; H = sh.offsetHeight; spring(H + 8, v, () => { if (!sheet) { sh.style.visibility = 'hidden'; more = false; } }); return true; }
dm.onclick = () => shut(); $('#la').onclick = () => open('from'); $('#lz').onclick = () => open('to'); $('#kb').onclick = () => open('keep');
sh.onclick = e => {
  const l = e.target.closest('[data-l]'), k = e.target.closest('[data-k]'), x = e.target.closest('[data-x]');
  if (e.target.closest('[data-m]')) { more = true; open(sheet); }
  else if (l) { const c = l.dataset.l; if (sheet === 'from') { W.from = c; if (c === W.to) W.to = goal(c); } else { W.to = c; if (W.from === c) W.from = 'auto'; } if (c !== 'ja' && c !== 'auto') W.other = c; save(); buzz('light'); shut(); way = ['', '']; draw(); if (src.value.trim()) go(); }
  else if (x) { W.keep.splice(+x.dataset.x, 1); save(); open('keep'); }
  else if (k) { const q = W.keep[+k.dataset.k]; src.value = q.s; seq++; out = q.d; way = [q.f, q.t]; W.from = 'auto'; W.to = q.t; W.text = q.s; busy = false; need = false; save(); dst.classList.remove('old'); dst.textContent = out; shut(); draw(); }
};
let g = null, hs = []; sh.onpointerdown = e => { if (!e.target.closest('header')) return; cancelAnimationFrame(raf); sh.setPointerCapture(e.pointerId); g = e.clientY - y; hs = [[e.timeStamp, e.clientY]]; }; sh.onpointermove = e => { if (g == null) return; hs.push([e.timeStamp, e.clientY]); if (hs.length > 5) hs.shift(); put(e.clientY - g); };
sh.onpointerup = sh.onpointercancel = () => { if (g == null) return; g = null; const a = hs[0], b = hs[hs.length - 1], v = b[0] > a[0] ? (b[1] - a[1]) / (b[0] - a[0]) * 1000 : 0; if (y + v * .2 > H * .4) shut(v); else spring(0, v); };

/* ---- 話す・写真 ---- */
let base = '', quiet = 0;
const wh = $('#wh'), pick = on => { wh.classList.toggle('of', !on); document.body.classList.toggle('wo', on); };
$('#mi').onclick = () => { if (hear) return deaf(); if (W.from !== 'auto') return listen(W.from); if (!wh.classList.contains('of')) return pick(false); wh.innerHTML = ['ja', W.other].map(c => `<button data-h="${c}">${esc(short(c))}で話す</button>`).join(''); pick(true); };
wh.onclick = e => { const b = e.target.closest('[data-h]'); if (b) { pick(false); listen(b.dataset.h); } }; document.addEventListener('pointerdown', e => { if (!wh.classList.contains('of') && !e.target.closest('#wh,#mi')) pick(false); });
async function listen(c) {
  hush(); hear = c; base = ''; src.value = ''; out = ''; go(); draw(); buzz('light');
  try { const r = await dev({ do: 'hear', lang: c }); if (r.err) throw new Error(r.err); } catch (e) { hear = ''; draw(); say(e.message === 'none' ? '話して入れるのは、iPhoneのアプリ版だけです' : e.message || '聞き取れませんでした'); }
}
function deaf() { if (!hear) return; hear = ''; clearTimeout(quiet); dev({ do: 'deaf' }).catch(() => {}); draw(); if (src.value.trim()) go(); }
$('#ca').onkeydown = e => { if (e.key === 'Enter') $('#fi').click(); };
$('#fi').onchange = async e => {
  const f = e.target.files[0]; e.target.value = ''; if (!f) return; say('文字を読んでいます');
  try { const b = await createImageBitmap(f, { imageOrientation: 'from-image' }), k = Math.min(1, 2400 / Math.max(b.width, b.height)), c = document.createElement('canvas'); c.width = b.width * k; c.height = b.height * k; c.getContext('2d').drawImage(b, 0, 0, c.width, c.height); b.close(); const r = await dev({ do: 'read', img: c.toDataURL('image/jpeg', .9).split(',')[1], lang: W.from === 'auto' ? '' : W.from }); if (!str(r.text)) return say('文字が見つかりませんでした'); $('#ts').classList.add('of'); src.value = str(r.text); go(); } catch (x) { say(x.message === 'none' ? '写真から読むのは、iPhoneのアプリ版だけです' : '写真を読めませんでした'); }
};
if (HO && HO.native) HO.on(d => {
  if (d.k === 'token') { if (live && live.id === d.id) live.add(d.text); }
  else if (d.k === 'progress') { if (dl && d.file === AI.file) { dl.p = d.total > 0 ? d.loaded / d.total : 0; const p = sh.querySelector('progress'); if (p) p.value = dl.p; const b = $('#no [data-a=ai]'); if (b) b.textContent = `入れています ${Math.round(dl.p * 100)}%`; } }
  else if (d.k === 'said') { talking = false; draw(); }
  else if (d.k === 'level') document.querySelectorAll('#wv b').forEach((b, i) => { b.style.transform = `scaleY(${Math.min(1, .15 + d.v * [.6, 1, .75, .95, .5][i])})`; });
  else if (d.k === 'heard' && hear) { if (d.done) { base += (base && !/[\u3040-\u9fff]$/.test(base) ? ' ' : '') + d.text; src.value = base; } else src.value = base + (base && !/[\u3040-\u9fff]$/.test(base) ? ' ' : '') + d.text; way = [hear, goal(hear)]; draw(); soon(700); clearTimeout(quiet); if (src.value.trim()) quiet = setTimeout(deaf, 2600); }
  else if (d.k === 'deaf' && hear) { hear = ''; draw(); }
});
async function ready() { if (!HO || !HO.native) return; try { const i = await HO.info([AI.file]); has.ai = !!(i.files && i.files[AI.file]); } catch (e) {} try { has.apple = (await dev({ do: 'can' })).apple; } catch (e) {} draw(); }
window.wordsOn = on => { if (on) ready(); else { deaf(); hush(); pick(false); src.blur(); if (HO && HO.native) HO.ai({ do: 'rest' }).catch(() => {}); } };
window.wordsBack = () => { if (shut()) return true; if (!wh.classList.contains('of')) { pick(false); return true; } if (hear) { deaf(); return true; } if (document.activeElement === src) { src.blur(); return true; } return false; };
addEventListener('resize', fit); src.value = W.text; draw(); ready().then(() => { if (src.value.trim()) go(); });
}
