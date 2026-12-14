[CmdletBinding()]
param(
    [string]$GameDir = (& (Join-Path $PSScriptRoot 'find-game.ps1')),
    [ValidateSet('Auto', 'Pak', 'Graft')][string]$Mode = 'Auto'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$GameDir = (Resolve-Path -LiteralPath $GameDir).Path
$bin = Join-Path $GameDir 'bin'
$appData = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3"
$settings = Join-Path $appData 'PlayerProfiles\Public\modsettings.lsx'
$pakDestination = Join-Path $appData 'Mods\BG3Access.pak'
$graft = [IO.Path]::GetFullPath((Join-Path $GameDir 'Data\Mods\GustavX\ScriptExtender'))
$graftConfig = Join-Path $graft 'Config.json'
$runtime = Join-Path $root 'external\bg3se\x64\Game Release\BG3ScriptExtender.dll'
$prism = Join-Path $root 'build\native\prism\prism.dll'
$pak = Join-Path $root 'dist\BG3Access.pak'
$modSource = Join-Path $root 'BG3Access\Mods\BG3Access\ScriptExtender'
. (Join-Path $PSScriptRoot 'localization-files.ps1')
$localizationSource = Join-Path $root 'BG3Access\Mods\BG3Access\Localization'
$hostModuleRoot = Join-Path $GameDir 'Data\Mods\GustavX'

if (Get-Process bg3, bg3_dx11 -ErrorAction SilentlyContinue) { throw 'Close BG3 before installing.' }
foreach ($file in @($runtime, $prism, $pak, (Join-Path $bin 'DWrite.dll'), (Join-Path $bin 'bg3.exe'),
    (Join-Path $localizationSource 'English\bg3access.xml'), (Join-Path $localizationSource 'Russian\bg3access.xml'),
    (Join-Path $localizationSource 'German\bg3access.xml'), (Join-Path $localizationSource 'Polish\bg3access.xml'),
    (Join-Path $localizationSource 'French\bg3access.xml'))) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required file missing: $file" }
}
if (Test-Path -LiteralPath $graft) {
    if (-not (Test-Path -LiteralPath $graftConfig) -or
        (Get-Content -LiteralPath $graftConfig -Raw | ConvertFrom-Json).ModTable -ne 'BG3Access') {
        throw "Another mod owns $graft; cannot install over it."
    }
}
if ($Mode -eq 'Auto') {
    if (Test-Path -LiteralPath $graftConfig) { $Mode = 'Graft' }
    elseif (Test-Path -LiteralPath $settings) { $Mode = 'Pak' }
    else { $Mode = 'Graft' }
}
if ($Mode -eq 'Pak' -and -not (Test-Path -LiteralPath $settings)) {
    throw 'Pak installation requires an existing Public profile. Use -Mode Graft for a first launch.'
}
if ($Mode -eq 'Graft' -and (Test-Path -LiteralPath $pakDestination)) {
    throw 'BG3Access.pak is already installed. Use -Mode Pak to avoid loading twice.'
}

