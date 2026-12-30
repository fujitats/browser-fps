// JS 版の計算を実際に動かし、Godot 版のテストが突き合わせる「正解の記録」を作る。
// 使い方: node tools/golden.mjs   （書き出し先: godot/tests/golden/golden.json）
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { registerHooks } from 'node:module';

// 地形は Godot 版だけのもの(広さが JS 版の約2倍)。godot/tests/export_arena.gd が書き出した記録を、JS 版の計算が読む js/core/map.js の代わりに渡す。
// js/ のファイルは変えない。動き・弾・道・ボットの計算は、今までどおり JS 版のものを、Godot 版の地形の上で動かして突き合わせる。
const ARENA = readFileSync(new URL('../godot/tests/golden/arena.json', import.meta.url), 'utf8');
registerHooks({ load: (url, context, next) => (url.endsWith('/js/core/map.js')
  ? { format: 'module', shortCircuit: true, source: `const arena = ${ARENA};
export const HALF = arena.half, SPAWNS = arena.spawns, WAYPOINTS = arena.waypoints;
export const BOXES = arena.boxes.map((b) => ({ min: b.slice(0, 3), max: b.slice(3, 6), color: b[6] }));` }
  : next(url, context)) });
const { BOXES, HALF, SPAWNS, WAYPOINTS } = await import('../js/core/map.js');
const { RULES, Weapon } = await import('../js/core/rules.js');
const { BODY, eyeHeight, fits, lookDir, rayMap, rayPlayer, standsOnGround, stepBody } = await import('../js/core/physics.js');
const { newMotion, stepPlayer } = await import('../js/core/movement.js');
const { SCAN } = await import('../js/core/scan.js');
const { scatter, spreadAngle } = await import('../js/core/spread.js');
const { findPath } = await import('../js/core/nav.js');
const { INTERP_DELAY, SnapshotBuffer } = await import('../js/core/interpolation.js');
const { World } = await import('../js/core/world.js');
const { createBrain, thinkBot } = await import('../js/core/bots.js');
const { VERSION, cleanName, parseGuestMessage } = await import('../js/core/protocol.js');
const { normalizeCode } = await import('../js/net/peer.js');
const { recipes, sounds } = await import('../js/view/audio.js');
const { Mixer } = await import('../js/view/mixer.js');
const { footing } = await import('../js/view/footing.js');
const { Soundscape } = await import('../js/view/soundscape.js');
const { HurtFrom } = await import('../js/view/hurtfrom.js');
const { becameReady, blinkAbility, scanAbility } = await import('../js/view/ability.js');

/**
 * 弾1発の威力。スコープの一発の値と、距離による減り方(0m から滑らかに減り、スコープの一発は同じ曲線を距離だけ引き伸ばす)は Godot 版だけの決まりで、godot/core/rules.gd と合わせる。
 * js/ は変えず、記録を作る間だけ射撃の威力を差し替える。ほかの動きは、今までどおり JS 版と突き合わせられる。
 */
