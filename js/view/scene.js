// Three.js を知っているのはこのファイルだけ。素材はすべて自作の形状。
import * as THREE from 'three';
import { BOXES, HALF } from '../core/map.js';
import { BODY, heights } from '../core/physics.js';

const FOV = 75, SCOPE_FOV = 25;
/** 覗いている間も、画面上で同じだけ視点が動いて見えるようにする倍率。 */
export const SCOPE_SENSITIVITY = Math.tan((SCOPE_FOV * Math.PI) / 360) / Math.tan((FOV * Math.PI) / 360);

const mesh = (w, h, d, color, x = 0, y = 0, z = 0) => {
  const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), new THREE.MeshLambertMaterial({ color }));
  m.position.set(x, y, z);
  return m;
};

/** マップの箱を、面と輪郭の1つずつにまとめる。箱ごとに描くと、箱が増えたぶんだけ描く命令が増えて重くなる。 */
function mapMeshes(boxes) {
  const points = [], normals = [], colors = [], faces = [], edges = [];
  for (const b of boxes) {
    const [w, h, d] = [0, 1, 2].map((i) => b.max[i] - b.min[i]), color = new THREE.Color(b.color), first = points.length / 3;
    const box = new THREE.BoxGeometry(w, h, d).translate(b.min[0] + w / 2, b.min[1] + h / 2, b.min[2] + d / 2);
    points.push(...box.attributes.position.array);
    normals.push(...box.attributes.normal.array);
    for (let i = 0; i < box.attributes.position.count; i++) colors.push(color.r, color.g, color.b);
    for (const i of box.index.array) faces.push(first + i);
    edges.push(...new THREE.EdgesGeometry(box).attributes.position.array);
  }
  const list = (values) => new THREE.Float32BufferAttribute(values, 3);
  const solid = new THREE.BufferGeometry().setAttribute('position', list(points)).setAttribute('normal', list(normals)).setAttribute('color', list(colors)).setIndex(faces);
  return [new THREE.Mesh(solid, new THREE.MeshLambertMaterial({ vertexColors: true })),
    new THREE.LineSegments(new THREE.BufferGeometry().setAttribute('position', list(edges)), new THREE.LineBasicMaterial({ color: 0x1d2433 }))];
}

function avatar(p) {
  const group = new THREE.Group();
  const upper = new THREE.Group(); // 胴から上。しゃがむと丸ごと下がる
  const torso = new THREE.Group(); // 滑るときに反るのは胴だけ。頭は当たり判定と同じ、足元の真上に置く
  torso.add(mesh(0.7, 0.75, 0.45, p.color, 0, 1.02, 0));
  const legs = new THREE.Group(); // 付け根を軸に、しゃがむと前へ折れる
  legs.add(mesh(0.24, 0.65, 0.3, 0x2b3345, -0.18, -0.33, 0), mesh(0.24, 0.65, 0.3, 0x2b3345, 0.18, -0.33, 0));
  const head = new THREE.Group();
  head.position.y = BODY.eye;
  head.add(mesh(0.45, 0.4, 0.45, 0xf0c7a0), mesh(0.36, 0.1, 0.05, 0x1b2030, 0, 0.03, -0.24));
  head.add(mesh(0.12, 0.14, 0.7, 0x222831, 0.3, -0.3, -0.35));
  upper.add(torso, head);
  group.add(upper, legs);
  group.userData = { head, torso, upper, legs };
  setPose(group, p);
  return group;
}

/** 当たり判定と同じだけ体を下げる。滑っているときは足を前に投げ出し、胴を少し後ろに反らす。 */
function setPose(avatar, { crouch, sliding, pitch }) {
  const { head, torso, upper, legs } = avatar.userData;
  upper.position.y = -BODY.crouchDrop * crouch;
  torso.rotation.x = sliding ? 0.15 * crouch : 0;
  legs.position.y = 0.66 - 0.5 * crouch;
  legs.rotation.x = (Math.PI / 2) * crouch;
  legs.scale.y = sliding ? 1.3 : 1 - 0.35 * crouch;
  head.rotation.x = pitch;
}

