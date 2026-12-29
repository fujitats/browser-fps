// 試合の正本。命中・体力・得点・復活を決めるのはここだけ。
// 1人遊びでは自分の画面で、オンラインでは部屋を作った人の画面で動く。
import { RULES, Weapon, bulletDamage } from './rules.js';
import { SPAWNS } from './map.js';
import { scan } from './scan.js';
import { eyeHeight, rayMap, rayPlayer } from './physics.js';
import { scatter, spreadAngle } from './spread.js';
import { createBrain, thinkBot } from './bots.js';

const COLORS = [0xe2574c, 0x4c8fe2, 0x58c46b, 0xe2b44c, 0xb06ce0, 0x4cd0d0, 0xe27ab0, 0x9aa7bd];
const HISTORY_SECONDS = 1;
const MAX_REWIND = 0.4;

export class World {
  constructor({ random = Math.random } = {}) {
    this.random = random;
    this.players = new Map();
    this.time = 0;
    this.events = [];
    this.history = [];
    this.nextId = 1;
  }

  add(name, { bot = false } = {}) {
    const id = this.nextId++;
    const used = new Set([...this.players.values()].map((p) => p.color));
    const player = {
      id, name, bot,
      color: COLORS.find((c) => !used.has(c)) ?? COLORS[id % COLORS.length],
      x: 0, y: 0, z: 0, vy: 0, onGround: true, yaw: 0, pitch: 0, crouch: 0, sliding: false,
      hp: RULES.maxHp, alive: true, kills: 0, deaths: 0, life: 0, respawnAt: 0, guardUntil: 0, scanReadyAt: 0,
      weapon: new Weapon(bot ? 1 : 4),
      brain: null,
    };
    this.players.set(id, player);
    this.spawn(player);
    return player;
  }

  remove(id) { this.players.delete(id); }

  get humanCount() { return [...this.players.values()].filter((p) => !p.bot).length; }

  spawn(player) {
    // ほかの人から最も遠い出現地点を選ぶ
    let best = SPAWNS[0], bestScore = -1;
    for (const s of SPAWNS) {
      let nearest = 1000;
      for (const p of this.players.values()) {
        if (p !== player && p.alive) nearest = Math.min(nearest, Math.hypot(p.x - s[0], p.z - s[1]));
      }
      const score = nearest + this.random() * 4;
      if (score > bestScore) { best = s; bestScore = score; }
    }
    Object.assign(player, {
      x: best[0], y: 0, z: best[1], vy: 0, onGround: true,
      yaw: Math.atan2(best[0], best[1]), pitch: 0, crouch: 0, sliding: false, stepOffset: 0,
      hp: RULES.maxHp, alive: true, life: player.life + 1,
      guardUntil: player.life > 0 ? this.time + RULES.guardTime : 0, // 初めての出現では無敵にしない
    });
    if (player.bot) player.brain = createBrain(); // 倒される前にたどっていた道は捨てる
    player.weapon.refill();
  }

  /** 無敵の残り秒。0 なら無敵ではない。time は足し算でわずかにずれるので、5秒を超える分と、期限に残るかすかな分は消す。 */
  guardLeft(player) {
    const left = player.guardUntil - this.time;
    return player.alive && left > 1e-6 ? Math.min(RULES.guardTime, left) : 0;
  }

  /** 本人がクリックしたので無敵を終える。復活前の古い知らせは life で捨てる。 */
  dropGuard(id, life) {
    const p = this.players.get(id);
    if (p?.alive && life === p.life) p.guardUntil = 0;
  }

  /** 人の位置・向き・姿勢。復活前の古い知らせは life で捨てる。 */
  move(id, s) {
    const p = this.players.get(id);
    if (!p || !p.alive || s.life !== p.life) return;
    p.x = s.x; p.y = s.y; p.z = s.z; p.yaw = s.yaw; p.pitch = s.pitch;
    p.crouch = s.crouch; p.sliding = s.sliding; p.stepOffset = s.stepOffset ?? 0;
  }

  reload(id, life) {
    const p = this.players.get(id);
    if (p?.alive && life === p.life) p.weapon.startReload();
  }

  /** サーチ。射撃と同じく、使った位置を一緒に受け取り、そこからの距離で決める。結果は only の付いた知らせになり、その人だけに届く。 */
  scanFrom(id, pose) {
    const p = this.players.get(id);
    if (!p?.alive || pose.life !== p.life) return;
    this.move(id, pose);
    scan(this, p);
  }

