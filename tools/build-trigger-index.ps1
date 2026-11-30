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
    DB_Dead, DB_PermaDefeated). A dialogue that ends, or a flag that is set, is traced to the
    characters who speak the dialogue, or the dialogues that set the flag (talk leads).

    Since 2026-11-30 (goal 3 of the guide) also the journal's own ways to move a step:
    - DB_QuestDef_State(FLAG, quest, step) and DB_QuestDef_State_ConditionalFlag(FLAG, quest,
      step, ...): the step follows the flag;
    - every QuestStep's DialogFlagGUID in Story/Journal/quest_prototypes.lsx: a dialogue node
      that sets that flag moves the step itself;
    - DB_QuestDef_BookReadState(quest, step, BOOK): reading that book;
    - a flag set by a rule that fires on an object (SetFlag in the THEN part of an Opened,
      AddedTo, UseFinished, EnteredTrigger or book rule): that object, with the rule's act.
    Steps of a subquest are often moved through the parent quest's id (QuestUpdate("DEN_Conflict",
    "AoD_Started") for DEN_Conflict_SUB_AoD): an entry is moved to the one subquest that owns the
    step, as lua/a11y-questdata.lua lists the steps.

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
    [switch] $Force,
    # Already unpacked sources (tests/trigger-index.ps1 passes a small made-up set): the goal
    # scripts (...\RawFiles\Goals\*.txt), the dialogues (*.lsj), the journal
    # (quest_prototypes.lsx) and the quest table the subquest pass reads.
    [string] $GoalsDir,
    [string] $DialogsDir,
    [string] $JournalDir,
    [string] $QuestData
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = Join-Path $root "lua\a11y-questtriggers.lua" }
if (-not $GameData -and -not ($GoalsDir -and $DialogsDir -and $JournalDir)) {
    $game = & (Join-Path $PSScriptRoot "find-game.ps1")
    if (-not $game) { throw "game not found; pass -GameData <...\Baldurs Gate 3\Data>" }
    $GameData = Join-Path $game "Data"
}

