@powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ((Get-Content -LiteralPath '%~f0' -Encoding UTF8 | Select-Object -Skip 3) -join [char]10)"
@pause
@exit /b
# BG3Access diagnostic for testers (2026-12-04): one text file on the Desktop that says where the
# chain "game -> Script Extender loader -> our Script Extender -> the mod -> speech" stops.
# Run it while the game is open at the main menu (speaking or not), then send the file.
# Read-only: it changes nothing. Windows PowerShell 5 compatible, ASCII only.

# The installer's log bundle runs this too, and names its own file.
$out = if ($env:BG3ACCESS_DIAGNOSTIC_OUT) { $env:BG3ACCESS_DIAGNOSTIC_OUT } else { Join-Path ([Environment]::GetFolderPath('Desktop')) 'BG3Access-diagnostic.txt' }
$lines = New-Object System.Collections.Generic.List[string]
function W($s) { $lines.Add([string]$s) }
function Section($t) { W ''; W ('== ' + $t) }
function Try-Run($block) { try { & $block } catch { W ('  (failed: ' + $_.Exception.Message + ')') } }

W ('BG3Access diagnostic ' + (Get-Date -Format s))
W ('Windows ' + [Environment]::OSVersion.VersionString + ', PowerShell ' + $PSVersionTable.PSVersion)

$app = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3"
$a11y = Join-Path $app 'Script Extender\A11y'
$game = $null
$rec = Join-Path $a11y 'install.txt'
if (Test-Path -LiteralPath $rec) {
    foreach ($l in (Get-Content -LiteralPath $rec -Encoding UTF8)) {
        if ($l -like 'game=*') { $game = $l.Substring(5) }
        if ($l -like 'version=*' -or $l -like 'setup=*') { W ('install.txt ' + $l) }
    }
}
W ('game folder: ' + $game)

Section 'game bin'
if ($game) {
    $bin = Join-Path $game 'bin'
    Try-Run {
        Get-ChildItem -LiteralPath $bin -File | Where-Object {
            $_.Name -match '^(DWrite|BG3ScriptExtender|prism|SDL2|bg3|bg3_dx11)\.(dll|exe)' -or
            $_.Name -like 'ScriptExtender*' -or $_.Name -like '*before-bg3access*' -or $_.Name -like '*.asi' -or
            $_.Name -match '^(version|winmm|dinput8|d3d11|dxgi|bink2w64)\.dll$'
        } | ForEach-Object {
            $hash = ''
            if ($_.Extension -eq '.dll') {
                # .NET rather than Get-FileHash: started from PowerShell 7 its module path hides it.
                $s = [IO.File]::OpenRead($_.FullName)
                try { $hash = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($s) | ForEach-Object { $_.ToString('x2') }) }
                finally { $s.Dispose() }
            }
            W ('  {0}  {1}  {2:yyyy-MM-dd HH:mm}  {3}' -f $_.Name, $_.Length, $_.LastWriteTime, $hash)
        }
    }
    foreach ($j in 'ScriptExtenderSettings.json', 'ScriptExtenderUpdaterConfig.json') {
        $p = Join-Path $bin $j
        if (Test-Path -LiteralPath $p) { W ('  ' + $j + ': ' + ((Get-Content -LiteralPath $p -Raw) -replace '\s+', ' ')) }
        else { W ('  ' + $j + ': missing') }
    }
    $nm = Join-Path $bin 'NativeMods'
    if (Test-Path -LiteralPath $nm) { W ('  NativeMods: ' + ((Get-ChildItem -LiteralPath $nm | ForEach-Object Name) -join ', ')) }
}

Section 'processes'
Try-Run {
    $procs = Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^(bg3|bg3_dx11|LariLauncher|steam|nvda|jfw|zdsr)\.exe$' }
    foreach ($p in $procs) {
        $parent = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $p.ParentProcessId) -ErrorAction SilentlyContinue
        W ('  {0} pid {1}, parent {2}, started {3}' -f $p.Name, $p.ProcessId, $(if ($parent) { $parent.Name } else { '?' }), $p.CreationDate)
        if ($p.Name -match '^bg3') {
            W ('    command line: ' + $p.CommandLine)
            Try-Run {
                $gp = Get-Process -Id $p.ProcessId
                $mods = $gp.Modules | Where-Object { $_.ModuleName -match 'DWrite|ScriptExtender|prism|SDL2|nvda|Updater' }
                foreach ($m in $mods) { W ('    module ' + $m.FileName) }
                if (-not $mods) { W '    no DWrite/ScriptExtender/prism module listed' }
            }
        }
    }
    if (-not $procs) { W '  none of bg3, bg3_dx11, LariLauncher, steam, nvda running' }
}