const SCOPED_BODY_DAMAGE = 5, SCOPED_HEAD_DAMAGE = 10, SCOPED_FALLOFF_STRETCH = 2;
const { falloffStart: _start, ...SHARED_RULES } = RULES; // Godot 版に、減り始める距離の数値はない
/** 1ラウンドの長さ(秒)。Godot 版だけの決まりで、godot/core/round_clock.gd と合わせる。 */
const ROUND_SECONDS = 300;
/** 部屋に入れる人の数と、ボットの数。広いマップに合わせた Godot 版だけの決まりで、godot/core/rules.gd と合わせる。 */
const GODOT_RULES = { ...SHARED_RULES, maxHumans: 8, soloBots: 7, roomBots: 3 };
function godotDamage(head, distance, scoped) {
  const [body, top, stretch] = scoped ? [SCOPED_BODY_DAMAGE, SCOPED_HEAD_DAMAGE, SCOPED_FALLOFF_STRETCH] : [RULES.bodyDamage, RULES.headDamage, 1];
  const full = head ? top : body;
  const k = Math.max(0, Math.min(1, distance / (RULES.falloffEnd * stretch)));
  return Math.round(full * (1 - k * k * (3 - 2 * k) * (1 - RULES.falloffMin)));
}
const { range: _, ...GODOT_SCAN } = SCAN; // Godot 版のサーチに、届く距離の数値はない
/** 倒された人の分身。数は倒されたときの順位と同じ。これも Godot 版だけの決まりで、godot/core/clone.gd と合わせる。 */
const CLONE = { limit: 4, hp: RULES.maxHp, name: (owner) => `${owner}の分身` };
/** 得点の表の上から何番目か。godot/core/ranking.gd と同じ。 */
const placeOf = (who, players) => 1 + players.filter((p) => p !== who && !p.owner && (p.kills - who.kills || who.deaths - p.deaths || who.id - p.id) > 0).length;
/** 分身を出す場所。godot/core/clone_spots.gd と同じ順に同じ計算をする。 */
const CLONE_AWAY = 12, CLONE_GAP = 1.6, CLONE_STEPS = 5;
function cloneSpots(fallen, count, others, random) {
  const width = BODY.radius * 2, dt = 1 / 60, speed = CLONE_GAP / CLONE_STEPS / dt;
  const flat = (x, z) => Math.sqrt(x * x + z * z), far = (x, z) => flat(x - fallen.x, z - fallen.z) >= CLONE_AWAY;
  const comeNear = (place, p) => { place.nearest = Math.min(place.nearest, flat(p.x - place.x, p.z - place.z)); };
  const places = SPAWNS.map(([x, z]) => ({ x, z, nearest: 1000, used: 0 })).filter((p) => far(p.x, p.z)), spots = [];
  for (const place of places) for (const p of others) comeNear(place, p);
  const walk = (from, [wx, wz]) => {
    const to = { ...from, vy: 0, stepOffset: 0 }, goal = { x: from.x + wx * CLONE_GAP, z: from.z + wz * CLONE_GAP };
    if (Math.max(Math.abs(goal.x), Math.abs(goal.z)) > HALF - BODY.radius) return null;
    for (let i = 0; i < CLONE_STEPS; i++) {
      const hit = stepBody(to, { x: wx * speed, z: wz * speed }, false, dt);
      if (hit.x || hit.z || !to.onGround) return null;
    }
    return Object.assign(to, goal);
  };
  const openSpot = (at) => {
    const start = { x: at.x, y: 0, z: at.z, vy: 0, crouch: 0, stepOffset: 0, onGround: true, cell: [0, 0] }, queue = [start], seen = new Set(['0,0']);
    for (const from of queue) { // 調べながら後ろに足していく
      if (far(from.x, from.z) && ![...spots, ...others].some((q) => Math.abs(from.x - q.x) < width && Math.abs(from.z - q.z) < width && Math.abs(from.y - q.y) < BODY.height)) return from;
      for (const way of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const cell = [from.cell[0] + way[0], from.cell[1] + way[1]];
        if (seen.has(`${cell}`)) continue;
        const to = walk(from, way);
        if (to) { seen.add(`${cell}`); queue.push({ ...to, cell }); }
      }
    }
    return null;
  };
  while (spots.length < count && places.length) {
    let best = null, bestScore = 0;
    for (const place of places) {
      const score = place.nearest + random() * 4;
      if (!best || place.used < best.used || (place.used === best.used && score > bestScore)) { best = place; bestScore = score; }
    }
    const spot = openSpot(best);
    if (!spot) { places.splice(places.indexOf(best), 1); continue; } // 周りが埋まっているので、別の地点で選び直す
    best.used += 1;
    const { x, y, z } = spot;
    spots.push({ x, y, z });
    for (const place of places) comeNear(place, spots.at(-1));
  }
  return spots;
}
class GodotWorld extends World {
  fallen = new Map();
  clonesOf(id) { return [...this.players.values()].filter((p) => p.owner === id); }
  fire(id, shot) {
    const shooter = this.players.get(id), seen = shot.viewTime ?? this.time, rewound = Math.max(this.time - 0.4, Math.min(this.time, seen));
    const eye = [shooter.x, eyeHeight(shooter), shooter.z], look = lookDir(shot.yaw, shot.pitch);
    // 分身の弾は、持ち主と、同じ持ち主の分身をすり抜ける。まだ画面にいなかった分身と、目が体の中にある自分の分身にも当てない
    const solid = [...(this.credit ?? this.players)].filter(([other, p]) => !(shooter.owner && other !== id && (other === shooter.owner || p.owner === shooter.owner)) && (!p.owner || (seen >= p.bornAt && !(p.owner === id && rayPlayer(eye, look, this.positionAt(p, rewound)).dist === 0))));
    const world = Object.create(this, { players: { value: new Map(solid) }, credit: { value: this.credit ?? this.players }, firing: { value: true } });
    return super.fire.call(world, id, shot);
  }
  /** サーチも Godot 版だけの決まりで、距離に限りがない。使えたときの結果だけを、生きている相手全員に差し替える。 */
  scanFrom(id, pose) {
    const from = this.events.length;
    super.scanFrom(id, pose);
    const result = this.events.slice(from).find((e) => e.type === 'scan');
    if (!result?.marks) return;
    const found = [...this.players.values()].filter((p) => p.id !== id && p.owner !== id && p.alive);
    result.marks = found.map((p) => ({ id: p.id, life: p.life, x: p.x, y: p.y, z: p.z, crouch: p.crouch }));
    this.events.splice(from, Infinity, result, ...found.filter((p) => !p.bot).map((p) => ({ type: 'scanned', only: p.id })));
  }
  damage(shooter, victim, head, amount) {
    if (this.firing) {
      const { from, to, bullets, scoped } = this.events.at(-1); // 威力を決める直前に、この射撃の知らせが積まれている
      amount = godotDamage(head, Math.hypot(...to.map((v, i) => v - from[i])), scoped) * bullets;
    }
    const kills = shooter.kills, place = placeOf(victim, [...(this.credit ?? this.players).values()]); // 得点が入る前の順位
    super.damage(shooter, victim, head, amount);
    if (shooter.kills === kills) return; // 倒していない
    shooter.kills = kills;
    if (victim.owner) this.events.at(-1).clone = true;
    else ((this.credit ?? this.players).get(shooter.owner) ?? shooter).kills += 1; // 分身が倒した分は、持ち主の得点になる
    if (!victim.owner) this.fallen.set(victim.id, { x: victim.x, y: victim.y, z: victim.z, place });
    if (victim.owner) victim.respawnAt = Infinity; // 分身は復活しない
    this.resetScan(shooter); // 倒した本人だけ。分身が倒しても、持ち主の待ち時間はそのまま
  }
  /** 分身と持ち主、同じ持ち主の分身どうしは、互いを狙わない。相手だけが見える世界で考えさせる。 */
  update(dt) {
    this.time += dt;
    for (const p of this.players.values()) {
      p.weapon.update(dt);
      if (!p.alive) { if (this.time >= p.respawnAt) this.spawn(p); continue; }
      if (!p.bot) continue;
      if (p.crouch > 0 && fits(p, 0)) p.crouch = 0;
      const foes = new Map([...this.players].filter(([id, q]) => q === p || (id !== p.owner && q.owner !== p.id && !(p.owner && q.owner === p.owner))));
      thinkBot(Object.create(this, { players: { value: foes }, credit: { value: this.players } }), p, dt);
    }
    this.settleClones();
    this.remember();
  }
  settleClones() {
    for (const p of [...this.players.values()]) if (p.owner && !p.alive) this.players.delete(p.id);
    for (const [id, at] of this.fallen) {
      const owner = this.players.get(id);
      for (const old of this.clonesOf(id)) this.players.delete(old.id);
      for (const spot of cloneSpots(at, Math.min(at.place, CLONE.limit), [...this.players.values()].filter((p) => p.alive), () => this.random())) this.addClone(owner, spot);
    }
    this.fallen.clear();
  }
  addClone(owner, at) {
    const clone = { ...owner, ...at, yaw: Math.atan2(at.x, at.z), id: this.nextId++, name: CLONE.name(owner.name), bot: true, owner: owner.id, bornAt: this.time, pitch: 0, vy: 0, sliding: false, stepOffset: 0, crouch: 0, onGround: true, hp: CLONE.hp, alive: true, kills: 0, deaths: 0, life: 1, respawnAt: 0, guardUntil: this.time + RULES.guardTime, scanReadyAt: 0, // 復活後と同じ無敵
      weapon: new Weapon(1), brain: createBrain() };
    this.players.set(clone.id, clone);
  }
  /** 過去の位置の記録。World.update() の後半と同じ。 */
  remember() {
    this.history.push({ time: this.time, positions: new Map([...this.players.values()].map((p) => [p.id, { x: p.x, y: p.y, z: p.z, crouch: p.crouch, life: p.life }])) });
    while (this.history.length && this.history[0].time < this.time - 1) this.history.shift();
  }
  spawn(player) {
    super.spawn(player);
    this.resetScan(player);
  }
  /** 復活したときと、自分で相手を倒したときは、サーチの待ち時間が消え、本人に残り0秒を知らせる。これも Godot 版だけの決まり。 */
  resetScan(player) {
    if (player.scanReadyAt === 0) return; // 前に消してから使っていない。期限が過ぎていても、使っていれば知らせる
    player.scanReadyAt = 0;
    this.events.push({ type: 'scan', only: player.id, wait: 0, marks: null });
  }
}

/** 32ビットの乱数(mulberry32)。Godot 側の tests/seeded_random.gd と同じ列になる。 */
function seeded(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), a | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const num = (v) => (Number.isFinite(v) ? v : null); // JSON に無限大はないので null にする

