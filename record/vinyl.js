/* 大きな盤：ジャケットをぼかした地に、つや消しの黒い盤と腕。盤は「左にはみ出す」（S.big=1）と「全体が入る」（0）、
   波はあり（S.waves=1：地が水面になって、曲に合わせて盤のふちから広がる。指でなぞっても立つ）・なし（0）を選べる */
if (gl) (() => {
quad(); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true); buildCard($('#card'));
const FIRST = .945, LAST = .53, REST = 1.17, LEN = 1.44; let pvx = 1.01, pvy = -.86;
const pWave = prog(`uniform sampler2D a; uniform vec2 px, size, c, touch, was; uniform float R, amp, press;
float seg(vec2 p,vec2 a,vec2 b){ vec2 d=b-a; float l=dot(d,d); return length(p-a-d*(l>0.?clamp(dot(p-a,d)/l,0.,1.):0.)); }
void main(){ vec2 uv=gl_FragCoord.xy*px; vec4 s=texture(a,uv); float n=texture(a,uv+vec2(px.x,0.)).r+texture(a,uv-vec2(px.x,0.)).r+texture(a,uv+vec2(0.,px.y)).r+texture(a,uv-vec2(0.,px.y)).r;
 float h=(s.r*2.-s.g+(n-4.*s.r)*.4)*.985; vec2 p=vec2(uv.x,1.-uv.y)*size; float d=length(p-c); h+=amp*exp(-pow((d-R*1.02)/3.4,2.)); h*=mix(.95,1.,smoothstep(R*.85,R,d)); h-=press*exp(-pow(seg(p,was,touch)/11.,2.));
 vec2 e=min(uv,1.-uv); h*=mix(.9,1.,smoothstep(0.,.05,min(e.x,e.y))); o=vec4(clamp(h,-3.,3.),s.r,0.,1.); }`);
const pView = prog(`uniform sampler2D art, old, wave; uniform vec2 size, wpx, c, pv, tip; uniform float D, R, ang, up, k, wv; uniform vec3 tint;
float hash(vec2 p){ vec3 q=fract(vec3(p.xyx)*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
float ns(float x){ float i=floor(x),f=fract(x); return mix(hash(vec2(i,1.)),hash(vec2(i+1.,1.)),f*f*(3.-2.*f)); }
vec3 soft(sampler2D t,vec2 u){ vec3 s=vec3(0.); for(int i=0;i<9;i++){ vec2 q=vec2(float(i%3)-1.,float(i/3)-1.)*.13; s+=textureLod(t,clamp(u+q,.02,.98),5.2).rgb; } return s/9.; }
vec3 ground(vec2 p){ vec2 u=vec2(p.x/size.x,1.-p.y/size.y); u=vec2(.5)+(u-.5)*vec2(.62,.95); vec3 g=mix(soft(old,u),soft(art,u),k); float l=dot(g,vec3(.3,.59,.11)); g=mix(vec3(l),g,1.12)*mix(1.,.74,smoothstep(.55,.95,l)); return g*mix(.92,.5,smoothstep(size.y*.62,size.y,p.y))*mix(.72,1.,smoothstep(0.,size.y*.16,p.y)); }
float box(vec2 p,vec2 b,float r){ vec2 q=abs(p)-b+r; return length(max(q,0.))+min(max(q.x,q.y),0.)-r; }
float cap(vec2 p,vec2 a,vec2 b){ vec2 d=b-a; return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.)); }
void main(){ vec2 p=vec2(gl_FragCoord.x,size.y*D-gl_FragCoord.y)/D; vec2 uv=vec2(p.x,size.y-p.y)/size; vec2 n=vec2(0.); vec3 col;
 if(wv>0.){ n=vec2(texture(wave,uv+vec2(wpx.x,0.)).r-texture(wave,uv-vec2(wpx.x,0.)).r,texture(wave,uv-vec2(0.,wpx.y)).r-texture(wave,uv+vec2(0.,wpx.y)).r)*wv; }
 col=ground(p+n*150.); if(wv>0.){ float sl=dot(n,vec2(-.5,-.85)); vec3 N=normalize(vec3(-n*2.8,1.)); float sp=pow(max(dot(N,normalize(vec3(-.35,-.62,.72))),0.),40.); float f=clamp(length(n)*3.,0.,1.); col*=1.+clamp(sl*2.6,-.5,.9); col+=(vec3(.95)*sp*.34+col*.6*max(0.,sl))*f; }
 vec2 q=p-c; float d=length(q)/R, aa=.8/(R*D)*D/ D; aa=1./(R*D);
 // 盤の落とす影
 float sd=length(q-vec2(R*.035,R*.075))/R; col*=1.-.55*smoothstep(1.14,.93,sd);
 if(d<1.+aa){ float a=atan(q.y,q.x); float w=.03*sin(a+ang); vec3 v=vec3(.062,.062,.066); float play=smoothstep(.475,.49,d)*smoothstep(.985,.97,d);
  float gr=ns(d*R*2.1)*.5+ns(d*R*.7+9.)*.5; float ring=.5+.5*sin(d*R*1.9); v*=mix(1.,.72+.42*gr*ring+.12,play);
  float s1=pow(abs(cos(a-.62+w)),9.),s2=pow(abs(cos(a+.95+w)),14.); v+=(vec3(.75)+tint*.5)*(s1*.085*step(0.,cos(a-.62))+s1*.03+s2*.028)*mix(.4,1.,play)*(.72+.5*gr*ring); 
  for(int i=0;i<4;i++){ float g=.575+.1*float(i)+.018*hash(vec2(float(i),7.)); float x=abs(d-g)*R; v=mix(v,v*.35,smoothstep(1.6,.5,x)); v+=.05*smoothstep(1.,.2,abs(x-1.8))*(.4+s1); }
  v+=vec3(.34)*smoothstep(1.8,.4,abs(d-.994)*R)*(.25+.75*pow(max(0.,cos(a+2.2)),3.)); 
  if(d<.475){ float s=sin(-ang),kk=cos(-ang); vec2 l=mat2(kk,s,-s,kk)*q/(R*.468); vec2 t=vec2(l.x*.5+.5,.5-l.y*.5); vec3 lb=mix(texture(old,t).rgb,texture(art,t).rgb,k); lb*=.93+.09*s1; lb*=1.-.45*smoothstep(.02,.0,abs(d-.468)); v=mix(v,lb,smoothstep(.468+aa,.468-aa,d)); v=mix(v,vec3(.02),smoothstep(.017+aa,.017-aa,d)); v+=.16*smoothstep(1.4,.3,abs(d-.0185)*R)*step(q.y,0.)*0.5; }
  col=mix(col,v,smoothstep(1.+aa,1.-aa,d)); }
 // 腕：つや消しの黒。影は、持ち上がるほど離れる
 float S=R/250.; vec2 t=normalize(tip-pv), s=vec2(-t.y,t.x), e=tip-t*46.*S; vec2 so=vec2(7.,13.)*S*(1.+up*1.3); float bl=(5.+up*9.)*S;
 vec2 hd=normalize(t*.86+s*.51); float sha=min(cap(p-so,pv,e)-5.*S,min(cap(p-so,e,e+hd*44.*S)-10.*S,length(p-pv-so*1.3)-44.*S)); col*=1.-.5*smoothstep(bl,-bl,sha);
 vec2 w=p-pv; float r=length(w)/S, lit=dot(normalize(w+.001),vec2(-.5,-.86)); // 台座：外の輪・くぼみ・つまみ
 vec3 b=vec3(.055); b+=.10*smoothstep(1.6,.2,abs(r-43.5))*max(0.,-lit)*2.; b=mix(b,vec3(.085)+.03*lit,smoothstep(38.+1./S,38.-1./S,r)); b+=.07*smoothstep(1.4,.2,abs(r-37.))*max(0.,lit); col=mix(col,b,smoothstep(44.+.7/S,44.-.7/S,r));
 vec2 f=p-e; float y=dot(p-pv,s), x=dot(p-pv,t); float ds=cap(p,pv,e)-6.2*S; vec3 m=vec3(.075)+.26*pow(max(0.,1.-abs(y/(6.2*S)+.38)*1.5),2.)+.03*smoothstep(.3,1.,y/(6.2*S)); col=mix(col,m,smoothstep(.7,-.7,ds));
 vec2 hl=vec2(dot(f,hd),dot(f,vec2(-hd.y,hd.x))); float dh=box(hl-vec2(22.,0.)*S,vec2(27.,10.5)*S,4.*S); vec3 hc=vec3(.10)+.12*smoothstep(1.6,.2,abs(dh+1.))*step(hl.y,0.)+.05*smoothstep(9.,-9.,hl.y/S); hc=mix(hc,vec3(.03),smoothstep(.8,-.2,abs(length(hl-vec2(38.,0.)*S)-2.6*S)-.6*S)); hc=mix(hc,vec3(.16),smoothstep(.7,-.7,length(hl-vec2(8.,0.)*S)-5.2*S)); col=mix(col,hc,smoothstep(.7,-.7,dh));
 float dl=cap(hl,vec2(6.,9.)*S,vec2(2.,31.)*S)-1.7*S; col=mix(col,vec3(.13)+.5*step(24.*S,hl.y),smoothstep(.7,-.7,dl));
 vec2 kn=w-vec2(0.,-7.)*S; float kr=length(kn)/S; col=mix(col,col*.45,smoothstep(34.,20.,length(kn-vec2(3.,8.)*S)/S)*step(r,44.)); vec3 kc=vec3(.155)+.05*dot(kn/(25.*S),vec2(-.4,-.8)); kc+=.22*smoothstep(1.5,.2,abs(kr-24.))*max(0.,dot(normalize(kn+.001),vec2(.55,-.75))); col=mix(col,kc,smoothstep(25.+.7/S,25.-.7/S,kr));
 col+=(hash(gl_FragCoord.xy)-.5)/200.; o=vec4(col,1.); }`);

let W, H, D = 1, fine = 2, G = { b: 0 }, wave = [], raf = 0, last = 0, slow = 16, seen = 0, woke = 0, labelOf = null, cur = tex(plain(''), true), old = tex(plain(''), true), k = 1, tint = [.3, .3, .3], wv = 0, press = null, acc = 0, env = 0, pulse = 0, beat = 0, tempo = 92, mark = 0, lastSong = '';
const arm = makeArm(FIRST, LAST, REST), ease = x => x * x * (3 - 2 * x);
function place() { const wide = W > H, foot = S.foot || 0, head = S.head || 0, b = ease(G.b); if (wide) { G.R = mix(H * .40, H * .56, b); G.cx = mix(W * .33, W * .27, b); G.cy = H * .5; } else { const y = mix(head + (H - foot - 184 - head) * .5, head + (H - foot - 184 - head) * .5 + 4, b); G.R = mix(Math.min(W * .37, (H - foot - 184 - head) * .44), Math.min(W * .62, (H - foot - 184 - head) * .5), b); G.cx = mix(W * .42, W * .235, b); G.cy = y; } G.pv = [G.cx + pvx * G.R, G.cy + pvy * G.R]; }
function layout() { W = innerWidth; H = innerHeight; if (!W || !H) return; D = Math.min(devicePixelRatio || 1, fine); cv.width = W * D | 0; cv.height = H * D | 0; place(); const q = Math.max(W, H) / 440; wave.forEach(drop); wave = [0, 1].map(() => target(W / q | 0, H / q | 0, true)); const c = $('#card').style; c.cssText = W > H ? `right:max(100px,6vw);width:${Math.min(W * .32, 330)}px;top:50%;transform:translateY(-50%)` : `left:28px;right:28px;bottom:${(S.foot || 0) + 12}px`; }
function setLabel(id) { gl.deleteTexture(old); old = cur; const a = arts.get(id); cur = tex(a ? a.img : plain(id), true); k = labelOf === null ? 1 : 0; labelOf = id; tint = colorOf(id).map(x => x / 255); need([id]); }
function ripple() { let amp = 0; const t = now();
  if (S.spin && arm.up < .3 && !S.still) { const heard = Sound.song && Sound.song === S.song ? Sound.step(t) : null, m = S.marks || []; while (mark < m.length && m[mark] <= t) { if (!heard && t - m[mark] < .4) { env = 1.3; pulse = Math.max(pulse, .6); } mark++; } while (mark > 0 && m[mark - 1] > t) mark--; if (heard) { beat += 1 / 60; if (heard.hit) pulse = Math.max(pulse, .12 + .75 * heard.hit); env = Math.max(env * .9, heard.fine * .85); amp += .15 * env * Math.sin(beat * 37); } else { beat += 1 / 60; const p = 60 / tempo; if (beat % p < 1 / 60) { const q = ((beat / p | 0) % 4) ? .6 : 1; env = Math.max(env, q); pulse = Math.max(pulse, q * .3); } env = Math.max(env * .955, .22); amp += .13 * env * Math.sin(beat * 37); } }
  amp += pulse * .24; pulse *= .8; const [a, b] = wave, u = pWave.u, q = press; gl.bindFramebuffer(gl.FRAMEBUFFER, b.f); gl.viewport(0, 0, b.w, b.h); gl.useProgram(pWave.g); bind(0, a.t, u.a); gl.uniform2f(u.px, 1 / a.w, 1 / a.h); gl.uniform2f(u.size, W, H); gl.uniform2f(u.c, G.cx, G.cy); gl.uniform1f(u.R, G.R); gl.uniform1f(u.amp, amp); gl.uniform2f(u.touch, q ? q.x : 0, q ? q.y : 0); gl.uniform2f(u.was, q ? q.px : 0, q ? q.py : 0); gl.uniform1f(u.press, q ? .2 : 0); if (q) { q.px = q.x; q.py = q.y; if (q.end) press = null; } gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); wave = [b, a]; }