Section 'mod list (modsettings.lsx)'
$ms = Join-Path $app 'PlayerProfiles\Public\modsettings.lsx'
if (Test-Path -LiteralPath $ms) {
    $item = Get-Item -LiteralPath $ms
    W ('  {0:yyyy-MM-dd HH:mm}, {1} bytes' -f $item.LastWriteTime, $item.Length)
    foreach ($l in (Get-Content -LiteralPath $ms -Encoding UTF8)) {
        if ($l -match 'id="(Folder|Name|UUID|Version64)"') { W ('  ' + $l.Trim()) }
    }
} else { W '  missing' }
Try-Run {
    $md = Join-Path $app 'Mods'
    if (Test-Path -LiteralPath $md) {
        Get-ChildItem -LiteralPath $md -File | ForEach-Object { W ('  Mods\{0}  {1}  {2:yyyy-MM-dd HH:mm}' -f $_.Name, $_.Length, $_.LastWriteTime) }
    }
}

Section 'Script Extender folder'
Try-Run {
    $se = Join-Path $app 'Script Extender'
    if (Test-Path -LiteralPath $se) {
        Get-ChildItem -LiteralPath $se -Recurse -File | Where-Object { $_.Extension -notin '.lua', '.wav' } |
            ForEach-Object { W ('  {0}  {1}  {2:yyyy-MM-dd HH:mm}' -f $_.FullName.Substring($se.Length + 1), $_.Length, $_.LastWriteTime) }
    } else { W '  missing' }
}
$boot = Join-Path $a11y 'boot.json'
if (Test-Path -LiteralPath $boot) {
    $b = Get-Content -LiteralPath $boot -Raw -Encoding UTF8
    if ($b.Length -gt 6000) { $b = $b.Substring(0, 6000) }
    W ('  boot.json: ' + $b)
} else { W '  boot.json: none - the mod has never started in the game' }

Section 'Script Extender cache (official updater)'
Try-Run {
    $cache = Join-Path $env:LOCALAPPDATA 'BG3ScriptExtender'
    if (Test-Path -LiteralPath $cache) {
        Get-ChildItem -LiteralPath $cache -Recurse -File | Select-Object -First 40 |
            ForEach-Object { W ('  {0}  {1}  {2:yyyy-MM-dd HH:mm}' -f $_.FullName.Substring($cache.Length + 1), $_.Length, $_.LastWriteTime) }
    } else { W '  none' }
}

Section 'antivirus detections'
Try-Run {
    # Only detections that touch the game or the mod: the rest of the history is the tester's own.
    $t = Get-MpThreatDetection -ErrorAction Stop | Where-Object { ($_.Resources -join ' ') -match "Baldur|BG3|DWrite|ScriptExtender|prism" } |
        Sort-Object InitialDetectionTime -Descending | Select-Object -First 15
    foreach ($d in $t) { W ('  {0}  {1}' -f $d.InitialDetectionTime, ($d.Resources -join '; ')) }
    if (-not $t) { W '  none touching the game or the mod' }
}

Section 'Windows errors about the game (3 days)'
Try-Run {
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 1, 2; StartTime = (Get-Date).AddDays(-3) } -ErrorAction Stop |
        Where-Object { $_.Message -match 'bg3|DWrite|ScriptExtender|prism' } | Select-Object -First 15
    foreach ($e in $ev) {
        $m = ($e.Message -replace '\s+', ' ')
        if ($m.Length -gt 500) { $m = $m.Substring(0, 500) }
        W ('  {0:yyyy-MM-dd HH:mm} {1} {2}: {3}' -f $e.TimeCreated, $e.ProviderName, $e.Id, $m)
    }
    if (-not $ev) { W '  none' }
}

[IO.File]::WriteAllLines($out, $lines, (New-Object System.Text.UTF8Encoding($true)))
Write-Host ''
Write-Host ('Saved: ' + $out)
Write-Host 'Send this file to the BG3 Access developer.'
