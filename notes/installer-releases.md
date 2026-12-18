# Installer and releases

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

- 2026-12-03: the testers' installer is built and passes its sandbox test
  (`tools/installer/`, `just release`, `just test-setup`; see Decisions). Release v0.7.0 was
  published on the player's word 2026-12-03 (testers wanted it before the player's own live
  test): https://github.com/blindadventurer/BG3Access/releases/tag/v0.7.0, main = 6473072.
  Checked: the installer on the player's real game and profile (/auto, without UAC; it found
  the mod, kept the identical files, changed nothing else) and `/check` downloads and unpacks
  the release from GitHub. Not yet heard: the UAC prompt and the dialogs with NVDA.
- 2026-12-10, released v0.8.0 on the player's word (main = 2a1b54a, pushed to origin and upstream,
  tag on both; release on blindadventurer/BG3Access with zip, Setup.exe 1.3, the 0.7.2 BG3Access-
  diagnostic.bat). Contents: all of #14-#21 plus installer 1.3, which fixes the setup.cpp pad gap
  above: a key file it makes gets controller_1.json's defaults beside the keyboard's, and a file
  an earlier version made (keysfile=created) is repaired on update; the player's own file is left
  alone. 41 tests and 47 test-setup checks pass; `Setup.exe /check` found and unpacked 0.8.0 from
  GitHub. Not checked in the game: a tester's fresh install with a pad. A Discord announcement
  (RU/EN) was drafted for the player to post.
- 2026-12-11, released v0.9.0 on the player's word, after their live walk on keyboard (no
  crash; no fight reached, so combat is not yet heard live). main fast-forwarded to the test
  branch, d4bc7f1 "Release 0.9.0", tag v0.9.0, pushed to origin and upstream; GitHub marked
  #23-#33 and #36 merged. Release on blindadventurer/BG3Access (normal, latest): zip, Setup.exe
  1.4 (sha256 1a5053c9..., size 632320, the one setup.txt names), tools/diagnose.bat as
  BG3Access-diagnostic.bat. The 55 Larian-cut wavs ship (player: no real risk). Checks: 44
  tests, check-lua 80, check-lang OK (Polish lacks 106), test-setup all pass; the published
  Setup.exe /check found and unpacked 0.9.0. Installer 1.3 cannot self-update: the notes tell
  testers to download 1.4 by hand once. Notes RU/EN in the release body. SE submodule stays on
  glos-access/bg3se branch bg3access-test2 (58c10d92).
