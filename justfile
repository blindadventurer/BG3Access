# BG3Access — native SE / Prism and Lua mod development.
set windows-shell := ["pwsh", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command"]
set dotenv-load

# Override in .env or per invocation: just game_path="D:/.../Baldurs Gate 3" install
# Empty game_path lets tools/find-game.ps1 locate the Steam or GOG installation.
game_path := env_var_or_default("BG3_DIR", "")
divine_path := env_var_or_default("BG3ACCESS_DIVINE", env_var("USERPROFILE") / ".local/bin/lslib/Tools/Divine.exe")
install_mode := "Auto"
export BG3_DIR := game_path
export BG3ACCESS_DIVINE := divine_path
export BG3ACCESS_INSTALL_MODE := install_mode

_default:
    @just --list --unsorted

# Initialize submodules and build SE dependencies plus Prism (first build).
setup:
    git submodule update --init -- external/bg3se external/prism
    @& ./tools/build-native.ps1 -SetupOnly

# Build the custom SE runtime, Prism, and the Lua pak without installing.
build: build-native pak

# Rebuild SE and Prism using prepared dependencies.
build-native: _prepared
    @& ./tools/build-native.ps1 -SkipSetup

# Package Lua into dist/BG3Access.pak (LSLib required).
pak:
    @& ./tools/build-mod.ps1 -Pak -NoGraft -Divine $env:BG3ACCESS_DIVINE

# Configure the native speech, Lua adapter, and graph kernel tests.
configure: _prepared
    @$ErrorActionPreference = 'Stop'; . ./tools/native-env.ps1; cmake -S tests/native -B build/native/tests -G Ninja -DCMAKE_BUILD_TYPE=Release; exit $LASTEXITCODE

# Build and run the tests; no game or screen reader required.
test: configure
    @$ErrorActionPreference = 'Stop'; . ./tools/native-env.ps1; cmake --build build/native/tests --parallel 4; exit $LASTEXITCODE
    ctest --test-dir build/native/tests --output-on-failure

# Check Prism backend selection and shutdown without sending an utterance.
smoke: test
    @$ErrorActionPreference = 'Stop'; \
      New-Item -ItemType Directory -Force build/native/backend-check | Out-Null; \
      Copy-Item -LiteralPath build/native/tests/speech-tests.exe -Destination build/native/backend-check/speech-tests.exe -Force; \
      Copy-Item -LiteralPath build/native/prism/prism.dll -Destination build/native/backend-check/prism.dll -Force; \
      & ./build/native/backend-check/speech-tests.exe backend; exit $LASTEXITCODE

# Record the game build on this machine as tested in proven.txt (commit it with the release).
prove:
    @& ./tools/record-proven.ps1

# Pack dist/release/BG3Access-<VERSION>.zip and BG3Access-Setup.exe (after `just build`).
release:
    @& ./tools/package-release.ps1

# Check the installer in a sandbox: install, update, removal (after `just release`).
test-setup:
    @& ./tools/installer/test-setup.ps1

# Build and install native speech, the bootstrap, and loose Lua; close BG3 first.
install: _closed build
    @& ./tools/install-native.ps1 -Mode $env:BG3ACCESS_INSTALL_MODE
    @& ./tools/rebind-vanilla.ps1 -Divine $env:BG3ACCESS_DIVINE

# Move vanilla actions the mod's keys take over to Ctrl+key (-Undo restores); close BG3 first.
rebind-vanilla *args: _closed
    @& ./tools/rebind-vanilla.ps1 -Divine $env:BG3ACCESS_DIVINE {{args}}

# Launch the Steam installation with Larian Launcher skipped.
run:
    @$ErrorActionPreference = 'Stop'; \
      $steam = (Get-Process steam -ErrorAction SilentlyContinue | Select-Object -First 1).Path; \
      if (-not $steam) { $steam = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -Name SteamExe -ErrorAction SilentlyContinue).SteamExe }; \
      if (-not $steam) { $steam = Join-Path ${env:ProgramFiles(x86)} 'Steam\steam.exe' }; \
      if (-not (Test-Path -LiteralPath $steam -PathType Leaf)) { throw 'Steam was not found. Start Steam and try again.' }; \
      Start-Process -FilePath $steam -ArgumentList @('-applaunch', '1086940', '--skip-launcher')

# Report the installed runtime, mod, controller, and bootstrap state.
status:
    @& ./tools/mod-status.ps1

# Copy all Lua modules and reload the layer in a running game.
push:
    @& ./tools/push-lua.ps1

# Show the most recent client bootstrap report, including native speech status.
boot:
    @$path = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3\Script Extender\A11y\boot.json"; \
      if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path } else { Write-Host 'No bootstrap report yet.' }

[private]
_prepared:
    @foreach ($path in @('external/bg3se/External/protobuf-build/Release/protobuf-with-deps.lib', 'external/bg3se/External/lua/src/lua.h', 'external/bg3se/External/lz4/lib/lz4.h','build/native/prism/generated/include/prism_version.h', 'build/native/prism/prism.dll')) { \
      if (-not (Test-Path -LiteralPath $path)) { throw "Missing $path. Run 'just setup' first." } }

[private]
_closed:
    @if (Get-Process bg3, bg3_dx11 -ErrorAction SilentlyContinue) { throw 'Close BG3 before installing.' }
