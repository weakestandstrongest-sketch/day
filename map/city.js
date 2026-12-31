// 立体の地図：いま見えている所のタイルを読みこみながら、地面・水・道・影・建物・もや・六角形・道順を描く（WebGL2。ほかの部品は使わない）
// 場所の単位：ズーム16のタイルの 1/256（全国どこでも同じものさし）。引いた見方では、大まかなタイルと大きな六角形に切りかわる
(() => {
const S = 31, Q3 = Math.sqrt(3), OFF = 1048576, MUL = 4194304;
/* 六角形のます目。番号は1つの数にまとめる */
const HEX = window.HEX = {
  S, key: (a, b) => (a + OFF) * MUL + b + OFF, un: k => { const b = k % MUL; return [(k - b) / MUL - OFF, b - OFF]; }, NB: [[1, 0], [0, 1], [-1, 1], [-1, 0], [0, -1], [1, -1]],
  cell(X, Y, m = 1) { const R = S * m, q = (Q3 / 3 * X - Y / 3) / R, r = (2 / 3 * Y) / R, s = -q - r; let a = Math.round(q), b = Math.round(r); const c = Math.round(s), d = Math.abs(a - q), e = Math.abs(b - r), f = Math.abs(c - s); if (d > e && d > f) a = -b - c; else if (e > f) b = -a - c; return [a, b]; },
  mid: (a, b, m = 1) => [S * m * Q3 * (a + b / 2), S * m * 1.5 * b],
  // 緯度・経度 ⇔ 地図の単位
  to: (lat, lng) => { const r = lat * Math.PI / 180; return [(lng + 180) / 360 * 16777216, (1 - Math.asinh(Math.tan(r)) / Math.PI) / 2 * 16777216]; },
  ll: (X, Y) => ({ lat: Math.atan(Math.sinh(Math.PI * (1 - 2 * Y / 16777216))) * 180 / Math.PI, lng: X / 16777216 * 360 - 180 }),
  met: lat => 40075016.7 * Math.cos(lat * Math.PI / 180) / 16777216, // 1単位が何mか
};
const LV = [[.46, 15], [.19, 14], [.048, 12], [.011, 10], [.0014, 7], [0, 5]], CLS = ['p', 'r', 's', 'a', 'm', 'l', 'c'];
window.makeCity = function (cv, o = {}) {
const g = cv.getContext('webgl2', { antialias: true, stencil: true, alpha: false, powerPreference: 'high-performance' }); if (!g) return null;
const hx = h => typeof h !== 'string' ? h : [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255);
const COM = `#version 300 es
precision highp float;precision highp sampler2D;uniform mat4 V;uniform sampler2D M,Q;uniform float T,HA,Z,NI,HS;uniform vec4 MW;uniform vec3 QW;uniform vec2 TO,CP;uniform vec3 cF,cF2,cE,cG,cW,cW2,SD;
float h2(vec2 p){p=fract(p*vec2(233.34,851.73));p+=dot(p,p+23.45);return fract(p.x*p.y);}float ns(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+1.),f.x),f.y);}
float fb(vec2 p){return ns(p)*.55+ns(p*2.1+3.7)*.28+ns(p*4.3+9.1)*.17;}
float mk(vec2 w,float l){vec2 u=(w-MW.xy)/MW.z,a=step(vec2(0.),u)*step(u,vec2(1.));return textureLod(M,u,max(0.,l)).r*a.x*a.y;}
float opn(vec2 w){return mix(1.,smoothstep(.35,.65,mk(w,0.)),HA);}
float hexl(vec2 p){p/=31.*HS;vec2 r=vec2(1.7320508,3.),h=r*.5,a=mod(p,r)-h,b=mod(p-h,r)-h;vec2 q=dot(a,a)<dot(b,b)?a:b;q=abs(q);float d=max(dot(q,vec2(.5,.8660254)),q.x);return .8660254-d;}`;
const FOG = `vec3 mist(vec3 c,vec2 w,float o){vec2 q=w/(210.*HS)+vec2(T*.012,T*.006);float n=fb(q),m=fb(q+vec2(-.10,-.12));float lit=clamp((n-m)*2.6+.5,0.,1.);vec3 f=mix(cF,cF2,lit*.75+smoothstep(.45,.8,n)*.25);float l=dot(c,vec3(.3,.59,.11));
float near=mk(w,5.5+MW.w)*HA;f=mix(f,vec3(l)*.5+f*.5,mix(.34,.16,NI));float e=1.-smoothstep(.0,.045,abs(hexl(w)));f=mix(f,cE,e*smoothstep(.02,.42,near)*.34);float k=mix(mix(.93,.90,NI),.56,smoothstep(.12,.012,Z));vec3 outc=mix(c,f,k);float rim=(1.-mk(w,3.2+MW.w))*HA*o;c*=1.-rim*mix(.20,.35,NI);return mix(outc,c,o);}
vec3 haze(vec3 c,vec2 w){float d=length(w-CP)*Z;return mix(c,cF2,smoothstep(700.,2300.,d)*.75);}`;
const sh = (t, s) => { const x = g.createShader(t); g.shaderSource(x, s); g.compileShader(x); if (!g.getShaderParameter(x, g.COMPILE_STATUS) && !g.isContextLost()) throw Error(g.getShaderInfoLog(x) + s.slice(0, 60)); return x; };
const prog = (v, f, plain) => { const p = g.createProgram(); g.attachShader(p, sh(g.VERTEX_SHADER, COM + v)); g.attachShader(p, sh(g.FRAGMENT_SHADER, COM + (plain ? '' : FOG) + 'out vec4 o;' + f)); ['p', 'q', 's', 'a', 'b', 'c'].forEach((n, i) => g.bindAttribLocation(p, i, n)); g.linkProgram(p); if (!g.getProgramParameter(p, g.LINK_STATUS) && !g.isContextLost()) throw Error(g.getProgramInfoLog(p)); const u = {}; for (let i = 0, n = g.getProgramParameter(p, g.ACTIVE_UNIFORMS) || 0; i < n; i++) { const k = g.getActiveUniform(p, i).name; u[k] = g.getUniformLocation(p, k); } return { p, u }; };
const A = { p: 0, q: 1, s: 2, a: 3, b: 4, c: 5 };
/* 地面と水 */
const PG = prog(`in vec2 p;uniform float GR;out vec2 w;void main(){w=p*GR+CP;gl_Position=V*vec4(w.x,0.,w.y,1.);}`, `in vec2 w;void main(){vec2 u=(w-QW.xy)/QW.z,ia=step(vec2(0.),u)*step(u,vec2(1.));float in1=ia.x*ia.y;vec4 q=textureLod(Q,u,0.)*in1;float wt=smoothstep(.34,.66,textureLod(Q,u,1.3).r*in1),ao=textureLod(Q,u,2.6).g*in1;vec3 c=cG*(1.-ao*mix(.20,.45,NI))*(.985+.03*ns(w/(9.*HS)));float sd=textureLod(Q,u,3.5).r*in1;vec2 r=vec2(ns(w/(7.*HS)+T*.35),ns(w/(7.*HS)-T*.3+4.));vec3 wc=mix(cW2,cW,smoothstep(.35,1.,sd));wc+=(pow(r.x*r.y,3.)*1.6+(r.x-.5)*.05)*mix(.55,.35,NI)*mix(.05,1.,smoothstep(.015,.25,Z))*mix(cW2,vec3(1.),.4);c=mix(c,wc,wt);c+=cW2*mix(.10,.35,NI)*smoothstep(.15,.4,q.r)*(1.-wt);o=vec4(haze(mist(c,w,opn(w)),w),1.);}`);
/* 道・ふち・道順：両はしの丸い線 */
const PL = prog(`in vec2 q;in vec4 s;in vec2 p;uniform vec2 wd;uniform float mn,ex;out vec2 w,l;flat out float L,R;flat out vec2 D,ee;void main(){vec2 d=s.zw-s.xy;L=max(length(d),.0001);D=d/L;R=max(wd.x*.5,mn/Z*.5)*ex;vec2 n=vec2(-D.y,D.x);float px=1.5/Z,x=q.x<.5?-R-px:L+R+px,y=(q.y*2.-1.)*(R+px);w=s.xy+D*x+n*y+TO;l=vec2(x,y);ee=p;gl_Position=V*vec4(w.x,wd.y,w.y,1.);}`, `in vec2 w,l;flat in float L,R;flat in vec2 D,ee;uniform vec4 col,col2;uniform float mode,A,tot;void main(){float d=length(vec2(l.x-clamp(l.x,0.,L),l.y)),a=1.-smoothstep(R-max(fwidth(d),.001),R,d);if(a<=0.)discard;vec3 c=col.rgb;float al=col.a*a;
if(mode<.5){c=haze(mist(c,w,opn(w)),w);}
else if(mode<1.5){float f=max(0.,1.-d/R);f=f*f*f;float k=opn(w)*f*col.a;o=vec4(col.rgb*k*(1.-smoothstep(500.,1700.,length(w-CP)*Z))*A,1.);return;}
else if(mode>4.5){if(mode<5.5)o=vec4(c*a*A,1.);else o=vec4(1.-(1.-c)*a*A,1.);return;}
else if(mode<2.5){float f=max(0.,1.-d/R);al=f*f*col.a;}
else if(mode<3.5){float t=clamp((ee.x+clamp(l.x,0.,L))/tot,0.,1.);c=mix(col2.rgb,col.rgb,.35+.65*t);float pu=fract(t-T*.16);c+=pow(max(0.,1.-abs(pu-.5)*16.),2.)*.35;float s=clamp(l.y/R,-1.,1.);c*=1.+.16*(dot(vec2(D.y,-D.x)*s,vec2(.6,-.8)));}
o=vec4(c,al*A);}`);
/* 建物。gw：読みこんだばかりの街が、下からせり上がる */
const BV = `in vec4 a;in vec4 b;in vec4 c;uniform float mo,gw;uniform vec4 CL;out vec3 N,P;out vec2 k;flat out float hh,op,sd;void main(){vec2 cc=c.xy+TO;op=opn(cc);float gr=op*op*(3.-2.*op);hh=c.z*mix(.07,1.,gr)*gw;float y=a.y*hh;vec2 w=a.xz+TO;if(mo>.5){w+=SD.xy*SD.z*y;y=.03;}else y+=mo<-.5?.12:0.;P=vec3(w.x,y,w.y);N=b.xyz;k=vec2(b.w,a.y*hh);sd=c.w;gl_Position=V*vec4(P,1.);if(cc.x<CL.x||cc.y<CL.y||cc.x>CL.z||cc.y>CL.w)gl_Position=vec4(9.,9.,9.,1.);}`;
const PB = prog(BV, `in vec3 N,P;in vec2 k;flat in float hh,op,sd;uniform vec3 bT,bS,bL,bE;uniform float gl,rl;void main(){vec3 c;float roof=step(.5,N.y);vec3 L=normalize(vec3(-SD.x,1.05,-SD.y));float df=max(0.,dot(N,L));if(roof>.5){c=bT*(1.+(sd-.5)*.10);}else{c=mix(bS,bL,smoothstep(0.,.75,df))*(1.+(sd-.5)*.12);c*=mix(.62,1.,smoothstep(0.,1.,k.y/max(hh,4.)));
vec2 q=vec2(k.x/2.7,k.y/2.5),fw=fwidth(q);float fd=1.-smoothstep(.22,.62,max(fw.x,fw.y));vec2 id=floor(q),f=fract(q);float wi=smoothstep(.16,.24,f.x)*smoothstep(.84,.76,f.x)*smoothstep(.24,.34,f.y)*smoothstep(.80,.70,f.y);float r=h2(id+floor(sd*91.)*7.3),lit=step(.60-sd*.25,r)*step(1.,q.y);lit*=.55+.45*h2(id*3.1+sd);c=mix(c,c*mix(.86,.7,NI),wi*fd*.8);vec3 wc=mix(vec3(1.,.74,.40),vec3(1.,.90,.72),h2(id+5.));c+=gl*op*mix(wc*.20,wc*wi*lit*1.15,fd)*mix(vec3(1.),bE,rl);}
c=mix(mix(cF,cF2,.45+.2*roof),c,mix(mix(.16,.12,NI),1.,op));o=vec4(haze(c,P.xz),1.);}`), PS = prog(BV, `uniform vec4 col;flat in float hh,op,sd;in vec3 P;void main(){o=vec4(col.rgb,col.a*op*opn(P.xz)*(1.-smoothstep(900.,2200.,length(P.xz-CP)*Z)));}`), PE = prog(BV, `uniform vec4 col;flat in float hh,op,sd;in vec3 P;void main(){o=vec4(col.rgb,col.a*mix(.10,1.,op)*(1.-smoothstep(300.,1500.,length(P.xz-CP)*Z))*smoothstep(.28,.8,Z));}`);
/* 下ごしらえの絵：水と建物の足もと（Q）、開いた六角形（M） */
const F2 = prog(`in vec2 p;in vec4 a;uniform vec3 QX;uniform float mo;uniform vec4 LR;out vec2 v;void main(){vec2 w=(mo<.5?p:mo<1.5?a.xz:p)+TO;gl_Position=vec4((w-QX.xy)/QX.z*2.-1.,0.,1.);if(mo>1.5)gl_Position=vec4(p*2.-1.,0.,1.);v=(QX.xy+p*QX.z-LR.xy)/LR.zw;}`, `in vec2 v;uniform float mo;uniform vec4 col;uniform sampler2D LM;void main(){if(mo>2.5){vec2 a=step(vec2(0.),v)*step(v,vec2(1.));o=vec4(1.-texture(LM,v).r*a.x*a.y,0.,0.,1.);}else o=col;}`, 1), FM = prog(`in vec2 p;in vec4 s;uniform vec3 QX;out float u;void main(){u=s.z;gl_Position=vec4((s.xy+p*HS-QX.xy)/QX.z*2.-1.,0.,1.);}`, `in float u;void main(){o=vec4(u,0.,0.,1.);}`, 1);
const buf = (d, u = g.STATIC_DRAW) => { const b = g.createBuffer(); g.bindBuffer(g.ARRAY_BUFFER, b); g.bufferData(g.ARRAY_BUFFER, d, u); return b; }, vb = set => { const v = g.createVertexArray(); g.bindVertexArray(v); set(); g.bindVertexArray(null); return v; };
const at = (l, n, st, of, dv) => { g.enableVertexAttribArray(l); g.vertexAttribPointer(l, n, g.FLOAT, false, st, of); g.vertexAttribDivisor(l, dv || 0); };
const f32 = a => new Float32Array(a), qb = buf(f32([0, 0, 1, 0, 0, 1, 1, 1])), gb = buf(f32([-1, -1, 1, -1, -1, 1, 1, 1])), vG = vb(() => { g.bindBuffer(g.ARRAY_BUFFER, gb); at(A.p, 2, 8, 0); }), vQ = vb(() => { g.bindBuffer(g.ARRAY_BUFFER, qb); at(A.p, 2, 8, 0); });
const strip = (b, st) => vb(() => { g.bindBuffer(g.ARRAY_BUFFER, qb); at(A.q, 2, 8, 0); g.bindBuffer(g.ARRAY_BUFFER, b); at(A.s, 4, st, 0, 1); if (st > 16) at(A.p, 2, st, 16, 1); });
const segs = L => { const o = []; for (const P of L) { let s = 0; for (let i = 1; i < P.length; i++) { const a = P[i - 1], b = P[i], l = Math.hypot(a[0] - b[0], a[1] - b[1]); o.push(a[0], a[1], b[0], b[1], s, 0); s += l; } } return o; };
const dyn = () => { const b = buf(f32(6), g.DYNAMIC_DRAW); return { b, v: strip(b, 24), n: 0, put(d) { g.bindBuffer(g.ARRAY_BUFFER, b); g.bufferData(g.ARRAY_BUFFER, f32(d), g.DYNAMIC_DRAW); this.n = d.length / 6; } }; }, EDG = dyn(), TR = dyn(); let trL = 1, trP = null;
const MM = 2048, tex = u => { const t = g.createTexture(); g.activeTexture(g.TEXTURE0 + u); g.bindTexture(g.TEXTURE_2D, t); for (const [k, v] of [[g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE], [g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR]]) g.texParameteri(g.TEXTURE_2D, k, v); g.texStorage2D(g.TEXTURE_2D, 12, u ? g.RG8 : g.R8, MM, MM); return t; }, tM = tex(0), tQ = tex(1);
const fb = (t, f) => { const b = g.createFramebuffer(); g.bindFramebuffer(g.FRAMEBUFFER, b); if (t) g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, t, 0); if (f) { const r = g.createRenderbuffer(); g.bindRenderbuffer(g.RENDERBUFFER, r); f(r); } g.bindFramebuffer(g.FRAMEBUFFER, null); return b; };
const ms = Math.min(4, g.getParameter(g.MAX_SAMPLES) || 0), fQ = fb(tQ, () => { g.renderbufferStorage(g.RENDERBUFFER, g.DEPTH24_STENCIL8, MM, MM); g.framebufferRenderbuffer(g.FRAMEBUFFER, g.DEPTH_STENCIL_ATTACHMENT, g.RENDERBUFFER, g.getParameter(g.RENDERBUFFER_BINDING)); }), fM = fb(tM), fS = fb(null, () => { g.renderbufferStorageMultisample(g.RENDERBUFFER, ms, g.R8, MM, MM); g.framebufferRenderbuffer(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.RENDERBUFFER, g.getParameter(g.RENDERBUFFER_BINDING)); });
/* 日本全体の見え方では、タイルに海の面がないので、海岸線から作っておいた陸の絵を使う（1点＝384） */
let tL = null; if (o.land) { const im = new Image(); im.onload = () => { if (!alive) return; const t = g.createTexture(); g.activeTexture(g.TEXTURE2); g.bindTexture(g.TEXTURE_2D, t); g.pixelStorei(g.UNPACK_ALIGNMENT, 1); g.texImage2D(g.TEXTURE_2D, 0, g.R8, g.RED, g.UNSIGNED_BYTE, im); g.generateMipmap(g.TEXTURE_2D); for (const [k, v] of [[g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE], [g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR]]) g.texParameteri(g.TEXTURE_2D, k, v); tL = t; qd = 1; o.onload && o.onload(); }; im.src = o.land; }
const LAND = [14115200, 5995648, 3165 * 384, 3231 * 384];
const fan = []; for (let i = 0; i < 6; i++) { const a = Math.PI / 180 * (60 * i - 30), b = a + Math.PI / 3, R = S * 1.015; fan.push(0, 0, Math.cos(a) * R, Math.sin(a) * R, Math.cos(b) * R, Math.sin(b) * R); } const hb = buf(f32(fan)), hi = buf(f32(4), g.DYNAMIC_DRAW), vH = vb(() => { g.bindBuffer(g.ARRAY_BUFFER, hb); at(A.p, 2, 8, 0); g.bindBuffer(g.ARRAY_BUFFER, hi); at(A.s, 4, 16, 0, 1); });

/* ---- タイル ---- */
const tiles = new Map(); let work = null, wid = 0, waits = new Map(), busy = 0, queue = [], clock = 0, sel = [], selS = '', bytes = 0, alive = true, trouble = 0;
try { if (o.worker) { work = new Worker(o.worker); work.onmessage = e => { const f = waits.get(e.data.id); waits.delete(e.data.id); f && f(e.data.bad ? null : e.data.o); }; work.onerror = () => { work = null; for (const f of waits.values()) f(undefined); waits.clear(); }; } } catch (e) { work = null; }
const parse = (b, z) => new Promise(r => { const here = () => { try { r(mapTile(b, z)); } catch (e) { r(null); } }; if (!work) return here(); const id = ++wid; waits.set(id, v => v === undefined ? r(null) : r(v)); work.postMessage({ id, buf: b, z }); });
async function load(t) {
  busy++; t.st = 1; let d = null, none = false;
  try { const b = await o.tile(t.z, t.x, t.y); if (b === null) none = true; else d = await parse(b, t.z); trouble = 0; } catch (e) { trouble++; }
  busy--; if (!alive || !tiles.has(t.k)) return pump();
  if (d) { make(t, d); t.st = 2; t.born = clock; } else { t.st = none ? 3 : 4; t.again = performance.now() + 12000; } selS = ''; pump(); o.onload && o.onload();
}
function pump() { while (busy < 6 && queue.length) { const t = queue.shift(); if (tiles.get(t.k) === t && !t.st) load(t); } }
function make(t, d) {
  t.names = d.names.map(n => ({ n: n[0], k: n[1], x: t.X + n[2], y: t.Y + n[3] })); const own = t.own = [];
  const B = a => { const b = buf(a); own.push(['b', b]); bytes += t.by = (t.by || 0) + a.byteLength; return b; }, VA = f => { const v = vb(f); own.push(['v', v]); return v; }; bytes -= t.by || 0; t.by = 0;
  const box = b => VA(() => { g.bindBuffer(g.ARRAY_BUFFER, b); at(A.a, 4, 48, 0); at(A.b, 4, 48, 16); at(A.c, 4, 48, 32); });
  if (d.tri.length) { t.tri = box(B(d.tri)); t.nw = d.nw; t.nr = d.nr; } if (d.edge.length) { t.edg = box(B(d.edge)); t.ne = d.edge.length / 12; }
  if (d.water.length) { const b = B(d.water); t.wat = VA(() => { g.bindBuffer(g.ARRAY_BUFFER, b); at(A.p, 2, 8, 0); }); t.nwt = d.water.length / 2; }
  t.ln = {}; for (const k in d.lines) { const b = B(d.lines[k]), v = strip(b, 16); own.push(['v', v]); t.ln[k] = { v, n: d.lines[k].length / 4 }; }
  bytes = 0; for (const q of tiles.values()) bytes += q.by || 0;
}
function drop(t) { tiles.delete(t.k); for (const [k, x] of t.own || []) k === 'b' ? g.deleteBuffer(x) : g.deleteVertexArray(x); bytes -= t.by || 0; }
const get = (z, x, y) => { const k = z + '/' + x + '/' + y; let t = tiles.get(k); if (!t) { const w = 256 * 2 ** (16 - z); tiles.set(k, t = { k, z, x, y, w, X: x * w, Y: y * w, st: 0, used: clock }); } t.used = clock; if (t.st === 4 && performance.now() > t.again) t.st = 0; return t; };
/* いまの見え方に要るタイルを選ぶ。まだ来ていない所は、ほかの大きさのタイルで埋める */
function pick() {
  const Z0 = LV.findIndex(l => ZZ >= l[0]), z = LV[Z0][1], w = 256 * 2 ** (16 - z), c = [[0, 0], [W, 0], [W, H], [0, H]].map(p => me.at(p[0], p[1], 1700)), xs = c.map(p => p[0]), ys = c.map(p => p[1]); const need = [];
  const inside = (x, y) => { for (let i = 0; i < 4; i++) { const a = c[i], b = c[(i + 1) % 4]; if ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]) < -w * .72 * Math.hypot(b[0] - a[0], b[1] - a[1])) return false; } return true; };
  for (let x = Math.floor(Math.min(...xs) / w); x <= Math.floor(Math.max(...xs) / w); x++) for (let y = Math.floor(Math.min(...ys) / w); y <= Math.floor(Math.max(...ys) / w); y++) if (inside((x + .5) * w, (y + .5) * w)) need.push([x, y, Math.hypot((x + .5) * w - me.c[0], (y + .5) * w - me.c[1])]);
  need.sort((a, b) => a[2] - b[2]); need.length = Math.min(need.length, 40); queue = []; const out = new Map(), ask = t => { if (!t.st) queue.push(t); }, add = (t, X, Y, w) => { let q = out.get(t.k); if (!q) out.set(t.k, q = { t, r: [] }); q.r.push([X, Y, X + w, Y + w]); };
  const back = []; for (const [x, y] of need) { const t = get(z, x, y); ask(t); if (t.st === 2) { add(t, t.X, t.Y, w); continue; }
    let hit = null; for (let i = Z0 + 1; i < LV.length; i++) { const q = 2 ** (z - LV[i][1]), p = tiles.get(LV[i][1] + '/' + Math.floor(x / q) + '/' + Math.floor(y / q)); if (p && p.st === 2) { p.used = clock; hit = p; break; } }
    if (hit) add(hit, t.X, t.Y, w); if (t.st > 2 && Z0 < LV.length - 1 && !(hit && hit.z === LV[Z0 + 1][1])) { for (let i = Z0 + 1; i < LV.length; i++) { const q = 2 ** (z - LV[i][1]), p = get(LV[i][1], Math.floor(x / q), Math.floor(y / q)); if (p.st === 2) break; if (p.st < 3) { back.push(p); break; } } } // 海の上など、細かいタイルがない所
    if (!hit && Z0 > 0) { const z2 = LV[Z0 - 1][1], q = 2 ** (z2 - z); for (const p of tiles.values()) if (p.st === 2 && p.z === z2 && Math.floor(p.x / q) === x && Math.floor(p.y / q) === y) { p.used = clock; add(p, p.X, p.Y, p.w); } } }
  back.forEach(ask); pump(); sel = [...out.values()].sort((a, b) => a.t.z - b.t.z); const s = sel.map(q => q.t.k + ':' + q.r.length).join(' '); if (s !== selS) { selS = s; qd = 1; }
  if (bytes > 1.5e8 || tiles.size > 160) for (const t of [...tiles.values()].sort((a, b) => a.used - b.used)) { if (bytes < 1.1e8 && tiles.size < 110 || t.used === clock) break; if (t.st !== 1) drop(t); }
  me.wait = queue.length + busy; me.off = trouble > 3;
}
/* 水と足もとの絵を、いまの窓の大きさで描きなおす */
let qw = null, mw = null, qd = 1, md = 1, OX = 0, OY2 = 0, HS = 1, sets = [], fresh = [];
function water() {
  g.bindFramebuffer(g.FRAMEBUFFER, fQ); g.viewport(0, 0, MM, MM); g.clearColor(0, 0, 0, 1); g.clearStencil(0); g.stencilMask(255); g.colorMask(true, true, true, true); g.disable(g.DEPTH_TEST); g.disable(g.CULL_FACE); g.disable(g.SCISSOR_TEST); g.clear(g.COLOR_BUFFER_BIT | g.STENCIL_BUFFER_BIT); g.useProgram(F2.p); const u = F2.u; g.uniform3f(u.QX, qw.x - OX, qw.y - OY2, qw.w); if (tL && ZZ < .011) { g.disable(g.BLEND); g.activeTexture(g.TEXTURE2); g.bindTexture(g.TEXTURE_2D, tL); g.uniform1i(u.LM, 2); g.uniform4f(u.LR, LAND[0] - OX, LAND[1] - OY2, LAND[2], LAND[3]); g.uniform1f(u.mo, 3); g.bindVertexArray(vQ); g.drawArrays(g.TRIANGLE_STRIP, 0, 4); } else g.uniform1i(u.LM, 2); g.enable(g.SCISSOR_TEST);
  for (const { t, r } of sel) { g.uniform2f(u.TO, t.X - OX, t.Y - OY2); for (const [a, b, c, d] of r) {
    const k = MM / qw.w, x0 = Math.max(0, Math.round((a - qw.x) * k)), y0 = Math.max(0, Math.round((b - qw.y) * k)), x1 = Math.min(MM, Math.round((c - qw.x) * k)), y1 = Math.min(MM, Math.round((d - qw.y) * k)); if (x1 <= x0 || y1 <= y0) continue; g.scissor(x0, y0, x1 - x0, y1 - y0);
    if (t.wat) { g.disable(g.BLEND); g.enable(g.STENCIL_TEST); g.colorMask(false, false, false, false); g.stencilFunc(g.ALWAYS, 0, 255); g.stencilOp(g.KEEP, g.KEEP, g.INVERT); g.uniform1f(u.mo, 0); g.bindVertexArray(t.wat); g.drawArrays(g.TRIANGLES, 0, t.nwt); g.colorMask(true, true, true, true); g.stencilFunc(g.NOTEQUAL, 0, 255); g.stencilOp(g.KEEP, g.KEEP, g.ZERO); g.uniform1f(u.mo, 2); g.uniform4f(u.col, 1, 0, 0, 1); g.bindVertexArray(vQ); g.drawArrays(g.TRIANGLE_STRIP, 0, 4); g.disable(g.STENCIL_TEST); }
    if (t.tri) { g.enable(g.BLEND); g.blendEquation(g.FUNC_ADD); g.blendFunc(g.ONE, g.ONE); g.uniform1f(u.mo, 1); g.uniform4f(u.col, 0, 1, 0, 1); g.bindVertexArray(t.tri); g.drawArrays(g.TRIANGLES, t.nw, t.nr); }
  } }
  g.disable(g.SCISSOR_TEST); g.disable(g.BLEND); g.bindFramebuffer(g.FRAMEBUFFER, null); g.activeTexture(g.TEXTURE1); g.bindTexture(g.TEXTURE_2D, tQ); g.generateMipmap(g.TEXTURE_2D);
}
const lvl = m => Math.round(Math.log2(m) / 2), has = (m, a, b) => { const s = sets[lvl(m)]; return !!s && s.has(HEX.key(a, b)); };
function mask() {
  const s = sets[lvl(HS)] || new Map(), d = [], x1 = mw.x + mw.w, y1 = mw.y + mw.w, E = 60 * HS; const now = clock; let mv = 0;
  for (const [k, t] of s) { const [a, b] = HEX.un(k), p = HEX.mid(a, b, HS); if (p[0] < mw.x - E || p[1] < mw.y - E || p[0] > x1 + E || p[1] > y1 + E) continue; const u = t < 0 ? 1 : Math.max(0, Math.min(1, (now - t) / .8)); if (u < 1) mv = 1; d.push(p[0] - OX, p[1] - OY2, u, 0); }
  g.bindBuffer(g.ARRAY_BUFFER, hi); g.bufferData(g.ARRAY_BUFFER, f32(d), g.DYNAMIC_DRAW); g.bindFramebuffer(g.FRAMEBUFFER, fS); g.viewport(0, 0, MM, MM); g.colorMask(true, true, true, true); g.clearColor(0, 0, 0, 1); g.disable(g.DEPTH_TEST); g.disable(g.STENCIL_TEST); g.clear(g.COLOR_BUFFER_BIT); g.useProgram(FM.p); g.uniform3f(FM.u.QX, mw.x - OX, mw.y - OY2, mw.w); g.uniform1f(FM.u.HS, HS); g.enable(g.BLEND); g.blendEquation(g.MAX); g.blendFunc(g.ONE, g.ONE); g.bindVertexArray(vH); if (d.length) g.drawArraysInstanced(g.TRIANGLES, 0, 18, d.length / 4); g.blendEquation(g.FUNC_ADD); g.disable(g.BLEND);
  g.bindFramebuffer(g.READ_FRAMEBUFFER, fS); g.bindFramebuffer(g.DRAW_FRAMEBUFFER, fM); g.blitFramebuffer(0, 0, MM, MM, 0, 0, MM, MM, g.COLOR_BUFFER_BIT, g.NEAREST); g.bindFramebuffer(g.FRAMEBUFFER, null); g.activeTexture(g.TEXTURE0); g.bindTexture(g.TEXTURE_2D, tM); g.generateMipmap(g.TEXTURE_2D);
  if (md === 1) { // ふちの線：となりが閉じている辺をつないで、角を丸める
    const R = S * HS, HX = [...Array(6)].map((_, i) => [Math.cos(Math.PI / 180 * (60 * i - 30)) * R, Math.sin(Math.PI / 180 * (60 * i - 30)) * R]), m = new Map(), K = (x, y) => Math.round((x - mw.x) * 4 / HS) * 1048576 + Math.round((y - mw.y) * 4 / HS), into = new Set();
    for (const k of s.keys()) { const [a, b] = HEX.un(k), p = HEX.mid(a, b, HS); if (p[0] < mw.x - E || p[1] < mw.y - E || p[0] > x1 + E || p[1] > y1 + E) continue; HEX.NB.forEach(([u, v], i) => { if (s.has(HEX.key(a + u, b + v))) return; const e = HX[i], f = HX[(i + 1) % 6], z = K(p[0] + f[0], p[1] + f[1]); m.set(K(p[0] + e[0], p[1] + e[1]), [p[0] + e[0] - OX, p[1] + e[1] - OY2, z, p[0] + f[0] - OX, p[1] + f[1] - OY2]); into.add(z); }); }
    const L = [], go = c0 => { const P = []; let c = c0, e; while ((e = m.get(c))) { m.delete(c); P.push([e[0], e[1]]); c = e[2]; if (!m.has(c)) { if (c !== c0) P.push([e[3], e[4]]); break; } } const n = P.length, sh = c === c0; if (n < 2) return; const o = []; for (let i = 0; i < n; i++) { const p = P[i], a = P[i - 1] || (sh ? P[n - 1] : null), q = P[i + 1] || (sh ? P[0] : null); if (!a || !q) { o.push(p); continue; } const A1 = .36, x = [p[0] + (a[0] - p[0]) * A1, p[1] + (a[1] - p[1]) * A1], y = [p[0] + (q[0] - p[0]) * A1, p[1] + (q[1] - p[1]) * A1]; for (let j = 0; j <= 3; j++) { const t = j / 3, u = 1 - t; o.push([u * u * x[0] + 2 * u * t * p[0] + t * t * y[0], u * u * x[1] + 2 * u * t * p[1] + t * t * y[1]]); } } if (sh) o.push(o[0]); L.push(o); };
    for (const k of [...m.keys()]) if (!into.has(k) && m.has(k)) go(k); while (m.size) go(m.keys().next().value); EDG.put(segs(L));
  }
  md = mv ? 2 : 0;
}