const GUARD_COLOR = 0x35d6ff;

/** 復活後の無敵。体を水色に光らせ、1秒に1回ほどの速さで透け方を変える。now は秒。 */
function setGuard(avatar, on, now) {
  if (!on && !avatar.userData.guarded) return;
  const changed = on !== Boolean(avatar.userData.guarded), wave = 0.5 + 0.5 * Math.sin(now * Math.PI * 2);
  avatar.userData.guarded = on;
  avatar.traverse(({ material }) => {
    if (!material?.emissive) return;
    material.emissive.setHex(on ? GUARD_COLOR : 0x000000);
    material.emissiveIntensity = on ? 0.45 + 0.4 * wave : 1;
    material.opacity = on ? 0.35 + 0.3 * wave : 1;
    if (changed) { material.transparent = on; material.needsUpdate = true; }
  });
}

const MARK_COLOR = 0xff4d2e;

/** サーチで見つけた位置の影。当たり判定と同じ大きさの箱と輪郭を、壁にも霧にも隠れないように描く。 */
function ghost({ x, y, z, crouch }) {
  const group = new THREE.Group(), { neck, top } = heights(crouch);
  const look = { color: MARK_COLOR, transparent: true, depthTest: false, depthWrite: false, fog: false };
  for (const [width, bottom, height] of [[BODY.radius * 2, 0, neck], [BODY.headRadius * 2, neck, top + 0.1 - neck]]) {
    const fill = new THREE.Mesh(new THREE.BoxGeometry(width, height, width), new THREE.MeshBasicMaterial(look));
    fill.position.y = bottom + height / 2;
    fill.userData.opacity = 0.3;
    const edge = new THREE.LineSegments(new THREE.EdgesGeometry(fill.geometry), new THREE.LineBasicMaterial(look));
    edge.userData.opacity = 1;
    fill.add(edge);
    group.add(fill);
  }
  group.position.set(x, y, z);
  return group;
}

