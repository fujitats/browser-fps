// ボットの考え方。世界の中の自分の体を動かし、撃てるときは世界に射撃を頼む。
import { WAYPOINTS } from './map.js';
import { RULES } from './rules.js';
import { heights, stepBody, rayMap } from './physics.js';

const pick = (list, random) => list[Math.floor(random() * list.length)];

export function createBrain(random) {
  return { goal: pick(WAYPOINTS, random), stuck: 0, seen: 0, strafe: 1, strafeLeft: 0, targetId: null };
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
    const dx = brain.goal[0] - bot.x, dz = brain.goal[1] - bot.z;
    const dist = Math.hypot(dx, dz);
    if (dist < 1 || brain.stuck > 0.8) { brain.goal = pick(WAYPOINTS, random); brain.stuck = 0; }
    else {
      wish = { x: (dx / dist) * 0.7, z: (dz / dist) * 0.7 };
      bot.yaw = Math.atan2(-dx, -dz);
      bot.pitch = 0;
    }
    if (bot.weapon.ammo < 4) bot.weapon.startReload();
  }

  const beforeX = bot.x, beforeZ = bot.z;
  stepBody(bot, { x: wish.x * RULES.walkSpeed, z: wish.z * RULES.walkSpeed }, !target && brain.stuck > 0.4, dt);
  const moved = Math.hypot(bot.x - beforeX, bot.z - beforeZ);
  brain.stuck = !target && moved < dt ? brain.stuck + dt : 0;
}