// ---- 動き ----
const KEEP = ['x', 'y', 'z', 'vy', 'crouch', 'stepOffset', 'slideSpeed', 'blinkWait'];
const FLAGS = ['onGround', 'sprinting', 'sliding'];
const record = (b) => [...KEEP.map((k) => b[k]), ...FLAGS.map((k) => (b[k] ? 1 : 0))];
const NONE = { forward: 0, side: 0, yaw: 0, pitch: 0, jump: false, sprint: false, crouch: false };

/** segments = [{ frames, ...入力 }]。every フレームごとの体の状態を残す。 */
function run(name, start, segments, { rate = 60, every = 1 } = {}) { // 秒数は JSON を通すと最後の桁が変わりうるので、1秒あたりの回数で残す
  const dt = 1 / rate;
  const body = { x: start[0], y: start[1], z: start[2], ...newMotion() }, samples = [];
  let frame = 0;
  const full = segments.map((s) => ({ ...NONE, ...s }));
  for (const s of full) for (let i = 0; i < s.frames; i++) {
    stepPlayer(body, s, dt);
    if (++frame % every === 0) samples.push(record(body));
  }
  return { name, start, rate, every, segments: full, samples };
}
const W = { forward: 1 }, RUN = { forward: 1, sprint: true };
const movement = [
  run('歩く', [0, 0, -18], [{ frames: 30, ...W }]),
  run('斜めに歩いても速くならない', [0, 0, -18], [{ frames: 30, forward: 1, side: 1, yaw: 0.7 }]),
  run('ダッシュ', [-18, 0, 18], [{ frames: 40, ...RUN }]),
  run('しゃがみ歩き', [-18, 0, 18], [{ frames: 40, ...W, crouch: true }, { frames: 20 }]),
  run('ジャンプ', [-18, 0, 18], [{ frames: 1, jump: true }, { frames: 60 }]),
  run('ダッシュジャンプは着地まで勢いが続く', [-18, 0, 18], [{ frames: 10, ...RUN }, { frames: 2, ...RUN, jump: true }, { frames: 60, ...W }]),
  run('スライディング', [-18, 0, 18], [{ frames: 10, ...RUN }, { frames: 90, ...RUN, crouch: true }, { frames: 20 }]),
  run('空中で押して着地で滑り出す', [-18, 0, 18], [{ frames: 10, ...RUN }, { frames: 1, ...RUN, jump: true }, { frames: 10, ...RUN }, { frames: 90, ...W, crouch: true }]),
  run('続けて滑れない', [-18, 0, 18], [{ frames: 10, ...RUN }, { frames: 20, ...RUN, crouch: true }, { frames: 5, ...RUN }, { frames: 40, ...RUN, crouch: true }]),
  ...[['前', { yaw: 0 }], ['後ろ', { forward: -1 }], ['右', { side: 1 }], ['左上', { side: -1, pitch: 0.6 }], ['真上', { pitch: 1.5 }], ['下', { pitch: -1 }]].map(([n, how]) =>
    run(`ブリンク(${n})`, [-18, 0, 0], [{ frames: 1, jump: true }, { frames: 15 }, { frames: 1, jump: true, ...how }, { frames: 150, ...how }])),
  run('細かい刻みのブリンク', [-18, 0, 0], [{ frames: 2, jump: true }, { frames: 40 }, { frames: 2, jump: true, pitch: 0.5 }, { frames: 200, pitch: 0.5 }], { rate: 144 }),
  run('階段を上って橋を渡る', [-9, 0, 12.2], [{ frames: 100, ...W }, { frames: 60, ...W, yaw: 0.2 }, { frames: 120, ...RUN, yaw: -Math.PI / 2 }]),
  run('2階の踊り場から屋上へ上がる', [-15.75, 3.3, 3.6], [{ frames: 90, ...W }, { frames: 40, ...W, yaw: -Math.PI / 2 }]),
  run('離れの上から屋上へ上がる', [-13.2, 3.3, -11.8], [{ frames: 90, ...W, yaw: Math.PI }]),
  run('低い通路をしゃがんで通り、出るまで立てない', [-5.5, 0, -10], [{ frames: 60, ...W, yaw: -Math.PI / 2, crouch: true }, { frames: 200, ...W, yaw: -Math.PI / 2 }]),
  run('木箱に跳び乗る', [-3, 0, 2.5], [{ frames: 1, ...W, jump: true }, { frames: 60, ...W }]),
  run('天井に当たる', [-11, 0, 0], [{ frames: 1, jump: true }, { frames: 12 }, { frames: 1, jump: true, pitch: 1.5 }, { frames: 60, pitch: 1.5 }]),
];
{ // でたらめな入力。場所と操作の組み合わせを広く通す
  const random = seeded(7);
  const starts = [...SPAWNS.map(([x, z]) => [x, 0, z]), [-10, 0, 0], [-9.5, 3.3, 0], [0, 3.3, 0], [9, 0, 6.5], [-9.5, 6.6, 2.5]];
  const rates = [60, 60, 45, 144];
  for (let n = 0; n < 48; n++) {
    let yaw = random() * 7 - 3.5;
    const segments = Array.from({ length: 40 }, () => {
      yaw += (random() - 0.5) * 2;
      return { frames: 1 + Math.floor(random() * 30), forward: random() < 0.75 ? 1 : random() < 0.5 ? 0 : -1, side: [-1, 0, 0, 1][Math.floor(random() * 4)],
        yaw, pitch: (random() - 0.4) * 2.4, jump: random() < 0.35, sprint: random() < 0.6, crouch: random() < 0.35 };
    });
    movement.push(run(`でたらめな操作 ${n + 1}`, starts[n % starts.length], segments, { rate: rates[n % rates.length], every: 25 }));
  }
}

// ---- 弾と武器 ----
const random = seeded(11);
const spot = () => [(random() - 0.5) * (HALF * 2 - 2), random() * 5, (random() - 0.5) * (HALF * 2 - 2)];
const rays = Array.from({ length: 400 }, () => {
  const from = spot(), dir = scatter(random() * 7, random() * 2 - 1, 0, random);
  return { from, dir, dist: rayMap(from, dir) };
});
const targets = Array.from({ length: 300 }, () => {
  const p = { x: (random() - 0.5) * 4, y: random(), z: -3 - random() * 10, crouch: random() < 0.5 ? 0 : random() };
  const from = [0, 1.6, 0], to = [p.x + (random() - 0.5), p.y + random() * 2, p.z];
  const length = Math.hypot(...to.map((v, i) => v - from[i])), dir = to.map((v, i) => (v - from[i]) / length);
  const hit = rayPlayer(from, dir, p);
  return { p, from, dir, dist: num(hit.dist), head: hit.head };
});
const damage = [0, 2, 5, 10, 15, 20, 27.5, 30, 33, 39.9, 40, 60, 79.9, 80, 100].map((d) => [d, godotDamage(false, d, false), godotDamage(true, d, false), godotDamage(false, d, true), godotDamage(true, d, true)]);

