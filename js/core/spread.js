// 連射の拡散。広がりの大きさと、弾の向きの散らし方。
// 乱数を引くのは試合の正本(world.js)だけ。撃つ人の画面は、同じ式で広がりの輪を描くだけで、弾の向きは予想しない。
import { RULES } from './rules.js';
import { lookDir, standsOnGround } from './physics.js';

/** 弾が散る範囲の半径(ラジアン)。heat は武器の連射の度合い(0〜1)、pose は撃つ人の位置と姿勢。 */
export function spreadAngle(heat, pose) {
  const stance = !standsOnGround(pose) ? RULES.spreadAir
    : pose.sliding ? 1 : 1 - (1 - RULES.spreadCrouch) * pose.crouch;
  return RULES.spreadMax * heat * stance;
}

/** 狙った向きを中心とする半径 angle の円の中へ、均等に散らした向き。 */
export function scatter(yaw, pitch, angle, random) {
  const dir = lookDir(yaw, pitch);
  if (angle <= 0) return dir;
  const turn = random() * Math.PI * 2, r = Math.tan(angle) * Math.sqrt(random());
  const side = r * Math.cos(turn), up = r * Math.sin(turn);
  const sy = Math.sin(yaw), cy = Math.cos(yaw), sp = Math.sin(pitch), cp = Math.cos(pitch);
  const out = [dir[0] + cy * side + sy * sp * up, dir[1] + cp * up, dir[2] - sy * side + cy * sp * up];
  const length = Math.hypot(...out);
  return out.map((v) => v / length);
}
