// 部屋：Three.js で、部屋・家具・キャラをすべてコードで組み立てる
import * as THREE from '../beauty/vendor/three/three.module.min.js';
import { RoundedBoxGeometry } from '../beauty/vendor/three/addons/RoundedBoxGeometry.js';
import { RoomEnvironment } from '../beauty/vendor/three/addons/RoomEnvironment.js';

const V = (x, y, z) => new THREE.Vector3(x, y, z), rnd = (s => () => (s = s * 16807 % 2147483647) / 2147483647)(7);

/* ---- 模様（画像は使わず、その場で描く） ---- */
function tex(w, h, draw, rx = 1, ry = 1, color = true) {
  const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h);
  const t = new THREE.CanvasTexture(c); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(rx, ry); t.anisotropy = 8; if (color) t.colorSpace = THREE.SRGBColorSpace; return t;
}
const concrete = (base, vary) => (g, w, h) => {
  g.fillStyle = base; g.fillRect(0, 0, w, h);
  for (let i = 0; i < 260; i++) { const r = 20 + rnd() * 120, x = rnd() * w, y = rnd() * h, k = rnd() > .5 ? 255 : 0, a = vary * rnd(); for (const dx of [-w, 0, w]) for (const dy of [-h, 0, h]) { const q = g.createRadialGradient(x + dx, y + dy, 0, x + dx, y + dy, r); q.addColorStop(0, `rgba(${k},${k},${k},${a})`); q.addColorStop(1, `rgba(${k},${k},${k},0)`); g.fillStyle = q; g.fillRect(x + dx - r, y + dy - r, r * 2, r * 2); } }
  for (let i = 0; i < 5000; i++) { g.fillStyle = `rgba(${rnd() > .5 ? '255,255,255' : '0,0,0'},${rnd() * .05})`; g.fillRect(rnd() * w, rnd() * h, 1 + rnd() * 1.5, 1 + rnd() * 1.5); }
};
const wood = (a, b) => (g, w, h) => {
  g.fillStyle = a; g.fillRect(0, 0, w, h);
  for (let i = 0; i < 170; i++) { const y = rnd() * h, amp = 2 + rnd() * 5, f = 1 + Math.floor(rnd() * 2), ph = rnd() * 6; g.strokeStyle = b; g.globalAlpha = .05 + rnd() * .22; g.lineWidth = .5 + rnd() * 2.2; g.beginPath(); for (let x = 0; x <= w; x += 8) g.lineTo(x, y + Math.sin(x / w * Math.PI * 2 * f + ph) * amp); g.stroke(); }
  g.globalAlpha = 1;
};
const weave = (g, w, h) => { g.fillStyle = '#808080'; g.fillRect(0, 0, w, h); for (let y = 0; y < h; y += 4) for (let x = 0; x < w; x += 4) { const v = ((x + y) / 4 % 2 ? 150 : 100) + rnd() * 34 | 0; g.fillStyle = `rgb(${v},${v},${v})`; g.fillRect(x, y, 4, 4); } };

/* ---- 材料 ---- */
const mats = [];
const M = (color, rough = .7, o = {}) => { const { env = 1, ...rest } = o, m = new THREE.MeshPhysicalMaterial({ color, roughness: rough, ...rest }); m.userData.env = env; mats.push(m); return m; };

/* ---- キャラの毛：同じ形を少しずつ太らせて重ね、すき間を抜くと、ふわふわに見える ---- */
const LAYERS = 26;
function furMaterial(color, tip) {
  const m = M('#ffffff', .95, { env: .75, sheen: .5, sheenRoughness: .6, sheenColor: new THREE.Color(tip) });
  m.userData.u = { uRoot: { value: new THREE.Color(color) }, uTip: { value: new THREE.Color(tip) }, uT: { value: 0 } };
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, m.userData.u);
    s.vertexShader = s.vertexShader.replace('#include <common>', `#include <common>
      attribute float aH; uniform float uT; varying float vH; varying vec3 vB;`)
      .replace('#include <begin_vertex>', `vH = aH; vB = position; float ln = .042 * (.72 + .28 * sin(position.x * 21. + position.y * 17.) * sin(position.z * 19.));
      vec3 transformed = position + normal * aH * ln + vec3(sin(uT * 1.3 + position.y * 9.) * .004, -.016 * aH, .004) * aH;`);
    s.fragmentShader = s.fragmentShader.replace('#include <common>', `#include <common>
      uniform vec3 uRoot; uniform vec3 uTip; varying float vH; varying vec3 vB;
      vec3 h3(vec2 p){ vec3 q = vec3(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)), dot(p, vec2(419.2, 371.9))); return fract(sin(q) * 43758.5453); }`)
      .replace('#include <color_fragment>', `
      vec3 d = normalize(vB), a = abs(d); vec2 uv2 = a.y > a.x && a.y > a.z ? d.xz / a.y : a.x > a.z ? d.zy / a.x + 7. : d.xy / a.z + 13.;
      float dens = 78. * length(vB) / .36; uv2 *= max(26., dens * .62); vec2 c = floor(uv2); vec3 r = h3(c); vec2 f = fract(uv2) - (.32 + .36 * r.xy);
      float len = .45 + .55 * r.z; if (vH > .02 && (vH > len || length(f) > .46 * (1. - vH / len * .82))) discard;
      diffuseColor.rgb = mix(uRoot * .42, mix(uRoot, uTip, vH), smoothstep(0., .75, vH)) * (.82 + .36 * r.y);`);
  };
  return m;
}
function furry(geo, mat) {
  const g = new THREE.Group(), inner = new THREE.Mesh(geo, M('#000000', 1)); inner.castShadow = true; inner.visible = true; inner.material.colorWrite = false; inner.material.depthWrite = false; g.add(inner);
  const n = geo.clone(); n.setAttribute('aH', new THREE.InstancedBufferAttribute(new Float32Array(Array.from({ length: LAYERS }, (_, i) => i / (LAYERS - 1))), 1));
  const im = new THREE.InstancedMesh(n, mat, LAYERS), I = new THREE.Matrix4(); for (let i = 0; i < LAYERS; i++) im.setMatrixAt(i, I); im.receiveShadow = true; im.frustumCulled = false; g.add(im); return g;
}
const shape = (f, a = 48, b = 36) => { const g = new THREE.SphereGeometry(1, a, b), p = g.attributes.position; for (let i = 0; i < p.count; i++) { const v = f(p.getX(i), p.getY(i), p.getZ(i)); p.setXYZ(i, ...v); } g.computeVertexNormals(); return g; };
const bodyR = y => .36 * (1 - .1 * y) * (1 + .16 * Math.max(0, y) ** 2) * (1 - .035 * Math.exp(-((y - .12) ** 2) / .02));

