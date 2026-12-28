// 人の動き方。歩く・ダッシュ・しゃがみ・スライディングを決めて、体を動かす。
// ダッシュしていないときのしゃがむキーはしゃがみ、ダッシュ中はスライディングになる。
import { RULES } from './rules.js';
import { fits, stepBody } from './physics.js';

// 壁に30度で当たったときの、壁へ向かう成分。ちょうど30度が丸め誤差で漏れないよう、わずかに緩める
const CRASH = Math.sin(Math.PI / 6) - 1e-6;

export const newMotion = () => ({
  vy: 0, onGround: true, stepOffset: 0,
  crouch: 0, // 0 = 立っている、1 = しゃがみきっている
  sprinting: false, sliding: false,
  slideX: 0, slideZ: 0, slideSpeed: 0, slideWait: 0,
  crouchHeld: false, slideQueued: false,
  jumpHeld: false, blinkX: 0, blinkY: 0, blinkZ: 0, blinkLeft: 0, blinkWait: 0,
});

/** input = { forward, side, yaw, pitch, jump, sprint, crouch }。forward と side は -1〜1。 */
export function stepPlayer(body, input, dt) {
  const { forward, side, yaw, pitch = 0, crouch } = input;
  const length = Math.hypot(forward, side) || 1;
  const sin = Math.sin(yaw), cos = Math.cos(yaw);
  const wishX = (-sin * forward + cos * side) / length, wishZ = (-cos * forward - sin * side) / length;

  // 頭の上がふさがっている間は、キーを離していても低い姿勢のまま。空いたら自分で立つ
  const blocked = body.crouch > 0 && !fits(body, 0);
  const pressed = crouch && !body.crouchHeld;
  body.crouchHeld = crouch;
  body.slideWait = Math.max(0, body.slideWait - dt);

  // 空中で押したときは覚えておき、着地したときに滑り出す。しゃがむキーか前進を離すと取り消す
  if (pressed && body.sprinting) body.slideQueued = true;
  if (!crouch || !body.sprinting || forward <= 0) body.slideQueued = false;
  if (body.slideQueued && body.onGround) {
    body.slideQueued = false;
    if (body.slideWait === 0) {
      body.sliding = true;
      Object.assign(body, { slideX: wishX, slideZ: wishZ, slideSpeed: RULES.slideSpeed, slideWait: RULES.slideInterval });
    }
  }

  // 空中で跳ぶキーを押し直すとブリンク。移動キーの向き(なければ正面)へ、見ている上下の角度で一瞬だけ加速する
  const again = input.jump && !body.jumpHeld;
  body.jumpHeld = input.jump;
  body.blinkWait = Math.max(0, body.blinkWait - dt);
  if (again && !body.onGround && body.blinkWait === 0) {
    const moving = forward !== 0 || side !== 0, flat = Math.cos(pitch);
    Object.assign(body, {
      blinkX: (moving ? wishX : -sin) * flat, blinkY: Math.sin(pitch), blinkZ: (moving ? wishZ : -cos) * flat,
      blinkLeft: RULES.blinkTime, blinkWait: RULES.blinkInterval, sliding: false,
    });
  }

  const jump = input.jump && body.onGround && !blocked && body.blinkLeft === 0;
  if (body.sliding && (jump || (!crouch && !blocked))) body.sliding = false;

  const low = crouch || blocked;
  if (body.sliding) body.sprinting = false;
  else if (body.onGround) body.sprinting = input.sprint && forward > 0 && (!low || jump);
  else body.sprinting = body.sprinting && forward > 0; // 勢いは踏み切ったときに決まり、前進を押していれば着地まで続く

  let vx, vz;
  if (body.sliding) {
    vx = body.slideX * body.slideSpeed;
    vz = body.slideZ * body.slideSpeed;
  } else {
    const speed = body.sprinting ? RULES.sprintSpeed : low && body.onGround && !jump ? RULES.crouchSpeed : RULES.walkSpeed;
    vx = wishX * speed;
    vz = wishZ * speed;
  }
  const rising = body.blinkLeft > 0 && !body.onGround; // ブリンクで上下にも動いている間。途中で着地したら床に沿って進む
  // 終わった後に残る上下の速さ。終わりがこの更新の途中なら、残りの時間には重力がかかる
  const carry = Math.max(-RULES.blinkCarry, Math.min(RULES.blinkCarry, body.blinkY * RULES.blinkSpeed)) - RULES.gravity * Math.max(0, dt - body.blinkLeft);
  if (body.blinkLeft > 0) { // 加速は残り時間の分だけ。更新の間隔が変わっても、進む距離は同じになる
    const share = Math.min(1, body.blinkLeft / dt);
    vx += (body.blinkX * RULES.blinkSpeed - vx) * share;
    vz += (body.blinkZ * RULES.blinkSpeed - vz) * share;
    if (rising) body.vy = carry + (body.blinkY * RULES.blinkSpeed - carry) * share + RULES.gravity * dt; // stepBody が引く重力を打ち消す
    body.blinkLeft = body.blinkLeft - dt > 1e-6 ? body.blinkLeft - dt : 0; // 丸め誤差のかすかな残りは消す
  }

  const change = dt / RULES.crouchTime;
  body.crouch = Math.max(0, Math.min(1, body.crouch + (low || body.sliding ? change : -change)));

  const hit = stepBody(body, { x: vx, z: vz }, jump, dt);
  if (rising) {
    if (body.vy === 0) body.blinkY = 0; // 天井か床に当たった。残りは水平にだけ進む
    else if (body.blinkLeft === 0) body.vy = carry;
  }

  if (body.sliding) {
    body.slideSpeed -= RULES.slideFriction * dt;
    // 壁に30度以上の角度で当たったら終わる。もっと浅い角度でこすったときは、壁に沿って滑り続ける
    const crashed = (hit.x && Math.abs(body.slideX) >= CRASH) || (hit.z && Math.abs(body.slideZ) >= CRASH);
    if (body.slideSpeed <= RULES.crouchSpeed || crashed) body.sliding = false;
  }
}
