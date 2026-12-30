// 宝石：平面で切った立体の中を、光が折れて跳ね返る道すじを画面の点ごとに計算する（WebGL2）
const D = Math.PI / 180;
function cutPlanes(kind) {
  const P = [], pl = (th, ph, r, y) => { const s = Math.sin(th * D), c = Math.cos(th * D); P.push([s * Math.cos(ph * D), c, s * Math.sin(ph * D), s * r + c * y]); };
  if (kind === 'step') {
    const W = .74, L = 1, K = .80 * (W + L) * .7071 * 1.02, bn = [62, 50, 41, 34], by = [-.02, -.2, -.4, -.58], bi = [0, .095, .25, .42], an = [50, 38, 24], yo = [.02, .13, .21], ins = [0, .095, .21];
    pl(0, 0, 0, .27);
    for (let k = 0; k < 8; k++) { const p = k * 45, r = k % 2 ? K : k % 4 ? L : W; pl(90, p, r, 0); for (let j = 0; j < 3; j++) pl(an[j], p, r - ins[j], yo[j]); for (let j = 0; j < 4; j++) pl(180 - bn[j], p, r - bi[j], by[j]); }
    return P;
  }
  if (kind === 'square') { // プリンセス：四角い形に、山形の面を重ねる
    const g = .02; pl(0, 0, 0, .235);
    for (let k = 0; k < 4; k++) { const p = k * 90 + 45; pl(90, p, .80, 0); pl(90, p + 45, 1.10, 0); pl(36, p, .80, g); pl(24, p, .70, .125); pl(30, p + 45, 1.02, g); for (const s of [-1, 1]) { pl(118, p + s * 4, .80, -g); pl(124, p + s * 13, .795, -g); pl(131, p + s * 23, .79, -.03); pl(137, p + s * 34, .80, -.03); } }
    return P;
  }
  const tb = .56, g = .018, hc = (1 - tb) * Math.tan(34.5 * D) + g; pl(0, 0, 0, hc);
  for (let i = 0; i < 8; i++) { const p = i * 45; pl(34.5, p, 1, g); pl(21.5, p + 22.5, tb * Math.cos(22.5 * D), hc); pl(139.25, p, 1, -g); for (const s of [-1, 1]) { const q = p + s * 11.25, k = Math.cos(11.25 * D); pl(40.5, q, k, g); pl(137.8, q, k, -g); for (const e of [-1, 1]) pl(90, q + e * 5.625, .998, 0); } }
  if (kind === 'oval') return P.map(([x, y, z, d]) => { const a = x / .76, l = Math.hypot(a, y, z); return [a / l, y / l, z / l, d / l]; });
  return P;
}
const VS = `#version 300 es
in vec2 p;void main(){gl_Position=vec4(p,0,1);}`;
const FS = `#version 300 es
precision highp float;out vec4 o;uniform vec4 P[92];uniform int N;uniform vec2 res,jit;uniform vec3 X,Y,Z,sig;uniform float ior,dsp,zoom,pearl,mist;
float sb(vec3 d,vec3 n,float w,float h,float s){n=normalize(n);float k=dot(d,n);if(k<=0.)return 0.;vec3 a=abs(n.y)>.95?vec3(0,0,-1):vec3(0,1,0),r=normalize(cross(a,n)),u=cross(n,r);float x=abs(dot(d,r)/k),y=abs(dot(d,u)/k);return(1.-smoothstep(w-s,w+s,x))*(1.-smoothstep(h-s,h+s,y));}
vec3 env(vec3 d){vec3 c=vec3(.012,.013,.016);
c+=5.5*vec3(1,.98,.95)*sb(d,vec3(-.7,1,.55),.34,.5,.04)+4.2*vec3(.93,.97,1)*sb(d,vec3(.9,.75,.2),.18,.6,.03)+3.*sb(d,vec3(.1,1,-.9),.7,.16,.04)+2.2*vec3(.9,.95,1)*sb(d,vec3(-1,.25,-.5),.12,.7,.03)+1.6*vec3(1,.95,.9)*sb(d,vec3(.2,.35,1),.5,.1,.03);
c+=24.*(sb(d,vec3(.35,1,.3),.05,.05,.012)+sb(d,vec3(-.25,1,-.2),.045,.045,.012)+sb(d,vec3(.75,.8,-.6),.045,.045,.012)+sb(d,vec3(-.9,.7,-.1),.045,.045,.012));
return c+vec3(.10,.11,.13)*smoothstep(-.2,1.,d.y);}
vec3 W(vec3 a){return X*a.x+Y*a.y+Z*a.z;}
float fr(float ci,float e,out float ct){float s=e*e*(1.-ci*ci);if(s>=1.){ct=0.;return 1.;}ct=sqrt(1.-s);float a=(e*ci-ct)/(e*ci+ct),b=(e*ct-ci)/(e*ct+ci);return(a*a+b*b)*.5;}
float path(vec3 q,vec3 d,vec3 n,float n1,vec3 ch,float sg){float ct,ci=-dot(d,n),e=1./n1,F=fr(ci,e,ct),T=1.-F,s=0.;d=normalize(d*e+n*(e*ci-ct));
for(int b=0;b<9;b++){float t=1e9;int k=0;for(int i=0;i<N;i++){float dn=dot(P[i].xyz,d);if(dn>1e-6){float u=(P[i].w-dot(P[i].xyz,q))/dn;if(u<t){t=u;k=i;}}}
t=max(t,0.);q+=d*t;T*=exp(-sg*t);n=P[k].xyz;ci=dot(d,n);F=fr(ci,n1,ct);if(F<1.){vec3 r=normalize(d*n1-n*(n1*ci-ct));s+=T*(1.-F)*min(dot(env(W(r)),ch),24.);}T*=F;if(T<.004)break;d=reflect(d,n);}return s;}
void main(){vec2 uv=((gl_FragCoord.xy+jit)*2.-res)/min(res.x,res.y)*zoom;vec3 C=vec3(0,6,2.2),f=normalize(-C),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f),d=normalize(f*6.39+r*uv.x+u*uv.y);vec3 c=vec3(0);float al=0.;
if(pearl>.5){float b=dot(C,d),q=dot(C,C)-.86,D=b*b-q;if(D>0.){al=1.;vec3 n=normalize(C+d*(-b-sqrt(D)));float ci=max(0.,-dot(n,d)),F=.04+.96*pow(1.-ci,5.);vec3 h=reflect(d,n),g=vec3(.10)+vec3(3.2,3.1,3.)*exp(-(1.-dot(h,normalize(vec3(-.5,1,.45))))*16.)+vec3(.9,.95,1.)*exp(-(1.-dot(h,normalize(vec3(.9,.6,.1))))*22.)+vec3(.5)*smoothstep(-.1,.5,h.y)*.5+5.*exp(-(1.-dot(h,normalize(vec3(-.45,1,.6))))*160.);vec3 ov=.5+.5*cos(6.28*(ci*1.3+vec3(0,.33,.62)));float L=.16+.55*max(0.,dot(n,normalize(vec3(-.5,1,.45))))+.12*max(0.,dot(n,normalize(vec3(.9,.5,.1))));
c=sig*L*(1.+.10*(ov-.5))+g*(F+.05)*(.9+.2*ov)+vec3(.02)*pow(1.-ci,2.);}}
else{vec3 O=vec3(dot(C,X),dot(C,Y),dot(C,Z)),E=vec3(dot(d,X),dot(d,Y),dot(d,Z));float a=-1e9,z=1e9;int k=0;for(int i=0;i<N;i++){float dn=dot(P[i].xyz,E),q=P[i].w-dot(P[i].xyz,O);if(abs(dn)<1e-6){if(q<0.)z=-1e9;continue;}float t=q/dn;if(dn<0.){if(t>a){a=t;k=i;}}else z=min(z,t);}
if(a<z&&a>0.){al=1.;vec3 q=O+E*a,n=P[k].xyz;float ct,F=fr(-dot(E,n),1./ior,ct);c=F*min(env(W(reflect(E,n))),vec3(12.));
c+=vec3(path(q,E,n,ior-dsp,vec3(1,0,0),sig.x),path(q,E,n,ior,vec3(0,1,0),sig.y),path(q,E,n,ior+dsp,vec3(0,0,1),sig.z));
if(mist>0.){float g=.5+.5*dot(W(n),normalize(vec3(-.4,1,.5)));c=mix(c,exp(-sig*.9)*(.25+.75*g),mist);}}}
o=vec4(c*al,al);}`;
const FS2 = `#version 300 es
precision highp float;out vec4 o;uniform sampler2D A;uniform vec2 res;vec3 t(vec2 u){return texture(A,u).rgb;}
void main(){vec2 u=gl_FragCoord.xy/res;vec4 q=texture(A,u);vec3 c=q.rgb,g=vec3(0);float L=log2(min(res.x,res.y)*.016);for(int i=0;i<24;i++){float a=float(i)*2.4,r=.062*sqrt((float(i)+.5)/24.);g+=max(textureLod(A,u+vec2(cos(a),sin(a))*r,L).rgb-.9,0.)*exp(-r*r*700.);}c+=min(g/9.,vec3(2.))*.12;
c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);c=pow(clamp(c,0.,1.),vec3(1./2.2));float a=max(q.a,max(c.r,max(c.g,c.b)));o=vec4(c,a);}`;
export class Gem {
  constructor(cv) {
    this.cv = cv; this.rot = [1, 0, 0, 0, 1, 0, 0, 0, 1]; this.zoom = 1.18; this.start();
    // iPhone がメモリのために絵の道具を片づけたら、戻ったときに作り直す
    cv.addEventListener('webglcontextlost', e => { e.preventDefault(); this.lost = true; }); cv.addEventListener('webglcontextrestored', () => { const { w, h } = this; this.start(); this.lost = false; this.size(w, h); if (this.onback) this.onback(); });
  }
  start() {
    const cv = this.cv, g = this.g = cv.getContext('webgl2', { premultipliedAlpha: true, antialias: false, powerPreference: 'high-performance' }); if (!g) return;
    this.hdr = g.getExtension('EXT_color_buffer_half_float') || g.getExtension('EXT_color_buffer_float'); g.getExtension('OES_texture_float_linear'); g.getExtension('EXT_float_blend');
    const mk = fs => { const p = g.createProgram(); for (const [t, s] of [[g.VERTEX_SHADER, VS], [g.FRAGMENT_SHADER, fs]]) { const h = g.createShader(t); g.shaderSource(h, s); g.compileShader(h); g.attachShader(p, h); this.err = g.getShaderInfoLog(h) || this.err; } g.bindAttribLocation(p, 0, 'p'); g.linkProgram(p); const u = {}; for (let i = 0; i < g.getProgramParameter(p, g.ACTIVE_UNIFORMS); i++) { const a = g.getActiveUniform(p, i).name.replace('[0]', ''); u[a] = g.getUniformLocation(p, a); } return { p, u }; };
    this.a = mk(FS); this.b = mk(FS2); g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer()); g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), g.STATIC_DRAW); g.enableVertexAttribArray(0); g.vertexAttribPointer(0, 2, g.FLOAT, false, 0, 0);
    this.tex = g.createTexture(); this.fb = g.createFramebuffer(); this.w = this.h = this.n = 0;
  }
  size(w, h) { if (!this.g || w === this.w && h === this.h) return; const g = this.g; this.w = this.cv.width = w; this.h = this.cv.height = h; this.n = 0; g.bindTexture(g.TEXTURE_2D, this.tex); g.texImage2D(g.TEXTURE_2D, 0, g.RGBA16F, w, h, 0, g.RGBA, g.HALF_FLOAT, null); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE); g.bindFramebuffer(g.FRAMEBUFFER, this.fb); g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, this.tex, 0); }
  set(stone, cut) { this.s = stone; this.pl = new Float32Array(cutPlanes(cut).flat()); this.n = 0; }
  // 止まっているあいだは、少しずつずらした絵を重ねて、ふちとつぶつぶをなめらかにする
  draw(still) {
    if (!this.g || this.lost || !this.s || !this.w) return;
    const { g, a, b, s } = this; if (!still) this.n = 0; const n = this.n++;
    g.bindFramebuffer(g.FRAMEBUFFER, this.fb); g.viewport(0, 0, this.w, this.h); g.useProgram(a.p); const u = a.u, R = this.rot;
    g.uniform4fv(u.P, this.pl); g.uniform1i(u.N, this.pl.length / 4); g.uniform2f(u.res, this.w, this.h); const h = (i, q) => { let f = 1, r = 0; for (i++; i; i = i / q | 0) { f /= q; r += f * (i % q); } return r - .5; }; g.uniform2f(u.jit, n ? h(n, 2) : 0, n ? h(n, 3) : 0);
    g.uniform3f(u.X, R[0], R[3], R[6]); g.uniform3f(u.Y, R[1], R[4], R[7]); g.uniform3f(u.Z, R[2], R[5], R[8]); g.uniform3fv(u.sig, s.sig); g.uniform1f(u.ior, s.n || 1.7); g.uniform1f(u.dsp, s.d || .011); g.uniform1f(u.zoom, this.zoom); g.uniform1f(u.pearl, s.pearl ? 1 : 0); g.uniform1f(u.mist, s.mist || 0);
    if (n) { g.enable(g.BLEND); g.blendColor(0, 0, 0, 1 / (n + 1)); g.blendFunc(g.CONSTANT_ALPHA, g.ONE_MINUS_CONSTANT_ALPHA); } g.drawArrays(g.TRIANGLES, 0, 3); g.disable(g.BLEND);
    g.bindFramebuffer(g.FRAMEBUFFER, null); g.useProgram(b.p); g.bindTexture(g.TEXTURE_2D, this.tex); g.generateMipmap(g.TEXTURE_2D); g.uniform2f(b.u.res, this.w, this.h); g.drawArrays(g.TRIANGLES, 0, 3);
  }
}
export const mul = (a, b) => { const o = []; for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) o.push(a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j]); return o; };
export const turn = (x, y, z, a) => { const l = Math.hypot(x, y, z) || 1, c = Math.cos(a), s = Math.sin(a), t = 1 - c; x /= l; y /= l; z /= l; return [t * x * x + c, t * x * y - s * z, t * x * z + s * y, t * x * y + s * z, t * y * y + c, t * y * z - s * x, t * x * z - s * y, t * y * z + s * x, t * z * z + c]; };
export const unit = m => { const n = (a, i) => { const l = Math.hypot(a[i], a[i + 1], a[i + 2]); return [a[i] / l, a[i + 1] / l, a[i + 2] / l]; }, x = n(m, 0); let y = n(m, 3); const k = x[0] * y[0] + x[1] * y[1] + x[2] * y[2]; y = n(y.map((v, i) => v - k * x[i]), 0); return [...x, ...y, x[1] * y[2] - x[2] * y[1], x[2] * y[0] - x[0] * y[2], x[0] * y[1] - x[1] * y[0]]; };
// 石：月は誕生石の月。sig は1単位の厚みで減る光（赤・緑・青）
export const STONES = [
  ['garnet', 'ガーネット', [1], [.16, 2.3, 1.7], 1.76], ['amethyst', 'アメシスト', [2], [.42, .95, .14], 1.6], ['aqua', 'アクアマリン', [3], [.46, .09, .045], 1.62], ['coral', 'サンゴ', [3], [.86, .23, .17], 0, 'p'],
  ['diamond', 'ダイヤモンド', [4], [.004, .003, .002], 2.417, .024], ['morganite', 'モルガナイト', [4], [.04, .30, .20], 1.65], ['emerald', 'エメラルド', [5], [.96, .06, .45], 1.6, .008], ['jade', 'ひすい', [5], [.10, .52, .24], 0, 'p'],
  ['pearl', '真珠', [6], [.95, .90, .84], 0, 'p'], ['blackpearl', '黒真珠', [], [.085, .10, .105], 0, 'p'], ['alex', 'アレキサンドライト', [6], [.52, .30, .34], 1.75], ['ruby', 'ルビー', [7], [.05, 1.5, .95], 1.77], ['spinel', 'スピネル', [8], [.05, .72, .42], 1.72],
  ['peridot', 'ペリドット', [8], [.34, .07, 1.05], 1.67], ['sapphire', 'サファイア', [9], [1.05, .52, .05], 1.77], ['tourmaline', 'ピンクトルマリン', [10], [.05, .58, .28], 1.64], ['paraiba', 'パライバトルマリン', [], [.85, .06, .10], 1.64], ['topaz', 'トパーズ', [11], [.03, .24, .72], 1.63, .010], ['citrine', 'シトリン', [11], [.02, .22, 1.5], 1.58],
  ['tanzanite', 'タンザナイト', [12], [.62, .60, .06], 1.7], ['zircon', 'ジルコン', [12], [.42, .13, .05], 1.95, .022], ['pinkdia', 'ピンクダイヤ', [], [.02, .30, .15], 2.417, .024], ['yellowdia', 'イエローダイヤ', [], [.01, .035, .42], 2.417, .024], ['bluedia', 'ブルーダイヤ', [], [.30, .13, .02], 2.417, .024], ['blackdia', 'ブラックダイヤ', [], [2.2, 2.2, 2.1], 2.417, .02], ['smoky', 'スモーキークォーツ', [], [.42, .62, .9], 1.58], ['rose', 'ローズクォーツ', [], [.03, .24, .15], 1.58, .008, .10]
].map(([id, name, m, sig, n, d, mist]) => ({ id, name, m, sig, n: n || 1, d: d === 'p' ? 0 : d || .011, pearl: d === 'p', mist: mist || 0 }));
export const CUTS = [['round', 'ラウンド'], ['oval', 'オーバル'], ['step', 'エメラルド'], ['square', 'プリンセス']];