export const LOOKS = {
  sumi: { name: 'すみ', root: '#17161a', tip: '#3b3942', eye: '#fff4dd', glow: 1.5, ears: 'tuft' },
  shiro: { name: 'しろ', root: '#ebe4d8', tip: '#fffaf0', eye: '#17151a', glow: 0, ears: 'round' },
  kinako: { name: 'きなこ', root: '#8d6844', tip: '#d8b083', eye: '#1a1311', glow: 0, ears: 'long' },
};
function creature(k) {
  const L = LOOKS[k], fur = furMaterial(L.root, L.tip), root = new THREE.Group(), body = new THREE.Group(); root.add(body);
  const torso = furry(shape((x, y, z) => { const r = bodyR(y); return [x * r, y * .47, z * r * .95]; }), fur); torso.position.y = .47; body.add(torso);
  const eyeM = M(L.eye, .15, { emissive: new THREE.Color(L.eye), emissiveIntensity: L.glow, clearcoat: 1 }), eyes = [];
  for (const s of [-1, 1]) { const e = new THREE.Mesh(new THREE.SphereGeometry(1, 24, 18), eyeM); e.scale.set(.021, .032, .012); e.position.set(s * .092, .635, .347); e.rotation.set(-.12, s * .3, 0); body.add(e); eyes.push(e); }
  if (!L.glow) for (const s of [-1, 1]) { const c = new THREE.Mesh(new THREE.SphereGeometry(1, 10, 8), M('#ffffff', .2, { emissive: new THREE.Color('#ffffff'), emissiveIntensity: .8 })); c.scale.setScalar(.0065); c.position.set(s * .092 + .007, .647, .36); body.add(c); eyes.push(c); c.userData.glint = 1; }
  const limb = (rx, ry, rz) => furry(shape((x, y, z) => [x * rx, y * ry, z * rz], 24, 18), fur);
  const arms = [-1, 1].map(s => { const p = new THREE.Group(), a = limb(.075, .165, .08); a.position.y = -.135; p.add(a); p.position.set(s * .33, .56, .03); p.rotation.z = s * .2; body.add(p); return p; });
  const feet = [-1, 1].map(s => { const f = limb(.1, .07, .135); f.position.set(s * .15, .05, .09); root.add(f); return f; });
  if (L.ears === 'round') for (const s of [-1, 1]) { const e = limb(.075, .08, .045); e.position.set(s * .2, .885, 0); body.add(e); }
  if (L.ears === 'long') for (const s of [-1, 1]) { const e = limb(.06, .17, .04); e.position.set(s * .285, .74, .02); e.rotation.z = s * .3; body.add(e); }
  if (L.ears === 'tuft') { const e = limb(.016, .06, .016); e.position.set(.02, .985, 0); e.rotation.z = -.6; body.add(e); const f = limb(.013, .042, .013); f.position.set(-.022, .975, 0); f.rotation.z = .6; body.add(f); }
  return { root, body, torso, arms, feet, eyes, fur, L };
}

