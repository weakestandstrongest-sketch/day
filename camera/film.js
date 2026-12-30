'use strict';

/*
 * 機種ごとの写り。
 * 色は「色の対応表」（キューブ）にまとめ、そのうえに光のにじみ・周辺の暗さ・粒子を重ねる。
 * 同じ数字を、ブラウザでは WebGL、ひび手帳のアプリ版の映像では iPhone の画像処理（SilentCamera.swift の Film）が使う。
 *
 * r/g/b : 明るさの対応 [入力, 出力] の点（なめらかにつなぐ）
 * wb    : 光の色（かける数）   ev : 明るさ（段）   sat : あざやかさ
 * hue   : 色ごとの直し [色相, 幅, 色相のずれ, あざやかさ, 明るさ]
 * lo/hi : 暗いところ・明るいところに足す色   bw : 白黒（赤・緑・青の混ぜ方）
 * haze  : 全体のにじみ   halo : 明るいところのまわりの赤いにじみ   vig : 周辺の暗さ   grain : 粒子
 * sharp : 輪郭   ca : 色ずれ   chroma : 色のざらつき   leak : 光の漏れ   res : 仕上がりの長い辺   card : 白いふち
 */
const CAMERAS = [
  { id: 'std', name: 'S1', kind: '', title: '素のまま', text: '色も質感も足さない、いちばん自然な写り。', plain: true },
  { id: 'nega', name: 'N35', kind: 'film', title: '35mmフィルム', text: '日なたは少し黄色く、影は緑に沈む。いつもの道が、昔の写真になる。',
    r: [[0, .035], [.25, .235], [.5, .55], [.75, .815], [1, .975]], g: [[0, .045], [.25, .245], [.5, .53], [.75, .785], [1, .955]], b: [[0, .055], [.25, .235], [.5, .49], [.75, .735], [1, .905]],
    sat: 1.02, hue: [[120, 60, -14, .78, -.02], [215, 45, -10, .82, -.03], [25, 35, -2, 1.12, .01]], lo: [-.004, .012, .006], halo: .32, vig: .24, grain: .22, sharp: .15 },
  { id: 'ccd', name: 'D30', kind: 'digital', title: '2003年のデジカメ', text: '青くて硬い、くっきりした写り。フラッシュをたくと、いちばんそれらしい。',
    wb: [.97, 1, 1.07], ev: .16, r: [[0, 0], [.22, .15], [.5, .53], [.74, .86], [.9, .985], [1, 1]], g: [[0, 0], [.22, .165], [.5, .545], [.74, .87], [.9, .985], [1, 1]], b: [[0, .012], [.22, .2], [.5, .57], [.74, .885], [.9, .99], [1, 1]],
    sat: 1.14, hue: [[215, 45, -4, 1.18, .01], [110, 45, 6, 1.1, 0], [20, 30, 4, .92, .03]], haze: .05, vig: .12, grain: .10, chroma: .16, sharp: .95, ca: .0007, res: 2592 },
  { id: 'titan', name: 'T28', kind: 'film', title: 'チタンの高級コンパクト', text: '黒がしまって、色が深い。人も街も、立体的に写る。',
    r: [[0, .008], [.2, .155], [.5, .525], [.78, .85], [1, .985]], g: [[0, .008], [.2, .16], [.5, .515], [.78, .835], [1, .975]], b: [[0, .014], [.2, .17], [.5, .5], [.78, .80], [1, .945]],
    sat: 1.12, hue: [[120, 50, -8, .92, -.05], [215, 45, -6, 1.05, -.06], [20, 30, 0, 1.03, .02]], halo: .16, vig: .30, grain: .14, sharp: .45 },
  { id: 'haze', name: 'HZ', kind: 'film', title: 'にじむレンズ', text: '光がふわっとあふれる。逆光や、夕方の窓ぎわに。',
    ev: -.06, r: [[0, .03], [.25, .215], [.5, .505], [.75, .80], [1, .99]], g: [[0, .026], [.25, .205], [.5, .48], [.75, .765], [1, .965]], b: [[0, .024], [.25, .185], [.5, .43], [.75, .695], [1, .90]],
    sat: .88, hue: [[120, 60, -18, .7, -.03], [215, 45, -8, .8, 0]], haze: .56, halo: .24, vig: .30, grain: .16 },
  { id: 'chrome', name: 'C1', kind: 'film', title: 'ポジフィルム', text: '空の青と葉の緑が濃く出る。晴れた日の旅に。',
    r: [[0, 0], [.2, .125], [.5, .515], [.78, .87], [1, 1]], g: [[0, 0], [.2, .135], [.5, .505], [.78, .855], [1, .995]], b: [[0, .012], [.2, .155], [.5, .505], [.78, .83], [1, .975]],
    sat: 1.28, hue: [[215, 50, -6, 1.22, -.07], [120, 50, 4, 1.12, -.05], [20, 28, 0, .88, .02]], halo: .10, vig: .20, grain: .10, sharp: .4 },
  { id: 'kage', name: 'K2', kind: 'film', title: '濃い白黒', text: '黒はつぶれ、白はとぶ。光と影だけを残す。',
    bw: [.48, .42, .10], ev: .05, r: [[0, 0], [.2, .055], [.42, .32], [.62, .75], [.8, .95], [1, 1]], halo: .06, vig: .42, grain: .38, sharp: .7 },
  { id: 'mono', name: 'M4', kind: 'film', title: '白黒フィルム', text: 'なめらかな灰色と、細かい粒子。何げない一枚が落ち着く。',
    bw: [.34, .52, .14], r: [[0, .025], [.25, .215], [.5, .52], [.75, .80], [1, .975]], g: [[0, .024], [.25, .212], [.5, .515], [.75, .795], [1, .968]], b: [[0, .024], [.25, .208], [.5, .505], [.75, .78], [1, .945]],
    haze: .06, vig: .22, grain: .24, sharp: .25 },
  { id: 'instant', name: 'PR', kind: 'film', title: 'インスタント', text: 'やわらかく、少し色あせた写り。白いふちをつけて仕上げる。',
    ev: .12, r: [[0, .085], [.25, .285], [.5, .56], [.75, .81], [1, .965]], g: [[0, .095], [.25, .295], [.5, .55], [.75, .80], [1, .965]], b: [[0, .125], [.25, .305], [.5, .53], [.75, .755], [1, .90]],
    sat: .86, hue: [[215, 50, -16, .85, .02], [120, 50, -6, .8, 0]], hi: [.012, .006, -.01], haze: .14, vig: .24, grain: .12, res: 2560, card: true },
  { id: 'once', name: 'ONCE', kind: 'film', title: '使いきりカメラ', text: '荒くて、濃くて、ちょっと青緑。ときどき光が入りこむ。',
    r: [[0, .02], [.22, .15], [.5, .55], [.76, .875], [1, .99]], g: [[0, .045], [.22, .20], [.5, .545], [.76, .84], [1, .97]], b: [[0, .055], [.22, .195], [.5, .465], [.76, .715], [1, .865]],
    sat: 1.16, hue: [[215, 50, -20, .9, -.03], [120, 50, 4, .9, -.03]], lo: [-.012, .010, .012], halo: .28, vig: .48, grain: .34, sharp: .1, ca: .0016, leak: .75, res: 3000 },
  { id: 'peach', name: 'MOMO', kind: 'digital', title: '桃色のデジカメ', text: '明るく、ほんのり桃色。肌がやわらかく見える。',
    wb: [1.04, .985, 1.025], ev: .28, r: [[0, .035], [.25, .275], [.5, .60], [.75, .87], [1, 1]], g: [[0, .03], [.25, .25], [.5, .565], [.75, .84], [1, .99]], b: [[0, .045], [.25, .275], [.5, .585], [.75, .845], [1, .985]],
    sat: .94, hue: [[25, 35, -5, .9, .035], [120, 60, 10, .75, .02], [215, 45, 4, .9, .03]], hi: [.012, 0, .008], haze: .15, vig: .06, grain: .05, chroma: .06, sharp: .3, res: 3264 },
  { id: 'soda', name: 'SODA', kind: 'film', title: 'トイカメラ', text: '空気ごと水色になる。四すみは暗く、輪郭は少しにじむ。',
    wb: [.94, 1.015, 1.06], r: [[0, .01], [.25, .175], [.5, .485], [.75, .81], [1, .985]], g: [[0, .045], [.25, .245], [.5, .55], [.75, .835], [1, .985]], b: [[0, .10], [.25, .30], [.5, .595], [.75, .835], [1, .955]],
    sat: 1.2, hue: [[215, 60, -14, 1.1, 0], [20, 30, 0, 1.1, 0]], haze: .10, vig: .62, grain: .24, ca: .0026, res: 2600 },
];
// 前の版のフィルターの名前 → いちばん近い機種
const OLD_LOOKS = { none: 'std', film: 'nega', fade: 'instant', noir: 'kage', vivid: 'chrome', dusk: 'haze', scan: '' };

