<#
Where the quest helper is blind: writes docs/guide-coverage.md.

For every journal objective of the game it says whether the helper has a target to offer
(the journal's map marker, or an object the story scripts name), by act, and lists the
objectives with none. Act 1 is checked against IGN's walkthrough list (tools/data/ign-act1.txt).
The logic is tools/guide-coverage.lua, run by the Lua the tests use (lua-check.exe).

The report is for Claude: it names every quest of the game.

Needs once: the game's English string table, converted with LSLib into build\guide\english.xml
(this script makes it when it is missing: about a minute).

ASCII only: Windows PowerShell 5.1 reads .ps1 files as ANSI.

Usage: powershell -File tools\guide-coverage.ps1
       powershell -File tools\guide-coverage.ps1 -GameDir "S:\SteamLibrary\steamapps\common\Baldurs Gate 3"
#>
param(
    [string]$GameDir,
    [string]$Out,
    [switch]$Refresh
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = Join-Path $root 'docs\guide-coverage.md' }

# The Lua runner of the tests.
$lua = Join-Path $root 'build\native\tests\lua-check.exe'
if (-not (Test-Path -LiteralPath $lua)) {
    Write-Host 'lua-check.exe is missing: building the test runner'
    Push-Location $root
    try {
        . (Join-Path $root 'tools\native-env.ps1')
        & cmake -S tests/native -B build/native/tests -G Ninja -DCMAKE_BUILD_TYPE=Release | Out-Null
        & cmake --build build/native/tests --target lua-check | Out-Null
    } finally { Pop-Location }
    if (-not (Test-Path -LiteralPath $lua)) { throw 'could not build build\native\tests\lua-check.exe' }
}

# The game's English texts, for readable quest and objective names.
$guideDir = Join-Path $root 'build\guide'
$english = Join-Path $guideDir 'english.xml'
if ($Refresh -or -not (Test-Path -LiteralPath $english)) {
    if (-not $GameDir) { $GameDir = (& (Join-Path $root 'tools\find-game.ps1') | Select-Object -Last 1) }
    $pak = Join-Path $GameDir 'Data\Localization\English.pak'
    if (-not (Test-Path -LiteralPath $pak)) { throw "English.pak not found under $GameDir" }
    $divine = @((Join-Path $root 'tools\lslib\Tools\Divine.exe'), 'C:\tools\lslib\Tools\Divine.exe') |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $divine) { throw 'LSLib Divine.exe not found (tools\lslib or C:\tools\lslib)' }
    $unpack = Join-Path $guideDir 'english-pak'
    New-Item -ItemType Directory -Force -Path $unpack | Out-Null
    & $divine -g bg3 -a extract-package -s $pak -d $unpack -x 'Localization/English/english.loca' | Out-Null
    $loca = Join-Path $unpack 'Localization\English\english.loca'
    if (-not (Test-Path -LiteralPath $loca)) { throw 'english.loca was not extracted' }
    & $divine -g bg3 -a convert-loca -s $loca -d $english | Out-Null
    if (-not (Test-Path -LiteralPath $english)) { throw 'english.loca could not be converted' }
}

$ign = Join-Path $root 'tools\data\ign-act1.txt'
$dir = Split-Path -Parent $Out
if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
& $lua (Join-Path $root 'tools\guide-coverage.lua') $root $english $Out $ign
if ($LASTEXITCODE -ne 0) { throw "guide-coverage.lua failed ($LASTEXITCODE)" }
