// ボットの考え方。世界の中の自分の体を動かし、撃てるときは世界に射撃を頼む。
import { WAYPOINTS } from './map.js';
import { RULES } from './rules.js';
import { arrived, linksFrom, nearestPoint } from './paths.js';
import { fits, heights, stepBody, rayMap } from './physics.js';

const pick = (list, random) => list[Math.floor(random() * list.length)];

export function createBrain(random) {
  return { goal: null, last: null, stuck: 0, seen: 0, strafe: 1, strafeLeft: 0, targetId: null, jumpLeft: 1 + random() * 2, hop: false };
}

/** 着いたら、つながっている次の地点へ。来た道はなるべく戻らない。 */
function nextGoal(bot, brain, random) {
  if (brain.goal === null || !arrived(bot, WAYPOINTS[brain.goal])) { brain.goal = nearestPoint(bot); return; }
  const all = linksFrom(brain.goal), onward = all.filter((i) => i !== brain.last);
  brain.last = brain.goal;
  // 上へ行ける所では、半分は上へ向かう
  const up = onward.filter((i) => WAYPOINTS[i][2] > bot.y + 1);
  const choices = up.length && random() < 0.5 ? up : onward.length ? onward : all;
  brain.goal = pick(choices, random) ?? nearestPoint(bot);
}

function visibleTarget(world, bot) {
  let best = null, bestDist = 35;
  const eye = [bot.x, bot.y + heights(bot.crouch).eye, bot.z];
  for (const p of world.players.values()) {
    if (p === bot || !p.alive) continue;
    // 胴が見えれば胴を、隠れていて頭だけ見えていれば頭を狙う。低い姿勢ならその高さを狙う
    const { neck } = heights(p.crouch);
    for (const aim of [neck - 0.3, neck + 0.2]) {
      const to = [p.x - eye[0], p.y + aim - eye[1], p.z - eye[2]];
      const dist = Math.hypot(...to);
      if (dist >= bestDist) break;
      if (rayMap(eye, to.map((v) => v / dist)) < dist) continue;
      best = { player: p, dist, aimY: p.y + aim }; bestDist = dist;
      break;
    }
  }
  return best;
}

export function thinkBot(world, bot, dt) {
  const brain = bot.brain, random = world.random;
  const target = visibleTarget(world, bot);
  let wish = { x: 0, z: 0 };

  if (target) {
    if (brain.targetId !== target.player.id) { brain.targetId = target.player.id; brain.seen = 0; }
    brain.seen += dt;
    brain.fought = true;
    const p = target.player;
    bot.yaw = Math.atan2(-(p.x - bot.x), -(p.z - bot.z));
    bot.pitch = Math.atan2(target.aimY - (bot.y + heights(bot.crouch).eye), Math.hypot(p.x - bot.x, p.z - bot.z));
    brain.strafeLeft -= dt;
    if (brain.strafeLeft <= 0) { brain.strafe = random() < 0.5 ? -1 : 1; brain.strafeLeft = 0.4 + random(); }
    const forward = target.dist > 14 ? 0.6 : 0;
    wish = {
      x: Math.cos(bot.yaw) * brain.strafe * 0.5 - Math.sin(bot.yaw) * forward,
      z: -Math.sin(bot.yaw) * brain.strafe * 0.5 - Math.cos(bot.yaw) * forward,
    };
    // 見つけてから反応するまで少し待ち、狙いをぶらして、間隔を空けて撃つ
    if (brain.seen > 0.5 && random() < dt * 3) {
      const spread = 0.07;
      world.fire(bot.id, {
        yaw: bot.yaw + (random() - 0.5) * spread * 2,
        pitch: bot.pitch + (random() - 0.5) * spread,
      });
    }
    if (bot.weapon.ammo === 0) bot.weapon.startReload();
  } else {
    brain.targetId = null;
    const lost = brain.goal === null || brain.fought || brain.stuck > 0.8; // 撃ち合いの後は、近い地点から道に戻る
    if (lost) brain.goal = null;
    brain.fought = false;
    if (lost || arrived(bot, WAYPOINTS[brain.goal])) { nextGoal(bot, brain, random); brain.stuck = 0; }
    const [goalX, goalZ] = WAYPOINTS[brain.goal];
    const dx = goalX - bot.x, dz = goalZ - bot.z;
    const dist = Math.hypot(dx, dz);
    if (dist > 0.01) {
      wish = { x: (dx / dist) * 0.7, z: (dz / dist) * 0.7 };
      bot.yaw = Math.atan2(-dx, -dz);
      bot.pitch = 0;
    }
    if (bot.weapon.ammo < 4) bot.weapon.startReload();
  }

  const beforeX = bot.x, beforeZ = bot.z;
  // 撃ち合いの間はこまめに、巡回中はときどき跳ぶ。低い箱に当たったら跳び越える
  brain.jumpLeft -= dt;
  const jump = bot.onGround && (brain.jumpLeft <= 0 || brain.hop || (!target && brain.stuck > 0.4));
  if (jump) brain.jumpLeft = target ? 1 + random() * 2 : 3 + random() * 4;
  const hit = stepBody(bot, { x: wish.x * RULES.walkSpeed, z: wish.z * RULES.walkSpeed }, jump, dt);
  brain.hop = (hit.x || hit.z) && fits({ x: bot.x + wish.x * 0.3, y: bot.y + 1.05, z: bot.z + wish.z * 0.3 }, 0);
  const moved = Math.hypot(bot.x - beforeX, bot.z - beforeZ);
  brain.stuck = !target && moved < dt ? brain.stuck + dt : 0;
}