const actions = [], weaponRandom = seeded(3);
for (const burst of [1, 4]) {
  const weapon = new Weapon(burst), steps = [];
  for (let i = 0; i < 500; i++) {
    const dt = 0.01 + weaponRandom() * 0.09, roll = weaponRandom();
    const act = roll < 0.6 ? 'fire' : roll < 0.62 ? 'all' : roll < 0.64 ? 'reload' : 'wait';
    const grace = weaponRandom() < 0.5 ? 0 : 0.25;
    weapon.update(dt);
    const result = act === 'fire' || act === 'all' ? weapon.tryFire(grace, act === 'all') : act === 'reload' ? Number(weapon.startReload()) : 0;
    steps.push([dt, act, grace, result, weapon.ammo, weapon.reloadLeft, weapon.heat, weapon.shotHeat]);
  }
  actions.push({ burst, steps });
}

const poses = [[0, 0, -18, 0, false], [0, 0, -18, 1, false], [0, 0, -18, 0.5, false], [0, 0, -18, 1, true], [0, 1, -18, 0, false], [-9.5, 3.3, 0, 0, false], [-3, 1, 0, 1, false]]
  .map(([x, y, z, crouch, sliding]) => ({ x, y, z, crouch, sliding, stepOffset: 0 }));
const spread = poses.flatMap((pose) => [0, 0.125, 0.5, 1].map((heat) => ({ pose, heat, ground: standsOnGround(pose), angle: spreadAngle(heat, pose) })));
const eyes = [[0, 0], [1, 0], [0.5, 0.3], [0, 0.6], [1, -0.6]].map(([crouch, stepOffset]) => [crouch, stepOffset, eyeHeight({ y: 2, crouch, stepOffset })]);
const scatterRandom = seeded(5);
const scatters = Array.from({ length: 60 }, (_, i) => {
  const yaw = i * 0.37 - 9, pitch = Math.sin(i) * 1.4, angle = (i % 6) * 0.015;
  return { yaw, pitch, angle, dir: scatter(yaw, pitch, angle, scatterRandom) };
});

// ---- 名前 ----
// JS の trim が取り除く空白すべてと、似ていても取り除かない文字(ゼロ幅の空白など)
const spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0xa0, 0x1680, ...Array.from({ length: 11 }, (_, i) => 0x2000 + i), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff];
const names = ['', '名前', '  a\tb\n ', '\u0001名\u007f前', '\u0001\u3000 ', 'あいうえおかきくけこさしすせそ', '\u3000あいうえおかきくけこさ\u3000しす', '😀'.repeat(7), '名😀前',
  ...[...spaces, 0x85, 0x180e, 0x200b, 0x2060].map((c) => String.fromCodePoint(c)).flatMap((c) => [c + c, `${c}名${c}前${c}`])].map((name) => [name, cleanName(name)]);

// ---- オンラインの知らせ ----
// 参加者から届く知らせの検査。[届いたもの, 検査の答え]。1欄ずつ壊して、どれを断るかまで比べる
const goodPose = { x: 1.5, y: 3.3, z: -18, yaw: 7, pitch: -0.4, crouch: 0.5, sliding: true, stepOffset: -0.2, life: 3 };
const broken = { x: [HALF - 1, -1e9, '1', null], y: [-0.1, 20.1], z: [99], yaw: [2e6], pitch: [1.7, true], crouch: [1.1, -0.1], sliding: [1, null], stepOffset: [null, 0.7, 'a'], life: [1.5, '1', null] };
const guestMessages = [{}, { type: 'unknown' }, { type: 3 }, { type: 'hello' }, { type: 'hello', version: 'x', name: 5 }, { type: 'hello', version: VERSION, name: ' 名前\u0001 ' },
  ...['reload', 'unguard'].flatMap((type) => [{ type, life: 2 }, { type }, { type, life: 1.5 }, { type, life: '2' }]),
  ...['state', 'scan', 'fire'].flatMap((type) => {
    const good = { type, ...goodPose, ...(type === 'fire' ? { viewTime: 12.5, scoped: false } : {}) }, { stepOffset, ...older } = good;
    return [good, { ...good, extra: 1 }, older, ...Object.entries(broken).flatMap(([key, values]) => values.map((v) => ({ ...good, [key]: v })))];
  }),
  ...[{ viewTime: -1 }, { viewTime: null }, { scoped: 1 }].map((bad) => ({ type: 'fire', ...goodPose, viewTime: 1, scoped: true, ...bad })),
].map((m) => [m, parseGuestMessage(m)]);
if (guestMessages.filter((m) => m[1]).length < 10 || guestMessages.filter((m) => !m[1]).length < 40) throw new Error('知らせの検査の記録に、通るものと断るものの両方がそろっていません。');
const codes = ['', 'abc234', ' ABC-234 ', 'ABC23', 'ABC2345', 'あABC234', 'ａｂｃ２３４'].map((text) => [text, normalizeCode(text)]);
/** 部屋の親が配るものの、実際の試合での形。出来事は種類ごとに1つずつ。 */
function hostMessages() {
  const world = new GodotWorld({ random: seeded(31) }), a = world.add('親'), b = world.add('参加者'), seen = new Map();
  world.add('ボット1', { bot: true });
  for (let i = 0; i < 3; i++) world.update(1 / 60);
  const at = (p, x) => ({ x, y: 0, z: -18, yaw: x < 0 ? -Math.PI / 2 : Math.PI / 2, pitch: Math.atan2(-0.7, 10), crouch: 0, sliding: false, stepOffset: 0, life: p.life });
  world.move(b.id, at(b, 5));
  world.update(1 / 60);
  world.scanFrom(a.id, at(a, -5));
  world.scanFrom(a.id, at(a, -5));
  world.shootFrom(a.id, { ...at(a, -5), pitch: 0, viewTime: world.time, scoped: true }); // 倒した知らせも出るよう、頭を狙う
  const events = [...world.takeEvents(), { type: 'joined', name: '参加者' }, { type: 'left', name: '参加者' }];
  for (const e of events) seen.set(e.type + (e.marks === null), e);
  if (seen.size !== 8) throw new Error(`部屋の親が配る出来事がそろっていません: ${[...seen.keys()]}`);
  // ラウンドと、全体の合計は Godot 版だけのもの。最初のラウンドなので、合計はラウンドの分と同じ
  const snapshot = world.snapshot(), players = snapshot.players.map((p) => ({ ...p, totalKills: p.kills, totalDeaths: p.deaths }));
  return { snapshot: { ...snapshot, players, round: { number: 1, resting: false, left: ROUND_SECONDS - world.time } }, events: [...seen.values()] };
}

