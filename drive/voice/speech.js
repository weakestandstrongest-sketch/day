// 端末の中で声を作る：kome（kome-tts、Apache-2.0）と female2（nonkiTTS、MIT）。条件と出どころは、それぞれのフォルダーの NOTICE
export const MADE = [{ id: 'kome', name: 'kome', note: '女性' }, { id: 'female2', name: 'nonki female2', note: '女性' }];
const jobs = {}, made = new Map();
const open = {
  async kome() {
    const { load } = await import('./kome/index.js'), r = await fetch(new URL('./kome/voice.lzma', import.meta.url));
    if (!r.ok) throw new Error('voice'); const k = await load({ voice: new Uint8Array(await r.arrayBuffer()), words: null });
    return t => ({ pcm: k.speak(t), rate: k.sampleRate });
  },
  async female2() {
    const { createEngine } = await import('./nonki/engine.js'), e = await createEngine({ dicts: { ja: { file: 'dict.bin.gz' } }, voices: [{ id: 'female2', label: 'female2', lang: 'ja', model: { file: 'model-female2.bin' }, userdict: { file: 'user.bin' }, gain: 1, f0sd: 0 }] }), i = await e.load('female2');
    return t => { const r = e.run(i, t); return { pcm: r.pcm, rate: r.sampleRate }; };
  },
};
export const ready = id => jobs[id] ||= open[id]().catch(e => { delete jobs[id]; throw e; });
/** 文 → 16ビット・モノラルの音（base64）。同じ文は作り直さない */
export async function make(id, text) {
  const key = id + '\n' + text; if (made.has(key)) return made.get(key);
  const { pcm, rate } = (await ready(id))(text); if (!pcm.length) throw new Error('empty');
  let top = .05; for (const x of pcm) top = Math.max(top, Math.abs(x));
  const g = .9 / top * 32767, b = new Uint8Array(pcm.length * 2), v = new DataView(b.buffer); pcm.forEach((x, i) => v.setInt16(i * 2, x * g, true));
  let s = ''; for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768));
  const o = { data: btoa(s), rate }; made.set(key, o); if (made.size > 40) made.delete(made.keys().next().value); return o;
}
