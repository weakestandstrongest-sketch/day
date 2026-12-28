/* レコード：棚に並んだアルバムと、水に浮かぶターンテーブル（ミュージックの再生画面のひとつ。MuRecord.swift が開く）。
   上は棚（背表紙。えらんだものは表紙を向く）、下は水面（棚が映り、曲に合わせて波紋が広がる）。big のときは水面だけになって、盤が大きくなる。wide も付くと、さらに大きくなって左にはみ出す。
   アプリから：rec.set({ albums:[{id,title,by}], shown, spin, t, dur, marks, big, run, still, foot }) ・ rec.art(id, dataURL)
   アプリへ：open（背表紙を押した）・cover（表紙を押した）・disc（盤を押した）・seek（針を動かした）・need（この絵がほしい）・ready */
(() => {
const cv = document.getElementById('c'), gl = cv.getContext('webgl2', { antialias: false, alpha: false, powerPreference: 'low-power' });
const tell = (k, o) => { try { webkit.messageHandlers.record.postMessage(Object.assign({ k }, o)); } catch (e) { (window.__sent ||= []).push(Object.assign({ k }, o)); } };
if (!gl) { tell('fail'); return; }
const half = gl.getExtension('EXT_color_buffer_half_float') || gl.getExtension('EXT_color_buffer_float'); gl.getExtension('OES_texture_half_float_linear');
gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);

// ---- 道具
const VS = `#version 300 es
in vec2 p; uniform vec4 box; out vec2 uv; void main(){ uv=p; vec2 q=box.xy+p*box.zw; gl_Position=vec4(q*2.-1.,0.,1.); }`;
function prog(fs) {
  const g = gl.createProgram(); for (const [t, s] of [[gl.VERTEX_SHADER, VS], [gl.FRAGMENT_SHADER, '#version 300 es\nprecision highp float;in vec2 uv;out vec4 o;\n' + fs]]) { const h = gl.createShader(t); gl.shaderSource(h, s); gl.compileShader(h); if (!gl.getShaderParameter(h, gl.COMPILE_STATUS)) console.error(gl.getShaderInfoLog(h)); gl.attachShader(g, h); }
  gl.bindAttribLocation(g, 0, 'p'); gl.linkProgram(g); const u = {}, n = gl.getProgramParameter(g, gl.ACTIVE_UNIFORMS) || 0;
  for (let i = 0; i < n; i++) { const a = gl.getActiveUniform(g, i).name.replace('[0]', ''); u[a] = gl.getUniformLocation(g, a); } return { g, u };
}
const buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
function tex(src, mip) { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src); return wrap(t, mip); }
function wrap(t, mip) { gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, mip ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR); if (mip) gl.generateMipmap(gl.TEXTURE_2D); return t; }
function target(w, h, wave) {
  const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
  if (wave) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, null); else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  wrap(t); const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT); return { t, f, w, h };
}
const drop = x => { if (x) { gl.deleteTexture(x.t); gl.deleteFramebuffer(x.f); } };
const bind = (n, t, l) => { gl.activeTexture(gl.TEXTURE0 + n); gl.bindTexture(gl.TEXTURE_2D, t); gl.uniform1i(l, n); };

