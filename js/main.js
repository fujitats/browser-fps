// 画面の組み立てと操作。
import { RULES, Weapon } from './core/rules.js';
import { eyeHeight } from './core/physics.js';
import { newMotion, stepPlayer } from './core/movement.js';
import { SCAN } from './core/scan.js';
import { spreadAngle } from './core/spread.js';
import { SnapshotBuffer } from './core/interpolation.js';
import { createHostSession, createGuestSession } from './session.js';
import { NetError, normalizeCode } from './net/peer.js';
import { Scene, SCOPE_SENSITIVITY } from './view/scene.js';
import { Hud } from './view/hud.js';
import { HurtFrom } from './view/hurtfrom.js';
import { scanAbility, blinkAbility } from './view/ability.js';
import './view/reticle.js';
import { audioState, listen, sounds, unlockAudio } from './view/audio.js';
import { Soundscape } from './view/soundscape.js';
import './view/volume.js';

const $ = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);

let scene;
try {
  scene = new Scene($('view'));
} catch (e) {
  $('status').textContent = '3D表示(WebGL)を開始できませんでした。別のブラウザで開くか、ハードウェアアクセラレーションを有効にしてください。';
  throw e;
}
const hud = new Hud();
const hurtFrom = new HurtFrom($('hurtFrom'));
const keys = new Set();

let game = null; // 参加中の試合
let attempt = 0;
let firing = false;
let scoping = false; // 右ボタンを押している間

function newGame(session) {
  return {
    session,
    sound: new Soundscape(),
    buffer: new SnapshotBuffer(),
    body: { x: 0, y: 0, z: 0, ...newMotion() },
    yaw: 0, pitch: 0, life: 0, hp: RULES.maxHp, alive: false,
    guarded: false, // 復活後の無敵。決めるのは親で、ここは届いた状態の写し
    weapon: new Weapon(),
    sinceState: 0,
    players: [],
    scan: { wait: 0, left: 0, marks: [] }, // サーチの待ち時間、表示の残り、見つけた位置
  };
}

const now = () => performance.now() / 1000;

// 保存を禁じたブラウザでは localStorage に触るだけで例外になる。名前を覚えられないだけで、遊べるようにする
function loadName() {
  try { return localStorage.getItem('name') ?? ''; } catch { return ''; }
}
function saveName(name) {
  try { localStorage.setItem('name', name); } catch { /* 覚えられなくても続ける */ }
}

function onSnapshot(g, snapshot) {
  g.buffer.push(snapshot, now());
  const me = snapshot.players.find((p) => p.id === g.session.myId);
  if (!me) return;
  if (me.life !== g.life) { // 出現・復活: 親が決めた位置に移る
    Object.assign(g.body, { x: me.x, y: me.y, z: me.z, ...newMotion() });
    g.yaw = me.yaw; g.pitch = 0; g.life = me.life;
    g.weapon.refill();
    g.scan.left = 0;
    hurtFrom.clear();
    firing = scoping = false; // 倒される前から押していたボタンでは撃たず、覗かない。押し直したクリックで無敵が終わる
  } else if (me.hp < g.hp) {
    hud.flashHurt();
  }
  g.hp = me.hp;
  g.alive = me.alive;
  g.guarded = me.guard > 0;
}

/** いちばん近い相手の、今の視線から見た向きと距離。影が画面の外にあるときの手がかり。 */
function nearest(g, marks) {
  const [best] = marks.map((m) => ({ dx: m.x - g.body.x, dz: m.z - g.body.z, far: Math.hypot(m.x - g.body.x, m.y - g.body.y, m.z - g.body.z) }))
    .sort((a, b) => a.far - b.far);
  const quarter = Math.round((g.yaw - Math.atan2(-best.dx, -best.dz)) / (Math.PI / 2));
  return `${['前', '右', '後ろ', '左'][((quarter % 4) + 4) % 4]} ${Math.round(best.far)}m`;
}

function onEvent(g, e) {
  window.__debug?.events.push(e);
  g.sound.event(e, g.session.myId);
  const mine = e.by === g.session.myId;
  if (e.type === 'hit' && e.target === g.session.myId) hurtFrom.add(e.by, e.from, e.amount);
  if (e.type === 'shot' && !mine) {
    scene.tracer(e.from, e.to, false, e.scoped);
  } else if (e.type === 'shot') {
    scene.tracer(e.from, e.to, true, e.scoped);
  } else if (e.type === 'hit' && mine) {
    hud.flashHit(e.head, e.amount);
  } else if (e.type === 'kill') {
    hud.feed(`${e.byName} が ${e.targetName} を倒しました`);
    if (mine) hud.killed(e.targetName);
    if (e.target === g.session.myId) hud.killedBy(e.byName);
  } else if (e.type === 'scan') {
    g.scan.wait = e.wait;
    if (!e.marks) return; // まだ使えなかった
    g.scan.marks = e.marks;
    g.scan.left = SCAN.showTime;
    hud.alert('found', e.marks.length ? `${e.marks.length}人見つけました(近いのは${nearest(g, e.marks)})` : '近くに相手はいません');
  } else if (e.type === 'scanned') {
    hud.alert('seen', '位置を見られました');
  } else if (e.type === 'joined') {
    hud.feed(`${e.name} が参加しました`);
  } else if (e.type === 'left') {
    hud.feed(`${e.name} との接続が切れました(退出)`);
  }
}

