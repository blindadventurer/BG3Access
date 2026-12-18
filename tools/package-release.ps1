# Packs a release for the installer (tools\installer\setup.cpp): dist\release\BG3Access-<version>.zip
# and BG3Access-Setup.exe beside it. Publishing them on GitHub is a separate, deliberate step.
#
# The zip's layout is what the installer copies:
#   bin\       BG3ScriptExtender.dll, prism.dll, DWrite.dll  -> <game>\bin
#   appdata\   Mods\BG3Access.pak, Script Extender\A11y\...   -> %LOCALAPPDATA%\Larian Studios\Baldur's Gate 3
#   meta.lsx   the module identity for modsettings.lsx
#   proven.txt the game builds this release was tested on: "<exe> <PE timestamp hex> <size>"
#   setup.txt  version, sha256 and size of the BG3Access-Setup.exe built here, which must be
#              published with the zip: installers older than it update themselves to it
#   licenses\  the licences of everything shipped
#
# The build outputs must exist (`just build`). DWrite.dll is the Script Extender loader the
# mod is proven with (BG3SE-Updater-20261012 from bg3se v33; older loaders ignore
# DebugLoadSE). CI supplies the same pinned loader with -LoaderPath and has no game: its
# proven.txt is the repository's proven.txt, which `just prove` (tools\record-proven.ps1)
# writes after a test run. Local packaging reads the game on this machine.
#
# Usage: powershell -File tools\package-release.ps1 [-Version 0.7.0] [-GameDir <folder>]
param(
    [string]$Version,
    [string]$GameDir,
    [string]$LoaderPath
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
if (-not $Version) { $Version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim() }
if ($Version -cne 'dev' -and $Version -notmatch '^\d+\.\d+\.\d+$') { throw "Expected dev or a version like 0.7.0, got '$Version'" }
$loaderSha = '69352751162BF7E2ADCD6F8BA2EED38AB4A150A605926D2CC44EB650E188EC31'
if ($LoaderPath -and $GameDir) { throw 'Specify either -LoaderPath or -GameDir.' }
if (-not $LoaderPath) {
    if (-not $GameDir) { $GameDir = & (Join-Path $PSScriptRoot 'find-game.ps1') }
    if (-not $GameDir) { throw 'Game not found. Specify -GameDir or supply -LoaderPath for an untested build.' }
    $LoaderPath = Join-Path $GameDir 'bin\DWrite.dll'
}

$sources = [ordered]@{
    'bin\BG3ScriptExtender.dll' = Join-Path $root 'external\bg3se\x64\Game Release\BG3ScriptExtender.dll'
    'bin\prism.dll'             = Join-Path $root 'build\native\prism\prism.dll'
    'bin\DWrite.dll'            = $LoaderPath
    'appdata\Mods\BG3Access.pak' = Join-Path $root 'dist\BG3Access.pak'
    'meta.lsx'                  = Join-Path $root 'BG3Access\Mods\BG3Access\meta.lsx'
    'licenses\BG3Access.txt'    = Join-Path $root 'LICENSE'
    'licenses\bg3se.txt'        = Join-Path $root 'external\bg3se\LICENSE'
    'licenses\prism.txt'        = Join-Path $root 'external\prism\LICENSE'
    'licenses\sounds.txt'       = Join-Path $root 'assets\world-navigation\LICENSE-wotr.txt'
}
foreach ($k in $sources.Keys) {
    if (-not (Test-Path -LiteralPath $sources[$k] -PathType Leaf)) { throw "Missing $k at $($sources[$k]) - run 'just build' first" }
}
if ((Get-FileHash -LiteralPath $sources['bin\DWrite.dll']).Hash -ne $loaderSha) {
    throw "DWrite.dll does not match the pinned loader (BG3SE-Updater-20261012)"
}
# The pak must hold the Lua that is in the repository now.
$pakTime = (Get-Item -LiteralPath $sources['appdata\Mods\BG3Access.pak']).LastWriteTime
$newer = Get-ChildItem -LiteralPath (Join-Path $root 'lua') -Filter '*.lua' | Where-Object { $_.LastWriteTime -gt $pakTime }
if ($newer) { throw "dist\BG3Access.pak is older than $($newer[0].Name) - run 'just build' first" }

$stage = Join-Path $root "dist\release\BG3Access-$Version"
$zip = Join-Path $root "dist\release\BG3Access-$Version.zip"
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
foreach ($k in $sources.Keys) {
    $dest = Join-Path $stage $k
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Copy-Item -LiteralPath $sources[$k] -Destination $dest
}
$loose = Join-Path $stage "appdata\Script Extender\A11y"
New-Item -ItemType Directory -Force $loose | Out-Null
Copy-Item (Join-Path $root 'lua\*.lua') $loose
$audioSource = Join-Path $root 'assets\world-navigation\audio'
Copy-Item -LiteralPath $audioSource -Destination (Join-Path $loose 'audio\world') -Recurse
Get-ChildItem -LiteralPath (Join-Path $root 'external\prism\LICENSES') -Directory | ForEach-Object {
    $lic = Get-ChildItem -LiteralPath $_.FullName -File | Select-Object -First 1
    if ($lic) { Copy-Item -LiteralPath $lic.FullName -Destination (Join-Path $stage "licenses\prism-$($_.Name).txt") }
}

# The game builds the release was tested on: the game on this machine when packaging
# locally, else (CI) the repository's proven.txt.
[string[]]$lines = @()
if ($GameDir) {
    $lines = & (Join-Path $PSScriptRoot 'record-proven.ps1') -GameDir $GameDir -NoWrite
} else {
    $repoProven = Join-Path $root 'proven.txt'
    if (Test-Path -LiteralPath $repoProven -PathType Leaf) {
        $lines = @(Get-Content -LiteralPath $repoProven | Where-Object { $_.Trim() })
    }
}
[IO.File]::WriteAllLines((Join-Path $stage 'proven.txt'), $lines, [Text.Encoding]::ASCII)

# The installer of this release, and setup.txt naming it: an older installer that reads it
# updates itself to this one (setup.cpp, self-update) before it installs.
$setup = Join-Path $root 'dist\release\BG3Access-Setup.exe'
& (Join-Path $PSScriptRoot 'installer\build-setup.ps1') -OutExe $setup
$setupVersion = (Get-Item -LiteralPath $setup).VersionInfo.FileVersion
$setupInfo = @(
    "version=$setupVersion",
    "sha256=$((Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant())",
    "size=$((Get-Item -LiteralPath $setup).Length)")
[IO.File]::WriteAllText((Join-Path $stage 'setup.txt'), (($setupInfo -join "`r`n") + "`r`n"), (New-Object Text.ASCIIEncoding))

# tar.exe makes the zip (forward-slash entry names, which tar.exe on the testers' side reads).
Push-Location $stage
try {
    $top = @(Get-ChildItem -LiteralPath $stage | ForEach-Object { $_.Name })
    & "$env:SystemRoot\System32\tar.exe" -a -c -f $zip @top
    if ($LASTEXITCODE -ne 0) { throw "tar.exe failed ($LASTEXITCODE)" }
} finally { Pop-Location }

$files = (Get-ChildItem -LiteralPath $stage -Recurse -File).Count
Write-Host ("Packed {0} ({1} files, {2:N1} MB) and {3}" -f $zip, $files, ((Get-Item $zip).Length / 1MB), $setup)
if ($lines) {
    Write-Host "Proven on:"; $lines | ForEach-Object { Write-Host "  $_" }
} else {
    Write-Host 'No game builds marked as tested.'
}
