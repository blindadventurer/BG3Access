param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
. (Join-Path $Root 'tools\localization-files.ps1')
$parent = [IO.Path]::GetFullPath((Join-Path $Root 'build\native'))
$fixture = Join-Path $parent ('localization-fixture-' + [guid]::NewGuid().ToString('N'))
$checks = 0
function Check([bool]$Condition, [string]$Message) {
    $script:checks++
    if (-not $Condition) { throw $Message }
}
try {
    $source = Join-Path $Root 'BG3Access\Mods\BG3Access\Localization'
    $module = Join-Path $fixture 'Mods\GustavX'
    $loose = Join-Path $fixture 'A11y'
    Copy-BG3AccessLocalization -Source $source -ModuleRoot $module
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        $destination = Join-Path $module "Localization\$language\BG3Access.xml"
        Check ((Get-FileHash -LiteralPath $destination).Hash -eq (Get-FileHash -LiteralPath (Join-Path $source "$language\bg3access.xml")).Hash) "Graft localization hash: $language"
    }
    $other = Join-Path $module 'Localization\English\OtherMod.xml'
    [IO.File]::WriteAllText($other, '<contentList />')
    Write-BG3AccessLocalizationStamp -Source $source -Directory $loose
    Check (Test-BG3AccessLocalizationStamp -Source $source -Directory $loose) 'Installed resource hashes permit a Lua push'
    $changed = Join-Path $fixture 'ChangedLocalization'
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        $directory = Join-Path $changed $language
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
        Copy-Item -LiteralPath (Join-Path $source "$language\bg3access.xml") -Destination (Join-Path $directory 'bg3access.xml')
    }
    Add-Content -LiteralPath (Join-Path $changed 'Russian\bg3access.xml') -Value '<!-- Changed resource -->'
    Check (-not (Test-BG3AccessLocalizationStamp -Source $changed -Directory $loose)) 'Changed native text blocks a Lua-only update'
    Check (-not (Test-BG3AccessLocalizationStamp -Source $source -Directory (Join-Path $fixture 'Missing'))) 'Missing installation stamp requires native resource install'
    Remove-BG3AccessLocalization -ModuleRoot $module
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        Check (-not (Test-Path -LiteralPath (Join-Path $module "Localization\$language\BG3Access.xml"))) "Retire own graft localization: $language"
    }
    Check (Test-Path -LiteralPath $other) 'Other mods keep their native localization'
    Write-Host "$checks localization installation, removal and push checks passed"
} finally {
    if (Test-Path -LiteralPath $fixture) {
        $resolved = (Resolve-Path -LiteralPath $fixture).Path
        if (-not $resolved.StartsWith($parent + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected fixture cleanup path' }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