  /** 人が撃つ。撃った位置を射撃と一緒に受け取るので、位置の知らせが捨てられていても正しい場所から判定する。 */
  shootFrom(id, shot) {
    const p = this.players.get(id);
    if (!p?.alive || shot.life !== p.life) return false;
    this.move(id, shot);
    return this.fire(id, shot);
  }

  positionAt(player, time) {
    for (let i = this.history.length - 1; i >= 0; i--) {
      const a = this.history[i];
      if (a.time > time) continue;
      const pa = a.positions.get(player.id);
      const b = this.history[i + 1];
      const pb = b?.positions.get(player.id);
      if (!pa || pa.life !== player.life) return player;
      if (!pb || pb.life !== player.life) return pa;
      const k = (time - a.time) / (b.time - a.time || 1);
      return { x: pa.x + (pb.x - pa.x) * k, y: pa.y + (pb.y - pa.y) * k, z: pa.z + (pb.z - pa.z) * k,
        crouch: pa.crouch + (pb.crouch - pa.crouch) * k };
    }
    return player;
  }

  /** scoped なら残弾をすべて使い、その威力を合わせた1発を撃つ。viewTime は撃った人の画面に映っていた時刻。相手をその時点の位置と姿勢に戻して判定する。 */
  fire(id, { yaw, pitch, viewTime = this.time, scoped = false }) {
    const shooter = this.players.get(id);
    if (!shooter?.alive) return false;
    shooter.guardUntil = 0; // 無敵のまま撃てないよう、クリックの知らせがなくてもここで終える。ボットもここを通る
    const bullets = shooter.weapon.tryFire(0.25, scoped);
    if (!bullets) return false;
    const origin = [shooter.x, eyeHeight(shooter), shooter.z];
    const dir = scatter(yaw, pitch, spreadAngle(shooter.weapon.shotHeat, shooter), this.random);
    const rewound = Math.max(this.time - MAX_REWIND, Math.min(this.time, viewTime));
    let dist = rayMap(origin, dir), victim = null, head = false;
    for (const p of this.players.values()) {
      if (p === shooter || !p.alive) continue;
      const hit = rayPlayer(origin, dir, this.positionAt(p, rewound));
      if (hit.dist < dist) { dist = hit.dist; victim = p; head = hit.head; }
    }
    this.events.push({ type: 'shot', by: id, from: origin, to: origin.map((v, i) => v + dir[i] * dist), scoped, bullets });
    if (victim) this.damage(shooter, victim, head, bulletDamage(head, dist) * bullets);
    return true;
  }

  damage(shooter, victim, head, amount) {
    if (this.guardLeft(victim) > 0) return;
    victim.hp = Math.max(0, victim.hp - amount);
    this.events.push({ type: 'hit', by: shooter.id, target: victim.id, head, amount,
      from: [shooter.x, eyeHeight(shooter), shooter.z] });
    if (victim.hp > 0) return;
    victim.alive = false;
    victim.deaths += 1;
    victim.respawnAt = this.time + RULES.respawnDelay;
    shooter.kills += 1;
    this.events.push({ type: 'kill', by: shooter.id, target: victim.id, byName: shooter.name, targetName: victim.name });
  }

  update(dt) {
    this.time += dt;
    for (const p of this.players.values()) {
      p.weapon.update(dt);
      if (!p.alive) {
        if (this.time >= p.respawnAt) this.spawn(p);
      } else if (p.bot) {
        thinkBot(this, p, dt);
      }
    }
    this.history.push({
      time: this.time,
      positions: new Map([...this.players.values()].map((p) => [p.id, { x: p.x, y: p.y, z: p.z, crouch: p.crouch, life: p.life }])),
    });
    while (this.history.length && this.history[0].time < this.time - HISTORY_SECONDS) this.history.shift();
  }

  takeEvents() {
    const events = this.events;
    this.events = [];
    return events;
  }

  snapshot() {
    return {
      time: this.time,
      players: [...this.players.values()].map((p) => ({
        id: p.id, name: p.name, bot: p.bot, color: p.color,
        x: p.x, y: p.y, z: p.z, yaw: p.yaw, pitch: p.pitch, crouch: p.crouch, sliding: p.sliding,
        hp: p.hp, alive: p.alive, kills: p.kills, deaths: p.deaths, life: p.life,
        guard: this.guardLeft(p),
        respawnIn: p.alive ? 0 : Math.min(RULES.respawnDelay, Math.max(0, p.respawnAt - this.time)), // 足し算の誤差で3秒を超え、「4秒後」と出ないようにする
      })),
    };
  }
}