$divine = Join-Path $PSScriptRoot "lslib\Tools\Divine.exe"
$cache  = if ($GoalsDir) { $GoalsDir } else { Join-Path $env:TEMP "bg3access-goals" }
if (-not (Test-Path $divine) -and -not ($GoalsDir -and $DialogsDir -and $JournalDir)) {
    throw "no Divine at $divine (LSLib, https://github.com/Norbyte/lslib/releases)"
}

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
$flagObjects = @{}   # flag uuid -> list of "object uuid|act" (a rule on the object sets the flag)
$flagSteps = @{}     # flag uuid -> list of "quest|step" (the journal moves the step on the flag)
$count = 0
function Add-FlagStep([string] $flag, [string] $quest, [string] $step) {
    if (-not $script:flagSteps.ContainsKey($flag)) { $script:flagSteps[$flag] = New-Object System.Collections.ArrayList }
    $e = $quest + "|" + $step
    if (-not $script:flagSteps[$flag].Contains($e)) { [void] $script:flagSteps[$flag].Add($e) }
}
$U = '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})'
$tableRx = '(?m)^\s*DB_QuestDef_State(?:_ConditionalFlag)?\(\s*(?:\(FLAG\))?\s*[A-Za-z0-9_]*?_?' + $U + '\s*,\s*"([^"]+)"\s*,\s*"([^"]+)"'
$bookRx = '(?m)^\s*DB_QuestDef_BookReadState\(\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,\s*(?:\([A-Z_]+\))?\s*[A-Za-z0-9_]*?_?' + $U + '\s*\)'
$setFlagRx = 'SetFlag\(\s*(?:\(FLAG\))?\s*[A-Za-z0-9_]*?_?' + $U
# Quest updates written through a procedure (2026-11-30): the companions' journals call
# PROC_ORI_Laezel_QuestUpdate_RespectPriority(character, "quest", "step") - QuestUpdate's own
# shape - or a procedure of one step string that updates a fixed quest inside
# (PROC_ORI_Gale_JournalUpdate("FindBook") -> QuestUpdate(_, "ORI_Avatar_Gale", _Step)). The first
# kind is matched with QuestUpdate below; the second is learned here from the definitions.
# A first argument may carry a cast: QuestUpdate((CHARACTER)S_Player_..., "quest", "step").
$updateRx = '(?:QuestUpdate|PROC_\w*QuestUpdate\w*)\((?:(?:\([A-Z]+\))?[^,()"]*,\s*)?"([^"]+)",\s*"([^"]+)"\)'
$procQuest = @{}
foreach ($f in $files) {
    $text = [IO.File]::ReadAllText($f.FullName)
    if (-not $text.Contains("PROC")) { continue }
    foreach ($block in ($text -split "(?m)^\s*(?=IF\s*$|PROC\s*$|QRY\s*$)")) {
        if ($block -notmatch '^\s*PROC\s*\r?\n') { continue }
        $parts = $block -split "(?m)^\s*THEN\s*$", 2
        if ($parts.Count -lt 2) { continue }
        $head = ($parts[0] -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne 'PROC' } | Select-Object -First 1)
        if ($head -notmatch '^(PROC_\w+)\(\s*(?:\(STRING\))?\s*(_\w+)\s*\)$') { continue }
        $name = $Matches[1]; $param = $Matches[2]
        $m = [regex]::Match($parts[1], 'QuestUpdate\([^;]*?"([^"]+)"\s*,\s*' + [regex]::Escape($param) + '\s*\)')
        if ($m.Success) { $procQuest[$name] = $m.Groups[1].Value }
    }
}
Write-Host ("  one-step procedures that update a quest: {0}" -f $procQuest.Count)
foreach ($f in $files) {
    $text = [IO.File]::ReadAllText($f.FullName)
    # The journal's flag and book tables, written as facts anywhere in a goal.
    foreach ($m in [regex]::Matches($text, $tableRx)) { Add-FlagStep $m.Groups[1].Value $m.Groups[2].Value $m.Groups[3].Value }
    foreach ($m in [regex]::Matches($text, $bookRx)) {
        $book = $m.Groups[3].Value
        $entry = $m.Groups[1].Value + "|" + $m.Groups[2].Value + "|read"
        if (-not $rows.ContainsKey($book)) { $rows[$book] = New-Object System.Collections.ArrayList }
        if (-not $rows[$book].Contains($entry)) { [void] $rows[$book].Add($entry); $count++ }
    }
    foreach ($block in ($text -split "(?m)^\s*(?=IF\s*$|PROC\s*$|QRY\s*$)")) {
        if ($block -notmatch '^\s*IF\s*$' -and $block -notmatch '^\s*IF\s*\r?\n') { continue }
        $parts = $block -split "(?m)^\s*THEN\s*$", 2
        if ($parts.Count -lt 2) { continue }
        $found = New-Object System.Collections.ArrayList
        foreach ($m in [regex]::Matches($parts[1], $updateRx)) { [void] $found.Add(@($m.Groups[1].Value, $m.Groups[2].Value)) }
        foreach ($m in [regex]::Matches($parts[1], '(PROC_\w+)\(\s*"([^"]+)"\s*\)')) {
            if ($procQuest.ContainsKey($m.Groups[1].Value)) { [void] $found.Add(@($procQuest[$m.Groups[1].Value], $m.Groups[2].Value)) }
        }
        $updates = $found
        $sets = [regex]::Matches($parts[1], $setFlagRx)
        if ($updates.Count -eq 0 -and $sets.Count -eq 0) { continue }
        $first = ($parts[0] -split "`n" | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and $_ -ne 'IF' -and -not $_.StartsWith('//') } | Select-Object -First 1)
        if ($first -notmatch '^([A-Za-z_]+)\((.*)\)\s*$') { continue }
        $event = $Matches[1]; $inner = $Matches[2]
        if (-not $events.ContainsKey($event)) { continue }
        $spec = $events[$event]
        # @(...): a one-argument event (Opened, Died) came back as a bare string, and $argv[0]
        # was then its first letter, so every such rule was skipped until 2026-11-30.
        $argv = @(Split-Args $inner)
        if ($argv.Count -le $spec.arg) { continue }
        if ($argv[$spec.arg] -notmatch $uuidRx) { continue }
        $uuid = $Matches[1]
        # A flag this rule sets, kept for the journal's flag tables below. Defeat rules are left
        # out: the helper never offers a fight.
        if ($spec.act -ne "dialog" -and $spec.act -ne "flag" -and $spec.act -ne "defeat") {
            foreach ($s in $sets) {
                $fl = $s.Groups[1].Value
                if (-not $flagObjects.ContainsKey($fl)) { $flagObjects[$fl] = New-Object System.Collections.ArrayList }
                $e = $uuid + "|" + $spec.act
                if (-not $flagObjects[$fl].Contains($e)) { [void] $flagObjects[$fl].Add($e) }
            }
        }
        # FlagSet(FLAG, Speaker, _) with a named speaker: that character is the lead itself
        # (GLO_Journal: ORI_State_Recruited on S_Player_Laezel moves LaezelJoined).
        $speaker = $null
        if ($event -eq "FlagSet" -and $argv.Count -gt 1 -and $argv[1] -match $uuidRx -and
            $Matches[1] -ne "00000000-0000-0000-0000-000000000000") { $speaker = $Matches[1] }
        foreach ($pair in $updates) {
            $u = $pair
            $entry = $u[0] + "|" + $u[1] + "|" + $spec.act
            if (-not $rows.ContainsKey($uuid)) { $rows[$uuid] = New-Object System.Collections.ArrayList }
            if (-not $rows[$uuid].Contains($entry)) { [void] $rows[$uuid].Add($entry); $count++ }
            if ($speaker) {
                $direct = $u[0] + "|" + $u[1] + "|talk"
                if (-not $rows.ContainsKey($speaker)) { $rows[$speaker] = New-Object System.Collections.ArrayList }
                if (-not $rows[$speaker].Contains($direct)) { [void] $rows[$speaker].Add($direct); $count++ }
            }
        }
    }
}
Write-Host ("  objects {0}, quest steps they move {1}, flags set by rules on objects {2}" -f $rows.Count, $count, $flagObjects.Count)