export class Scene {
  constructor(canvas) {
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true });
    this.renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x8fb6d8);
    this.scene.fog = new THREE.Fog(0x8fb6d8, 35, 80);
    this.camera = new THREE.PerspectiveCamera(FOV, 1, 0.05, 200);
    this.camera.rotation.order = 'YXZ';
    this.scene.add(this.camera);
    this.scene.add(new THREE.HemisphereLight(0xffffff, 0x55607a, 1.8));
    const sun = new THREE.DirectionalLight(0xffffff, 1.4);
    sun.position.set(10, 25, 6);
    this.scene.add(sun);

    const floor = new THREE.Mesh(new THREE.PlaneGeometry(HALF * 2, HALF * 2), new THREE.MeshLambertMaterial({ color: 0x7d8790 }));
    floor.rotation.x = -Math.PI / 2;
    this.scene.add(floor);
    const grid = new THREE.GridHelper(HALF * 2, HALF, 0x596270, 0x6a737f);
    grid.position.y = 0.005;
    this.scene.add(grid);
    this.scene.add(...mapMeshes(BOXES));

    this.gun = new THREE.Group();
    this.gun.add(mesh(0.09, 0.12, 0.5, 0x2a303c), mesh(0.07, 0.18, 0.09, 0x3b4252, 0, -0.13, 0.12),
      mesh(0.04, 0.04, 0.2, 0xc2602a, 0, 0.02, -0.33));
    this.flash = mesh(0.12, 0.12, 0.05, 0xffe27a, 0, 0.02, -0.46);
    this.flash.material = new THREE.MeshBasicMaterial({ color: 0xffe27a });
    this.flash.visible = false;
    this.gun.add(this.flash);
    this.gun.scale.setScalar(0.6);
    this.camera.add(this.gun);

    this.marks = new THREE.Group();
    this.scene.add(this.marks);
    this.avatars = new Map();
    this.tracers = [];
    this.kick = 0;
    addEventListener('resize', () => this.resize());
    this.resize();
  }

  resize() {
    this.renderer.setSize(innerWidth, innerHeight, false);
    this.camera.aspect = innerWidth / innerHeight;
    this.camera.updateProjectionMatrix();
  }

  setPlayers(players, myId) {
    const seen = new Set();
    for (const p of players) {
      if (p.id === myId) continue;
      seen.add(p.id);
      let a = this.avatars.get(p.id);
      if (!a) { a = avatar(p); this.avatars.set(p.id, a); this.scene.add(a); }
      a.visible = p.alive;
      a.position.set(p.x, p.y, p.z);
      a.rotation.y = p.yaw;
      setPose(a, p);
      setGuard(a, p.guard > 0, performance.now() / 1000);
    }
    for (const [id, a] of this.avatars) if (!seen.has(id)) { this.dispose(a); this.avatars.delete(id); }
  }

  /** marks は動かないので、顔ぶれが変わったときだけ作り直す。opacity は 1 = はっきり 〜 0 = 消える。 */
  setMarks(marks, opacity = 1) {
    if (marks.length !== this.marks.children.length || marks.some((m, i) => this.marks.children[i].userData.mark !== m)) {
      for (const g of [...this.marks.children]) this.dispose(g);
      for (const m of marks) {
        const g = ghost(m);
        g.userData.mark = m;
        this.marks.add(g);
      }
    }
    this.marks.traverse((o) => { if (o.material) o.material.opacity = o.userData.opacity * opacity; });
  }

  dispose(object) {
    object.removeFromParent();
    object.traverse((o) => { o.geometry?.dispose(); o.material?.dispose(); });
  }

  clear() {
    this.setPlayers([], null);
    this.setMarks([]);
    for (const t of this.tracers) this.dispose(t.line);
    this.tracers = [];
  }

  muzzle(heavy = false) { this.kick = heavy ? 2.5 : 1; }

  /** 弾道の線。着弾点 to は判定したまま。自分の弾は、目の位置から描くと点に重なって見えないので、銃口から描く。 */
  tracer(from, to, own, heavy = false) {
    const start = new THREE.Vector3(...from);
    if (own) start.copy(this.flash.getWorldPosition(new THREE.Vector3()));
    const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints([start, new THREE.Vector3(...to)]),
      new THREE.LineBasicMaterial({ color: heavy ? 0x7ae8ff : 0xfff1a8, transparent: true }));
    this.scene.add(line);
    const life = heavy ? 0.4 : 0.1;
    this.tracers.push({ line, life, total: life });
  }

  render(eye, yaw, pitch, dt, { reloading, showGun, scoped = false, blinking = false }) {
    const fov = scoped ? SCOPE_FOV : blinking ? FOV + 12 : FOV;
    if (Math.abs(this.camera.fov - fov) > 0.01) {
      this.camera.fov += (fov - this.camera.fov) * (1 - Math.exp(-dt * 25));
      this.camera.updateProjectionMatrix();
    }
    this.camera.position.set(eye[0], eye[1], eye[2]);
    this.camera.rotation.set(pitch, yaw, 0);
    this.kick = Math.max(0, this.kick - dt * 9);
    this.gun.visible = showGun && !scoped;
    this.gun.position.set(0.22, -0.2 - (reloading ? 0.12 : 0), -0.45 + this.kick * 0.06);
    this.gun.rotation.x = reloading ? -0.7 : this.kick * 0.12;
    this.flash.visible = this.kick > 0.6;
    this.tracers = this.tracers.filter((t) => {
      t.life -= dt;
      t.line.material.opacity = t.life / t.total;
      if (t.life > 0) return true;
      this.dispose(t.line);
      return false;
    });
    this.renderer.render(this.scene, this.camera);
  }

  /** 視線からの角度(ラジアン)が、画面の中心から何ピクセルになるか。 */
  angleToPixels(angle) {
    return (Math.tan(angle) / Math.tan((this.camera.fov * Math.PI) / 360)) * (innerHeight / 2);
  }
}
