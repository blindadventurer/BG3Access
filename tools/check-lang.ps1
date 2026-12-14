<#
.SYNOPSIS
    Validate native localization resources and stable Lua message references.
.DESCRIPTION
    English and Russian XML must have the same unique handles and argument numbers.
    German, Polish and French follow English: a handle English lacks, or different argument
    numbers, is an error; an English handle they lack only warns, since the English is spoken in
    its place.
    Every static mod-owned Lua reference must exist in the native resources.
    Original game handles are resolved by BG3 and excluded from mod coverage.
#>
[CmdletBinding()]
param([string]$Lang)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'BG3Access\Mods\BG3Access\Localization'
$all = @{}
$errors = [Collections.Generic.List[string]]::new()
$untranslated = @{ German = [Collections.Generic.List[string]]::new(); Polish = [Collections.Generic.List[string]]::new(); French = [Collections.Generic.List[string]]::new() }
function Get-Arguments([string]$Text) {
    @([regex]::Matches($Text, '\[(\d+)\]') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ','
}
foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
    [xml]$xml = Get-Content -LiteralPath (Join-Path $source "$language\bg3access.xml") -Raw -Encoding UTF8
    $entries = @{}
    foreach ($entry in $xml.contentList.content) {
        $handle = [string]$entry.contentuid
        if ($handle -notmatch '^BG3Access[A-Za-z0-9]+$') { $errors.Add("$language invalid mod handle: $handle") }
        if ($entries.ContainsKey($handle)) { $errors.Add("$language duplicate handle: $handle") }
        if ([int]$entry.version -lt 1) { $errors.Add("$language invalid version: $handle") }
        if ([string]::IsNullOrEmpty($entry.InnerText)) { $errors.Add("$language empty text: $handle") }
        $entries[$handle] = [string]$entry.InnerText
    }
    $all[$language] = $entries
}
$english = $all.English
foreach ($language in @('Russian', 'German', 'Polish', 'French')) {
    foreach ($handle in $english.Keys) {
        if (-not $all[$language].ContainsKey($handle)) {
            if ($untranslated.ContainsKey($language)) { $untranslated[$language].Add($handle) } else { $errors.Add("Missing $language handle: $handle") }
            continue
        }
        if ((Get-Arguments $english[$handle]) -ne (Get-Arguments $all[$language][$handle])) { $errors.Add("$language different argument numbers: $handle") }
    }
    foreach ($handle in $all[$language].Keys) {
        if (-not $english.ContainsKey($handle)) { $errors.Add("Missing English handle for ${language}: $handle") }
    }
}
$references = @{}
$files = @(Get-ChildItem -LiteralPath (Join-Path $root 'lua') -Filter '*.lua') +
    @(Get-ChildItem -LiteralPath (Join-Path $root 'BG3Access\Mods\BG3Access\ScriptExtender\Lua') -Filter 'Bootstrap*.lua')
foreach ($file in $files) {
    $text = [IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)
    foreach ($match in [regex]::Matches($text, '\bT\("([^"]+)"\s*,\s*"((?:[^"\\]|\\.)*)"\)')) {
        if ($match.Groups[2].Value -match '%[-+ #0-9.]*[cdiouxXeEfgGqs]') {
            $errors.Add("$($file.Name) formatted native message needs F instead of T: $($match.Groups[1].Value)")
        }
    }
    foreach ($match in [regex]::Matches($text, '\b(?:T|F|(?:host|h|H)\.(?:translate|format)|(?:G\.)?Lang\.t)\("([^"]+)"\s*,')) {
        $key = $match.Groups[1].Value
        if ($key -match '^h[0-9a-f]{8}g') { continue }
        $handle = "BG3Access$key"
        if (-not $english.ContainsKey($handle)) { $errors.Add("$($file.Name) missing native resource: $handle") }
        $references[$handle] = $true
    }
}
# Dynamic references use stable engine/config identifiers rather than English phrases.
$keys = [IO.File]::ReadAllText((Join-Path $root 'lua\a11y-world-keys.lua'))
foreach ($match in [regex]::Matches($keys, 'bind\("([^"]+)"')) {
    $handle = 'BG3AccessWorldBinding' + $match.Groups[1].Value
    if (-not $english.ContainsKey($handle)) { $errors.Add("Missing navigation binding: $handle") }
}
foreach ($match in [regex]::Matches([IO.File]::ReadAllText((Join-Path $root 'lua\a11y-pad.lua')), 'M\.plural\([^\r\n]*?, "([^"]+)",')) {
    foreach ($form in @('One', 'Few', 'Many')) {
        $handle = 'BG3AccessCount' + $match.Groups[1].Value + $form
        if (-not $english.ContainsKey($handle)) { $errors.Add("Missing count form: $handle") }
    }
}
if ($errors.Count) {
    $errors | Sort-Object -Unique | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    exit 1
}
foreach ($language in @('German', 'Polish', 'French')) {
    $missing = $untranslated[$language]
    if ($missing.Count) {
        Write-Host ("$language lacks {0} handle(s), spoken in English until translated: {1}" -f $missing.Count, (($missing | Sort-Object) -join ', ')) -ForegroundColor Yellow
    }
}
Write-Host ("Native localization OK: {0} matching English/Russian handles, {1} static mod references, numbered arguments match." -f $english.Count, $references.Count)
