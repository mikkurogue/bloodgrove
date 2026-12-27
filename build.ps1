# Builds the game on Windows. .\build.ps1 builds out\bloodgrove.exe, -Run starts it, -Dist packs dist\*.zip.
param([switch]$Run, [switch]$Dist, [switch]$Test)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
function Must { if ($LASTEXITCODE -ne 0) { throw "step failed with exit code $LASTEXITCODE" } }
if (-not (Get-Command blood -ErrorAction SilentlyContinue)) { throw 'The Blood compiler is not on PATH. See the README.' }
& "$PSScriptRoot\tools\fetch.ps1"
blood pkg fetch; Must
New-Item -ItemType Directory -Force out | Out-Null
# The sound pack takes a while to bake, so it is only made again when its recipe changes.
$sum = (Get-ChildItem pkg\sound\*.blood | Get-FileHash | ForEach-Object Hash) -join ''
if (-not (Test-Path out\sound.pack) -or -not (Test-Path out\sound.stamp) -or (Get-Content out\sound.stamp) -ne $sum) {
    blood build sound.main -o out/sound.exe; Must
    & .\out\sound.exe out/sound.pack; Must
    Set-Content out\sound.stamp $sum
}
if ($Test) { blood check game; Must; blood test game --engine vm; Must }
blood build bloodgame.main -o out/bloodgrove.exe; Must
Copy-Item pkg\engine\vendor\bin\*.dll out\
if ($Dist) {
    $d = 'dist\Bloodgrove'
    if (Test-Path dist) { Remove-Item -Recurse -Force dist }
    New-Item -ItemType Directory -Force $d | Out-Null
    Copy-Item out\bloodgrove.exe, out\sound.pack, out\SDL3.dll, out\wgpu_native.dll $d
    # A clean Windows does not have the C runtime, so it travels with the game.
    $vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -products * -latest -property installationPath
    $crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT\vcruntime140.dll" | Select-Object -Last 1
    if (-not $crt) { throw 'vcruntime140.dll was not found in Visual Studio' }
    Copy-Item $crt $d
    & "$PSScriptRoot\tools\brand.ps1" "$PWD\$d\bloodgrove.exe" "$PWD\tools\icon.ico"
    Copy-Item docs\PLAY.txt, docs\LICENSES.txt $d
    Compress-Archive -Force $d dist\bloodgrove-windows-x64.zip
    "dist\bloodgrove-windows-x64.zip $([math]::Round((Get-Item dist\bloodgrove-windows-x64.zip).Length / 1MB)) MB"
}
if ($Run) { & .\out\bloodgrove.exe }
