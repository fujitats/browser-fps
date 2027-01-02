// Cloudflare の中継サーバー(TURN)を使うための、期限つきの接続情報を渡す。入れ方は docs/turn.md。
// 本物のキーはここにも公開ページにも書かず、Workers の秘密の設定(TURN_KEY_ID・TURN_KEY_API_TOKEN)から読む。
const LIFETIME = 6 * 60 * 60; // 接続情報が使える秒。ゲームは1時間ごとに取り直す(godot/web/relay.js)ので、つないでから5時間は続く
const LOCAL = /^http:\/\/localhost(:\d+)?$/; // 手元の確認用(tools/serve.ps1)

export default {
  async fetch(request, env) {
    const origin = request.headers.get('Origin') ?? '';
    const headers = { 'Cache-Control': 'no-store', Vary: 'Origin' };
    const refuse = (status) => new Response(null, { status, headers });
    if (!env.SITES.split(' ').includes(origin) && !LOCAL.test(origin)) return refuse(403);
    headers['Access-Control-Allow-Origin'] = origin;
    if (request.method !== 'GET') return refuse(405);

    // Origin はブラウザー以外なら偽れるので、回数でも抑える。1人が使いすぎても、ほかの人の分は減らさない順に数える
    const visitor = await env.PER_VISITOR.limit({ key: request.headers.get('CF-Connecting-IP') ?? '' });
    if (!visitor.success || !(await env.EVERYONE.limit({ key: 'all' })).success) return refuse(429);

    try {
      const answer = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${env.TURN_KEY_ID}/credentials/generate-ice-servers`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${env.TURN_KEY_API_TOKEN}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ ttl: LIFETIME }),
      });
      if (!answer.ok) throw new Error(`Cloudflare が ${answer.status} を返しました`);
      const { iceServers } = await answer.json();
      return Response.json({ iceServers }, { headers });
    } catch (e) {
      console.error(e.message); // wrangler tail で見られる。キーは出さない
      return refuse(502);
    }
  },
};
