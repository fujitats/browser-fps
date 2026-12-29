#!/usr/bin/env bash
# 公開するもの一式を _site/ に作る。ルート(入り口)に Godot 版、js/ に JS 版を置く。godot/ は前の Godot 版の場所で、入り口へ転送する。
# 使い方: tools/ci/build-site.sh <Godot の実行ファイル>
set -euo pipefail
cd "$(dirname "$0")/../.."
godot=$1
fail() { echo "NG: $1" >&2; exit 1; }

rm -rf _site godot/build
mkdir -p _site/js _site/godot godot/build/web
"$godot" --headless --path godot --import
"$godot" --headless --path godot --export-release Web build/web/index.html
cp -r godot/build/web/. _site/
cp godot/licenses.txt _site/
cp godot/web/*.js js/net/peer.js _site/ # 接続の部品は JS 版と同じものを使う
cp -r index.html style.css js _site/js/
cp tools/ci/moved.html _site/godot/index.html

for file in index.html index.js index.wasm index.pck licenses.txt net.js peer.js background.js; do
  [ -s "_site/$file" ] || fail "Godot 版の $file がありません。上の書き出しのエラーを見てください。"
done
# GitHub Pages は COOP/COEP のヘッダーを付けられないので、スレッドを使う書き出しだと起動しない
grep -q 'GODOT_THREADS_ENABLED = false' _site/index.html || fail "スレッドを使う書き出しになっています。export_presets.cfg の variant/thread_support を false にしてください。"
# 書き出した中身だけで起動し、タイトル画面が動くか(画面は開かない)
log=$("$godot" --headless --path _site --main-pack index.pck --quit-after 60 2>&1) || fail "書き出したゲームが起動しません: $log"
! grep -q 'ERROR' <<< "$log" || fail "書き出したゲームの起動でエラーが出ました: $log"
echo "OK: _site/ ができました"
