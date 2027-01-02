// 直接つながらない回線のための、中継サーバーの接続情報(ICE サーバーの一覧)を受け取る。渡す側は workers/turn-credentials/。
import { RELAY_URL } from './relay-url.js';
const ANSWER = 4000; // 返事を待つ長さ。過ぎたら直接の接続だけで始める
const FRESH = 3600000; // 受け取ったものを使い回す長さ。期限(6時間)より十分短くし、つないだ後に切れないようにする

let servers = null, got = 0, asking = null;

// 自動確認では ?debug=1&turn=ポート番号 で、このPCの中の中継サーバー(tools/turn.mjs)を使う。turn=0 か、signal だけを付けると使わない
function address() {
  const params = new URLSearchParams(location.search);
  if (!params.has('debug') || !(params.has('turn') || params.has('signal'))) return RELAY_URL;
  return Number(params.get('turn')) ? `http://localhost:${Number(params.get('turn'))}/` : '';
}

async function ask(url) {
  try {
    const answer = await fetch(url, { signal: AbortSignal.timeout(ANSWER) });
    if (!answer.ok) throw new Error(`HTTP ${answer.status}`);
    const { iceServers } = await answer.json();
    if (!Array.isArray(iceServers) || !iceServers.length || !iceServers.every((s) => s?.urls)) throw new Error('一覧の形が違います');
    servers = iceServers;
    got = Date.now();
  } catch (e) { console.info('中継サーバーの接続情報を受け取れません:', e.message); } // 前に受け取ったものがあれば、それを使い続ける
}

/** ICE サーバーの一覧。古ければ受け取り直す。受け取れたことがなければ null。 */
export async function relayServers() {
  const url = address();
  if (url && (!servers || Date.now() - got > FRESH)) await (asking ??= ask(url).finally(() => { asking = null; }));
  return servers;
}