// ---- 倒した記録(左上) ----
/** js/view/hud.js をブラウザなしで動かすための、中身だけの要素。使う機能だけを持つ。 */
class FakeElement {
  constructor() { this.children = []; this.parent = null; this.textContent = ''; this.attributes = {}; this.style = { setProperty: (name, value) => { this.style[name] = value; } }; }
  setAttribute(name, value) { this.attributes[name] = value; }
  append(...items) { for (const item of items) { if (item instanceof FakeElement) item.parent = this; this.children.push(item); } }
  replaceChildren(...items) { this.children = []; this.append(...items); }
  remove() { if (this.parent) this.parent.children = this.parent.children.filter((c) => c !== this); this.parent = null; }
  get firstChild() { return this.children[0]; }
}
async function killLog() {
  // 文は main.js が作る。画面なしでは動かせないので、書かれている式をそのまま取り出して使う
  const source = readFileSync(new URL('../js/main.js', import.meta.url), 'utf8').match(/hud\.feed\((`[^`]*倒しました[^`]*`)\)/);
  if (!source) throw new Error('js/main.js に、倒した記録の文(hud.feed)が見つかりません。killLog() を今の書き方に合わせてください。');
  const sentence = new Function('e', `return ${source[1]}`);
  const elements = new Map(), timers = [], realTimeout = globalThis.setTimeout;
  let clock = 0;
  globalThis.document = { createElement: () => new FakeElement(),
    getElementById: (id) => { if (!elements.has(id)) elements.set(id, new FakeElement()); return elements.get(id); } };
  globalThis.setTimeout = (run, ms) => { timers.push({ at: clock + ms / 1000, run }); };
  try {
    const { Hud } = await import('../js/view/hud.js');
    const hud = new Hud(), random = seeded(13), steps = [], fighters = ['自分', 'ボット1', 'ボット2', 'プレイヤー', '名 前'];
    for (let i = 0; i < 200; i++) {
      const dt = random() * (i % 40 < 20 ? 0.8 : 10); // 続けて倒す所(行数の上限)と、間の空く所(時間で消える)
      clock += dt;
      for (const t of timers.filter((t) => t.at <= clock)) { timers.splice(timers.indexOf(t), 1); t.run(); }
      const by = fighters[Math.floor(random() * 5)], target = fighters[Math.floor(random() * 5)], kill = random() < 0.7;
      if (kill) hud.feed(sentence({ byName: by, targetName: target }));
      steps.push([dt, kill ? by : null, target, elements.get('feed').children.map((li) => li.textContent)]);
    }
    const most = Math.max(...steps.map((s) => s[3].length));
    if (most < 5 || !steps.some((s) => !s[3].length)) throw new Error('倒した記録に、行が上限まで積まれる所と、全部消える所がありません。');
    return steps;
  } finally {
    globalThis.setTimeout = realTimeout;
    delete globalThis.document;
  }
}

// ---- 撃たれた向き ----
/** 1手ごとに [経過秒, 目の位置, 向き, 撃たれた分 [撃った人, 位置, 威力], 出ている分 [向き, 濃さ, 太さ, 真上か真下か, 高い所から = 1・低い所から = -1]]。 */
function hurtFrom() {
  globalThis.document = { createElementNS: () => new FakeElement() };
  try {
    const root = new FakeElement(), marks = new HurtFrom(root), random = seeded(17), steps = [];
    const near = (v, by) => v + (random() - 0.5) * by;
    for (let i = 0; i < 400; i++) {
      const dt = random() * 0.25, eye = [near(0, 40), random() * 8, near(0, 40)], yaw = near(0, 14), hits = [];
      while (random() < 0.4) hits.push([1 + Math.floor(random() * 4), random() < 0.3 ? [near(eye[0], 1), near(eye[1], 3), near(eye[2], 1)] : [near(0, 40), random() * 8, near(0, 40)], 1 + Math.floor(random() * 90)]);
      for (const hit of hits) marks.add(...hit);
      marks.update(eye, yaw, dt);
      steps.push([dt, eye, yaw, hits, root.children.map(({ style, attributes }) => {
        const names = attributes.class.split(' ');
        return [Number(style.transform.match(/^rotate\((.*)rad\)$/)?.[1] ?? 0), style.opacity, style['--width'], names.includes('here') ? 1 : 0, names.includes('high') ? 1 : names.includes('low') ? -1 : 0];
      })]);
    }
    const shown = steps.flatMap((s) => s[4]);
    for (const here of [0, 1]) for (const rise of [-1, 0, 1]) if (!shown.some((m) => m[3] === here && m[4] === rise)) throw new Error('撃たれた向きの記録に、出ない形があります。hurtFrom() の場面を足してください。');
    return steps;
  } finally {
    delete globalThis.document;
  }
}

// ---- 能力のアイコン ----
/** 1手ごとに [能力, 生きているか, 待ち時間, 効果の残り, 状態, 縁の割合, 秒数, 使える回数(なければ -1), 使えるようになった瞬間か]。 */
const abilityRandom = seeded(19), before = {};
const abilities = Array.from({ length: 300 }, () => {
  const name = abilityRandom() < 0.5 ? 'scan' : 'blink', alive = abilityRandom() < 0.8;
  const wait = abilityRandom() < 0.4 ? 0 : abilityRandom() * (name === 'scan' ? SCAN.interval : RULES.blinkInterval), effect = name === 'scan' && abilityRandom() < 0.4 ? abilityRandom() * SCAN.showTime : 0;
  const now = name === 'scan' ? scanAbility({ alive, wait, effect }) : blinkAbility({ alive, wait }), ready = becameReady(before[name], now);
  before[name] = now;
  return [name, alive, wait, effect, now.state, now.fill, now.seconds, now.uses ?? -1, ready];
});

// ---- ボットの道 ----
const paths = [];
for (let i = 0; i < WAYPOINTS.length; i += 1) {
  const [ax, az, ay] = WAYPOINTS[i], [bx, bz, by] = WAYPOINTS[(i * 17 + 5) % WAYPOINTS.length];
  const from = { x: ax, y: ay, z: az }, to = { x: bx, y: by, z: bz };
  paths.push({ from: [ax, ay, az], to: [bx, by, bz], path: findPath(from, to).map((p) => [p.x, p.y, p.z, p.jump ? 1 : 0]) });
}
paths.push({ from: [-18, 0, -18], to: [0, 1.7, -10], path: findPath({ x: -18, y: 0, z: -18 }, { x: 0, y: 1.7, z: -10 }).map((p) => [p.x, p.y, p.z, p.jump ? 1 : 0]) });

