/* 机のプレーヤー：窓辺の木の机に置いたレコードプレーヤー。窓の外と部屋の明るさは、いまの時刻に合わせて変わる。
   動かない部分（部屋・机・台）は一度だけ細かく描いてとっておき、毎コマは盤と腕だけを重ねる */
if (gl) (() => {
quad(); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true); buildCard($('#card'));
const PV = [1.3, -.78], LEN = 1.6, FIRST = .945, LAST = .42, REST = 1.2, CAM = 9, PITCH = .72;
const COMMON = `uniform vec2 res, ctr; uniform float sc, line; uniform vec3 sun, sunC, ambC, lampC;
const vec3 T=vec3(.24,0.,.02); const float D=${CAM.toFixed(1)}, PI=3.14159265; const vec3 F=vec3(0.,${(-Math.sin(PITCH)).toFixed(4)},${(-Math.cos(PITCH)).toFixed(4)}), U=vec3(0.,${Math.cos(PITCH).toFixed(4)},${(-Math.sin(PITCH)).toFixed(4)});
vec3 ro(){ return T-F*D; } vec3 ray(vec2 p){ vec2 q=(p-ctr)/sc; return normalize(F*D+vec3(1.,0.,0.)*q.x+U*q.y); }
float hash(vec2 p){ vec3 q=fract(vec3(p.xyx)*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
float ns(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f); return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y); }
float fbm(vec2 p){ return ns(p)*.5+ns(p*2.03+7.)*.25+ns(p*4.1+3.)*.125+ns(p*8.3)*.0625; }
const float WZ=-2.9; // 窓のある壁
float beam(vec3 p){ if(sun.z>-.05) return 0.; float t=(WZ-p.z)/sun.z; vec2 w=(p+sun*t).xy; float b=.05+.03*t; vec2 a=abs(w-vec2(-1.05,2.55)); // 窓から入る光（桟の影つき）
 float inx=smoothstep(1.28+b,1.28-b,a.x)*smoothstep(1.5+b,1.5-b,a.y); inx*=smoothstep(.02,.06+b,a.x)*smoothstep(.02,.06+b,abs(a.y-.35)); return inx; }
`;
const pRoom = prog(COMMON + `uniform vec4 win; uniform vec3 skyA, skyB; uniform float star;
float box(vec3 p,vec3 b,float r){ vec3 q=abs(p)-b+r; return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-r; }
float cyl(vec3 p,float r,float h,float e){ vec2 d=abs(vec2(length(p.xz),p.y))-vec2(r,h)+e; return min(max(d.x,d.y),0.)+length(max(d,0.))-e; }
vec2 mn(vec2 a,vec2 b){ return a.x<b.x?a:b; }
vec2 map(vec3 p){ // x：距離、y：材質
  vec2 r=vec2(box(p-vec3(.3,-.24,0.),vec3(1.5,.17,1.2),.07),1.);
  r=mn(r,vec2(box(p-vec3(.3,-.065,0.),vec3(1.43,.014,1.13),.012),2.));
  r=mn(r,vec2(cyl(p-vec3(0.,-.022,0.),1.055,.034,.012),3.)); r=mn(r,vec2(cyl(p-vec3(0.,.028,0.),1.,.018,.006),4.));
  vec3 a=p-vec3(${PV[0]},0.,${PV[1]}); r=mn(r,vec2(cyl(a-vec3(0.,-.03,0.),.24,.035,.015),5.)); r=mn(r,vec2(cyl(a-vec3(0.,.06,0.),.13,.09,.02),3.));
  r=mn(r,vec2(cyl(p-vec3(1.5,-.015,.88),.115,.05,.02),3.)); r=mn(r,vec2(cyl(p-vec3(-.95,-.02,.92),.085,.035,.015),5.)); r=mn(r,vec2(box(p-vec3(1.5,-.04,.3),vec3(.022,.012,.3),.01),5.)); r=mn(r,vec2(box(p-vec3(1.5,-.02,.24),vec3(.07,.032,.035),.012),3.));
  vec3 f=p-vec3(.3,-.44,0.); f.xz=abs(f.xz)-vec2(1.18,.9); r=mn(r,vec2(cyl(f,.15,.06,.02),5.)); return r; }
vec3 nor(vec3 p){ vec2 e=vec2(.0012,0.); return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x)); }
float shade(vec3 p,vec3 l){ float t=.03,s=1.; for(int i=0;i<36;i++){ float h=map(p+l*t).x; s=min(s,h/t*11.); t+=clamp(h,.02,.3); if(s<.01||t>5.) break; } return clamp(s,0.,1.); }
float ao(vec3 p,vec3 n){ float a=0.,k=1.; for(int i=1;i<6;i++){ float h=.05*float(i*i)*.45; a+=(h-map(p+n*h).x)*k; k*=.72; } return clamp(1.-1.6*a,0.,1.); }
vec3 wood(vec2 p,vec3 a,vec3 b){ float g=fbm(vec2(p.x*1.1,p.y*9.)+fbm(p*vec2(.7,2.))*2.4), f=fbm(vec2(p.x*5.,p.y*120.)); return mix(a,b,smoothstep(.25,.75,g))*(.82+.36*f); }
void main(){ vec2 p=gl_FragCoord.xy; vec3 c; float vis=1.; vec3 O=ro(), d=ray(p); float yd=-.5, td=(yd-O.y)/d.y; vec3 q=O+d*td;
  if(p.y>line){ // 壁と窓
    vec2 v=p/res; float k=res.x; c=vec3(.62,.585,.54)*(ambC*1.15+lampC*.85*exp(-2.6*length((p-vec2(res.x*1.02,line+.10*res.y))/k)))*(.93+.1*fbm(p/k*46.)); c*=mix(.62,1.,smoothstep(0.,.05*res.y,p.y-line))*mix(1.,.72,smoothstep(line,res.y,p.y));
    vec2 w=(p-win.xy)/win.zw; vec2 a=abs(w-.5)*win.zw; float fr=.028*k; vec2 h=win.zw*.5; float out_=max(a.x-h.x,a.y-h.y); c+=sunC*.10*exp(-max(out_,0.)/(.10*k));
    if(out_<fr){ vec3 wd=vec3(.80,.78,.74)*(ambC*1.2+lampC*.35); float lit=smoothstep(fr,fr-3.,out_); c=mix(c,wd*(.8+.25*smoothstep(0.,fr,out_)),lit);
      vec2 b=abs(w-vec2(.5,.6))*win.zw; float bar=min(b.x,b.y)-.011*k; float inn=smoothstep(1.,-1.,max(out_,-bar));
      vec3 sky=mix(skyB,skyA,pow(clamp(w.y,0.,1.),.8)); vec2 cl=vec2(w.x*2.2,w.y*5.); sky=mix(sky,mix(skyB,vec3(1.),.35)*max(.25,length(skyB)*.6),smoothstep(.45,.8,fbm(cl*1.4+3.))*.45*(1.-star)); float s=hash(floor(p/3.)); sky+=star*step(.9975,s)*vec3(.8,.85,1.)*fract(s*7919.)*smoothstep(.2,.8,w.y);
      float hill=.13+.05*sin(w.x*5.+1.)+.03*sin(w.x*13.); sky=mix(sky,skyB*.32+vec3(.01,.015,.02),smoothstep(.006,-.006,w.y-hill)); sky=mix(sky,skyB*.2+vec3(.008,.012,.012),smoothstep(.006,-.006,w.y-hill+.07+.02*sin(w.x*21.)));
      c=mix(c,sky,inn); c*=1.-.35*inn*smoothstep(.02*k,0.,-out_); }
    // 机のむこうの、壁ぎわの影
  } else { // 机
    float t=D-3.; bool hit=false; vec2 m=vec2(0.); for(int i=0;i<110;i++){ vec3 r=O+d*t; m=map(r); if(m.x<.0008){ hit=true; break; } t+=m.x*.9; if(t>td) break; }
    vec3 P,N,al; float gls=0.,met=0.; if(hit){ P=O+d*t; N=nor(P); if(m.y<1.5){ vec2 g=abs(N.y)>.6?P.xz:abs(N.z)>.6?P.xy:P.zy; al=wood(g*vec2(1.,1.),vec3(.16,.075,.035),vec3(.33,.17,.085)); gls=.35; }
        else if(m.y<2.5){ al=vec3(.052,.054,.06)*(.9+.2*ns(P.xz*220.)); gls=.22; } else if(m.y<3.5){ al=vec3(.72,.58,.36); met=1.; gls=.9; } else if(m.y<4.5){ al=vec3(.018); gls=.3; } else { al=vec3(.05,.05,.055); met=.4; gls=.5; } }
    else { P=q; N=vec3(0.,1.,0.); al=wood(P.xz*vec2(.55,.8)+vec2(9.,0.),vec3(.30,.175,.095),vec3(.52,.33,.19)); float gap=smoothstep(.012,.0,abs(fract((P.z+.35)/1.35)-.5)*1.35-.0); al*=1.-.55*gap; gls=.16; }
    float bm=beam(P), sh=shade(P+N*.004,sun), A=ao(P,N); vec3 lp=vec3(3.4,3.3,-1.5)-P; float ld=length(lp); lp/=ld; float ls=shade(P+N*.004,lp), lf=11./(ld*ld);
    vis=sh*bm; vec3 V=-d; vec3 L1=max(dot(N,sun),0.)*sunC*vis, L2=max(dot(N,lp),0.)*lampC*lf*ls; float up=.5+.5*N.y;
    vec3 back=ambC*(.55+.45*up)+skyB*.16*max(0.,-N.z*.6+.4); c=al*(back*A+(L1+L2)*(1.-met*.6));
    vec3 H1=normalize(sun+V),H2=normalize(lp+V); float e=mix(26.,90.,gls); vec3 sp=sunC*vis*pow(max(dot(N,H1),0.),e)+lampC*lf*ls*pow(max(dot(N,H2),0.),e); c+=sp*gls*mix(vec3(.5),al*2.2,met);
    vec3 R=reflect(d,N); float env=smoothstep(-.2,.9,R.y)*.35+smoothstep(.75,.98,-R.z)*.8; c+=mix(vec3(.04),al,met)*env*(ambC+skyB*.7)*mix(.25,1.1,met)*A*step(.5,m.y*float(hit));
    if(!hit){ float fr=pow(1.-max(dot(N,V),0.),3.); c+=skyB*fr*.22*smoothstep(-.8,-2.4,P.z); c*=mix(1.,.55,smoothstep(-2.4,-2.95,P.z)*.6); vis=max(vis,0.); } }
  vec2 v=p/res-.5; c*=1.-.34*dot(v,v)*1.6; c=c/(1.+c*.38); c=pow(max(c,0.),vec3(.4545)); o=vec4(c,vis); }`);
const pView = prog(COMMON + `uniform sampler2D room, label; uniform vec2 pv, tip; uniform float ang, up, spin, wob, change; uniform vec3 skyB;
vec3 lin(vec3 c){ c=pow(c,vec3(2.2)); return c/max(vec3(.02),1.-c*.38); } vec3 enc(vec3 c){ c=c/(1.+c*.38); return pow(max(c,0.),vec3(.4545)); }
float seg2(vec2 p,vec2 a,vec2 b){ vec2 d=b-a; return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.)); }
// 目の線と、丸棒のいちばん近いところ：xy＝(横のずれ, 深さ)、z＝棒の上の場所
vec3 rod(vec3 O,vec3 d,vec3 a,vec3 b){ vec3 u=b-a,w=O-a; float B=dot(u,d),C=dot(u,u),D1=dot(d,w),E=dot(u,w),den=C-B*B; float s=clamp((E-B*D1)/max(den,1e-5),0.,1.); vec3 q=a+u*s; float t=dot(q-O,d); vec3 g=O+d*t-q; vec3 side=normalize(cross(u,d)); return vec3(length(g)*sign(dot(g,side)),t,s); }
vec3 A0,A1,A2,A3,W0,W1;
float armShade(vec3 p){ vec3 l=sun; vec2 g=p.xz; // 腕の影（太陽）
  #define G(a) ((a).xz-l.xz*(((a).y-p.y)/l.y))
  float d1=seg2(g,G(A0),G(A1))-.022, d2=seg2(g,G(A2),G(A3))-.06, d3=seg2(g,G(W0),G(W1))-.085; return smoothstep(-.012,.035,min(d1,min(d2,d3))); }
float armLamp(vec3 p){ vec3 l=normalize(vec3(3.4,3.3,-1.5)-p); vec2 g=p.xz; 
  #define K(a) ((a).xz-l.xz*(((a).y-p.y)/l.y))
  float d1=seg2(g,K(A0),K(A1))-.02, d2=seg2(g,K(A2),K(A3))-.055; return smoothstep(-.03,.07,min(d1,d2)); }
vec3 metal(vec3 N,vec3 d,vec3 al,float vis){ vec3 R=reflect(d,N),V=-d; vec3 lp=normalize(vec3(2.6,3.2,-1.6)); float env=.18+.55*smoothstep(-.1,.9,R.y)+.9*smoothstep(.6,.95,-R.z); return al*(ambC*env*1.25+sunC*vis*(max(dot(N,sun),0.)*.5+1.6*pow(max(dot(N,normalize(sun+V)),0.),40.))+lampC*(max(dot(N,lp),0.)*.55+1.4*pow(max(dot(N,normalize(lp+V)),0.),40.))); }
void main(){ vec2 p=gl_FragCoord.xy; vec4 bg=texture(room,p/res); vec3 c=lin(bg.rgb); vec3 O=ro(), d=ray(p); float px=.75/sc;
  if(p.y<line+sc*.35){
    float yT=.046, hop=change; A0=vec3(pv.x,.24,pv.y); float ly=.075+up*.13; A1=vec3(tip.x,ly+.035,tip.y); vec3 t=normalize(A1-A0); A1-=t*.10; A2=A1; A3=A1+normalize(vec3(t.x*.97-t.z*.26,t.y,t.z*.97+t.x*.26))*.17; W0=A0-t*.20; W1=A0-t*.34;
    vec3 P=O+d*((yT-O.y)/d.y); float r=length(P.xz); vec3 q=P; if(r>1.0){ q=O+d*((-.05-O.y)/d.y); if(q.x>1.73||q.x<-1.13||abs(q.z)>1.13) q=O+d*((-.5-O.y)/d.y); }
    // 盤
    float on=smoothstep(1.+px,1.-px,r);
    if(on>0.){ vec2 g=P.xz; float a=atan(g.y,g.x); float vis=bg.a; vec3 Tn=vec3(-g.y,0.,g.x)/max(r,.001),V=-d; vec3 lp=vec3(3.4,3.3,-1.5)-P; float lf=11./dot(lp,lp); lp=normalize(lp);
      float w=wob*.05*sin(a-ang); vec3 N=normalize(vec3(w*g.x,1.,w*g.y)); 
      float n1=.7+.3*ns(vec2(r*420.,3.)), n2=.8+.2*ns(vec2(r*90.,9.)); float play=smoothstep(.385,.40,r)*smoothstep(.985,.965,r); float gap=1.; for(int i=0;i<5;i++){ float gr=.49+.097*float(i)+.02*hash(vec2(float(i),4.)); gap*=1.-.75*smoothstep(.006,.002,abs(r-gr)); }
      vec3 H=normalize(sun+V+vec3(0.,w,0.)),H2=normalize(lp+V+vec3(0.,w,0.)),Hs=normalize(vec3(-.25,.5,-1.)+V); float th=dot(Tn,H),t2=dot(Tn,H2),ts=dot(Tn,Hs);
      float s1=pow(1.-th*th,90.)*max(dot(N,H),0.), s2=pow(1.-t2*t2,70.)*max(dot(N,H2),0.), s3=pow(1.-ts*ts,26.);
      vec3 v=vec3(.012)*(ambC*1.2+sunC*vis*.9+lampC*lf*.8); float gg=n1*n2*gap*mix(.4,1.,play); v+=gg*(sunC*vis*s1*.55+lampC*lf*s2*.26+(skyB*.5+ambC)*s3*.06);
      v+=vec3(.5)*smoothstep(.012,.004,abs(r-.993))*(ambC*.18+sunC*vis*.25);
      if(r<.36){ float s=sin(ang),k=cos(ang); vec2 l=mat2(k,s,-s,k)*vec2(g.x,g.y)/.345; vec3 lb=pow(texture(label,vec2(l.x*.5+.5,.5-l.y*.5)).rgb,vec3(2.2)); vec3 li=ambC*1.15+sunC*vis*max(sun.y,0.)*1.1+lampC*lf*max(lp.y,0.)*.9; vec3 ll=lb*li; ll+=(sunC*vis*pow(max(dot(N,H),0.),30.)+lampC*lf*pow(max(dot(N,H2),0.),30.))*.05; ll*=1.-.35*smoothstep(.012,.0,abs(r-.335)); v=mix(v,ll,smoothstep(.345+px,.345-px,r)); float sd=r/.028; if(sd<1.1){ vec3 Ns=normalize(vec3(g.x/.028,1.1,g.y/.028)); v=mix(v,metal(Ns,d,vec3(.85,.75,.55),vis),smoothstep(1.+px/.028,1.-px/.028,sd)); } }
      c=mix(c,v,on*(1.-hop)); }
    // 腕の影
    float s1=armShade(q), s2=armLamp(q); vec3 amb=ambC+.0001; float all=dot(amb+sunC*bg.a+lampC*.8,vec3(1.)); c*=1.-(1.-s1)*dot(sunC*bg.a,vec3(1.))/all*.92; c*=1.-(1.-s2)*dot(lampC*.8,vec3(1.))/all*.75*step(q.y,.1);
    // 腕：おもり・管・頭
    vec3 bl=vec3(.09,.092,.1), br=vec3(.78,.64,.42), sv=vec3(.82,.83,.85); vec3 k; float a_; vec3 X=vec3(1.,0.,0.);
    #define ROD(pa,pb,rad,mc) k=rod(O,d,pa,pb); a_=smoothstep(rad+px,rad-px,abs(k.x)); if(a_>0.){ float h=clamp(k.x/(rad),-1.,1.); vec3 u=normalize(pb-pa),sd=normalize(cross(u,d)),fr=normalize(cross(sd,u)); if(dot(fr,d)>0.) fr=-fr; c=mix(c,metal(normalize(sd*h+fr*sqrt(max(0.,1.-h*h))),d,mc,max(bg.a,.0)),a_); }
    ROD(A3-vec3(0.,.012,0.),A3-vec3(0.,.075,0.),.012,sv)
    ROD(W0,W1,.092,bl) ROD(W0+t*.012,W0-t*.012,.094,br)
    ROD(A0-t*.22,A1,.021,sv)
    ROD(A0-vec3(0.,.12,0.),A0+vec3(0.,.055,0.),.075,bl) ROD(A0+vec3(0.,.055,0.),A0+vec3(0.,.075,0.),.05,br)
    ROD(A2,A3,.052,bl) ROD(A2+(A3-A2)*.02,A2+(A3-A2)*.12,.054,br)
  }
  c=enc(c); c+=(hash(p+.5)-.5)/255.; o=vec4(c,1.); }`);

// ---- いまの時刻の光
const KEYS = [ // 時, 太陽の色, まわりの明るさ, ランプ, 空の上, 空の下, 星, 太陽の高さ
  [0, [.10, .13, .22], [.040, .048, .075], [1.05, .60, .27], [.012, .02, .055], [.035, .055, .12], 1, .9],
  [4.6, [.08, .11, .2], [.042, .05, .08], [.95, .55, .25], [.02, .03, .08], [.07, .09, .18], .8, .8],
  [6.2, [1.5, .72, .42], [.17, .15, .18], [.35, .2, .1], [.17, .26, .5], [.95, .55, .42], 0, .42],
  [8.5, [2.3, 1.85, 1.4], [.36, .37, .4], [0, 0, 0], [.2, .42, .85], [.72, .84, .98], 0, .75],
  [12.5, [2.3, 2.1, 1.85], [.42, .44, .47], [0, 0, 0], [.17, .4, .85], [.66, .82, 1], 0, 1.15],
  [15.6, [2.3, 1.75, 1.15], [.35, .34, .35], [.02, .01, 0], [.22, .42, .8], [.9, .84, .76], 0, .75],
  [17.2, [1.9, .85, .4], [.17, .145, .16], [.5, .29, .13], [.17, .2, .42], [1, .5, .28], 0, .45],
  [18.6, [.2, .16, .3], [.065, .066, .1], [1, .57, .26], [.045, .06, .17], [.28, .19, .32], .35, .6],
  [20.5, [.10, .13, .22], [.040, .048, .075], [1.05, .60, .27], [.012, .02, .055], [.035, .055, .12], 1, .9]];
function light(h) { const K = KEYS.concat([[24].concat(KEYS[0].slice(1))]); let i = 0; while (K[i + 1][0] <= h && i < K.length - 2) i++; const a = K[i], b = K[i + 1], k = clamp((h - a[0]) / (b[0] - a[0]), 0, 1), f = (x, y) => Array.isArray(x) ? x.map((v, j) => mix(v, y[j], k)) : mix(x, y, k); const e = f(a[7], b[7]), v = [-.52, Math.tan(e) * .95, -.8], n = Math.hypot(...v); return { sunC: f(a[1], b[1]), ambC: f(a[2], b[2]), lampC: f(a[3], b[3]), skyA: f(a[4], b[4]), skyB: f(a[5], b[5]), star: f(a[6], b[6]), sun: v.map(x => x / n) }; }
const hour = () => { if (S.hour !== undefined) return S.hour; const d = new Date(); return d.getHours() + d.getMinutes() / 60; };

// ---- 大きさ
let W, H, D = 1, fine = 2, room, G = {}, lit, litAt = -1, band = -1, raf = 0, last = 0, slow = 16, seen = 0, woke = 0, labelOf = '', label = tex(plain('')), change = 0, fade = null;
const arm = makeArm(FIRST, LAST, REST);
function layout() {
  W = innerWidth; H = innerHeight; if (!W || !H) return; D = Math.min(devicePixelRatio || 1, fine); cv.width = W * D | 0; cv.height = H * D | 0; const wide = W > H, c = $('#card').style, foot = S.foot || 0, head = S.head || 0;
  if (wide) { G.sc = Math.min(W * .5 / 3.25, H * .86 / 2.25); G.cx = W * .70; G.cy = H * .60; G.line = H * .30; c.cssText = `left:max(24px,4vw);width:${W * .34}px;top:${H * .22}px`; G.win = [W * .1, H * .02, W * .3, H * .34]; }
  else { const room = H - foot - head; G.sc = W / 3.62; G.cx = W / 2; const th = G.sc * 2.35; G.cy = Math.min(H - foot - th * .5 - 4, head + 194 + (room - 194) * .55); G.line = G.cy - G.sc * 1.5; c.cssText = `left:20px;right:20px;top:${head + 12}px`; G.win = [W * .17, Math.max(24, head * .35), W * .5, G.line - W * .12 - Math.max(24, head * .35)]; }
  drop(room); room = target(cv.width, cv.height); band = 0; litAt = -1;
}
function common(u) { gl.uniform2f(u.res, cv.width, cv.height); gl.uniform2f(u.ctr, G.cx * D, (H - G.cy) * D); gl.uniform1f(u.sc, G.sc * D); gl.uniform1f(u.line, (H - G.line) * D); for (const k of ['sun', 'sunC', 'ambC', 'lampC', 'skyA', 'skyB']) if (u[k]) gl.uniform3fv(u[k], lit[k]); }
const BANDS = 10; function paintRoom() { // 重い絵なので、横に切って少しずつ
  const h = hour(); if (litAt < 0 || Math.abs(h - litAt) > .2) { litAt = h; lit = light(h); band = 0; $('#card').classList.toggle('day', lit.ambC[0] > .25); }
  if (band < 0) return false; gl.bindFramebuffer(gl.FRAMEBUFFER, room.f); gl.viewport(0, 0, room.w, room.h); gl.enable(gl.SCISSOR_TEST); const a = room.h * band / BANDS | 0, b = room.h * (band + 1) / BANDS | 0; gl.scissor(0, a, room.w, b - a); gl.useProgram(pRoom.g); common(pRoom.u); gl.uniform1f(pRoom.u.star, lit.star); gl.uniform4f(pRoom.u.win, G.win[0] * D, (H - G.win[1] - G.win[3]) * D, G.win[2] * D, G.win[3] * D); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.disable(gl.SCISSOR_TEST); band = band + 1 >= BANDS ? -1 : band + 1; return true; }
function setLabel(id) { labelOf = id; gl.deleteTexture(label); const a = arts.get(id); label = tex(a ? a.img : plain(id), !!a); need([id]); }
function draw() { const t = armTip(PV[0], PV[1], LEN, arm.r), u = pView.u; gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, cv.width, cv.height); gl.useProgram(pView.g); common(u); bind(0, room.t, u.room); bind(1, label, u.label); gl.uniform2f(u.pv, ...PV); gl.uniform2f(u.tip, ...t); gl.uniform1f(u.ang, arm.ang); gl.uniform1f(u.up, arm.up); gl.uniform1f(u.wob, S.still ? 0 : 1); gl.uniform1f(u.change, change); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); }
function frame(t) {
  raf = 0; if (!S.run || document.hidden || !W) return; const gap = t - last, dt = Math.min(.05, gap / 1000 || .016); last = t; const painting = paintRoom();
  if (!painting && gap < 1000) { slow += (gap - slow) * .06; if (++seen > 50 && slow > 25 && fine > 1) { fine -= .5; seen = 0; slow = 16; layout(); } }
  arm.step(dt); if (labelOf !== S.shown && S.shown) { change = Math.min(1, change + dt * 4); if (change >= 1) setLabel(S.shown); } else change = Math.max(0, change - dt * 3); draw(); time();
  if (painting || !arm.still || change || S.on || t - woke < 600) go(true);
}
const go = keep => { if (!keep) woke = performance.now(); if (!raf && S.run && !document.hidden) { if (performance.now() - last > 200) last = performance.now(); raf = requestAnimationFrame(frame); } };

