// PeerJS(無料の公開サーバー)を知っているのはこのファイルだけ。
import { relayServers } from './relay.js';
const LIB = 'https://cdn.jsdelivr.net/npm/peerjs@1.5.5/dist/peerjs.min.js';
const LIB_INTEGRITY = 'sha384-x0YgkOr/3UOZP2CRDxGW9e0Q+2Qjyr3uJrm4xU32Y7ZCNAo7Cc7bjhrZMi/dwczu';
const PREFIX = 'blockarena-v1-';
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const CONNECT_TIMEOUT = 20000;
// 部屋の一覧。部屋を作った人は、決まった番号の掲示場所を1つ取り、見に来た人へ直接知らせる。見る人は、全部の場所を順に訪ねる。
// 場所の数だけ、同時に一覧へ出せる。増やすと、見る人が接続サービスへ頼む回数も増える
// ?debug=1 で開いた人どうしは別の一覧にする。開発や自動確認の部屋が、遊ぶ人の一覧に混ざらない
const BOARD = PREFIX + (new URLSearchParams(location.search).get('debug') === '1' ? 'test-' : 'open-'), BOARD_PLACES = 8;
const BOARD_AGAIN = 10000; // 空いた場所を取り直す・訪ね直すまで
const BOARD_ANSWER = 10000; // 訪ねた場所の返事を待つ長さ。誰もいなければ、公開サーバーは約5秒で知らせる
const BOARD_VISITORS = 32; // 1つの部屋が同時に知らせる相手の上限
const RELAY_CHECK = 600000; // 中継サーバーの接続情報が古くなっていないかを見る間隔

export class NetError extends Error {}

const SERVICE_DOWN = '接続サービスにつながりません。通信状態を確認して、少し待ってからやり直してください。';
const UNREACHABLE = '部屋はありますが、この回線からはつながりませんでした。少し待ってからやり直すか、別の回線で試してください。';
const NO_ANSWER = '部屋につながりませんでした。通信状態を確認して、少し待ってからやり直してください。';
/** 相手の返事は接続サービスを通って届くので、つながらなくても、届いていれば部屋があると分かる。 */
const answered = (line) => !!line?.remoteDescription;

function loadLibrary() {
  if (window.Peer) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = LIB;
    script.integrity = LIB_INTEGRITY;
    script.crossOrigin = 'anonymous';
    script.onload = resolve;
    script.onerror = () => { script.remove(); reject(new NetError('通信の部品を読み込めませんでした。通信状態を確認してください。')); };
    document.head.append(script);
  });
}

