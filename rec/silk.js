// 絹：170本の糸を1本ずつ光らせて重ねる。声の大きさが、まんなかから外へ波になって伝わる
const VS = `#version 300 es
precision highp float;precision highp sampler2D;
uniform sampler2D V;uniform float t,n,w,br,A,cy;uniform vec2 px;in vec2 a;out float sd;out vec4 col;
float h(float x){return fract(sin(x*127.1)*43758.5453);}
float v(float d){d=clamp(d,0.,.996)*255.;int i=int(d);return mix(texelFetch(V,ivec2(i,0),0).r,texelFetch(V,ivec2(min(i+1,255),0),0).r,fract(d));}
vec3 P(float u,float k,out vec4 c){float x=mix(-1.25,1.25,u),ax=sqrt(x*x+.03)-.17,e=smoothstep(1.2,.1,abs(x)),th=.22+2.3*pow(h(floor(k*n+.5)+2.),4.),q=v(ax*.12);
 vec3 p=vec3(x,cy+(.30+.16*q)*sin(x*1.5+t*.32+k*1.7)*cos(k*2.3+x*.7+t*.21)+(k-.5)*(.54+.2*q)*sin(x*1.05-t*.24+.5)+q*.13*sin(x*10.-t*4.+k*5.)*e,sin(x*1.25+k*3.4+t*.27));
 float s=pow(.5+.5*sin(x*2.1+k*6.-t*.3),2.);c=vec4(mix(vec3(1.,.74,.50),vec3(.96,.93,1.),s),(.12+s)*mix(.35,1.,e)*th*(1.05+.7*q));return p;}
void main(){float k=float(gl_InstanceID)/(n-1.);vec4 c,z;vec3 p=P(a.x,k,c),q=P(a.x+.002,k,z);vec2 d=normalize(q.xy-p.xy+1e-6);float bl=1.+p.z*p.z*3.2,W=max(w*bl,px.x*1.1);p.xy+=vec2(-d.y,d.x)*a.y*W*2.;gl_Position=vec4(p.x,p.y/A,0.,1.);sd=a.y;col=vec4(c.rgb,c.a*br/bl*w/max(w,px.x*1.1/bl));}`;
const FS = `#version 300 es
precision highp float;in float sd;in vec4 col;out vec4 o;void main(){float a=exp(-sd*sd*4.2)*col.a;o=vec4(col.rgb*a,a);}`;
export class Silk {
  constructor(cv) {
    this.cv = cv; this.x = cv.getContext('2d'); this.gc = document.createElement('canvas'); this.b1 = document.createElement('canvas'); this.b2 = document.createElement('canvas');
    this.lv = new Float32Array(258); this.V = new Uint8Array(256); this.at = 0; this.goal = 0; this.now = 0; this.t = Math.random() * 60; this.last = 0; this.raf = 0; this.on = false; this.cy = .34; this.cyT = .34; this.dim = 1; this.dimT = 1; this.N = 170; this.q = 1; this.slow = 0;
    this.gc.addEventListener('webglcontextlost', e => { e.preventDefault(); this.G = null; }); this.gc.addEventListener('webglcontextrestored', () => this.build());
    this.build();
  }
  build() {
    const G = this.G = this.gc.getContext('webgl2', { alpha: true, antialias: true, premultipliedAlpha: true, preserveDrawingBuffer: true }); if (!G) return;
    const sh = (k, s) => { const x = G.createShader(k); G.shaderSource(x, s); G.compileShader(x); if (!G.getShaderParameter(x, G.COMPILE_STATUS)) console.error(G.getShaderInfoLog(x)); return x; }, p = G.createProgram();
    G.attachShader(p, sh(G.VERTEX_SHADER, VS)); G.attachShader(p, sh(G.FRAGMENT_SHADER, FS)); G.linkProgram(p); G.useProgram(p);
    const S = this.S = 180, a = new Float32Array((S + 1) * 4); for (let i = 0; i <= S; i++) a.set([i / S, -1, i / S, 1], i * 4);
    G.bindBuffer(G.ARRAY_BUFFER, G.createBuffer()); G.bufferData(G.ARRAY_BUFFER, a, G.STATIC_DRAW); const l = G.getAttribLocation(p, 'a'); G.enableVertexAttribArray(l); G.vertexAttribPointer(l, 2, G.FLOAT, false, 0, 0); G.enable(G.BLEND); G.blendFunc(G.ONE, G.ONE);
    G.bindTexture(G.TEXTURE_2D, G.createTexture()); for (const k of [G.TEXTURE_MIN_FILTER, G.TEXTURE_MAG_FILTER]) G.texParameteri(G.TEXTURE_2D, k, G.NEAREST); G.pixelStorei(G.UNPACK_ALIGNMENT, 1);
    this.u = {}; for (const k of ['t', 'n', 'w', 'br', 'A', 'cy', 'px']) this.u[k] = G.getUniformLocation(p, k);
  }
  /** 声の大きさ 0〜1 */
  level(v) { this.goal = v; }
  run(on) { this.on = on; if (on && !this.raf) { this.last = 0; this.raf = requestAnimationFrame(t => this.frame(t)); } }
  frame(ms) {
    this.raf = 0; if (!this.on || document.hidden) return; this.raf = requestAnimationFrame(t => this.frame(t));
    const dt = this.last ? Math.min(.1, (ms - this.last) / 1000) : .016; this.last = ms; this.slow = dt > .024 ? this.slow + 1 : Math.max(0, this.slow - 2); if (this.slow > 40 && this.q > .5) { this.q *= .8; this.slow = 0; } // 追いつかないときは、少し粗くする
    this.t += dt; this.now += (this.goal - this.now) * (1 - Math.exp(-dt * (this.goal > this.now ? 16 : 7))); this.at += dt / .05; while (this.at >= 1) { this.at--; this.lv.copyWithin(1, 0, 257); this.lv[0] = this.now; }
    const k = 1 - Math.exp(-dt * 4); this.cy += (this.cyT - this.cy) * k; this.dim += (this.dimT - this.dim) * k; this.draw();
  }
  draw() {
    const G = this.G, d = Math.min(2, devicePixelRatio || 1) * this.q, w = Math.round(this.cv.clientWidth * d), H = Math.round(this.cv.clientHeight * d); if (!G || !w || !H) return; const { gc, b1, b2, cv, x, u } = this;
    if (gc.width !== w || gc.height !== H) { gc.width = cv.width = w; gc.height = cv.height = H; b1.width = Math.max(1, w >> 3); b1.height = Math.max(1, H >> 3); b2.width = Math.max(1, w >> 5); b2.height = Math.max(1, H >> 5); }
    for (let i = 0; i < 256; i++) this.V[i] = 255 * (this.lv[i + 1] * (1 - this.at) + this.lv[i] * this.at); this.V[0] = 255 * this.now;
    G.texImage2D(G.TEXTURE_2D, 0, G.R8, 256, 1, 0, G.RED, G.UNSIGNED_BYTE, this.V); G.viewport(0, 0, w, H); G.clearColor(0, 0, 0, 0); G.clear(G.COLOR_BUFFER_BIT);
    G.uniform1f(u.t, this.t); G.uniform1f(u.n, this.N); G.uniform1f(u.w, .0026); G.uniform1f(u.br, .30); G.uniform1f(u.A, H / w); G.uniform1f(u.cy, this.cy * H / w); G.uniform2f(u.px, 2 / w, 2 / H); G.drawArraysInstanced(G.TRIANGLE_STRIP, 0, (this.S + 1) * 2, this.N);
    for (const [c, s] of [[b1, gc], [b2, b1]]) { const y = c.getContext('2d'); y.globalCompositeOperation = 'copy'; y.imageSmoothingQuality = 'high'; y.drawImage(s, 0, 0, c.width, c.height); }
    x.globalCompositeOperation = 'source-over'; x.globalAlpha = 1; x.fillStyle = '#040406'; x.fillRect(0, 0, w, H); x.globalCompositeOperation = 'lighter'; x.imageSmoothingQuality = 'high';
    x.globalAlpha = .5 * this.dim; x.drawImage(b2, 0, 0, w, H); x.globalAlpha = .42 * this.dim; x.drawImage(b1, 0, 0, w, H); x.globalAlpha = this.dim; x.drawImage(gc, 0, 0);
  }
}