// ---- 絵を描くプログラム
const pQuad = prog(`uniform sampler2D a; uniform float lit, edge; void main(){ vec3 c=texture(a,uv).rgb; float e=smoothstep(0.,edge,uv.x)*smoothstep(0.,edge,1.-uv.x); c*=lit*mix(.35,1.,e); c+=.05*smoothstep(.0,.2,uv.x)*smoothstep(.45,.2,uv.x)*step(.09,edge); o=vec4(c*(.86+.14*uv.y),1.); }`);
// 波：r＝高さ、g＝ひとつ前の高さ
const pWave = prog(`uniform sampler2D a; uniform vec2 px, size, c, touch, was; uniform float R, amp, press, damp;
float seg(vec2 p,vec2 a,vec2 b){ vec2 d=b-a; float l=dot(d,d); return length(p-a-d*(l>0.?clamp(dot(p-a,d)/l,0.,1.):0.)); }
void main(){ vec4 s=texture(a,uv); float n=texture(a,uv+vec2(px.x,0.)).r+texture(a,uv-vec2(px.x,0.)).r+texture(a,uv+vec2(0.,px.y)).r+texture(a,uv-vec2(0.,px.y)).r;
float h=s.r*2.-s.g+(n-4.*s.r)*.4; h*=damp; vec2 p=vec2(uv.x,1.-uv.y)*size; float d=length(p-c);
h+=amp*exp(-pow((d-R*1.03)/3.2,2.)); h*=mix(.972,1.,smoothstep(R*.8,R*1.02,d)); h-=press*exp(-pow(seg(p,was,touch)/11.,2.));
vec2 e=min(uv,1.-uv); h*=mix(.9,1.,smoothstep(0.,.05,min(e.x,e.y))); o=vec4(clamp(h,-3.,3.),s.r,0.,1.); }`);
const pView = prog(`uniform sampler2D wall, wave, label; uniform vec2 size, wpx, c, pv, tip; uniform vec2 wall0; uniform float tm, stir, turn, L, Hw, fold, R, ang, up, still, big; uniform vec3 tint;
const float PI=3.14159265;
float hash(float n){ return fract(sin(n*91.7)*43758.5); }
float noise(float x){ float i=floor(x),f=fract(x); return mix(hash(i),hash(i+1.),f*f*(3.-2.*f)); }
float grain(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f); float a=hash(i.x+i.y*57.),b=hash(i.x+1.+i.y*57.),c1=hash(i.x+i.y*57.+57.),d1=hash(i.x+i.y*57.+58.); return mix(mix(a,b,f.x),mix(c1,d1,f.x),f.y); }
vec3 back(vec2 w){ // 棚（w：横は画面の点、縦は床からの高さ 0〜1）
  w.y=abs(w.y);  float in_=smoothstep(1.02,.995,w.y); return texture(wall,vec2((w.x-wall0.x)/wall0.y,clamp(w.y,.002,.998))).rgb*in_; }
vec3 soft(vec2 w){ float b=.001+.008*clamp(w.y,0.,1.); return back(w)*.4+(back(w+vec2(b*60.,b))+back(w-vec2(b*60.,b))+back(w+vec2(0.,b*2.))+back(w-vec2(0.,b*2.)))*.15; }
vec2 tear(vec2 p, vec2 n, float far){ // 波がアルバムの絵にぶつかって、輪にそってちぎれて流れる。棚から遠いほど大きく乱れる
  vec2 q=p-c; float dd=length(q); vec2 di=q/max(dd,1.); float near=smoothstep(3.1,1.05,dd/R);
  float g1=grain(vec2(dd/9.-tm*2.6+di.x*2.,di.y*3.4+40.))-.5, g2=grain(vec2(dd/3.6-tm*4.2+di.x*4.,di.y*7.+90.))-.5;
  return n*(.7+1.1*far)+di*(g1*1.1+g2*.75)*stir*(.12+1.05*far*far+.35*near*far); }
vec3 mirror(vec2 p, vec2 n){ // 水に映った棚。大きくしたとき（縦画面）は、棚が右どなりに立っているように映る
  vec3 a=vec3(0.),t=vec3(0.);
  if(turn<1.){ float y=max(0.,p.y-L); vec2 w=vec2(size.x*.5+(p.x-size.x*.5)*(1.+y/size.y*mix(.55,.2,big)), y/(Hw*fold)); vec2 k=n; if(big>0.) k=mix(n,tear(p,n,y/size.y),big); w+=vec2(k.x*60.,k.y*mix(.24,.34,big)); w.y=abs(w.y); a=soft(w)*mix(.92,.5,smoothstep(0.,1.,w.y))*smoothstep(1.03,.86,w.y); }
  if(turn>0.){ // 大きくしたとき：波がアルバムの絵にぶつかって、輪にそってちぎれて流れる。棚から遠いほど大きく乱れる
    float x=size.x-p.x, far=x/size.x; vec2 k=tear(p,n,far);
    vec2 w=vec2(size.x*.5+(p.y-size.y*.25)*(.8+far*.36), (x+3.)/(size.x*.8)); w+=vec2(k.y*62.,-k.x*.34); w.y=abs(w.y);
    t=back(w)*.7+(back(w+vec2(0.,.004))+back(w-vec2(0.,.004)))*.15; t*=mix(1.05,.7,smoothstep(0.,1.,w.y)); }
  return mix(a,t,turn); }
void main(){ vec2 p=vec2(uv.x,1.-uv.y)*size; vec3 col;
  float hC=texture(wave,uv).r, hX=texture(wave,uv+vec2(wpx.x,0.)).r-texture(wave,uv-vec2(wpx.x,0.)).r, hY=texture(wave,uv-vec2(0.,wpx.y)).r-texture(wave,uv+vec2(0.,wpx.y)).r;
  vec2 n=vec2(hX,hY); float shore=smoothstep(L,L+14.,p.y); n*=mix(.25,1.,shore);
  if(p.y<L){ col=back(vec2(p.x,(L-p.y)/Hw)); }
  else { vec2 q=p-c+n*R*.07; float d=length(q)/R; vec2 dir=q/max(length(q),.001);
    float men=smoothstep(1.09,1.0,d)*smoothstep(.95,1.0,d); vec2 m=n-dir*men*.3*up;            // 盤のふちで、水が少し持ち上がる
    col=mirror(p,m); col+=tint*.012;
    vec3 N=normalize(vec3(-m*2.6,1.)); vec3 H=normalize(vec3(-.35,-.62,.72)); float sp=pow(max(dot(N,H),0.),46.); float sp2=pow(max(dot(N,normalize(vec3(.6,.3,.75))),0.),70.);
    float face=clamp(length(m)*3.,0.,1.); float slope=dot(m,vec2(-.5,-.85)); col*=1.+clamp(slope*3.2,-.55,1.1); col+=(tint*.10+.035)*max(0.,slope)*2.2*smoothstep(.02,.25,face); col+=(vec3(.92,.96,1.)*sp*.42+mix(vec3(1.),tint*1.6,.6)*sp2*.25)*face; col*=1.-.4*face*(1.-sp);
    col+=(vec3(.4)+tint*.4)*men*smoothstep(.1,1.,dot(dir,normalize(vec2(-.5,-.85))))*up*.3;
    // 盤
    float aa=1.3/R, on=up*smoothstep(1.+aa,.985-aa,d);
    if(on>0.){ float a=atan(q.y,q.x), r=d; float air=.5+.5*sin(a*2.+ang*.31+r*3.)*sin(a-ang*.17); vec3 v=col*mix(.34,.2,smoothstep(.98,.5,r))*mix(1.,1.5,turn)*(1.-.2*air)+tint*.012;  // 水が透けて見える、うすい膜
      float g=.72+.28*noise(r*330.), fine=.86+.14*sin(r*R*3.1);                       // 溝
      float wob=.035*sin(a+ang)+.02*noise(r*14.)*sin(a*2.-ang);
      float h1=pow(abs(cos(a-2.18+wob)),26.), h2=pow(abs(cos(a-.72+wob)),70.), h3=pow(abs(cos(a-2.18+wob)),5.);
      float gap=1.; for(int i=0;i<5;i++){ float gr=.47+.105*float(i)+.018*hash(float(i)+3.); gap*=1.-.6*smoothstep(.0055,.002,abs(r-gr)); }
      float play=smoothstep(.37,.4,r)*smoothstep(.985,.965,r);
      v+=mix(vec3(.92,.95,1.),tint+.35,.35)*(h1*.2+h2*.13+h3*.06+.012)*g*fine*gap*mix(.35,1.,play)*(.75+.5*air); v+=vec3(.8,.9,1.)*(sp*.12+max(0.,slope)*.08);
      v+=vec3(.7)*smoothstep(2.2/R,.4/R,abs(r-.99))*(.42+.75*pow(max(0.,cos(a+2.05)),6.)+.25*pow(max(0.,cos(a-.95)),8.));
      if(r<.345){ float s=sin(-ang),k=cos(-ang); vec2 lq=mat2(k,s,-s,k)*q/(R*.335); vec3 lb=texture(label,vec2(lq.x*.5+.5,.5-lq.y*.5)).rgb; float le=smoothstep(.335+aa,.335-aa,r);
        lb*=.86+.16*h3; lb=mix(lb,lb*.72,smoothstep(.012,.0,abs(r-.315))*.5); v=mix(v,lb*(.9+.1*h3)+col*.08,le*(.9-.08*air));
        v=mix(v,vec3(.02),smoothstep(.022+aa,.022-aa,r)*.8); }
      col=mix(col,v,on); }
    col+=vec3(.62,.66,.7)*smoothstep(1.4/R,.2/R,abs(d-1.))*(.16+.3*(1.-up)); // 盤がないあいだも、うすい輪だけ残る
    // 針の腕：軸・まっすぐな管・先の箱・うしろのおもり
    vec3 under=col; vec2 A=tip-pv; float len=length(A); vec2 t=A/len, s=vec2(-t.y,t.x), w=p-pv; float x=dot(w,t), y=dot(w,s), S=R/122.;
    vec2 sh=w-vec2(7.,11.)*S; float sx=dot(sh,t), sy=dot(sh,s); col*=1.-.5*smoothstep(6.*S,0.,abs(sy)-1.5*S)*step(-22.*S,sx)*step(sx,len)*.4;
    float pw=1.35*S, tube=smoothstep(pw+.7,pw-.7,abs(y))*smoothstep(-26.*S,-25.*S,x)*smoothstep(len-14.*S,len-15.*S,x); float cy=y/pw; col=mix(col,vec3(.12)+vec3(.95)*pow(max(0.,1.-abs(cy+.3)),1.4)+.25*max(0.,cy-.5),tube);
    vec2 hb=abs(vec2(x-(len-7.*S),y))-vec2(10.,4.6)*S; float hd=length(max(hb,0.))+min(max(hb.x,hb.y),0.)-1.4*S; col=mix(col,mix(vec3(.09),vec3(.5),smoothstep(.4,-1.,y/(4.6*S)))+.35*smoothstep(1.2,0.,abs(hd+1.2)),smoothstep(.8,-.8,hd));
    vec2 wb=abs(vec2(x+25.*S,y))-vec2(8.,6.4)*S; float wd=length(max(wb,0.))+min(max(wb.x,wb.y),0.)-1.6*S; float wy=y/(7.6*S); col=mix(col,vec3(.05)+vec3(.8)*pow(max(0.,1.-abs(wy+.35)*1.3),2.)+.14*max(0.,wy),smoothstep(.8,-.8,wd));
    float pd=length(w)/(14.*S); if(pd<1.1){ float rim=smoothstep(.62,.97,pd); vec3 bn=vec3(w/(14.*S),sqrt(max(0.,1.-pd*pd)));
    vec3 ball=mirror(p-w*1.5,vec2(0.))*.7+vec3(.1)+vec3(.95)*pow(max(0.,dot(bn,normalize(vec3(-.45,-.6,.65)))),22.)+vec3(.75)*rim*pow(max(0.,dot(normalize(w+.001),vec2(.5,.8))),2.)+vec3(.35)*rim; ball=mix(ball,col,.25*(1.-rim)); col=mix(col,ball,smoothstep(1.+.07/S,1.-.07/S,pd)); } col=mix(under,col,.9);
  }
  float top=smoothstep(0.,size.y*.12,p.y); col*=mix(.55,1.,mix(1.,top,step(L,30.))); col*=1.-.35*smoothstep(.8,1.,uv.y<.2?1.-uv.y:0.);
  col=pow(max(col,0.),vec3(.96)); col+=(fract(sin(dot(gl_FragCoord.xy,vec2(12.98,78.2)))*43758.5)-.5)/255.; o=vec4(col,1.); }`);

