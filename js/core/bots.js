// ボットの考え方。世界の中の自分の体を動かし、撃てるときは世界に射撃を頼む。
import { WAYPOINTS } from './map.js';
import { RULES } from './rules.js';
import { eyeHeight, heights, stepBody, rayMap } from './physics.js';
import { TRAVEL_SPEED, arrived, findPath, prepare, toward } from './nav.js';

const pick = (list, random) => list[Math.floor(random() * list.length)];

const REPLAN_SECONDS = 0.5; // 動く相手への道を引き直す間隔
const KEEP_SECONDS = 0.4; // 角で一瞬隠れただけの相手を、まだ狙っている扱いにする時間

export function createBrain() {
  prepare();
  return {
    seen: 0, sight: 0, hidden: 0, holdLeft: 0, approachLeft: 0, strafe: 1, strafeLeft: 0, hop: false, targetId: null,
    lastSeen: null, blocked: false, // 最後に見た相手の位置と、直前に何かに止められたか
    path: [], planAge: 0, stuck: 0, // 今たどっている道
    deadEnd: null, // 相手の高さまで行けないときの、最も近づける所
    cornered: false, // その行き止まりに着いて、横に動きながら撃っている間
  };
}

const patrolPoint = (random) => { const [x, z, y = 0] = pick(WAYPOINTS, random); return { x, y, z }; };

function plan(bot, goal) {
  const brain = bot.brain;
  // 次の地点へ向かう途中なら、そこから先を引き直す。来た道へ戻る動きを防ぐ
  const next = brain.path[0];
  const via = next && Math.hypot(next.x - bot.x, next.z - bot.z) < 1.5 ? next : null;
  const path = findPath(via ?? bot, goal), end = path.at(-1);
  brain.deadEnd = end && Math.abs(end.y - goal.y) > RULES.stepHeight ? end : null;
  brain.path = via ? [via, ...path.slice(1)] : path;
  brain.planAge = 0;
  if (!via) brain.stuck = 0;
}

/** 道の次の地点へ1歩ぶん進む向きと、跳ぶかどうか。着いたか、進めずにあきらめたら null。 */
function follow(bot, dt) {
  const brain = bot.brain;
  while (brain.path.length && arrived(bot, brain.path[0])) { brain.path.shift(); brain.stuck = 0; }
  const next = brain.path[0];
  if (!next) return null;
  brain.stuck += dt;
  if (brain.stuck > 1.5) { brain.path = []; return null; }
  return { velocity: toward(bot, next, TRAVEL_SPEED, dt), jump: next.jump && next.y - bot.y > RULES.stepHeight };
}

/** 相手のほうを向いたまま、横に動く速さ。 */
function sidestep(bot, forward) {
  const side = bot.brain.strafe * 0.5, sin = Math.sin(bot.yaw), cos = Math.cos(bot.yaw);
  return { x: (cos * side - sin * forward) * RULES.walkSpeed, z: (-sin * side - cos * forward) * RULES.walkSpeed };
}

function turnTo(bot, yaw, dt) {
  const turn = Math.atan2(Math.sin(yaw - bot.yaw), Math.cos(yaw - bot.yaw));
  bot.yaw += turn * Math.min(1, dt * 10);
}

function visibleTarget(world, bot) {
  let best = null, bestDist = 35;
  const eye = [bot.x, eyeHeight(bot), bot.z];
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
  let velocity = { x: 0, z: 0 }, jump = false;
  brain.planAge += dt;
  brain.holdLeft -= dt;
  brain.approachLeft -= dt;

  if (target) {
    if (brain.targetId !== target.player.id) { brain.targetId = target.player.id; brain.seen = 0; }
    brain.seen += dt;
    brain.sight += dt; // 途切れずに見えている時間
    brain.hidden = 0;
    const p = target.player;
    brain.lastSeen = { x: p.x, y: p.y, z: p.z };
    bot.yaw = Math.atan2(-(p.x - bot.x), -(p.z - bot.z));
    bot.pitch = Math.atan2(target.aimY - eyeHeight(bot), Math.hypot(p.x - bot.x, p.z - bot.z));
    brain.strafeLeft -= dt;
    if (brain.strafeLeft <= 0) { brain.strafe = random() < 0.5 ? -1 : 1; brain.strafeLeft = 0.4 + random(); brain.hop = random() < 0.25; }
    // 高さが違う相手へは、撃ちながら階段や木箱を使って同じ高さへ向かう。上り始めたら途中でやめない
    // 狭い隙間からしか見えない相手へも、道を通って近づく
    const travel = brain.approachLeft > 0 || Math.abs(p.y - bot.y) > (brain.path.length ? 0.3 : 0.8);
    if (!travel) brain.path = [];
    else if (brain.planAge > REPLAN_SECONDS) plan(bot, brain.lastSeen);
    // 行き止まりのそばまで来たら、横へ動いて撃つ。境目で行き来して止まらないよう、大きく離れるまで戻らない
    const end = brain.deadEnd;
    brain.cornered = Boolean(end) && Math.hypot(end.x - bot.x, end.z - bot.z) < (brain.cornered ? 6 : 3);
    if (brain.cornered) brain.path = [];
    const step = travel && follow(bot, dt);
    if (step) ({ velocity, jump } = step);
    else { // 同じ高さか、これ以上近づく道がないとき
      const forward = target.dist > 14 && brain.holdLeft <= 0 ? 0.6 : 0;
      if (brain.cornered && brain.blocked) brain.strafe = -brain.strafe; // 壁に当たったら折り返す
      velocity = sidestep(bot, forward);
      // ときどき跳んで狙いを外す。近づく途中で木箱などに止められたら跳び越える
      jump = brain.hop || (forward > 0 && brain.blocked);
      if (bot.onGround) brain.hop = false;
    }
    // 見つけてから反応するまで少し待ち、狙いをぶらして、間隔を空けて撃つ
    if (brain.seen > 0.5 && random() < dt * 3) {
      const spread = 0.07;
      world.fire(bot.id, {
        yaw: bot.yaw + (random() - 0.5) * spread * 2,
        pitch: bot.pitch + (random() - 0.5) * spread,
      });
    }
    if (bot.weapon.ammo === 0) bot.weapon.startReload();
  } else if (brain.targetId !== null && brain.hidden < KEEP_SECONDS) {
    // 角に隠れたら、横に動く向きを返して、見える所へ戻る。階段などを上る途中なら、そのまま進む
    // 近づいたせいで隠れたのかもしれないので、しばらくは前に出ない
    if (brain.hidden === 0) {
      brain.strafe = -brain.strafe; brain.strafeLeft = 0.4 + random(); brain.holdLeft = 1.5;
      if (brain.sight < 0.3) brain.approachLeft = 2;
      brain.sight = 0;
    }
    brain.hidden += dt;
    ({ velocity, jump } = follow(bot, dt) ?? { velocity: sidestep(bot, 0), jump });
  } else {
    if (brain.targetId !== null) { brain.targetId = null; plan(bot, brain.lastSeen); } // 見失ったら、最後に見た所まで追う
    const step = follow(bot, dt);
    if (step) {
      ({ velocity, jump } = step);
      turnTo(bot, Math.atan2(-velocity.x, -velocity.z), dt);
      bot.pitch = 0;
    } else {
      plan(bot, patrolPoint(random)); // 着いても見つからなければ、巡回に戻る
    }
    if (bot.weapon.ammo < 4) bot.weapon.startReload();
  }

  const hit = stepBody(bot, velocity, jump, dt);
  brain.blocked = hit.x || hit.z;
}
