# Is the layer actually up? Answered without the game window and without the SE console.
#
# Everything here fails silently on its own: the game has to be found and carry the Script
# Extender and our runtime, the layer has to be installed AND switched on - two separate facts -
# and the client bootstrap has to have run with native speech ready. One line each, and the
# failing one names its own fix, so a line that only says "no" is half an answer.
#
# Usage: powershell -File mod-status.ps1

param(
    [string]$HostModule = "GustavX",
    [string]$GameDir = (& (Join-Path $PSScriptRoot "find-game.ps1"))
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$appData = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3"
$a11y    = Join-Path $appData "Script Extender\A11y"
$boot    = Join-Path $a11y "boot.json"
$graft   = if ($GameDir) { Join-Path $GameDir "Data\Mods\$HostModule\ScriptExtender" } else { $null }

function Line($label, $ok, $detail) {
    $mark = if ($ok) { "OK  " } else { "--  " }
    Write-Host ("{0}{1,-22}{2}" -f $mark, $label, $detail)
}

# 0. the two things that are not the layer's doing at all, and that it cannot work without.
#    Both fail silently: no game found means every path below is guesswork, and a missing
#    DWrite.dll means the game starts perfectly and runs no mod code whatsoever.
Line "game folder" ([bool]$GameDir) $(if ($GameDir) { $GameDir } else { "not found - pass -GameDir" })
if ($GameDir) {
    $se = Join-Path $GameDir "bin\DWrite.dll"
    Line "script extender" (Test-Path $se) $(if (Test-Path $se) {
        "bin\DWrite.dll, {0:yyyy-MM-dd}" -f (Get-Item $se).LastWriteTime
    } else { "missing - put the SE loader (DWrite.dll) in bin, then run just install" })

    # 0a. the one setting that makes every line below this page a lie.
    #
    # Measured 2026-08-09, Patch 8, extender v32: with "EnableLuaDebugger": true the game reads
    # the paks and lists every module in AvailableMods - and puts none of them in the load
    # order. modsettings.lsx keeps its entries, nothing is written to a log, and no mod code
    # runs. A current third-party mod from Nexus, installed and enabled in the same launch,
    # was dropped the same way, so this is not about this layer. Off, with nothing else
    # changed: the layer is back in the load order and speaks. Bisected against the console -
    # CreateConsole on with the debugger off loads fine, so it is the debugger and not the
    # console, and tools\push-lua.ps1 keeps working.
    #
    # Reported either way rather than only when it is on: "the mod does not load" arrives here
    # as a status page, and a page that goes quiet cannot be told from a page too old to know.
    $seCfg = Join-Path $GameDir "bin\ScriptExtenderSettings.json"
    $debugger = $false
    if (Test-Path $seCfg) {
        try { $debugger = (Get-Content $seCfg -Raw -Encoding UTF8 |
                           ConvertFrom-Json).EnableLuaDebugger -eq $true } catch { }
    }
    Line "lua debugger" (-not $debugger) $(if ($debugger) {
        "ON in bin\ScriptExtenderSettings.json - the game loads NO mods with it on. " +
        "Set EnableLuaDebugger to false and restart the game."
    } else { "off - mods load" })
}

# 1. game
$game = Get-Process bg3_dx11, bg3 -ErrorAction SilentlyContinue
Line "game" ([bool]$game) $(if ($game) { "running, pid $($game[0].Id)" } else { "not running" })

# 2. the install itself, by either route - and they are exclusive, so this reports which one is
#    in use rather than assuming. As a mod: a pak in Mods\ AND an entry in modsettings.lsx,
#    because the two are separate facts and "installed but switched off" is a real state a
#    player can be in and cannot see. As a graft: the ScriptExtender folder inside a loaded
#    module, which needs no mod at all.
#
#    A status page that is wrong is worse than one that is absent.
$pakFile  = Join-Path $appData "Mods\BG3Access.pak"
$settings = Join-Path $appData "PlayerProfiles\Public\modsettings.lsx"
$enabled  = $false
if (Test-Path $settings) {
    try {
        [xml]$ms = Get-Content $settings -Raw -Encoding UTF8
        $enabled = $null -ne $ms.SelectSingleNode(
            "//node[@id='ModuleShortDesc'][attribute[@id='Folder'][@value='BG3Access']]")
    } catch { }
}
$grafted = $graft -and (Test-Path (Join-Path $graft "Config.json"))

if (Test-Path $pakFile) {
    $pk = Get-Item $pakFile
    if ($enabled) {
        Line "installed as a mod" $true ("Mods\BG3Access.pak, {0:N0} KB, {1:yyyy-MM-dd HH:mm}" -f ($pk.Length / 1KB), $pk.LastWriteTime)
    } else {
        Line "installed as a mod" $false ("the pak is there but switched off - " +
            "powershell -File tools\register-mod.ps1 -Pak BG3Access.pak")
    }
} elseif ($grafted) {
    $files = Get-ChildItem $graft -Recurse -File
    $newest = ($files | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime
    Line "grafted onto $HostModule" $true ("{0} files, newest {1:yyyy-MM-dd HH:mm}" -f $files.Count, $newest)
} else {
    Line "install" $false "neither a pak nor a graft found - run just install"
}

# Both at once is not a worse install, it is a broken one: the extender is handed the same
# ModTable twice. Silence here would leave the player with a layer that behaves oddly for a
# reason nothing on this page mentions.
if ((Test-Path $pakFile) -and $grafted) {
    Line "CONFLICT" $false ("both the pak and the graft are installed - they declare the same " +
        "ModTable. Remove one: tools\graft-mod.ps1 -Uninstall")
}

# 3. what the bootstrap wrote the last time the client state was built. That happens at launch
#    and again after every save load, so a stale timestamp here means it did not come back.
if (Test-Path $boot) {
    $b = Get-Content $boot -Raw -Encoding UTF8 | ConvertFrom-Json
    $written = (Get-Item $boot).LastWriteTime
    $age = [int]((Get-Date) - $written).TotalSeconds

    # "running" is what the LAST launch wrote, and this page used to report it as the state of
    # the launch in front of you. It is not. The bootstrap runs when the client state is built,
    # so with the game up and this file older than the game process, the layer did not come up
    # in this session - and the file still says state=running, from yesterday.
    #
    # Measured 2026-08-09: nine OK lines, including this one, through an afternoon in which no
    # mod was loaded at all. A game started from its own executable rather than from Steam or
    # GOG loads none, and this is what that looks like from outside. It is
    # also what a mod switched off, a pak the game refused, and an extender that did not attach
    # look like, so the line names the state and not a single cause.
    $stale = $false
    if ($game) {
        try { $stale = $written -lt $game[0].StartTime } catch { }
    }
    if ($stale) {
        Line "bootstrap" $false ("the game is running and the layer did not come up in it - " +
            "boot.json is older than the game. Start the game from Steam or GOG rather than " +
            "from bg3.exe or the Desktop shortcut; a game started that way loads no mods.")
        Write-Host ("    last run: state=$($b.state) modules=$($b.modules -join ' ') " +
            "SE=v$($b.extender) ${age}s ago")
    } else {
        Line "bootstrap" ($b.state -eq "running") ("state=$($b.state) modules=$($b.modules -join ' ') " +
            "SE=v$($b.extender) ${age}s ago")
    }
    if ($b.error) { Write-Host "    error: $($b.error)" }
    # Which language the layer speaks, and where that came from. The first thing a report from
    # somebody playing in a language nobody here has heard needs to establish.
    if ($b.lang) {
        Line "language" $true "$($b.lang) (game=$($b.gameLanguage), native localization)"
    }
} else {
    Line "bootstrap" $false "no boot.json - the client bootstrap never ran"
}

# Native installations use the worker status reported by the client bootstrap.
$nativeConfig = if ($GameDir) { Join-Path $GameDir 'bin\ScriptExtenderUpdaterConfig.json' } else { $null }
$native = $false
if ($nativeConfig -and (Test-Path $nativeConfig)) {
    try { $native = (Get-Content $nativeConfig -Raw | ConvertFrom-Json).DebugLoadSE -eq $true } catch { }
}
if ($native) {
    $nativeFiles = (Test-Path (Join-Path $GameDir 'bin\BG3ScriptExtender.dll')) -and
                   (Test-Path (Join-Path $GameDir 'bin\prism.dll'))
    Line "native speech files" $nativeFiles "BG3ScriptExtender.dll and prism.dll in bin"
    if ($b -and $b.speech -and -not $stale -and $game) {
        Line "native speech" ($b.speech.state -eq 'ready') ("state=$($b.speech.state) backend=$($b.speech.backend) error=$($b.speech.error)")
    } else {
        Write-Host 'Native speech: no current game report yet.'
    }
} else {
    Line "native runtime" $false "bin\ScriptExtenderUpdaterConfig.json does not load our SE build - run just install"
}