// ---- 画面に出す位置の補間 ----
const buffer = new SnapshotBuffer(), interpRandom = seeded(9), interpolation = [];
for (let i = 0; i < 90; i++) {
  const time = i / 30, now = time + 5 + interpRandom() * 0.03;
  const player = { id: 1, life: i < 60 ? 1 : 2, x: Math.sin(time), y: time % 1, z: time, yaw: time * 4, pitch: Math.cos(time), crouch: time % 1 };
  buffer.push({ time, players: [player] }, now);
  const at = now + 0.01, [shown] = buffer.sample(at);
  interpolation.push({ time, now, at, player: [player.life, player.x, player.y, player.z, player.yaw, player.pitch, player.crouch],
    view: buffer.viewTime(at), shown: [shown.x, shown.y, shown.z, shown.yaw, shown.pitch, shown.crouch] });
}

// ---- 復活後の無敵 ----
/** a が b を倒し、復活した b と決まった手順でやり取りする。1手ごとに [手, 引数, 2人の無敵の残り, b の体力, b が生きているか] を残す。 */
function guardScene(script) {
  const world = new GodotWorld({ random: seeded(21) }), a = world.add('a'), b = world.add('b');
  const pose = (p, x, life = p.life) => ({ x, y: 0, z: -18, yaw: x < 0 ? -Math.PI / 2 : Math.PI / 2, pitch: Math.atan2(-0.7, 10), crouch: 0, sliding: false, stepOffset: 0, life });
  const shoot = (p, x, life, scoped) => world.shootFrom(p.id, { ...pose(p, x, life), ...(scoped && { pitch: 0 }), viewTime: world.time, scoped }); // スコープでは頭を狙い、一発で倒す
  const step = () => { world.update(1 / 60); for (const p of [...world.players.values()]) if (p.owner) world.players.delete(p.id); }; // 2人だけのやり取りにするため、b の分身は消す
  const actions = {
    wait: (frames) => { for (let i = 0; i < frames; i++) step(); },
    place: () => { world.move(a.id, pose(a, -5)); world.move(b.id, pose(b, 5)); step(); }, // 向かい合わせに置く
    hit: (scoped) => { shoot(a, -5, a.life, Boolean(scoped)); if (scoped) world.reload(a.id, a.life); }, // 弾を使い切るので装填する
    click: (back) => world.dropGuard(b.id, b.life - back), // back = 1 なら、倒される前の命の知らせ
    shoot: (back) => shoot(b, 5, b.life - back, false),
    empty: () => { b.weapon.ammo = 0; },
    others: () => { b.weapon.ammo = 1; world.move(b.id, pose(b, 5)); world.reload(b.id, b.life); world.scanFrom(b.id, pose(b, 5)); },
  };
  return script.map(([name, value = 0]) => {
    actions[name](value);
    return [name, value, world.guardLeft(a), world.guardLeft(b), b.hp, b.alive ? 1 : 0];
  });
}
const REVIVE = [['place'], ['hit', 1], ['wait', 182], ['place']]; // 倒されて、復活したところまで
const guard = [
  [...REVIVE, ['hit'], ['others'], ['wait', 285], ['hit'], ['wait', 20], ['hit']], // 5秒の直前は当たらず、過ぎると当たる
  [...REVIVE, ['click', 1], ['hit'], ['wait', 15], ['click'], ['hit']],
  [...REVIVE, ['shoot', 1], ['hit'], ['wait', 15], ['shoot'], ['hit']],
  [...REVIVE, ['hit'], ['empty'], ['wait', 15], ['shoot'], ['hit']], // 弾がなくて撃てなくても終わる
].map(guardScene);
for (const steps of guard) if (!steps.some((s) => s[0] === 'hit' && s[3] > 0 && s[4] === RULES.maxHp) || steps.at(-1)[4] >= RULES.maxHp) throw new Error('無敵の記録に、当たらない所と当たる所の両方がありません。guardScene() の手順を直してください。');

/** 倒す時を1更新ずつずらす。[倒すまでの更新回数, 倒された直後の復活までの残り, 復活した直後の無敵の残り, 復活から299回更新して撃たれた後の体力, 300回目の後の体力] */
const guardEdges = [];
for (let frames = 0; frames <= 240; frames++) {
  const world = new GodotWorld({ random: seeded(22) }), a = world.add('a'), b = world.add('b');
  for (let i = 0; i < frames; i++) world.update(1 / 60);
  world.damage(a, b, false, RULES.maxHp);
  const row = [frames, world.snapshot().players[1].respawnIn];
  while (!b.alive) world.update(1 / 60);
  row.push(world.guardLeft(b));
  for (let i = 0; i < 299; i++) world.update(1 / 60);
  world.damage(a, b, false, 25);
  row.push(b.hp);
  world.update(1 / 60);
  world.damage(a, b, false, 25);
  guardEdges.push([...row, b.hp]);
}

// ---- 音 ----
const FLOOR_KINDS = ['ground', 'block', 'deck'];
/** 音の頼みを、使わない欄も初期値で埋めた決まった順の列にする。Godot 側の test_sound.gd の _numbers() と同じ順。 */
const cueNumbers = (o = {}) => [...(o.at ?? [null, null, null]), FLOOR_KINDS.indexOf(o.floor ?? 'ground'), ...[o.indoor, o.blocked].map(Number), o.level, Number(o.left), o.heat,
  o.strength ?? 0.5, o.elapsed, o.amount ?? 25, ...[o.head, o.up, o.out].map(Number)].map((v, i) => (i < 3 ? v : v || 0));

/** 音の作り方。鳴らす代わりに、鳴らし方の決まりと、重ねた層の数値を書き取る。 */
const WAVES = ['sine', 'square', 'sawtooth', 'triangle', 'lowpass', 'highpass', 'bandpass'];
function recipe(name, options) {
  let place = null;
  const layers = [], layer = (type, q, { from, to = from, time, gain, delay = 0, attack = 0.002 }) => layers.push([WAVES.indexOf(type), from, to, time, gain, delay, attack, q]);
  recipes[name]({ play(o, layersOf) {
    place = o;
    layersOf({ tone: ({ type = 'sine', ...rest }) => layer(type, 0, rest), noise: ({ type = 'bandpass', q = 0.8, ...rest }) => layer(type, q, rest) });
  } }, options);
  const { at = null, volume = 1, priority = 1, near = 4, reach = Infinity, blocked = false, echo = 0.15 } = place;
  return { name, options: cueNumbers(options), place: [at ? 1 : 0, volume, priority, near, num(reach), Number(blocked), echo], layers };
}
const recipeBook = Object.keys(recipes).flatMap((name) => {
  const wheres = [{}, { at: [1, 2, 3] }];
  if (/^step|land|jump|slide|crouch/.test(name)) {
    for (const floor of FLOOR_KINDS) for (const level of [-1, 0, 1]) wheres.push({ at: [1, 2, 3], floor, level, indoor: level === 0, blocked: level !== 0 }, { floor, level });
  }
  const more = { shot: [{ heat: 0 }, { heat: 0.375 }, { heat: 1 }], hit: [{}, { head: true }], hurt: [{ amount: 10 }, { amount: 50 }, { amount: 200 }], land: [{ strength: 0 }, { strength: 0.3 }, { strength: 0.9 }],
    slide: [{}, { elapsed: 0.05 }, { elapsed: 0.5 }, { elapsed: 2 }], crouch: [{}, { up: true }], scope: [{}, { out: true }] }[name] ?? (name.startsWith('step') ? [{ left: false }, { left: true }] : [{}]);
  return wheres.flatMap((where) => more.map((extra) => recipe(name, { ...where, ...extra }))).filter((r) => r.options[0] === null || r.place[0]); // 自分にだけ鳴る音に、位置は渡さない
});