// ---- さわる：盤を押すと再生・停止、横に払うと次のアルバム、針をつまんで置く
const spot = (x, y) => { // 画面の点 → 盤の面
  const q = [(x - G.cx) / G.sc, (G.cy - y) / G.sc], s = Math.sin(PITCH), c = Math.cos(PITCH), d = [q[0], -s * CAM + c * q[1], -c * CAM - s * q[1]], O = [.24, s * CAM, c * CAM + .02], t = (.046 - O[1]) / d[1]; return [O[0] + d[0] * t, O[2] + d[2] * t]; };
let drag = null;
cv.addEventListener('pointerdown', e => { if (drag) return; const p = spot(e.clientX, e.clientY), t = armTip(PV[0], PV[1], LEN, arm.r); cv.setPointerCapture(e.pointerId); const near = Math.min(...[.55, .7, .85, 1].map(k => Math.hypot(p[0] - mix(PV[0], t[0], k), p[1] - mix(PV[1], t[1], k) + .12))) < .24; drag = { id: e.pointerId, x: e.clientX, y: e.clientY, arm: near, on: false, at: performance.now() }; go(); });
cv.addEventListener('pointermove', e => { if (!drag || e.pointerId !== drag.id) return; if (!drag.on && Math.hypot(e.clientX - drag.x, e.clientY - drag.y) < 9) return; if (!drag.on && drag.arm) tell('tick'); drag.on = true; if (drag.arm) { const p = spot(e.clientX, e.clientY); arm.drag(Math.hypot(p[0], p[1] + .1)); } go(); });
const up = e => { if (!drag || e.pointerId !== drag.id) return; const d = drag; drag = null; go(); if (d.arm && d.on) { arm.drop(); return; } if (e.type !== 'pointerup') return; const dx = e.clientX - d.x, p = spot(d.x, d.y), r = Math.hypot(p[0], p[1]);
  if (d.on) { if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(e.clientY - d.y) * 1.3 && d.y > G.line) { const i = S.albums.findIndex(a => a.id === S.shown) + (dx < 0 ? 1 : -1); if (S.albums[i]) { S.shown = S.albums[i].id; tell('open', { id: S.shown }); card(); go(); } } return; } if (r < 1.05) tell('disc'); };
cv.addEventListener('pointerup', up); cv.addEventListener('pointercancel', up);
rec.hooks.set = o => { if (o.head !== undefined || o.foot !== undefined || o.hour !== undefined) layout(); go(); }; rec.hooks.art = id => { if (labelOf === id) setLabel(id); go(); };
rec.state = () => ({ G, arm: { ...arm }, tip: armTip(PV[0], PV[1], LEN, arm.r), shown: S.shown, fine, band, running: !!raf });
rec.point = (x, z) => { const s = Math.sin(PITCH), c = Math.cos(PITCH), v = [x - .24, .046, z - .02], w = CAM - (v[1] * s + v[2] * c); return [G.cx + v[0] * CAM / w * G.sc, G.cy - (v[1] * c - v[2] * s) * CAM / w * G.sc]; };
cv.addEventListener('webglcontextlost', e => { e.preventDefault(); tell('lost'); }); addEventListener('resize', () => { layout(); go(); }); document.addEventListener('visibilitychange', () => go());
layout(); card(); go(); tell('ready');
})();