- Installer 1.6 (2026-12-13, sandbox-tested; real profile run by the asInvoker test build with /auto /trials):
  menu choice "Испытания Trials of Tav" finds Nexus archives (zip/7z/rar, by mod id in the name, then by the
  pak's UUID) in Downloads or a picked folder, copies newer paks to Mods (an older copy -> .old), and makes
  desktop shortcuts "BG3 испытания" / "BG3 без испытаний" running Script Extender\A11y\BG3Access-ModSet.exe
  (/modset:on|off; setup.cpp built with MODSET_ONLY, asInvoker, embedded as resource 102). Off keeps BG3Access
  and every non-set mod (player's choice). Set table kTrialsSet in setup.cpp: one line per mod, in load order.
  Not yet heard: the switch's message boxes through NVDA. The old mod-set.ps1 shortcut "BG3 сюжет" is still on
  the player's desktop. Compatible-mod research (2026-12-13, Nexus GraphQL API + celerev/bg3-mods source):
  Trials loot takes every item mod; add-on hooks for enemies/maps; candidates Valkrana's Undead Encounters 9024,
  Camp Vendors 26650, More Unlocks 19407, ATTS crit-bypass 27261, Occultist 17746, Absolute Wrath 5552;
  never with Trials Ascension 25177 (a fork).
  Since: the Trials choice asks for the archives folder first (folder dialog opens in the last one, else Downloads),
  searches its subfolders, remembers it in Script Extender\A11y\trials-folder.txt (removed with the mod). Popularity
  2026-12-13: Trials Reloaded 129069 downloads / 1069 endorsements, Trials Ascension 359 / 12 (needs ImprovedUI, ULC).
- 2026-12-13, released v0.10.0 on the player's word (number chosen over 0.9.1: many new features). 85d8d46 "Release
  0.10.0", tag v0.10.0 pushed to origin and upstream; release on blindadventurer/BG3Access (latest): zip 20852936 B,
  Setup.exe 1.6 (sha256 3bd7a83c..., 912384 B, the one setup.txt names), BG3Access-diagnostic.bat. Checks: 47 tests,
  check-lang OK (Polish lacks 121), test-setup all pass; the published Setup.exe /check found and unpacked 0.10.0.
  Notes EN first, RU folded. SE submodule on glos-access/bg3se bg3access-test2 (14f18276).
- 2026-12-13, released v0.10.1 on the player's word (fixes: guide fallback, quests per playthrough, End).
  9bd91d9 "Release 0.10.1", tag pushed to origin and upstream; release on blindadventurer/BG3Access (latest):
  zip 20856735 B, Setup.exe 1.6 (912384 B), BG3Access-diagnostic.bat. Checks: 48 tests, check-lang OK,
  test-setup all pass. Setup.exe /check not run here: it needs elevation (a UAC prompt). SE submodule
  glos-access/bg3se bg3access-test2 (eee5efde). `just install` done with the game closed.
- 2026-12-13, released v0.11.0 on the player's word (number over 0.10.2: keyboard level-up, level-up
  page read, XP and "can level up", character sheet, mod settings in the Options, F1-F4 speed).
  547f7de "Release 0.11.0", tag pushed to origin and upstream; release on blindadventurer/BG3Access
  (latest; /releases/latest redirects to it): zip 20886749 B, Setup.exe 1.6 (912384 B, sha256
  20f1d99d..., the one setup.txt names), BG3Access-diagnostic.bat (same as 0.10.1's). Checks: 48
  tests, check-lang OK (Polish lacks 121), test-setup all pass, the zip's 51 Lua files match the repo.
  Notes EN first, RU folded. docs/keys.ru.md mentions the BG3Access tab since 42786de; docs/keys.pl.md does not yet in the Options.
- 2026-12-14, released v0.12.0 on the player's word, no posts (passages and jumps on the way,
  hop fixes, the detour guard, the level index kept). 2286271 "Release 0.12.0", tag on origin and
  upstream; release on blindadventurer/BG3Access (latest): zip 20906472 B, Setup.exe 1.6 rebuilt
  (912384 B, sha256 a74b23fb..., the one setup.txt names), BG3Access-diagnostic.bat. Checks: 48
  tests, check-lang OK, test-setup all pass, the zip's 51 Lua files match the repo. Game build
  27290467 (bg3.exe 6aff07e4), the one played today.
- 2026-12-14, a tester's log bundle (installer 1.6, mod 0.12.0, Windows 10 22H2 19045, GOG copy,
  game v4.76.31.656 = bg3.exe 6ab131a2, older than the proven 4.78.54.485; the installer warned
  and the tester installed anyway). (1) "The installer refuses the mods": Trials of Tav could not
  unpack AdvancedTTSpells.7z and SpellsOfExandria.7z (tar.exe exit 1). Windows 10's tar.exe
  (libarchive 3.3 without LZMA) reads zip but not 7z or rar; Windows 11's does. Also the failure
  text names only the last failed archive (setup.cpp: failed.back()) and tar's stderr is not
  logged. Fix not started: bundle a 7z reader (LZMA SDK, public domain) or use 7-Zip when present,
  list every failed archive. (2) "Crashes": the only dump is the Script Extender's from
  2026-12-11 06:58 UTC (mod 0.10.1, bg3_dx11.exe): DEP execute fault at exe+0x554be40 (a call
  into a data section); the stack above RSP was overwritten, so no caller; no Windows error
  events, no game crash-handler dumps. The 0.12.0 session (11:22-11:38 UTC) ends after a quick
  save, then the tester ran the installer 3 s later: no sign of a crash today. One Lua error
  earlier: Guardian/subRaceTab adapter error, ":148: attempt to index a nil value". The bundle
  is in Desktop\soft\123\test. GitHub the same day: new PR #44 (JeanStiletto, dialogue history
  DataContext string), PR #46 (mojsior, Polish for 0.12 + keys.pl.md), issue #45 (AvidLitRPGer:
  pad chords awkward, continuous audio guidance instead of autowalk, an in-mod tutorial, mod
  skill names read as handles, why an action is unavailable, reaction toggle state); upstream
  has nothing new.