/** 鳴らし方。Web Audio の代わりに、値を覚えるだけの部品をつなぐ。 */
function fakeAudio() {
  const param = () => ({ value: 0, setValueAtTime() {}, exponentialRampToValueAtTime() {}, linearRampToValueAtTime() {}, setTargetAtTime() {} });
  const node = () => ({ gain: param(), frequency: param(), Q: param(), threshold: param(), ratio: param(), attack: param(), release: param(), positionX: param(), positionY: param(), positionZ: param(),
    connect: (next) => next, disconnect() {}, start() {}, stop() {} });
  const made = { limiter: null };
  const context = { sampleRate: 100, currentTime: 0, destination: node(), listener: { ...node(), forwardX: param(), forwardY: param(), forwardZ: param() }, made,
    createBuffer: (channels, length) => ({ duration: length / 100, length, getChannelData: () => new Float32Array(length) }),
    createDynamicsCompressor: () => (made.limiter = node()) };
  for (const kind of ['Gain', 'BiquadFilter', 'Panner', 'BufferSource', 'Oscillator', 'Convolver']) context[`create${kind}`] = node;
  return context;
}
const audio = fakeAudio(), mixer = new Mixer(audio), { limiter } = audio.made;
mixer.setVolume({ master: 0.8, effects: 0.35 });
const mixing = { bus: mixer.bus.gain.value, limit: [limiter.threshold.value, limiter.ratio.value, limiter.release.value], echoSeconds: mixer.reverb.buffer.length / 100,
  maxVoices: mixer.maxVoices, volume: [mixer.master.gain.value, mixer.effects.gain.value] };
/** 遠さごとの [距離, near, reach, 遮られているか, 届く距離による大きさ, 遠さによる大きさ, こもり具合]。遠さによる大きさは、パンナーに渡した値を Web Audio の式に入れて求める */
const hearing = [];
for (const far of [0, 1, 3, 4, 7.5, 12, 15.9, 27, 60]) for (const [near, reach] of [[1.5, 5], [2.7, 16], [4, 28], [7, Infinity]]) for (const blocked of [false, true]) {
  const voice = mixer.play({ at: [far, 0, 0], near, reach, blocked }, () => {});
  if (Boolean(voice) !== far < reach) throw new Error('届く距離の決まりが変わりました。');
  if (!voice) continue;
  const p = voice.panner, d = Math.max(far, p.refDistance);
  if (p.distanceModel !== 'inverse' || p.panningModel !== 'equalpower') throw new Error('左右と距離の付け方が変わりました。sound_mixer.gd も直してください。');
  hearing.push([far, near, num(reach), Number(blocked), voice.out.gain.value / voice.volume, p.refDistance / (p.refDistance + p.rolloffFactor * (d - p.refDistance)), voice.air.frequency.value]);
  voice.release();
}

/** 足元の様子。[x, y, z, 高さ, 材質, 屋内か] */
const footRandom = seeded(17);
const footings = [...WAYPOINTS.map(([x, z, y]) => [x, y, z]), ...Array.from({ length: 300 }, () => [(footRandom() - 0.5) * (HALF * 2 - 2), footRandom() * 8, (footRandom() - 0.5) * (HALF * 2 - 2)])]
  .map(([x, y, z]) => { const f = footing({ x, y, z }); return [x, y, z, f.height, FLOOR_KINDS.indexOf(f.floor), Number(f.indoor)]; });

/** 試合の間に頼まれた音を、時計を決めて順に書き取る。 */
function listenTo(myId) {
  const real = { ...sounds }, clock = performance.now, micro = globalThis.queueMicrotask, heard = [], waiting = [], soundscape = new Soundscape();
  let frame = 0;
  // 連射の間がちょうど0.4秒になると、最後の桁の違いで答えが分かれるので、時計を少しだけ速める
  performance.now = () => frame * 1000 / 59.9;
  globalThis.queueMicrotask = (run) => waiting.push(run);
  for (const name of Object.keys(sounds)) sounds[name] = (o) => { heard.push([frame, name, ...cueNumbers(o)]); return { move() {}, stop() { heard.push([frame, `${name}:stop`]); } }; };
  return {
    heard,
    own: (b, status, dt) => soundscape.own(b, status, dt),
    after(i, events, players) {
      frame = i;
      for (const e of events) if (!e.only || e.only === myId) {
        soundscape.event(e, myId);
        if (e.clone && e.by === myId) heard.at(-1)[1] = 'cloneKill'; // JS 版にはない、分身を倒した音
      }
      for (const run of waiting.splice(0)) run();
      soundscape.others(players, myId, i / 60);
      // 歩幅がちょうど1コマの進みの倍数だと、最後の桁の違いで足音が1コマずれるので、ためた半歩を少しだけ増やす
      for (const steps of [soundscape.mySteps, ...[...soundscape.players.values()].map((p) => p.steps)]) if (steps.walked === 1.05) steps.walked += 0.013;
      frame = i + 1;
    },
    end() { Object.assign(sounds, real); performance.now = clock; globalThis.queueMicrotask = micro; },
  };
}