# ---------------------------------------------------------------- dialogues and flags

# Story/Dialogs/*.lsj (2026-11-28): a dialogue's UUID, its speakerlist (speaker[].list holds
# the speaking characters' UUIDs) and each node's setflags (flaggroup[].flag[].UUID, value).
# A DialogEnded rule's dialogue gives its speakers; a FlagSet rule's flag gives the speakers
# of every dialogue that sets it true. A flag set by more than $MaxDialogs dialogues is a
# general state, not a lead, and is dropped.
$MaxDialogs = 4
$dialogCache = if ($DialogsDir) { $DialogsDir } else { Join-Path $env:TEMP "bg3access-dialogs" }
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
# The journal's own step flags: each QuestStep's DialogFlagGUID (quest_prototypes.lsx).
$journalCache = if ($JournalDir) { $JournalDir } else { Join-Path $env:TEMP "bg3access-journal" }
$protos = @(Get-ChildItem $journalCache -Recurse -Filter quest_prototypes.lsx -ErrorAction SilentlyContinue)
if ($Force -or $protos.Count -eq 0) {
    foreach ($name in @("Gustav.pak", "GustavX.pak")) {
        & $divine -g bg3 -a extract-package -s (Join-Path $GameData $name) -d $journalCache -x "Mods/*/Story/Journal/*" | Out-Null
    }
    $protos = @(Get-ChildItem $journalCache -Recurse -Filter quest_prototypes.lsx)
}
$stepFlags = 0
foreach ($proto in $protos) {
    [xml] $journalXml = [IO.File]::ReadAllText($proto.FullName)
    foreach ($qn in $journalXml.SelectNodes("//node[@id='Quest']")) {
        $qa = $qn.SelectSingleNode("attribute[@id='QuestID']")
        if (-not $qa) { continue }
        foreach ($sn in $qn.SelectNodes(".//node[@id='QuestStep']")) {
            $id = $sn.SelectSingleNode("attribute[@id='ID']")
            $fl = $sn.SelectSingleNode("attribute[@id='DialogFlagGUID']")
            if (-not $id -or -not $fl) { continue }
            $flag = $fl.GetAttribute("value")
            if ($flag -eq "00000000-0000-0000-0000-000000000000" -or -not $flag) { continue }
            Add-FlagStep $flag $qa.GetAttribute("value") $id.GetAttribute("value")
            $stepFlags++
        }
    }
}
# Every flag the journal moves a step on: its setters become leads. A rule on an object that
# sets it gives that object; the dialogues that set it give their speakers (below).
$byObject = 0
foreach ($flag in $flagSteps.Keys) {
    foreach ($qs in $flagSteps[$flag]) {
        [void] $indirect.Add(@{ uuid = $flag; entry = ($qs + "|flag") })
        $wantFlags[$flag] = $true
        if ($flagObjects.ContainsKey($flag)) {
            foreach ($oa in $flagObjects[$flag]) {
                $p = $oa -split '\|'
                $entry = $qs + "|" + $p[1]
                if (-not $rows.ContainsKey($p[0])) { $rows[$p[0]] = New-Object System.Collections.ArrayList }
                if (-not $rows[$p[0]].Contains($entry)) { [void] $rows[$p[0]].Add($entry); $count++; $byObject++ }
            }
        }
    }
}
Write-Host ("  journal flags: {0} from the flag tables and step flags ({1} step flags), {2} object leads from rules that set them" -f $flagSteps.Count, $stepFlags, $byObject)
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

