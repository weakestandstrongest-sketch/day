// 3Dに出す、ほかの車・人・自転車。どの車種でもない、灰色のなめらかな形
import * as THREE from 'three';
const lerp = (a, b, t) => a + (b - a) * t, PI = Math.PI;
export function makeOthers(scene) {
  const pool = [[], [], [], [], [], []], col = { body: ['#8d939b', '#c9ced4'], glass: ['#23272d', '#6f7780'], dark: ['#15171a', '#4b5057'], man: ['#e9e4dd', '#8f7466'], red: ['#c23a2c', '#c9402f'] }; let day = 0;
  const M = () => { const m = {}; for (const k in col) m[k] = k === 'red' ? new THREE.MeshBasicMaterial({ transparent: true, toneMapped: false }) : new THREE.MeshStandardMaterial({ roughness: k === 'glass' ? .18 : .62, metalness: k === 'glass' ? .3 : .05, transparent: true, envMapIntensity: .8 }); return m; };
  // 横から見た形（前が +）を、幅のぶん押し出して角を丸める
  const slab = (pts, w, r = .1) => { const s = new THREE.Shape(); s.moveTo(...pts[0]); for (const p of pts.slice(1)) p.length === 2 ? s.lineTo(...p) : s.quadraticCurveTo(...p); s.closePath(); const g = new THREE.ExtrudeGeometry(s, { depth: w - r * 2, bevelEnabled: true, bevelThickness: r, bevelSize: r, bevelOffset: -r, bevelSegments: 4, curveSegments: 10 }); g.translate(0, 0, -(w - r * 2) / 2); g.rotateY(-PI / 2); return g; };
  const wheel = (r, w) => new THREE.CylinderGeometry(r, r, w, 22).rotateZ(PI / 2), at = (g, x, y, z) => g.clone().translate(x, y, z), four = (r, w, x, z) => [-1, 1].flatMap(a => [-1, 1].map(b => at(wheel(r, w), a * x, r, b * z)));
  const boxy = (l, h, y, r) => [[-l + r, y], [l - r, y], [l, y, l, y + r], [l, y + h - r], [l, y + h, l - r, y + h], [-l + r, y + h], [-l, y + h, -l, y + h - r], [-l, y + r], [-l, y, -l + r, y]], red = (x, y, z, w, h) => [-1, 1].map(a => new THREE.BoxGeometry(w, h, .04).translate(a * x, y, z));
  const ball = (r, x, y, z, sy = 1) => new THREE.SphereGeometry(r, 18, 14).scale(1, sy, 1).translate(x, y, z), rod = (a, b, r) => { const p = new THREE.Vector3(...a), q = new THREE.Vector3(...b), d = q.clone().sub(p), g = new THREE.CapsuleGeometry(r, d.length(), 5, 12); g.applyQuaternion(new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), d.normalize())); return g.translate((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2); };
  const ring = (r, y, z) => new THREE.TorusGeometry(r, .028, 8, 26).rotateY(PI / 2).translate(0, y, z);
  const rider = (y, z, h) => [['man', ball(.115, 0, y + .72, z + .2, 1.15)], ['man', rod([0, y + .08, z - .06], [0, y + .46, z + .12], .15)], ['man', rod([.17, y + .44, z + .14], [.2, h, z + .5], .045)], ['man', rod([-.17, y + .44, z + .14], [-.2, h, z + .5], .045)], ['man', rod([.09, y, z], [.1, y - .36, z + .3], .065)], ['man', rod([-.09, y, z], [-.1, y - .2, z + .36], .065)], ['man', rod([.1, y - .36, z + .3], [.1, y - .74, z + .14], .05)], ['man', rod([-.1, y - .2, z + .36], [-.1, y - .56, z + .24], .05)]];
  const MADE = [
    () => [['man', ball(.115, 0, 1.55, 0, 1.18)], ['man', rod([0, .98, 0], [0, 1.27, 0], .165)], ['man', rod([.24, 1.3, 0], [.27, .86, .04], .045)], ['man', rod([-.24, 1.3, 0], [-.27, .86, -.04], .045)], ['legL', rod([.09, .84, 0], [.09, .08, 0], .066)], ['legR', rod([-.09, .84, 0], [-.09, .08, 0], .066)]],
    () => [['dark', ring(.32, .34, .52)], ['dark', ring(.32, .34, -.52)], ['body', rod([0, .34, -.52], [0, .8, -.18], .022)], ['body', rod([0, .34, .52], [0, .95, .38], .022)], ['body', rod([0, .3, 0], [0, .8, .4], .026)], ['body', rod([0, .3, 0], [0, .86, -.2], .022)], ['body', rod([-.25, 1, .34], [.25, 1, .34], .02)], ['dark', rod([0, .9, -.3], [0, .9, -.1], .05)]],
    () => [['body', slab([[-2.02, .34], [2, .34], [2.1, .36, 2.12, .6], [2.08, .84, 1.86, .87], [.95, .97], [-1.5, .99], [-2.06, .97, -2.1, .8], [-2.12, .4]], 1.72, .13)], ['glass', slab([[-1.72, .92], [1.12, .92], [.52, 1.4, .3, 1.44], [-.95, 1.49], [-1.5, 1.45, -1.62, 1.28]], 1.48, .13)], ['body', slab([[-1.38, 1.4], [.24, 1.4], [.1, 1.5, -.1, 1.5], [-1, 1.53], [-1.32, 1.5, -1.38, 1.42]], 1.34, .05)], ...four(.31, .2, .77, 1.28).map(g => ['dark', g]), ...red(.66, .8, -2.1, .3, .11).map(g => ['red', g])],
    () => [['dark', at(wheel(.3, .13), 0, .3, .68)], ['dark', at(wheel(.3, .15), 0, .3, -.62)], ['body', slab([[-.75, .62], [-.2, .42], [.4, .45], [.62, .9], [.3, .98], [0, .86], [-.7, .84]], .34, .09)], ['body', rod([0, .34, .68], [0, .98, .46], .045)], ['body', rod([-.32, 1.02, .4], [.32, 1.02, .4], .025)], ['red', new THREE.BoxGeometry(.16, .07, .04).translate(0, .78, -.8)]],
    () => [['body', slab(boxy(5, 2.65, .34, .28), 2.45, .12)], ['glass', slab(boxy(5.03, .95, 1.55, .1), 2.48, .05)], ...four(.48, .28, 1.08, 3).map(g => ['dark', g]), ...red(.98, .95, -5.03, .2, .34).map(g => ['red', g])],
    () => [['body', slab(boxy(2.05, 1.95, .78, .1).map(p => p.map((v, i) => i % 2 ? v : v - 1.12)), 2.1, .06)], ['body', slab([[1.1, .45], [3.1, .45], [3.22, .5, 3.2, 1.2], [2.95, 1.95, 2.6, 2.05], [1.1, 2.05]], 1.95, .1)], ['glass', slab([[1.75, 1.2], [3.2, 1.2], [2.96, 1.85, 2.72, 1.88], [1.75, 1.88]], 1.98, .05)], ['dark', slab([[-3.1, .48], [2.6, .48], [2.6, .74], [-3.1, .74]], .9, .03)], ...four(.4, .26, .86, 2.15).map(g => ['dark', g]), ...red(.82, .64, -3.16, .3, .11).map(g => ['red', g])]];
  const RIDER = { 1: () => rider(.98, -.2, 1.02), 3: () => rider(.92, -.28, 1.04) }, G = {};
  function make(k) {
    const g = new THREE.Group(), m = M(), parts = G[k] ||= { a: MADE[k](), b: RIDER[k] ? RIDER[k]() : [] }; g.m = m; g.legs = []; g.man = new THREE.Group(); g.add(g.man);
    for (const [n, geo] of parts.a) { const leg = n.startsWith('leg'), e = new THREE.Mesh(leg ? geo.clone().translate(0, -.84, 0) : geo, m[leg ? 'man' : n]); e.castShadow = true; if (leg) { e.position.y = .84; e.dir = n === 'legL' ? 1 : -1; g.legs.push(e); } g.add(e); }
    for (const [n, geo] of parts.b) { const e = new THREE.Mesh(geo, m[n]); e.castShadow = true; g.man.add(e); }
    // 足もとの影
    const s = g.sh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1).rotateX(-PI / 2), new THREE.MeshBasicMaterial({ map: blob, transparent: true, depthWrite: false, color: '#000', fog: true })); const z = [[1, 1], [1, 2.4], [2.9, 5.6], [1.3, 2.8], [4, 12.5], [3.4, 8.4]][k]; s.scale.set(z[0], 1, z[1]); s.position.y = .015; s.renderOrder = 1; g.add(s); scene.add(g); return g;
  }
  const blob = (() => { const c = document.createElement('canvas'); c.width = c.height = 64; const x = c.getContext('2d'), g = x.createRadialGradient(32, 32, 4, 32, 32, 32); g.addColorStop(0, 'rgba(255,255,255,.8)'); g.addColorStop(.55, 'rgba(255,255,255,.5)'); g.addColorStop(1, 'rgba(255,255,255,0)'); x.fillStyle = g; x.fillRect(0, 0, 64, 64); return new THREE.CanvasTexture(c); })();
  const A = new THREE.Color(), B = new THREE.Color();
  return {
    tint: d => { day = d; },
    /** list：Sight.step の結果、at：自分の車 { x, z, yaw } */
    show(list, at) {
      for (const p of pool) for (const g of p) g.visible = false; const n = [0, 0, 0, 0, 0, 0], s = Math.sin(at.yaw), c = Math.cos(at.yaw);
      for (const o of list) {
        const k = o.k, g = pool[k][n[k]] ||= make(k); n[k]++; g.visible = true; g.position.set(at.x + s * o.sz - c * o.sx, 0, at.z + c * o.sz + s * o.sx); g.rotation.y = at.yaw + o.yaw; const e = o.a * o.a * (3 - 2 * o.a); g.scale.setScalar(lerp(.86, 1, e)); g.man.visible = o.rider > .4 || k === 3;
        for (const q in g.m) { const m = g.m[q]; m.color.copy(A.set(col[q][0])).lerp(B.set(col[q][1]), day); m.opacity = e; m.depthWrite = e > .5; } g.sh.material.opacity = e * lerp(.75, .3, day); const w = Math.min(1, o.go / 1.2) * .5; g.legs.forEach(l => { l.rotation.x = Math.sin(o.step * 4.4) * w * l.dir; });
      }
    }
  };
}
