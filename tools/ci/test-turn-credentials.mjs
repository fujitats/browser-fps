// 中継サーバーの接続情報を渡す処理(workers/turn-credentials/)のテスト。Cloudflare の返事は偽物に差し替える。
// 使い方: node --test tools/ci/test-turn-credentials.mjs
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker from '../../workers/turn-credentials/worker.mjs';

const SITE = 'https://fujitats.github.io';
const iceServers = [{ urls: ['stun:stun.cloudflare.com:3478'] }, { urls: ['turn:turn.cloudflare.com:3478?transport=udp'], username: 'u', credential: 'c' }];
const limiter = (success = true) => ({ keys: [], async limit({ key }) { this.keys.push(key); return { success }; } });
const logs = [];
console.error = (text) => logs.push(text);

async function call({ origin = SITE, method = 'GET', answer = () => Response.json({ iceServers }, { status: 201 }), ...env } = {}) {
  const asked = [];
  globalThis.fetch = async (url, options) => { asked.push({ url, ...options }); return answer(); };
  const headers = { 'CF-Connecting-IP': '192.0.2.1', ...(origin && { Origin: origin }) };
  const response = await worker.fetch(new Request('https://relay.test/', { method, headers }),
    { SITES: `${SITE} https://other.test`, TURN_KEY_ID: 'key-id', TURN_KEY_API_TOKEN: 'secret-token', PER_VISITOR: limiter(), EVERYONE: limiter(), ...env });
  return { response, asked };
}

test('公開中のサイトと手元の確認からは、6時間使える接続情報を受け取れる', async () => {
  for (const origin of [SITE, 'https://other.test', 'http://localhost:8123']) {
    const { response, asked } = await call({ origin });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Access-Control-Allow-Origin'), origin);
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    assert.deepEqual(await response.json(), { iceServers });
    assert.equal(asked[0].url, 'https://rtc.live.cloudflare.com/v1/turn/keys/key-id/credentials/generate-ice-servers');
    assert.equal(asked[0].headers.Authorization, 'Bearer secret-token');
    assert.deepEqual(JSON.parse(asked[0].body), { ttl: 21600 });
  }
});

test('ほかのサイトや、違う頼み方には、Cloudflare に頼まずに断る', async () => {
  for (const origin of ['https://evil.test', `${SITE}.evil.test`, 'http://localhost.evil.test', 'https://github.io', 'null', '']) {
    const { response, asked } = await call({ origin });
    assert.deepEqual([response.status, response.headers.get('Access-Control-Allow-Origin'), asked.length], [403, null, 0], origin);
  }
  const { response, asked } = await call({ method: 'POST' });
  assert.deepEqual([response.status, asked.length], [405, 0]);
});

test('呼ばれすぎたら断り、1人が使いすぎても全員の分は減らさない', async () => {
  const visitor = limiter(false), everyone = limiter();
  const one = await call({ PER_VISITOR: visitor, EVERYONE: everyone });
  assert.deepEqual([one.response.status, one.asked.length, visitor.keys, everyone.keys], [429, 0, ['192.0.2.1'], []]);
  const all = await call({ EVERYONE: limiter(false) });
  assert.deepEqual([all.response.status, all.asked.length], [429, 0]);
});

test('Cloudflare が断っても、つながらなくても、キーを漏らさずに失敗を返す', async () => {
  for (const answer of [() => new Response('secret-token', { status: 401 }), () => { throw new TypeError('つながらない'); }, () => new Response('<html>')]) {
    const { response } = await call({ answer });
    assert.deepEqual([response.status, await response.text()], [502, '']);
  }
  assert.equal(logs.length, 3);
  assert.ok(!logs.join().includes('secret-token'));
});

test('設定のファイルに、Worker が読む名前がそろっていて、秘密の値がない', async () => {
  const toml = await readFile(new URL('../../workers/turn-credentials/wrangler.toml', import.meta.url), 'utf8');
  for (const name of ['SITES = "https://fujitats.github.io"', 'required = ["TURN_KEY_ID", "TURN_KEY_API_TOKEN"]', 'name = "PER_VISITOR"', 'name = "EVERYONE"']) assert.ok(toml.includes(name), name);
  assert.doesNotMatch(toml, /^TURN_KEY/m);
});
