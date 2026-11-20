[CmdletBinding()]
param([switch]$SetupOnly, [switch]$SkipSetup)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$seRoot = Join-Path $root 'external\bg3se'
$deps = Join-Path $seRoot 'External'
$buildRoot = Join-Path $root 'build\native'
. (Join-Path $PSScriptRoot 'native-env.ps1')

function Run([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE): $($Arguments -join ' ')" }
}
function Clone-Dependency([string]$Name, [string]$Url, [string]$Branch = '') {
    $destination = Join-Path $deps $Name
    if (Test-Path (Join-Path $destination '.git')) { return }
    $cloneArgs = @('clone', '--depth', '1')
    if ($Branch) { $cloneArgs += @('--branch', $Branch) }
    Run git ($cloneArgs + @($Url, $destination))
}
# Upstream pull-externals.bat pins some dependencies to a commit. An existing
# clone is moved to that commit, so a merged upstream bump is not silently missed.
function Pin-Dependency([string]$Name, [string]$Url, [string]$Commit) {
    $destination = Join-Path $deps $Name
    if (-not (Test-Path (Join-Path $destination '.git'))) { Run git @('clone', $Url, $destination) }
    $git = @('-c', "safe.directory=$($destination -replace '\\', '/')", '-C', $destination)
    $head = & git @git rev-parse HEAD
    if ($head -eq $Commit) { return }
    & git @git cat-file -e "$Commit^{commit}" 2>$null
    if ($LASTEXITCODE -ne 0) { Run git ($git + @('fetch', '--quiet', 'origin', $Commit)) }
    Run git ($git + @('checkout', '--quiet', '--detach', $Commit))
}
function Expand-Dependency([string]$Url, [string]$ArchiveName, [string]$Destination, [string]$Marker, [int]$Strip = 0) {
    if (Test-Path $Marker) { return }
    $archive = Join-Path $deps $ArchiveName
    Run curl.exe @('-fL', '--retry', '3', '--max-time', '300', '-o', $archive, $Url)
    New-Item -ItemType Directory -Force $Destination | Out-Null
    $tarArgs = @('-xf', $archive, '-C', $Destination)
    if ($Strip) { $tarArgs += "--strip-components=$Strip" }
    Run (Join-Path $env:SystemRoot 'System32\tar.exe') $tarArgs
    if (-not (Test-Path $Marker)) { throw "Dependency extraction did not produce $Marker" }
}

New-Item -ItemType Directory -Force $buildRoot | Out-Null
if (-not $SkipSetup) {
    Clone-Dependency Detours https://github.com/microsoft/Detours v4.0.1
    Clone-Dependency glm https://github.com/g-truc/glm 1.0.3
    Pin-Dependency imgui https://github.com/Norbyte/imgui 0c44880d5f783e83d0e086a9dfc5d8caf055051a
    Clone-Dependency lua https://github.com/Norbyte/lua-dos
    Clone-Dependency optick https://github.com/Norbyte/optick
    Clone-Dependency protobuf https://github.com/protocolbuffers/protobuf v36.1
    Clone-Dependency tinycrypt https://github.com/intel/tinycrypt
    Clone-Dependency Vulkan https://github.com/KhronosGroup/Vulkan-Headers vulkan-sdk-1.4.357
    Pin-Dependency rapidjson https://github.com/tencent/rapidjson 24b5e7a8b27f42fa16b96fc70aade9106cf7102f
    # Virtual texture tile codecs, compiled or included directly by BG3Extender.
    Pin-Dependency bcdec https://github.com/iOrange/bcdec 80859ed3b7afb1c527a2a99d70c61457bea72d0c
    Clone-Dependency FastLZ https://github.com/ariya/FastLZ 0.5.0
    Clone-Dependency lz4 https://github.com/lz4/lz4 v1.10.0
    Pin-Dependency stb https://github.com/nothings/stb 7023e273f1513b68b8d4086077c6faca555d50df
    $noesis = Join-Path $deps 'NoesisGUI-NativeSDK-win-3.1.7-Indie'
    Expand-Dependency 'https://bg3se-updates.norbyte.dev/Stuff/NoesisGUI-NativeSDK-win-3.1.7-Indie.zip' 'noesis.zip' $deps (Join-Path $noesis 'Include\NsGui\FrameworkElement.h')
    Expand-Dependency 'https://github.com/protocolbuffers/protobuf/releases/download/v36.1/protoc-36.1-win64.zip' 'protoc.zip' (Join-Path $deps 'protoc') (Join-Path $deps 'protoc\bin\protoc.exe')
    Expand-Dependency 'https://github.com/libsdl-org/SDL/releases/download/release-2.30.6/SDL2-devel-2.30.6-VC.zip' 'SDL.zip' (Join-Path $deps 'SDL') (Join-Path $deps 'SDL\include\SDL.h') 1

    if (-not (Test-Path (Join-Path $deps 'Detours\lib.X64\detours.lib'))) {
        Push-Location (Join-Path $deps 'Detours\src')
        try { Run nmake @() } finally { Pop-Location }
    }
    $protobufBuild = Join-Path $deps 'protobuf-build'
    Run cmake @('-S', (Join-Path $deps 'protobuf'), '-B', $protobufBuild, '-G', 'Visual Studio 18 2026', '-A', 'x64', '-DCMAKE_CXX_STANDARD=23', '-Dprotobuf_BUILD_TESTS=OFF', '-Dprotobuf_BUILD_PROTOC_BINARIES=OFF', '-Dprotobuf_BUILD_LIBPROTOC=OFF', '-Dprotobuf_BUILD_SHARED_LIBS=OFF', '-Dprotobuf_MSVC_STATIC_RUNTIME=ON', '-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /EHsc /D_ITERATOR_DEBUG_LEVEL=0')
    Run cmake @('--build', $protobufBuild, '--config', 'Release', '--target', 'libprotobuf-lite', '--parallel', '4')
    # SE links one protobuf library. Bundle its static Abseil/UTF-8 dependencies too.
    $protobufLib = Join-Path $protobufBuild 'Release\protobuf-with-deps.lib'
    New-Item -ItemType Directory -Force (Split-Path $protobufLib) | Out-Null
    $libs = @(Get-Item (Join-Path $protobufBuild 'Release\libprotobuf-lite.lib')) +
        @(Get-ChildItem (Join-Path $protobufBuild '_deps\absl-build') -Recurse -Filter *.lib | Where-Object { $_.Directory.Name -eq 'Release' }) +
        @(Get-Item (Join-Path $protobufBuild 'third_party\utf8_range\Release\libutf8_validity.lib'))
    if (-not $libs) { throw 'No static protobuf libraries were built.' }
    $response = Join-Path $protobufBuild 'bundle.rsp'
    @('/NOLOGO', ('/OUT:"' + $protobufLib + '"')) + @($libs | ForEach-Object { '"' + $_.FullName + '"' }) | Set-Content $response -Encoding ascii
    Run lib.exe @("@$response")
}

