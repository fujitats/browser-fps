#!/usr/bin/env bash
# GitHub Actions(Linux)に Godot と、Web(スレッドなし)の書き出し用の型を入れる。版を変えるときはこのファイルと README を直す。
set -euo pipefail
version=4.7.2
base="https://github.com/godotengine/godot/releases/download/${version}-stable"
binary="Godot_v${version}-stable_linux.x86_64"
templates="Godot_v${version}-stable_export_templates.tpz"
home="$HOME/godot" # Actions のキャッシュに残す場所

if [ ! -x "$home/godot" ]; then
  work=$(mktemp -d)
  cd "$work"
  curl -sSfLO --retry 3 "$base/SHA512-SUMS.txt"
  curl -sSfLO --retry 3 "$base/$binary.zip"
  curl -sSfLO --retry 3 "$base/$templates"
  sha512sum -c SHA512-SUMS.txt --ignore-missing
  mkdir -p "$home/templates"
  unzip -q "$binary.zip"
  unzip -qj "$templates" 'templates/version.txt' 'templates/web_nothreads_*.zip' -d "$home/templates"
  mv "$binary" "$home/godot"
fi
mkdir -p "$HOME/.local/share/godot/export_templates"
ln -sfn "$home/templates" "$HOME/.local/share/godot/export_templates/${version}.stable"
