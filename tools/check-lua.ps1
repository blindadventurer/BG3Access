<#
.SYNOPSIS
    Parses every Lua file in the layer and names the ones that will not compile.

.DESCRIPTION
    A module that does not compile is not a loud failure here, and that is the reason this
    exists. `fromLoose` in BootstrapClient.lua prints one warning and falls back to the packed
    copy, so the game keeps running on the *old* code: the layer still speaks, the edit simply
    never took, and nothing that can be heard from inside the game says so. Pushing a broken
    module and then testing the previous one costs a whole session before anybody suspects the
    file rather than the change.

    So: parse before pushing. This is a syntax check and nothing more - it says a file compiles,
    not that it behaves.

    There is no lua or luac binary on a normal Windows box and it is easy to conclude there is
    no way to check Lua at all. There is: the `luaparser` Python package, through the Windows
    launcher `py -3`. If it is missing, this says how to install it and stops.

    Files are read as UTF-8, tolerating a byte-order mark - some editors add one, and the parser
    reports it as a syntax error on line 1 which sends you looking in the wrong place.

    Exit code is 1 if anything failed to parse, so it can gate a push.

.PARAMETER Path
    Files or folders to check. Defaults to lua\ and probes\.

.EXAMPLE
    powershell -File tools\check-lua.ps1

.EXAMPLE
    powershell -File tools\check-lua.ps1 -Path lua\a11y-pad.lua
#>
[CmdletBinding()]
param([string[]] $Path)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

if (-not $Path) {
    $Path = @((Join-Path $root "lua"), (Join-Path $root "probes"))
}

# `powershell -File check-lua.ps1 -Path a,b` hands the whole thing over as the single string
# "a,b" - -File does not parse arrays the way a normal call does. Splitting here is what makes
# the documented usage work from a plain command line, which is the only way these are run.
$Path = $Path | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" }

$files = @()
foreach ($p in $Path) {
    $full = $p
    if (-not [IO.Path]::IsPathRooted($full)) { $full = Join-Path $root $p }
    if (Test-Path $full -PathType Container) {
        $files += Get-ChildItem $full -Filter *.lua -Recurse | ForEach-Object { $_.FullName }
    } elseif (Test-Path $full) {
        $files += (Resolve-Path $full).Path
    } else {
        Write-Host "no such path: $p"
    }
}

if ($files.Count -eq 0) { Write-Host "nothing to check"; exit 0 }

# --- is the parser there ----------------------------------------------------------

$probe = & py -3 -c "import luaparser" 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "luaparser is not available, so nothing was checked."
    Write-Host ""
    Write-Host "  py -3 -m pip install luaparser"
    Write-Host ""
    Write-Host "It needs the Windows Python launcher: 'py -3', not 'python3', which is not on"
    Write-Host "PATH and answers with the Store's 'Python was not found' notice - which reads"
    Write-Host "like Python being absent when it is not."
    exit 2
}

# --- the parse --------------------------------------------------------------------
#
# Written out to a file rather than passed with -c: the source has to survive PowerShell's
# quoting and then the console's, and a here-string on disk survives both.

$py = @'
import sys
from luaparser import ast

bad = []
for path in sys.argv[1:]:
    try:
        with open(path, encoding="utf-8-sig") as fh:
            ast.parse(fh.read())
        print("ok   " + path)
    except Exception as err:
        bad.append(path)
        msg = str(err).strip()
        print("FAIL " + path)
        for line in msg.splitlines()[:12]:
            print("       " + line)
        # A mid-file error names its line and column. "None" means there was no token left to
        # blame, which is the parser's way of saying it ran out of file - so the line number
        # that would help is the one that opened whatever never closed, and it cannot know it.
        if msg.endswith("None"):
            print("       no token: the file ends inside something unclosed - an if, for,")
            print("       while, do, function or long string with no matching end.")

print("")
print("%d checked, %d failed" % (len(sys.argv) - 1, len(bad)))
sys.exit(1 if bad else 0)
'@

# Not in %TEMP%: Python puts the script's folder first on sys.path, and a stray types.py there
# (one sat in %TEMP% on 2026-11-30) replaced the standard module and crashed every check with an
# access violation. The script lives in the project's build folder, and -P keeps its folder off
# sys.path anyway (Python 3.11+).
$buildDir = Join-Path $root "build"
if (-not (Test-Path $buildDir)) { New-Item -ItemType Directory -Force -Path $buildDir | Out-Null }
$script = Join-Path $buildDir "bg3access-check-lua.py"
[IO.File]::WriteAllText($script, $py, (New-Object Text.UTF8Encoding($false)))

& py -3 -P $script $files
$code = $LASTEXITCODE

Remove-Item $script -Force -ErrorAction SilentlyContinue
exit $code