/* ---------- 色の対応表 ---------- */

// 点を、行きすぎないようになめらかにつなぐ（Fritsch–Carlson）
function curveOf(p) {
  if (!p) return (x) => x;
  const n = p.length, d = [], m = [];
  for (let i = 0; i < n - 1; i++) d.push((p[i + 1][1] - p[i][1]) / (p[i + 1][0] - p[i][0]));
  m[0] = d[0]; m[n - 1] = d[n - 2];
  for (let i = 1; i < n - 1; i++) m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2;
  for (let i = 0; i < n - 1; i++) {
    if (!d[i]) { m[i] = m[i + 1] = 0; continue; }
    const s = Math.hypot(m[i] / d[i], m[i + 1] / d[i]);
    if (s > 3) { m[i] *= 3 / s; m[i + 1] *= 3 / s; }
  }
  return (x) => {
    x = Math.max(p[0][0], Math.min(p[n - 1][0], x));
    let i = 0; while (i < n - 2 && x > p[i + 1][0]) i++;
    const h = p[i + 1][0] - p[i][0], t = (x - p[i][0]) / h, t2 = t * t, t3 = t2 * t;
    return (2 * t3 - 3 * t2 + 1) * p[i][1] + (t3 - 2 * t2 + t) * h * m[i] + (3 * t2 - 2 * t3) * p[i + 1][1] + (t3 - t2) * h * m[i + 1];
  };
}
const toLin = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const toGam = (c) => (c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055);
const clamp1 = (x) => (x < 0 ? 0 : x > 1 ? 1 : x);

