#!/usr/bin/env bash
# Godot 版のテストを、画面を開かずに流す。
# 使い方: tools/ci/test-godot.sh <Godot の実行ファイル>
set -uo pipefail
cd "$(dirname "$0")/../.."
log=$(mktemp)
"$1" --headless --path godot --import > /dev/null
"$1" --headless --path godot -s addons/gut/gut_cmdln.gd 2>&1 | tee "$log" || exit 1
# GUT は読み込めないテストファイルを飛ばして「成功」で終わるので、ここで失敗にする
if grep -q 'SCRIPT ERROR' "$log"; then
  echo "NG: 読み込めないスクリプトがあります。上の SCRIPT ERROR の行を直してください。" >&2
  exit 1
fi