/* ---- カメラ ---- */
const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let s = 0; for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = s; } return o; }; let VP = new Float32Array(16), W = 1, H = 1, ZZ = 1, EY = [0, 0, 0], BX, BY, BZ, OYY = 0, last = ''; const FV = .52, TF = Math.tan(FV / 2);
const wipe = () => { qd = md = 1; if (trP) me.trail(trP, 1); };
const me = {
  c: [0, 0], wait: 0, gl: g,
  size(w, h, D) { W = w; H = h; cv.width = w * D; cv.height = h * D; last = ''; },
  look(c, oy) {
    const hs = 4 ** Math.max(0, Math.ceil(Math.log(.24 / c.z) / Math.log(4) - .001)), far = Math.max(Math.abs(c.x - OX), Math.abs(c.y - OY2)) > 60000 * hs; if (hs !== HS || far || !OX) { const chg = hs !== HS; HS = hs; const a = Q3 * S * HS, b = 3 * S * HS; OX = Math.round(c.x / a) * a; OY2 = Math.round(c.y / b) * b; wipe(); if (chg) mw = qw = null; }
    const s = Math.max(0, Math.min(1, (c.z - .3) / .85)), k = s * s * (3 - 2 * s), lo = Math.max(0, Math.min(1, (c.z - .004) / .1)), ph = .18 + .32 * lo + .50 * k, yw = c.r || 0, d = H / 2 / TF / c.z, x = c.x - OX, y = c.y - OY2; ZZ = c.z; OYY = oy; const f = [Math.sin(yw) * Math.sin(ph), -Math.cos(ph), -Math.cos(yw) * Math.sin(ph)]; EY = [x - f[0] * d, -f[1] * d, y - f[2] * d]; const r = [Math.cos(yw), 0, Math.sin(yw)], u = [r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0]]; BX = r; BY = u; BZ = f;
    const v = new Float32Array([r[0], u[0], -f[0], 0, r[1], u[1], -f[1], 0, r[2], u[2], -f[2], 0, -(r[0] * EY[0] + r[1] * EY[1] + r[2] * EY[2]), -(u[0] * EY[0] + u[1] * EY[1] + u[2] * EY[2]), f[0] * EY[0] + f[1] * EY[1] + f[2] * EY[2], 1]), n = d * .12, F = d * 9, sy = 1 - 2 * oy / H, p = new Float32Array([1 / TF * H / W, 0, 0, 0, 0, 1 / TF, 0, 0, 0, -sy, -(F + n) / (F - n), -1, 0, 0, -2 * F * n / (F - n), 0]); VP = mul(p, v); this.d = d; this.c = [c.x, c.y];
    const win = (q, m) => { const w = 3072 * 2 ** Math.ceil(Math.log2(1 / c.z) - .2); return q && q.w === w && Math.abs(c.x - q.x - w / 2) < w * m && Math.abs(c.y - q.y - w / 2) < w * m ? q : { w, x: c.x - w / 2, y: c.y - w / 2 }; }, a = win(qw, .09), b = win(mw, .09); if (a !== qw) { qw = a; qd = 1; } if (b !== mw) { mw = b; md = 1; }
  },
  pr(X, Y, h = 0) { X -= OX; Y -= OY2; const w = VP[3] * X + VP[7] * h + VP[11] * Y + VP[15]; if (w < this.d * .1) return [-9999, -9999, 1]; return [((VP[0] * X + VP[4] * h + VP[8] * Y + VP[12]) / w * .5 + .5) * W, (.5 - (VP[1] * X + VP[5] * h + VP[9] * Y + VP[13]) / w * .5) * H, this.d / w]; },
  /* 画面の点 → 地面の点。far：遠すぎる所は、この距離（画面のpx）まで */
  at(x, y, far) { const a = (x / W * 2 - 1) * TF * W / H, b = ((1 - y / H * 2) - (1 - 2 * OYY / H)) * TF, d = [0, 1, 2].map(i => BZ[i] + BX[i] * a + BY[i] * b); if (d[1] > -.05) d[1] = -.05; const t = -EY[1] / d[1]; let X = EY[0] + d[0] * t + OX, Y = EY[2] + d[2] * t + OY2; if (far) { const l = Math.hypot(X - this.c[0], Y - this.c[1]) * ZZ; if (l > far) { X = this.c[0] + (X - this.c[0]) * far / l; Y = this.c[1] + (Y - this.c[1]) * far / l; } } return [X, Y]; },
  /* 六角形：levels[i] は、大きさ 4^i のますの Map（番号 → 開いた時刻。はじめから開いていれば −1） */
  cells(levels) { sets = levels; md = 1; }, cellsMoved() { md = 1; }, get hs() { return HS; }, open(X, Y) { const [a, b] = HEX.cell(X, Y, HS); return has(HS, a, b); },
  trail(P, keep) { trP = P; if (!keep && !P.length) { TR.n = 0; return; } const d = segs([P.map(p => [p[0] - OX, p[1] - OY2])]); TR.put(d); trL = 1; if (d.length) trL = d[d.length - 2] + Math.hypot(d[d.length - 6] - d[d.length - 4], d[d.length - 5] - d[d.length - 3]) || 1; },
  names() { const o = []; for (const { t, r } of sel) for (const n of t.names || []) if (r.some(b => n.x >= b[0] && n.y >= b[1] && n.x < b[2] && n.y < b[3])) o.push(n); return o; },
  get tiles() { return tiles; }, end() { alive = false; if (work) work.terminate(); const x = g.getExtension('WEBGL_lose_context'); if (x) x.loseContext(); },
  draw(t, T, HA) {
    clock = T; const s = [this.c[0].toFixed(0), this.c[1].toFixed(0), ZZ.toPrecision(3), W, H, BZ[0].toFixed(2)].join(); if (s !== last || !selS || T - (this.pt || 0) > 1) { last = s; this.pt = T; pick(); } if (qd) { water(); qd = 0; } if (md) mask();
    g.viewport(0, 0, cv.width, cv.height); const bgc = hx(t.f2); g.clearColor(bgc[0], bgc[1], bgc[2], 1); g.stencilMask(255); g.depthMask(true); g.colorMask(true, true, true, true); g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT | g.STENCIL_BUFFER_BIT); g.activeTexture(g.TEXTURE0); g.bindTexture(g.TEXTURE_2D, tM); g.activeTexture(g.TEXTURE1); g.bindTexture(g.TEXTURE_2D, tQ);
    const use = q => { g.useProgram(q.p); const u = q.u, f3 = (k, c) => u[k] && g.uniform3fv(u[k], hx(c)), f1 = (k, v) => u[k] && g.uniform1f(u[k], v); g.uniformMatrix4fv(u.V, false, VP); u.M && g.uniform1i(u.M, 0); u.Q && g.uniform1i(u.Q, 1); f1('T', T % 9000); f1('HA', HA); f1('Z', ZZ); f1('NI', t.ni); f1('HS', HS); u.MW && g.uniform4f(u.MW, mw.x - OX, mw.y - OY2, mw.w, Math.log2(3 * HS / (mw.w / MM))); u.QW && g.uniform3f(u.QW, qw.x - OX, qw.y - OY2, qw.w); u.TO && g.uniform2f(u.TO, 0, 0); u.CP && g.uniform2f(u.CP, this.c[0] - OX, this.c[1] - OY2); u.SD && g.uniform3f(u.SD, .80, .60, t.sl); f3('cF', t.f); f3('cF2', t.f2); f3('cE', t.e); f3('cG', t.bg); f3('cW', t.w); f3('cW2', t.w2); return u; };
    const set = (u, wd, mn, ex, mode, c, a, c2, a2, y = 0, al = 1) => { g.uniform2f(u.wd, wd, y); g.uniform1f(u.mn, mn); g.uniform1f(u.ex, ex); g.uniform1f(u.mode, mode); g.uniform4f(u.col, ...hx(c), a); g.uniform4f(u.col2, ...hx(c2 || c), a2 || 0); g.uniform1f(u.A, al); g.uniform1f(u.tot, trL); }, one = R => { if (!R.n) return; g.bindVertexArray(R.v); g.drawArraysInstanced(g.TRIANGLE_STRIP, 0, 4, R.n); }, age = t => { const u = Math.min(1, (T - (t.born ?? -9)) / .7); return u >= 1 ? 1 : u * u * (3 - 2 * u); };
    const roads = (u, k, ...a) => { set(u, ...a); for (const { t } of sel) { const R = t.ln[k]; if (!R) continue; g.uniform2f(u.TO, t.X - OX, t.Y - OY2); g.uniform1f(u.A, age(t)); one(R); } g.uniform2f(u.TO, 0, 0); };
    g.disable(g.DEPTH_TEST); g.disable(g.BLEND); g.disable(g.CULL_FACE); { const u = use(PG); g.uniform1f(u.GR, 5200 / ZZ); g.bindVertexArray(vG); g.drawArrays(g.TRIANGLE_STRIP, 0, 4); }
    g.enable(g.BLEND); g.blendFunc(g.SRC_ALPHA, g.ONE_MINUS_SRC_ALPHA); let u = use(PL); const nr = ZZ > .3, wide = ZZ > .048;
    if (nr) { roads(u, 'p', 2.2, .4, 1, 0, t.r, .8); roads(u, 'r', 3.4, .45, 1, 0, t.r, 1); if (t.cs2) { roads(u, 's', 7.4, 1.6, 1, 0, t.cs2, 1); roads(u, 'a', 11, 1.6, 1, 0, t.cs2, 1); } }
    roads(u, 'l', 2.4, .7, 1, 0, t.l, wide ? 1 : .8); roads(u, 's', 5.6, wide ? .8 : .6, 1, 0, t.s, wide ? 1 : .55); roads(u, 'a', 8.6, 1.2, 1, 0, t.a, 1); if (!wide) roads(u, 'c', 0, 1.1, 1, 0, t.ec, .7);
    const boxes = (u, f) => { for (const q of sel) { const x = q.t; if (!x.tri) continue; g.uniform2f(u.TO, x.X - OX, x.Y - OY2); g.uniform1f(u.gw, age(x)); for (const b of x.w === q.r[0][2] - q.r[0][0] ? [[-1e9, -1e9, 1e9, 1e9]] : q.r.map(r => [r[0] - OX, r[1] - OY2, r[2] - OX, r[3] - OY2])) { g.uniform4f(u.CL, ...b); f(x); } } };
    if (ZZ > .15) { g.enable(g.STENCIL_TEST); g.stencilFunc(g.EQUAL, 0, 255); g.stencilOp(g.KEEP, g.KEEP, g.INCR); u = use(PS); g.uniform1f(u.mo, 1); g.uniform4f(u.col, ...hx(t.sc), t.sa * Math.min(1, Math.max(0, (ZZ - .15) * 3))); boxes(u, x => { g.bindVertexArray(x.tri); g.drawArrays(g.TRIANGLES, 0, x.nw + x.nr); }); g.disable(g.STENCIL_TEST); }
    u = use(PL); roads(u, 'm', 11.5, wide ? 2.4 : 1.8, 1, 0, t.mc, wide ? 1 : .6); roads(u, 'm', 9, wide ? 1.6 : 1.1, 1, 0, t.m, 1);
    if (t.rg && ZZ > .1) { const f = Math.min(1, (ZZ - .1) * 5); g.blendEquation(g.MAX); g.blendFunc(g.ONE, g.ONE); roads(u, 'a', 9, 1.6, 2.6, 1, t.gc, t.rg * .55 * f, t.gc, 0); roads(u, 'm', 12, 2.4, 2.8, 1, t.gc, t.rg * f, t.gc, 0); g.blendEquation(g.FUNC_ADD); g.blendFunc(g.SRC_ALPHA, g.ONE_MINUS_SRC_ALPHA); }
    if (ZZ > .1) { g.enable(g.DEPTH_TEST); g.depthFunc(g.LEQUAL); g.disable(g.BLEND); u = use(PB); g.uniform1f(u.mo, 0); for (const [k, c] of [['bT', t.bt], ['bS', t.bs], ['bL', t.bl], ['bE', t.gc]]) g.uniform3fv(u[k], hx(c)); g.uniform1f(u.gl, t.gl); g.uniform1f(u.rl, t.mono ? 1 : 0); g.enable(g.POLYGON_OFFSET_FILL); g.polygonOffset(1, 1); boxes(u, x => { g.bindVertexArray(x.tri); g.drawArrays(g.TRIANGLES, 0, x.nw + x.nr); }); g.disable(g.POLYGON_OFFSET_FILL); g.enable(g.BLEND); if (t.ea && ZZ > .3) { u = use(PE); g.uniform1f(u.mo, 0); g.uniform4f(u.col, ...hx(t.ec), t.ea); g.depthMask(false); boxes(u, x => { if (!x.ne) return; g.bindVertexArray(x.edg); g.drawArrays(g.LINES, 0, x.ne); }); g.depthMask(true); } }
    g.disable(g.DEPTH_TEST); u = use(PL); if (HA > .01) { set(u, 0, t.ew * 9, 1, 2, t.e, .20 * t.eg, t.e, 0, 0, HA); one(EDG); g.blendFunc(g.ONE, g.ONE); const lt = !t.dk && t.mono; g.blendEquation(lt ? g.MIN : g.MAX); set(u, 0, t.ew * 1.35, 1, lt ? 6 : 5, t.e, 1, t.e, 0, 0, HA); one(EDG); g.blendEquation(g.FUNC_ADD); g.blendFunc(g.SRC_ALPHA, g.ONE_MINUS_SRC_ALPHA); }
    if (TR.n) { set(u, 0, 22, 1, 2, t.tr, .42 * t.eg); one(TR); set(u, 0, t.dk ? 8 : 9.5, 1, 4, t.tk, 1, t.tk); one(TR); set(u, 0, t.dk ? 5 : 5.5, 1, 3, t.tr, 1, t.tr2); one(TR); }
    g.bindVertexArray(null);
  },
};
return me;
};
})();