/* ---- 部屋 ---- */
export function makeRoom(canvas) {
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, powerPreference: 'high-performance' });
  renderer.outputColorSpace = THREE.SRGBColorSpace; renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  const scene = new THREE.Scene(), pm = new THREE.PMREMGenerator(renderer); scene.environment = pm.fromScene(new RoomEnvironment(), .04).texture; pm.dispose();
  const cam = new THREE.PerspectiveCamera(24, 1, .1, 60);

  const add = (geo, mat, x, y, z, par = scene, o = {}) => { const m = new THREE.Mesh(geo, mat); m.position.set(x, y, z); if (o.r) m.rotation.set(...o.r); m.castShadow = o.cast !== false; m.receiveShadow = true; par.add(m); return m; };
  const box = (w, h, d, r, mat, x, y, z, par, o) => add(r ? new RoundedBoxGeometry(w, h, d, 4, Math.min(r, w / 2.01, h / 2.01, d / 2.01)) : new THREE.BoxGeometry(w, h, d), mat, x, y, z, par, o);
  const cyl = (a, b, h, mat, x, y, z, par, o) => add(new THREE.CylinderGeometry(a, b, h, 40), mat, x, y, z, par, o);
  const bar = (p, q, r, mat, par) => { const m = add(new THREE.CylinderGeometry(r, r, p.distanceTo(q), 12), mat, 0, 0, 0, par); m.position.copy(p).lerp(q, .5); m.quaternion.setFromUnitVectors(V(0, 1, 0), q.clone().sub(p).normalize()); return m; };
  const blobT = tex(128, 128, (g, w) => { const q = g.createRadialGradient(w / 2, w / 2, 0, w / 2, w / 2, w / 2); q.addColorStop(0, 'rgba(0,0,0,.75)'); q.addColorStop(.55, 'rgba(0,0,0,.36)'); q.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = q; g.fillRect(0, 0, w, w); });
  const blob = (w, d, x, z, a = .5, y = .004) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, d), new THREE.MeshBasicMaterial({ map: blobT, transparent: true, opacity: a, depthWrite: false })); m.rotation.x = -Math.PI / 2; m.position.set(x, y, z); m.renderOrder = 1; scene.add(m); return m; };

  const floorT = tex(1024, 1024, concrete('#8d8a86', .09)), wallT = tex(1024, 1024, concrete('#a19e9a', .1)), woodT = tex(512, 256, wood('#6b442c', '#2a160c')), weaveT = tex(128, 128, weave, 10, 10, false);
  const floorM = M('#ffffff', .62, { map: floorT, env: .55 }), wallM = M('#ffffff', .9, { map: wallT, env: .45 }), edgeM = M('#c9c5bf', .85, { env: .8 });
  const walnut = M('#ffffff', .48, { map: woodT, env: .7, clearcoat: .15, clearcoatRoughness: .5 }), black = M('#141416', .45, { env: .8 }), steel = M('#c8cacf', .22, { metalness: 1, env: 1.2 }), leather = M('#17171a', .42, { env: .9, clearcoat: .2, clearcoatRoughness: .55, bumpMap: weaveT, bumpScale: .15 }), linen = M('#2b2c31', .95, { bumpMap: weaveT, bumpScale: .6, env: .7 }), white = M('#e9e5de', .7), glass = M('#ffffff', .05, { transparent: true, opacity: .22, env: 1.6 }), paper = M('#f1ece2', .9), brass = M('#b08a4e', .3, { metalness: 1 });

  // 床と壁（手前と右は開いた、箱庭の形）。X -2.6〜2.6、Z -2.2〜2.3
  const T = .16, H = 2.55, x0 = -2.6, x1 = 2.6, z0 = -2.2, z1 = 2.3;
  box(x1 - x0 + T, .22, z1 - z0 + T, .012, edgeM, -T / 2, -.112, .05 - T / 2);
  add(new THREE.PlaneGeometry(x1 - x0, z1 - z0), floorM, 0, .001, .05, scene, { r: [-Math.PI / 2, 0, 0], cast: false });
  box(x1 - x0 + T, H, T, .006, wallM, -T / 2, H / 2, z0 - T / 2);
  // 左の壁：大きな窓をあける
  const wz0 = -1.75, wz1 = 1.15, wy0 = .55, wy1 = 2.2, lw = (y0, y1, a, b) => { const g = new THREE.BoxGeometry(T, y1 - y0, b - a), u = g.attributes.uv, p = g.attributes.position; for (let i = 0; i < u.count; i++) u.setXY(i, (p.getZ(i) + (a + b) / 2) / 4.5, (p.getY(i) + (y0 + y1) / 2) / 2.55); add(g, wallM, x0 - T / 2, (y0 + y1) / 2, (a + b) / 2); };
  lw(0, wy0, z0, z1); lw(wy1, H, z0, z1); lw(wy0, wy1, z0, wz0); lw(wy0, wy1, wz1, z1);
  for (const [a, b, c, d] of [[wy0, wy0, wz0, wz1], [wy1, wy1, wz0, wz1]]) box(.05, .035, d - c, .004, black, x0 - .07, (a + b) / 2, (c + d) / 2);
  for (let i = 0; i <= 3; i++) box(.05, wy1 - wy0, .03, .004, black, x0 - .07, (wy0 + wy1) / 2, wz0 + (wz1 - wz0) * i / 3);
  box(.05, .022, wz1 - wz0, .004, black, x0 - .07, 1.72, (wz0 + wz1) / 2);
  box(.2, .03, wz1 - wz0 + .06, .008, white, x0 + .05, wy0 - .012, (wz0 + wz1) / 2);
  // 窓の外：冬の枝と空（時間で描きかえる）
  const skyC = document.createElement('canvas'); skyC.width = 768; skyC.height = 440; const skyT = new THREE.CanvasTexture(skyC); skyT.colorSpace = THREE.SRGBColorSpace;
  const sky = new THREE.Mesh(new THREE.PlaneGeometry(wz1 - wz0, wy1 - wy0), new THREE.MeshBasicMaterial({ map: skyT, toneMapped: false })); sky.rotation.y = Math.PI / 2; sky.position.set(x0 - T + .005, (wy0 + wy1) / 2, (wz0 + wz1) / 2); scene.add(sky);
  function drawSky(a, b, twig, stars) {
    const g = skyC.getContext('2d'), w = skyC.width, h = skyC.height, q = g.createLinearGradient(0, 0, 0, h); q.addColorStop(0, a); q.addColorStop(1, b); g.fillStyle = q; g.fillRect(0, 0, w, h);
    if (stars) { let s = 3; const r = () => (s = s * 16807 % 2147483647) / 2147483647; for (let i = 0; i < 60; i++) { g.fillStyle = `rgba(255,255,255,${r() * .8})`; g.fillRect(r() * w, r() * h * .8, 1.6, 1.6); } g.fillStyle = '#fff6df'; g.beginPath(); g.arc(560, 92, 26, 0, 7); g.fill(); }
    let s = 11; const r = () => (s = s * 16807 % 2147483647) / 2147483647; g.strokeStyle = twig; g.lineCap = 'round';
    const grow = (x, y, an, len, wd) => { if (wd < .7) return; const nx = x + Math.cos(an) * len, ny = y + Math.sin(an) * len; g.lineWidth = wd; g.beginPath(); g.moveTo(x, y); g.quadraticCurveTo((x + nx) / 2 + (r() - .5) * 14, (y + ny) / 2, nx, ny); g.stroke(); const n = r() > .55 ? 3 : 2; for (let i = 0; i < n; i++) grow(nx, ny, an + (r() - .5) * 1.15, len * (.7 + r() * .2), wd * .68); };
    grow(160, h + 10, -1.5, 110, 13); grow(660, h + 30, -1.8, 95, 10); skyT.needsUpdate = true;
  }

  // 日ざしは窓からだけ入れる：見えない天井・手前・右の壁で、ほかを止める
  const stop = new THREE.MeshBasicMaterial({ colorWrite: false, depthWrite: false });
  for (const [w, h, d, x, y, z] of [[7, .1, 6.4, 0, H + .05, 0], [7, 3, .1, 0, 1.5, z1 + .35]]) { const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), stop); m.position.set(x, y, z); m.castShadow = true; scene.add(m); }

  // 机まわり：窓ぎわ。キャラは窓を背にして、こちらを向いて座る
  const desk = new THREE.Group(); desk.position.set(-1.02, 0, -.28); scene.add(desk);
  box(.74, .035, 1.6, .012, walnut, 0, .725, 0, desk); for (const z of [-.7, .7]) { for (const x of [-.31, .31]) bar(V(x, 0, z), V(x * .92, .71, z), .013, black, desk); bar(V(-.3, .2, z), V(.3, .2, z), .008, black, desk); }
  const lap = new THREE.Group(); lap.position.set(.02, .744, 0); desk.add(lap); box(.24, .014, .35, .006, steel, 0, .007, 0, lap); box(.2, .002, .3, 0, black, -.012, .0152, 0, lap, { cast: false });
  const lid = new THREE.Group(); lid.position.set(.12, .014, 0); lid.rotation.z = -.3; lap.add(lid); box(.009, .23, .35, .004, steel, 0, .115, 0, lid);
  const screenM = new THREE.MeshBasicMaterial({ color: '#dfe8ff' }); const scr = new THREE.Mesh(new THREE.PlaneGeometry(.325, .205), screenM); scr.rotation.y = -Math.PI / 2; scr.position.set(-.0055, .117, 0); lid.add(scr);
  { const s = new THREE.Shape(); s.absarc(0, 0, .021, 0, 7); const m = new THREE.Mesh(new THREE.ShapeGeometry(s, 24), M('#f6f4ef', .4)); m.rotation.y = Math.PI / 2; m.position.set(.0052, .12, 0); lid.add(m); } // ふたの丸い印
  cyl(.036, .03, .08, M('#d2563f', .5, { clearcoat: .6 }), -.02, .783, .42, desk); { const t = add(new THREE.TorusGeometry(.022, .006, 10, 24), M('#d2563f', .5), -.02, .785, .465, desk, { r: [0, Math.PI / 2, 0] }); t.castShadow = false; }
  for (let i = 0; i < 4; i++) box(.2 - i * .008, .022, .15 - i * .006, .003, [M('#c9b592', .8), M('#28324a', .8), M('#e8e4db', .8), M('#8c3b2e', .8)][i], .1, .755 + i * .023, -.58, desk, { r: [0, i * .12 - .15, 0] });
  // 卓上のあかり
  const dl = new THREE.Group(); dl.position.set(-.16, .744, -.62); desk.add(dl); cyl(.06, .065, .014, black, 0, .007, 0, dl); bar(V(0, .01, 0), V(0, .4, 0), .006, brass, dl); bar(V(0, .4, 0), V(.12, .46, .12), .006, brass, dl); const shade = add(new THREE.CylinderGeometry(.03, .075, .09, 40, 1, true), M('#e9e5de', .6, { side: THREE.DoubleSide, emissive: new THREE.Color('#ffcf94'), emissiveIntensity: 0 }), .13, .43, .13, dl);
  const deskL = new THREE.PointLight('#ffc98a', 0, 2.4, 2); deskL.position.set(.13, .36, .13); dl.add(deskL);
  // いす
  const chair = new THREE.Group(); chair.position.set(-1.72, 0, -.28); scene.add(chair);
  box(.52, .09, .54, .045, leather, 0, .43, 0, chair); box(.075, .5, .5, .036, leather, -.27, .74, 0, chair, { r: [0, 0, .16] }); cyl(.022, .022, .26, steel, 0, .26, 0, chair);
  for (let i = 0; i < 5; i++) { const a = i * Math.PI * .4 + .3; bar(V(0, .13, 0), V(Math.cos(a) * .27, .07, Math.sin(a) * .27), .015, steel, chair); add(new THREE.SphereGeometry(.03, 16, 12), black, Math.cos(a) * .27, .032, Math.sin(a) * .27, chair); }
  for (const s of [-1, 1]) { box(.3, .03, .05, .014, leather, -.03, .66, s * .3, chair); bar(V(.06, .44, s * .27), V(.06, .65, s * .3), .009, steel, chair); }
  blob(1.1, 2, -1.02, -.28, .42); blob(1, 1, -1.72, -.28, .55);

  // 奥の壁：たな・レコード・絵
  const sb = new THREE.Group(); sb.position.set(-.45, 0, -1.93); scene.add(sb);
  box(1.75, .5, .44, .01, walnut, 0, .42, 0, sb); for (let i = 0; i < 3; i++) box(.565, .45, .012, .004, walnut, -.578 + i * .578, .42, .224, sb); for (let i = 0; i < 3; i++) cyl(.009, .009, .02, brass, -.36 + i * .578, .5, .238, sb, { r: [Math.PI / 2, 0, 0] });
  for (const x of [-.78, .78]) for (const z of [-.16, .16]) bar(V(x, 0, z), V(x * .97, .17, z), .012, black, sb); blob(2.3, 1, -.45, -1.85, .6);
  const rp = new THREE.Group(); rp.position.set(-.36, .67, 0); sb.add(rp); box(.46, .075, .35, .012, black, 0, .042, 0, rp); cyl(.148, .148, .012, steel, -.045, .088, 0, rp);
  const disc = new THREE.Group(); disc.position.set(-.045, .096, 0); rp.add(disc); cyl(.143, .143, .004, M('#0c0c0e', .28, { clearcoat: .6 }), 0, 0, 0, disc); cyl(.046, .046, .005, M('#e08a4a', .6), 0, .001, 0, disc); box(.02, .006, .05, 0, M('#fff4e2', .6), .018, .0015, 0, disc); for (const r of [.07, .095, .12]) add(new THREE.TorusGeometry(r, .0007, 4, 64), M('#2c2c31', .3), 0, .0024, 0, disc, { r: [Math.PI / 2, 0, 0], cast: false });
  cyl(.014, .014, .05, steel, .17, .105, -.12, rp); const tone = new THREE.Group(); tone.position.set(.17, .126, -.12); rp.add(tone); bar(V(0, 0, 0), V(-.02, -.004, .2), .004, steel, tone); box(.018, .012, .035, .002, black, -.022, -.01, .21, tone);
  for (let i = 0; i < 9; i++) box(.018, .24 + (i % 3) * .012, .2, .002, [M('#c84a37', .8), M('#e2d9c8', .8), M('#22314a', .8), M('#d99a3d', .8), M('#3d5a4a', .8)][i % 5], .32 + i * .022, .79 + (i % 3) * .006, 0, sb, { r: [0, 0, i === 8 ? -.16 : 0] });
  { const pts = [[0, 0], [.05, 0], [.062, .05], [.04, .12], [.02, .16], [.026, .19]].map(p => new THREE.Vector2(...p)); add(new THREE.LatheGeometry(pts, 40), M('#d9d3c8', .55, { side: THREE.DoubleSide }), .68, .67, .02, sb); for (let i = 0; i < 5; i++) { const a = i * 1.4, c = new THREE.CatmullRomCurve3([V(.68, .84, .02), V(.68 + Math.cos(a) * .04, 1.0, .02 + Math.sin(a) * .03), V(.68 + Math.cos(a) * .13, 1.14 + i * .03, .02 + Math.sin(a) * .07)]); add(new THREE.TubeGeometry(c, 16, .0035, 6), M('#4a3324', .9), 0, 0, 0, sb); for (let j = 0; j < 4; j++) { const p = c.getPoint(.45 + j * .18); add(new THREE.SphereGeometry(.013, 10, 8), M('#f4efe6', .9), p.x + .008, p.y, p.z, sb); } } }
  { const t = tex(700, 460, (g, w, h) => { g.fillStyle = '#ece6da'; g.fillRect(0, 0, w, h); g.fillStyle = '#d8553c'; g.beginPath(); g.arc(250, 190, 96, 0, 7); g.fill(); g.fillStyle = '#1d2230'; g.beginPath(); g.moveTo(0, h); g.lineTo(0, 330); g.bezierCurveTo(160, 240, 280, 380, 430, 300); g.bezierCurveTo(540, 240, 620, 300, w, 250); g.lineTo(w, h); g.fill(); g.strokeStyle = '#ece6da'; g.lineWidth = 3; for (let i = 0; i < 6; i++) { g.beginPath(); g.moveTo(0, 360 + i * 17); g.bezierCurveTo(160, 280 + i * 17, 280, 410 + i * 14, 430, 335 + i * 17); g.bezierCurveTo(540, 280 + i * 17, 620, 335 + i * 15, w, 290 + i * 17); g.stroke(); } });
    box(1.12, .76, .035, .006, black, -.45, 1.62, z0 + .025); add(new THREE.PlaneGeometry(1.05, .69), M('#ffffff', .75, { map: t }), -.45, 1.62, z0 + .044, scene, { cast: false }); }

  // ベッド
  const bed = new THREE.Group(); bed.position.set(1.72, 0, -1.05); scene.add(bed);
  box(1.5, .16, 2.16, .015, walnut, 0, .16, 0, bed); box(1.5, .62, .07, .02, walnut, 0, .5, -1.09, bed); box(1.38, .18, 2.0, .07, white, 0, .32, .01, bed); blob(2, 2.7, 1.72, -1.0, .6);
  const pil = shape((x, y, z) => { const s = v => Math.sign(v) * Math.abs(v) ** .6; return [s(x) * .3, y * .085, s(z) * .19]; }, 40, 24); for (const x of [-.34, .34]) add(pil, x < 0 ? M('#f0ece4', .95, { bumpMap: weaveT, bumpScale: .3 }) : M('#5b5d66', .95), x, .475, -.75, bed, { r: [.16, 0, 0] });
  const dg = new THREE.PlaneGeometry(1.62, 1.4, 72, 64); dg.rotateX(-Math.PI / 2); const flat = dg.attributes.position.array.slice(), duv = add(dg, M('#33353c', .92, { side: THREE.DoubleSide, bumpMap: weaveT, bumpScale: .4, sheen: .4, sheenColor: new THREE.Color('#8a8d99') }), 0, .42, .5, bed);
  function tuck(someone) { // だれか寝ていると、ふとんがふくらむ
    const p = dg.attributes.position; for (let i = 0; i < p.count; i++) { const x = flat[i * 3], z = flat[i * 3 + 2], ex = Math.max(0, Math.abs(x) - .66) / .15, ez = Math.max(0, z - .57) / .13, q = Math.abs(Math.sin((x + .81) * Math.PI / .324)) * Math.abs(Math.sin((z + .7) * Math.PI / .28)); let y = .022 + .075 * q ** .55 - .2 * Math.min(1, ex) ** 1.6 - .17 * Math.min(1, ez) ** 1.6; if (someone) y += .5 * someone * Math.exp(-(((x + .34) / .41) ** 4)) * (z < -.3 ? 1 : Math.exp(-(((z + .3) / .34) ** 2))); p.setXYZ(i, x * (1 - .05 * Math.min(1, ex)), y + Math.sin(x * 9 + z * 6) * .006, z); } p.needsUpdate = true; dg.computeVertexNormals();
  }

  // ソファ・ラグ・低い机
  const rugT = tex(512, 512, (g, w, h) => { g.fillStyle = '#26262b'; g.fillRect(0, 0, w, h); for (let i = 0; i < 14000; i++) { const v = 20 + rnd() * 50 | 0; g.fillStyle = `rgba(${v},${v},${v + 4},.5)`; g.fillRect(rnd() * w, rnd() * h, 2, 3); } g.strokeStyle = '#cbb98f'; g.lineWidth = 5; g.beginPath(); g.arc(150, 360, 210, 0, 7); g.moveTo(512, 90); g.arc(400, 90, 112, 0, 7); g.stroke(); });
  box(2.5, .016, 1.75, .006, M('#ffffff', 1, { map: rugT, env: .5 }), .95, .009, 1.2);
  const sofa = new THREE.Group(); sofa.position.set(.95, 0, .78); scene.add(sofa);
  box(1.72, .13, .74, .03, leather, 0, .24, 0, sofa); for (const x of [-.39, .39]) { box(.77, .14, .68, .05, leather, x, .365, .02, sofa); box(.77, .4, .16, .06, leather, x, .59, -.27, sofa, { r: [-.17, 0, 0] }); } for (const s of [-1, 1]) box(.11, .4, .74, .04, leather, s * .84, .4, 0, sofa); for (const x of [-.8, .8]) for (const z of [-.32, .32]) bar(V(x, 0, z), V(x, .18, z), .012, steel, sofa);
  add(pil, M('#c96a45', .95, { bumpMap: weaveT, bumpScale: .4 }), .56, .6, -.08, sofa, { r: [1.25, 0, .12] }).scale.set(.72, 1, .95); blob(2.3, 1.3, .95, .8, .6, .02);
  const tb = new THREE.Group(); tb.position.set(1.22, 0, 1.74); scene.add(tb); cyl(.36, .36, .022, walnut, 0, .32, 0, tb); for (let i = 0; i < 3; i++) { const a = i * 2.094 + .5; bar(V(Math.cos(a) * .26, .02, Math.sin(a) * .26), V(Math.cos(a) * .17, .31, Math.sin(a) * .17), .011, black, tb); } blob(.95, .95, 1.22, 1.74, .5, .021);
  box(.24, .02, .17, .003, M('#28324a', .8), -.1, .342, .04, tb, { r: [0, .4, 0] }); box(.2, .016, .15, .003, M('#d99a3d', .8), -.1, .36, .04, tb, { r: [0, .1, 0] }); cyl(.034, .028, .075, white, .15, .37, -.02, tb); cyl(.029, .029, .002, M('#3a2015', .3), .15, .401, -.02, tb, { cast: false });
  // 丸いフロアランプ
  const lampX = 2.2, lampZ = .5; cyl(.13, .13, .018, black, lampX, .012, lampZ); bar(V(lampX, .02, lampZ), V(lampX, 1.12, lampZ), .009, black); const globeM = new THREE.MeshStandardMaterial({ color: '#fff3e0', emissive: '#ffd9a6', emissiveIntensity: .35, roughness: .5 }); const globe = add(new THREE.SphereGeometry(.15, 40, 30), globeM, lampX, 1.25, lampZ, scene, { cast: false });
  const lampL = new THREE.PointLight('#ffd3a6', 0, 7, 1.6); lampL.position.set(lampX, 1.25, lampZ); lampL.castShadow = true; lampL.shadow.mapSize.set(512, 512); lampL.shadow.bias = -.004; lampL.shadow.radius = 5; lampL.shadow.camera.near = .2; scene.add(lampL);
  // 窓ぎわの木
  const pot = new THREE.Group(); pot.position.set(-2.12, 0, 1.55); scene.add(pot); cyl(.2, .155, .33, M('#d9d3c8', .8, { bumpMap: weaveT, bumpScale: .2 }), 0, .165, 0, pot); cyl(.18, .18, .01, M('#2a1c14', 1), 0, .33, 0, pot); blob(.8, .8, -2.12, 1.55, .6);
  { const leafG = shape((x, y, z) => [x * .036 * (1 - y * .35), y * .1, z * .006 + (y * y) * .018], 14, 10), leafM = M('#ffffff', .5, { env: .7, side: THREE.DoubleSide }), all = [], bark = M('#5a4433', .9);
    for (let i = 0; i < 9; i++) { const a = i * 2.4, sp = .16 + rnd() * .3, h = 1.0 + rnd() * .75, c = new THREE.CatmullRomCurve3([V(0, .32, 0), V(Math.cos(a) * sp * .3, .32 + h * .5, Math.sin(a) * sp * .3), V(Math.cos(a) * sp, .32 + h, Math.sin(a) * sp)]); add(new THREE.TubeGeometry(c, 14, .009, 7), bark, 0, 0, 0, pot); for (let j = 0; j < 17; j++) { const t = .34 + j * .04, p = c.getPoint(Math.min(1, t)), b = a + j * 2.4; all.push([p.clone().add(V(Math.cos(b) * .055, .025, Math.sin(b) * .055)), b]); } }
    const im = new THREE.InstancedMesh(leafG, leafM, all.length), o = new THREE.Object3D(), c = new THREE.Color(); all.forEach(([p, b], i) => { o.position.copy(p); o.rotation.set(0, -b, -1.1 - rnd() * .5, 'YXZ'); o.scale.setScalar(.75 + rnd() * .5); o.updateMatrix(); im.setMatrixAt(i, o.matrix); im.setColorAt(i, c.set('#4c6b48').offsetHSL((rnd() - .5) * .03, 0, (rnd() - .5) * .1)); }); im.castShadow = im.receiveShadow = true; pot.add(im); }

  // 光
  const sun = new THREE.DirectionalLight('#fff', 0); sun.castShadow = true; sun.shadow.mapSize.set(2048, 2048); sun.shadow.bias = -.0012; sun.shadow.normalBias = .004; sun.shadow.radius = 3; sun.shadow.autoUpdate = lampL.shadow.autoUpdate = false; Object.assign(sun.shadow.camera, { left: -4.4, right: 4.4, top: 4.4, bottom: -4.4, near: 1, far: 18 }); sun.target.position.set(0, .4, 0); scene.add(sun, sun.target);
  const hemi = new THREE.HemisphereLight('#fff', '#777', 0), front = new THREE.DirectionalLight('#fff', 0); front.position.set(5, 6, 7); scene.add(hemi, front);
  const LIGHT = {
    day: { sun: ['#fff0d8', 5.2, [-7, 5.2, 1.7]], hemi: ['#eef2fa', '#8f8a84', .85], front: .42, env: .62, lamp: 0, desk: 0, globe: .28, sky: ['#cfe0ee', '#f4f3ee', '#5c5049', 0], exp: 1.02, scr: '#dfe8ff' },
    dusk: { sun: ['#ff9a55', 4.6, [-7, 2.9, 2.0]], hemi: ['#d9b9c4', '#5d4a48', .6], front: .2, env: .38, lamp: 3.2, desk: .8, globe: 1.6, sky: ['#5b5f8f', '#ffb27d', '#2c2229', 0], exp: 1.02, scr: '#cddaff' },
    night: { sun: ['#9db4ea', 1.5, [-7, 5.4, 1.4]], hemi: ['#5c6a94', '#2c2a33', .75], front: .22, env: .24, lamp: 3.4, desk: 1.2, globe: 1.7, sky: ['#0d1530', '#25325a', '#070a16', 1], exp: 1.06, scr: '#9db4ff' },
  };
  // 雨・雪：窓と空のあいだで、すきまのある模様を流す
  const fallT = [0, 1].map(snow => { const t = tex(256, 256, (g, w, h) => { let s = 5; const r = () => (s = s * 16807 % 2147483647) / 2147483647; for (let i = 0; i < (snow ? 46 : 60); i++) { const x = r() * w, y = r() * h; for (const d of [-h, 0]) { g.fillStyle = `rgba(255,255,255,${.35 + r() * .5})`; if (snow) { g.beginPath(); g.arc(x, y + d, 1.2 + (i % 3) * .8, 0, 7); g.fill(); } else g.fillRect(x, y + d, 1.1, 16 + (i % 4) * 7); } } }, 3, 1.7); return t; });
  const fall = new THREE.Mesh(new THREE.PlaneGeometry(wz1 - wz0, wy1 - wy0), new THREE.MeshBasicMaterial({ transparent: true, opacity: .95, depthWrite: false })); fall.rotation.y = Math.PI / 2; fall.position.set(x0 - T + .02, (wy0 + wy1) / 2, (wz0 + wz1) / 2); fall.visible = false; scene.add(fall);
  let wx = ''; // '' 晴れ／cloud／rain／snow
  function light(k, asleep) {
    const L = LIGHT[k], dim = asleep ? .3 : 1; sun.color.set(L.sun[0]); sun.intensity = L.sun[1]; sun.position.set(...L.sun[2]); hemi.color.set(L.hemi[0]); hemi.groundColor.set(L.hemi[1]); hemi.intensity = L.hemi[2]; front.intensity = L.front; lampL.intensity = L.lamp * dim; deskL.intensity = L.desk * dim; shade.material.emissiveIntensity = L.desk * .5 * dim; globeM.emissiveIntensity = L.globe * (asleep ? .3 : 1); renderer.toneMappingExposure = L.exp; screenM.color.set(asleep ? '#05060a' : L.scr);
    for (const m of mats) m.envMapIntensity = L.env * m.userData.env; const gray = wx && k !== 'night'; drawSky(gray ? (k === 'day' ? '#a9b2bb' : '#6d6c7c') : L.sky[0], gray ? (k === 'day' ? '#dcdfe0' : '#c9a596') : L.sky[1], L.sky[2], L.sky[3] && !wx);
    if (wx) { sun.intensity *= .22; hemi.intensity *= 1.15; } fall.visible = wx === 'rain' || wx === 'snow'; if (fall.visible) { fall.material.map = fallT[wx === 'snow' ? 1 : 0]; fall.material.needsUpdate = true; }
  }

  /* ---- キャラとしぐさ ---- */
  const book = new THREE.Group(); { const c = M('#d8553c', .7); for (const s of [-1, 1]) { const p = new THREE.Group(); p.rotation.y = s * -.32; book.add(p); box(.145, .2, .008, .002, c, s * .073, 0, 0, p); box(.135, .188, .012, .002, paper, s * .07, 0, -.009, p); } }
  let who, state = 'work', key = 'sumi';
  const can = new THREE.Group(); { const c = M('#c96a45', .45, { clearcoat: .4 }); cyl(.05, .058, .1, c, 0, 0, 0, can); bar(V(0, -.02, .045), V(0, .06, .16), .008, c, can); add(new THREE.TorusGeometry(.045, .006, 8, 24), c, 0, .03, -.05, can, { r: [0, Math.PI / 2, 0] }); } // じょうろ
  const pack = new THREE.Group(); { const c = M('#c96a45', .8, { bumpMap: weaveT, bumpScale: .3 }), d = M('#7d3f29', .8), R = y => bodyR((y - .47) / .47) * Math.sqrt(Math.max(0, 1 - ((y - .47) / .47) ** 2)) + .04; box(.34, .4, .17, .06, c, 0, .52, -.43, pack); box(.24, .17, .06, .025, d, 0, .43, -.525, pack); box(.1, .018, .018, .006, d, 0, .74, -.41, pack);
    for (const g of [-1, 1]) { const q = [[152, .7], [120, .82], [82, .85], [48, .78], [38, .62], [58, .45], [100, .36], [150, .34]].map(([a, y]) => { const t = a * Math.PI / 180; return V(g * Math.sin(t) * R(y), y, Math.cos(t) * R(y) * .95); }); add(new THREE.TubeGeometry(new THREE.CatmullRomCurve3(q), 48, .02, 8), d, 0, 0, 0, pack); } } // リュック
  const PLACE = { work: [V(-1.68, .47, -.28), Math.PI / 2], read: [V(.62, .43, .84), .12], music: [V(.02, 0, -1.22), .2], sleep: [V(1.38, .6, -.8), 0], window: [V(-1.95, 0, .74), -.72], plant: [V(-1.52, 0, 1.18), -1.0], stretch: [V(-1.05, 0, 1.12), .45], leave: [V(-.95, 0, 1.12), .85] };
  const WIDE = { all: 1, timer: 1 }, VIEW = { timer: [V(-.62, .6, .3), 11.4, .66, .4], work: [V(-1.32, .9, -.24), 5.1, 1.02, .34], read: [V(.75, .74, .7), 5.4, .3, .36], music: [V(-.3, .82, -1.4), 5.6, .26, .44], sleep: [V(1.52, .7, -1.12), 5.2, .3, 1.02], window: [V(-1.8, .86, .5), 5.8, .66, .27], plant: [V(-1.72, .7, 1.3), 5.2, .5, .36], stretch: [V(-1.0, .72, 1.0), 6, .4, .3], leave: [V(-.95, .66, 1.0), 5.7, .25, .3], walk: [V(0, .6, 0), 6.6, .6, .46], all: [V(-.02, .72, -.05), 20.5, .74, .52] };
  // 家具をよけて歩く道。AT：その場所へ行くとき、最後に立つところ
  const NODE = { D: [-1.75, .5], W: [-1.95, .74], Q: [-1.55, .98], P: [-1.52, 1.18], C: [-1, 1], B: [-.42, 1], N: [-.28, .45], A: [.2, -.4], M: [.02, -1.22], E: [.52, -.75], S: [-.2, 1.34], F: [.62, 1.36] };
  const WAY = ['DW', 'DQ', 'WQ', 'QP', 'QC', 'PC', 'CB', 'BN', 'NA', 'AM', 'AE', 'ME', 'BS', 'SF'], AT = { work: 'D', read: 'F', music: 'M', sleep: 'E', window: 'W', plant: 'P', stretch: 'C', leave: 'C' };
  function route(a, b) { const seen = { [a]: [a] }, q = [a]; while (q.length) { const n = q.shift(); if (n === b) return seen[n]; for (const w of WAY) { const m = w[0] === n ? w[1] : w[1] === n ? w[0] : ''; if (m && !seen[m]) { seen[m] = [...seen[n], m]; q.push(m); } } } return [b]; }
  const standBlob = blob(.9, .9, 0, 0, .6, .006), Y = V(0, 1, 0);
  const rest = k => { const [p, ry] = PLACE[k]; return { p: p.clone(), q: k === 'sleep' ? new THREE.Quaternion().setFromEuler(new THREE.Euler(-Math.PI / 2 + .12, 0, 0)) : new THREE.Quaternion().setFromAxisAngle(Y, ry) }; };
  function limbs(k) { // うで・足・持ちもの
    book.removeFromParent(); can.removeFromParent(); if (!(k === 'walk' && trip && trip.to === 'leave' && pack.parent)) pack.removeFromParent();
    const low = k === 'work' || k === 'read' || k === 'plant';
    who.arms.forEach((a, i) => { const s = i ? 1 : -1; a.rotation.set(0, 0, s * .2); a.position.set(s * .33, .54, .03); if (low) a.position.set(s * .28, .43, .16); }); who.feet.forEach((f, i) => { const s = i ? 1 : -1; f.position.set(s * .15, .05, .09); f.rotation.set(0, 0, 0); f.visible = k !== 'sleep'; });
    if (k === 'work') { who.arms.forEach((a, i) => a.rotation.set(-1.35, 0, (i ? -1 : 1) * .3)); who.feet.forEach(f => { f.position.z = .32; f.position.y = .07; }); }
    if (k === 'read') { who.arms.forEach((a, i) => a.rotation.set(-1.35, 0, (i ? -1 : 1) * .45)); who.feet.forEach((f, i) => { f.position.set((i ? 1 : -1) * .16, .08, .36); f.rotation.x = -1.0; }); book.position.set(0, .44, .47); book.rotation.set(.45, 0, 0); who.body.add(book); }
    if (k === 'plant') { who.arms.forEach((a, i) => a.rotation.set(-1.35, 0, (i ? -1 : 1) * .5)); can.position.set(0, .47, .46); who.body.add(can); }
    if (k === 'leave') who.body.add(pack);
    who.body.rotation.set(0, 0, 0);
  }
  function put() { const r = rest(state); who.root.position.copy(r.p); who.root.quaternion.copy(r.q); limbs(state); tuck(state === 'sleep' ? 1 : 0); }

  /* ---- 移る：立つ → 歩く → 座る（寝る） ---- */
  let trip = null, mix = null, arrive = null, stepT = 0;
  const parts = () => [...who.arms, ...who.feet], keep = () => { mix = { t: 0, of: parts().map(o => [o.position.clone(), o.quaternion.clone()]) }; };
  const leap = (p, q, h, d, o = {}) => ({ p0: who.root.position.clone(), q0: who.root.quaternion.clone(), p, q, h, d, t: 0, ...o });
  function go(k) {
    if (k === state && !trip) return; if (trip) { trip.next = k; return; }
    const path = route(AT[state], AT[k]).map(n => V(NODE[n][0], 0, NODE[n][1])), a = path.length > 1 ? path[1].clone().sub(path[0]) : V(0, 0, 1), up = state === 'sleep', high = who.root.position.y > .1;
    trip = { from: state, to: k, path, i: 0, hop: high ? leap(path[0].clone(), new THREE.Quaternion().setFromAxisAngle(Y, Math.atan2(a.x, a.z)), .16, up ? 1.1 : .6, { duvet: up ? [1, 0] : null }) : null, sat: false };
    keep(); limbs('walk'); if (k === 'leave') who.body.add(pack); if (up) light(hour, false); if (!WIDE[shown]) view('walk'); api.moving && api.moving(k);
  }
  const ease = t => t * t * (3 - 2 * t), qa = new THREE.Quaternion(), dir = V(0, 0, 0);
  function walk(dt) {
    if (mix && (mix.t += dt / .35) >= 1) mix = null; if (!trip) return; const r = who.root;
    if (trip.hop) {
      const h = trip.hop; h.t = Math.min(1, h.t + dt / h.d); const e = ease(h.t); r.position.lerpVectors(h.p0, h.p, e); r.position.y += Math.sin(Math.PI * h.t) * h.h; r.quaternion.slerpQuaternions(h.q0, h.q, e); if (h.duvet) tuck(h.duvet[0] + (h.duvet[1] - h.duvet[0]) * e);
      if (h.t < 1) return; trip.hop = null; if (!trip.sat) return;
      const n = trip.next; state = trip.to; trip = null; keep(); limbs(state); if (state === 'sleep') light(hour, true); if (!WIDE[shown]) view(state); arrive && arrive(state); if (n && n !== state) go(n); return;
    }
    const to = trip.path[trip.i]; if (!to) { trip.sat = true; const k = trip.to, s = rest(k), bedtime = k === 'sleep'; trip.hop = leap(s.p, s.q, s.p.y ? .2 : 0, bedtime ? 1.2 : .55, { duvet: bedtime ? [0, 1] : null }); return; }
    dir.copy(to).sub(r.position).setY(0); const d = dir.length(), v = Math.min(d, dt * .62); if (d < .03) { trip.i++; return; }
    qa.setFromAxisAngle(Y, Math.atan2(dir.x, dir.z)); const off = r.quaternion.angleTo(qa); r.quaternion.rotateTowards(qa, dt * 5); r.position.addScaledVector(dir.normalize(), v * Math.max(.15, 1 - off)); r.position.y = 0; stepT += dt * 9.5;
  }
  function wear(k) { key = k; if (who) { who.root.removeFromParent(); who.root.traverse(o => { if (o.geometry) o.geometry.dispose(); }); } const env = mats.length ? mats[0].envMapIntensity / mats[0].userData.env : 1; who = creature(k); for (const m of mats) if (m.envMapIntensity === 1) m.envMapIntensity = env * m.userData.env; scene.add(who.root); put(); }
  wear(key);

  /* ---- カメラ：指で回す・ひろげる。場面が変わると、ゆっくり寄る ---- */
  const now = { t: V(0, .7, 0), d: 12, a: .72, e: .5 }, to = { t: V(0, .7, 0), d: 12, a: .72, e: .5 }; let fast = 0, touched = -1e9, shown = 'work';
  function view(k, jump) { const [t, d, a, e] = VIEW[k], p = Math.max(1, .66 / cam.aspect), mine = !jump && performance.now() - touched < 20000 && (k === 'all') === (shown === 'all'); shown = k; to.t = t.clone(); if (!mine) { to.d = d * p; to.a = a; to.e = e; } fast = 0; // さわった直後は、向きと寄り方を変えない
    if (jump) { now.t.copy(to.t); now.d = to.d; now.a = to.a; now.e = to.e; } }
  const lim = (v, a, b) => Math.min(b, Math.max(a, v)), fingers = new Map(); let pinch = 0, moved = 0;
  canvas.addEventListener('pointerdown', e => { canvas.setPointerCapture(e.pointerId); fingers.set(e.pointerId, [e.clientX, e.clientY]); if (fingers.size === 1) moved = 0; pinch = 0; });
  canvas.addEventListener('pointermove', e => {
    const f = fingers.get(e.pointerId); if (!f) return; const dx = e.clientX - f[0], dy = e.clientY - f[1]; fingers.set(e.pointerId, [e.clientX, e.clientY]); fast = 1; touched = performance.now(); moved += Math.abs(dx) + Math.abs(dy);
    if (fingers.size === 1) { to.a = lim(to.a - dx * .006, -.12, 1.42); to.e = lim(to.e + dy * .005, .06, 1.25); } else { const [p, q] = [...fingers.values()], d = Math.hypot(p[0] - q[0], p[1] - q[1]); if (pinch) to.d = lim(to.d * pinch / d, 2, 24); pinch = d; }
  });
  // 部屋の物：押すと開くもの（'' は、うしろの物をかくすだけ）
  const THING = [['music', -1.08, .66, -2.15, -.54, .97, -1.72], ['diary', -.2, .66, -2.1, .16, 1.05, -1.72], ['yoi', -1.18, .75, -.5, -.8, 1.02, -.06], ['', -1.4, .1, -1.08, -.65, .76, .52], ['weather', x0 - .2, wy0, wz0, x0, wy1, wz1], ['hb', -2.5, 0, 1.2, -1.76, 2.05, 1.92], ['alarm', .97, 0, -2.15, 2.47, .78, .05], ['nagi', .86, .26, 1.38, 1.58, .42, 2.1], ['', .04, 0, .42, 1.86, .76, 1.18], ['', -1.33, 0, -2.16, .43, .66, -1.7]].map(([k, ...n]) => ({ k, b: new THREE.Box3(V(...n.slice(0, 3)), V(...n.slice(3))) }));
  const ray = new THREE.Raycaster(); let onTap = null;
  const up = e => { const f = fingers.get(e.pointerId); fingers.delete(e.pointerId); pinch = 0; if (f && e.type === 'pointerup' && moved < 8 && !fingers.size) { const r = canvas.getBoundingClientRect(); ray.setFromCamera(new THREE.Vector2((e.clientX - r.left) / r.width * 2 - 1, 1 - (e.clientY - r.top) / r.height * 2), cam); const c = who.root.localToWorld(V(0, .47, 0)); let k = null, near = ray.ray.distanceToPoint(c) < .42 ? (k = 'sumi', c.distanceTo(cam.position) - .3) : 1e9;
    for (const o of THING) { const h = ray.ray.intersectBox(o.b, V(0, 0, 0)), d = h ? h.distanceTo(cam.position) : 1e9; if (d < near) { near = d; k = o.k || null; } } if (k === 'sumi') hop = performance.now(); onTap && onTap(k); } };
  canvas.addEventListener('pointerup', up); canvas.addEventListener('pointercancel', up); canvas.addEventListener('wheel', e => { e.preventDefault(); to.d = lim(to.d * (1 + e.deltaY * .001), 2, 24); fast = 1; }, { passive: false });

  let hop = -1e9, blink = 0, still = false, idle = false, lazy = false;
  function pose(ms) {
    const t = ms / 1000, b = who.body, act = trip ? 'walk' : state, nap = act === 'sleep', br = Math.sin(t * (nap ? 1.1 : 1.9)) * (nap ? .018 : .011); b.scale.set(1 - br * .5, 1 + br, 1 - br * .5); who.fur.userData.u.uT.value = t;
    if (act === 'work') { const on = !idle && Math.sin(t * .55) > -.55; who.arms.forEach((a, i) => { a.rotation.x = -1.35 + (on ? Math.max(0, Math.sin(t * 13 + i * 2.4)) * .11 : 0); }); b.rotation.set(idle ? -.04 : .05 + Math.sin(t * .5) * .02, (idle ? .3 : 0) + Math.sin(t * .37) * .09, Math.sin(t * .8) * .018); }
    if (act === 'read') { b.rotation.set(.07, Math.sin(t * .4) * .07, Math.sin(t * .6) * .02); }
    if (act === 'music') { const w = Math.sin(t * 3.1); b.rotation.z = w * .075; b.position.y = Math.abs(w) * .012; who.arms.forEach((a, i) => { a.rotation.z = (i ? 1 : -1) * (.32 + .16 * Math.abs(w)); a.rotation.x = w * .3 * (i ? 1 : -1); }); who.feet[0].position.y = .05 + Math.max(0, w) * .035; who.feet[1].position.y = .05 + Math.max(0, -w) * .035; } else b.position.y = 0;
    if (act === 'window') b.rotation.set(Math.sin(t * .5) * .02, Math.sin(t * .33) * .22, Math.sin(t * .7) * .025);
    if (act === 'stretch') { const w = Math.sin(t * 1.15); b.rotation.set(0, Math.sin(t * .4) * .12, w * .17); who.arms.forEach((a, i) => { const g = i ? 1 : -1; a.rotation.set(0, 0, g * (2.35 + .2 * Math.sin(t * 2.3)) + w * .12); }); }
    if (act === 'leave') { const f = Math.max(0, Math.sin(t * 7)) * (Math.sin(t * .9) > -.2 ? 1 : 0); b.rotation.set(0, Math.sin(t * .8) * .38, Math.sin(t * 1.7) * .03); who.feet[1].position.y = .05 + f * .035; who.feet[1].rotation.x = -f * .3; who.arms.forEach((a, i) => a.rotation.set(-.5, 0, (i ? 1 : -1) * .12)); }
    if (act === 'plant') { b.rotation.set(.08, Math.sin(t * .6) * .14, 0); can.rotation.x = .35 + Math.sin(t * .9) * .25; }
    if (act === 'walk') { const w = Math.sin(stepT), c = Math.cos(stepT); if (trip.hop) b.rotation.set(0, 0, 0); else { b.rotation.set(.05, w * .06, c * .075); b.position.y = Math.abs(w) * .022; who.feet.forEach((f, i) => { const g = i ? 1 : -1; f.position.set(g * .15, .05 + Math.max(0, c * g) * .07, .09 + w * g * .11); }); who.arms.forEach((a, i) => { const g = i ? 1 : -1; a.rotation.set(-w * g * .5, 0, g * .26); }); } }
    disc.rotation.y = nap ? 0 : -t * 3.4; tone.rotation.y = nap ? .55 : .05;
    const h = (ms - hop) / 1000; if (h < .9 && !nap) { b.position.y += Math.abs(Math.sin(h * Math.PI / .45)) * .1 * (1 - h / .9); who.arms.forEach((a, i) => a.rotation.z = (i ? 1 : -1) * (.2 + 1.6 * Math.sin(Math.min(1, h / .9) * Math.PI))); }
    if (ms > blink + 160) blink = ms + 1800 + Math.random() * 3400; const shut = nap ? .09 : ms > blink ? Math.max(.1, Math.abs((ms - blink) / 80 - 1)) : 1; for (const e of who.eyes) if (e.userData.glint) e.visible = shut > .6; else { e.scale.y = .032 * shut; e.scale.x = nap ? .03 : .021; }
    if (mix) { const k = ease(mix.t); parts().forEach((o, n) => { o.position.lerpVectors(mix.of[n][0], o.position.clone(), k); o.quaternion.copy(qa.copy(mix.of[n][1]).slerp(o.quaternion, k)); }); }
    standBlob.visible = who.root.position.y < .3; standBlob.position.set(who.root.position.x, .024, who.root.position.z); if (fall.visible) { const m = fall.material.map; m.offset.y = wx === 'snow' ? t * .06 : t * 1.5; m.offset.x = wx === 'snow' ? Math.sin(t * .4) * .03 : 0; }
  }
  let last = 0, tick = 0; const cut = 1000 / 34;
  function frame(ms, step) {
    walk(step); if (trip && !WIDE[shown]) to.t.set(who.root.position.x, .6, who.root.position.z); const k = 1 - Math.exp(-step * (fast ? 14 : 2.6)); now.t.lerp(to.t, 1 - Math.exp(-step * 2.6)); for (const n of 'dae') now[n] += (to[n] - now[n]) * k;
    cam.position.set(now.t.x + Math.sin(now.a) * Math.cos(now.e) * now.d, now.t.y + Math.sin(now.e) * now.d, now.t.z + Math.cos(now.a) * Math.cos(now.e) * now.d); cam.lookAt(now.t); pose(ms); api.hook && api.hook(ms); tick++; if (tick % (lazy && !trip ? 12 : 2) === 0 || still) sun.shadow.needsUpdate = true; if (lampL.intensity && (tick % (lazy && !trip ? 24 : 5) === 0 || still)) lampL.shadow.needsUpdate = true; renderer.render(scene, cam); // 影は間引いて描く
  }
  let on = false, slow = 0, res = 2;
  function loop(ms) {
    if (!on || still) return; requestAnimationFrame(loop); if (document.hidden || ms - last < (lazy && !trip ? 82 : cut)) return; const gap = ms - last, s = Math.min(.1, gap / 1000); last = ms; frame(ms, s);
    slow = !lazy && gap < 1000 && gap > 45 ? slow + 1 : Math.max(0, slow - 1); if (slow > 25 && res > 1.1) { res -= .35; slow = 0; size(); } // 追いつかない iPhone では、細かさを少し落とす
  }
  let was = '', side = 0;
  function size() { const r = canvas.parentElement.getBoundingClientRect(), n = [r.width, r.height, res, side].join(); if (n === was || !r.width || !r.height) return; was = n; renderer.setPixelRatio(Math.min(devicePixelRatio, res)); renderer.setSize(r.width, r.height, false); cam.aspect = r.width / r.height; if (side) cam.setViewOffset(r.width, r.height, -r.width * side, 0, r.width, r.height); else cam.clearViewOffset(); cam.updateProjectionMatrix(); }
  let hour = 'day';
  const api = { scene, sun, V, brass, walnut, cyl, hook: null,
    /** その場に置く（はじめて開いたとき） */
    set(s, h) { trip = mix = null; state = s; hour = h; put(); light(h, s === 'sleep'); },
    /** 外の明るさと天気 */
    sky(h, w) { if (h === hour && w === wx) return; hour = h; wx = w; light(h, state === 'sleep' && !trip); },
    /** 歩いて行く */
    go, get at() { return trip ? 'walk' : state; }, get shown() { return shown; }, view, wear(k) { wear(k); light(hour, state === 'sleep'); },
    set tap(f) { onTap = f; }, set arrive(f) { arrive = f; }, moving: null,
    run(v) { if (v === on) return; on = v; last = 0; if (v) requestAnimationFrame(loop); },
    /** 手を止めているか（タイマーの一時停止）・よろこぶ */
    set idle(v) { idle = v; }, cheer() { hop = performance.now(); },
    /** 置き時計：動きをへらし、すみを右へよせる（0〜1） */
    clock(v) { lazy = !!v; side = v; size(); },
    /** 押せる物の、画面の中の場所 */
    spots() { const w = canvas.clientWidth, h = canvas.clientHeight; return THING.filter(o => o.k).map(o => { const m = o.b.getCenter(V(0, 0, 0)); if (o.k !== 'weather') m.y = Math.min(o.b.max.y, 1.3); const v = m.project(cam); return { k: o.k, x: (v.x + 1) / 2 * w, y: (1 - v.y) / 2 * h, on: v.z < 1 && Math.abs(v.x) < 1.02 && Math.abs(v.y) < 1.02 }; }); },
    /** たしかめ用：時間を進めて、1枚だけ描く */
    skip(sec) { for (let t = 0; t < sec; t += .033) walk(.033); }, shot(ms) { still = true; if (trip && !WIDE[shown]) to.t.set(who.root.position.x, .6, who.root.position.z); Object.assign(now, { d: to.d, a: to.a, e: to.e }); now.t.copy(to.t); frame(ms, 0); }, info: () => renderer.info.render,
  };
  new ResizeObserver(size).observe(canvas.parentElement); size();
  return api;
}
