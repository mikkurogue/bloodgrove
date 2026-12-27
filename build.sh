#!/usr/bin/env bash
# Builds the game on Linux. ./build.sh builds out/bloodgrove, and takes run, test or dist.
set -euo pipefail
cd "$(dirname "$0")"
command -v blood > /dev/null || { echo 'The Blood compiler is not on PATH. See the README.'; exit 1; }
bash tools/fetch.sh
blood pkg fetch
mkdir -p out
sum="$(cat pkg/sound/*.blood | sha256sum)"
if [ ! -f out/sound.pack ] || [ "$(cat out/sound.stamp 2>/dev/null)" != "$sum" ]; then
    blood build sound.main -o out/sound
    ./out/sound out/sound.pack
    echo "$sum" > out/sound.stamp
fi
case "${1:-}" in test) blood check game; blood test game --engine vm;; esac
blood build bloodgame.main -o out/bloodgrove
case "${1:-}" in
run) shift; exec ./out/bloodgrove "$@";;
dist)
    d=dist/Bloodgrove
    rm -rf dist; mkdir -p "$d"
    cp out/bloodgrove out/sound.pack docs/PLAY.txt docs/LICENSES.txt "$d/"
    cp tools/icon.png "$d/bloodgrove.png"
    tar -czf dist/bloodgrove-linux-x64.tar.gz -C dist Bloodgrove
    ls -lh dist/*.tar.gz;;
esac
