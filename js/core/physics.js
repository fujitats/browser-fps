// 移動と衝突、直線(弾)の当たり判定。
import { BOXES, HALF } from './map.js';
import { RULES } from './rules.js';

export const BODY = Object.freeze({ radius: 0.4, height: 1.8, eye: 1.6, neck: 1.4, headRadius: 0.27, crouchDrop: 0.6, crouchEyeDrop: 0.5 });

/** 姿勢(crouch: 0 = 立つ 〜 1 = しゃがみきる)に応じた、足元からの高さ。見た目・視点・衝突・当たり判定で共通に使う。 */
export function heights(crouch = 0) {
  const drop = BODY.crouchDrop * crouch;
  return { top: BODY.height - drop, neck: BODY.neck - drop, eye: BODY.eye - BODY.crouchEyeDrop * crouch };
}

/** 真上から見て、体と重なるか。 */
export function above(pos, box) {
  const r = BODY.radius;
  return pos.x + r > box.min[0] && pos.x - r < box.max[0] && pos.z + r > box.min[2] && pos.z - r < box.max[2];
}

function overlaps(pos, box, crouch = pos.crouch) {
  return above(pos, box) && pos.y + heights(crouch).top > box.min[1] && pos.y < box.max[1];
}

/** その姿勢で、今の場所に収まるか。boxes は調べる箱(まわりだけに絞ると速い)。 */
export const fits = (pos, crouch, boxes = BOXES) => !boxes.some((b) => overlaps(pos, b, crouch));

/** 目の高さ。画面の視点も弾の出る所もここで決めるので、段を上り下りする途中でも照準と弾がずれない。頭より上には出ない。 */
export function eyeHeight(body) {
  const { eye, top } = heights(body.crouch);
  return body.y + Math.min(top, eye + (body.stepOffset ?? 0));
}

/** 段差の分だけ一度に上下する。stepOffset は、視点を滑らかに動かすために残しておくずれ。 */
function climb(body, rise) {
  body.y += rise;
  body.stepOffset = Math.max(-0.6, Math.min(0.6, body.stepOffset - rise));
}

/** 足が床か箱の上に着いているか。位置だけで決まるので、撃つ人の画面と判定する側で同じ答えになる。 */
export const standsOnGround = (pos) => pos.y <= 1e-3 || BOXES.some((b) => Math.abs(pos.y - b.max[1]) <= 1e-3 && above(pos, b));

/** body = {x,y,z,vy,onGround,crouch}。velocity は水平の速さ(m/秒)。壁に止められた軸を返す。boxes は当たりを調べる箱。 */
export function stepBody(body, velocity, jump, dt, boxes = BOXES) {
  const walking = body.onGround && !jump;
  body.stepOffset = (body.stepOffset ?? 0) * Math.exp(-dt * 25);
  if (jump && body.onGround) { body.vy = RULES.jumpSpeed; body.onGround = false; }
  body.vy -= RULES.gravity * dt;
  const hit = { x: false, z: false };

  for (const [axis, i, delta] of [['x', 0, velocity.x * dt], ['z', 2, velocity.z * dt]]) {
    if (!delta) continue;
    body[axis] += delta;
    for (const b of boxes) {
      if (!overlaps(body, b)) continue;
      const rise = b.max[1] - body.y;
      if (walking && rise <= RULES.stepHeight && fits({ x: body.x, y: b.max[1], z: body.z }, body.crouch, boxes)) { climb(body, rise); continue; }
      body[axis] = delta > 0 ? b.min[i] - BODY.radius - 1e-4 : b.max[i] + BODY.radius + 1e-4;
      hit[axis] = true;
    }
  }

  const rising = body.vy > 0; // 天井に当たって止まった後に、隣の天井を床と取り違えないよう先に決めておく
  body.y += body.vy * dt;
  body.onGround = false;
  for (const b of boxes) {
    if (!overlaps(body, b)) continue;
    if (rising) { body.y = b.min[1] - heights(body.crouch).top - 1e-4; } else { body.y = b.max[1]; body.onGround = true; }
    body.vy = 0;
  }
  if (body.y <= 0) { body.y = 0; body.vy = 0; body.onGround = true; }
  if (walking && !body.onGround) { // 階段を下りるときに宙に浮かず、段に足をつける
    const below = { x: body.x, y: body.y - RULES.stepHeight, z: body.z };
    let floor = below.y <= 0 ? 0 : -1;
    for (const b of boxes) if (b.max[1] <= body.y + 1e-6 && overlaps(below, b, body.crouch)) floor = Math.max(floor, b.max[1]);
    if (floor >= 0) { climb(body, floor - body.y); body.vy = 0; body.onGround = true; }
  }
  const limit = HALF - BODY.radius;
  body.x = Math.max(-limit, Math.min(limit, body.x));
  body.z = Math.max(-limit, Math.min(limit, body.z));
  return hit;
}

/** 直方体に当たるまでの距離。当たらなければ Infinity。 */
export function rayBox(o, d, min, max) {
  let near = 0, far = Infinity;
  for (let i = 0; i < 3; i++) {
    if (Math.abs(d[i]) < 1e-9) {
      if (o[i] < min[i] || o[i] > max[i]) return Infinity;
      continue;
    }
    let a = (min[i] - o[i]) / d[i], b = (max[i] - o[i]) / d[i];
    if (a > b) [a, b] = [b, a];
    near = Math.max(near, a);
    far = Math.min(far, b);
    if (near > far) return Infinity;
  }
  return near;
}

export function rayMap(o, d) {
  let best = RULES.range;
  for (const b of BOXES) best = Math.min(best, rayBox(o, d, b.min, b.max));
  if (d[1] < 0) best = Math.min(best, -o[1] / d[1]);
  return best;
}

/** 人(足元 p、姿勢 p.crouch)に当たるか。 */
export function rayPlayer(o, d, p) {
  const r = BODY.radius, h = BODY.headRadius, { top, neck } = heights(p.crouch);
  const head = rayBox(o, d, [p.x - h, p.y + neck, p.z - h], [p.x + h, p.y + top + 0.1, p.z + h]);
  const body = rayBox(o, d, [p.x - r, p.y, p.z - r], [p.x + r, p.y + neck, p.z + r]);
  return head <= body ? { dist: head, head: true } : { dist: body, head: false };
}

export function lookDir(yaw, pitch) {
  const c = Math.cos(pitch);
  return [-Math.sin(yaw) * c, Math.sin(pitch), -Math.cos(yaw) * c];
}
