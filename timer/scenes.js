import * as THREE from '../beauty/vendor/three/three.module.min.js';
import { RoomEnvironment } from '../beauty/vendor/three/addons/RoomEnvironment.js';
import { makeGlass, sandTex } from './glass.js';
const TAU = Math.PI * 2, V = (x, y, z) => new THREE.Vector3(x, y, z), clamp = (v, a, b) => Math.max(a, Math.min(b, v)), lerp = (a, b, t) => a + (b - a) * t;
const tex = (w, h, f, o = {}) => { const c = document.createElement('canvas'); c.width = w; c.height = h; f(c.getContext('2d'), w, h); const t = new THREE.CanvasTexture(c); if (!o.data) t.colorSpace = THREE.SRGBColorSpace; t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 8; return t; };
const P = (c, r, o = {}) => new THREE.MeshPhysicalMaterial({ color: c, roughness: r, ...o });
export const metal = { gold: () => P('#d9b06a', .2, { metalness: 1 }), rose: () => P('#d79a78', .22, { metalness: 1 }), steel: () => P('#c9ccd2', .2, { metalness: 1 }), dark: () => P('#26272b', .32, { metalness: 1 }), blue: () => P('#2747b8', .2, { metalness: 1, clearcoat: 1 }) };
// 照明の部屋：細長い光の板だけの環境（金属にきれいな筋が入る）
function studio(warm = 1) { const s = new THREE.Scene(); s.background = new THREE.Color('#050506'); const p = (w, h, x, y, z, i, c) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(c).multiplyScalar(i), side: THREE.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); s.add(m); }; p(1.3, 8, -5, 2, 2, 9, '#fff3e2'); p(.7, 8, 4.6, 1, 3, 6, warm ? '#ffe2c0' : '#dfe9ff'); p(6, 1.6, 0, 6, 1, 7, '#ffffff'); p(3, .5, 0, -3, 5, 1.6, '#ffd9b0'); p(.5, 6, 1.4, 2, -5, 5, '#cfdcff'); return s; }
const marble = tex(1024, 1024, (g, w, h) => { g.fillStyle = '#0b0b0d'; g.fillRect(0, 0, w, h); for (let k = 0; k < 34; k++) { let x = Math.random() * w, y = Math.random() * h, a = .7 + Math.random() * .5; g.strokeStyle = `rgba(${k % 4 ? '225,222,215' : '214,170,105'},${.2 + Math.random() * .6})`; g.lineWidth = .8 + Math.random() * (k % 6 ? 1.8 : 5); g.beginPath(); g.moveTo(x, y); for (let i = 0; i < 60; i++) { a += (Math.random() - .5) * .5; x += Math.cos(a) * 16; y += Math.sin(a) * 16; g.lineTo(x, y); } g.stroke(); } });
const shadowT = tex(256, 256, (g) => { const r = g.createRadialGradient(128, 128, 0, 128, 128, 128); r.addColorStop(0, '#000'); r.addColorStop(.5, '#0008'); r.addColorStop(1, '#0000'); g.fillStyle = r; g.fillRect(0, 0, 256, 256); });