function setBusy(busy, message = '') {
  for (const id of ['solo', 'create', 'join']) $(id).disabled = busy;
  $('status').textContent = message;
}

async function start(makeSession, waiting) {
  const mine = ++attempt;
  unlockAudio();
  setBusy(true, waiting);
  let session;
  try {
    session = await makeSession();
  } catch (e) {
    if (!(e instanceof NetError)) console.error(e);
    setBusy(false, e instanceof NetError ? e.message : '開始できませんでした。ページを再読み込みしてください。');
    return;
  }
  if (mine !== attempt) { session.leave(); return; }
  saveName($('name').value);
  const g = game = newGame(session);
  hud.reset();
  hurtFrom.clear();
  session.onSnapshot = (s) => onSnapshot(g, s);
  session.onEvent = (e) => onEvent(g, e);
  session.onStatus = (text) => hud.notice(text);
  session.onEnd = (reason) => quit(reason);
  if (session.first) onSnapshot(g, session.first);
  setBusy(false);
  const online = Boolean(session.code);
  $('roomInfo').hidden = !online;
  $('invite').hidden = !online;
  if (online) {
    $('roomCode').textContent = $('inviteCode').textContent = session.code;
    const url = new URL(location.href);
    url.search = url.hash = '';
    url.searchParams.set('room', session.code);
    $('inviteUrl').value = url.href;
  }
  $('menu').hidden = true;
  $('hud').hidden = false;
  if (online && session.isHost) showPause(); // まず招待URLを見せる
  else resume();
}

function quit(message = '') {
  attempt++;
  game?.session.leave();
  game = null;
  firing = scoping = false;
  keys.clear();
  scene.clear();
  document.exitPointerLock();
  $('pause').hidden = true;
  $('hud').hidden = true;
  $('menu').hidden = false;
  setBusy(false, message);
}

function showPause() {
  firing = scoping = false;
  keys.clear();
  $('pause').hidden = false;
}

function resume() {
  $('pause').hidden = true;
  document.activeElement?.blur();
  // ブラウザがマウスの固定を断っても遊べるようにし、画面のクリックで取り直す
  try { $('view').requestPointerLock()?.catch(() => {}); } catch { /* 同上 */ }
}

/** 全画面にし、できるブラウザでは Ctrl+W(前進しながらしゃがむ)をゲームに渡してもらう。 */
async function toggleFullscreen() {
  try {
    if (document.fullscreenElement) { await document.exitFullscreen(); return; }
    await document.documentElement.requestFullscreen();
    await navigator.keyboard?.lock(['KeyW', 'Escape']);
  } catch { /* 使えないブラウザでも、C キーでしゃがめる */ }
}
for (const button of document.querySelectorAll('.fullscreen')) button.onclick = toggleFullscreen;
document.addEventListener('fullscreenchange', () => {
  for (const button of document.querySelectorAll('.fullscreen')) button.textContent = document.fullscreenElement ? '全画面をやめる' : '全画面にする';
});

const playing = () => game && $('pause').hidden;

// 自動確認では ?debug=1&bots=0 で、ボットのいない1人用にできる。0 以外の値は使わない
const soloBots = params.has('debug') && params.get('bots') === '0' ? 0 : RULES.soloBots;
$('solo').onclick = () => start(() => createHostSession({ name: $('name').value, bots: soloBots, online: false }), '準備しています…');
$('create').onclick = () => start(() => createHostSession({ name: $('name').value, bots: $('withBots').checked ? RULES.roomBots : 0, online: true }), '部屋を作っています…');
$('join').onclick = () => {
  const code = normalizeCode($('code').value);
  if (!code) { $('status').textContent = '招待コードは6文字です。'; return; }
  start(() => createGuestSession({ name: $('name').value, code }), '部屋に接続しています…');
};
$('code').onkeydown = (e) => { if (e.key === 'Enter') $('join').click(); };
$('resume').onclick = resume;
$('leave').onclick = () => quit();
$('copy').onclick = async () => {
  try { await navigator.clipboard.writeText($('inviteUrl').value); $('copy').textContent = 'コピーしました'; }
  catch { $('inviteUrl').select(); $('copy').textContent = '選択しました。Ctrl+C でコピーしてください'; }
  setTimeout(() => { $('copy').textContent = '招待URLをコピー'; }, 2500);
};

