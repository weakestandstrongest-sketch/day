// 国土地理院のベクトルタイル（Mapbox Vector Tile）を読んで、街を描く形（三角形と線）にする。裏の仕事場（Worker）でも、画面の側でも動く。
// 長さの単位：ズーム16のタイルの 1/256（東京のあたりで約1.9m）。どのズームのタイルも、この単位にそろえる
function mapTile(buf, z) {
  const u = new Uint8Array(buf), dv = new DataView(u.buffer, u.byteOffset, u.byteLength), td = new TextDecoder(), K = 256 * 2 ** (16 - z); let i = 0;
  const vi = () => { let r = 0, m = 1, b; do { if (i >= u.length) throw new Error('tile'); b = u[i++]; r += (b & 127) * m; m *= 128; } while (b > 127); return r; }, zz = n => n % 2 ? -(n + 1) / 2 : n / 2;
  const each = (end, f) => { while (i < end) { const k = vi(), t = k & 7, n = k >>> 3; if (t === 2) { const L = vi(), e = i + L; if (e > u.length) throw new Error('tile'); f(n, e, t); i = e; } else if (t === 0) f(n, vi(), t); else if (t === 1) { f(n, i, t); i += 8; } else if (t === 5) { f(n, i, t); i += 4; } else throw new Error('tile'); } };
  const lines = { p: [], r: [], s: [], a: [], m: [], l: [], c: [] }, wall = [], roof = [], edge = [], water = [], names = [];
  const line = (o, rings) => { for (const p of rings) for (let j = 1; j < p.length; j++) o.push(p[j - 1][0], p[j - 1][1], p[j][0], p[j][1]); };
  // 地図の種類の番号：小さい縮尺のタイル（〜z7）は 5 が前につく
  const layer = {
    building: (pr, rings, t) => { if (t === 3 && z >= 14) house(+pr.ftCode, rings); },
    waterarea: (pr, rings, t) => { if (t === 3) for (const p of rings) for (let j = 2; j < p.length; j++) water.push(p[0][0], p[0][1], p[j - 1][0], p[j - 1][1], p[j][0], p[j][1]); },
    road: (pr, rings, t) => {
      if (t !== 2 || z < 8) return; const c = String(pr.ftCode); if (!/^27/.test(c) || c === '2704' && z > 11) return; // 27：道のまんなか。トンネルは描かない
      const cat = pr.rdCtg, w = pr.rnkWidth;
      if (z < 11) { if (cat === 3) line(lines.m, rings); else if (cat === 0) line(lines.s, rings); return; }
      if (z < 13) { line(cat === 3 ? lines.m : cat === 0 || w === 4 ? lines.a : lines.s, rings); return; }
      line(/^27[123]/.test(c) ? lines.p : cat === 3 || pr.motorway === 1 ? lines.m : cat === 0 || w >= 3 ? lines.a : w === 2 || cat === 1 ? lines.s : lines.r, rings);
    },
    railway: (pr, rings, t) => { if (t === 2 && z >= 11 && String(pr.ftCode) === '8201' && pr.railState !== 1) line(lines.l, rings); },
    coastline: (pr, rings, t) => { if (t === 2) line(lines.c, rings); },
    boundary: (pr, rings, t) => { if (t === 2 && z < 11 && /12[01]\d$/.test(String(pr.ftCode))) line(lines.l, rings); },
    label: (pr, rings, t) => {
      if (t !== 1 || !rings[0]) return; const c = +pr.annoCtg; let s = String(pr.annoChar || pr.knj || '').trim(), k = 0; if (!s || s.length > 14) return;
      if (z >= 14) k = c === 422 ? 2 : c === 210 ? 3 : c === 531 || c === 534 || c === 661 || c === 662 ? 4 : c === 889 || c === 673 ? 5 : c === 110 ? 1 : 0;
      else if (z >= 11) k = c === 110 ? 1 : c === 422 ? 3 : c === 534 || c === 531 || c === 661 || c === 662 ? 4 : c === 322 || c === 345 ? 5 : 0;
      else k = c === 140 ? 1 : c === 345 ? 3 : c === 311 || c === 321 ? 4 : c === 352 && z < 8 ? 5 : 0;
      if (!k) return; if (c === 210) s = s.replace(/（.*）$/, ''); if (c === 140 && s.length < 2) return; // 県の名前の1文字ずつの札はよける
      if (c === 140) s = s.replace(/^(東京)$/, '東京都').replace(/^(大阪|京都)$/, '$1府').replace(/^([^都道府県]{2,3})$/, '$1県').replace('北海道県', '北海道');
      names.push([s, k, rings[0][0][0], rings[0][0][1]]);
    },
    symbol: (pr, rings, t) => { const c = +pr.ftCode; if (t === 1 && z < 6 && c === 51301 && pr.knj && rings[0]) names.push([String(pr.knj), 2, rings[0][0][0], rings[0][0][1]]); },
  };
  function house(code, rings) {
    let first = 0;
    for (const P0 of rings) {
      const P = P0.slice(), e = P.at(-1); if (P.length > 3 && P[0][0] === e[0] && P[0][1] === e[1]) P.pop(); if (P.length < 3 || P.length > 400) continue;
      let cx = 0, cy = 0, A = 0, cut = false; P.forEach((p, j) => { const q = P[(j + 1) % P.length]; cx += p[0]; cy += p[1]; A += p[0] * q[1] - q[0] * p[1]; if (p[0] < 0 || p[1] < 0 || p[0] > K || p[1] > K) cut = true; });
      if (Math.abs(A) < 12) continue; if (!first) first = Math.sign(A); else if (Math.sign(A) !== first) continue; // 中庭の輪は、建物にしない
      cx /= P.length; cy /= P.length; if (cx < -8 || cy < -8 || cx > K + 8 || cy > K + 8) continue; // となりのタイルが持っている
      // 高さは記録にないので、種類と広さからの見当。タイルの境で切れた建物は、つなぎ目がずれないように広さを使わない
      const s = cut ? .5 : Math.abs((Math.round(cx) * 7.13 + Math.round(cy) * 13.7) % 1), ar = cut ? 16 : Math.sqrt(Math.abs(A) / 2);
      const h = code === 3111 || code === 3112 ? 3 : code === 3101 ? 3.6 + s * 1.8 + Math.min(4, ar * .16) : ((code === 3103 ? 22 : 5) + s * s * 22 + Math.min(30, ar * .66)) * (s > .93 ? 1.5 : 1), C = [cx, cy, h, s];
      if (A < 0) P.reverse(); let len = 0; const put = (o, x, y, up, a, b, c, k) => o.push(x, up, y, 0, a, b, c, k, C[0], C[1], C[2], C[3]);
      P.forEach((p, j) => { const q = P[(j + 1) % P.length], dx = q[0] - p[0], dy = q[1] - p[1], l = Math.hypot(dx, dy) || 1, a = dy / l, c = -dx / l;
        put(wall, p[0], p[1], 0, a, 0, c, len); put(wall, q[0], q[1], 0, a, 0, c, len + l); put(wall, q[0], q[1], 1, a, 0, c, len + l); put(wall, p[0], p[1], 0, a, 0, c, len); put(wall, q[0], q[1], 1, a, 0, c, len + l); put(wall, p[0], p[1], 1, a, 0, c, len); len += l;
        if (code !== 3101 || z > 14) { put(edge, p[0], p[1], 1, 0, 1, 0, 0); put(edge, q[0], q[1], 1, 0, 1, 0, 0); put(edge, p[0], p[1], 0, 0, 1, 0, 0); put(edge, p[0], p[1], 1, 0, 1, 0, 0); } });
      for (const p of ear(P)) put(roof, p[0], p[1], 1, 0, 1, 0, 0);
    }
  }
  function ear(P) {
    const n = P.length; let A = 0; for (let a = 0; a < n; a++) { const p = P[a], q = P[(a + 1) % n]; A += p[0] * q[1] - q[0] * p[1]; } const I = [...P.keys()]; if (A < 0) I.reverse();
    const o = [], X = (a, b, c) => (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]); let gd = 0;
    while (I.length > 3 && gd++ < 800) { let cut = 0; for (let k = 0; k < I.length; k++) { const a = P[I[(k + I.length - 1) % I.length]], b = P[I[k]], c = P[I[(k + 1) % I.length]]; if (X(a, b, c) <= 1e-6) continue; let ok = 1; for (const j of I) { const q = P[j]; if (q === a || q === b || q === c) continue; if (X(a, b, q) >= 0 && X(b, c, q) >= 0 && X(c, a, q) >= 0) { ok = 0; break; } } if (ok) { o.push(a, b, c); I.splice(k, 1); cut = 1; break; } } if (!cut) I.splice(0, 1); }
    if (I.length === 3) o.push(P[I[0]], P[I[1]], P[I[2]]); return o;
  }
  each(u.length, (n, end) => {
    if (n !== 3) return; let name = '', ext = 4096; const fs = [], keys = [], vals = [];
    each(end, (n, e, t) => { if (n === 1) name = td.decode(u.subarray(i, e)); else if (n === 2) fs.push([i, e]); else if (n === 3) keys.push(td.decode(u.subarray(i, e))); else if (n === 5 && t === 0) ext = e; else if (n === 4) { let v = null; each(e, (n, x) => { v = n === 1 ? td.decode(u.subarray(i, x)) : n === 2 ? dv.getFloat32(x, true) : n === 3 ? dv.getFloat64(x, true) : n === 6 ? zz(x) : n === 7 ? !!x : x; }); vals.push(v); } });
    const f = layer[name]; if (!f) return; const k = K / ext;
    for (const [a, b] of fs) { i = a; const pr = {}, rings = []; let type = 0, geo = null;
      each(b, (n, e, t) => { if (n === 3 && t === 0) type = e; else if (n === 2) { while (i < e) { const q = keys[vi()]; pr[q] = vals[vi()]; } } else if (n === 4) geo = [i, e]; });
      if (!geo) continue; i = geo[0]; let x = 0, y = 0, cur = null; while (i < geo[1]) { const c = vi(), id = c & 7, m = c >>> 3; if (id === 7) continue; for (let q = 0; q < m; q++) { x += zz(vi()); y += zz(vi()); if (id === 1) rings.push(cur = [[x * k, y * k]]); else if (cur) cur.push([x * k, y * k]); } }
      i = b; f(pr, rings, type); }
  });
  const F = a => new Float32Array(a), tri = F(wall.length + roof.length); tri.set(wall); tri.set(roof, wall.length);
  const o = { names, tri, nw: wall.length / 12, nr: roof.length / 12, edge: F(edge), water: F(water), lines: {} }; for (const k in lines) if (lines[k].length) o.lines[k] = F(lines[k]); return o;
}
if (typeof WorkerGlobalScope !== 'undefined' && self instanceof WorkerGlobalScope) onmessage = e => { const { id, buf, z } = e.data; try { const o = mapTile(buf, z); postMessage({ id, o }, [o.tri.buffer, o.edge.buffer, o.water.buffer, ...Object.values(o.lines).map(a => a.buffer)]); } catch (err) { postMessage({ id, bad: 1 }); } };