- 2026-12-14, installer 1.7 (the player chose: archive programs the player has, and unpacked paks,
  instead of a built-in 7z reader): the Trials scan unpacks zip with tar.exe, then 7-Zip, then
  WinRAR; 7z and rar with 7-Zip (registry Path64/Path, else Program Files), WinRAR (exe64/exe32),
  then tar. It also takes the set's .pak files lying unpacked in the chosen folder or any
  subfolder. Every archive that would not open is named, but only of mods still missing (told by
  the Nexus id in its name); with neither 7-Zip nor WinRAR the advice is to install 7-Zip or
  unpack by hand. What the program printed goes to the log ("tar.exe said: ..."). Test switch
  /archivers:<7zip,winrar,tar> ("/archivers:" = Windows 10 without an archiver). test-setup
  passes (run it with pwsh: `just test-setup`; Windows PowerShell misreads its Cyrillic line).
  WinRAR's route is built but untried (no WinRAR here). Not released: the self-update comes
  with a release zip's setup.txt.
- 2026-12-14, released v0.12.1 on the player's word, no posts (installer 1.7 for Trials archives,
  #44 dialogue history, #46 Polish). 1836ebc "Release 0.12.1", tag on origin and upstream;
  release on blindadventurer/BG3Access (latest; `Setup.exe /check` from GitHub found and unpacked
  it): zip 20908527 B, Setup.exe 1.7 (934912 B, sha256 0fbdafb1..., the one setup.txt names),
  BG3Access-diagnostic.bat. Same DLLs as 0.12.0; 48 tests, check-lang OK, test-setup all pass,
  the zip's 51 Lua files match the repo. GitHub shows #44 and #46 merged. Issue #45 left open:
  the player is unsure what the tester wants.
- 2026-12-18, the move to glos-access/BG3Access (player's decision after Alex offered it):
  Alex's commits 1c4223c (Actions build: push to main -> rolling `dev` prerelease, any tag ->
  release; installer built with BG3ACCESS_REPO = the repository it runs in, BG3ACCESS_DEV for
  dev, so the dev installer downloads BG3Access-dev.zip) and f42f699 (SE submodule to Norbyte
  main through 880527c2, bg3se 6a798ae) merged into main (8fa3a06). Our commit 926459c:
  README.md / README.ru.md download and issue links to glos-access; setup.cpp kDefaultRepo
  glos-access and kSetupVersion 1.8; proven.txt kept in the repo (bg3.exe 6aff07e4 107024360,
  bg3_dx11.exe 6afdb17e 104360424 = build 27290467), written by `just prove`
  (tools/record-proven.ps1) and taken by package-release.ps1 when it has no game (CI);
  the workflow runs only when github.repository is glos-access/BG3Access. Checked offline:
  installer 1.8 builds, check-lua 82/0, check-lang 1254 handles. Not checked: test-setup, the
  CI run with these changes, and the new SE revision in the game (the installed SE is still the
  older bg3access-test2 build). Plan for installers 1.7 (pointing to blindadventurer): the
  first release from glos-access is also published on blindadventurer with the same zip and
  Setup.exe 1.8; a 1.7 installer reads setup.txt there and updates itself to 1.8. Issues on
  glos-access were off (we have push, not admin); the player asked Alex to turn them on.
  Pushing a workflow file needs the gh token's `workflow` scope (refreshed 2026-12-18).
