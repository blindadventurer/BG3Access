# Switches the Trials of Tav set on or off in one go, before the game starts.
#
#   mod-set.ps1 -Set trials   the six mods of the set, in load order, after what is already on
#   mod-set.ps1 -Set story    the six switched off again; BG3Access and the rest stay as they are
#   mod-set.ps1 -Set status   says which of the six are on
#
# The two desktop shortcuts "BG3 испытания" and "BG3 сюжет" run this. The result is shown in a
# message box, which the screen reader reads; the console window stays hidden.
#
# Order matters (checked in the paks' meta.lsx, 2026-11-29): Trials (CombatMod) depends on
# AdvancedTTSpells, Spells of Exandria on AdvancedTTSpells, and both spell mods merge their lists
# into the level-20 lists of Expansion, so Expansion loads before them. MCM is a library: first.
# The game reads modsettings.lsx only at start, so the game must be closed.
#
# Each mod is switched by register-mod.ps1 (the one place that writes load-order entries) from its
# pak in Mods\. Saves are never touched here.

param(
    [ValidateSet("trials", "story", "status")]
    [string]$Set = "status",
    [switch]$Quiet   # no message box (for a terminal or an agent)
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$pack = @(
    @{ Pak = "Mod Configuration Menu.pak";                                   Folder = "BG3MCM" },
    @{ Pak = "Expansion.pak";                                                Folder = "Expansion" },
    @{ Pak = "Level_9_Hotbar_Slots_2c92a4e4-a565-a60d-df27-120fbe28dce4.pak"; Folder = "Level_9_Hotbar_Slots_2c92a4e4-a565-a60d-df27-120fbe28dce4" },
    @{ Pak = "AdvancedTTSpells_fa49db03-caa7-49c8-7c76-e6c38b60267a.pak";     Folder = "AdvancedTTSpells_fa49db03-caa7-49c8-7c76-e6c38b60267a" },
    @{ Pak = "SpellsOfExandria_a27fdbe3-4d1a-641d-d05f-1ba4ee529da8.pak";     Folder = "SpellsOfExandria_a27fdbe3-4d1a-641d-d05f-1ba4ee529da8" },
    @{ Pak = "CombatMod.pak";                                                Folder = "CombatMod" }
)

$appData  = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3"
$modsDir  = Join-Path $appData "Mods"
$settings = Join-Path $appData "PlayerProfiles\Public\modsettings.lsx"
$register = Join-Path $PSScriptRoot "register-mod.ps1"
$divine   = Join-Path $PSScriptRoot "lslib\Tools\Divine.exe"
if (-not (Test-Path $divine)) { $divine = "C:\tools\lslib\Tools\Divine.exe" }

function Tell([string]$text, [bool]$bad = $false) {
    Write-Host $text
    if ($Quiet) { return }
    Add-Type -AssemblyName System.Windows.Forms
    $icon = if ($bad) { [System.Windows.Forms.MessageBoxIcon]::Warning } else { [System.Windows.Forms.MessageBoxIcon]::Information }
    # Owned by an invisible topmost form of this process, so the box comes up in front with the
    # focus and NVDA reads it. (MessageBoxOptions.DefaultDesktopOnly hands the box to csrss, where
    # it stayed in the background, tried 2026-11-29.)
    $owner = New-Object System.Windows.Forms.Form
    $owner.TopMost = $true; $owner.ShowInTaskbar = $false; $owner.Opacity = 0
    $owner.StartPosition = "CenterScreen"; $owner.Size = New-Object System.Drawing.Size(1, 1)
    $owner.Show(); $owner.Activate()
    try {
        [System.Windows.Forms.MessageBox]::Show($owner, $text, "Baldur's Gate 3: моды",
            [System.Windows.Forms.MessageBoxButtons]::OK, $icon) | Out-Null
    } finally { $owner.Close() }
}

function Enabled-Folders {
    [xml]$doc = Get-Content $settings -Raw -Encoding UTF8
    @($doc.SelectNodes("//node[@id='Mods']/children/node[@id='ModuleShortDesc']/attribute[@id='Folder']") | ForEach-Object { $_.value })
}

try {
    $on = Enabled-Folders
    $count = @($pack | Where-Object { $on -contains $_.Folder }).Count

    if ($Set -eq "status") {
        Tell ("Набор испытаний: включено {0} из {1}." -f $count, $pack.Count)
        return
    }
    if (Get-Process bg3, bg3_dx11 -ErrorAction SilentlyContinue) {
        Tell "Игра запущена. Закройте Baldur's Gate 3 и откройте ярлык ещё раз: игра читает список модов только при старте." $true
        return
    }
    $missing = @($pack | Where-Object { -not (Test-Path (Join-Path $modsDir $_.Pak)) } | ForEach-Object { $_.Pak })
    if ($Set -eq "trials" -and $missing.Count) {
        Tell ("Нет файлов модов в папке Mods: " + ($missing -join ", ")) $true
        return
    }

    Copy-Item $settings "$settings.bak-modset" -Force   # the list as it was before this switch

    if ($Set -eq "trials") {
        # Switched off first and on again in order, so a mod switched on by hand in the game's
        # manager cannot end up in front of the one it depends on.
        for ($i = $pack.Count - 1; $i -ge 0; $i--) {
            & $register -Pak $pack[$i].Pak -Remove -Divine $divine | Out-Null
        }
        foreach ($m in $pack) { & $register -Pak $m.Pak -Divine $divine | Out-Null }
    } else {
        for ($i = $pack.Count - 1; $i -ge 0; $i--) {
            & $register -Pak $pack[$i].Pak -Remove -Divine $divine | Out-Null
        }
    }

    $on = Enabled-Folders
    $now = @($pack | Where-Object { $on -contains $_.Folder }).Count
    if ($Set -eq "trials" -and $now -eq $pack.Count) {
        Tell "Готово: набор испытаний включён, 6 модов. Запускайте игру и начинайте новую игру новым персонажем. На вопрос Trials of Tav «Start playing?» отвечайте да."
    } elseif ($Set -eq "story" -and $now -eq 0) {
        Tell "Готово: набор испытаний выключен. Можно продолжать сюжет с вашего сохранения."
    } else {
        Tell ("Что-то не так: включено {0} из 6 модов набора. Список до переключения сохранён в modsettings.lsx.bak-modset." -f $now) $true
    }
} catch {
    Tell ("Ошибка при переключении модов: " + $_.Exception.Message) $true
}
