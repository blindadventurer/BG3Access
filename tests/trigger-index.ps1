# tools/build-trigger-index.ps1 over a small made-up story (tests/fixtures/trigger-index).
# ASCII only: Windows PowerShell 5.1 reads .ps1 files as ANSI. The builder itself needs
# PowerShell 7 (System.Text.Json), so it runs under pwsh.
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
$checks = 0
function Check([bool]$Condition, [string]$Message) {
    $script:checks++
    if (-not $Condition) { throw $Message }
}
$f = Join-Path $Root 'tests\fixtures\trigger-index'
$out = Join-Path $Root ('build\native\questtriggers-' + [guid]::NewGuid().ToString('N') + '.lua')
try {
    & pwsh -NoProfile -File (Join-Path $Root 'tools\build-trigger-index.ps1') -GoalsDir (Join-Path $f 'goals') `
        -DialogsDir (Join-Path $f 'dialogs') -JournalDir (Join-Path $f 'journal') -QuestData (Join-Path $f 'questdata.lua') -Out $out | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "builder failed ($LASTEXITCODE)" }
    $t = [IO.File]::ReadAllText($out)
    Check ($t.Contains('["22222222-2222-2222-2222-222222222222"]={{"TST_Quest","ReadNote","read"}}')) 'a book in the book table is read'
    Check ($t.Contains('["44444444-4444-4444-4444-444444444444"]={{"TST_Quest","OpenedChest","open"}}')) 'a rule on an object that sets a table flag gives that object'
    Check ($t.Contains('["55555555-5555-5555-5555-555555555555"]={{"TST_Quest_SUB_Side","SubStep","take"}}')) 'a parent-quest update goes to the subquest that owns the step'
    Check ($t.Contains('{"TST_Quest","Talked","talk"}') -and $t.Contains('{"TST_Quest","MetSage","talk"}')) 'dialogue setters of table flags and step flags speak to the speaker'
    Check (-not $t.Contains('66666666-6666-6666-6666-666666666666')) 'a defeat rule never gives a target'
    Check ($t.Contains('["99999999-9999-9999-9999-999999999999"]={{"TST_Quest","Talked","use"}}')) 'a one-step journal procedure is traced to the quest it updates'
    Check ($t.Contains('["aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"]={{"TST_Quest","ReadNote","open"}}')) 'a QuestUpdate-shaped procedure with a cast argument counts as an update'
    Write-Host "trigger-index: $checks checks passed"
} finally {
    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
}
