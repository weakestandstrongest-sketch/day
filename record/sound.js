/* 曲の強弱：アプリから届く、0.02秒きざみの低い音と細かい音の大きさ（rec.sound）。
   Sound.step(t) は、前に呼ばれてから t までに来た打点の強さと、いまの細かい音・全体の大きさを返す。その時刻の分がまだなければ null（いつものリズムの波に戻る） */
const Sound = window.Sound = {
  song: '', lo: [], hi: [], top: [1, 1], at: -1,
  clear(song) { this.song = song; this.lo = []; this.hi = []; this.top = [1, 1]; this.at = -1; },
  add(o) {
    if (o.song !== this.song) this.clear(o.song);
    o.lo.forEach((v, i) => { this.lo[o.from + i] = v; this.hi[o.from + i] = o.hi[i]; });
    // 大きいほうから2％めを「いっぱい」とみなす（小さな音で作られた曲でも波が立つように）
    const top = a => { const s = a.filter(v => v !== undefined).sort((x, y) => x - y); return Math.max(8, s[Math.floor(s.length * .98)] || 0); };
    this.top = [top(this.lo), top(this.hi)];
  },
  rise(i) { return Math.max(0, (this.lo[i] ?? 0) - (this.lo[i - 2] ?? this.lo[i] ?? 0)) / this.top[0]; },
  hit(i) { // 打点：まわりより急に大きくなって、その前後でいちばんのところ
    const r = this.rise(i); if (r < .12) return 0; let sum = 0;
    for (let j = i - 25; j <= i + 25; j++) { const q = this.rise(j); sum += q; if (Math.abs(j - i) <= 5 && j !== i && (q > r || q === r && j < i)) return 0; }
    return r > sum / 51 * 1.6 ? Math.min(1, r * 1.15) : 0;
  },
  step(t) {
    const i = Math.floor(t * 50); if (this.lo[i] === undefined) { this.at = -1; return null; }
    let hit = 0; if (this.at >= 0 && i > this.at && i - this.at < 12) for (let j = this.at + 1; j <= i; j++) hit = Math.max(hit, this.hit(j));
    this.at = i; const fine = Math.min(1.2, this.hi[i] / this.top[1]), low = Math.min(1.2, this.lo[i] / this.top[0]);
    return { hit, fine, loud: Math.max(fine, low) };
  }
};