/** look と、色あい（-1 寒い〜1 暖かい）・明るさ（段）から、n×n×n の表（RGBA・0〜1、赤がいちばん内側）を作る */
function buildCube(look, n, temp = 0, ev = 0) {
  const out = new Float32Array(n * n * n * 4);
  const R = curveOf(look.r), G = curveOf(look.g || look.r), B = curveOf(look.b || look.r);
  const gain = 2 ** ((look.ev || 0) + ev), wb = look.wb || [1, 1, 1], sat = look.sat ?? 1;
  const kr = wb[0] * gain * (1 + 0.20 * temp), kg = wb[1] * gain * (1 + 0.015 * temp), kb = wb[2] * gain * (1 - 0.26 * temp);
  const lo = look.lo || [0, 0, 0], hi = look.hi || [0, 0, 0];
  // 明るくしすぎたところは、いきなり白くせずに少しずつ寄せる
  const soft = (x) => (x <= 0.8 ? x : 0.8 + 0.2 * (1 - Math.exp(-(x - 0.8) / 0.2)));
  const roll = gain > 1.01 || temp ? (x) => soft(x) / soft(Math.max(1, gain)) : (x) => x;
  let o = 0;
  for (let k = 0; k < n; k++) for (let j = 0; j < n; j++) for (let i = 0; i < n; i++) {
    let r = i / (n - 1), g = j / (n - 1), b = k / (n - 1);
    if (gain !== 1 || kr !== 1 || kg !== 1 || kb !== 1) {
      r = clamp1(roll(toGam(toLin(r) * kr))); g = clamp1(roll(toGam(toLin(g) * kg))); b = clamp1(roll(toGam(toLin(b) * kb)));
    }
    if (look.bw) { r = g = b = clamp1(r * look.bw[0] + g * look.bw[1] + b * look.bw[2]); }
    r = R(r); g = G(g); b = B(b);
    if (!look.bw && !look.plain) {
      let y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      const mx = Math.max(r, g, b), mn = Math.min(r, g, b), c = mx - mn;
      let s = sat, dh = 0, dl = 0;
      if (look.hue && c > 1e-4) {
        const h = 60 * (mx === r ? ((g - b) / c + 6) % 6 : mx === g ? (b - r) / c + 2 : (r - g) / c + 4), strong = Math.min(1, c * 2.5);
        for (const [at, wide, shift, ks, kl] of look.hue) {
          const d = Math.abs(((h - at + 540) % 360) - 180), w = Math.max(0, 1 - d / wide), q = w * w * (3 - 2 * w);
          dh += shift * q * strong; s *= 1 + (ks - 1) * q; dl += kl * q * strong;
        }
      }
      if (dh) { // 明るさを保ったまま色相を回す
        const a = (dh * Math.PI) / 180, co = Math.cos(a), si = Math.sin(a), u = r - y, v = b - y;
        const cr = u / 0.7874, cb = v / 0.9278, cr2 = cr * co - cb * si, cb2 = cr * si + cb * co;
        r = y + cr2 * 0.7874; b = y + cb2 * 0.9278; g = (y - 0.2126 * r - 0.0722 * b) / 0.7152;
      }
      y += dl; r = y + (r - y + dl) * s; g = y + (g - y + dl) * s; b = y + (b - y + dl) * s;
      const q = clamp1(y), a = (1 - q) * (1 - q), z = q * q;
      r += lo[0] * a + hi[0] * z; g += lo[1] * a + hi[1] * z; b += lo[2] * a + hi[2] * z;
    }
    out[o++] = clamp1(r); out[o++] = clamp1(g); out[o++] = clamp1(b); out[o++] = 1;
  }
  return out;
}