// ---- 試合まるごと ----
/** 人は決まった操作をし、ボットは同じ乱数の列で考える。全部の判断・命中・得点・復活が同じになるはず。 */
function match(seed, bots, seconds, perch = null) { // perch: 人はこの [x, y, z] に立ったまま。ボットが追ってくる
  const world = new GodotWorld({ random: seeded(seed) }), script = seeded(seed + 1000);
  const me = world.add('自分');
  for (let i = 1; i <= bots; i++) world.add(`ボット${i}`, { bot: true });
  let body = null, life = 0, input = null, left = 0, shoot = 0;
  const steps = [], events = [], samples = [], dt = 1 / 60;
  const ears = listenTo(me.id);
  let scanWait = 0, cloneScored = false;
  for (let i = 0; i < seconds * 60; i++) {
    if (left-- <= 0) {
      left = 10 + Math.floor(script() * 40);
      input = { forward: script() < 0.7 ? 1 : -1, side: Math.floor(script() * 3) - 1, yaw: script() * 6.28 - 3.14, pitch: script() * 0.6 - 0.3,
        jump: script() < 0.3, sprint: script() < 0.5, crouch: script() < 0.2 };
      shoot = Math.floor(script() * 4); // 0: 撃たない、1: 近くの敵を撃つ、2: スコープで撃つ、3: サーチ
      steps.push([i, left + 1, input.forward, input.side, input.yaw, input.pitch, input.jump, input.sprint, input.crouch, shoot]);
    }
    if (me.life !== life) { life = me.life; body = { x: me.x, y: me.y, z: me.z, ...newMotion() }; if (perch) Object.assign(body, { x: perch[0], y: perch[1], z: perch[2] }); }
    if (me.alive) {
      stepPlayer(body, perch ? { ...input, forward: 0, side: 0, jump: false } : input, dt);
      const pose = { x: body.x, y: body.y, z: body.z, yaw: input.yaw, pitch: input.pitch, crouch: body.crouch, sliding: body.sliding, stepOffset: body.stepOffset, life };
      world.move(me.id, pose);
      if (shoot === 3) { if (left === 5) world.scanFrom(me.id, pose); }
      else if (shoot && left % 6 === 0) {
        const foe = [...world.players.values()].filter((p) => p !== me && p.alive).sort((a, b) => Math.hypot(a.x - body.x, a.z - body.z) - Math.hypot(b.x - body.x, b.z - body.z))[0];
        const yaw = foe ? Math.atan2(-(foe.x - body.x), -(foe.z - body.z)) : 0;
        const pitch = foe ? Math.atan2(foe.y + 1 - eyeHeight(body), Math.hypot(foe.x - body.x, foe.z - body.z)) : 0;
        world.shootFrom(me.id, { ...pose, yaw, pitch, viewTime: world.time - 0.1, scoped: shoot === 2 });
      }
      if (me.weapon.ammo === 0) world.reload(me.id, life);
    }
    scanWait = Math.max(0, scanWait - dt);
    ears.own(body, { life, alive: me.alive, hp: me.hp, scoping: shoot === 2, scanWait }, dt);
    world.update(dt);
    const happened = world.takeEvents();
    ears.after(i, happened, [...world.players.values()]);
    for (const e of happened) {
      cloneScored ||= e.type === 'kill' && !e.clone && e.byName === CLONE.name(me.name);
      if (e.type === 'scan' && e.only === me.id) scanWait = e.wait;
      const base = [i, e.type];
      if (e.type === 'shot') events.push([...base, e.by, e.bullets, e.scoped ? 1 : 0, ...e.to]);
      else if (e.type === 'hit') events.push([...base, e.by, e.target, e.head ? 1 : 0, e.amount, ...e.from]);
      else if (e.type === 'kill') events.push([...base, e.by, e.target]);
      else if (e.type === 'scan') events.push([...base, e.only, e.wait, e.marks ? e.marks.length : -1, ...(e.marks ?? []).flatMap((m) => [m.id, m.life, m.x, m.y, m.z, m.crouch])]);
      else events.push([...base, e.only]);
    }
    if (i % 30 === 29) samples.push([...world.players.values()].map((p) => [p.x, p.y, p.z, p.yaw, p.pitch, p.hp, p.kills, p.deaths, p.weapon.ammo, world.guardLeft(p)]));
  }
  ears.end();
  return { seed, bots, perch, steps, events, samples, sounds: ears.heard, frames: seconds * 60, cloneScored };
}
// 視線が壁の角をちょうど通ると、見えるかどうかが小数の丸めで決まり、Godot と食い違うことがある。そのときは種を変える
const matches = [match(2, 3, 60), match(56, 3, 60), match(3, 5, 40), match(4, 3, 40, [-13, 3.3, -3]), match(27, 3, 60, [-9, 6.6, 4.3]), match(6, 3, 40, [-11.2, 8.4, 0])]; // 2階、屋上、屋上の箱の上(いちばん高い所。ボットは登れない)
{ // 記録が中身のあるものか。倒す・頭に当てる・サーチ・高い所が一度も出ないなら、突き合わせても意味がない
  const all = matches.flatMap((m) => m.events), count = (f) => all.filter(f).length;
  // 高さごとの、姿の記録の数。屋上は、立ったままの人(先頭)と、そこまで上がったボットを分けて数える
  const rows = matches.flatMap((m) => m.samples), standing = (list, y) => list.filter((p) => Math.abs(p[1] - y) < 0.01).length;
  const me = rows.map((r) => r[0]), foes = rows.flatMap((r) => r.slice(1));
  const summary = { 射撃: count((e) => e[1] === 'shot'), 命中: count((e) => e[1] === 'hit'), 頭: count((e) => e[1] === 'hit' && e[4]), 撃破: count((e) => e[1] === 'kill'),
    スコープ: count((e) => e[1] === 'shot' && e[4]), サーチ: count((e) => e[1] === 'scan'), '2階(3.3m)': standing([...me, ...foes], 3.3), '屋上(6.6m)の人': standing(me, 6.6), '屋上(6.6m)のボット': standing(foes, 6.6), 'いちばん高い所(8.4m)の人': standing(me, 8.4) };
  console.log(summary);
  const heard = new Set(matches.flatMap((m) => m.sounds).map((s) => s[1]));
  if (!heard.has('cloneKill') || !matches.some((m) => m.cloneScored)) throw new Error('試合の記録に、人が分身を倒す所か、分身が倒す所がありません。match() の種を変えてください。');
  const missing = Object.keys(recipes).filter((name) => !heard.has(name) && !['reload', 'heavyShot', 'scanned'].includes(name)); // 自分の装填と一発は操作したときに鳴る。ボットは覗いて撃たず、サーチも使わない
  if (missing.length) throw new Error(`試合の記録に、一度も鳴らない音があります: ${missing}`);
  for (const [name, n] of Object.entries(summary)) if (!n) throw new Error(`試合の記録に「${name}」が一度も出ていません。match() の種か長さを変えてください。`);
}

const golden = {
  rules: GODOT_RULES, scopedBodyDamage: SCOPED_BODY_DAMAGE, scopedHeadDamage: SCOPED_HEAD_DAMAGE, scopedFalloffStretch: SCOPED_FALLOFF_STRETCH, body: BODY, scan: GODOT_SCAN, interpDelay: INTERP_DELAY, half: HALF, spawns: SPAWNS, waypoints: WAYPOINTS,
  boxes: BOXES.map((b) => [...b.min, ...b.max, b.color]),
  movement, rays, targets, damage, weapons: actions, spread, eyes, scatters, names, version: VERSION, guestMessages, codes, hostMessages: hostMessages(), killLog: await killLog(), hurtFrom: hurtFrom(), abilities, paths, interpolation, guard, guardEdges, recipes: recipeBook, mixing, hearing, footings, matches,
};
const folder = new URL('../godot/tests/golden/', import.meta.url);
mkdirSync(folder, { recursive: true });
writeFileSync(new URL('golden.json', folder), Object.entries(golden).map(([k, v], i) => `${i ? ',' : '{'}${JSON.stringify(k)}:${JSON.stringify(v)}`).join('\n') + '}\n');
