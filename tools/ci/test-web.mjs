// godot/web/ の接続の部品のテスト。ブラウザーと PeerJS を偽物に差し替えて、どこへつなごうとしたかを見る。
// 使い方: node --test tools/ci/test-web.mjs
import { readFile } from 'node:fs/promises';
import { test, mock } from 'node:test';
import assert from 'node:assert/strict';

const read = (name) => readFile(new URL(`../../godot/web/${name}`, import.meta.url), 'utf8');
const asModule = (code) => `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`;
const settle = async () => { for (let i = 0; i < 50; i++) await Promise.resolve(); };

class Emitter {
  #on = [];
  on(name, run) { this.#on.push([name, run]); }
  once(name, run) { const once = (...args) => { this.off(name, once); run(...args); }; this.on(name, once); }
  off(name, run) { this.#on = this.#on.filter(([n, r]) => n !== name || r !== run); }
  emit(name, ...args) { for (const [n, run] of [...this.#on]) if (n === name) run(...args); }
}

// 接続サービスの偽物。taken は使われている番号。open() を呼ぶまで、つながった知らせは届かない
let peers, taken;
class FakePeer extends Emitter {
  asked = []; destroyed = false; disconnected = false;
  constructor(id) { super(); this.id = id; peers.push(this); }
  open() {
    if (this.id && taken.has(this.id)) { this.emit('error', { type: 'unavailable-id', message: '' }); return; }
    if (this.id) taken.set(this.id, this);
    this.emit('open');
  }
  connect(id) { this.asked.push(id); const conn = new Emitter(); conn.open = false; conn.close = () => {}; return conn; }
  destroy() {
    if (this.destroyed) return;
    this.destroyed = this.disconnected = true;
    if (taken.get(this.id) === this) taken.delete(this.id);
    this.emit('disconnected');
  }
}

peers = []; taken = new Map();
globalThis.window = { Peer: FakePeer };
globalThis.location = { search: '' };
globalThis.addEventListener = () => {};
console.info = () => {};
const peerUrl = asModule(await read('peer.js'));
const { listRoom } = await import(peerUrl);
await import(asModule((await read('net.js')).replace("'./peer.js'", `'${peerUrl}'`)));
const net = window.blockArenaNet;
const reset = () => { net.leave(); peers = []; taken = new Map(); };

test('一覧を開いたままなら、全部の場所を訪ねる', async () => {
  reset();
  net.watch(); await settle();
  peers[0].open(); await settle();
  assert.equal(new Set(peers[0].asked).size, 8);
  net.leave();
  assert.ok(peers[0].destroyed);
});

test('接続サービスの返事を待つ間に一覧を閉じたら、どの部屋にもつながない', async () => {
  reset();
  net.watch(); await settle();
  net.leave();
  peers[0].open(); await settle();
  assert.deepEqual(peers[0].asked, []);
  assert.ok(peers[0].destroyed);
  assert.equal(net.take(), '');
});

test('部品を読み込む間に一覧を閉じたら、接続サービスにもつながない', async () => {
  reset();
  net.watch(); net.leave(); await settle();
  assert.equal(peers.length, 0);
});

test('閉じてすぐ開き直したら、新しいほうだけが訪ねる', async () => {
  reset();
  net.watch(); await settle();
  net.watch(); await settle();
  for (const peer of [...peers]) peer.open();
  await settle();
  assert.deepEqual(peers.map((peer) => peer.asked.length), [0, 8]);
  net.leave();
});

test('8部屋で埋まっていれば待ち、空くと9部屋目が自動で出る', async () => {
  reset();
  mock.timers.enable({ apis: ['setTimeout'] });
  try {
    const states = [], rooms = [];
    // 新しい番号を取ろうとするたびに、すぐ返事をする
    const answer = async () => { for (let i = 0; i < 12; i++) { for (const peer of peers) if (!peer.answered) { peer.answered = true; peer.open(); } await settle(); } };
    for (let i = 0; i < 9; i++) { rooms.push(listRoom((shown) => { states[i] = shown; })); await answer(); }
    assert.deepEqual(states, [...Array(8).fill(true), false]);
    rooms[3].close();
    mock.timers.tick(10000); await answer();
    assert.equal(states[8], true);
    assert.equal(taken.size, 8);
    for (const room of rooms) room.close();
    assert.equal(taken.size, 0);
  } finally { mock.timers.reset(); }
});
