# Records the game build the mod was just tested on in proven.txt at the repository root:
# "<exe> <PE timestamp hex> <size>" of bg3.exe and bg3_dx11.exe. The installer compares the
# player's game with these lines and warns when the game is a build nobody has tested.
#
# Releases are built in GitHub Actions, which has no game, so the packages take this file
# from the repository. Run `just prove` after a test run on the current game and commit
# proven.txt with the release; after a game update, before the first release on the new build.
#
# Usage: powershell -File tools\record-proven.ps1 [-GameDir <folder>] [-NoWrite]
#        -NoWrite only returns the lines (tools\package-release.ps1 uses it).
param(
    [string]$GameDir,
    [switch]$NoWrite
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
if (-not $GameDir) { $GameDir = & (Join-Path $PSScriptRoot 'find-game.ps1') }
if (-not $GameDir) { throw 'Game not found. Specify -GameDir.' }

[string[]]$lines = foreach ($exe in 'bg3.exe', 'bg3_dx11.exe') {
    $path = Join-Path $GameDir "bin\$exe"
    $bytes = [IO.File]::ReadAllBytes($path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    $ts = [BitConverter]::ToUInt32($bytes, $pe + 8)
    '{0} {1:x8} {2}' -f $exe, $ts, $bytes.Length
}
if ($NoWrite) { return $lines }
[IO.File]::WriteAllLines((Join-Path $root 'proven.txt'), $lines, [Text.Encoding]::ASCII)
Write-Host 'proven.txt now names the game build on this machine:'
$lines | ForEach-Object { Write-Host "  $_" }
