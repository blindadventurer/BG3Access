# Runs the installer against a sandbox (a fake Steam library with the game, a fake
# %LOCALAPPDATA% profile, a fake Steam) and checks what it writes on install, update and
# removal. Nothing of the real game, profile or Steam is touched: /game, /appdata and /steam
# point into build\setup-test, and /appdata also stops the old-companion clean-up.
# Needs the real game for bg3_dx11.exe and Data\Engine.pak (copied), and a packed release.
# Usage: powershell -File tools\installer\test-setup.ps1 [-Zip dist\release\BG3Access-0.7.0.zip]
param(
    [string]$Zip,
    [string]$GameDir = (& (Join-Path (Split-Path $PSScriptRoot) 'find-game.ps1'))
)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
if (-not $Zip) {
    $Version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    $Zip = Join-Path $root "dist\release\BG3Access-$Version.zip"
}
$Zip = (Resolve-Path -LiteralPath $Zip).Path
$base = Join-Path $root 'build\setup-test'
$exe = Join-Path $base 'BG3Access-Setup.exe'
& (Join-Path $PSScriptRoot 'build-setup.ps1') -OutExe $exe -AsInvoker | Out-Null

$failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "  ok    $what" } else { Write-Host "  FAIL  $what"; $script:failures++ }
}
function Invoke-Setup([string[]]$a) {
    $p = Start-Process -FilePath $exe -ArgumentList ($a | ForEach-Object { '"' + $_ + '"' }) -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "setup exit $($p.ExitCode)" }
    return Get-Content -LiteralPath (Join-Path $env:TEMP 'BG3Access-setup.log') -Encoding UTF8
}
function Read-Text([string]$p) { if (Test-Path -LiteralPath $p) { [IO.File]::ReadAllText($p) } else { '' } }