# ---------------------------------------------------------------- subquests

# The scripts often move a subquest's step through its parent's id. lua/a11y-questdata.lua lists
# which quest owns each step; an entry whose step the named quest does not have goes to the one
# subquest (<quest>_SUB_...) that has it.
$questData = if ($QuestData) { $QuestData } else { Join-Path $root "lua\a11y-questdata.lua" }
$owners = @{}   # "quest|step" -> $true
$subsHaving = @{}  # "parent|step" -> list of subquest ids
if (Test-Path $questData) {
    $qtext = [IO.File]::ReadAllText($questData)
    $start = $qtext.IndexOf("M.steps = {")
    $end = $qtext.IndexOf("M.oh = {}")
    if ($start -ge 0 -and $end -gt $start) {
        foreach ($line in ($qtext.Substring($start, $end - $start) -split "`n")) {
            if ($line -notmatch '^\["([^"]+)"\]=\{') { continue }
            $q = $Matches[1]
            foreach ($m in [regex]::Matches($line, '\{"([^"]+)","[^"]*"')) {
                $owners[$q + "|" + $m.Groups[1].Value] = $true
                $i = $q.IndexOf("_SUB_")
                if ($i -gt 0) {
                    $key = $q.Substring(0, $i) + "|" + $m.Groups[1].Value
                    if (-not $subsHaving.ContainsKey($key)) { $subsHaving[$key] = New-Object System.Collections.ArrayList }
                    if (-not $subsHaving[$key].Contains($q)) { [void] $subsHaving[$key].Add($q) }
                }
            }
        }
    }
}
$moved = 0
foreach ($uuid in @($rows.Keys)) {
    $fixed = New-Object System.Collections.ArrayList
    foreach ($e in $rows[$uuid]) {
        $p = $e -split '\|'
        $key = $p[0] + "|" + $p[1]
        if (-not $owners.ContainsKey($key) -and $subsHaving.ContainsKey($key) -and $subsHaving[$key].Count -eq 1) {
            $e = $subsHaving[$key][0] + "|" + $p[1] + "|" + $p[2]; $moved++
        }
        if (-not $fixed.Contains($e)) { [void] $fixed.Add($e) }
    }
    $rows[$uuid] = $fixed
}
Write-Host ("  entries moved to the subquest that owns the step: {0}" -f $moved)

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
