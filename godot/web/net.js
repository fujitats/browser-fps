// ゲームと、接続の部品(peer.js)のつなぎ。tools/ci/build-site.sh が、どちらも公開するものの中に置く。
// 起きたことは溜めておき、ゲームが take() で取りに来る。使う側は godot/net/browser_network.gd だけ。
import { hostRoom, joinRoom, listRoom, watchRooms, NetError } from './peer.js';

let queue = [], links = new Map(), nextLink = 1, room = null, farewell = null, listing = null;
let turn = 0; // 入り直すたびに増える。前の部屋の知らせが、次の部屋に混ざらないようにする

async function open(connect) {
  leave();
  const mine = turn, push = (...event) => { if (mine === turn) queue.push(event); };
  const add = (link) => {
    if (mine !== turn) return;
    const id = nextLink++;
    links.set(id, link);
    link.onMessage = (message) => push('message', id, message);
    link.onClose = () => { links.delete(id); push('closed', id); };
    push('joined', id);
  };
  try {
    const opened = await connect(add, push, () => mine === turn);
    if (mine !== turn) opened.close(); // 待っている間にやめた
    else room = opened;
  } catch (e) {
    if (!(e instanceof NetError)) console.error(e);
    push('failed', e instanceof NetError ? e.message : '開始できませんでした。ページを再読み込みしてください。');
  }
}

function leave() {
  if (farewell) for (const link of links.values()) link.send(farewell);
  listing?.close();
  room?.close();
  turn++;
  queue = []; links = new Map(); room = farewell = listing = null;
}

window.blockArenaNet = {
  /** 部屋を作る。bye は、部屋を閉じるときに全員へ送る知らせ(JSON)。 */
  host: (bye) => { open(async (add, push) => {
    const made = await hostRoom({ onJoin: add, onStatus: (text) => push('status', text) });
    push('opened', made.code);
    return made;
  }).then(() => { if (room) farewell = JSON.parse(bye); }); },
  join: (code) => { open(async (add) => { const { link, close } = await joinRoom(code); add(link); return { close }; }); },
  /** 作った部屋を一覧に出し、中身を新しくする。部屋を閉じると消える。 */
  advertise: (json) => {
    if (!room) return;
    const mine = turn;
    listing ??= listRoom((shown) => { if (mine === turn) queue.push(['listed', shown]); });
    listing.tell(JSON.parse(json));
  },
  /** 一覧を見る。部屋ごとに1本つながり、その部屋のようすが message で届く。leave でやめる。 */
  watch: () => { open((add, push, wanted) => watchRooms({ onFound: add, onSearched: (missed) => push('searched', missed), wanted })); },
  send: (id, json, keep) => { links.get(id)?.send(JSON.parse(json), keep); },
  /** 断る知らせが届いてから切れるように、ms だけ待てる。 */
  close: (id, ms) => { const link = links.get(id); links.delete(id); setTimeout(() => link?.close(), ms); },
  leave,
  take: () => { if (!queue.length) return ''; const events = JSON.stringify(queue); queue = []; return events; },
};
addEventListener('pagehide', leave);
