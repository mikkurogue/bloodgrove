#!/usr/bin/env bash
# Downloads the pinned native libraries for Linux, checks their hashes and lays them out in pkg/engine/vendor.
# Both are linked statically, so the game needs nothing from them at run time. Building SDL needs cmake, a C
# compiler and the X11, Wayland and audio headers listed in the README.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
v="$root/pkg/engine/vendor"
stamp='linux wgpu 29.0.1.1 sdl 3.4.22 stb f0569113'
if [ -f "$v/stamp" ] && [ "$(cat "$v/stamp")" = "$stamp" ]; then echo 'vendor is up to date'; exit 0; fi
rm -rf "$v"; mkdir -p "$v/dl" "$v/include/webgpu" "$v/lib"
fetch() { curl -fsSL --retry 3 -o "$v/dl/$3" "$1"; echo "$2  $v/dl/$3" | sha256sum -c --quiet -; }
fetch https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip 95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a wgpu.zip
fetch https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-3.4.22.tar.gz 60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427 sdl.tar.gz
fetch https://raw.githubusercontent.com/nothings/stb/f0569113c93ad095470c54bf34a17b36646bbbb5/stb_truetype.h ecd30b05e0dd4fea3a13c26810dd9e1992dc379049482c393d5a19e6b5090aab stb_truetype.h
cp "$v/dl/stb_truetype.h" "$v/include/"
unzip -q "$v/dl/wgpu.zip" -d "$v/dl/wgpu"
cp "$v"/dl/wgpu/include/webgpu/* "$v/include/webgpu/"
cp "$v/dl/wgpu/lib/libwgpu_native.a" "$v/lib/"
tar -xzf "$v/dl/sdl.tar.gz" -C "$v/dl"
cmake -S "$v/dl/SDL3-3.4.22" -B "$v/dl/build" -DCMAKE_BUILD_TYPE=Release -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TESTS=OFF -DCMAKE_INSTALL_PREFIX="$v/dl/out" -DCMAKE_INSTALL_LIBDIR=lib > "$v/dl/cmake.log" || { tail -40 "$v/dl/cmake.log"; exit 1; }
cmake --build "$v/dl/build" -j "$(nproc)" > "$v/dl/make.log" || { tail -40 "$v/dl/make.log"; exit 1; }
cmake --install "$v/dl/build" > /dev/null
cp -r "$v/dl/out/include/SDL3" "$v/include/"
cp "$v/dl/out/lib/libSDL3.a" "$v/lib/"
rm -rf "$v/dl"
echo "$stamp" > "$v/stamp"
echo 'vendor ready'
