# 別の回線の人ともつなぐ（中継サーバー）

ゲームは、ふだんブラウザ同士を直接つなぎます。会社や学校の回線、一部の携帯回線などで直接つながらないときだけ、Cloudflare の中継サーバー（Realtime TURN）を通します。入れるまでは、直接の接続だけで動きます。

## 入れ方（持ち主がする）

Cloudflare のアカウントと Node.js が要ります。20分ほどです。

1. **登録する**: https://dash.cloudflare.com/sign-up で Cloudflare に登録します。支払い方法の登録を求められたら、下の「費用」を見てから決めてください。
2. **TURN のキーを作る**: ダッシュボードの Realtime → TURN Server で、キーを作ります（名前は `gunbage` など）。出てきた**キー ID** と **API トークン**を控えます。API トークンは、このときしか見られません。
3. **ログインする**: このリポジトリの `workers/turn-credentials/` で、コマンドを流します。ブラウザが開くので、許可します。

   ```powershell
   cd workers/turn-credentials
   npx wrangler@4 login
   ```

4. **秘密の設定を入れる**: 1行ずつ流し、聞かれたら控えた値を貼ります。初回は、`gunbage-turn` という Worker を新しく作るか聞かれるので、`y` と答えます。

   ```powershell
   npx wrangler@4 secret put TURN_KEY_ID
   npx wrangler@4 secret put TURN_KEY_API_TOKEN
   ```

5. **デプロイする**: 初めてなら、`workers.dev` のアドレスに使う名前を聞かれます。終わると `https://gunbage-turn.（決めた名前）.workers.dev` が出ます。

   ```powershell
   npx wrangler@4 deploy
   ```

6. **ゲームに入れる**: `godot/web/relay-url.js` の `RELAY_URL` に、出たアドレスを入れます。main に入ると、公開中のゲームに反映されます。このアドレスは、公開してかまいません。

   ```js
   export const RELAY_URL = 'https://gunbage-turn.（決めた名前）.workers.dev';
   ```

API トークンは、リポジトリにもゲームのページにも書かないでください。

## 確かめ方

1. 接続情報が出るか見ます。`turn:turn.cloudflare.com` を含む一覧が出れば成功です。

   ```powershell
   curl.exe -i -H "Origin: https://fujitats.github.io" https://gunbage-turn.（決めた名前）.workers.dev
   ```

   | 番号 | 意味 |
   | --- | --- |
   | 403 | 許していないサイトから呼んだ。`wrangler.toml` の `SITES` を見る |
   | 429 | 呼ばれすぎ。1分待つ |
   | 502 | Cloudflare が断った。キー ID と API トークンを入れ直す。理由は `npx wrangler@4 tail` を流しながら呼ぶと出る |

2. 2台のパソコンで https://fujitats.github.io/browser-fps/?debug=1&relay=1 を開き、片方で部屋を作って、もう片方が入ります。`relay=1` は中継だけを使うので、入れれば中継サーバーが働いています。
3. 仕上げに、片方をスマホのテザリングにつないで、`relay=1` を付けずに入ります。

## 費用（2026年12月に Cloudflare の資料で確認）

- **中継サーバー**: Cloudflare から出ていく通信が、毎月 1,000GB まで無料です。超えた分は 1GB につき 0.05 ドルです（100GB 超えて 5 ドル）。
- **接続情報を渡す Worker**: 無料プランで1日 10 万回まで呼べます。超えると、次の日（UTC）まで止まり、直接の接続だけになります。

この PC の中で2人の部屋を中継して測ると、毎秒約 21KB（1時間で約 75MB）でした。人数や撃ち合いで数倍になるとしても、1,000GB は中継する人の合計で数千時間分です。直接つながる人の通信は、中継サーバーを通りません。

無料の分を超えても、中継は自動では止まりません。ダッシュボードの Notifications で使用量の知らせを入れ、ときどき Realtime の使用量を見てください。

## 使われすぎたら

呼べるのは、公開中のサイトと `http://localhost` だけです。1人につき1分に20回、全員で1分に120回までにしています（Cloudflare の拠点ごとの、おおよその数）。ただし、ブラウザ以外のプログラムはサイトの名前を偽れるので、完全には防げません。

おかしな使われ方をしていたら、ダッシュボードで TURN のキーを消します。新しくつなぐ人は直接の接続だけに戻り、ゲームは遊べます。また使うときは、新しいキーを作って手順4からやり直します。

## 作り

- `workers/turn-credentials/worker.mjs` が、API トークンを使って、6時間だけ使える接続情報（ICE サーバーの一覧）を Cloudflare から受け取って渡します。
- `godot/web/relay.js` がそれを受け取ります。部屋を作る・入る・一覧を見る前に受け取り、1時間は使い回します。部屋や一覧を開いている間は、古くなると取り直します。4秒で返事がなければ、直接の接続だけで始めます。
- `godot/web/peer.js` が、受け取った一覧を PeerJS に渡します。
- つながらなくても相手の返事は届くので、「部屋はあるのにつながらない」ことが分かります。一覧と、入ろうとした画面に出します。
- 中継の接続情報は、どちらか片方が受け取れていれば足ります。
- `tools/turn.mjs` は、自動確認用の小さな中継サーバーです。Worker は本物のコードを動かし、Cloudflare にはつながりません。`?debug=1&turn=ポート番号` で使い、`turn=0` で中継サーバーを使わなくなります。