$prismBuild = Join-Path $buildRoot 'prism'
Run cmake @('-S', (Join-Path $root 'external\prism'), '-B', $prismBuild, '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release', '-DBUILD_SHARED_LIBS=ON', '-DPRISM_ENABLE_GDEXTENSION=OFF', '-DPRISM_ENABLE_DEMOS=OFF', '-DPRISM_ENABLE_TESTS=OFF')
Run cmake @('--build', $prismBuild, '--parallel', '4')
if ($SetupOnly) { return }

# Replace $Destination only when $Source differs, so an unchanged generated file keeps
# its timestamp and msbuild does not recompile its includers or relink (LTCG) the DLL.
function Update-IfChanged([string]$Source, [string]$Destination) {
    if ((Test-Path -LiteralPath $Destination) -and
        (Get-FileHash -LiteralPath $Source).Hash -eq (Get-FileHash -LiteralPath $Destination).Hash) { return }
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
    Write-Host "Regenerated $Destination"
}

# The BG3Extender PreBuildEvent repeats these steps, but protoc and ResourceBundler
# rewrite their outputs unconditionally, which made every no-change build recompile
# 14 files and relink (~35 s). msbuild runs with that event disabled; the steps run
# here instead, writing outputs only when their content changed.
$extender = Join-Path $seRoot 'BG3Extender'
$generated = Join-Path $buildRoot 'generated'
$bundler = Join-Path $seRoot 'x64\Release\ResourceBundler.exe'
if (-not (Test-Path -LiteralPath $bundler)) {
    Push-Location $seRoot
    try { Run msbuild @('BG3Tools.sln', '/t:ResourceBundler', '/p:Configuration=Game Release', '/p:Platform=x64', '/nologo', '/consoleloggerparameters:Summary;ErrorsOnly') } finally { Pop-Location }
}
Push-Location $extender
try {
    Run python @('make_enumerations.py')
    Run python @('make_events.py')
    Run python @('make_property_map.py')
    $protoOut = Join-Path $generated 'proto'
    New-Item -ItemType Directory -Force $protoOut | Out-Null
    foreach ($proto in @('Osiris/Debugger/osidebug.proto', 'Lua/Debugger/LuaDebug.proto', 'Extender/Shared/ExtenderProtocol.proto')) {
        Run (Join-Path $deps 'protoc/bin/protoc.exe') @("--cpp_out=$protoOut", $proto)
        $stem = $proto -replace '\.proto$', ''
        foreach ($suffix in @('.pb.h', '.pb.cc')) {
            Update-IfChanged (Join-Path $protoOut "$stem$suffix") (Join-Path $extender "$stem$suffix")
        }
    }
    $bundle = Join-Path $generated 'Lua.bundle'
    Run $bundler @((Join-Path $extender 'LuaScripts'), $bundle)
    Update-IfChanged $bundle (Join-Path $extender 'Lua.bundle')
} finally { Pop-Location }

Push-Location $seRoot
try {
    Run msbuild @('BG3Tools.sln', '/t:BG3Extender', '/p:Configuration=Game Release', '/p:Platform=x64', '/p:PreBuildEventUseInBuild=false', '/p:PostBuildEventUseInBuild=false', '/m:2', '/nologo', '/consoleloggerparameters:Summary;ErrorsOnly')
} finally { Pop-Location }
Write-Host "Built SE and Prism. Deployment is a separate step."
