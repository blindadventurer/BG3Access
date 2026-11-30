# tools/playtest-report.ps1 over a small journal (tests/fixtures/playtest-sample.jsonl).
# ASCII only: Windows PowerShell 5.1 reads .ps1 files as ANSI.
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
$checks = 0
function Check([bool]$Condition, [string]$Message) {
    $script:checks++
    if (-not $Condition) { throw $Message }
}
$out = Join-Path $Root ('build\native\playtest-report-' + [guid]::NewGuid().ToString('N') + '.md')
try {
    & (Join-Path $Root 'tools\playtest-report.ps1') -Path (Join-Path $Root 'tests\fixtures\playtest-sample.jsonl') -Out $out | Out-Null
    $text = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8)
    $barbarian = [string][char]0x0412 + [char]0x0430 + [char]0x0440 + [char]0x0432 + [char]0x0430 + [char]0x0440
    Check ($text.Contains('For Claude only')) 'the report warns it holds the story'
    Check ($text.Contains('14 events') -and $text.Contains('1 unreadable line')) 'events and broken lines are counted'
    Check ($text.Contains('CombatHud | ' + $barbarian + ' | sections/ClassHotBar (x2)')) 'a refused press is listed once with its count, Russian intact'
    Check (-not $text.Contains('turn/EndTurnButton')) 'a press the game took is not a problem'
    Check ($text.Contains('slot/ClassHotBar/Shout_Rage (x1)') -and -not $text.Contains('slot/CommonHotBar/Jump')) 'only Space with no tooltip is listed'
    Check ($text.Contains('noRoute |')) 'a walk with no route is listed'
    Check ($text.Contains('stopped |') -and -not $text.Contains('arrived |')) 'a walk that stopped short is listed, an arrival is not'
    Check ($text.Contains('graph | attempt to index a nil value')) 'Lua errors are listed'
    Check ($text.Contains('WLD_Main_A (x1)') -and $text.Contains('Quest A: Find the thing (targets: 2)')) 'levels and objectives are kept'
    Check ($text.Contains('Walks: 3, arrived: 1')) 'the summary counts walks and arrivals'
    Write-Host "playtest-report: $checks checks passed"
} finally {
    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
}
