// 音声の案内：いつ、何と言うか（声そのものは iPhone が出す）
const SIDE = { l: '左', r: '右', sl: '斜め左', sr: '斜め右', u: 'Uターン' }, DIR = { l: '左方向です', r: '右方向です', sl: '斜め左方向です', sr: '斜め右方向です', u: 'Uターンです' };
/** 声に出す距離：近いほど細かく */
export const saidDist = m => m < 95 ? `${Math.max(10, Math.round(m / 10) * 10)}メートル` : m < 975 ? `${Math.round(m / 50) * 50}メートル` : `${String(Math.round(m / 500) / 2)}キロ`;
const clean = t => String(t || '').replace(/[（(].*?[）)]/g, '').replace(/[／/・]/g, '、').trim();
/** 「左折して本町通りに入る」→「本町通り」 */
export const roadName = t => { const m = /^(.*?)(?:に入る|に入ります|に合流|へ進む)/.exec(clean(t)), n = m ? m[1].replace(/^.*(?:折して|折し、|折、|して、?|進み、?|から|出口で|、)/, '') : ''; return n && n.length <= 16 && !/折|方向|斜め/.test(n) ? n : ''; };
/** どの距離で言うか。[遠く, 手前, いま] */
export const bands = (v, walk) => walk ? [0, 50, Math.max(9, v * 4 + 5)] : [v > 21 ? 1000 : v > 13 ? 500 : 300, Math.max(80, v * 9), Math.max(20, v * 2.2 + 8)];
export class Guide {
  constructor() { this.reset(); }
  reset() { this.done = new Map(); this.end = 0; }
  /** steps：曲がるところ（s は経路の頭からの距離）、s：いまいる所、len：経路の長さ、v：速さ m/s。言うことがなければ null。now：前の声を止めてでも言う */
  step({ steps, s, len, v, walk }) {
    const turns = steps.filter(q => q.kind !== 'end' && q.kind !== 'go' && SIDE[q.kind] || q.kind === 'go' && /車線|出口|分岐|高速|有料|料金所/.test(q.text)), i = turns.findIndex(q => q.s > s - 4), q = turns[i], [far, near, now] = bands(v, walk), left = len - s;
    if (q) {
      const d = Math.max(0, q.s - s), was = this.done.get(q) || 0, lv = d <= now ? 3 : d <= near ? 2 : d <= far ? 1 : 0;
      if (lv <= was) return this.goal(left, v, walk, d);
      this.done.set(q, lv); const n = turns[i + 1], soon = n && n.s - q.s < (walk ? 30 : 110) && SIDE[n.kind] ? `そのあと、すぐ${n.kind === 'u' ? 'Uターン' : SIDE[n.kind]}です。` : '';
      if (q.kind === 'go') return lv === 3 ? null : { text: `${saidDist(d)}先、${clean(q.text)}。`, now: false };
      if (lv === 3) return { text: `ここを${SIDE[q.kind]}です。${soon}`, now: true };
      if (lv === 2) return { text: `${saidDist(d)}先、${SIDE[q.kind]}です。${soon}`, now: false };
      const road = roadName(q.text); return { text: `およそ${saidDist(d)}先、${DIR[q.kind]}。${road ? `${road}に入ります。` : ''}`, now: false };
    }
    return this.goal(left, v, walk, Infinity);
  }
  goal(left, v, walk, turn) { if (this.end || turn < left || left > (walk ? 60 : Math.max(200, v * 14))) return null; this.end = 1; return { text: 'まもなく、目的地です。', now: false }; }
}
