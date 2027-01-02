// 自動確認用の中継サーバー。Cloudflare の代わりに、このPCの中だけで中継(TURN)する。確認に要る分しか作っていない。
// 接続情報は、公開するものと同じ workers/turn-credentials/worker.mjs に作らせる。Cloudflare への頼みだけ、ここで偽の返事をする。
// 使い方: node tools/turn.mjs ポート番号 (接続情報は http://localhost:番号/ 、中継は UDP の同じ番号)
import { createSocket } from 'node:dgram';
import { createHash, createHmac, randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import worker from '../workers/turn-credentials/worker.mjs';

const PORT = Number(process.argv[2]), HOST = '127.0.0.1', REALM = 'check', COOKIE = 0x2112a442;
const username = 'guest', credential = randomBytes(12).toString('hex');
const key = createHash('md5').update(`${username}:${REALM}:${credential}`).digest();

// ---- 接続情報 ----
globalThis.fetch = async () => Response.json({ iceServers: [{ urls: [`turn:${HOST}:${PORT}?transport=udp`], username, credential }] }, { status: 201 });
const open = { limit: async () => ({ success: true }) };
const env = { SITES: '', TURN_KEY_ID: 'check', TURN_KEY_API_TOKEN: 'check', PER_VISITOR: open, EVERYONE: open };
let relayed = 0; // 中継したデータのバイト数。GET /relayed で見る
createServer(async (request, response) => {
  if (request.url === '/relayed') { response.end(String(relayed)); return; }
  const answer = await worker.fetch(new Request(`http://localhost:${PORT}${request.url}`, { method: request.method, headers: request.headers }), env);
  response.writeHead(answer.status, Object.fromEntries(answer.headers)).end(await answer.text());
}).listen(PORT, 'localhost');

// ---- 中継(RFC 8656 の一部) ----
const ATTR = { user: 0x06, integrity: 0x08, error: 0x09, channel: 0x0c, lifetime: 0x0d, peer: 0x12, data: 0x13, realm: 0x14, nonce: 0x15, relayed: 0x16, mapped: 0x20 };
const u16 = (n) => Buffer.from([n >> 8, n & 255]), u32 = (n) => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; };
const attribute = (type, value) => Buffer.concat([u16(type), u16(value.length), value, Buffer.alloc(-value.length & 3)]);
/** アドレスは、決まった数と重ねて隠す決まり。読むときも書くときも同じ計算になる。 */
const hide = (b) => { const out = Buffer.from(b); out.writeUInt16BE(out.readUInt16BE(2) ^ (COOKIE >>> 16), 2); out.writeUInt32BE((out.readUInt32BE(4) ^ COOKIE) >>> 0, 4); return out; };
const address = ({ address: ip, port }) => hide(Buffer.concat([u16(1), u16(port), Buffer.from(ip.split('.').map(Number))]));
const readAddress = (b) => { const plain = hide(b); return { port: plain.readUInt16BE(2), address: [...plain.subarray(4, 8)].join('.') }; };
const sign = (b) => createHmac('sha1', key).update(b).digest();

function message(type, id, attributes, signed = false) {
  const body = Buffer.concat(attributes), head = (length) => Buffer.concat([u16(type), u16(length), u32(COOKIE), id]);
  if (!signed) return Buffer.concat([head(body.length), body]);
  const whole = Buffer.concat([head(body.length + 24), body]); // 長さには、署名の分も入れてから署名する
  return Buffer.concat([whole, attribute(ATTR.integrity, sign(whole))]);
}

function read(packet) {
  const found = {};
  for (let at = 20; at + 4 <= packet.length;) {
    const type = packet.readUInt16BE(at), length = packet.readUInt16BE(at + 2);
    found[type] ??= { at, value: packet.subarray(at + 4, at + 4 + length) };
    at += 4 + length + (-length & 3);
  }
  return found;
}

/** 渡した接続情報(名前とパスワード)で署名されているか。 */
function allowed(packet, attributes) {
  const mark = attributes[ATTR.integrity];
  if (!mark || String(attributes[ATTR.user]?.value) !== username) return false;
  const covered = Buffer.from(packet.subarray(0, mark.at));
  covered.writeUInt16BE(mark.at + 24 - 20, 2);
  return sign(covered).equals(mark.value);
}

const lines = new Map(); // 借りている人ごとの、中継の口
const server = createSocket('udp4');
server.on('message', async (packet, from) => {
  const who = `${from.address}:${from.port}`, line = lines.get(who), reply = (b) => server.send(b, from.port, from.address);
  const forward = (data, to) => { relayed += data.length; line.socket.send(data, to.port, to.address); };
  if (packet[0] >> 6 === 1) { // 番号で送る短い形
    const to = line?.channels.get(packet.readUInt16BE(0));
    if (to) forward(packet.subarray(4, 4 + packet.readUInt16BE(2)), to);
    return;
  }
  const type = packet.readUInt16BE(0), id = packet.subarray(8, 20), attributes = read(packet), get = (name) => attributes[ATTR[name]]?.value;
  if (type === 0x0016) { if (line) forward(get('data'), readAddress(get('peer'))); return; } // 送る
  if (type === 0x0001) { reply(message(0x0101, id, [attribute(ATTR.mapped, address(from))])); return; }
  if (![0x0003, 0x0004, 0x0008, 0x0009].includes(type)) return;
  if (!allowed(packet, attributes)) {
    reply(message(type | 0x0110, id, [attribute(ATTR.error, Buffer.from([0, 0, 4, 1])), attribute(ATTR.realm, Buffer.from(REALM)), attribute(ATTR.nonce, Buffer.from('check'))]));
    return;
  }
  const answer = [];
  if (type === 0x0003) { // 借りる
    let made = line;
    if (!made) {
      made = { socket: createSocket('udp4'), channels: new Map() };
      lines.set(who, made);
      made.socket.on('error', () => {});
      made.socket.on('message', (data, peer) => {
        const channel = [...made.channels].find(([, to]) => to.port === peer.port && to.address === peer.address)?.[0];
        reply(channel ? Buffer.concat([u16(channel), u16(data.length), data]) : message(0x0017, randomBytes(12), [attribute(ATTR.peer, address(peer)), attribute(ATTR.data, data)]));
      });
      made.ready = new Promise((done) => made.socket.bind(0, HOST, done));
    }
    await made.ready;
    answer.push(attribute(ATTR.relayed, address(made.socket.address())), attribute(ATTR.mapped, address(from)), attribute(ATTR.lifetime, u32(600)));
  } else if (type === 0x0004) { // 続けるか、返す
    const seconds = get('lifetime')?.readUInt32BE(0) ?? 600;
    if (!seconds && line) { line.socket.close(); lines.delete(who); }
    answer.push(attribute(ATTR.lifetime, u32(seconds)));
  } else if (type === 0x0009) line?.channels.set(get('channel').readUInt16BE(0), readAddress(get('peer')));
  reply(message(type | 0x0100, id, answer, true));
});
server.on('error', () => {}); // 先に閉じた相手への返事は、届かなくてよい
server.bind(PORT, HOST);