// ---- アルバム
const S = { albums: [], shown: '', spin: false, t: 0, dur: 0, marks: [], big: false, wide: false, run: true, still: false, foot: 90, head: 60, side: 70 };
const box = new Map(); // id → { o:開きぐあい, art, spine, cover, col }
const hashOf = s => { let h = 2166136261; for (const c of s) h = Math.imul(h ^ c.codePointAt(0), 16777619); return h >>> 0; };
const mk = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return [c, c.getContext('2d')]; };
const lum = c => (c[0] * .3 + c[1] * .59 + c[2] * .11) / 255;
const caps = s => s.toUpperCase(), FONTS = ['600 25px -apple-system,sans-serif', '500 25px "Hiragino Mincho ProN",Georgia,serif', '700 23px "Avenir Next Condensed","Arial Narrow",sans-serif', '500 23px Futura,"Avenir Next",sans-serif', '500 20px Menlo,monospace'];
function cut(g, s, w) { if (g.measureText(s).width <= w) return s; let a = [...s]; while (a.length && g.measureText(a.join('') + '…').width > w) a.pop(); return a.join('') + '…'; }
function spine(a, b) { // 背表紙。色はジャケットから
  const [c, g] = mk(46, 800), h = hashOf(a.id), k = b.col, f = `rgb(${k})`; g.fillStyle = f; g.fillRect(0, 0, 46, 800);
  if (b.img) { g.globalAlpha = .5; g.filter = 'none'; g.drawImage(b.img, b.img.width * .02, 0, b.img.width * .06, b.img.height, 0, 0, 46, 800); g.globalAlpha = .45; g.fillStyle = f; g.fillRect(0, 0, 46, 800); g.globalAlpha = 1; }
  for (let i = 0; i < 90; i++) { const q = hashOf(a.id + i); g.fillStyle = q & 1 ? 'rgba(255,255,255,.035)' : 'rgba(0,0,0,.05)'; g.fillRect(q % 46, (q >>> 8) % 800, 1 + (q >>> 5) % 3, 20 + (q >>> 12) % 130); }
  const ink = lum(k) > .52 ? '20,20,24' : '255,255,255'; g.translate(23, 0); g.rotate(Math.PI / 2); g.textBaseline = 'middle'; g.font = FONTS[h % FONTS.length];
  if (h % FONTS.length > 1) a = { by: caps(a.by || ''), title: caps(a.title || '') }; g.letterSpacing = h % FONTS.length > 1 ? '1.5px' : '0px'; const by = cut(g, a.by || '', 270); g.fillStyle = `rgba(${ink},.72)`; const bw = g.measureText(by).width; g.fillText(by, 776 - bw, 1); g.fillStyle = `rgba(${ink},.95)`; g.fillText(cut(g, a.title || '', 730 - bw), 24, 1); return c;
}
function pickColor(img) { // ジャケットの色：いちばん広い色（あざやかな色を少しひいきする）
  const [c, g] = mk(24, 24); g.drawImage(img, 0, 0, 24, 24); const d = g.getImageData(0, 0, 24, 24).data, m = new Map(); let best = null;
  for (let i = 0; i < d.length; i += 4) { const k = (d[i] >> 5) << 6 | (d[i + 1] >> 5) << 3 | d[i + 2] >> 5, w = .4 + (Math.max(d[i], d[i + 1], d[i + 2]) - Math.min(d[i], d[i + 1], d[i + 2])) / 255; let e = m.get(k); if (!e) m.set(k, e = [0, 0, 0, 0]); e[0] += d[i] * w; e[1] += d[i + 1] * w; e[2] += d[i + 2] * w; e[3] += w; if (!best || e[3] > best[3]) best = e; }
  return best.slice(0, 3).map(x => x / best[3] | 0);
}
const blank = (k, note) => { const [c, g] = mk(256, 256); g.fillStyle = `rgb(${k})`; g.fillRect(0, 0, 256, 256); if (note) { g.fillStyle = 'rgba(255,255,255,.25)'; g.font = '90px sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText('♪', 128, 132); } return c; };
function make(a) {
  let b = box.get(a.id); if (b && b.name === a.title + '|' + a.by) return b;
  if (!b) { const h = hashOf(a.id), hue = h % 360, f = n => { const q = (n + hue / 30) % 12; return Math.round(255 * (.24 - .1 * Math.max(-1, Math.min(q - 3, 9 - q, 1)))); }; b = { o: 0, col: [f(0), f(8), f(4)] }; b.cover = tex(blank(b.col, true)); box.set(a.id, b); }
  b.name = a.title + '|' + a.by; if (b.spine) gl.deleteTexture(b.spine); b.spine = tex(spine(a, b), true); return b;
}
let label = tex(blank([30, 30, 34])), labelOf = '', tint = [.3, .3, .34], tintTo = tint;
function setLabel(id) { const b = box.get(id); if (!b) return; labelOf = id; const k = b.col; tintTo = k.map(x => x / 255); gl.deleteTexture(label);
  const [c, g] = mk(320, 320); g.fillStyle = `rgb(${k})`; g.fillRect(0, 0, 320, 320); const a = S.albums.find(x => x.id === id), ink = lum(k) > .5 ? '24,24,28' : '255,255,255';
  if (a) { g.textAlign = 'center'; g.letterSpacing = '2px'; g.font = '600 21px Futura,"Avenir Next",-apple-system,sans-serif'; g.fillStyle = `rgba(${ink},.88)`; const t = [...caps(a.title || '')], l = ['']; const words = /\s/.test(t.join('')) ? t.join('').split(/\s+/).map(w => w + ' ') : t; for (const w of words) { if (g.measureText(l[l.length - 1] + w).width > 210 && l.length < 2) l.push(''); l[l.length - 1] += w; }
    l.forEach((x, i) => g.fillText(cut(g, x.trim(), 214), 160, 92 + (i - (l.length - 1) / 2) * 27)); g.font = '500 16px Futura,"Avenir Next",-apple-system,sans-serif'; g.fillStyle = `rgba(${ink},.7)`; g.fillText(cut(g, caps(a.by || ''), 200), 160, 242); } label = tex(c, true); }

// ---- 並べる
var W = 1, H = 1, D = 1, wallT, wave = [], big = 0, scroll = 0, vel = 0, follow = true, disc = 0, discTo = 1, ang = 0, speed = 0, armR = 1.16, dead = true, fine = 2, side = 0;
const G = {}; // いまの配置
function resize() {
  W = innerWidth; H = innerHeight; if (!W || !H) return; D = Math.min(devicePixelRatio || 1, fine); cv.width = W * D | 0; cv.height = H * D | 0; layout();
  drop(wallT); wallT = target(Math.min(2048, G.ww * D | 0), Math.min(1024, G.Hw * D | 0)); wave.forEach(drop); const q = Math.max(W, H) / 440; wave = [0, 1].map(() => target(W / q | 0, H / q | 0, true));
}
const mix = (a, b, k) => a + (b - a) * k;
function layout() {
  const wide = W > H, foot = S.foot, b = big * big * (3 - 2 * big), sd = b * side * side * (3 - 2 * side);
  if (!wide) { const hw = Math.min(W * .88, H * .42), l = S.head + hw; G.Hw = hw; G.L = mix(l, 0, b); const room = H - foot - l;
    const r = Math.min((W - S.side) * .42, room * .4); G.R = mix(mix(r, W * .42, b), W * .62, sd); G.cx = mix(mix((W - S.side) * .5 + 4, W * .5, b), W * .235, sd); G.cy = mix(mix(l + room * .5, H * .57, b), H * .5, sd); G.fold = mix(.8, H / hw, b); }
  else { const hw = Math.min(H * .5, W * .4), l = hw + 6; G.Hw = hw; G.L = mix(l, 0, b); G.R = mix(mix((H - l) * .6, H * .4, b), H * .58, sd); G.cx = mix(mix((W - S.side) * .5, W * .47, b), W * .32, sd); G.cy = mix(l + (H - l) * .56, H * .5, b); G.fold = mix(1, H * .9 / hw, b); }
  G.sw = Math.max(19, Math.min(24, W / 21));
G.turn = wide ? 0 : b; G.low = G.turn * (1 - sd); const e = mix(-.68, 1.117, G.low), f = G.R * mix(1.31, 1.458, G.low); G.px = G.cx + f * Math.cos(e); G.py = G.cy + f * Math.sin(e); G.x0 = -W * .25; G.ww = wide ? W * 1.5 : W * 2.3;
}
const widthOf = b => { const t = b.o * Math.PI / 2; return [G.sw * Math.cos(t), G.Hw * Math.sin(t)]; };
function centre(id) { let x = 0; for (const a of S.albums) { const [s, c] = widthOf(make(a)); if (a.id === id) return x + (s + c) / 2; x += s + c; } return x / 2; }
const total = () => S.albums.reduce((x, a) => { const [s, c] = widthOf(make(a)); return x + s + c; }, 0);
const each = f => { let x = W / 2 - scroll; for (const a of S.albums) { const b = make(a), [s, c] = widthOf(b); if (f(a, b, x, s, c)) return; x += s + c; } };

// 針の先：盤のふち（はじめ）から中へ。軸から同じ長さで動く
function arm(rad) { const dx = G.px - G.cx, dy = G.py - G.cy, d = Math.hypot(dx, dy), l = G.R * mix(1.36, 1.54, G.low), r = rad * G.R, a = Math.atan2(dy, dx), k = Math.max(-1, Math.min(1, (d * d + r * r - l * l) / (2 * d * r))), q = a + Math.acos(k); return [G.cx + r * Math.cos(q), G.cy + r * Math.sin(q)]; }
const played = () => S.dur > 0 ? Math.max(0, Math.min(1, now() / S.dur)) : 0;
let tAt = 0; const now = () => S.t + (S.spin ? (performance.now() - tAt) / 1000 : 0);

// ---- 1コマ
let last = 0, acc = 0, beat = 0, mark = 0, press = null, seekAt = null, asked = 0, raf = 0;
function step(dt) {
  const k = r => 1 - Math.exp(-dt * r); big += Math.sign((S.big ? 1 : 0) - big) * Math.min(Math.abs((S.big ? 1 : 0) - big), dt * 1.7); side += Math.sign((S.wide ? 1 : 0) - side) * Math.min(Math.abs((S.wide ? 1 : 0) - side), dt * 1.7); layout();
  for (const a of S.albums) { const b = make(a), to = a.id === S.shown && !browse ? 1 : 0; b.o += (to - b.o) * k(7); if (Math.abs(to - b.o) < .002) b.o = to; }
  if (browse && !drag && performance.now() - browsed > 9000 && Math.abs(vel) < 5) { browse = false; follow = true; }
  if (follow) scroll += (centre(S.shown) - scroll) * k(9); else if (!drag || drag.kind !== 'shelf') { scroll += vel * dt; vel *= Math.exp(-dt * 2.6); const m = total(), lo = Math.min(W * .3, m / 2), hi = Math.max(m - W * .3, m / 2); if (scroll < lo) { scroll += (lo - scroll) * k(12); vel = 0; } if (scroll > hi) { scroll += (hi - scroll) * k(12); vel = 0; } }
  if (labelOf !== S.shown && box.has(S.shown)) { if (disc < .03 && !browse) { setLabel(S.shown); discTo = 1; dead = true; } else discTo = 0; } else discTo = browse && !S.spin ? 0 : 1; // 盤が替わるときは、沈んで、新しいのが浮かぶ
  disc += (discTo - disc) * k(discTo ? 5 : 9); if (dead && disc > .5) { dead = false; kick(.9); }
  tint = tint.map((x, i) => x + (tintTo[i] - x) * k(3));
  stir += ((S.spin ? (S.still ? .3 : .7 + env * .55) : .1) - stir) * k(S.spin ? 5 : 1.2); flow = (flow + dt * (.15 + stir * .85)) % 900;
  speed += ((S.spin ? 1 : 0) - speed) * k(S.spin ? 2 : 1.4); ang = (ang + dt * speed * 33.33 / 60 * Math.PI * 2 * (S.still ? .3 : 1)) % (Math.PI * 200);
  const to = seekAt !== null ? mix(.94, .42, seekAt) : disc > .5 && discTo && (S.spin || speed > .3 || now() > 1) ? mix(.94, .42, played()) : 1.16; armR += (to - armR) * k(seekAt !== null ? 24 : 4);
}
let env = 0, pulse = 0, stir = .1, flow = 0; const kick = a => { pulse = Math.max(pulse, a); };
function ripple() { // 曲が鳴っているあいだ、ふちから波を出す。歌詞の行が変わるところでは大きめに
  let amp = 0; const t = now();
  if (S.spin && speed > .5 && !S.still) { const heard = Sound.song && Sound.song === S.song ? Sound.step(t) : null, m = S.marks; while (mark < m.length && m[mark] <= t) { if (!heard && t - m[mark] < .4) { env = 1.3; kick(.6); } mark++; } while (mark > 0 && m[mark - 1] > t) mark--;
    if (heard) { beat += 1 / 60; if (heard.hit) kick(.12 + .75 * heard.hit); env = Math.max(env * .9, heard.fine * .85); amp += .15 * env * Math.sin(beat * 37); } else {
    beat += 1 / 60; const p = 60 / tempo, a = beat % p; if (a < 1 / 60) { const k = ((beat / p | 0) % 4) ? .6 : 1; env = Math.max(env, k); kick(k * .3); } env = Math.max(env * .955, .22); amp += .13 * env * Math.sin(beat * 37); } }
  amp += pulse * .24; pulse *= .8; if (pulse < .01) pulse = 0; const [a, b] = wave; gl.bindFramebuffer(gl.FRAMEBUFFER, b.f); gl.viewport(0, 0, b.w, b.h); gl.useProgram(pWave.g); const u = pWave.u; bind(0, a.t, u.a);
  gl.uniform4f(u.box, 0, 0, 1, 1); gl.uniform2f(u.px, 1 / a.w, 1 / a.h); gl.uniform2f(u.size, W, H); gl.uniform2f(u.c, G.cx, G.cy); gl.uniform1f(u.R, G.R * Math.max(disc, .2)); gl.uniform1f(u.amp, amp); gl.uniform1f(u.damp, .983);
  const q = press; gl.uniform2f(u.touch, q ? q.x : 0, q ? q.y : 0); gl.uniform2f(u.was, q ? q.px : 0, q ? q.py : 0); gl.uniform1f(u.press, q ? .2 : 0); if (q) { q.px = q.x; q.py = q.y; if (q.end) press = null; } gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); wave = [b, a];
}
let tempo = 92, browse = false, browsed = 0;
function draw() {
  gl.bindFramebuffer(gl.FRAMEBUFFER, wallT.f); gl.viewport(0, 0, wallT.w, wallT.h); gl.clearColor(.012, .012, .014, 1); gl.clear(gl.COLOR_BUFFER_BIT); gl.useProgram(pQuad.g); const q = pQuad.u, need = [];
  const put = (t, x, w, lit, edge) => { if (w < .5) return; bind(0, t, q.a); gl.uniform4f(q.box, (x - G.x0) / G.ww, 0, w / G.ww, 1); gl.uniform1f(q.lit, lit); gl.uniform1f(q.edge, edge); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); };
  each((a, b, x, s, c) => { if (x > G.x0 + G.ww) return true; if (x + s + c < -200) return; if (!b.img && !b.asked) { b.asked = true; need.push(a.id); } const far = Math.min(1, Math.abs(x + (s + c) / 2 - W / 2) / (W * .62)); put(b.spine, x, s, mix(1, .8, far * far) * mix(1, .45, b.o), .06); put(b.cover, x + s, c, mix(.4, 1, b.o), .004); });
  // 大きくしたとき、棚の右はしに空きがあれば、はじめの本から並べて下まで続ける（映り込みだけに見える）
  if (big > 0 && G.turn > 0 && S.albums.length > 2) { let x = W / 2 - scroll + total(); for (let i = 0; x < G.x0 + G.ww && i < 60; i++, x += G.sw) { const b = box.get(S.albums[i % S.albums.length].id); if (b && x > W) put(b.spine, x, G.sw, .9 * big, .06); } }
  if (need.length) tell('need', { ids: need });
  gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, cv.width, cv.height); gl.useProgram(pView.g); const u = pView.u, tip = arm(armR); bind(0, wallT.t, u.wall); bind(1, wave[0].t, u.wave); bind(2, label, u.label);
  gl.uniform4f(u.box, 0, 0, 1, 1); gl.uniform2f(u.size, W, H); gl.uniform2f(u.wpx, 1 / wave[0].w, 1 / wave[0].h); gl.uniform2f(u.c, G.cx, G.cy); gl.uniform2f(u.pv, G.px, G.py); gl.uniform2f(u.tip, tip[0], tip[1]); gl.uniform2f(u.wall0, G.x0, G.ww); gl.uniform1f(u.turn, G.turn); gl.uniform1f(u.tm, flow); gl.uniform1f(u.stir, stir); gl.uniform1f(u.L, G.L); gl.uniform1f(u.Hw, G.Hw); gl.uniform1f(u.fold, G.fold); gl.uniform1f(u.R, G.R * mix(.9, 1, disc)); gl.uniform1f(u.ang, ang); gl.uniform1f(u.up, disc); gl.uniform1f(u.big, big); gl.uniform3f(u.tint, ...tint); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
}
let slow = 16, seen = 0, skip = false, woke = 0;
function frame(t) {
  raf = 0; if (!S.run || document.hidden) return;
  // 止めてあって、水も静まったら、描くのをやめる（触ると、また動く）
  if (!S.spin && speed < .01 && !drag && !browse && t - woke > 6000) return;
  raf = requestAnimationFrame(frame); if (skip && t - last < 30) return; const gap = t - last, dt = Math.min(.05, gap / 1000 || .016); last = t; if (!wallT) return;
  // 追いつかないときは、絵の細かさを下げる。それでも重ければ、コマ数を半分に
  if (gap < 1000) slow += (gap - slow) * .06; if (++seen > 40 && !skip && slow > 24) { seen = 0; slow = 16; if (fine > 1) { fine -= .5; resize(); } else skip = true; }
  step(dt); acc = Math.min(acc + dt, .05); while (acc >= 1 / 60 - .001) { ripple(); acc -= 1 / 60; } draw();
}
const go = () => { woke = performance.now(); if (!raf && S.run && !document.hidden) { last = woke; seen = 0; raf = requestAnimationFrame(frame); } };

