# Native speech investigation

Date: 2026-09-26. Status: historical investigation of the standalone bridge option.

The user subsequently selected an SE fork for UI and gameplay accessibility. The maintained
development baseline and Prism dependency are now registered as submodules under `external/`;
see [Native development setup](native-development.md). The bridge proposal below remains
research evidence and is not the selected implementation approach.

## Reference checkouts

The existing directory is `ref/`, already covered by `/ref/` in `.gitignore`.
The repositories were cloned with their history; dependency submodules were not initialized.

| Directory under `ref/` | Upstream | Inspected commit |
| --- | --- | --- |
| `bg3se` | https://github.com/Norbyte/bg3se | `dc2530ab` |
| `NativeModLoader` | https://github.com/gottyduke/NativeModLoader | `8b66575` |
| `BG3_PluginTemplate` | https://github.com/gottyduke/BG3_PluginTemplate | `560117f` |
| `BG3WASD` | https://github.com/Ch4nKyy/BG3WASD | `b85688e` |
| `BG3_NativeCameraTweaks` | https://github.com/ersh1/BG3_NativeCameraTweaks | `862222b` |

The NativeModLoader checkout has an empty `src/main.cpp` at its current HEAD. Its earlier
commit `9eec613` contains `bink2w64.cpp`: it proxies `bink2w64_original.dll`, enumerates
`NativeMods/*.dll`, calls `LoadLibraryA`, and optionally calls each plugin's `Init` export.
This historical source supports the documented loader mechanism; it does not establish
that the current checkout builds the current Nexus release.