const tipAt = () => { const t = armTip(pvx, pvy, LEN, arm.r); return [G.cx + t[0] * G.R, G.cy + t[1] * G.R]; };
function draw() { const u = pView.u; gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, cv.width, cv.height); gl.useProgram(pView.g); bind(0, cur, u.art); bind(1, old, u.old); bind(2, wave[0].t, u.wave); gl.uniform2f(u.size, cv.width / D, cv.height / D); gl.uniform2f(u.wpx, 1 / wave[0].w, 1 / wave[0].h); gl.uniform2f(u.c, G.cx, G.cy); gl.uniform2f(u.pv, ...G.pv); gl.uniform2f(u.tip, ...tipAt()); gl.uniform1f(u.D, D); gl.uniform1f(u.R, G.R); gl.uniform1f(u.ang, arm.ang); gl.uniform1f(u.up, arm.up); gl.uniform1f(u.k, k); gl.uniform1f(u.wv, wv); gl.uniform3fv(u.tint, tint); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); }
function frame(t) { raf = 0; if (!S.run || document.hidden || !W) return; const gap = t - last, dt = Math.min(.05, gap / 1000 || .016); last = t; if (gap < 1000) { slow += (gap - slow) * .06; if (++seen > 50 && slow > 25 && fine > 1) { fine -= .5; seen = 0; slow = 16; layout(); } }
  const to = S.big ? 1 : 0; G.b += clamp(to - G.b, -dt * 1.9, dt * 1.9); place(); arm.step(dt); if (labelOf !== S.shown && S.shown && k >= 1) setLabel(S.shown); k = Math.min(1, k + dt * 1.9); wv += ((S.waves ? 1 : 0) - wv) * (1 - Math.exp(-dt * 4)); if (wv < .004) wv = 0;
  if (wv) { acc = Math.min(acc + dt, .05); while (acc >= 1 / 60 - .001) { ripple(); acc -= 1 / 60; } } draw(); time(); if (S.on || !arm.still || k < 1 || G.b !== to || drag || t - woke < (S.waves ? 5000 : 500)) go(true); }
