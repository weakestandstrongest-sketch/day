// 撮影スタジオのような明かり：上に大きな面、左右に細長い面。映りこみが筋になって、面の形がきれいに見える
import * as THREE from 'three';
export function studio(renderer) {
  const s = new THREE.Scene(), box = (w, h, d, k, x, y, z) => { const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), new THREE.MeshBasicMaterial({ color: new THREE.Color(k, k, k * 1.02) })); m.position.set(x, y, z); s.add(m); };
  const g = new THREE.SphereGeometry(20, 32, 24), c = [], p = g.attributes.position; for (let i = 0; i < p.count; i++) { const y = p.getY(i) / 20, v = y < 0 ? .05 + .04 * (1 + y) : .11 + .3 * y; c.push(v, v, v * 1.03); } g.setAttribute('color', new THREE.Float32BufferAttribute(c, 3)); s.add(new THREE.Mesh(g, new THREE.MeshBasicMaterial({ vertexColors: true, side: 1 })));
  box(6, .1, 14, 2.6, 0, 11, 0); box(.1, 2.2, 15, 2.0, 12, 5, 0); box(.1, 2.2, 15, 2.0, -12, 5, 0); box(9, 2, .1, 1, 0, 5, 13); box(9, 2, .1, 1, 0, 5, -13);
  const P = new THREE.PMREMGenerator(renderer), t = P.fromScene(s, .035).texture; P.dispose(); return t;
}
