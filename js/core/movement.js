// 人の動き方。歩く・ダッシュ・しゃがみ・スライディングを決めて、体を動かす。
// ダッシュしていないときのしゃがむキーはしゃがみ、ダッシュ中はスライディングになる。
import { RULES } from './rules.js';
import { fits, stepBody } from './physics.js';

export const newMotion = () => ({
  vy: 0, onGround: true,
  crouch: 0, // 0 = 立っている、1 = しゃがみきっている
  sprinting: false, sliding: false,
  slideX: 0, slideZ: 0, slideSpeed: 0, slideWait: 0,
  crouchHeld: false, slideQueued: false,
});

/** input = { forward, side, yaw, jump, sprint, crouch }。forward と side は -1〜1。 */
export function stepPlayer(body, input, dt) {
  const { forward, side, yaw, crouch } = input;
  const length = Math.hypot(forward, side) || 1;
  const sin = Math.sin(yaw), cos = Math.cos(yaw);
  const wishX = (-sin * forward + cos * side) / length, wishZ = (-cos * forward - sin * side) / length;

  // 頭の上がふさがっている間は、キーを離していても低い姿勢のまま。空いたら自分で立つ
  const blocked = body.crouch > 0 && !fits(body, 0);
  const pressed = crouch && !body.crouchHeld;
  body.crouchHeld = crouch;
  body.slideWait = Math.max(0, body.slideWait - dt);

  // 空中で押したときは覚えておき、着地したときに滑り出す
  if (pressed && body.sprinting) body.slideQueued = true;
  if (!crouch || !body.sprinting) body.slideQueued = false;
  if (body.slideQueued && body.onGround) {
    body.slideQueued = false;
    if (body.slideWait === 0) {
      body.sliding = true;
      Object.assign(body, { slideX: wishX, slideZ: wishZ, slideSpeed: RULES.slideSpeed, slideWait: RULES.slideInterval });
    }
  }

  const jump = input.jump && body.onGround && !blocked;
  if (body.sliding && (jump || (!crouch && !blocked))) body.sliding = false;

  const wantsSprint = input.sprint && forward > 0;
  const low = crouch || blocked;
  if (body.sliding) body.sprinting = false;
  else if (body.onGround) body.sprinting = wantsSprint && (!low || jump);
  else body.sprinting = wantsSprint && (body.sprinting || !low); // 空中のしゃがみでは勢いを落とさない

  let vx, vz;
  if (body.sliding) {
    vx = body.slideX * body.slideSpeed;
    vz = body.slideZ * body.slideSpeed;
  } else {
    const speed = body.sprinting ? RULES.sprintSpeed : low && body.onGround && !jump ? RULES.crouchSpeed : RULES.walkSpeed;
    vx = wishX * speed;
    vz = wishZ * speed;
  }

  const change = dt / RULES.crouchTime;
  body.crouch = Math.max(0, Math.min(1, body.crouch + (low || body.sliding ? change : -change)));

  const fromX = body.x, fromZ = body.z;
  stepBody(body, { x: vx, z: vz }, jump, dt);

  if (body.sliding) {
    const moved = Math.hypot(body.x - fromX, body.z - fromZ);
    body.slideSpeed -= RULES.slideFriction * dt;
    if (body.slideSpeed <= RULES.crouchSpeed || moved < body.slideSpeed * dt * 0.5) body.sliding = false; // 止まりかけか、壁に当たった
  }
}