export function makeStage(canvas) {
  const rn = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' }); rn.toneMapping = THREE.ACESFilmicToneMapping; rn.shadowMap.enabled = true; rn.shadowMap.type = THREE.PCFSoftShadowMap;
  const pm = new THREE.PMREMGenerator(rn), envA = pm.fromScene(studio(), .01).texture, envR = pm.fromScene(new RoomEnvironment(), .04).texture; const cam = new THREE.PerspectiveCamera(26, 1, .1, 60);
  const mesh = (s, g, m, x = 0, y = 0, z = 0, r) => { const o = new THREE.Mesh(g, m); o.position.set(x, y, z); if (r) o.rotation.set(...r); o.castShadow = o.receiveShadow = true; s.add(o); return o; };
  const build = {
    /* 黒い大理石と金の砂時計 */
    glass() { const s = new THREE.Scene(); s.environment = envA; s.background = new THREE.Color('#070708'); const key = new THREE.SpotLight('#ffe3bd', 60, 20, .5, .8); key.position.set(-3, 5, 3.5); key.castShadow = true; key.shadow.mapSize.set(1024, 1024); key.shadow.radius = 6; s.add(key, new THREE.HemisphereLight('#8895b5', '#1b130a', .5)); const back = new THREE.PointLight('#ffb765', 14, 9); back.position.set(1.8, .3, -2); s.add(back);
      const all = new THREE.Group(); s.add(all); const gold = metal.gold(), mb = P('#ffffff', .12, { map: marble, clearcoat: 1, clearcoatRoughness: .04 });
      const gl = makeGlass({ sand: sandTex('#e4bd74', '#ffe6b0', '#a5763a'), grain: '#ffdc98' }); all.add(gl);
      for (const y of [1, -1]) { mesh(all, new THREE.CylinderGeometry(.72, .72, .15, 96), mb, 0, y * 1.105, 0); for (const e of [-.075, .075]) mesh(all, new THREE.TorusGeometry(.715, .014, 16, 120), gold, 0, y * 1.105 + e, 0, [Math.PI / 2, 0, 0]); mesh(all, new THREE.CylinderGeometry(.4, .46, .05, 72), gold, 0, y * 1.008, 0); }
      mesh(all, new THREE.TorusGeometry(.052, .016, 16, 60), gold, 0, 0, 0, [Math.PI / 2, 0, 0]);
      for (let i = 0; i < 3; i++) { const a = i / 3 * TAU + .5, x = Math.cos(a) * .635, z = Math.sin(a) * .635; mesh(all, new THREE.CylinderGeometry(.017, .017, 2.1, 20), gold, x, 0, z); for (const y of [-.98, 0, .98]) mesh(all, new THREE.SphereGeometry(y ? .034 : .026, 24, 18), gold, x, y, z); }
      const fl = mesh(s, new THREE.CircleGeometry(7, 64), P('#0b0b0d', .28, { envMapIntensity: .35 }), 0, -1.185, 0, [-Math.PI / 2, 0, 0]); fl.castShadow = false; let flip = 0, goal = 0, side = 0;
      return { s, t: V(0, -.03, 0), d: 8.3, a: .35, e: .13, turn() { goal += Math.PI; }, upd(f, run, t, dt) { if (flip < goal) { flip = Math.min(goal, flip + dt * 3.4 * Math.max(.12, Math.sin(((flip / Math.PI) % 1) * Math.PI))); } all.rotation.z = flip % TAU; all.position.y = Math.abs(Math.sin(flip)) * .34; const odd = Math.round(flip / Math.PI) % 2; if (odd !== side) { side = odd; this.mid && this.mid(); f = 1 - f; } gl.rotation.z = odd ? Math.PI : 0; gl.set(f, run && flip === goal, t); }, busy: () => flip < goal }; },
  };
  const made = {}, view = { a: 0, e: 0, z: 1 }; let cur = null, W = 0, H = 0, top = 50, bot = 270;
  return { view, pick(k) { cur = made[k] ||= build[k](); view.a = cur.a; view.e = cur.e; view.z = 1; }, get cur() { return cur; }, inset(a, b) { top = a; bot = b; }, size(w, h) { if (!w || !h) return; W = w; H = h; rn.setPixelRatio(Math.min(2, devicePixelRatio)); rn.setSize(w, h, false); cam.aspect = w / h; cam.updateProjectionMatrix(); },
    draw(f, run, t, dt, left, total) { cur.upd(f, run, t, dt, left, total); const d = cur.d * Math.max(1, .62 / cam.aspect, 1) * view.z / Math.min(1, (H - top - bot) / (H * .64)), a = view.a + Math.sin(t * .23) * .05, e = view.e; cam.position.set(cur.t.x + Math.sin(a) * Math.cos(e) * d, cur.t.y + Math.sin(e) * d, cur.t.z + Math.cos(a) * Math.cos(e) * d); cam.lookAt(cur.t); cam.setViewOffset(W, H, 0, Math.round((bot - top) / 2), W, H); rn.render(cur.s, cam); } };
}