The [loader documentation](https://www.nexusmods.com/baldursgate3/mods/944) specifies
`bink2w64.dll`, `bink2w64_original.dll`, and `bin/NativeMods`. SE uses `DWrite.dll`.
The [WASD changelog](https://www.nexusmods.com/baldursgate3/mods/781) records a startup
compatibility fix when SE is present. WASD and Native Camera Tweaks install native game
hooks; the inspected source does not provide an SE Lua plugin registration API.

## Ghidra evidence

Both `/bg3.exe` and `/bg3_dx11.exe` are open, marked analyzed, and idle. Both installed
executables report game version `4.1.1.7398727`.

WASD's `src/Hooks/UpdateCameraHook.hpp` uses this pattern, with a call at offset 16:

```text
88 ?? ?? 4C ?? ?? ?? 4D ?? ?? 49 ?? ?? 49 ?? ?? E8
```

| Program | Unique pattern match | Call instruction | Relative call destination |
| --- | --- | --- | --- |
| `bg3.exe` | `0x141e0c9bc` | `0x141e0c9cc` | `0x141e0f120` |
| `bg3_dx11.exe` | `0x141e0c03c` | `0x141e0c04c` | `0x141e0e7a0` |

The DX11 destination was also decompiled; its fourth argument supplies the camera pointer
at offset 48, consistent with WASD's `UpdateCameraHook.cpp`. This is a narrow static check
of one hook, not verification of all WASD hooks or runtime compatibility. No Ghidra patches
or renames were made.

## The SE runtime supplies useful symbols

The installed `DWrite.dll` identifies itself as the SE auto-updater. Its default runtime
cache, `%LOCALAPPDATA%/BG3ScriptExtender`, was absent during this investigation.

An official release package was downloaded for offline inspection into
`ref/bg3se-runtime-v32/`, using the release manifest at
https://bg3se-updates.norbyte.dev/Channels/Release/Manifest.json.
This is a reference snapshot, not an installed or live-tested runtime.

- Release: `32.0.0.0`.
- Source commit in `Version.txt`: `9198c6cdb8e18feb33787b4a751076a666e8d0ef`.
- Package SHA256, checked against the manifest:
  `0feee35b7443d799a48ab0015e5c7cd08c1f16e1fbeebc8bcb19edcf75b3623b`.
- Extracted DLL SHA256:
  `d0ae4dc6da0f0075c181b814d15c1a1773cbe253f51061ff8b87f397d10ba0e8`.
- The package includes `BG3ScriptExtender.symtab`, containing 26,827 named function entries.
- `dumpbin /exports` confirms the DLL exports only `DWriteCreateFactory`; its Lua functions
  are internal symbols, not a public DLL interface.

The symbol format is described by `SymbolTableGenerator/SymbolTableGenerator.cpp`:
a 32-bit count, then entries containing RVA, size, and string offset, followed by names.
The generator omits functions of 48 bytes or less and can omit inlined functions.

Useful symbols in this exact DLL:

| Function | RVA |
| --- | --- |
| `bg3se::ecl::lua::ExtensionLibraryClient::RegisterLib` | `0xC3C30` |
| `bg3se::ecl::lua::ClientState::Initialize` | `0xC3FA0` |
| `luaL_loadbufferx` | `0x7B9220` |
| `lua_pushcclosure` | `0x7B69F0` |
| `lua_pcallk` | `0x7B7180` |
| `lua_tolstring` | `0x7B6670` |
| `lua_pushlstring` | `0x7B6820` |
| `lua_settop` | `0x7B6400` |

These addresses are relative to the loaded SE DLL, not either game executable. They must
not be reused for a different DLL build. The symbol table is useful research evidence,
not a compatibility guarantee or a public plugin SDK.

## Proposed direct connection

The relevant source is `BG3Extender/Lua/Client/LuaClient.cpp`, particularly
`ExtensionLibraryClient::RegisterLib` and `ClientState::Initialize`. It was checked at the
release commit as well as the current checkout; that file is unchanged between them.
Targeted DLL disassembly confirms the registration function receives the Lua state in RDX
and initialization registers the client library before loading the startup scripts.

1. Native Mod Loader loads our proposed `BG3AccessNative.dll`.
2. The DLL identifies the loaded SE runtime and validates its exact supported build.
3. A narrow hook wraps SE's client library registration. It first runs SE's original
   function, then installs our API into that client Lua state, on its owning thread.
4. SE's own `luaL_loadbufferx`, `lua_pushcclosure`, and `lua_pcallk` can run a small
   registration chunk with a native callback as its argument. This avoids needing an
   exported `lua_setglobal` or sharing a state with a separately linked Lua runtime.
5. An illustrative API is `BG3AccessNative.Speak(text, interrupt)`, `Stop()`, and
   `GetStatus()`. The registration chunk would provide the public Lua wrappers. SE's mod
   environments inherit globals through `__index = _G` in `LuaScripts/Libs/ModLoader.lua`.
6. The callback copies the text into a native queue and returns promptly. A worker owns
   Prism and performs screen-reader output. It never reads Lua or game objects.
7. The existing `A11y.say` entry point would call this API after the bridge is validated.

```text
A11y.say -> native Lua callback -> in-process queue -> Prism -> NVDA / JAWS
```

This is a concrete candidate for a standalone native plugin without maintaining an SE
fork. It still hooks private SE internals and has not been implemented or exercised.

## Alternatives and remaining checks

- A log bridge is possible to investigate, but `CoreLib/Console.cpp` sends
  `OutputDebugStringA` only when console output is enabled and not silenced. Lua logging
  can also be filtered or prevented. Speech should not depend on those settings.
- An internal `SaveExternalFile` hook could intercept a reserved request before file IO,
  but would still require an SE hook and would overload a file API. It offers no public
  native extension contract.
- A small SE source patch remains another option if the standalone hook proves too
  difficult to maintain.

Before committing to the proposed bridge, a bounded prototype must verify:

1. Installation of the hook before the first client Lua state is initialized, including
   loader timing and safe initialization outside `DllMain`.
2. Lua stack balance, protected-call errors, and visibility from BG3Access's mod environment.
3. Client-only registration, recreation after Lua resets, and cancellation of stale speech.
4. Both renderers, main-menu speech, save loading, and quitting.
5. UTF-8 text, rapid focus changes, FIFO order, interruption, and Stop.
6. Clear unavailable status when SE changes or Prism initialization fails; no use of
   unchecked addresses. An SE version number alone is insufficient because releases can
   contain multiple builds with the same version.

No mod build, hook installation, game launch, deployment, or speech test was performed.