function Set-JsonOptions([string]$Path, [hashtable]$Options) {
    $config = if (Test-Path -LiteralPath $Path) { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
    foreach ($key in $Options.Keys) { $config | Add-Member -NotePropertyName $key -NotePropertyValue $Options[$key] -Force }
    if (Test-Path -LiteralPath $Path) {
        if (-not (Test-Path -LiteralPath "$Path.before-native")) { Copy-Item -LiteralPath $Path -Destination "$Path.before-native" }
    }
    [IO.File]::WriteAllText($Path, ($config | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
}
function Copy-Verified([string]$Source, [string]$Destination) {
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
    if ((Get-FileHash -LiteralPath $Source).Hash -ne (Get-FileHash -LiteralPath $Destination).Hash) { throw "Copy verification failed: $Destination" }
    Write-Host "Installed $Destination"
}

Copy-Verified $runtime (Join-Path $bin 'BG3ScriptExtender.dll')
Copy-Verified $prism (Join-Path $bin 'prism.dll')
Set-JsonOptions (Join-Path $bin 'ScriptExtenderUpdaterConfig.json') @{ DebugLoadSE = $true; DisableUpdates = $true }
Set-JsonOptions (Join-Path $bin 'ScriptExtenderSettings.json') @{ DeveloperMode = $true; CreateConsole = $true }

if ($Mode -eq 'Pak') {
    if (Test-Path -LiteralPath $graft) {
        # Only the verified BG3Access-owned directory inside this game's Data tree.
        $expected = [IO.Path]::GetFullPath((Join-Path $GameDir 'Data\Mods\GustavX\ScriptExtender'))
        if ((Resolve-Path -LiteralPath $graft).Path -ne $expected) { throw 'Unexpected graft path.' }
        Remove-Item -LiteralPath $graft -Recurse -Force
    }
    Remove-BG3AccessLocalization -ModuleRoot $hostModuleRoot
    & (Join-Path $PSScriptRoot 'register-mod.ps1') -Install $pak -Meta (Join-Path $root 'BG3Access\Mods\BG3Access\meta.lsx')
} else {
    Copy-BG3AccessLocalization -Source $localizationSource -ModuleRoot $hostModuleRoot
    New-Item -ItemType Directory -Force (Join-Path $graft 'Lua\A11y') | Out-Null
    Copy-Verified (Join-Path $modSource 'Config.json') $graftConfig
    Get-ChildItem -LiteralPath (Join-Path $modSource 'Lua') -Filter 'Bootstrap*.lua' | ForEach-Object {
        Copy-Verified $_.FullName (Join-Path $graft ('Lua\' + $_.Name))
    }
    Get-ChildItem -LiteralPath (Join-Path $root 'lua') -Filter '*.lua' | ForEach-Object {
        Copy-Verified $_.FullName (Join-Path $graft ('Lua\A11y\' + $_.Name))
    }
}

# Install every Lua module as a loose file, including on a fresh installation.
# The bootstrap prefers these over its packaged/grafted fallback. Console reload
# cannot use Ext.Require for that fallback, so it needs the complete loose set.
$loose = Join-Path $appData 'Script Extender\A11y'
New-Item -ItemType Directory -Force $loose | Out-Null
Get-ChildItem -LiteralPath (Join-Path $root 'lua') -Filter '*.lua' | ForEach-Object {
    Copy-Verified $_.FullName (Join-Path $loose $_.Name)
}
Write-BG3AccessLocalizationStamp -Source $localizationSource -Directory $loose
$audioSource = Join-Path $root 'assets\world-navigation\audio'
$audioLoose = Join-Path $loose 'audio\world'
New-Item -ItemType Directory -Force $audioLoose | Out-Null
Get-ChildItem -LiteralPath $audioSource -Recurse -File | ForEach-Object {
    $audioRelative = $_.FullName.Substring($audioSource.Length + 1)
    $audioTarget = Join-Path $audioLoose $audioRelative
    New-Item -ItemType Directory -Force (Split-Path $audioTarget) | Out-Null
    Copy-Verified $_.FullName $audioTarget
}
Copy-Verified (Join-Path $root 'assets\world-navigation\LICENSE-wotr.txt') (Join-Path $audioLoose 'LICENSE-wotr.txt')

# Retire only this mod's legacy autostart entries; retain old files for rollback.
$task = Get-ScheduledTask -TaskName 'BG3Access Speech' -ErrorAction SilentlyContinue
if ($task) {
    Stop-ScheduledTask -TaskName 'BG3Access Speech'
    Disable-ScheduledTask -TaskName 'BG3Access Speech' | Out-Null
}
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'BG3 Access Speech.vbs'
if (Test-Path -LiteralPath $startup) { Move-Item -LiteralPath $startup -Destination "$startup.disabled" -Force }
$legacyRoots = @((Join-Path $env:LOCALAPPDATA 'BG3Access\speak.ps1'), (Join-Path $PSScriptRoot 'speak.ps1'))
Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" | Where-Object {
    $command = $_.CommandLine
    $command -match 'speak\.ps1[''" ] -Watch' -and
        @($legacyRoots | Where-Object { $command -like ('*' + $_ + '*') }).Count -gt 0
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

Write-Host "Installed native speech and BG3Access ($Mode bootstrap, loose Lua). Start BG3 normally; use 'just push' for Lua updates and reloads."