/* ---------- WebGL ---------- */

const VS = `#version 300 es
in vec2 p; out vec2 uv; void main(){ uv = p * .5 + .5; gl_Position = vec4(p, 0., 1.); }`;
// 小さくした絵から、全体（rgb）と明るいところだけ（a）を取り出す
const FS_PICK = `#version 300 es
precision highp float; in vec2 uv; out vec4 o; uniform sampler2D s;
void main(){ vec3 c = texture(s, uv).rgb; float l = max(c.r, max(c.g, c.b)); o = vec4(c, clamp((l - .72) / .28, 0., 1.)); }`;
const FS_BLUR = `#version 300 es
precision highp float; in vec2 uv; out vec4 o; uniform sampler2D s; uniform vec2 d;
void main(){ vec4 a = vec4(0.); float t = 0.; for (int i = -8; i <= 8; i++) { float x = float(i) / 8., w = exp(-3. * x * x); a += texture(s, uv + d * x) * w; t += w; } o = a / t; }`;
const FS_DEV = `#version 300 es
precision highp float; precision highp sampler3D;
in vec2 uv; out vec4 o;
uniform sampler2D s, wide, near, noise; uniform sampler3D cube;
uniform vec2 px, nk, no; uniform float n, haze, halo, vig, grain, chroma, sharp, ca; uniform vec4 leak; uniform vec3 leakAt;
void main(){
  vec2 c = uv - .5; vec3 q = texture(s, uv).rgb;
  if (ca > 0.) { float k = dot(c, c) * 4.; q.r = texture(s, uv - c * ca * k * 4.).r; q.b = texture(s, uv + c * ca * k * 4.).b; }
  if (sharp > 0.) { vec3 b = texture(s, uv + px * vec2(1., 0.)).rgb + texture(s, uv - px * vec2(1., 0.)).rgb + texture(s, uv + px * vec2(0., 1.)).rgb + texture(s, uv - px * vec2(0., 1.)).rgb;
    q = clamp(q + clamp((q - b * .25) * sharp, -.12, .12), 0., 1.); }
  vec4 w = texture(wide, uv), t = texture(near, uv);
  if (haze > 0.) { vec3 a = w.rgb * haze; q = mix(q, 1. - (1. - q) * (1. - a), .82); q = clamp((q - haze * .10) / (1. - haze * .10), 0., 1.); }
  q = texture(cube, (q * (n - 1.) + .5) / n).rgb;
  q = 1. - (1. - q) * (1. - vec3(1., .36, .13) * halo * t.a * (1. - .55 * q));
  if (leak.a > 0.) { float d = distance(vec2(uv.x, uv.y * leakAt.z), leakAt.xy); q = 1. - (1. - q) * (1. - leak.rgb * leak.a * exp(-d * d * 5.)); }
  float d = length(c) * 1.41421; q *= 1. - vig * clamp((d - .38) / .62, 0., 1.);
  float l = dot(q, vec3(.2126, .7152, .0722)); vec4 z = texture(noise, gl_FragCoord.xy * nk + no) - .5;
  q += (z.r * grain * (.35 + 1.3 * l * (1. - l) * 2.) + z.gba * chroma * (1. - .7 * l)) * .5;
  o = vec4(clamp(q, 0., 1.), 1.);
}`;

