# Downloads the pinned native libraries, checks their hashes and lays them out in pkg/engine/vendor.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot
$v = Join-Path $root 'pkg/engine/vendor'
$stamp = 'wgpu 29.0.1.1 sdl 3.4.22 stb f0569113'
if ((Test-Path "$v/stamp") -and (Get-Content "$v/stamp") -eq $stamp) { 'vendor is up to date'; exit 0 }
$dl = Join-Path $v 'dl'
New-Item -ItemType Directory -Force $dl, "$v/include/webgpu", "$v/include/SDL3", "$v/lib", "$v/bin" | Out-Null
function Fetch($url, $sha, $name) {
    $f = Join-Path $dl $name
    Invoke-WebRequest -UseBasicParsing $url -OutFile $f
    $got = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
    if ($got -ne $sha) { Remove-Item $f; throw "hash mismatch for ${name}: got $got, want $sha" }
    $f
}
$w = Fetch 'https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-windows-x86_64-msvc-release.zip' '7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132' 'wgpu.zip'
$s = Fetch 'https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-devel-3.4.22-VC.zip' '8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b' 'sdl.zip'
$t = Fetch 'https://raw.githubusercontent.com/nothings/stb/f0569113c93ad095470c54bf34a17b36646bbbb5/stb_truetype.h' 'ecd30b05e0dd4fea3a13c26810dd9e1992dc379049482c393d5a19e6b5090aab' 'stb_truetype.h'
Copy-Item $t "$v/include/"
Expand-Archive -Force $w "$dl/wgpu"
Expand-Archive -Force $s "$dl/sdl"
Copy-Item "$dl/wgpu/include/webgpu/*" "$v/include/webgpu/"
Copy-Item "$dl/wgpu/lib/wgpu_native.dll" "$v/bin/"
Copy-Item "$dl/wgpu/lib/wgpu_native.dll.lib" "$v/lib/wgpu_native.lib"
Copy-Item "$dl/sdl/SDL3-3.4.22/include/SDL3/*" "$v/include/SDL3/"
Copy-Item "$dl/sdl/SDL3-3.4.22/lib/x64/SDL3.dll" "$v/bin/"
Copy-Item "$dl/sdl/SDL3-3.4.22/lib/x64/SDL3.lib" "$v/lib/"
Remove-Item -Recurse -Force $dl
Set-Content "$v/stamp" $stamp
'vendor ready'
