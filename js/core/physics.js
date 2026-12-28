// 移動と衝突、直線(弾)の当たり判定。
import { BOXES, HALF } from './map.js';
import { RULES } from './rules.js';

export const BODY = Object.freeze({ radius: 0.4, height: 1.8, eye: 1.6, neck: 1.4, headRadius: 0.27, crouchDrop: 0.6, crouchEyeDrop: 0.5 });

/** 姿勢(crouch: 0 = 立つ 〜 1 = しゃがみきる)に応じた、足元からの高さ。見た目・視点・衝突・当たり判定で共通に使う。 */
export function heights(crouch = 0) {
  const drop = BODY.crouchDrop * crouch;
  return { top: BODY.height - drop, neck: BODY.neck - drop, eye: BODY.eye - BODY.crouchEyeDrop * crouch };
}

/** 上の面の、その地点での高さ。坂は端で止まり、直方体はどこでも同じ。 */
export function surfaceAt(box, x, z) {
  if (!box.ramp) return box.max[1];
  const { axis, dir } = box.ramp, at = axis === 0 ? x : z;
  const up = (dir > 0 ? at - box.min[axis] : box.max[axis] - at) / (box.max[axis] - box.min[axis]);
  return up >= 1 ? box.max[1] : box.min[1] + (box.max[1] - box.min[1]) * Math.max(0, up);
}

/** 体を載せたときの足元の高さ。坂では、体の幅のうち最も高い側で支える。 */
export function supportOf(box, pos) {
  if (!box.ramp) return box.max[1];
  const reach = box.ramp.dir * BODY.radius;
  return surfaceAt(box, pos.x + reach, pos.z + reach);
}

/** 真上から見て、体と重なるか。 */
export function above(pos, box) {
  const r = BODY.radius;
  return pos.x + r > box.min[0] && pos.x - r < box.max[0] && pos.z + r > box.min[2] && pos.z - r < box.max[2];
}

const overlaps = (pos, box, crouch = pos.crouch) =>
  above(pos, box) && pos.y + heights(crouch).top > box.min[1] && pos.y < supportOf(box, pos);

/** その姿勢で、今の場所に収まるか。 */
export const fits = (pos, crouch) => !BOXES.some((b) => overlaps(pos, b, crouch));

/** body = {x,y,z,vy,onGround,crouch}。velocity は水平の速さ(m/秒)。壁に止められた軸を返す。坂と低い段は、止まらずに上り下りする。 */
export function stepBody(body, velocity, jump, dt) {
  if (jump && body.onGround) { body.vy = RULES.jumpSpeed; body.onGround = false; }
  const grounded = body.onGround;
  body.vy -= RULES.gravity * dt;
  const hit = { x: false, z: false };

  for (const [axis, i, delta] of [['x', 0, velocity.x * dt], ['z', 2, velocity.z * dt]]) {
    if (!delta) continue;
    const from = body[axis];
    body[axis] += delta;
    for (const b of BOXES) {
      if (!overlaps(body, b)) continue;
      // 地面にいれば低い段まで、空中では進んだ分の坂だけ上がる。頭がつかえるなら上がらない
      const top = supportOf(b, body);
      const climb = grounded ? RULES.stepHeight : b.ramp ? Math.abs(delta) : 0;
      if (top - body.y <= climb && fits({ x: body.x, y: top, z: body.z }, body.crouch)) { body.y = top; continue; }
      // 坂の途中で止められたときに坂の外まで戻さないよう、動く前の位置より後ろへは下げない
      body[axis] = delta > 0 ? Math.max(from, b.min[i] - BODY.radius - 1e-4) : Math.min(from, b.max[i] + BODY.radius + 1e-4);
      hit[axis] = true;
    }
  }

  body.y += body.vy * dt;
  body.onGround = false;
  for (const b of BOXES) {
    if (!overlaps(body, b)) continue;
    if (body.vy <= 0) { body.y = supportOf(b, body); body.onGround = true; } else { body.y = b.min[1] - heights(body.crouch).top; }
    body.vy = 0;
  }
  if (body.y <= 0) { body.y = 0; body.vy = 0; body.onGround = true; }
  if (grounded && !body.onGround) {
    // 坂や低い段を下りるときに浮かないよう、すぐ下の面に足を付ける
    let ground = 0;
    for (const b of BOXES) if (above(body, b)) { const top = supportOf(b, body); if (top <= body.y) ground = Math.max(ground, top); }
    if (body.y - ground <= RULES.stepHeight) { body.y = ground; body.vy = 0; body.onGround = true; }
  }
  const limit = HALF - BODY.radius;
  body.x = Math.max(-limit, Math.min(limit, body.x));
  body.z = Math.max(-limit, Math.min(limit, body.z));
  return hit;
}

/** 直方体に当たるまでの距離。当たらなければ Infinity。limit で、調べる範囲を狭められる。 */
export function rayBox(o, d, min, max, limit = [0, Infinity]) {
  let [near, far] = limit;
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

/** 坂に当たるまでの距離。直方体のうち、斜面より下にある区間だけを調べる。 */
function rayRamp(o, d, { min, max, ramp: { axis, dir } }) {
  const slope = (max[1] - min[1]) / (max[axis] - min[axis]);
  const over = o[1] - min[1] - slope * (dir > 0 ? o[axis] - min[axis] : max[axis] - o[axis]); // 斜面からの高さ
  const rate = d[1] - slope * dir * d[axis];
  if (Math.abs(rate) < 1e-9) return over > 0 ? Infinity : rayBox(o, d, min, max);
  const cross = -over / rate;
  if (rate > 0) return cross < 0 ? Infinity : rayBox(o, d, min, max, [0, cross]);
  return rayBox(o, d, min, max, [Math.max(0, cross), Infinity]);
}

export function rayMap(o, d) {
  let best = RULES.range;
  for (const b of BOXES) best = Math.min(best, b.ramp ? rayRamp(o, d, b) : rayBox(o, d, b.min, b.max));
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
