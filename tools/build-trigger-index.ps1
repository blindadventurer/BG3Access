<#
.SYNOPSIS
    Builds lua/a11y-questtriggers.lua: which object moves which quest step, read from the
    game's own story scripts.

.DESCRIPTION
    The Osiris goal sources ship readable in Gustav.pak and GustavX.pak
    (Mods/*/Story/RawFiles/Goals/*.txt). Every QuestUpdate the story makes sits in a rule
    that names what fired it:

        IF
        AddedTo(S_TUT_TransformChamber_PodKey_19df3203-a4fb-4513-be14-fe036acffc0e, _Char, _)
        AND DB_PartyMembers((CHARACTER)_Char)
        THEN
        QuestUpdate("TUT_ShadowheartEscape", "FoundRune");

    This keeps the rules whose event is something done to one named object: taking an item
    (AddedTo), opening it (Opened), reading a book (GameBookInterfaceClosed), using an item
    (UseFinished), entering an area (EnteredTrigger) and defeating someone (Died, Dying,
    DB_Dead, DB_PermaDefeated). Dialogues and flags are left for a later pass: a dialogue
    resource is not an object in the world, and a flag has to be traced to whoever sets it.

    Output is ASCII and holds ids only - quest and step ids, object UUIDs, event names.

.PARAMETER GameData
    The Data folder of the installed game. Found through find-game.ps1 when left out.

.PARAMETER Force
    Unpack the goal scripts again even when the cache already holds them.
#>
[CmdletBinding()]
param(
    [string] $GameData,
    [string] $Out,
    [switch] $Force
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = Join-Path $root "lua\a11y-questtriggers.lua" }
if (-not $GameData) {
    $game = & (Join-Path $PSScriptRoot "find-game.ps1")
    if (-not $game) { throw "game not found; pass -GameData <...\Baldurs Gate 3\Data>" }
    $GameData = Join-Path $game "Data"
}

$divine = Join-Path $PSScriptRoot "lslib\Tools\Divine.exe"
$cache  = Join-Path $env:TEMP "bg3access-goals"
if (-not (Test-Path $divine)) { throw "no Divine at $divine (LSLib, https://github.com/Norbyte/lslib/releases)" }

# ---------------------------------------------------------------- unpack

if ($Force -and (Test-Path $cache)) { Remove-Item $cache -Recurse -Force }
$have = (Test-Path $cache) -and @(Get-ChildItem $cache -Recurse -Filter *.txt -ErrorAction SilentlyContinue).Count -gt 0
if (-not $have) {
    foreach ($name in @("Gustav.pak", "GustavX.pak")) {
        $pak = Join-Path $GameData $name
        if (-not (Test-Path $pak)) { throw "no $name at $pak" }
        Write-Host "unpacking the goal scripts out of $name (takes a minute)..."
        & $divine -g bg3 -a extract-package -s $pak -d $cache -x "Mods/*/Story/RawFiles/Goals/*.txt" | Out-Null
    }
} else {
    Write-Host "using the unpacked copy in $cache (re-unpack with -Force)"
}
$files = @(Get-ChildItem $cache -Recurse -Filter *.txt | Where-Object { $_.FullName -match 'RawFiles\\Goals' })
if ($files.Count -eq 0) { throw "no goal scripts in $cache" }
Write-Host ("  goal files {0}" -f $files.Count)

# ---------------------------------------------------------------- read rules

# Which argument names the object, per event. EnteredTrigger and UseFinished name the
# character first; the object is the second argument.
$events = @{
    "AddedTo"                 = @{ arg = 0; act = "take" }
    "Opened"                  = @{ arg = 0; act = "open" }
    "GameBookInterfaceClosed" = @{ arg = 0; act = "read" }
    "UseFinished"             = @{ arg = 1; act = "use" }
    "EnteredTrigger"          = @{ arg = 1; act = "go" }
    "Died"                    = @{ arg = 0; act = "defeat" }
    "Dying"                   = @{ arg = 0; act = "defeat" }
    "DB_Dead"                 = @{ arg = 0; act = "defeat" }
    "DB_PermaDefeated"        = @{ arg = 0; act = "defeat" }
    # Resolved through the dialogue files below: the characters who speak the dialogue that
    # ended, or that set the flag, become "talk" targets.
    "DialogEnded"             = @{ arg = 0; act = "dialog" }
    "FlagSet"                 = @{ arg = 0; act = "flag" }
}
$uuidRx = '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'

function Split-Args([string] $inner) {
    # Casts like (ITEM) are the only parentheses inside an event's arguments.
    $clean = $inner -replace '\([A-Z_]+\)', ''
    return @($clean -split ',' | ForEach-Object { $_.Trim() })
}

$rows = @{}    # uuid -> list of "quest|step|act"
$indirect = New-Object System.Collections.ArrayList
$count = 0
foreach ($f in $files) {
    $text = [IO.File]::ReadAllText($f.FullName)
    foreach ($block in ($text -split "(?m)^\s*(?=IF\s*$|PROC\s*$|QRY\s*$)")) {
        if ($block -notmatch '^\s*IF\s*$' -and $block -notmatch '^\s*IF\s*\r?\n') { continue }
        $parts = $block -split "(?m)^\s*THEN\s*$", 2
        if ($parts.Count -lt 2) { continue }
        $updates = [regex]::Matches($parts[1], 'QuestUpdate\((?:[^,()"]*,\s*)?"([^"]+)",\s*"([^"]+)"\)')
        if ($updates.Count -eq 0) { continue }
        $first = ($parts[0] -split "`n" | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and $_ -ne 'IF' -and -not $_.StartsWith('//') } | Select-Object -First 1)
        if ($first -notmatch '^([A-Za-z_]+)\((.*)\)\s*$') { continue }
        $event = $Matches[1]; $inner = $Matches[2]
        if (-not $events.ContainsKey($event)) { continue }
        $spec = $events[$event]
        $argv = Split-Args $inner
        if ($argv.Count -le $spec.arg) { continue }
        if ($argv[$spec.arg] -notmatch $uuidRx) { continue }
        $uuid = $Matches[1]
        # FlagSet(FLAG, Speaker, _) with a named speaker: that character is the lead itself
        # (GLO_Journal: ORI_State_Recruited on S_Player_Laezel moves LaezelJoined).
        $speaker = $null
        if ($event -eq "FlagSet" -and $argv.Count -gt 1 -and $argv[1] -match $uuidRx -and
            $Matches[1] -ne "00000000-0000-0000-0000-000000000000") { $speaker = $Matches[1] }
        foreach ($u in $updates) {
            $entry = $u.Groups[1].Value + "|" + $u.Groups[2].Value + "|" + $spec.act
            if (-not $rows.ContainsKey($uuid)) { $rows[$uuid] = New-Object System.Collections.ArrayList }
            if (-not $rows[$uuid].Contains($entry)) { [void] $rows[$uuid].Add($entry); $count++ }
            if ($speaker) {
                $direct = $u.Groups[1].Value + "|" + $u.Groups[2].Value + "|talk"
                if (-not $rows.ContainsKey($speaker)) { $rows[$speaker] = New-Object System.Collections.ArrayList }
                if (-not $rows[$speaker].Contains($direct)) { [void] $rows[$speaker].Add($direct); $count++ }
            }
        }
    }
}
Write-Host ("  objects {0}, quest steps they move {1}" -f $rows.Count, $count)

# ---------------------------------------------------------------- dialogues and flags

# Story/Dialogs/*.lsj (2026-11-28): a dialogue's UUID, its speakerlist (speaker[].list holds
# the speaking characters' UUIDs) and each node's setflags (flaggroup[].flag[].UUID, value).
# A DialogEnded rule's dialogue gives its speakers; a FlagSet rule's flag gives the speakers
# of every dialogue that sets it true. A flag set by more than $MaxDialogs dialogues is a
# general state, not a lead, and is dropped.
$MaxDialogs = 4
$dialogCache = Join-Path $env:TEMP "bg3access-dialogs"
$wantFlags = @{}
foreach ($uuid in @($rows.Keys)) {
    $kept = New-Object System.Collections.ArrayList
    foreach ($e in $rows[$uuid]) {
        $act = ($e -split '\|')[2]
        if ($act -eq "dialog" -or $act -eq "flag") {
            [void] $indirect.Add(@{ uuid = $uuid; entry = $e })
            if ($act -eq "flag") { $wantFlags[$uuid] = $true }
        } else { [void] $kept.Add($e) }
    }
    if ($kept.Count -eq 0) { $rows.Remove($uuid) } else { $rows[$uuid] = $kept }
}
if ($indirect.Count -gt 0) {
    $haveDialogs = (Test-Path $dialogCache) -and @(Get-ChildItem $dialogCache -Recurse -Filter *.lsj -ErrorAction SilentlyContinue | Select-Object -First 1).Count -gt 0
    if ($Force -or -not $haveDialogs) {
        foreach ($name in @("Gustav.pak", "GustavX.pak")) {
            Write-Host "unpacking the dialogues out of $name (takes a few minutes)..."
            & $divine -g bg3 -a extract-package -s (Join-Path $GameData $name) -d $dialogCache -x "Mods/*/Story/Dialogs/*.lsj" | Out-Null
        }
    }
    $speakersOf = @{}      # dialogue uuid -> speaker uuids
    $settersOf = @{}       # flag uuid -> dialogue uuids
    $dialogFiles = @(Get-ChildItem $dialogCache -Recurse -Filter *.lsj)
    Write-Host ("  dialogue files {0}" -f $dialogFiles.Count)
    $uuidOnly = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    foreach ($f in $dialogFiles) {
        $raw = [IO.File]::ReadAllText($f.FullName)
        $doc = $null
        try { $doc = [System.Text.Json.JsonDocument]::Parse($raw) } catch { continue }
        try {
            $dialog = $doc.RootElement.GetProperty("save").GetProperty("regions").GetProperty("dialog")
            $id = $dialog.GetProperty("UUID").GetProperty("value").GetString()
            $speakers = New-Object System.Collections.ArrayList
            $list = [System.Text.Json.JsonElement]::new()
            if ($dialog.TryGetProperty("speakerlist", [ref] $list)) {
                foreach ($group in $list.EnumerateArray()) {
                    $sp = [System.Text.Json.JsonElement]::new()
                    if (-not $group.TryGetProperty("speaker", [ref] $sp)) { continue }
                    foreach ($speaker in $sp.EnumerateArray()) {
                        $l = [System.Text.Json.JsonElement]::new()
                        if (-not $speaker.TryGetProperty("list", [ref] $l)) { continue }
                        foreach ($u in ($l.GetProperty("value").GetString() -split ';')) {
                            if ($u -match $uuidOnly -and -not $speakers.Contains($u)) { [void] $speakers.Add($u) }
                        }
                    }
                }
            }
            $speakersOf[$id] = $speakers
            if ($wantFlags.Count -gt 0 -and $raw.Contains('"setflags"')) {
                foreach ($ng in $dialog.GetProperty("nodes").EnumerateArray()) {
                    $nl = [System.Text.Json.JsonElement]::new()
                    if (-not $ng.TryGetProperty("node", [ref] $nl)) { continue }
                    foreach ($node in $nl.EnumerateArray()) {
                        $sf = [System.Text.Json.JsonElement]::new()
                        if (-not $node.TryGetProperty("setflags", [ref] $sf)) { continue }
                        foreach ($fg in $sf.EnumerateArray()) {
                            $groups = [System.Text.Json.JsonElement]::new()
                            if (-not $fg.TryGetProperty("flaggroup", [ref] $groups)) { continue }
                            foreach ($g in $groups.EnumerateArray()) {
                                $flags = [System.Text.Json.JsonElement]::new()
                                if (-not $g.TryGetProperty("flag", [ref] $flags)) { continue }
                                foreach ($flag in $flags.EnumerateArray()) {
                                    $fu = $flag.GetProperty("UUID").GetProperty("value").GetString()
                                    if (-not $wantFlags.ContainsKey($fu)) { continue }
                                    $v = [System.Text.Json.JsonElement]::new()
                                    $on = $true
                                    if ($flag.TryGetProperty("value", [ref] $v)) { $on = $v.GetProperty("value").GetBoolean() }
                                    if (-not $on) { continue }
                                    if (-not $settersOf.ContainsKey($fu)) { $settersOf[$fu] = New-Object System.Collections.ArrayList }
                                    if (-not $settersOf[$fu].Contains($id)) { [void] $settersOf[$fu].Add($id) }
                                }
                            }
                        }
                    }
                }
            }
        } catch { } finally { $doc.Dispose() }
    }
    # The avatar and the companions speak in hundreds of dialogues as optional party lines
    # (live 2026-11-28: Wyll, Karlach and the others came up as leads of "Find a cure" on
    # the beach). A speaker of that many dialogues is a party slot, not someone to find.
    $MaxSpeakerDialogs = 200
    $speakerCount = @{}
    foreach ($list in $speakersOf.Values) { foreach ($u in $list) { $speakerCount[$u] = 1 + [int]$speakerCount[$u] } }
    $talk = 0
    foreach ($item in $indirect) {
        $p = $item.entry -split '\|'
        $dialogs = if ($p[2] -eq "dialog") { @($item.uuid) } elseif ($settersOf.ContainsKey($item.uuid)) { @($settersOf[$item.uuid]) } else { @() }
        if ($dialogs.Count -eq 0 -or $dialogs.Count -gt $MaxDialogs) { continue }
        foreach ($d in $dialogs) {
            if (-not $speakersOf.ContainsKey($d)) { continue }
            foreach ($speaker in $speakersOf[$d]) {
                if ([int]$speakerCount[$speaker] -gt $MaxSpeakerDialogs) { continue }
                $entry = $p[0] + "|" + $p[1] + "|talk"
                if (-not $rows.ContainsKey($speaker)) { $rows[$speaker] = New-Object System.Collections.ArrayList }
                if (-not $rows[$speaker].Contains($entry)) { [void] $rows[$speaker].Add($entry); $talk++ }
            }
        }
    }
    Write-Host ("  dialogues {0}, flags set by dialogue {1}, talk leads {2}" -f $speakersOf.Count, $settersOf.Count, $talk)
}

# ---------------------------------------------------------------- write lua

function Q($s) { return '"' + ([string]$s -replace '\\', '\\' -replace '"', '\"') + '"' }
$sb = New-Object System.Text.StringBuilder
function W([string] $line) { [void] $sb.AppendLine($line) }

W '-- Which object moves which quest step, from the game''s own story scripts.'
W '--'
W '-- Generated by tools/build-trigger-index.ps1 - do not edit by hand.'
W '-- Source: Gustav.pak and GustavX.pak, Mods/*/Story/RawFiles/Goals/*.txt and'
W '-- Mods/*/Story/Dialogs/*.lsj.'
W '--'
W '--   M.t[objectUUID] = { { questID, stepID, act }, ... }'
W '--     act: take, open, read, use, go (enter an area), defeat, talk (a speaker of the'
W '--     dialogue that moves the step, or of one that sets the flag the step waits for)'
W '--   M.byQuest[questID] = { objectUUID, ... }   -- built at load'
W ''
W 'local M = {}'
W 'M.t = {'
foreach ($uuid in ($rows.Keys | Sort-Object)) {
    $list = @()
    foreach ($e in $rows[$uuid]) {
        $p = $e -split '\|'
        $list += ('{' + (Q $p[0]) + ',' + (Q $p[1]) + ',' + (Q $p[2]) + '}')
    }
    W ('[' + (Q $uuid) + ']={' + ($list -join ',') + '},')
}
W '}'
W 'M.byQuest = {}'
W 'for uuid, list in pairs(M.t) do'
W '    for i = 1, #list do'
W '        local q = list[i][1]'
W '        local rows = M.byQuest[q] or {}'
W '        M.byQuest[q] = rows'
W '        if rows[#rows] ~= uuid then rows[#rows + 1] = uuid end'
W '    end'
W 'end'
W 'return M'

$text = $sb.ToString()
if ($text -cmatch '[^\x00-\x7F]') { throw "output is not ASCII" }
[System.IO.File]::WriteAllText($Out, $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("done: {0} ({1} KB)" -f $Out, [math]::Round((Get-Item $Out).Length / 1KB))
