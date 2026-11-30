<#
Turn the live test's journal into a list of what broke.

The mod writes one JSON object per line to Script Extender\A11y\playtest-<date>.jsonl
(lua/a11y-playtest.lua). This reads those files and writes a Markdown report: presses the game
refused, Space with no tooltip, walks that never got there, Lua errors, then the screens,
levels and objectives seen. Each place is listed once, with how many times it happened.

The report is for Claude. It names quests, objectives and places: the player does not read it
(no-spoilers rule).

ASCII only: Windows PowerShell 5.1 reads .ps1 files as ANSI.

Usage: powershell -File tools\playtest-report.ps1
       powershell -File tools\playtest-report.ps1 -Path some\folder-or-file.jsonl -Out report.md
       powershell -File tools\playtest-report.ps1 -Since 2026-12-01
#>
param(
    [string[]]$Path,
    [string]$Out,
    [string]$Since
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = Join-Path $root 'docs\playtest-report.md' }
if (-not $Path) { $Path = @(Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3\Script Extender\A11y") }

$files = @()
foreach ($p in $Path) {
    if (Test-Path -LiteralPath $p -PathType Container) {
        $files += Get-ChildItem -LiteralPath $p -Filter 'playtest-*.jsonl' | Sort-Object Name
    } elseif (Test-Path -LiteralPath $p) {
        $files += Get-Item -LiteralPath $p
    }
}
if ($Since) { $files = @($files | Where-Object { $_.Name -replace '^playtest-', '' -ge $Since }) }

function Add-Count([hashtable]$table, [string]$key, $sample) {
    if (-not $table.ContainsKey($key)) { $table[$key] = @{ count = 0; sample = $sample } }
    $table[$key].count++
    $table[$key].last = $sample
}
function Text($value) { if ($null -eq $value) { return '' } return [string]$value }

$refused = @{}; $noTip = @{}; $walkFail = @{}; $arriveFail = @{}; $errors = @{}
$screens = @{}; $levels = @{}; $objectives = New-Object System.Collections.ArrayList
$total = 0; $bad = 0; $presses = 0; $tips = 0; $walks = 0; $arrived = 0
$sources = New-Object System.Collections.ArrayList

foreach ($file in $files) {
    $lines = [IO.File]::ReadAllLines($file.FullName, [Text.Encoding]::UTF8)
    $first = $null; $last = $null; $count = 0
    foreach ($line in $lines) {
        if ($line.Trim() -eq '') { continue }
        try { $e = $line | ConvertFrom-Json } catch { $bad++; continue }
        $total++; $count++
        if (-not $first) { $first = Text $e.at }
        $last = Text $e.at
        switch (Text $e.kind) {
            'activate' {
                $presses++
                if ($e.ok -eq $false) { Add-Count $refused ((Text $e.screen) + ' | ' + (Text $e.label) + ' | ' + (Text $e.key)) $e }
            }
            'tooltip' {
                $tips++
                if ($e.found -eq $false) { Add-Count $noTip ((Text $e.screen) + ' | ' + (Text $e.label) + ' | ' + (Text $e.key)) $e }
            }
            'walk' {
                $walks++
                if ((Text $e.route) -ne 'reached') { Add-Count $walkFail ((Text $e.route) + ' | ' + (Text $e.target) + ' | ' + (Text $e.objectKind)) $e }
            }
            'arrive' {
                if ((Text $e.result) -eq 'arrived') { $arrived++ }
                elseif ((Text $e.result) -ne 'replaced') { Add-Count $arriveFail ((Text $e.result) + ' | ' + (Text $e.target)) $e }
            }
            'error' {
                $message = Text $e.message
                if ($message.Length -gt 160) { $message = $message.Substring(0, 160) }
                Add-Count $errors ((Text $e.where) + ' | ' + $message) $e
            }
            'screen' { if ((Text $e.state) -eq 'attach') { Add-Count $screens (Text $e.screen) $e } }
            'level' { Add-Count $levels (Text $e.level) $e }
            'objective' { [void]$objectives.Add($e) }
        }
    }
    [void]$sources.Add(('{0}: {1} events, {2} to {3}' -f $file.Name, $count, $first, $last))
}

$md = New-Object System.Text.StringBuilder
function W([string]$text) { [void]$md.AppendLine($text) }
function Section([string]$title, [hashtable]$table, [string]$empty) {
    W ''
    W ('## ' + $title)
    W ''
    if ($table.Count -eq 0) { W $empty; return }
    foreach ($k in ($table.Keys | Sort-Object { -$table[$_].count }, { $_ })) {
        W ('- ' + $k + ' (x' + $table[$k].count + ')')
    }
}

W '# Live test report'
W ''
W 'For Claude only: this report names quests, objectives and places. Do not read it to the player.'
W ''
W ('Made ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + ' from ' + $files.Count + ' journal file(s), ' + $total + ' events' +
    $(if ($bad -gt 0) { ', ' + $bad + ' unreadable line(s)' } else { '' }) + '.')
W ''
W '## Summary'
W ''
W ('- Presses: ' + $presses + ', refused by the game: ' + ($refused.Values | ForEach-Object { $_.count } | Measure-Object -Sum).Sum)
W ('- Space: ' + $tips + ', no tooltip: ' + ($noTip.Values | ForEach-Object { $_.count } | Measure-Object -Sum).Sum)
W ('- Walks: ' + $walks + ', arrived: ' + $arrived + ', no route or blocked: ' + ($walkFail.Values | ForEach-Object { $_.count } | Measure-Object -Sum).Sum +
    ', stopped short or timed out: ' + ($arriveFail.Values | ForEach-Object { $_.count } | Measure-Object -Sum).Sum)
W ('- Lua errors: ' + ($errors.Values | ForEach-Object { $_.count } | Measure-Object -Sum).Sum)
Section 'Presses the game refused (screen | row | key)' $refused 'None.'
Section 'Space with no tooltip (screen | row | key)' $noTip 'None.'
Section 'Walks that could not start (route | target | kind)' $walkFail 'None.'
Section 'Walks that did not get there (result | target)' $arriveFail 'None.'
Section 'Lua errors (where | message)' $errors 'None.'
Section 'Screens opened' $screens 'None.'
Section 'Levels entered' $levels 'None.'
W ''
W '## Objectives heard, in order'
W ''
if ($objectives.Count -eq 0) { W 'None.' }
foreach ($o in $objectives) {
    W ('- ' + (Text $o.at) + ' ' + (Text $o.quest) + ': ' + (Text $o.objective) + ' (targets: ' + (Text $o.targets) + ')')
}
W ''
W '## Journal files'
W ''
if ($sources.Count -eq 0) { W 'None found.' }
foreach ($s in $sources) { W ('- ' + $s) }

$dir = Split-Path -Parent $Out
if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
[IO.File]::WriteAllText($Out, $md.ToString(), (New-Object System.Text.UTF8Encoding($false)))
Write-Host ('playtest report: ' + $total + ' events from ' + $files.Count + ' file(s) -> ' + $Out)