function reload() {
  if (game?.alive && game.weapon.startReload()) { game.session.reload(game.life); sounds.reload(); }
}

/** 使えるかどうかは親が決める。表示も待ち時間も、親の答え(scan の知らせ)が届いてから始める。 */
function scan() {
  if (game?.alive && game.scan.wait <= 0) game.session.scan(state(game));
}

/** 表示中の位置。倒れた相手や、復活して別の場所にいる相手の分は消す。 */
function scanMarks(g, players) {
  if (g.scan.left <= 0) return [];
  return g.scan.marks.filter((m) => players.some((p) => p.id === m.id && p.alive && p.life === m.life));
}

function shoot() {
  const g = game;
  if (!g.alive) return;
  if (g.weapon.ammo === 0) { reload(); return; }
  const scoped = scoping;
  if (!g.weapon.tryFire(0, scoped)) return;
  g.session.fire({ ...state(g), viewTime: g.buffer.viewTime(now()), scoped });
  scene.muzzle(scoped);
  if (!scoped) { sounds.shot({ heat: g.weapon.shotHeat }); return; }
  sounds.heavyShot();
  firing = false;
  reload(); // 必ず空になるので、続けてリロードする
}

const state = (g) => ({ x: g.body.x, y: g.body.y, z: g.body.z, yaw: g.yaw, pitch: g.pitch,
  crouch: g.body.crouch, sliding: g.body.sliding, stepOffset: g.body.stepOffset, life: g.life });

const GAME_KEYS = new Set(['KeyW', 'KeyA', 'KeyS', 'KeyD', 'KeyR', 'KeyC', 'KeyE', 'Space', 'ShiftLeft', 'ShiftRight', 'ControlLeft', 'ControlRight']);
const held = (...codes) => codes.some((code) => keys.has(code));

addEventListener('keydown', (e) => {
  if (!playing()) return;
  if (e.code === 'Escape') { document.exitPointerLock(); showPause(); return; }
  // Ctrl+R(再読み込み)や Ctrl+D(お気に入り)などが、しゃがみながらの操作で動かないようにする
  if (GAME_KEYS.has(e.code)) e.preventDefault();
  keys.add(e.code);
  if (e.code === 'KeyR' && !e.repeat) reload();
  if (e.code === 'KeyE' && !e.repeat) scan();
});
addEventListener('keyup', (e) => keys.delete(e.code));
addEventListener('blur', () => { keys.clear(); firing = scoping = false; });
addEventListener('mousedown', (e) => {
  if (!playing() || (e.button !== 0 && e.button !== 2)) return;
  if (!document.pointerLockElement) resume();
  if (game.guarded) game.session.unguard(game.life);
  if (e.button === 0) firing = true;
  else { scoping = true; firing = false; } // 連射中に覗いても、押し直すまで全弾は撃たない
});
addEventListener('mouseup', (e) => {
  if (e.button === 0) firing = false;
  if (e.button === 2) scoping = false;
});
addEventListener('contextmenu', (e) => { if (playing()) e.preventDefault(); });
addEventListener('mousemove', (e) => {
  if (!playing() || !document.pointerLockElement) return;
  const speed = 0.0022 * (scoping ? SCOPE_SENSITIVITY : 1);
  game.yaw -= e.movementX * speed;
  game.pitch = Math.max(-1.5, Math.min(1.5, game.pitch - e.movementY * speed));
});
document.addEventListener('pointerlockchange', () => { if (game && !document.pointerLockElement) showPause(); });
// Ctrl+W はページからは止められないので、Ctrl を押している間に閉じようとしたときだけ確かめる
// 確認の間やほかの窓にいる間は keyup が届かないので、操作用の keys とは別に、入力が来るたびに今の状態へ合わせる
let ctrlDown = false;
for (const type of ['keydown', 'keyup', 'mousedown', 'mousemove']) addEventListener(type, (e) => { ctrlDown = e.ctrlKey; }, true);
addEventListener('beforeunload', (e) => {
  if (!game || !ctrlDown) return;
  e.preventDefault();
  setTimeout(() => keys.clear()); // 確認の間に離したキーが、押されたままにならないようにする
});
addEventListener('pagehide', () => game?.session.leave());

