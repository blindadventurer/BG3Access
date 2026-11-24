# Move the vanilla game actions that BG3Access takes over onto Ctrl+key.
#
# The mod owns plain letters while the world cursor is active (C recenters, M lists
# interactables, I interacts, and so on), so the game's own action on that key can no longer
# be reached. Each such action gets Ctrl+its old key, written to the player's own binding
# file - the same file the game's keybinding screen writes:
#   %LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\PlayerProfiles\Public\inputconfig_p1.json
#
# Start: the player's file when it exists (their own changes are kept), otherwise a full copy
# of the game defaults, PlayerProfiles/Eoc/keyboard_1.json from Engine.pak. A full copy is
# right whether the game merges this file over its defaults or replaces them.
# Only an exact default binding is changed ("key:m" in ToggleMap), so a key the player has
# moved themselves stays where they put it, and running this twice changes nothing.
# F1-F4 (select party member) are never touched. The game reads the file at start.
#
# ASCII only: Windows PowerShell 5.1 reads .ps1 files as ANSI.
#
# Usage: powershell -File tools\rebind-vanilla.ps1            apply
#        powershell -File tools\rebind-vanilla.ps1 -WhatIf    show what would change
#        powershell -File tools\rebind-vanilla.ps1 -Undo      restore the file from before

param(
    [string]$GameDir,
    [string]$Divine,
    [switch]$WhatIf,
    [switch]$Undo
)

$ErrorActionPreference = "Stop"

# event -> its default key. Agreed with the user 2026-11-20.
$moves = [ordered]@{
    "ToggleSneak"              = "c"
    "ToggleMap"                = "m"
    "UIToggleTadpolePowers"    = "b"
    "ToggleCharacterOverview"  = "n"
    "Shove"                    = "v"
    "ToggleInventory"          = "i"
    "ToggleSpells"             = "k"
    "Throw"                    = "x"
    "Jump"                     = "z"
    "ShortRest"                = "y"
    "ToggleTacticalCamera"     = "o"
    "ToggleReactions"          = "l"
    "TogglePartyCharacterView" = "tab"
    "ToggleDualWielding"       = "r"
    "ToggleCombatMode"         = "u"
}

$profileDir = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3\PlayerProfiles\Public"
$target = Join-Path $profileDir "inputconfig_p1.json"
$backup = "$target.before-bg3access"
$marker = "$target.bg3access-created"

if ($Undo) {
    if (Test-Path -LiteralPath $backup) {
        Copy-Item -LiteralPath $backup -Destination $target -Force
        Remove-Item -LiteralPath $backup
        Write-Host "restored $target from before BG3Access"
    } elseif (Test-Path -LiteralPath $marker) {
        Remove-Item -LiteralPath $target -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $marker
        Write-Host "removed $target (BG3Access created it)"
    } else {
        Write-Host "nothing to undo"
    }
    exit 0
}

if (-not (Test-Path -LiteralPath $profileDir)) {
    throw "no player profile at $profileDir - start the game once first"
}

$existing = Test-Path -LiteralPath $target
if ($existing) {
    $text = [System.IO.File]::ReadAllText($target)
} else {
    if (-not $GameDir) { $GameDir = & (Join-Path $PSScriptRoot "find-game.ps1") }
    if (-not $GameDir) { throw "game not found; pass -GameDir" }
    if (-not $Divine) { $Divine = $env:BG3ACCESS_DIVINE }
    if (-not $Divine -or -not (Test-Path -LiteralPath $Divine)) { $Divine = Join-Path $PSScriptRoot "lslib\Tools\Divine.exe" }
    if (-not (Test-Path -LiteralPath $Divine)) { throw "no Divine.exe; pass -Divine" }
    $pak = Join-Path $GameDir "Data\Engine.pak"
    $cache = Join-Path $env:TEMP "bg3access-input"
    & $Divine -g bg3 -a extract-package -s $pak -d $cache -x "PlayerProfiles/Eoc/keyboard_1.json" | Out-Null
    $defaults = Join-Path $cache "PlayerProfiles\Eoc\keyboard_1.json"
    if (-not (Test-Path -LiteralPath $defaults)) { throw "Engine.pak gave no PlayerProfiles/Eoc/keyboard_1.json" }
    $text = [System.IO.File]::ReadAllText($defaults)
}

$changed = @()
$missing = @()
foreach ($event in $moves.Keys) {
    $key = $moves[$event]
    # The event's own array only; "key:m" must start right after a quote, so an existing
    # "ctrl+key:m" never matches again.
    $pattern = '("' + [regex]::Escape($event) + '"\s*:\s*\[[^\]]*?)"key:' + [regex]::Escape($key) + '"'
    if ([regex]::IsMatch($text, $pattern)) {
        $text = [regex]::Replace($text, $pattern, ('$1"ctrl+key:' + $key + '"'))
        $changed += "$event  $key -> Ctrl+$key"
    } elseif (-not [regex]::IsMatch($text, ('"' + [regex]::Escape($event) + '"\s*:\s*\[[^\]]*"ctrl\+key:' + [regex]::Escape($key) + '"'))) {
        $missing += "$event (not on its default key; left as the player set it)"
    }
}

foreach ($line in $changed) { Write-Host "  $line" }
foreach ($line in $missing) { Write-Host "  ! $line" }
if ($changed.Count -eq 0) { Write-Host "vanilla keys already moved; nothing to write"; exit 0 }
if ($WhatIf) { Write-Host "(WhatIf: $target not written)"; exit 0 }

if ($existing -and -not (Test-Path -LiteralPath $backup)) { Copy-Item -LiteralPath $target -Destination $backup }
if (-not $existing) { Set-Content -LiteralPath $marker -Value "created by tools\rebind-vanilla.ps1" -Encoding ASCII }
[System.IO.File]::WriteAllText($target, $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "wrote $target ($($changed.Count) actions moved to Ctrl). Restart the game to load it."