export function normalizeCode(text) {
  const code = String(text ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  return code.length === 6 ? code : null;
}

const randomCode = () => Array.from(crypto.getRandomValues(new Uint8Array(6)), (n) => ALPHABET[n % ALPHABET.length]).join('');

// 相手とつなぐ設定。PeerJS は新しい相手とつなぐたびにこれを読むので、中身を替えれば、開いたままの部屋にも効く
const config = {};
// 中継サーバーの接続情報がないときの設定。PeerJS の既定には PeerJS の中継サーバーも入っているので使わない
const DIRECT = [{ urls: 'stun:stun.l.google.com:19302' }];
async function refreshConfig(asked = relayServers()) {
  const iceServers = await asked;
  Object.assign(config, window.peerjs.util.defaultConfig, { iceServers: iceServers ?? DIRECT });
  // ?relay=1 は、直接つながらない回線を想定して中継サーバー経由だけにする(確認用)
  if (new URLSearchParams(location.search).has('relay')) config.iceTransportPolicy = 'relay';
}
/** 部品と、つなぐ設定をそろえる。どの接続よりも先に呼ぶ。 */
const prepare = async () => { const asked = relayServers(); await loadLibrary(); await refreshConfig(asked); };

function peerOptions() {
  const params = new URLSearchParams(location.search), options = { config };
  // 自動確認では ?debug=1&signal=ポート番号 で、このPCの中の接続サーバー(tools/signal.ps1)を使う
  const port = Number(params.get('signal'));
  if (params.has('debug') && port) Object.assign(options, { host: 'localhost', port, path: '/', secure: false });
  return options;
}

// 無料の公開サーバーはたまに応答しないので、1回だけやり直す
async function openPeer(id) {
  try { return await openPeerOnce(id); }
  catch (e) {
    if (!(e instanceof NetError)) throw e;
    await new Promise((r) => setTimeout(r, 1500));
    return openPeerOnce(id);
  }
}

function openPeerOnce(id) {
  return new Promise((resolve, reject) => {
    const peer = new window.Peer(id, peerOptions());
    const fail = (error) => { clearTimeout(timer); peer.destroy(); reject(error); };
    const timer = setTimeout(() => fail(new NetError(SERVICE_DOWN)), CONNECT_TIMEOUT);
    peer.once('open', () => { clearTimeout(timer); peer.off('error', onError); resolve(peer); });
    const onError = (e) => console.info('PeerJS:', e.type, e.message) || fail(e.type === 'unavailable-id' ? e
      : new NetError(e.type === 'browser-incompatible' ? 'このブラウザはオンライン対戦に対応していません。' : SERVICE_DOWN));
    peer.on('error', onError);
  });
}

/** 1本の接続を、send / close / onMessage / onClose だけの形にする。 */
function wrap(conn) {
  let closed = false;
  const link = {
    onMessage: () => {},
    onClose: () => {},
    /** keep なら、混んでいても捨てない。 */
    send(data, keep = false) {
      // 送りきれずに溜まっているときは、位置の知らせを捨てる。撃破は一度しか知らせないので、それが載ったものは捨てない
      const skippable = !keep && (data.type === 'state' || (data.type === 'snapshot' && !data.events.some((e) => e.type === 'kill')));
      if (!conn.open || (skippable && conn.dataChannel?.bufferedAmount > 65536)) return;
      conn.send(data);
    },
    close() { closed = true; conn.close(); },
  };
  const gone = () => { if (!closed) { closed = true; link.onClose(); } };
  conn.on('data', (d) => { if (!closed) link.onMessage(d); });
  conn.on('close', gone);
  conn.on('error', gone);
  conn.on('iceStateChanged', (state) => { if (state === 'failed' || state === 'closed') gone(); });
  return link;
}

function keepRegistered(peer, onStatus) {
  peer.on('disconnected', () => {
    if (peer.destroyed) return;
    onStatus('接続サービスとの通信が切れました。再接続しています(今いる人との対戦は続きます)。');
    setTimeout(() => { if (!peer.destroyed && peer.disconnected) peer.reconnect(); }, 3000);
  });
  peer.on('open', () => onStatus(''));
  const timer = setInterval(refreshConfig, RELAY_CHECK);
  peer.on('close', () => clearInterval(timer));
}

export async function hostRoom({ onJoin, onStatus }) {
  await prepare();
  let peer, code;
  for (let attempt = 0; !peer; attempt++) {
    code = randomCode();
    try { peer = await openPeer(PREFIX + code); }
    catch (e) { if (e instanceof NetError || attempt > 3) throw e instanceof NetError ? e : new NetError(SERVICE_DOWN); }
  }
  keepRegistered(peer, onStatus);
  peer.on('error', () => {}); // 個々の参加者の失敗は、その接続の close で扱う
  peer.on('connection', (conn) => {
    const link = wrap(conn);
    conn.on('open', () => onJoin(link));
  });
  // 退出の知らせが相手に届いてから閉じる
  return { code, close: () => setTimeout(() => peer.destroy(), 300) };
}

export async function joinRoom(code) {
  await prepare();
  const peer = await openPeer(undefined);
  return new Promise((resolve, reject) => {
    let joined = false, line = null;
    // つながった後の接続サービスの不調は、対戦(直接の接続)に影響しないので無視する
    const fail = (message) => { if (joined) return; clearTimeout(timer); peer.destroy(); reject(new NetError(message)); };
    const lost = () => fail(answered(line) ? UNREACHABLE : NO_ANSWER);
    const timer = setTimeout(lost, CONNECT_TIMEOUT);
    peer.on('error', (e) => {
      console.info('PeerJS:', e.type, e.message);
      if (e.type === 'webrtc') lost();
      else fail(e.type === 'peer-unavailable' ? '部屋が見つかりません。招待コードを確認してください。部屋を作った人が退出した可能性もあります。' : SERVICE_DOWN);
    });
    peer.on('disconnected', () => console.info('PeerJS: disconnected'));
    const conn = peer.connect(PREFIX + code, { reliable: true, serialization: 'json' });
    line = conn.peerConnection; // 切れると conn からは外れる
    const link = wrap(conn);
    link.onClose = lost;
    conn.on('open', () => {
      clearTimeout(timer);
      joined = true;
      link.onClose = () => {};
      resolve({ link, close: () => { link.close(); peer.destroy(); } });
    });
  });
}

/** 作った部屋を一覧に出す。出せているかが変わると onListed(true / false) を呼ぶ。場所が空いていなければ、空くまで待つ。 */
export function listRoom(onListed) {
  const visitors = new Set();
  let peer = null, card = null, over = false, timer = 0;
  const lose = () => {
    peer = null;
    visitors.clear();
    if (over) return;
    onListed(false);
    timer = setTimeout(claim, BOARD_AGAIN);
  };
  async function claim() {
    const first = Math.floor(Math.random() * BOARD_PLACES);
    for (let i = 0; i < BOARD_PLACES && !over; i++) {
      let made;
      try { made = await openPeerOnce(BOARD + (first + i) % BOARD_PLACES); }
      catch (e) { if (e instanceof NetError) break; continue; } // 先に取られていたら、次の場所へ
      if (over) { made.destroy(); return; }
      peer = made;
      peer.on('error', () => {});
      peer.on('disconnected', () => { if (peer === made) { made.destroy(); lose(); } });
      peer.on('connection', (conn) => {
        if (visitors.size >= BOARD_VISITORS) { conn.close(); return; }
        const link = wrap(conn);
        visitors.add(link);
        link.onClose = () => visitors.delete(link);
        conn.on('open', () => { if (card) link.send(card); });
      });
      onListed(true);
      return;
    }
    if (!over) lose();
  }
  claim();
  return {
    tell(latest) { card = latest; for (const link of visitors) link.send(card); },
    close() { over = true; clearTimeout(timer); peer?.destroy(); },
  };
}

/**
 * 一覧を見る。部屋とつながるたびに onFound(link) を、全部の場所を一度見終えるたびに onSearched(部屋はあるのにつながらなかった数) を呼ぶ。
 * wanted() は、まだ見ているか。用意を待つ間に閉じられていたら、知らない人の部屋へはつながない。
 */
export async function watchRooms({ onFound, onSearched, wanted }) {
  const nothing = { close() {} };
  await prepare();
  if (!wanted()) return nothing;
  const peer = await openPeer(undefined), visits = new Map();
  if (!wanted()) { peer.destroy(); return nothing; }
  let timer = 0;
  keepRegistered(peer, () => {});
  peer.on('error', (e) => { if (e.type === 'peer-unavailable') for (const [id, visit] of visits) if (e.message.endsWith(id)) visit.nobody(); });
  const visit = (id) => new Promise((done) => {
    const conn = peer.connect(id, { reliable: true, serialization: 'json' });
    if (!conn) { done(false); return; }
    const line = conn.peerConnection; // 切れると conn からは外れる
    let met = false;
    const end = () => { clearTimeout(limit); if (visits.get(id) === mine) visits.delete(id); done(!met && answered(line)); };
    const mine = { nobody: () => { if (!conn.open) { conn.close(); end(); } } };
    const limit = setTimeout(mine.nobody, BOARD_ANSWER);
    visits.set(id, mine);
    const link = wrap(conn);
    conn.on('open', () => { met = true; clearTimeout(limit); onFound(link); done(false); });
    conn.on('close', end);
    conn.on('iceStateChanged', (state) => { if (state === 'failed') { conn.close(); end(); } });
  });
  const search = async () => {
    if (!peer.disconnected) {
      const empty = Array.from({ length: BOARD_PLACES }, (_, i) => BOARD + i).filter((id) => !visits.has(id));
      const missed = await Promise.all(empty.map(visit));
      if (peer.destroyed) return;
      onSearched(missed.filter(Boolean).length);
    }
    timer = setTimeout(search, BOARD_AGAIN);
  };
  search();
  return { close: () => { clearTimeout(timer); peer.destroy(); } };
}