/** 操作と通信。画面が裏に回っても止めないよう、描画とは別の時計で動かす。 */
function tick(dt) {
  const g = game;
  if (!g) return;
  g.weapon.update(dt);
  g.scan.wait = Math.max(0, g.scan.wait - dt);
  g.scan.left = Math.max(0, g.scan.left - dt);
  if (g.alive) {
    const forward = (keys.has('KeyW') ? 1 : 0) - (keys.has('KeyS') ? 1 : 0);
    const side = (keys.has('KeyD') ? 1 : 0) - (keys.has('KeyA') ? 1 : 0);
    stepPlayer(g.body, {
      forward, side, yaw: g.yaw, pitch: g.pitch, jump: held('Space'),
      sprint: held('ShiftLeft', 'ShiftRight') && !firing && !scoping, // 撃っている間と覗いている間は歩きに戻る
      crouch: held('ControlLeft', 'ControlRight', 'KeyC'),
    }, dt);
    if (firing) shoot();
  }
  g.sound.own(g.body, { life: g.life, alive: g.alive, hp: g.hp, scoping, scanWait: g.scan.wait }, dt);
  g.sinceState += dt;
  if (g.sinceState >= 1 / 30) { g.sinceState = 0; g.session.sendState(state(g)); }
  g.session.tick(dt);
}

const ticker = new Worker(URL.createObjectURL(new Blob(['setInterval(() => postMessage(0), 1000 / 60)'], { type: 'text/javascript' })));
let last = now();
ticker.onmessage = () => {
  const t = now();
  let left = Math.min(0.5, t - last);
  last = t;
  while (left > 1e-4) { const step = Math.min(left, 1 / 60); tick(step); left -= step; }
};

let lastFrame = now();
function frame() {
  requestAnimationFrame(frame);
  const t = now(), dt = Math.min(0.1, t - lastFrame);
  lastFrame = t;
  const g = game;
  if (!g) { // タイトル画面の背景
    scene.render([Math.sin(t * 0.1) * 24, 12, Math.cos(t * 0.1) * 24], t * 0.1, -0.45, dt, { showGun: false });
    return;
  }
  g.players = g.buffer.sample(t);
  listen([g.body.x, eyeHeight(g.body), g.body.z], g.yaw);
  g.sound.others(g.players, g.session.myId, t);
  const latest = g.buffer.latest;
  const me = latest?.players.find((p) => p.id === g.session.myId);
  if (!me) return;
  scene.setPlayers(g.players, g.session.myId);
  const marks = scanMarks(g, latest.players);
  scene.setMarks(marks, Math.min(1, g.scan.left));
  hud.ability('scan', scanAbility({ alive: g.alive, wait: g.scan.wait, effect: marks.length ? g.scan.left : 0 })); // 影がなければ効果中にしない
  hud.ability('blink', blinkAbility({ alive: g.alive, wait: g.body.blinkWait }));
  hud.tickAlerts(dt);
  const scoped = g.alive && scoping;
  hud.update(me, g.weapon, latest.players, dt, { scoped });
  hurtFrom.update([g.body.x, eyeHeight(g.body), g.body.z], g.yaw, dt);
  scene.render([g.body.x, g.alive ? eyeHeight(g.body) : g.body.y + 0.4, g.body.z], g.yaw, g.pitch, dt,
    { reloading: g.weapon.reloading, showGun: g.alive, scoped, blinking: g.body.blinkLeft > 0 });
  // render が視野の角度を変えるので、輪の大きさはその後に決める
  hud.spread(g.alive ? scene.angleToPixels(spreadAngle(g.weapon.heat, g.body)) : 0);
}

$('name').value = loadName();
const invited = normalizeCode(params.get('room'));
if (invited) {
  $('code').value = invited;
  $('status').textContent = '招待されています。名前を入れて「部屋に入る」を押してください。';
}
if (params.has('debug')) { // 自動確認用。狙いを合わせるときと状態を読むときに使う
  window.__debug = {
    events: [],
    audio: audioState,
    state: () => game && {
      myId: game.session.myId, code: game.session.code, body: { ...game.body }, yaw: game.yaw, pitch: game.pitch,
      ammo: game.weapon.ammo, reloading: game.weapon.reloading, scoping, fov: scene.camera.fov, camera: scene.camera.position.toArray(), alive: game.alive, hp: game.hp,
      shown: game.players, latest: game.buffer.latest,
      spread: spreadAngle(game.weapon.heat, game.body),
    },
    aim: (yaw, pitch) => { game.yaw = yaw; game.pitch = pitch; },
    forceScan: () => game.session.scan(state(game)), // 画面側の待ち時間を通さない
    glowing: (id) => { let on = false; scene.avatars.get(id)?.traverse((o) => { on ||= Boolean(o.material?.transparent); }); return on; },
    scan: () => ({ ...game.scan, shown: scene.marks.children.length }),
  };
}
window.__booted = true;
requestAnimationFrame(frame);
