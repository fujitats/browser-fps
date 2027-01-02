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
  asked = []; conns = []; destroyed = false; disconnected = false;
  constructor(id, options) { super(); this.id = id; this.options = options; peers.push(this); }
  open() {
    if (this.id && taken.has(this.id)) { this.emit('error', { type: 'unavailable-id', message: '' }); return; }
    if (this.id) taken.set(this.id, this);
    this.emit('open');
  }
  connect(id) {
    this.asked.push(id);
    const conn = new Emitter();
    Object.assign(conn, { open: false, close: () => {}, peerConnection: {} });
    this.conns.push(conn);
    return conn;
  }
  destroy() {
    if (this.destroyed) return;
    this.destroyed = this.disconnected = true;
    if (taken.get(this.id) === this) taken.delete(this.id);
    this.emit('disconnected');
    this.emit('close');
  }
}

peers = []; taken = new Map();
// PeerJS 1.5.5 の既定と同じ形。中継サーバーも入っている
const PEERJS_DEFAULT = { iceServers: [{ urls: 'stun:stun.l.google.com:19302' }, { urls: ['turn:eu-0.turn.peerjs.com:3478', 'turn:us-0.turn.peerjs.com:3478'], username: 'peerjs', credential: 'peerjsp' }], sdpSemantics: 'unified-plan' };
const DIRECT = [PEERJS_DEFAULT.iceServers[0]];
globalThis.window = { Peer: FakePeer, peerjs: { util: { defaultConfig: PEERJS_DEFAULT } } };
globalThis.location = { search: '' };
globalThis.addEventListener = () => {};
console.info = () => {};
// 中継サーバーの接続情報を渡す所の偽物。relay.answer を替えて返事を変える
const relay = { asked: [], answer: () => new Response(null, { status: 502 }) };
globalThis.fetch = async (url) => { relay.asked.push(url); return relay.answer(); };
const urlUrl = asModule("export const RELAY_URL = 'https://relay.test/';");
const relayUrl = asModule((await read('relay.js')).replace("'./relay-url.js'", `'${urlUrl}'`));
const peerUrl = asModule((await read('peer.js')).replace("'./relay.js'", `'${relayUrl}'`));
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

test('部屋はあるのにつながらない数を知らせる', async () => {
  reset();
  mock.timers.enable({ apis: ['setTimeout'] });
  try {
    net.watch(); await settle();
    peers[0].open(); await settle();
    peers[0].conns[2].peerConnection.remoteDescription = {}; // 返事は来たが、つながらない
    mock.timers.tick(10000); await settle();
    assert.deepEqual(JSON.parse(net.take()), [['searched', 1]]);
    net.leave();
  } finally { mock.timers.reset(); }
});

test('招待コードで入れないとき、相手の返事が届いていたときだけ、部屋はあると知らせる', async () => {
  for (const [reply, start] of [[{}, '部屋はありますが、'], [undefined, '部屋につながりませんでした。']]) {
    reset();
    mock.timers.enable({ apis: ['setTimeout'] });
    try {
      net.join('ABC234'); await settle();
      peers[0].open(); await settle();
      peers[0].conns[0].peerConnection.remoteDescription = reply;
      mock.timers.tick(20000); await settle();
      const [[kind, message]] = JSON.parse(net.take());
      assert.equal(kind, 'failed');
      assert.ok(message.startsWith(start), message);
    } finally { mock.timers.reset(); }
  }
});

// そのまま使うと、ブラウザーが直接の接続まで断るか、中継に使えない返事
const STUN = { urls: ['stun:a:3478'] }, TURN = { urls: ['turn:a:3478?transport=udp', 'turns:a:443?transport=tcp'], username: 'u', credential: 'c' };
const INCOMPLETE = [undefined, null, {}, [], [null], [{}], [STUN], [STUN, { urls: [] }, TURN], [{ urls: 'turn:turn.cloudflare.com:3478' }], [{ ...TURN, username: '' }], [{ ...TURN, credential: undefined }],
  [{ ...TURN, credential: 5 }], [TURN, { urls: 'https://a' }], [{ ...TURN, urls: ['turn:'] }], [{ ...TURN, urls: ['turn:a:99999'] }], [{ ...TURN, urls: ['turn:a?transport=sctp'] }], [TURN, { urls: [5] }]];

// 受け取った一覧は使い回すので、受け取れないときを先に確かめる
test('中継サーバーの接続情報は、受け取れなければ直接の接続だけで始め、受け取れたら使い、古くなったら開いたまま新しくする', async () => {
  reset();
  for (const broken of [() => { throw new TypeError('つながらない'); }, () => new Response(null, { status: 429 }), () => new Response('<html>'), ...INCOMPLETE.map((iceServers) => () => Response.json({ iceServers }))]) {
    relay.answer = broken;
    net.watch(); await settle();
    assert.deepEqual(peers.at(-1).options.config.iceServers, DIRECT, `中継サーバーが残らない: ${broken}`);
    peers.at(-1).open(); // つながるのを待つ時計を止める
  }
  mock.timers.enable({ apis: ['setInterval', 'setTimeout', 'Date'] });
  try {
    const list = (name) => [STUN, { ...TURN, username: name }];
    relay.answer = () => Response.json({ iceServers: list('1') });
    relay.asked = [];
    net.host('{}'); await settle();
    const { config } = peers.at(-1).options;
    assert.deepEqual([config.iceServers, config.sdpSemantics], [list('1'), 'unified-plan']);
    peers.at(-1).open(); await settle();
    relay.answer = () => Response.json({ iceServers: list('2') });
    mock.timers.tick(3000000); await settle();
    assert.equal(relay.asked.length, 1, '新しいうちは使い回す');
    mock.timers.tick(1200000); await settle();
    assert.deepEqual([relay.asked, config.iceServers], [Array(2).fill('https://relay.test/'), list('2')]);
    mock.timers.tick(3600000); await settle();
    for (const broken of [() => new Response(null, { status: 502 }), ...INCOMPLETE.map((iceServers) => () => Response.json({ iceServers }))]) {
      relay.answer = broken;
      const before = relay.asked.length;
      mock.timers.tick(600000); await settle();
      assert.equal(relay.asked.length, before + 1, '使えない返事は覚えず、次の機会に取り直す');
      assert.deepEqual(config.iceServers, list('2'), '取り直せなくても、前のものを使い続ける');
    }
    relay.answer = () => Response.json({ iceServers: list('3') });
    mock.timers.tick(600000); await settle();
    assert.deepEqual(config.iceServers, list('3'));
    const asked = relay.asked.length;
    net.leave();
    mock.timers.tick(1000); // 退出の知らせが届いてから閉じる
    mock.timers.tick(7200000); await settle();
    assert.equal(relay.asked.length, asked, '部屋を閉じたら、受け取るのをやめる');
  } finally { mock.timers.reset(); }
});