const go = keep => { if (!keep) woke = performance.now(); if (!raf && S.run && !document.hidden) { if (performance.now() - last > 200) last = performance.now(); raf = requestAnimationFrame(frame); } };

let drag = null; const rad = (x, y) => Math.hypot(x - G.cx, y - G.cy) / G.R;
cv.addEventListener('pointerdown', e => { if (drag) return; const x = e.clientX, y = e.clientY, t = tipAt(); cv.setPointerCapture(e.pointerId); const near = Math.min(...[.5, .7, .85, 1].map(q => Math.hypot(x - mix(G.pv[0], t[0], q), y - mix(G.pv[1], t[1], q)))) < 30; drag = { id: e.pointerId, x, y, arm: near, on: false, out: rad(x, y) > 1 }; if (drag.out && !near && S.waves) press = { x, y, px: x, py: y }; go(); });
cv.addEventListener('pointermove', e => { if (!drag || e.pointerId !== drag.id) return; const x = e.clientX, y = e.clientY; if (press) press = { x, y, px: press.px, py: press.py }; if (!drag.on && Math.hypot(x - drag.x, y - drag.y) < 9) return; if (!drag.on && drag.arm) tell('tick'); drag.on = true; if (drag.arm) arm.drag(rad(x, y)); go(); });
const up = e => { if (!drag || e.pointerId !== drag.id) return; const d = drag; drag = null; if (press) press.end = true; go(); if (d.arm && d.on) return arm.drop(); if (e.type !== 'pointerup') return; const dx = e.clientX - d.x;
  if (d.on) { if (!(d.out && S.waves) && Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(e.clientY - d.y) * 1.3) { const i = S.albums.findIndex(a => a.id === S.shown) + (dx < 0 ? 1 : -1); if (S.albums[i]) { S.shown = S.albums[i].id; tell('open', { id: S.shown }); card(); go(); } } return; } if (!d.out) tell('disc'); };
cv.addEventListener('pointerup', up); cv.addEventListener('pointercancel', up);
rec.hooks.set = o => { if (o.head !== undefined || o.foot !== undefined) layout(); if (o.marks) mark = 0; if (o.song !== undefined && o.song !== lastSong) { lastSong = o.song; tempo = 78 + hashOf(o.song) % 40; beat = 0; } go(); }; rec.hooks.art = id => { if (labelOf === id) { labelOf = null; setLabel(id); } go(); };
rec.state = () => ({ G, arm: { ...arm }, tip: tipAt(), shown: S.shown, fine, wv, running: !!raf });
cv.addEventListener('webglcontextlost', e => { e.preventDefault(); tell('lost'); }); addEventListener('resize', () => { layout(); go(); }); document.addEventListener('visibilitychange', () => go()); layout(); G.b = S.big ? 1 : 0; card(); go(); tell('ready');
})();
