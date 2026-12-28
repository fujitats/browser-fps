// ボットの道案内。地点から地点へまっすぐ歩けるかを、実際の移動と同じ計算で試して調べる。
import { WAYPOINTS } from './map.js';
import { RULES } from './rules.js';
import { stepBody } from './physics.js';

const REACH = 18; // これより遠い地点へは直接向かわない
const DT = 1 / 20;

const flat = (a, [x, z]) => Math.hypot(x - a.x, z - a.z);
export const arrived = (body, point) => flat(body, point) < 0.8 && Math.abs(body.y - point[2]) < 0.6;

/** from から point へ、まっすぐ歩いて(段差は上り下りして)着けるか。 */
export function canWalk(from, point) {
  if (flat(from, point) > REACH) return false;
  const body = { x: from.x, y: from.y, z: from.z, vy: 0, onGround: true, crouch: 0 };
  for (let i = 0; i < 90; i++) {
    if (arrived(body, point)) return true;
    const dist = flat(body, point);
    if (dist < 0.3) return false; // 真上か真下にいる
    const speed = Math.min(RULES.walkSpeed, dist / DT);
    stepBody(body, { x: ((point[0] - body.x) / dist) * speed, z: ((point[1] - body.z) / dist) * speed }, false, DT);
    if (flat(body, point) > dist - speed * DT * 0.7) return false; // 何かに当たって進めない
  }
  return false;
}

const links = new Map();
/** 地点 i から直接歩いて行ける地点の番号。 */
export function linksFrom(i) {
  if (!links.has(i)) {
    const [x, z, y] = WAYPOINTS[i];
    links.set(i, WAYPOINTS.map((_, j) => j).filter((j) => j !== i && canWalk({ x, y, z }, WAYPOINTS[j])));
  }
  return links.get(i);
}

/** 道から外れたときに戻る、いちばん近い地点。 */
export function nearestPoint(body) {
  const order = WAYPOINTS.map((p, i) => [flat(body, p) + Math.abs(body.y - p[2]), i]).sort((a, b) => a[0] - b[0]);
  return (order.slice(0, 12).find(([, i]) => canWalk(body, WAYPOINTS[i])) ?? order[0])[1];
}