# --- the sandbox ------------------------------------------------------------------------
$T = Join-Path $base 'sandbox'
if (Test-Path -LiteralPath $T) { Remove-Item -LiteralPath $T -Recurse -Force }
$G = Join-Path $T 'lib\steamapps\common\Baldurs Gate 3'
$app = Join-Path $T 'app'
$steam = Join-Path $T 'steam'
$profile = Join-Path $app 'PlayerProfiles\Public'
foreach ($d in "$G\bin", "$G\Data\Mods\GustavX\ScriptExtender", "$G\Data\Mods\GustavX\Localization\English", $profile, "$steam\userdata\123\config") {
    New-Item -ItemType Directory -Force $d | Out-Null
}
Copy-Item -LiteralPath (Join-Path $GameDir 'bin\bg3_dx11.exe') "$G\bin\"
Copy-Item -LiteralPath (Join-Path $GameDir 'Data\Engine.pak') "$G\Data\"
Set-Content -LiteralPath "$T\lib\steamapps\appmanifest_1086940.acf" -Value '' -Encoding ASCII
Set-Content -LiteralPath "$G\bin\DWrite.dll" -Value 'foreign loader' -Encoding ASCII
[IO.File]::WriteAllText("$G\bin\ScriptExtenderUpdaterConfig.json", "{`n  `"TargetVersion`": `"1.2.3`",`n  `"DebugLoadSE`": false`n}`n")
[IO.File]::WriteAllText("$G\Data\Mods\GustavX\ScriptExtender\Config.json", '{ "ModTable": "BG3Access" }')
[IO.File]::WriteAllText("$G\Data\Mods\GustavX\Localization\English\BG3Access.xml", 'x')
$settings = @'
<?xml version="1.0" encoding="UTF-8"?>
<save>
    <version major="4" minor="8" revision="0" build="700"/>
    <region id="ModuleSettings">
        <node id="root">
            <children>
                <node id="Mods">
                    <children>
                        <node id="ModuleShortDesc">
                            <attribute id="Folder" type="LSString" value="GustavX"/>
                            <attribute id="MD5" type="LSString" value=""/>
                            <attribute id="Name" type="LSString" value="GustavX"/>
                            <attribute id="PublishHandle" type="uint64" value="0"/>
                            <attribute id="UUID" type="guid" value="cb555efe-2d9e-131f-8195-a89329d218ea"/>
                            <attribute id="Version64" type="int64" value="145241946983300916"/>
                        </node>
                    </children>
                </node>
            </children>
        </node>
    </region>
</save>
'@
[IO.File]::WriteAllText("$profile\modsettings.lsx", $settings.Replace("`r`n", "`n"))

# The game's config.lsf (Larian's mod policy), made with LSLib from LSX: one with the entry at
# 0, as a profile that never accepted holds it, and one without the entry at all.
$divine = if ($env:BG3ACCESS_DIVINE) { $env:BG3ACCESS_DIVINE } else { Join-Path $env:USERPROFILE '.local\bin\lslib\Tools\Divine.exe' }
if (-not (Test-Path -LiteralPath $divine)) { throw "Divine.exe not found (BG3ACCESS_DIVINE): $divine" }
function ConfigLsx([bool]$withPolicy) {
    $entry = { param($key, $type, $vtype, $value) "<node id=`"ConfigEntry`" key=`"MapKey`"><attribute id=`"MapKey`" type=`"FixedString`" value=`"$key`" /><attribute id=`"Type`" type=`"int32`" value=`"$type`" /><attribute id=`"Value`" type=`"$vtype`" value=`"$value`" /></node>" }
    $entries = @()
    # The edge-panning entry as a profile that never touched it holds it; the other fixture has none.
    if ($withPolicy) { $entries += & $entry 'WasLarianModPolicyAccepted' 0 'int32' 0; $entries += & $entry 'DisableEdgePanning' 0 'int32' 0 }
    $entries += & $entry 'MusicVolume' 2 'float' 50
    $entries += & $entry 'ShowFirstTimeSetup' 0 'int32' 0
    '<?xml version="1.0" encoding="utf-8"?><save><version major="4" minor="8" revision="0" build="700" lslib_meta="v1,bswap_guids,lsf_keys_adjacency" />' +
    '<region id="Config"><node id="Config"><attribute id="Version64" type="int64" value="36169534507319298" /><children>' +
    ($entries -join '') + '</children></node></region></save>'
}
function Write-Config([bool]$withPolicy) {
    $lsx = Join-Path $base 'config-fixture.lsx'
    [IO.File]::WriteAllText($lsx, (ConfigLsx $withPolicy))
    & $divine -g bg3 -a convert-resource -s $lsx -d "$profile\config.lsf" | Out-Null
}
function Read-Config {
    $lsx = Join-Path $base 'config-read.lsx'
    if (Test-Path -LiteralPath $lsx) { Remove-Item -LiteralPath $lsx }
    & $divine -g bg3 -a convert-resource -s "$profile\config.lsf" -d $lsx | Out-Null
    if (Test-Path -LiteralPath $lsx) { [xml](Get-Content -LiteralPath $lsx -Raw -Encoding UTF8) } else { $null }
}
function Config-Value([xml]$doc, [string]$key) {
    if (-not $doc) { return $null }
    $node = $doc.SelectSingleNode("//node[@id='ConfigEntry'][attribute[@id='MapKey'][@value='$key']]/attribute[@id='Value']")
    if ($node) { $node.value } else { $null }
}
Write-Config $true
$vdf = "`"UserLocalConfigStore`"`n{`n`t`"Software`"`n`t{`n`t`t`"Valve`"`n`t`t{`n`t`t`t`"Steam`"`n`t`t`t{`n`t`t`t`t`"apps`"`n`t`t`t`t{`n`t`t`t`t`t`"1086940`"`n`t`t`t`t`t{`n`t`t`t`t`t`t`"LastPlayed`"`t`t`"1`"`n`t`t`t`t`t}`n`t`t`t`t}`n`t`t`t}`n`t`t}`n`t}`n}`n"
[IO.File]::WriteAllText("$steam\userdata\123\config\localconfig.vdf", $vdf)
# Windows crash-dump keys go under HKCU here instead of HKLM.
$werKey = 'Software\BG3AccessSetupTest\LocalDumps'
if (Test-Path "HKCU:\$werKey") { Remove-Item "HKCU:\$werKey" -Recurse -Force }
New-Item -Path "HKCU:\$werKey" -Force | Out-Null
$common = @("/game:$G", "/appdata:$app", "/steam:$steam", "/wer:$werKey")

Write-Host 'never started (no profile):'
$log = Invoke-Setup (@('/auto', "/source:$Zip", "/game:$G", "/appdata:$T\empty", "/steam:$steam"))
Check (($log | Select-String 'ни разу не запускалась|never been started').Count -eq 1) 'says once that the game must be started first'
Check (-not (Test-Path "$G\bin\BG3ScriptExtender.dll")) 'changes nothing'

Write-Host 'install:'
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
$record = Read-Text "$app\Script Extender\A11y\install.txt"
Check (Test-Path "$G\bin\BG3ScriptExtender.dll") 'Script Extender in bin'
Check ((Get-FileHash "$G\bin\DWrite.dll").Hash -eq '69352751162BF7E2ADCD6F8BA2EED38AB4A150A605926D2CC44EB650E188EC31') 'the proven loader in bin'
Check ((Read-Text "$G\bin\DWrite.dll.before-bg3access").Trim() -eq 'foreign loader') 'the foreign loader backed up'
$cfg = Read-Text "$G\bin\ScriptExtenderUpdaterConfig.json" | ConvertFrom-Json
Check ($cfg.DebugLoadSE -eq $true -and $cfg.DisableUpdates -eq $true -and $cfg.TargetVersion -eq '1.2.3') 'DebugLoadSE and DisableUpdates set, other options kept'
$se = Read-Text "$G\bin\ScriptExtenderSettings.json" | ConvertFrom-Json
Check ($se.DeveloperMode -eq $true -and $se.LogRuntime -eq $true -and $null -eq $se.EnableLogging) 'DeveloperMode and the runtime log set, the Osiris log left alone'
$wer = Get-ItemProperty "HKCU:\$werKey\bg3_dx11.exe" -ErrorAction SilentlyContinue
Check ($wer -and $wer.CustomDumpFlags -eq 0x141 -and $wer.DumpType -eq 0 -and (Get-Item "HKCU:\$werKey\bg3_dx11.exe").GetValue('DumpFolder', $null, 'DoNotExpandEnvironmentNames') -eq '%LOCALAPPDATA%\CrashDumps' -and (Test-Path "HKCU:\$werKey\bg3.exe")) 'Windows crash dumps on for both exes'
Check (-not (Test-Path "$G\Data\Mods\GustavX")) 'old graft removed'
Check ((Select-String -LiteralPath "$profile\modsettings.lsx" -Pattern 'value="BG3Access"').Count -eq 2) 'mod switched on once'
Check ([bool]([xml](Read-Text "$profile\modsettings.lsx"))) 'modsettings.lsx still parses'
Check (Test-Path "$app\Mods\BG3Access.pak") 'pak in Mods'
Check (Test-Path "$app\Script Extender\A11y\a11y-world.lua") 'loose Lua installed'
Check (Test-Path "$app\Script Extender\A11y\audio\world\compass_north.wav") 'sounds installed'
$keys = Read-Text "$profile\inputconfig_p1.json"
Check ($keys -match '"ToggleMap": \[ "ctrl\+key:m" \]' -and $keys -match '"UICopy": \[ "ctrl\+key:c" \]' -and $keys -match '"CameraCenter": \[ "key:home" \]') 'keys moved to Ctrl from the game defaults, others untouched'
Check ($null -ne ($keys | ConvertFrom-Json)) 'inputconfig_p1.json parses'
Check ($keys -match '"UIAccept": \[ "key:kp_enter", "key:return", "c:a" \]' -and $keys -match '"ToggleInfo": \[[^\]]*"c:dpad_Down"') 'the pad defaults kept beside the keyboard ones'
Check ((Read-Text "$steam\userdata\123\config\localconfig.vdf") -match '"LaunchOptions"\s+"--skip-launcher"') 'Steam launch option --skip-launcher'
Check ($record -match 'wer=bg3.exe' -and $record -match 'wer=bg3_dx11.exe' -and $record -match 'json=ScriptExtenderSettings.json\|LogRuntime\|\*') 'record holds the crash dumps and the log options'
Check ($record -match 'steamlaunch=123\|' -and $record -match 'keysfile=created' -and $record -match 'json=ScriptExtenderUpdaterConfig.json\|DebugLoadSE\|false') 'record holds what to undo'
$doc = Read-Config
Check ((Config-Value $doc 'WasLarianModPolicyAccepted') -eq '1' -and (Config-Value $doc 'MusicVolume') -eq '50' -and (Config-Value $doc 'ShowFirstTimeSetup') -eq '0') "Larian's mod policy accepted in place, other settings kept"
Check ((Config-Value $doc 'DisableEdgePanning') -eq '1' -and $record -match 'edgepan=0') 'edge panning switched off, the record says what it was'
Check ((Test-Path "$profile\config.lsf.before-bg3access") -and $record -match 'modpolicy=accepted') 'config.lsf backed up, the record says so'

Write-Host 'log bundle:'
# Five game sessions, an hour apart; a crash in the oldest. The bundle must take the session of
# the crash and the three newest, each with the mod's session logs that started in it, and
# nothing of the second; of the Script Extender's logs only the runtime log, not the Osiris trace.
$now = [DateTime]::UtcNow
$seLogs = Join-Path $app 'Script Extender Logs'
$a11y = Join-Path $app 'Script Extender\A11y'
New-Item -ItemType Directory -Force $seLogs | Out-Null
function Fake([string]$path, [DateTime]$created, [string]$text = 'x') {
    [IO.File]::WriteAllText($path, $text)
    $i = Get-Item -LiteralPath $path
    $i.CreationTimeUtc = $created
    $i.LastWriteTimeUtc = $created.AddMinutes(20)
}
$starts = @($now.AddHours(-4), $now.AddHours(-3), $now.AddHours(-2), $now.AddHours(-1), $now.AddMinutes(-10))
for ($k = 0; $k -lt 5; $k++) {
    $s = $starts[$k]
    Fake "$seLogs\Extender Runtime $($s.ToString('yyyy-MM-dd HH-mm-ss')).log" $s
    Fake "$seLogs\Osiris Runtime $($s.AddSeconds(30).ToString('yyyy-MM-dd HH-mm-ss')).log" $s.AddSeconds(30)
    Fake ("$a11y\log-{0:000}-log-1.txt" -f ($k + 1)) $s.AddMinutes(1)
}
Fake "$G\bin\CrashDump - crash.dmp" $starts[0].AddMinutes(4)
(Get-Item -LiteralPath "$G\bin\CrashDump - crash.dmp").LastWriteTimeUtc = $starts[0].AddMinutes(5)
Fake "$a11y\rooms-WLD_Test.json" $starts[0] '{}'
$out = Join-Path $T 'bundle'
New-Item -ItemType Directory -Force $out, "$T\temp", "$T\local" | Out-Null
# The bundle also looks in %TEMP% and %LOCALAPPDATA%\CrashDumps: the sandbox's, not this machine's.
$keepTemp = $env:TEMP; $keepLocal = $env:LOCALAPPDATA
$env:TEMP = "$T\temp"; $env:LOCALAPPDATA = "$T\local"
try { $p = Start-Process -FilePath $exe -ArgumentList ((@('/auto', "/collectto:$out") + $common) | ForEach-Object { '"' + $_ + '"' }) -Wait -PassThru }
finally { $env:TEMP = $keepTemp; $env:LOCALAPPDATA = $keepLocal }
$bundleZip = Get-ChildItem -LiteralPath $out -Filter 'BG3Access-logs-*.zip' | Select-Object -First 1
Check ($p.ExitCode -eq 0 -and $bundleZip) 'one zip in the folder asked for'
if ($bundleZip) {
    Expand-Archive -LiteralPath $bundleZip.FullName -DestinationPath "$out\x"
    $names = @(Get-ChildItem -LiteralPath "$out\x" | ForEach-Object Name)
    $want = @(0, 2, 3, 4 | ForEach-Object { "se-Extender Runtime $($starts[$_].ToString('yyyy-MM-dd HH-mm-ss')).log" })
    Check (@($want | Where-Object { $names -contains $_ }).Count -eq 4 -and @($names -like 'se-*').Count -eq 4) 'the runtime logs of the crash session and the three newest, no other, no Osiris trace'
    Check (@('001', '003', '004', '005' | Where-Object { $names -contains "mod-log-$_-log-1.txt" }).Count -eq 4 -and $names -notcontains 'mod-log-002-log-1.txt') "the mod's session logs of those sessions"
    Check ($names -contains 'dump-CrashDump - crash.dmp' -and $names -contains 'mod-install.txt' -and $names -notcontains 'mod-rooms-WLD_Test.json' -and @($names -like '*.lua').Count -eq 0) 'the dump and the mod state; no map data, no Lua'
    Check ($names -contains 'system-info.txt' -and $names -contains 'diagnostic.txt' -and $names -contains 'game-modsettings.lsx' -and $names -contains 'game-bin-ScriptExtenderSettings.json' -and $names -contains 'setup-this-run.log') 'system info, the diagnostic, the settings and the setup log'
    $info = Read-Text "$out\x\system-info.txt"
    Check ($info -match 'crashed: dump-CrashDump - crash\.dmp' -and $info -match 'rooms-WLD_Test.json \(1 KB\): map data' -and $info -match 'LogRuntime true') 'system-info pairs the crash and names what was left out'
    Check ($info -match "Larian's mod policy: accepted") 'system-info says the mod policy is accepted'
}
Remove-Item -LiteralPath "$G\bin\CrashDump - crash.dmp", $seLogs -Recurse -Force

Write-Host 'Trials of Tav set:'
# Small paks made with LSLib, each holding only a meta.lsx with the set's UUIDs, packed as
# Nexus names its downloads. Trials names Advanced Tabletop Spells in its Dependencies first,
# so the module's own Folder must come from ModuleInfo. Missing: Expansion, Level 9 Hotbar
# Slots and Spells of Exandria (optional). An older Advanced Tabletop Spells is already in Mods
# under another name; a decoy archive with a set id in its name holds a pak of another mod.
function Fake-Pak([string]$folder, [string]$name, [string]$uuid, [string]$version, [string]$pak, [string]$dep = '') {
    $src = Join-Path $base "pak-src\$folder-$version"
    if (Test-Path -LiteralPath $src) { Remove-Item -LiteralPath $src -Recurse -Force }
    New-Item -ItemType Directory -Force "$src\Mods\$folder" | Out-Null
    $deps = if ($dep) { "<node id=`"Dependencies`"><children><node id=`"ModuleShortDesc`"><attribute id=`"Folder`" type=`"LSString`" value=`"$dep`"/><attribute id=`"UUID`" type=`"FixedString`" value=`"fa49db03-caa7-49c8-7c76-e6c38b60267a`"/></node></children></node>" } else { '' }
    $meta = "<?xml version=`"1.0`" encoding=`"UTF-8`"?><save><version major=`"4`" minor=`"0`" revision=`"9`" build=`"331`"/><region id=`"Config`"><node id=`"root`"><children>$deps" +
            "<node id=`"ModuleInfo`"><attribute id=`"Folder`" type=`"LSString`" value=`"$folder`"/><attribute id=`"MD5`" type=`"LSString`" value=`"`"/><attribute id=`"Name`" type=`"LSString`" value=`"$name`"/>" +
            "<attribute id=`"PublishHandle`" type=`"uint64`" value=`"0`"/><attribute id=`"UUID`" type=`"FixedString`" value=`"$uuid`"/><attribute id=`"Version64`" type=`"int64`" value=`"$version`"/>" +
            "<children><node id=`"PublishVersion`"><attribute id=`"Version64`" type=`"int64`" value=`"1`"/></node></children></node></children></node></region></save>"
    [IO.File]::WriteAllText("$src\Mods\$folder\meta.lsx", $meta)
    New-Item -ItemType Directory -Force (Split-Path $pak) | Out-Null
    & $divine -g bg3 -a create-package -c lz4 -s $src -d $pak | Out-Null
    if (-not (Test-Path -LiteralPath $pak)) { throw "Divine made no $pak" }
}
$dl = Join-Path $T 'downloads'; $desk = Join-Path $T 'trials-desktop'; $packs = Join-Path $base 'packs'
New-Item -ItemType Directory -Force $dl, $desk, $packs | Out-Null
$attsFolder = 'AdvancedTTSpells_fa49db03-caa7-49c8-7c76-e6c38b60267a'
Fake-Pak $attsFolder 'AdvancedTTSpells' 'fa49db03-caa7-49c8-7c76-e6c38b60267a' '36169553834672130' "$packs\atts\$attsFolder.pak"
Fake-Pak $attsFolder 'AdvancedTTSpells' 'fa49db03-caa7-49c8-7c76-e6c38b60267a' '36169553834672000' "$app\Mods\ATTS-old.pak"
Fake-Pak 'CombatMod' 'Trials of Tav - Reloaded' 'e6f0c417-36f9-42d6-9617-fd7fe2efd626' '72479817240412161' "$packs\trials\CombatMod.pak" $attsFolder
Fake-Pak 'BG3MCM' 'Mod Configuration Menu' '755a8a72-407f-4f0d-9a33-274ac0f0b53d' '42080509018243072' "$packs\mcm\Mod Configuration Menu.pak"
Fake-Pak 'SomethingElse' 'Something Else' '11111111-2222-3333-4444-555555555555' '1' "$packs\decoy\SomethingElse.pak"
$tar = "$env:SystemRoot\System32\tar.exe"
& $tar -a -c -f "$dl\TrialsOfTavReloaded.zip 14430 2.3.5.1 2026-11-20T21-17Z D2O3Y0r56.zip" -C "$packs\trials" CombatMod.pak
& $tar --format 7zip -c -f "$dl\AdvancedTTSpells.7z 14429 1.1.9.2 2026-08-08T18-35Z 8VjzXu9bt.7z" -C "$packs\atts" "$attsFolder.pak"
New-Item -ItemType Directory -Force "$dl\BG3\Menus" | Out-Null  # a mod in a subfolder of its own
& $tar -a -c -f "$dl\BG3\Menus\Mod Configuration Menu-9162-1-43-0-1732100000.zip" -C "$packs\mcm" "Mod Configuration Menu.pak"
& $tar -a -c -f "$dl\Decoy 14430 extras.zip" -C "$packs\decoy" SomethingElse.pak
& $tar --format 7zip -c -f "$dl\SpellsOfExandria.7z 18441 1.0.3.1 2026-08-08T18-37Z aIb8venmw.7z" -C "$packs\decoy" SomethingElse.pak

# Windows 10 with neither 7-Zip nor WinRAR: its tar.exe reads zip but no 7z (a tester's two
# 7z, 2026-12-14). Played with /archivers: (no archive program but tar for zip), in English
# (this script stays ASCII for Windows PowerShell). The older
# Advanced Tabletop Spells waits outside Mods meanwhile, so the mod counts as missing.
Move-Item -LiteralPath "$app\Mods\ATTS-old.pak" "$T\ATTS-old.pak"
[IO.File]::WriteAllText("$dl\TrialsOfTavReloaded 14430 broken.zip", 'not an archive')  # what tar says goes to the log
$log = Invoke-Setup (@('/auto', '/trials', "/downloads:$dl", "/desktop:$desk", '/archivers:', '/en') + $common)
$text = $log -join "`n"
$mods = @(Get-ChildItem -LiteralPath "$app\Mods" -File | ForEach-Object Name)
Check ($mods -contains 'CombatMod.pak' -and $mods -notcontains "$attsFolder.pak") 'no archiver: the zip unpacked by tar, the 7z not'
Check ($text -match '(?s)Could not unpack:\s*- AdvancedTTSpells\.7z[^\n]*\s*- SpellsOfExandria\.7z' -and $text -match 'install 7-Zip') 'no archiver: both 7z named, 7-Zip or unpacking by hand advised'
Check ($text -match 'trials: could not unpack [^\n]*AdvancedTTSpells\.7z[^\n]*: no program here unpacks it') 'no archiver: the log says why'
Check ($text -match 'tar\.exe said: \S' -and $text -match 'trials: could not unpack [^\n]*broken\.zip: tar\.exe exit 1 \(') 'a broken zip: what tar said is in the log'
Remove-Item -LiteralPath "$dl\TrialsOfTavReloaded 14430 broken.zip"
# The player unpacks the 7z by hand into a folder of its own inside the chosen folder.
New-Item -ItemType Directory -Force "$dl\unpacked\ATTS" | Out-Null
Copy-Item -LiteralPath "$packs\atts\$attsFolder.pak" "$dl\unpacked\ATTS\"
$log = Invoke-Setup (@('/auto', '/trials', "/downloads:$dl", "/desktop:$desk", '/archivers:', '/en') + $common)
$mods = @(Get-ChildItem -LiteralPath "$app\Mods" -File | ForEach-Object Name)
Check ($mods -contains "$attsFolder.pak" -and ($log -join "`n") -match 'trials: copied [^\n]* from [^\n]*unpacked\\ATTS') 'an unpacked pak in a subfolder is taken'
$text = $log -join "`n"
Check ($text -match '(?s)Could not unpack:\s*- SpellsOfExandria\.7z' -and $text -notmatch '- AdvancedTTSpells\.7z') 'the mod found unpacked: its 7z no longer named, the missing one still is'
# Back to the start for the run with 7-Zip: the unpacked copy and its pak in Mods gone, the
# older one back in Mods, no shortcuts.
Remove-Item -LiteralPath "$dl\unpacked" -Recurse -Force
Remove-Item -LiteralPath "$app\Mods\$attsFolder.pak", "$app\Mods\CombatMod.pak" -Force
Move-Item -LiteralPath "$T\ATTS-old.pak" "$app\Mods\ATTS-old.pak"
Remove-Item -Path "$desk\*.lnk" -Force  # the English run's shortcuts

# 7-Zip unpacks the 7z when it is here (it is on the machine that builds releases); else the
# old way, every program the installer finds.
$archivers = if (Test-Path "$env:ProgramFiles\7-Zip\7z.exe") { '/archivers:7zip' } else { Write-Host '  (no 7-Zip here: its route is not tested)'; '/archivers:*' }
$trialsArgs = @('/auto', '/trials', "/downloads:$dl", "/desktop:$desk", $archivers) + $common
$log = Invoke-Setup $trialsArgs
if ($archivers -eq '/archivers:7zip') { Check (($log | Select-String '^7z\.exe exit 0').Count -ge 1) '7-Zip unpacked the 7z' }
$mods = @(Get-ChildItem -LiteralPath "$app\Mods" -File | ForEach-Object Name)
Check ($mods -contains 'CombatMod.pak' -and $mods -contains "$attsFolder.pak" -and $mods -contains 'Mod Configuration Menu.pak' -and $mods -notcontains 'SomethingElse.pak') 'the set paks copied into Mods (zip and 7z), the decoy left out'
Check ($mods -contains 'ATTS-old.pak.old' -and $mods -notcontains 'ATTS-old.pak') 'the older Advanced Tabletop Spells set aside'
Check ((Read-Text "$app\Script Extender\A11y\trials-folder.txt").Trim() -eq $dl) 'the archives folder remembered for the next run'
function Mod-Order { @(([xml](Read-Text "$profile\modsettings.lsx")).SelectNodes("//node[@id='Mods']/children/node[@id='ModuleShortDesc']/attribute[@id='Folder']") | ForEach-Object { $_.value }) }
$order = Mod-Order
Check (($order -join ',') -eq "GustavX,BG3Access,BG3MCM,$attsFolder,CombatMod") 'switched on in load order after BG3Access, own folders from ModuleInfo'
Check ((Read-Text "$profile\modsettings.lsx") -match 'value="72479817240412161"') "Trials' own Version64, not its PublishVersion"
$links = @(Get-ChildItem -LiteralPath $desk -Filter '*.lnk')
$setExe = "$app\Script Extender\A11y\BG3Access-ModSet.exe"
Check ($links.Count -eq 2 -and (Test-Path -LiteralPath $setExe)) 'two shortcuts and the switch they run'
$shell = New-Object -ComObject WScript.Shell
$targets = @($links | ForEach-Object { $s = $shell.CreateShortcut($_.FullName); "$($s.TargetPath)|$($s.Arguments)" })
Check (@($targets | Where-Object { $_ -like "$setExe|/modset:on*" }).Count -eq 1 -and @($targets | Where-Object { $_ -like "$setExe|/modset:off*" }).Count -eq 1) 'one shortcut on, one off'
$record = Read-Text "$app\Script Extender\A11y\install.txt"
Check (@($links | Where-Object { $record.Contains("shortcut=$($_.FullName)") }).Count -eq 2) 'the record holds both shortcuts'
Check (($log -join "`n") -match '(?s)choose: [^\[]*\[301\]') 'optional mods missing: offered to go on without them'
$sw = Start-Process -FilePath $setExe -ArgumentList '/auto', '/modset:off', "`"/appdata:$app`"" -Wait -PassThru
Check ($sw.ExitCode -eq 0 -and ((Mod-Order) -join ',') -eq 'GustavX,BG3Access') 'the off switch leaves BG3Access and the rest'
$sw = Start-Process -FilePath $setExe -ArgumentList '/auto', '/modset:on', "`"/appdata:$app`"" -Wait -PassThru
Check ($sw.ExitCode -eq 0 -and ((Mod-Order) -join ',') -eq "GustavX,BG3Access,BG3MCM,$attsFolder,CombatMod") 'the on switch puts the set back in order'
Move-Item -LiteralPath "$app\Mods\CombatMod.pak" "$T\CombatMod.pak"
$sw = Start-Process -FilePath $setExe -ArgumentList '/auto', '/modset:on', "`"/appdata:$app`"" -Wait -PassThru
Check ($sw.ExitCode -eq 2 -and ((Mod-Order) -join ',') -eq "GustavX,BG3Access,BG3MCM,$attsFolder,CombatMod") 'without Trials in Mods the on switch refuses and changes nothing'
Move-Item -LiteralPath "$T\CombatMod.pak" "$app\Mods\CombatMod.pak"
Check ([bool]([xml](Read-Text "$profile\modsettings.lsx"))) 'modsettings.lsx still parses'

Write-Host 'update (reinstall):'
# A key file an earlier installer made from the keyboard defaults alone: the update gives it the pad back.
[IO.File]::WriteAllText("$profile\inputconfig_p1.json", ($keys -replace ',? "c:[^"]*"', ''))
[IO.File]::WriteAllText("$app\Script Extender\A11y\seen.json", '{}')
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
Check (($log | Select-String '^answer: 201').Count -eq 1) 'offers update or reinstall'
$keys = Read-Text "$profile\inputconfig_p1.json"
Check ($keys -match '"UIAccept": \[ "key:kp_enter", "key:return", "c:a" \]' -and $keys -match '"ToggleMap": \[ "ctrl\+key:m" \]' -and $null -ne ($keys | ConvertFrom-Json)) 'a key file without the pad gets it back, Ctrl moves kept'
Check ((Select-String -LiteralPath "$profile\modsettings.lsx" -Pattern 'value="BG3Access"').Count -eq 2) 'still one entry'
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'DebugLoadSE\|false') 'remembers the original value'
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'wer=bg3_dx11.exe') 'the crash dumps stay recorded as ours'
Check ((Read-Text "$G\bin\DWrite.dll.before-bg3access").Trim() -eq 'foreign loader') 'backup not overwritten'
$record = Read-Text "$app\Script Extender\A11y\install.txt"
Check (@($links | Where-Object { $record.Contains("shortcut=$($_.FullName)") }).Count -eq 2 -and (Test-Path -LiteralPath $setExe)) 'the Trials shortcuts stay recorded, the switch stays'
Check (((Mod-Order) -join ',') -eq "GustavX,BG3Access,BG3MCM,$attsFolder,CombatMod") 'the update leaves the set as it was'
Check (($log | Select-String '^mod policy: already accepted').Count -eq 1 -and (Read-Text "$app\Script Extender\A11y\install.txt") -match 'modpolicy=accepted') 'the accepted policy is not asked again and stays recorded'

Write-Host 'remove:'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)
Check ((Read-Text "$G\bin\DWrite.dll").Trim() -eq 'foreign loader') 'foreign loader restored'
Check (-not (Test-Path "$G\bin\BG3ScriptExtender.dll") -and -not (Test-Path "$G\bin\prism.dll")) 'our dlls removed'
$cfg = Read-Text "$G\bin\ScriptExtenderUpdaterConfig.json" | ConvertFrom-Json
Check ($cfg.DebugLoadSE -eq $false -and $null -eq $cfg.DisableUpdates -and $cfg.TargetVersion -eq '1.2.3') 'options as before'
Check (-not (Test-Path "$G\bin\ScriptExtenderSettings.json")) 'settings file we made is gone'
Check (@(Get-ChildItem -LiteralPath $desk -Filter '*.lnk').Count -eq 0 -and -not (Test-Path -LiteralPath $setExe) -and -not (Test-Path "$app\Script Extender\A11y\trials-folder.txt")) 'the Trials shortcuts, their switch and the remembered folder are gone'
Check ((Test-Path "$app\Mods\CombatMod.pak") -and ((Mod-Order) -join ',') -eq "GustavX,BG3MCM,$attsFolder,CombatMod") "the Trials mods stay: they are the player's"
Check (-not (Test-Path "HKCU:\$werKey\bg3.exe") -and -not (Test-Path "HKCU:\$werKey\bg3_dx11.exe")) 'crash dumps off again'

Write-Host "crash dumps the player set up are left alone:"
New-Item -Path "HKCU:\$werKey\bg3_dx11.exe" -Force | Out-Null
New-ItemProperty -Path "HKCU:\$werKey\bg3_dx11.exe" -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
$record = Read-Text "$app\Script Extender\A11y\install.txt"
Check ($record -match 'wer=bg3.exe' -and $record -notmatch 'wer=bg3_dx11.exe' -and (Get-ItemProperty "HKCU:\$werKey\bg3_dx11.exe").DumpType -eq 2) 'only the missing one is made and recorded'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)
Check ((Test-Path "HKCU:\$werKey\bg3_dx11.exe") -and -not (Test-Path "HKCU:\$werKey\bg3.exe")) "the player's key stays on removal"
Remove-Item "HKCU:\$werKey\bg3_dx11.exe" -Recurse -Force
Check (@(Get-ChildItem "$G\bin" -Filter '*.before-bg3access').Count -eq 0) 'no backups left in bin'
Check ((Select-String -LiteralPath "$profile\modsettings.lsx" -Pattern 'BG3Access').Count -eq 0 -and [bool]([xml](Read-Text "$profile\modsettings.lsx"))) 'mod entry removed, file parses'
Check (-not (Test-Path "$app\Mods\BG3Access.pak") -and -not (Test-Path "$app\Script Extender\A11y\a11y-world.lua") -and -not (Test-Path "$app\Script Extender\A11y\audio")) 'mod files removed'
Check (Test-Path "$app\Script Extender\A11y\seen.json") 'the mod notes kept'
$keys = Read-Text "$profile\inputconfig_p1.json"
Check ($keys -match '"ToggleMap": \[ "key:m" \]' -and $keys -match '"UICopy": \[ "ctrl\+key:c" \]') 'keys back'
Check ((Config-Value (Read-Config) 'WasLarianModPolicyAccepted') -eq '1' -and -not (Test-Path "$profile\config.lsf.before-bg3access")) "Larian's mod policy stays accepted, its backup is gone"
Check ((Config-Value (Read-Config) 'DisableEdgePanning') -eq '0') 'edge panning back on after removal'

Write-Host 'a config without the policy entry:'
Write-Config $false
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
$doc = Read-Config
Check ((Config-Value $doc 'WasLarianModPolicyAccepted') -eq '1' -and (Config-Value $doc 'MusicVolume') -eq '50' -and @($doc.SelectNodes("//node[@id='ConfigEntry']")).Count -eq 4 -and (Config-Value $doc 'DisableEdgePanning') -eq '1') 'the policy and edge-panning entries are added, the file still reads'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)
Remove-Item "$profile\config.lsf"
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
Check (($log | Select-String '^mod policy: no .*first start not finished').Count -eq 1 -and -not (Test-Path "$profile\config.lsf")) 'no config.lsf: noted in the log, none is made'
Check (-not ($log -match 'mod policy: FAILED')) 'no config.lsf: nothing fails'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)
# The log bundle of a profile without config.lsf says the first start was never finished.
$bundle = Join-Path $T 'bundle-policy'
New-Item -ItemType Directory -Force $bundle | Out-Null
$keepTemp = $env:TEMP; $keepLocal = $env:LOCALAPPDATA
$env:TEMP = "$T\temp"; $env:LOCALAPPDATA = "$T\local"
try { Start-Process -FilePath $exe -ArgumentList ((@('/auto', "/collectto:$bundle") + $common) | ForEach-Object { '"' + $_ + '"' }) -Wait | Out-Null }
finally { $env:TEMP = $keepTemp; $env:LOCALAPPDATA = $keepLocal }
$bundleZip = Get-ChildItem -LiteralPath $bundle -Filter 'BG3Access-logs-*.zip' | Select-Object -First 1
if ($bundleZip) { Expand-Archive -LiteralPath $bundleZip.FullName -DestinationPath "$bundle\x" }
Check ((Read-Text "$bundle\x\system-info.txt") -match "Larian's mod policy: no config.lsf: the first start was never finished") 'the log bundle says when there is no config.lsf'
Write-Config $true

Write-Host 'same loader already there, a key the player moved:'
Copy-Item -LiteralPath (Join-Path $GameDir 'bin\DWrite.dll') "$G\bin\DWrite.dll" -Force
Remove-Item "$G\bin\ScriptExtenderUpdaterConfig.json"
[IO.File]::WriteAllText("$profile\inputconfig_p1.json", $keys.Replace('"ToggleMap": [ "key:m" ]', '"ToggleMap": [ "key:f12" ]'))
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $common)
$keys = Read-Text "$profile\inputconfig_p1.json"
Check ($keys -match '"ToggleMap": \[ "key:f12" \]' -and $keys -match '"ToggleSneak": \[ "ctrl\+key:c"[,\s]') "the player's own key left alone"
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'DWrite.dll\|[0-9a-f]+\|keep') 'same loader marked to stay'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)
Check ((Get-FileHash "$G\bin\DWrite.dll").Hash -eq '69352751162BF7E2ADCD6F8BA2EED38AB4A150A605926D2CC44EB650E188EC31') 'the loader that was there stays'
Check (-not (Test-Path "$G\bin\ScriptExtenderUpdaterConfig.json")) 'config we made is gone'

Check (-not (Test-Path "$T\desktop")) 'a Steam copy gets no desktop shortcut'

Write-Host 'a copy outside Steam (GOG): a shortcut without the launcher:'
$gog = Join-Path $T 'gog\Baldurs Gate 3'
New-Item -ItemType Directory -Force "$gog\bin", "$gog\Data", "$gog\Launcher", "$T\desktop" | Out-Null
Copy-Item -LiteralPath "$G\bin\bg3_dx11.exe" "$gog\bin\"
Copy-Item -LiteralPath "$G\Data\Engine.pak" "$gog\Data\"
Set-Content -LiteralPath "$gog\Launcher\LariLauncher.exe" -Value '' -Encoding ASCII
$gogArgs = @("/game:$gog", "/appdata:$app", "/steam:$steam", "/desktop:$T\desktop", "/wer:$werKey")
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $gogArgs)
$lnk = "$T\desktop\Baldur's Gate 3 (BG3 Access).lnk"
$sc = if (Test-Path -LiteralPath $lnk) { (New-Object -ComObject WScript.Shell).CreateShortcut($lnk) } else { $null }
Check ($sc -and $sc.TargetPath -eq "$gog\Launcher\LariLauncher.exe" -and $sc.Arguments -eq '--skip-launcher' -and $sc.WorkingDirectory -eq "$gog\Launcher") 'the shortcut runs the launcher with --skip-launcher'
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'shortcut=.*BG3 Access\)\.lnk') 'record holds the shortcut'
$log = Invoke-Setup (@('/auto', "/source:$Zip") + $gogArgs)
Check ((Test-Path -LiteralPath $lnk) -and ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'shortcut=')) 'an update keeps the shortcut and its record'
$log = Invoke-Setup (@('/auto', '/uninstall') + $gogArgs)
Check (-not (Test-Path -LiteralPath $lnk)) 'removal takes the shortcut away'

Write-Host 'self-update: an older installer finds a newer one in the release:'
# The installer under test plays the newer one; the same source calling itself 1.0 the older.
$oldDir = Join-Path $base 'old'
New-Item -ItemType Directory -Force $oldDir | Out-Null
$oldCpp = Join-Path $oldDir 'setup.cpp'
[IO.File]::WriteAllText($oldCpp, ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'setup.cpp')) -replace 'kSetupVersion\[\] = L"[0-9.]+"', 'kSetupVersion[] = L"1.0"'))
$newVersion = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
# A release folder (named as a downloaded one is) with setup.txt naming the newer installer.
$rel = Join-Path $base "release\BG3Access-0.0.1"
if (Test-Path -LiteralPath $rel) { Remove-Item -LiteralPath $rel -Recurse -Force }
New-Item -ItemType Directory -Force $rel | Out-Null
& "$env:SystemRoot\System32\tar.exe" -x -f $Zip -C $rel
function Write-SetupTxt([string]$sha) {
    [IO.File]::WriteAllText("$rel\setup.txt", "version=$newVersion`r`nsha256=$sha`r`nsize=$((Get-Item -LiteralPath $exe).Length)`r`n")
}
function Invoke-Old {
    # The old installer hands over to the new one and exits; wait for whichever runs from its file.
    $p = Start-Process -FilePath $oldExe -ArgumentList ((@('/auto', "/source:$rel", "/setupsource:$exe") + $common) | ForEach-Object { '"' + $_ + '"' }) -Wait -PassThru
    for ($i = 0; $i -lt 240 -and @(Get-Process | Where-Object { $_.Path -eq $oldExe }).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 500
    return Get-Content -LiteralPath (Join-Path $env:TEMP 'BG3Access-setup.log') -Encoding UTF8
}
$oldExe = Join-Path $oldDir 'BG3Access-Setup.exe'

& (Join-Path $PSScriptRoot 'build-setup.ps1') -OutExe $oldExe -AsInvoker -Source $oldCpp | Out-Null
Write-SetupTxt ('0' * 64)
$log = Invoke-Old
Check (($log | Select-String '^self-update FAILED: sha256').Count -eq 1 -and (Get-Item -LiteralPath $oldExe).VersionInfo.FileVersion -eq '1.0') 'a wrong hash: not updated, the old one stays'
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match 'setup=1.0') '...and it installs by itself'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)

Write-SetupTxt ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant())
$log = Invoke-Old
Check ((Get-Item -LiteralPath $oldExe).VersionInfo.FileVersion -eq $newVersion -and -not (Test-Path -LiteralPath "$oldExe.old")) 'the file started is now the new installer, the old one gone'
Check (($log | Select-Object -First 1) -match "updated from 1.0" -and ($log | Select-String '^tell: .* 1\.0 \S+ [0-9.]+\.').Count -eq 1) 'the new one ran on and says it updated'  # "from version 1.0 to 1.4." in the Windows language
Check ((Read-Text "$app\Script Extender\A11y\install.txt") -match "setup=$([regex]::Escape($newVersion))" -and (Read-Text "$app\Script Extender\A11y\install.txt") -match 'version=0.0.1') 'the new one installed the release the old one had'
$log = Invoke-Old
Check (($log | Select-String '^self-update: installer .* is current').Count -eq 1) 'a current installer does not update again'
$log = Invoke-Setup (@('/auto', '/uninstall') + $common)

Remove-Item "HKCU:\Software\BG3AccessSetupTest" -Recurse -Force -ErrorAction SilentlyContinue
if ($failures) { throw "$failures check(s) failed" }
Write-Host 'all checks passed'
