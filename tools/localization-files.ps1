# Native localization accompanies either an enabled mod or the host-module graft.
# Only this mod's exact filenames are installed/removed; other translations stay.
function Copy-BG3AccessLocalization {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$ModuleRoot)
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        $sourceFile = Join-Path $Source "$language\bg3access.xml"
        if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) { throw "Missing localization: $sourceFile" }
        $directory = Join-Path $ModuleRoot "Localization\$language"
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
        $destination = Join-Path $directory 'BG3Access.xml'
        Copy-Item -LiteralPath $sourceFile -Destination $destination -Force
        if ((Get-FileHash -LiteralPath $sourceFile).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
            throw "Localization copy verification failed: $destination"
        }
    }
}
function Remove-BG3AccessLocalization {
    param([Parameter(Mandatory)][string]$ModuleRoot)
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        $file = Join-Path $ModuleRoot "Localization\$language\BG3Access.xml"
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
    }
}
function Get-BG3AccessLocalizationHashes {
    param([Parameter(Mandatory)][string]$Source)
    $hashes = @{}
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        $hashes[$language] = (Get-FileHash -LiteralPath (Join-Path $Source "$language\bg3access.xml")).Hash
    }
    return $hashes
}
function Write-BG3AccessLocalizationStamp {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Directory)
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null
    $path = Join-Path $Directory 'localization-installed.json'
    [IO.File]::WriteAllText($path, ((Get-BG3AccessLocalizationHashes -Source $Source) | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}
function Test-BG3AccessLocalizationStamp {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Directory)
    $path = Join-Path $Directory 'localization-installed.json'
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    try { $installed = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } catch { return $false }
    $current = Get-BG3AccessLocalizationHashes -Source $Source
    foreach ($language in @('English', 'Russian', 'German', 'Polish', 'French')) {
        if ($installed.$language -ne $current[$language]) { return $false }
    }
    return $true
}
