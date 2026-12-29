// 画面側から見た「試合への参加」。部屋の親(1人遊びを含む)と参加者が同じ形を持つ。
// 使う側は tick / sendState / fire / reload / unguard / scan / leave と、onSnapshot / onEvent / onEnd / onStatus だけを知る。
import { RULES } from './core/rules.js';
import { World } from './core/world.js';
import { VERSION, parseGuestMessage, cleanName } from './core/protocol.js';
import { hostRoom, joinRoom, NetError } from './net/peer.js';

const SNAPSHOT_INTERVAL = 1 / 30;
const GUEST_TIMEOUT = 8000;
const HOST_TIMEOUT = 8000;

const callbacks = () => ({ onSnapshot: () => {}, onEvent: () => {}, onEnd: () => {}, onStatus: () => {} });

export async function createHostSession({ name, bots, online }) {
  const world = new World();
  const me = world.add(cleanName(name));
  for (let i = 1; i <= bots; i++) world.add(`ボット${i}`, { bot: true });
  const guests = new Map(); // link -> { id, lastSeen }
  let sinceSnapshot = SNAPSHOT_INTERVAL, room = null;

  const session = {
    ...callbacks(),
    myId: me.id,
    isHost: true,
    code: null,

    tick(dt) {
      world.update(dt);
      const now = performance.now();
      for (const [link, g] of guests) {
        if (now - g.lastSeen > GUEST_TIMEOUT) { link.close(); drop(link); }
      }
      sinceSnapshot += dt;
      const all = world.takeEvents(), events = all.filter((e) => !e.only);
      for (const e of all) if (e.only) tell(e);
      const due = sinceSnapshot >= SNAPSHOT_INTERVAL || events.length > 0;
      if (!due) return;
      sinceSnapshot = 0;
      const snapshot = world.snapshot();
      for (const [link, g] of guests) {
        // 自分が受けたダメージは、撃たれた向きを出せるように、混んでいても届ける
        if (g.id) link.send({ type: 'snapshot', snapshot, events }, events.some((e) => e.type === 'hit' && e.target === g.id));
      }
      session.onSnapshot(snapshot);
      events.forEach((e) => session.onEvent(e));
    },
    sendState(state) { world.move(me.id, state); },
    fire(shot) { world.shootFrom(me.id, shot); },
    reload(life) { world.reload(me.id, life); },
    unguard(life) { world.dropGuard(me.id, life); },
    scan(pose) { world.scanFrom(me.id, pose); },
    leave() {
      for (const [link] of guests) { link.send({ type: 'bye' }); }
      guests.clear();
      room?.close();
    },
  };

  /** 1人だけに届ける知らせ。ほかの参加者には送らない。混雑で捨てられる snapshot にも載せない。 */
  function tell(event) {
    if (event.only === me.id) session.onEvent(event);
    for (const [link, g] of guests) if (g.id === event.only) link.send({ type: 'event', event });
  }

  function announce(event) {
    for (const [link, g] of guests) if (g.id) link.send({ type: 'event', event });
    session.onEvent(event);
  }

  function drop(link) {
    const g = guests.get(link);
    if (!g) return;
    guests.delete(link);
    const player = world.players.get(g.id);
    if (!player) return;
    world.remove(g.id);
    announce({ type: 'left', name: player.name });
  }

  function accept(link) {
    const guest = { id: null, lastSeen: performance.now() };
    guests.set(link, guest);
    link.onClose = () => drop(link);
    link.onMessage = (raw) => {
      const m = parseGuestMessage(raw);
      if (!m) return;
      guest.lastSeen = performance.now();
      if (m.type === 'hello') {
        if (guest.id) return;
        const refuse = m.version !== VERSION ? 'version' : world.humanCount >= RULES.maxHumans ? 'full' : null;
        if (refuse) {
          guests.delete(link);
          link.send({ type: refuse });
          setTimeout(() => link.close(), 1000);
          return;
        }
        const player = world.add(m.name);
        guest.id = player.id;
        link.send({ type: 'welcome', id: player.id, snapshot: world.snapshot() });
        announce({ type: 'joined', name: player.name });
      } else if (!guest.id) {
        return;
      } else if (m.type === 'state') {
        world.move(guest.id, m);
      } else if (m.type === 'fire') {
        world.shootFrom(guest.id, m);
      } else if (m.type === 'reload') {
        world.reload(guest.id, m.life);
      } else if (m.type === 'unguard') {
        world.dropGuard(guest.id, m.life);
      } else if (m.type === 'scan') {
        world.scanFrom(guest.id, m);
      }
    };
  }

  if (online) {
    room = await hostRoom({ onJoin: accept, onStatus: (s) => session.onStatus(s) });
    session.code = room.code;
  }
  return session;
}

export async function createGuestSession({ name, code }) {
  const { link, close } = await joinRoom(code);
  let lastSeen = performance.now(), ended = false;

  const session = {
    ...callbacks(),
    myId: null,
    isHost: false,
    code,
    tick() {
      const silent = performance.now() - lastSeen;
      if (silent > HOST_TIMEOUT) end('部屋を作った人からの応答がなくなりました。');
      else session.onStatus(silent > 2000 ? '通信が不安定です…' : '');
    },
    sendState(state) { link.send({ type: 'state', ...state }); },
    fire(shot) { link.send({ type: 'fire', ...shot }); },
    reload(life) { link.send({ type: 'reload', life }); },
    unguard(life) { link.send({ type: 'unguard', life }); },
    scan(pose) { link.send({ type: 'scan', ...pose }); },
    leave() { ended = true; close(); },
  };

  function end(reason) {
    if (ended) return;
    ended = true;
    close();
    session.onEnd(reason);
  }

  await new Promise((resolve, reject) => {
    const refuse = (message) => { clearTimeout(timer); ended = true; close(); reject(new NetError(message)); };
    const timer = setTimeout(() => refuse('部屋から応答がありません。もう一度やり直してください。'), 10000);
    link.onClose = () => refuse('部屋に入る前に接続が切れました。');
    link.onMessage = (m) => {
      if (m?.type === 'full') refuse(`この部屋は満員です(最大${RULES.maxHumans}人)。`);
      else if (m?.type === 'version') refuse('ゲームの版が違います。ページを再読み込みしてください。');
      else if (m?.type === 'welcome') {
        clearTimeout(timer);
        session.myId = m.id;
        session.first = m.snapshot;
        resolve();
      }
    };
    link.send({ type: 'hello', version: VERSION, name: cleanName(name) });
  });

  lastSeen = performance.now();
  link.onClose = () => end('部屋を作った人との接続が切れました。');
  link.onMessage = (m) => {
    lastSeen = performance.now();
    if (m.type === 'snapshot') { session.onSnapshot(m.snapshot); m.events.forEach((e) => session.onEvent(e)); }
    else if (m.type === 'event') session.onEvent(m.event);
    else if (m.type === 'bye') end('部屋を作った人が退出しました。');
  };
  return session;
}