// ---- さわる
let drag = null; function shelve() { if (!browse) { browse = true; tell('browse'); } browsed = performance.now(); }
cv.addEventListener('pointerdown', e => {
  const x = e.clientX, y = e.clientY; if (drag) return; cv.setPointerCapture(e.pointerId); const tip = arm(armR), near = Math.hypot(x - tip[0], y - tip[1]) < 30 && armR < 1.05;
  drag = { id: e.pointerId, x, y, x0: x, y0: y, at: performance.now(), kind: y < G.L ? 'shelf' : near ? 'arm' : 'water', v: 0, moved: false }; if (drag.kind === 'shelf') vel = 0; if (drag.kind === 'water') press = { x, y, px: x, py: y }; go();
});
cv.addEventListener('pointermove', e => {
  if (!drag || e.pointerId !== drag.id) return; const x = e.clientX, y = e.clientY, t = performance.now(), dx = x - drag.x; if (Math.hypot(x - drag.x0, y - drag.y0) > 8) drag.moved = true;
  if (drag.kind === 'shelf' && drag.moved) { shelve(); follow = false; scroll -= dx; drag.v = mix(drag.v, -dx / Math.max(.004, (t - (drag.t || drag.at)) / 1000), .4); }
  else if (drag.kind === 'water') press = { x, y, px: press ? press.px : drag.x, py: press ? press.py : drag.y };
  else if (drag.kind === 'arm' && drag.moved) { const r = Math.hypot(x - G.cx, y - G.cy) / G.R, f = Math.max(0, Math.min(1, (.94 - r) / .52)); seekAt = f; if (t - asked > 60) { asked = t; tell('seeking', { f }); } }
  drag.x = x; drag.y = y; drag.t = t;
});
const up = e => {
  if (!drag || e.pointerId !== drag.id) return; const d = drag; drag = null; if (press) press.end = true;
  if (d.kind === 'arm' && seekAt !== null) { tell('seek', { f: seekAt }); S.t = seekAt * S.dur; tAt = performance.now(); setTimeout(() => { if (!drag) seekAt = null; }, 250); return; }
  if (d.kind === 'shelf' && d.moved) { vel = performance.now() - (d.t || 0) < 60 ? Math.max(-3200, Math.min(3200, d.v)) : 0; return; }
  if (d.moved || e.type === 'pointercancel') return;
  if (d.kind === 'shelf') each((a, b, x, s, c) => { if (d.x0 < x || d.x0 > x + s + c) return; if (a.id === S.shown && !browse) { shelve(); follow = true; } else { const same = a.id === S.shown; S.shown = a.id; browse = false; follow = true; if (same) return true; tell('open', { id: a.id }); } return true; });
  else if (Math.hypot(d.x0 - G.cx, d.y0 - G.cy) < G.R) tell('disc');
};
cv.addEventListener('pointerup', up); cv.addEventListener('pointercancel', up);

