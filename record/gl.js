/* 「机のプレーヤー」「大きな盤」の描画の道具（WebGL2） */
const cv = document.getElementById('c'), gl = cv.getContext('webgl2', { antialias: false, alpha: false, powerPreference: 'low-power' });
if (!gl) tell('fail'); else { gl.getExtension('EXT_color_buffer_half_float') || gl.getExtension('EXT_color_buffer_float'); gl.getExtension('OES_texture_half_float_linear'); }
function prog(fs) { const g = gl.createProgram(); for (const [t, s] of [[gl.VERTEX_SHADER, '#version 300 es\nin vec2 p;void main(){gl_Position=vec4(p*2.-1.,0.,1.);}'], [gl.FRAGMENT_SHADER, '#version 300 es\nprecision highp float;out vec4 o;\n' + fs]]) { const h = gl.createShader(t); gl.shaderSource(h, s); gl.compileShader(h); if (!gl.getShaderParameter(h, gl.COMPILE_STATUS)) console.error(gl.getShaderInfoLog(h)); gl.attachShader(g, h); }
  gl.bindAttribLocation(g, 0, 'p'); gl.linkProgram(g); const u = {}, n = gl.getProgramParameter(g, gl.ACTIVE_UNIFORMS) || 0; for (let i = 0; i < n; i++) { const a = gl.getActiveUniform(g, i).name.replace('[0]', ''); u[a] = gl.getUniformLocation(g, a); } return { g, u }; }
function quad() { gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0); }
function wrap(t, mip) { gl.bindTexture(gl.TEXTURE_2D, t); for (const [k, v] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_MIN_FILTER, mip ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR]]) gl.texParameteri(gl.TEXTURE_2D, k, v); if (mip) gl.generateMipmap(gl.TEXTURE_2D); return t; }
function tex(src, mip) { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src); return wrap(t, mip); }
function target(w, h, wave) { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); if (wave) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, null); else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null); wrap(t); const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT); return { t, f, w, h }; }
const drop = x => { if (x) { gl.deleteTexture(x.t); gl.deleteFramebuffer(x.f); } }, bind = (n, t, l) => { gl.activeTexture(gl.TEXTURE0 + n); gl.bindTexture(gl.TEXTURE_2D, t); gl.uniform1i(l, n); };
function plain(id) { const c = document.createElement('canvas'); c.width = c.height = 256; const g = c.getContext('2d'), k = colorOf(id || '-'); g.fillStyle = `rgb(${k})`; g.fillRect(0, 0, 256, 256); g.fillStyle = 'rgba(255,255,255,.22)'; g.beginPath(); g.arc(128, 128, 96, 0, 7); g.lineWidth = 2; g.strokeStyle = 'rgba(255,255,255,.3)'; g.stroke(); return c; }
// 針のある所：盤の中心から rad（盤の半径を1として）。軸 (px,py)、腕の長さ l
function armTip(px, py, l, rad) { const d = Math.hypot(px, py), a = Math.atan2(py, px), k = clamp((d * d + rad * rad - l * l) / (2 * d * rad), -1, 1), q = a + Math.acos(k); return [rad * Math.cos(q), rad * Math.sin(q)]; }
/* 盤と針の動き（2つの見た目で同じ）：a.r＝針の位置（1より外は休み）、a.up＝持ち上がり、a.ang＝盤の向き */
function makeArm(first, lastR, rest) {
  return { r: rest, up: 1, ang: 0, speed: 0, hand: null, still: true,
    step(dt) { const k = r => 1 - Math.exp(-dt * r), at = f => mix(first, lastR, f), on = S.on && S.mine, want = this.hand !== null ? this.hand : on || (S.mine && now() > 1) ? at(played()) : rest;
      const far = Math.abs(want - this.r) > .03, up = this.hand !== null || far || !on ? 1 : 0; this.up += (up - this.up) * k(up ? 9 : 5); if (this.up > .55 || this.hand !== null || !far) this.r += (want - this.r) * k(this.hand !== null ? 26 : far ? 3.2 : 6);
      this.speed += ((on && !S.wait ? 1 : 0) - this.speed) * k(on ? 2 : 1.3); this.ang = (this.ang + dt * this.speed * 33.33 / 60 * Math.PI * 2 * (S.still ? .25 : 1)) % (Math.PI * 200);
      this.still = this.speed < .004 && Math.abs(want - this.r) < .001 && Math.abs(up - this.up) < .004 && this.hand === null; },
    drag(r) { this.hand = clamp(r, lastR - .02, rest); },
    drop() { const r = this.hand; this.hand = null; if (r === null) return; if (r > first + .035) tell('rest'); else tell('drop', { f: clamp((first - r) / (first - lastR), 0, 1) }); if (S.mine && r <= first + .035) { S.t = clamp((first - r) / (first - lastR), 0, 1) * S.dur; tAt = performance.now(); S.on = true; } } };
}
