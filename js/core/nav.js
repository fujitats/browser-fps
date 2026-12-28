// ボットの道。マップの上を実際の動き(stepBody)で試し歩きして、行ける所のつながりを作る。
// 道を手で書かないので、マップや跳ぶ高さを変えても、そのまま合う。
import { BOXES, HALF } from './map.js';
import { RULES } from './rules.js';
import { above, fits, stepBody, supportOf } from './physics.js';

/** ボットが道をたどる速さ(m/秒)。試し歩きも同じ速さで行う。 */
export const TRAVEL_SPEED = RULES.walkSpeed * 0.7;

const SIZE = HALF * 2; // 1m ごとの升目
const AROUND = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]];
const cellOf = (v) => Math.max(0, Math.min(SIZE - 1, Math.floor(v + HALF)));

/** 地点へまっすぐ向かう速さ。行き過ぎない。 */
export function toward(body, goal, speed, dt) {
  const dx = goal.x - body.x, dz = goal.z - body.z, dist = Math.hypot(dx, dz);
  const k = dist > 0 ? Math.min(speed, dist / dt) / dist : 0;
  return { x: dx * k, z: dz * k };
}

/** その地点に着いて立っているか。 */
export const arrived = (body, goal) =>
  body.onGround && Math.hypot(goal.x - body.x, goal.z - body.z) < 0.2 && Math.abs(goal.y - body.y) < 0.2;

/** 隣の地点まで試しに動く。跳ぶなら最初に1回だけ跳ぶ。 */
function reaches(from, to, jump) {
  const body = { x: from.x, y: from.y, z: from.z, vy: 0, onGround: true, crouch: 0 }, dt = 1 / 60;
  for (let i = 0; i < 60; i++) {
    stepBody(body, toward(body, to, TRAVEL_SPEED, dt), jump && i === 0, dt);
    if (arrived(body, to)) return true;
  }
  return false;
}

/** 1m 以内に何かあるか。 */
const nearby = ({ x, z }, box) =>
  x + 1 > box.min[0] && x - 1 < box.max[0] && z + 1 > box.min[2] && z - 1 < box.max[2];

function build() {
  const cells = Array.from({ length: SIZE * SIZE }, () => []), nodes = [];
  cells.forEach((cell, i) => {
    const x = (i % SIZE) - HALF + 0.5, z = Math.floor(i / SIZE) - HALF + 0.5;
    const floors = new Set([0, ...BOXES.filter((b) => above({ x, z }, b)).map((b) => supportOf(b, { x, z }))]);
    for (const y of floors) {
      if (!fits({ x, y, z }, 0)) continue;
      const node = { x, y, z, links: [], open: !BOXES.some((b) => nearby({ x, z }, b)) };
      nodes.push(node);
      cell.push(node);
    }
  });
  for (const node of nodes) {
    for (const [dx, dz] of AROUND) {
      const cx = node.x + dx, cz = node.z + dz;
      if (Math.abs(cx) > HALF || Math.abs(cz) > HALF) continue;
      for (const to of cells[cellOf(cz) * SIZE + cellOf(cx)]) {
        const flat = node.open && to.open; // 近くに何もない地面どうしは、試すまでもない
        const jump = !flat && !reaches(node, to, false);
        if (jump && !reaches(node, to, true)) continue;
        node.links.push({ to, jump, cost: Math.hypot(dx, dz) + (jump ? 1 : 0) });
      }
    }
  }
  return { cells, nodes };
}

let graph = null;

/** 道のつながりを1回だけ作る。試合中に止まって見えないよう、始める前に呼ぶ。 */
export function prepare() { graph ??= build(); }

function nearest({ x, y, z }) {
  const cx = cellOf(x), cz = cellOf(z);
  let best = null, bestScore = Infinity;
  for (let iz = Math.max(0, cz - 2); iz <= Math.min(SIZE - 1, cz + 2); iz++) {
    for (let ix = Math.max(0, cx - 2); ix <= Math.min(SIZE - 1, cx + 2); ix++) {
      for (const node of graph.cells[iz * SIZE + ix]) {
        // 高さの違いを重く見て、別の階の地点を選ばないようにする
        const score = Math.hypot(node.x - x, node.z - z) + Math.abs(node.y - y) * 3;
        if (score < bestScore) { best = node; bestScore = score; }
      }
    }
  }
  return best;
}

/** from から to までに通る地点 { x, y, z, jump } の列。jump はその地点へ跳んで上がること。行けなければ null。 */
export function findPath(from, to) {
  prepare();
  const start = nearest(from), goal = nearest(to);
  if (!start || !goal) return null;
  const cost = new Map([[start, 0]]), came = new Map(), done = new Set(), open = [[0, start]];
  const guess = (n) => Math.hypot(n.x - goal.x, n.z - goal.z);
  while (open.length) {
    let first = 0;
    for (let i = 1; i < open.length; i++) if (open[i][0] < open[first][0]) first = i;
    const [[, node]] = open.splice(first, 1);
    if (node === goal) break;
    if (done.has(node)) continue;
    done.add(node);
    for (const link of node.links) {
      const next = cost.get(node) + link.cost;
      if (next >= (cost.get(link.to) ?? Infinity)) continue;
      cost.set(link.to, next);
      came.set(link.to, { node, jump: link.jump });
      open.push([next + guess(link.to), link.to]);
    }
  }
  if (goal !== start && !came.has(goal)) return null;
  const path = [];
  for (let node = goal; node; node = came.get(node)?.node) path.unshift({ x: node.x, y: node.y, z: node.z, jump: came.get(node)?.jump ?? false });
  return path;
}