let noiseData = null;
function filmNoise() { // 少しなめらかにした粒（256×256）
  if (noiseData) return noiseData;
  const N = 256, a = new Float32Array(N * N * 4), d = new Uint8Array(N * N * 4);
  for (let i = 0; i < a.length; i++) a[i] = Math.random() + Math.random() + Math.random() - 1.5;
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) for (let c = 0; c < 4; c++) {
    const at = (u, v) => a[(((v + N) % N) * N + ((u + N) % N)) * 4 + c];
    const v = at(x, y) * 0.62 + (at(x + 1, y) + at(x - 1, y) + at(x, y + 1) + at(x, y - 1)) * 0.24;
    d[(y * N + x) * 4 + c] = Math.max(0, Math.min(255, 127.5 + v * 118));
  }
  return (noiseData = d);
}

class Film {
  constructor(canvas) {
    this.c = canvas;
    const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, preserveDrawingBuffer: true, powerPreference: 'high-performance' });
    if (!gl) throw new Error('webgl2');
    this.gl = gl;
    const make = (fs) => {
      const p = gl.createProgram();
      for (const [t, src] of [[gl.VERTEX_SHADER, VS], [gl.FRAGMENT_SHADER, fs]]) {
        const s = gl.createShader(t); gl.shaderSource(s, src); gl.compileShader(s);
        if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
        gl.attachShader(p, s);
      }
      gl.bindAttribLocation(p, 0, 'p'); gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
      const u = {}; for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const a = gl.getActiveUniform(p, i); u[a.name] = gl.getUniformLocation(p, a.name); }
      return { p, u };
    };
    this.pick = make(FS_PICK); this.blur = make(FS_BLUR); this.dev = make(FS_DEV);
    const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    const tex = (kind, filter, wrap) => { const t = gl.createTexture(); gl.bindTexture(kind, t); for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(kind, k, filter); for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T, ...(kind === gl.TEXTURE_3D ? [gl.TEXTURE_WRAP_R] : [])]) gl.texParameteri(kind, k, wrap); return t; };
    this.src = tex(gl.TEXTURE_2D, gl.LINEAR, gl.CLAMP_TO_EDGE);
    this.cube = tex(gl.TEXTURE_3D, gl.LINEAR, gl.CLAMP_TO_EDGE);
    this.noise = tex(gl.TEXTURE_2D, gl.LINEAR, gl.REPEAT);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, 256, 0, gl.RGBA, gl.UNSIGNED_BYTE, filmNoise());
    this.rt = [0, 1, 2, 3].map(() => { const t = tex(gl.TEXTURE_2D, gl.LINEAR, gl.CLAMP_TO_EDGE), f = gl.createFramebuffer(); return { t, f, w: 0, h: 0 }; });
    this.key = '';
  }
  get lost() { return this.gl.isContextLost(); }
  size(r, w, h) {
    const gl = this.gl; if (r.w === w && r.h === h) return;
    r.w = w; r.h = h; gl.bindTexture(gl.TEXTURE_2D, r.t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.bindFramebuffer(gl.FRAMEBUFFER, r.f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, r.t, 0);
  }
  pass(prog, to, from, set) {
    const gl = this.gl; gl.useProgram(prog.p); gl.bindFramebuffer(gl.FRAMEBUFFER, to ? to.f : null);
    gl.viewport(0, 0, to ? to.w : this.c.width, to ? to.h : this.c.height);
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, from); gl.uniform1i(prog.u.s, 0); set?.(prog.u); gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  /** 大きな写真の分の置き場所を返す */
  free() {
    const gl = this.gl; gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.src); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(4)); this.c.width = this.c.height = 1;
  }
  /** img（写真・映像）を w×h に現像して canvas に描く。still：光の漏れなど、撮った写真にだけ付くもの */
  draw(img, w, h, look, { temp = 0, ev = 0, still = false } = {}) {
    const gl = this.gl, k = `${look.id}:${temp.toFixed(3)}:${ev.toFixed(3)}`;
    if (this.c.width !== w || this.c.height !== h) { this.c.width = w; this.c.height = h; }
    gl.activeTexture(gl.TEXTURE1);
    if (this.key !== k) {
      this.key = k; const N = 33;
      gl.bindTexture(gl.TEXTURE_3D, this.cube); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texImage3D(gl.TEXTURE_3D, 0, gl.RGBA16F, N, N, N, 0, gl.RGBA, gl.FLOAT, buildCube(look, N, temp, ev));
    }
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.src); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    const long = Math.max(w, h), sw = Math.round((w / long) * 384), sh = Math.round((h / long) * 384), [A, B, C, D] = this.rt;
    for (const r of this.rt) this.size(r, sw, sh);
    let wide = A.t, near = A.t;
    if (look.haze || look.halo) {
      this.pass(this.pick, A, this.src);
      const blur = (from, to, x, y) => this.pass(this.blur, to, from, (u) => gl.uniform2f(u.d, x / sw, y / sh));
      blur(A.t, B, 9, 0); blur(B.t, C, 0, 9); near = C.t;
      if (look.haze) { blur(C.t, B, 26, 0); blur(B.t, D, 0, 26); wide = D.t; }
    }
    const L = still && look.leak && Math.random() < look.leak * 0.5, cell = long / 1500; // 粒の大きさは、写真の大きさに合わせる
    this.pass(this.dev, null, this.src, (u) => {
      const bind = (i, kind, t, name) => { gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(kind, t); gl.uniform1i(u[name], i); };
      bind(1, gl.TEXTURE_3D, this.cube, 'cube'); bind(2, gl.TEXTURE_2D, wide, 'wide'); bind(3, gl.TEXTURE_2D, near, 'near'); bind(4, gl.TEXTURE_2D, this.noise, 'noise');
      const f = (n, v) => gl.uniform1f(u[n], v || 0);
      f('n', 33); f('haze', look.haze); f('halo', look.halo); f('vig', look.vig); f('grain', look.grain); f('chroma', look.chroma); f('ca', look.ca); f('sharp', look.sharp);
      gl.uniform2f(u.px, long / 1700 / w, long / 1700 / h); gl.uniform2f(u.nk, 1 / (256 * Math.max(1, cell)), 1 / (256 * Math.max(1, cell))); gl.uniform2f(u.no, Math.random(), Math.random());
      const side = Math.random() < 0.5 ? -0.12 : 1.12;
      gl.uniform4f(u.leak, 1, 0.42 + Math.random() * 0.2, 0.12, L ? 0.55 + Math.random() * 0.35 : 0); gl.uniform3f(u.leakAt, side, Math.random(), h / w * 0.6);
    });
    gl.activeTexture(gl.TEXTURE0);
    return this.c;
  }
}

// WebGL が使えないときの、色だけの現像
function developPlain(ctx, w, h, look, temp, ev) {
  const n = 17, t = buildCube(look, n, temp, ev), im = ctx.getImageData(0, 0, w, h), d = im.data;
  for (let i = 0; i < d.length; i += 4) {
    const r = (d[i] / 255) * (n - 1), g = (d[i + 1] / 255) * (n - 1), b = (d[i + 2] / 255) * (n - 1);
    const r0 = Math.min(n - 2, r | 0), g0 = Math.min(n - 2, g | 0), b0 = Math.min(n - 2, b | 0), fr = r - r0, fg = g - g0, fb = b - b0, base = (b0 * n * n + g0 * n + r0) * 4;
    for (let c = 0; c < 3; c++) {
      const v = (dg, db) => t[base + (dg * n + db * n * n) * 4 + c] * (1 - fr) + t[base + (dg * n + db * n * n + 1) * 4 + c] * fr;
      d[i + c] = ((v(0, 0) * (1 - fg) + v(1, 0) * fg) * (1 - fb) + (v(0, 1) * (1 - fg) + v(1, 1) * fg) * fb) * 255;
    }
  }
  ctx.putImageData(im, 0, 0);
}