window.rec = {
  set(o) {
    const was = S.shown; if ('t' in o) tAt = performance.now(); Object.assign(S, o); if (o.shown !== undefined && o.shown !== was) { follow = true; browse = false; } if (o.marks) mark = 0;
    if (o.albums) { const keep = new Set(o.albums.map(a => a.id)); for (const [id, b] of box) if (!keep.has(id)) { gl.deleteTexture(b.spine); gl.deleteTexture(b.cover); box.delete(id); } if (!was) for (const a of S.albums) if (a.id === S.shown) make(a).o = 1; const f = follow; if (f && !was) { layout(); scroll = centre(S.shown); } }
    if (o.song !== undefined) { tempo = 78 + hashOf(o.song) % 40; beat = 0; } go();
  },
  art(id, src) { const b = box.get(id), a = S.albums.find(x => x.id === id); if (!b || !a || !src) return; const im = new Image(); im.onload = () => { if (!box.has(id)) return; b.img = im; b.col = pickColor(im); gl.deleteTexture(b.cover); b.cover = tex(im, true); gl.deleteTexture(b.spine); b.spine = tex(spine(a, b), true); if (labelOf === id) setLabel(id); go(); }; im.src = src; },
  state: () => ({ G, scroll, big, disc, armR, shown: S.shown, tip: arm(armR), fine, skip, running: !!raf }),
};
addEventListener('resize', () => { resize(); go(); }); document.addEventListener('visibilitychange', go);
cv.addEventListener('webglcontextlost', e => { e.preventDefault(); tell('lost'); });
resize(); go(); tell('ready');
})();
