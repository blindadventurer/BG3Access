# BG3Access notebook

The project's memory between sessions. Design and history live in `docs/`; this file holds the
state of the work now, decisions, pitfalls and the test log. Replace stale lines.

## Where the work stands (2026-11-30)

- 2026-12-15, branch `spell-targeting` (a contributor's, for a PR). Objects as targets of a
  readied action: scanner items carry `targetable` (Health and CanBeTargeted), `c.review` aims
  at them, and Enter uses the action on the creature or object under the cursor (`ctx.under`)
  instead of the ground. Tests, check-lua, check-lang pass; not heard in the game yet.
  The contributor heard Fire Bolt blow up an oil barrel the same day.
  Several targets and Sleep's pool, from `probes/probe-multi.lua` (PM.start(), then play; log
  in Script Extender/A11y/probe-multi.txt): the count and the pool on readying, each target
  taken said from the cast's own Targets, Shift+Enter (`castNow`) is the game's
  ForceCastCommand. See docs/combat.md, "Several targets". Tests, check-lua, check-lang pass;
  pushed live, not heard yet. Open: Revivify's second step (never seen live), taking one
  target back. Pitfall: an installer copy has no extender console (CreateConsole), so
  `just push` sends nowhere and says only "reload was never confirmed".
  Heard the same day: the count on readying. A late "Cannot Find Path" after "100% to hit"
  (target beyond range, no way closer) is now said when the game's answer changes.
  Revivify's scroll seen live: nothing was read for it (an item's slot names no spell) and the
  place step did not exist; both built from that log, offline tests only so far.
  Reported, not looked into: Space would not end the turn with a downed Gale selected.
- 2026-12-02: harm out of a fight, trap and hazard warnings, the way back through a door
  (see the test log). Installed; waits for the player's live test.
- 2026-12-03: the testers' installer is built and passes its sandbox test
  (`tools/installer/`, `just release`, `just test-setup`; see Decisions). Release v0.7.0 was
  published on the player's word 2026-12-03 (testers wanted it before the player's own live
  test): https://github.com/blindadventurer/BG3Access/releases/tag/v0.7.0, main = 6473072.
  Checked: the installer on the player's real game and profile (/auto, without UAC; it found
  the mod, kept the identical files, changed nothing else) and `/check` downloads and unpacks
  the release from GitHub. Not yet heard: the UAC prompt and the dialogs with NVDA.
- 2026-12-04, a tester's two complaints. (1) Larian's launcher is unreadable: the installer
  already put --skip-launcher into Steam's launch options (asks); now a copy outside Steam
  (GOG and others; Launcher\LariLauncher.exe present) gets an offered desktop shortcut
  "Baldur's Gate 3 (BG3 Access)" = LariLauncher.exe --skip-launcher (the command Steam runs),
  recorded as shortcut= and removed with the mod. Installer 1.1; `just test-setup` passes
  (with a GOG case). Not known which store the tester has. (2) The first start's pages were
  silent: Eula, SensitiveSettings, GammaCalibration, HDRCalibration (Game.pak
  Mods/MainUI/GUI/Pages) are now read: Eula and the calibrations as generic panels starting
  on their own Accept button, SensitiveSettings as an options page with its explanation and
  title. Offline tests and `just install` only; the pages show only on a profile that never
  accepted, so nobody has heard them yet. Released as v0.7.1 on the player's word
  2026-12-04 (installer 1.1).
- 2026-12-04, the tester on 0.7.1 (setup.log clean: update 0.7.0 -> 0.7.1, Steam copy, proven
  build, nothing FAILED) accepted the EULA but "had problems with gamma and so on"; no details,
  no A11y logs yet. Found offline: the gamma slider steps 0.01 (0.5-1.5) and the panel value
  was said to one decimal, so five presses in a row said "1.0". Now said to the slider's own
  step (sliderNumber in a11y-graph-panels). Released in v0.7.2. The gamma page
  opens itself from the main menu's Loaded (TryOpenGammaCalibrationCommand) only while the
  profile has not calibrated, so it cannot be opened here at will.
- Same day, "the mod does not speak at all": the tester's Script Extender\A11y holds only the
  install's files (install.txt, setup.log, lua, wav) - no boot.json, no playtest journal, ~2 h
  after installing. The bootstrap writes boot.json at every client start, even with speech
  missing, so it never ran there. Ruled out offline: the DLLs are the release's (hashes match
  install.txt), no missing runtime (CRT static, vulkan/d3dcompiler/ZDSR delay-loaded, SDL2 is
  the game's), Cyrillic user path (SE writes through FromUTF8 wide paths). Open: SE not attached
  (how the game was started, antivirus at load time) vs. SE up but the mod not in the load
  order. tools/diagnose.bat (read-only, PS 5) collects bin files and hashes, SE json, the bg3
  process's command line, parent and loaded modules, modsettings, the A11y listing and
  boot.json, Defender hits on game files, Application errors; sent to the tester.
  Then the tester restarted the game and the mod spoke.
- PROVEN here 2026-12-04 (two starts from Steam, PlayerProfiles\Public\config.lsf edited with
  Divine, then restored byte for byte): the EULA is NOT the cause - with ShowFirstTimeSetup=1
  the mod loaded and attached to Eula (6 entries). The cause is WasLarianModPolicyAccepted:
  set to 0, the game starts with our SE (BG3ScriptExtender.dll in the process) but loads no
  mod - no boot.json, prism.dll never loaded, modsettings.lsx untouched. The policy is
  accepted only in the in-game mod manager's ModBrowserSplashScreen (Mods/ModBrowser, context
  ModBrowserHome): two tick boxes LarianModPrivacyCheckbox and LarianModTermsCheckbox enable
  AcceptButton (LarianModPolicyAcceptCommand); mods load from the next start. So a fresh
  profile is silent until the player finds that page blind and restarts. config.lsf entries
  are ConfigEntry MapKey/Type/Value; ShowFirstTimeSetup=1 brings back the EULA flow.
- Installer 1.2 (2026-12-04, the player chose "ask and accept"): reads config.lsf itself (LSF
  v6/7 uncompressed, sibling data; ModPolicy in setup.cpp) and, when the policy is not
  accepted, asks with both document links (baldursgate3.game/modding-privacy/ and
  /modding-terms/, from the game exe); on yes sets the value to 1 or appends the entry, backs
  up config.lsf.before-bg3access, records modpolicy=accepted. Removal leaves it accepted (other
  mods need it) and drops the backup. Compressed or missing config.lsf: says how to accept in
  the game instead. Proven: `just test-setup` (entry at 0, entry absent, file absent; checked
  with Divine) and live - this machine's real config.lsf with the entry removed, run through
  the installer, the game started from Steam loaded the mod (boot.json running, MainMenu read)
  and kept the entry on exit; the original file restored byte for byte. Released as v0.7.2 on the
  player's word 2026-12-04 (main = 4b7bdfb, assets: zip, Setup.exe 1.2, BG3Access-diagnostic.bat);
  `Setup.exe /check` found and unpacked it from GitHub. The gamma fix ships in it too.
- 2026-12-12, a tester on 0.9.0 / installer 1.4: SE up, the mod never started (boot.json none,
  SE log ends at "Loaded module", no bootstrap line), no config.lsf in PlayerProfiles\Public,
  pak route (BG3Access in modsettings.lsx, kept by the game), release SE dll. Root cause NOT
  found. Proven here instead (Steam Cloud for BG3 off, config.lsf removed locally and from
  userdata\<id>\1086940\remote): with NO config.lsf the mod loads at the first start and
  reads the licence; the first start written by the game leaves a config.lsf with only
  ShowFirstTimeSetup=0 and SteamDeckDefaultControllerMode=0 - no WasLarianModPolicyAccepted -
  and the next start loads the mod too. So a missing config.lsf or a missing policy entry is
  not the cause; only an entry at 0 is (12-04). Installer 1.5 no longer warns "mods will not
  load" when config.lsf is missing (logs it only) and the log bundle's system-info names the
  policy state ("no config.lsf: the first start was never finished"). A config.lsf made by
  the installer was tried and dropped: unneeded.
  - Do not trust my scripted restarts for such tests: closing the game by script (often on the
    loading screen) and replacing config.lsf gave silent starts even with the original bytes,
    then the player's own exit and start from the menu spoke at once. Have the player exit
    through the game's menu and start it, or wait a minute; Steam Cloud restores a removed
    config.lsf before the game starts unless cloud sync is off.
  - Seen live the same day: the keyboard Eula page also names a Title (only Eula_c names
    CurrentUser), so the layer took it for the pad twin, followed it and pressed nothing -
    Enter could not accept the licence. M.CONTROLLER.Eula is now "CurrentUser"; the player then
    went through licence, sensitive settings and gamma to the main menu by keyboard.
  - Other testers' report: after installing, they took the licence by OCR to the main menu,
    quit, started again, and the mod spoke. Fits a first start that never finished, not a
    policy at 0; still unexplained why their first start was silent.
- 2026-12-12, PR 40 (JeanStiletto, character creation) merged with bg3se#7: glos-access/bg3se
  bg3access-test2 = 6680aca (our surface weighting fix 4e6b5d9 had never been pushed; it is
  now, under the merge). main e64f0d7 pushed to both repos.
- 2026-12-12, the player's walks to unexplored places (log-019, Blighted Village area): grove
  arrived through a door; goblin camp: one 30 m hop, then silence with 267 m left; Zhentarim
  hideout: no route; hidden vault: walked toward a shut gate (gate winch beside it), stopped
  19 m short (not explained yet). Causes found: (1) a place's point took the first floor at a
  probe, the camp's was 41 m under the party, off every route (route-horizon ErrorCause 3,
  door search ErrorCause 1). Now every floor at a probe is tried (GetHeightsAt) and the one on
  the party's island (Nav.regionOf) wins, chosen again on another island. (2) a hop's end
  just ended the walk. Now the walk is asked again from there (route, door, jump or the next
  hop), HOP_CHAIN 20 hops while each gains HOP_GAIN 5 m, else "No route toward the target".
  Also: a cursor key (W A S D, arrows, Shift too) stops a walk the mod started, once per press,
  not in a fight; the pad's left stick now stops the world navigator's walks too (it only knew
  the old Nav's). Keys: Delete goes to the selected scanner item (quest guide), I acts on it
  (walking to it first), Enter acts at the cursor, Backspace walks to the cursor, Shift+Delete
  stops. Offline tests and `just install` only; not heard yet. The door search froze one tick
  1.4 s (interactReview) - open.
  - Heard the same evening (log-021): W stopped walks (stoppedByPlayer x2). The owlbear's nest
    was "arrived at" four times, the target flipping between two points 1.4 m apart, the place
    never counted: its point stood just past its edge. Now a place's point is only ground
    inside its outline and heights (else the plain ground at its probe), and arriving at it
    marks it stood in (host.placeVisited). Open: an I walk to the cave exit got "native task
    installed" and never moved (stopped after 4 s, 46 m left), Backspace to the same spot
    walked at once; a 44 m walk to unexplored space took 76 s and stopped 27 m short.
  - The player then found why: the nest is inside a cave (another island), entered by a "cave
    entrance" object beside where the walk stopped. The party's-island preference had taken
    the ground outside, so the row never led to the entrance. Reverted: the floor nearest the
    place's own height (inside it) is its point again, and a place on another island is led to
    its entrance as before. The goblin camp case is therefore open again (hops go on now).
    The player finds Home + Backspace walks more exactly than I: I on a marker (unexplored
    space, exit, place) is walk(item) with the marker's near, Backspace goes to the cursor's
    exact ground. The player chose: Delete on a marker (not a quest marker) now walks onto its
    own ground (groundNear, no near), as Backspace does; I is left as it was, so its
    interactions stay untouched. Offline only.
- 2026-12-12, bg3se#8 (JeanStiletto) merged on the player's word: the spell checks' world view,
  level table and level members read by name, with static_asserts pinning the old offsets
  (0x198/0x210/0x308, Levels 0x98, AiGrid 0x80, CoverManager 0x88), so no change at run time.
  bg3access-test2 = 469c29d0; built (Game Release 19:25) and installed. Plan: one live pass
  (Delete walks, cave entrance, a fight, via the Trials of Tav shortcut), then v0.9.1.
- 2026-12-12, Trials of Tav adaptation begins (the player's goal: testers can install it and
  train combat). First try: the set stayed off (0 of 6, modsettings.lsx untouched since 12-01)
  because the shortcut was run with the game open (mod-set refuses then; my own runs were only
  `-Set status`). How Trials starts (CombatMod.pak, Server/Intro.lua): a new game on the ship,
  any character; on waking in the pod (dialog TUT_Start_PAD_Start_ / OriginPod) it asks
  "Welcome to Trials of Tav! Start playing?", then "Skip to Camp?" (teleports to camp, strips
  vanilla items, gives gold and supplies), "Play Roguelike mode?", "Regenerate ... tables?".
  Every question is Osi.ReadyCheckSpecific(id, text, 1, host, "", "", "") - the ready-check box;
  we listened only to ReadyCheckGlobal, now ReadyCheckSpecific too (a11y-nav-server), and
  readySay speaks a text or handle message as it is. Fights are picked in its Ext.IMGUI window
  (mouse only); its console has `TT Start <scenario> <map>`, `TT Stop`, `TT ToMap`, and
  Mods.ToT Commands.* for driving it. Its own texts stay English (as the mod shows them).
- 2026-12-12, with the Trials set on (6 of 6) any main menu press (New game, Load) froze the
  game: idle CPU, our logs stopped at the activate. Stacks (WinDbg's cdb, installed by winget
  Microsoft.WinDbg; `cdb -pv -p <pid> -c "~*kc 30; q"` reads them without stopping the game):
  the UI frame update thread in ecl::lua::DummyDelegate::Handler -> LuaStatePin -> IncLuaRefs
  (a Lua UI event handler: MCM's main menu button), holding NoesisUIManager.CS_; our client
  update in graph::PollInput -> RequireUpdate -> EnterCriticalSection(CS_), holding the Lua
  state. Fix in bg3se 258caf71 (local, not pushed): LockInterface waits at most 150 ms with
  TryEnterCriticalSection; past it the rest of that update leaves the interface alone
  (InterfaceBusy, RequireUpdate raises "the interface is busy"), Lua returns and the handler
  runs. Built and installed; not yet heard live.

- 2026-12-09, outside PRs to blindadventurer/BG3Access: JeanStiletto #16-#21 (a chain: small
  fixes, German, then the pad on every screen, in the world, in a fight, Shift+I object menu;
  #18+ need his glos-access/bg3se #2 and #3) and mojsior #14 (ZDSR without braille, needs
  glos-access/bg3se#1) and #15 (say the steered character). The player chose: merge all into
  ours for a live test, then hand everything to Alex. All eight were merged in branch
  `test/incoming-prs`; #15 conflicted with #20 in the combat modules (both kept); the SE
  submodule points at merge commit f81e454d (JeanStiletto's 132d743 + mojsior's c4d38a01),
  pushed to glos-access/bg3se as branch `bg3access-main` (Alex's SE main and SE PRs #1-#3
  left for him). The player's live test 2026-12-09 (keyboard and pad): all works, no crash;
  logs clean. Merged into our main on the player's word the same day. Next: hand to Alex.
  Later (the player's "потом"): pad chords for the quest guide (Delete), stop, follow quest
  and plain move (Backspace), e.g. on the triggers under B / Back.
  Our fix on top: a German handle BG3AccessWorldchanges with no English twin broke check-lang
  from #18 on (tell JeanStiletto). Pre-existing, not fixed by #16: the installer (setup.cpp)
  still writes inputconfig_p1.json from keyboard_1.json only, so a tester's pad can lose A, B
  and the d-pad. 41 tests pass; installed with `just install`.
  JeanStiletto force-pushed #18-#21 during our test (2026-12-08 22:00 UTC): the rewrite adds
  the pad's spellbook and bag/dialogue follow changes (5 files, +218). Only that delta was
  applied, as merge 77ab377 with his tip as a parent, so GitHub shows all eight merged. That
  delta passed the offline tests and is installed but was NOT in the player's live test.
- 2026-12-10, released v0.8.0 on the player's word (main = 2a1b54a, pushed to origin and upstream,
  tag on both; release on blindadventurer/BG3Access with zip, Setup.exe 1.3, the 0.7.2 BG3Access-
  diagnostic.bat). Contents: all of #14-#21 plus installer 1.3, which fixes the setup.cpp pad gap
  above: a key file it makes gets controller_1.json's defaults beside the keyboard's, and a file
  an earlier version made (keysfile=created) is repaired on update; the player's own file is left
  alone. 41 tests and 47 test-setup checks pass; `Setup.exe /check` found and unpacked 0.8.0 from
  GitHub. Not checked in the game: a tester's fresh install with a pad. A Discord announcement
  (RU/EN) was drafted for the player to post.
- 2026-12-10, players complained the README was uninformative. Rewritten for players in English
  and Russian (README.md, README.ru.md): what it does, requirements, installer, update and
  removal, first steps, known problems, reporting, thanks. Full key lists docs/keys.md and
  docs/keys.ru.md, checked against lua/a11y-world-keys.lua, the combat and graph code and the
  localization labels. The developer part moved to docs/development.md. Thanks: Wrath Access is
  Bradley Renshaw's (now Darkvision, bradjrenshaw/darkvision-wotr), not Alex's; WH40KRTAccess
  is alex19EP's. Not confirmed: whether the name field typing bug is still there (listed as a
  known problem). Keep all four player pages in step when keys or the installer change.
- 2026-12-11, review of new outside PRs (nothing merged, nothing posted): mojsior #23 (Polish),
  #24 (world closed during the opening film), #25 (Polish key list); JeanStiletto stack #26-#31
  (each on the previous; #29 needs bg3se#5, #30 bg3se#4, #31 bg3se#6; se#6 contains #4 and #5).
  All nine merge cleanly together; 32 Lua tests pass on the merge (guide-coverage needs
  build/native to exist, it does not fail on main). SE at se#6 (b6ecc190) compiles (msbuild 0
  errors); submodule restored to f81e454d, but external/bg3se/x64 holds that se#6 build until the
  next build. check-lang on everything merged fails: Polish keeps 3 handles #31 deletes
  (BG3AccessCombatBaseChance, CombatDamage, CombatDamageExact) and lacks 77 new ones.
  Confirmed bugs: #26 calls h.clock() which only #27 defines (world tick error in "changes" mode
  if #26 lands alone); #27 a11y-world-host.lua:1066 `not character` (undefined) gives creatures
  object states; #31 a11y-combat-host.lua finishRest clicks "where it lies" when RestCursor is
  refused (may click the action bar). Open player decisions: hidden enemies in #30's threat key
  and safe tock, enemy spell-book reach, "From there" hit chance; #27 furniture hidden by default
  and StoryUse objects moved to furniture; #28 room numbers change every rebuild, log never
  pruned; #29 ledges under 2.1 m silent, one sound for fire and cliffs; #30 combat cues cut from
  Larian's banks committed as wav; #31 bar choice the game did not ready now refused out of a
  fight (the cage case). bg3se#4: unchecked layouts (EntityWorld offsets, GetLaunchPosition row,
  SightAt structs) can crash the game; patterns all match once in the installed exes.
- 2026-12-11, the player chose to take everything and fix afterwards: branch
  `test/incoming-prs-2` = main + #31 (whole stack #26-#31) + #23 + #24 + #25, SE submodule at our
  58c10d92 (bg3se#6 b6ecc190 + a raw input range check in BoundInput and a 0x40 launchOut in
  ProjectilePathFrom; branch bg3access-test2 in the submodule, not pushed). Our fixes on top:
  a click is no longer sent "where it lies" when RestCursor is refused (says CombatPointerCovered),
  a FireInputEvent that was not dispatched says CombatActionRefused instead of "Attacking";
  Polish drops the 3 deleted combat handles and gets the 2 film lines (75 still English); logs
  cycle 30 session numbers and parts are 128 KB. The #27 `not character` bug is already fixed
  later in the stack. Hidden enemies in the threat key, reach sounds and burst list are KEPT
  (player 2026-12-11: comfort first, judge after play). The Larian-cut combat wavs are kept for
  now (cutting at install needs Divine, wwiser and vgmstream); decide before a release.
  32 Lua tests, check-lua (79) and check-lang pass; SE builds (0 errors); installed with
  `just install` (SE dll hash matches the build, pak 02:59). Not yet played. Not pushed. Short notes posted
  on the player's word: #26 (to JeanStiletto: our fixes, #29/#31/bg3se#4 points) and #23 (to
  mojsior: Polish edits, 75 handles to translate). The installed game holds this test build.
- 2026-12-11, JeanStiletto's #32 (the whole party's sight + the people on the minimap, as
  seen) and #33 (U: who is around in groups, out of a fight too; Shift+U a list in the
  navigation menu; module a11y-world-field.lua) merged into `test/incoming-prs-2` (#33 holds
  #32, both on #31; no SE change). Our fixes: Polish drops CombatCounts/Nearest/Round and the
  stale "fight summary" label; keys.ru.md and README.ru.md say the new U; h.party() gives nil
  on an empty read, so U falls back to the scanner's party mark. 44 tests, check-lua (80),
  check-lang pass (Polish lacks 102); installed with `just install`. Not yet played. #32's question
  (minimap people also count as "seen ever", so the quest helper may name a character only ever
  seen as a minimap dot): KEPT as the author made it (player 2026-12-11: see in play first). Russian U line reads "2 Гоблин близко
  север" (compass word as is), judge by ear.
- 2026-12-11, on the player's word `test/incoming-prs-2` (796bb4e) pushed to glos-access/BG3Access
  as a branch, and the SE submodule's `bg3access-test2` (58c10d92) to glos-access/bg3se, so Alex
  can build it; main untouched on both (4386d8b), nothing on origin. glos-access/BG3Access has
  no PRs of its own; all come to origin. New and not yet reviewed: JeanStiletto #36 (installer
  updates itself, safer downloads, switches on SE logs and crash dumps, gathers them in a zip).
- 2026-12-11, on the player's word #36 reviewed and merged into `test/incoming-prs-2` (merge
  91735a7, clean; installer only, no Lua, nothing to `just install`). Read all of it: minidump
  offsets in StripDump match the format, the bundle's session parse fits our log names
  (log-%03d-<name>-<part>.txt), SE writes "Extender Runtime *.log" under %LOCALAPPDATA%\Larian
  Studios\Baldur's Gate 3\Script Extender Logs as the bundle expects. No bug found. Our fix: the
  self-update check in test-setup.ps1 matched only the English message (fails on Russian
  Windows). `just test-setup` (pwsh): 65 checks pass; Windows PowerShell 5 reads that file as
  cp1251 and fails the Cyrillic check at line 117, a matter of the shell, not the code. Not
  checked on a real machine: UAC, HKLM dump keys, a real swap of the exe. Points for later:
  LogRuntime makes SE write a log every session that nothing prunes; setup.txt names the hash of
  the Setup.exe built by `just release`, so a release must publish that very exe (rebuilding it
  changes the hash and every older installer then refuses the update). Pushed to glos only.
- 2026-12-11, JeanStiletto rebased #29-#33 (no new PR numbers; SE PRs unchanged, all in our
  submodule). Eight new commits: #29 c1f5169 ("Still on the way" only during a walk, answers our
  review); #31 4a16d83 ("The game has not readied X" instead of "refused", the cage case from our
  review), 793b594/312252a/0430c40/fd89866 (I on a breakable object with nothing readied attacks
  it, in or out of a fight; out of a fight "too far" says the distance and I again walks to the
  game's firing spot), fabcc98 (the party's own damage and misses read out of a fight),
  507a6a5 ("Nothing happened" after an accepted click that neither walks nor strikes).
  "Breakable" is only an item with Health and CanBeTargeted and no UseAction, CanInteract or
  CanMove, so crates and barrels that open stay the world's interaction. A plain merge of his
  rebased tip conflicts everywhere (new SHAs for the same changes): applied as cherry-picks (one
  conflict, FILM_AFTER beside WALK_RECENT in a11y-world-host.lua, both kept) plus a `-s ours`
  merge of his tip 630d4d7 so GitHub sees the stack merged. 44 tests, check-lua (80), check-lang
  pass (Polish lacks 106); installed with `just install`. Not yet played. New tester issues the
  same day: #34 (map layer active from the opening film to character creation), #35 (race and
  class details missing in CC), #37 (crash in CC and speech going silent), #38 (settings in the
  game's Accessibility menu).
- 2026-12-11, first live run of the test build, keyboard: "Camera is far away" said again and again,
  footsteps unheard. Probe (read-only): the camera's TrackTarget was Тав, but its TargetCurrent
  stood still at 116,28,470 with Тав at 151.6,26,434.9 (47.8 m), CameraMode 8, Zoom 3.5, for 8 s
  and then 4 min. A while later it was fine with no change from us: the camera over Тав (13 m,
  Zoom 12). Cause not found. Suspect, not proven: the mod's cursor keys W/A/S/D and the arrows are
  also the game's CameraForward/Back/Left/Right in the player's inputconfig_p1.json, so if a press
  reaches the game the view pans off and stays. The warning code (a11y-nav cameraTick, 25 m floor)
  is unchanged since 0.8.0. Next time: probe while it happens (probe-camera3.lua in A11y logs
  changes), and try W and Home. From the console the mod's modules are under Mods.BG3Access, not
  _G; Ext.Events.Tick:Unsubscribe(index) (Subscribe returns a number); the debug library has only
  getinfo and traceback. console-send.ps1 works through `powershell -File`, not `&` from pwsh.
  SOLVED the same evening: the game's edge panning. The Windows mouse pointer lay at 0,0 and the
  game's pointer (Ext.Graph.MouseOver MouseX/CursorX) with it; on keyboard and mouse the camera
  then slides up-left (-X, +Z with north up) about 45 m within 1.5 s each time it comes back to the
  character (probe-camera4, 3 min). The pad has no edge pan, so the player heard nothing wrong
  with it. Ext.Input.RestCursor moved only the game's pointer, and the game took the OS pointer
  back the moment it got focus again (t=70 s in the recording): no fix. SetCursorPos(960,324)
  moved the real pointer. The game's own switch: config.lsf `DisableEdgePanning` (0 here), menu
  Options > Game, "Перемещение камеры курсором" / "Edge Panning" (h1d070bc1g7d7cg4b4fg9938ga19da5b703bd).
  Not the PRs' fault. For testers on keyboard: the installer could set DisableEdgePanning=1 beside
  the mod policy in config.lsf (a game setting, ask the player first).
  Proven by experiment (player's idea), the mouse moved on a schedule (SetCursorPos) with the
  camera recorded: middle 45 s, camera still; top-left corner, camera slid to -35,+35 (46 m) in
  2 s, and again each time it came back; middle, it stayed where it was left (nothing brings it
  back but the character's own move); bottom-right corner, it slid the other way to +35,-35. The
  player switches the game's edge panning off.
  The game does not keep that switch (2026-12-11, Frida on CreateFileW and file times): toggling
  Edge Panning in Options, Game, then Back or Exit Game never writes config.lsf. Changing the
  music volume did write it (config.lsf and profile8.lsf at once, 22:13:49), and that save
  dropped the DisableEdgePanning entry. Written by hand as DisableEdgePanning=1, the game reads
  it: the menu and the live model say off (probe-edgepan.lua: GameOptions DataContext.Options,
  row EDGE_PANNING, Value false = panning off; the console needs "client" in the main menu).
  The mod's Enter on the tick box changes the model's Value, so the mod is not at fault. The
  player remembers the same for Input Mode in the old mod (back to hybrid every start).
  A real mouse click on the tick box, then Back, did not write config.lsf either (22:49), so the
  game, not the mod, skips the save. A later save (music volume, 22:43) wrote the edge panning as
  it was at that moment: off, by leaving the entry out, and off it stayed after a restart. So a
  missing DisableEdgePanning is off, the game's default; the player's old explicit 0 kept it on.
  Removal now switches it back on only when the record says it was 0. Not the Larian launcher:
  bg3_dx11.exe itself writes config.lsf (Frida). LariLauncher.exe crashes at each start
  (%LOCALAPPDATA%\CrashDumps, 19:52 and 21:44), the game runs on regardless.
  Known in public but rare: a GOG thread of 2024-11-29 ("'Edge panning' option resets on exit",
  vanilla game, other options kept) and a Steam thread of 2023-09-01 (controller-only mode set
  again every launch, a low-vision player). No cause or fix given anywhere; nothing names
  config.lsf. Workaround: change a setting that saves (music volume) after it, or write the key.
  Input Mode is not in config.lsf at all (not among its keys in the exe), so the game starts in
  Auto every time. Leads, untested: the command-line flag -startInControllerMode and the
  config key SteamDeckDefaultControllerMode. The player decided (2026-12-11) to leave Input Mode
  at Auto: the mod plays on the pad, and the player can pick a device in the menu.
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
- The mod is installed and loads from the player's usual shortcut (pak route: Mods\BG3Access.pak
  on in modsettings.lsx, no GustavX graft; loose Lua in `Script Extender\A11y`). Hot reload: `just push`; full rebuild and install with the game
  closed: `just install`.
- Goal list for the big live test: `ЦЕЛИ.txt` (goals 1-6 run in order; 7 needs the player
  in game; 8 is for Acts 2-3 later).
- Goal 1 done: the live test journal (`docs/playtest-journal.md`) and
  `tools/playtest-report.ps1`. Not yet seen in the running game.
- Goal 2 done: `tools/guide-coverage.ps1` (logic in `tools/guide-coverage.lua`, run by the
  tests' `lua-check.exe`) writes `docs/guide-coverage.md`. Baseline 2026-11-30, before goal 3:
  Act 1 587 objectives, 417 covered (71%), 170 with no source; Act 2 152 of 223 (68%);
  Act 3 215 of 322 (67%); 18 quests of unknown act (main and companion quests that span acts,
  no marker), 27 of 30 objectives blind. IGN Act 1 list (`tools/data/ign-act1.txt`): 42 of 43
  titles found (two by journal alias, a few by close wording); "The Scholar" is IGN's own page
  title. Goal 3 target: Act 1 objectives with no source at most 113.
- Goal 3 done: `tools/build-trigger-index.ps1` reads the journal's flag and book tables, the
  steps' own dialogue flags, journal procedures and subquest steps moved through the parent
  (see `docs/world-navigation.md`, "More targets from the story scripts"). Objects 69 -> 642.
  Act 1 objectives with no source 170 -> 108 (82% covered); Act 2 183 of 223 (82%); Act 3
  256 of 322 (80%). Not yet heard in play. Rebuilding takes about 10 minutes (9220 dialogues).
- Goal 4 done: a quest whose targets are all on another level leads to a found shrine there
  (fast travel) or to the nearest unexplored opening ("passage toward the target"); the area is
  named once visited. Script objects' levels come live from `Osi.GetRegion` on the server.
  Not yet heard in play.
- Goal 5 done: a quest row with no target says so plainly: in a fight "fight; when it is quiet,
  a target will appear"; otherwise "no target on the map" with the nearest unexplored place to
  walk to; a fully explored level sends to the journal. Not yet heard in play.
- Goal 6 done (2026-11-30): every check passes (30 tests, localization, Lua, coverage, report
  over the sample); the mod is installed (46 modules match, pak 19:38). The player's memo:
  `docs/playtest-plan.md` and `Documents\BG3 - памятка живого теста.html` (no spoilers).
  Next: the big live test; after it the player says "готово" and Claude runs
  `tools/playtest-report.ps1` and reads `docs/playtest-report.md`.
- 2026-12-12: read GO Mods' BG3 Access (gomods1/bg3, no licence; their site claims only the
  design ideas). What to take and how ours would be better: `docs/ideas-from-go-mods.md`
  (search horizon for long walks, jumps across gaps, detours round surfaces, a shut door on
  the only way, scene descriptions with their permission, signposts, credits, arrivals).
  Player's decision: study their code and rebuild the ideas in our own code, credit them in
  THIRD-PARTY-NOTICES.md for each idea taken; their description data only with permission
  (asked in https://github.com/gomods1/bg3/issues/1, posted 2026-12-12; no answer yet).
- 2026-12-12, built (tests pass, installed, not yet heard in play): (1) a failed route with
  ErrorCause 1 is asked once more with SearchHorizon 256000, the ground around the target too
  (`h.reach`, log `route-horizon`; GO Mods' measurement); (2) the unexplored places list
  (Unexplored > places; nameless unless the `placeNames` setting; interiors led to through
  their door; docs/world-navigation.md "Unexplored places"). To hear: a far quest target that
  said "no route" before, and the places list in act 1.
- 2026-12-12, the places list checked on the game's data (tests/nav-routes.lua): no place lacks a
  door chain except four story-only islands (Rivington jungle, the city's djinni lamp, the
  Nightsong's prison, the intermezzo), listed "no known way in". The door router is now one
  search for all goals (Nav.routesFrom, 50 times faster in the city), and regionOf no longer
  reads the previous level's portals right after a level change.
- 2026-12-12, built (tests pass, not yet heard): a shut door on the only way (GO Mods' idea):
  "route through a shut door, 20 m" instead of "no route", I walks up to it
  (docs/world-navigation.md "A shut door on the only way"). To hear: a target behind a locked
  door or a portcullis; read `route-door` in the log (CheckLockedDoors is a field of our
  extender's path request).
- 2026-12-12, built (not yet heard): routes off fire. The extender's player weighting dropped
  the surface cost it computed (upstream bug, also in Norbyte/bg3se); fixed in our fork
  (external/bg3se Ai.inl, not pushed), and out of a fight every route asks for it
  (docs/world-navigation.md "Routes off dangerous surfaces"). To hear: walk past a burning
  patch in calm; the log's lastPath shows weighted=true and the search time.
- 2026-12-12, built (not yet heard): jumps across gaps in the walk (GO Mods' idea, our code,
  lua/a11y-world-jumps.lua): with no route and no shut door, I walks to the edge of a gap the
  Jump can cross, puts the landing under the cursor, the player readies Ctrl+Z and Enter jumps
  (docs/world-navigation.md "Jumps across gaps"). To hear: the gap north of the Blighted Village
  windmill toward the Risen Road; read `route-jump` in the log (time and candidates).

## Decisions

- The old installer is gone (player's decision 2026-12-02): install.bat/uninstall.bat/
  status.bat, tools\install.ps1, the release ZIP and IExpress packaging, the one-line bootstrap,
  the PowerShell speech companion and PLAYING.md belonged to the pre-Alex design (official SE,
  controller interface) and never worked for testers. A new one-exe installer is to follow
  DragonAgeAccess\core\installer\setup.cpp (downloads the newest GitHub release, updates,
  removes) and must ship our SE build, Prism, the SE loader with DebugLoadSE and a prebuilt
  key rebinding. GitHub releases v0.1.0-v0.6.0 were deleted 2026-12-02 (their git tags remain).
- The testers' installer (2026-12-03): `tools/installer/setup.cpp`, one exe, admin rights,
  Russian or English by the Windows language. It downloads `BG3Access-<version>.zip` from the
  latest normal release (tag `v<version>`; `github.com/<repo>/releases/latest` redirect, REST
  as fallback) and installs the pak route: bin\ BG3ScriptExtender.dll, prism.dll and the proven
  loader DWrite.dll (sha 69352751...ec31, BG3SE-Updater-20261012; a foreign one is kept as
  .before-bg3access); DebugLoadSE, DisableUpdates, DeveloperMode=true (a developer SE build
  without DeveloperMode shows an "experimental version" error at the menu; CreateConsole is not
  set); Mods\BG3Access.pak on in modsettings.lsx; loose Lua and sounds in Script Extender\A11y
  (the bootstrap prefers loose files, so a stale set must not stay); the 15 game actions moved to
  Ctrl+key in inputconfig_p1.json, from the game's own defaults read out of Data\Engine.pak (LSPK
  v18, LZ4, no LSLib) when the player has no file: the result is byte-for-byte the file proven
  on the player's PC; `--skip-launcher` in Steam's launch options (asks; closes and reopens
  Steam). It removes what releases 0.1-0.6 left (GustavX graft, the speech companion task and
  Startup script). Needs the profile the game makes at its first start (else it says so and
  changes nothing). Warns when bg3.exe / bg3_dx11.exe differ from proven.txt (PE timestamp and
  size, taken from this PC by `just release`: their version resource is always 1.0.0.0).
  Everything it did is in `Script Extender\A11y\install.txt`; removal undoes exactly that.
- Release notes (player's decision 2026-12-12): English first and in full (what's new, install
  steps, removal, bug reports, thanks), because the release page opens on them for testers of
  every language. Under the English text one line "По-русски — в конце страницы, в блоке
  «Русский»." and at the end the whole Russian text inside `<details><summary>Русский</summary>`
  (a blank line after `<summary>` so GitHub renders the Markdown inside). The English is not a
  shortened summary of the Russian: both say the same.

- No spoilers (player's rule 2026-11-29): the quest helper names only what the party has
  seen; see `docs/world-navigation.md`, "Quest helper without spoilers".
- Enter on game controls clicks the game's own button (Ext.Graph.Activate); a command run
  from Lua with a string parameter was refused or ignored.
- `docs/playtest-report.md` and `docs/guide-coverage.md` are for Claude only (they name quests).
- Acts by level (QuestData.mk level names): TUT_Avernus_C prologue (with Act 1), WLD_Main_A and
  CRE_Main_A Act 1, SCL_Main_A and INT_Main_A Act 2, BGO, CTY, IRN, END, EPI Act 3. A quest
  with no marker takes its journal section's act, then its id prefix's.
- IGN blocks automated web search and fetch; its pages open in the built-in browser.
- The quest guide is its own key, Delete (player's choice 2026-11-30): it walks toward the
  selected quest target even out of sight, on the game's route, to the target or to the walkable
  ground nearest it (WorldHost.reach). I stays the standard "act on what is selected and seen".
  Delete in the game is only a second camera-rotate key (Q stays) and UIDelete in its screens.

- The first start (Eula.xaml, 2026-12-04): the body handle hb62d77f7... is only the title
  "End User License Agreement"; the page is that line, "By accepting, you agree to these
  terms and conditions.", ToSButton and PrivacyButton (open the browser) and AcceptBtn
  (CustomEvent OpenSensitiveSettings). Then SensitiveSettings -> NextButton -> GammaCalibration
  (or OpenHDR with HasHDR) -> AcceptButton OpenSplashScreen.

## Pitfalls

- PowerShell unrolls a one-element array returned from a function: `$x = F` gave a bare string
  and `$x[0]` its first letter. Wrap calls in `@(...)` (build-trigger-index's Split-Args, fixed
  2026-11-30). A variable typed `[xml] $doc` keeps the type: a later `$doc = JsonDocument` threw.

- A stray `types.py` in `%TEMP%` crashed every Python run from there (access violation via a
  frida import). `tools/check-lua.ps1` now writes its script to `build\` and runs `py -3 -P`.
- Client Tick and the console stall while the game window is unfocused: probes and reload
  acknowledgements wait until the player is back in the game.
- Never walk the Noesis tree without a seen-set and a node cap (a probe hung the game,
  2026-11-30).

## Test log

- 2026-11-30 night, path probes (server and client, read-only): ErrorCause 3 comes with found
  routes too, it is not a failure; ErrorCause 1 with 0 nodes is "no route". Lae'zel stands on a
  rock (heights 26.7 and 22.8 at her spot): every route to her failed, the ground under her
  routes (235 m, 116 nodes, 49 ms on the client). Along the straight line toward her, 4 m points
  route and 8-48 m points do not (rocks, a ravine): straight-line hops are a poor fallback.
  WorldHost.reach now tries the target, then every height under it, then rings of 1.5/3/5 m.
  Delete pushed live. The player's first Delete: route found (236 m), but the game refused the
  move order itself ("no executable action for target", ActAt's MoveTo task) for a point that
  far into unexplored ground. Now the order goes to the farthest point of the game's route it
  accepts (120/80/50/30/18/10 m of walking) and the walk goes on leg by leg from each leg's end;
  Shift+Delete stops (an order at the character's feet). Server Osi.CharacterMoveToPosition is
  NOT used out of combat: on a point it cannot reach it places the character there. Pushed live,
  not yet heard.
- 2026-11-30, second try: still nothing. The controller refused EVERY point, even 10 m away; no
  task got a non-negative priority (console: prepare ... preview=-1 running=-1, no candidate
  lines). Tav had never moved in this session; server says CanMove 1, no dialogue, no fight.
  Cause of the controller refusal unknown (as in the Avernus fight). Now, when the controller
  refuses, the server walks a leg of at most 40 m of the route with CharacterMoveToPosition,
  after routing to it again itself (complete route, ends within 1 m, at most 45 m walked), and
  logs any jump over 4 m per tick; Shift+Delete stops it with PurgeOsirisQueue (as the game's
  scripts do). Dry run: first leg 35.4 m, accepted. Not yet walked.
- 2026-11-30, third try, HEARD: Delete walked by the server leg (about 24 m in 7 s), Shift+Delete
  stopped it (PurgeOsirisQueue). No jump over 4 m logged. A companion quest with no target sent
  the guide to an unexplored place 31 m off: arrived (2 m), the companion 2 m behind (followers
  follow a server walk). I on a character still goes through the controller and worked (dialogue);
  the controller refuses only MoveTo (cause unknown). Closing the journal threw "visual child
  count of type BaseObject" in the graph walk: children() now reads nothing from such an object.
  Not yet seen: a whole multi-leg walk to the end.
- 2026-11-30, the walk to the first quest target: two server legs, then a dialogue on the way
  (the walk timed out 14 m short), then Delete again: arrived (2 m). A fight began during a leg:
  the character had 0 of 9 m on its first turn, and I on an enemy 1.6 m away said "too far"
  (the mod's route check refused before the game was asked). Fixed: a fight purges the leg on
  the server; the attack trusts the game's preview. The captive hangs in a cage whose weak bottom
  (S_CHA_CageBottom, Health 5, CanBeTargeted, no use action) the scanner left out and nothing
  could attack. Now fixed items with health that an attack can target are "objects, can be
  broken", aimed at like creatures; the server lets an attack strike such an object out of a
  fight (within 20 m) by Osi.UseSpell. Pushed live, not yet heard.
- 2026-11-30, the cage: Cleave (an area swing) reached the game (UseSpell on the weak bottom,
  logged by the game) but did no damage; the cage hangs about 4 m up. bg3.wiki "Free Lae'zel":
  with the guards gone, the floor breaks with any RANGED attack. The readied main-hand attack
  was NOT seen as readied when I was pressed (I went to the world interact instead), and
  Escape then opened the game menu, so the game had nothing readied either: activating
  Target_MainHandAttack from the action bar out of a fight may not ready it. Not explained yet.
  The player's rule: no protective limits on attacks (out of a fight any living creature may be
  attacked through a readied action, as in the game). Distance limit dropped too.
- 2026-11-30, why the main-hand attack was not readied: in the bar it is slot index 9 (not -1).
  Readying it (and Cleave) by UseSlotCommand from the console while the game window was
  unfocused set no ActiveSlot at all, so the game's readied state cannot be probed remotely.
  Now the action bar tells the combat layer what was chosen (combat.chose); when the game shows
  nothing readied, that choice counts as readied for 60 s, is announced "Aiming ...", is aimed
  with the scanner, and I uses it once through Osi.UseSpell (server). Backspace cancels it.
  Not yet heard. If the player hears "Aiming Main hand attack" and then the attack works, the
  game itself was not readying it; the open question is only why.

- 2026-12-01 night, the party died in a cave (read 2026-12-02 from combat-trace.txt, the
  journal, rooms and portal data). The door at (171.6, 21.3, 425.2) near the goblin-village
  rooms is a portal into region 23 of WLD_Main_A, arrival (-427.6, 21.4, -234.1); the way back
  is the stone sliding door (DOOR_Druid_Sliding_Stone_A, d03fc0d8) at (-421.0, 22.1, -235.7),
  8 m from the arrival point. The scanner lost it because V lists only exits of the cursor's
  room and the player's config has rememberSeen=false, so a door out of sight is dropped. The
  player then went to camp and back (t+37119..37565). Death: a server walk to "unexplored, room
  963, narrow passage" (t+37791) ran into a fire trap; Perception success and Tav's remark
  (text only) at t+37796, then "Статуя стража" shot the whole party every ~3.6 s for 25 s
  until all died. Nothing was spoken: readLog speaks the combat log only in a fight, and a trap
  is no fight. No walk checks hazards or stops on damage. The earlier "lost health in
  dangerous zones" left no trace (combat-trace.txt keeps only the last load).
- 2026-12-02, fixes for the cave (offline tests only, installed with `just install`, not yet
  heard): out of a fight the party's health is watched (members within 40 m) and a volley is
  said at once, interrupting: "Ходьба остановлена. Тав: минус 7, здоровье 5 из 12. Источник:
  <name>, <bearing>, <distance>" (source = the scanner item whose name the attacker's log line
  begins with; else the raw line). Statuses, "при смерти" and deaths of the party are said once
  per 8 s; a party check out of a fight and the remark within 3 s after it are said (log entry
  types now come with each line). A walk the mod started is stopped by harm, a check, or a
  newly listed trap within 20 m ("Ловушка: ..."); a walk begun within 10 s of harm is the
  player getting away and is not stopped. A route through a hazardous surface says "на пути:
  <surface>, через N"; stepping into one says "Вы стоите в опасной зоне: <surface>". Doors and
  exits are remembered even with rememberSeen off. A jump over 15 m onto a portal's far end
  saves the way back (A11y/way-back.json, per level); V lists it as "путь, которым вы пришли"
  wherever the cursor is, plus portal doors the party has seen within range ("ведёт из этой
  части местности"). Open: whether the guardian statue is in the scanner at all (if not, the
  source is said as the raw log line), and whether a hidden trap is listed before detection.

- 2026-11-30 evening, first live test: the quest row "Find a cure" offered "someone, talk"
  (Lae'zel, 160 m off, 25 m up; unnamed because the seen list started that day). I gave "no path":
  the game's path query found no route at all (ErrorCause 1, 0 nodes). Fixed: walk() now goes
  the farthest routable stretch of 40/30/20/12 m toward a far target ("Moving toward it; N left
  after this"). The journal file was playtest-session.jsonl with no times: SE's Lua has no
  os.date; times now fall back to t+seconds. Pushed live, not yet heard.

- 2026-11-30: action bar filters, tooltips, reaction switches, quest helper fixes pushed live;
  filters heard working; the rest not yet heard.

### 2026-12-12: mod windows (IMGUI) reader, stage 1, live in the game
- `lua/a11y-graph-imgui.lua` reads IMGUI mod windows (Trials of Tav, MCM) through the graph layer; host hooks in
  a11y-graph-host (modWindow), Ctrl+Tab switches windows (graph-nav). Found windows by scanning `Mods` globals
  (`Mods` itself, not rawget(_G) - that was the first live bug); bg3se `Ext.IMGUI.GetWindows` built, not installed.
- Speech order follows the drawn layout, regrouped: a control without its own label takes the text beside it
  (MCM); a text right after a control in the same cell and before the next separator is its description (Trials
  Config); a text over a paged list is a heading; headings are zones (Ctrl+Up/Down); one-page lists lose their arrows.
- Trials Config: Lone Wolf Mode was already on; "Reset Templates" is the last button of the Config tab.
- Trials buttons that seemed silent: the mod writes its result ("Templates reset") to a text line at the top of
  the window and clears it after 2 s; the reader now says that line when it changes (passiveSpeech).
- Alchemy page of the character panel (page 3, AlchemyPanel, template AlchemyPanelTemplate in
  Public/Game/GUI/Library/CharacterSheetTemplates_k.xaml, DC ls:DCAlchemy) is "page/unsupported" in
  a11y-graph-inventory. Data: Data.PotionRecipes/ElixirRecipes/GrenadeRecipes/CoatingRecipes/Extract*Recipes
  (Recipes, TotalCraftableRecipes), SelectedRecipe (Result.Item, BaseExtract, CanBeCrafted), ChangeSelectedRecipe,
  CraftItems, CreateExtracts, ToggleHideAvailableRecipes; groups expand with ExpandToggle. Not yet built.
- MISTAKE 2026-12-12: a probe that recursed the WHOLE UI root (Ext.Graph.Children, depth 40, no visibility or
  count cap) from a Tick hung the game for minutes (not responding). Probes walk from a widget the host lists, with
  a count cap and visibility pruning, as the host's own walk does.
- Alchemy page BUILT and checked live 2026-12-12 (probe with CanOwnInput patched): groups are expandable rows
  (ExpandToggle; opened by SetControlValue IsChecked - a raised click did nothing), recipes under them with
  "new"/"missing ingredients", chosen one selected; a recipe is chosen with RunCommand on its row Button
  (Activate chose nothing). Crafting side: result, ingredients joined ("Salt: X, 0/1"), Create item / Create all.
  Not yet heard by the player; extract popup (IngredientsListBox) untested.
- Console probes: `console-send 'client'` before each probe; the console was left in server context once and
  Ext.Graph read nil there.
- Trials facts for the player: currency after each fight = max(RogueScore/2, kill score x (5 - rounds over the
  scenario's length, min 1)); Unlocks cost 10..2000. Enemies spawn at map spawn points, pulled closer only when
  over 40 m from the party, so often out of the 18.5 m sight. Player.Notify lines: "Round N", "Enemy X spawned",
  "N enemies left", "Teleporting back to camp in N seconds".
- Pad alchemy (Alchemy_c, AlchemyPanel_c.xaml, ContextName Alchemy) added as a followed screen in
  a11y-graph-inventory (alchemyPad): groups RecipesExpander/ExpanderButton, recipes EntryRoot, the focused
  recipe (SelectedRecipe) says ExtractAndCrafting's words as its reason; ExtractAll, IngredientsListBox picks,
  Filters switches, Hints prompts. Offline test only (graph-follow-inventory); not yet heard on the pad.
- Crafting test kit (templates, from Ext.Stats): Potion of Healing = ALCH_Extract_RoguesMorsel
  d85f7014-8063-4eaa-a904-f51cbf59cff6 ("Соли зонтика воровского") + any suspension, e.g. ALCH_Extract_Mergrass
  d08620da-0fa0-413a-88e7-631f901c568e; raw ingredient to extract: CONS_Mushrooms_RoguesMorsel
  a09f8033-f5d8-44de-97ad-09499d967989. Give with server `Osi.TemplateAddTo(tpl, character, n, 1)`.
- Live 2026-12-12 (log-014): keyboard alchemy groups "unavailable" - SetControlValue on the ExpandToggle's
  IsChecked returned false (Nullable<Bool>), while Activate (the click) now toggled it; the group opens by click,
  then by value. Recipe choice by RunCommand works (selected and the craft side drawn a few ticks later).
  "Create item" enabled with the ingredients. Extract all stays (0): the CONS_Mushrooms_RoguesMorsel I gave is not
  taken as extractable; ALCH_Ingredient_Part_SpiderGland 1db12e7c-e88b-4151-af11-4e2010ef319d given x2, count still
  (0) while the panel stayed open - recheck after reopening.
- Extract all (0) solved: every IngredientsToExtract ItemCombination (SharedDev ItemCombos.txt, 63 of them) takes
  THREE of the same ingredient (Object 1..3); no class or skill requirement in the data. Gave a third spider gland
  and Rogue's Morsel (now 3 each).
- Pad quick menu d-pad steps (2026-12-12, experimental, offline-tested): live probe set MenuRadial.SelectedIndex
  by SetControlValue with the stick centred - the game kept it 120 ticks and the follow spoke the item. Snapshot
  padStep "quick/step" (a11y-graph-combat), H.perform lets action "step" through on a followed screen, nav claims
  the d-pad there (up/left back, down/right on, wraps). Not yet heard: whether the game's A opens the item set this
  way. Roll back: remove padStep in inspectQuickMenu.
- Item banner: several items at once are one NewItem banner the game itself words "Получены предметы: 2" with no
  names (heard 2026-12-12); the mod reads it whole.
- Pad action wheel (2026-12-12, offline-tested): the game lets go of HotBarRadial.SelectedIndex set by us within
  ~10 frames (stick centred), so no padStep there. The page's ItemsSource read as no list live (only the pointed
  slot known); the page's own HotBarRadial (inside HotBarList.Tag, an ls.PageView) holds 12 LSRadialListItems,
  DataContext = slot. Now: padBrowse "slots" walks the graph's cursor (empty slots left out; left/right too),
  padUse claims A once the d-pad moved. Set SelectedIndex + TapPad(A) did nothing live: the wheel's A is the hidden LSButton UseSlotBinding, UseSlotCommand(ActionRadials.Tag), Tag nil with the stick centred. Now "use" runs the widget DataContext's UseSlotCommand:Execute(slot) itself.
  Stick moving again returns the cursor and A to the game. Not heard live yet.
- Pad wheels heard working 2026-12-13 (quick menu and action wheel by d-pad, A uses). Back on a d-pad-reached
  wheel slot opens the mod's reader (no pin: nothing is under the stick). Added 2026-12-13: walk to cursor (Backspace) on B+RT always;
  quest guide (Delete) on Back+RT only while the quest helper is "lead" (else unbound, entry.lead). No stop chord:
  the left stick stops every walk (a11y-pad onAxis, the player's choice). Still free: Back+LT, Back+d-pad.
  Both chords heard working 2026-12-13 (log-021: guide x5, log-022: B+RT walk through a door); a far route
  freezes ~1.6 s while route-door searches (keyboard too).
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
- 2026-12-13, live route measurements (WLD_Main_A, open ground near (89, 12, 443); probes A11y/probe-routes.lua,
  probe-async2.lua): far routes of 115-246 m found in 5-34 ms at once; a failing one (ErrorCause 1, horizon
  256000 spent) costs 67-97 ms each, so the ~1.6 s freeze is the sum of the retries (long horizon, heights
  under, rings), not one search. IsBidirectionalSearch and the click's fall costs changed neither time nor
  route here. A request from the pool keeps the last user's fields (IsBidirectionalSearch true once, false
  the next; SearchHorizon2 5971 left over), and ErrorCause/DestinationReached are stale on success (3).
  Checkpoints carry the game's climb/drop bits (Flags & 2, & 4; MazzleLib Analyze.lua) on far routes.
  Ext.Level.BeginPathfinding(entity, target, callback) works: the game's own search, spread over frames
  (246 m: 7 frames, 215 ms; failing: 19 frames, 666 ms; longest frame 34 ms, no freeze), same 229 nodes.
  Fork caveat: PathfindingSystem::Update releases the path before the deferred callback runs (Level.inl),
  so the callback reads a freed pooled path (InUse=false, data intact so far). Not yet used by the mod.
- 2026-12-13, quest_state.json is one file for every save: a Trials save's "last" quest (Gale, "Найти
  Сердце Абсолют") was spoken on loading the story save. To fix: keep it per playthrough.
  Fixed the same day: A11y/quests-<lowest Avatar uuid>.json per playthrough (Nav.questStoreLoad,
  tests/nav-quests.lua); the old shared file is no longer read. Player's load: no Gale quest heard.
- 2026-12-13, the guide's fallback: async does not help (25 searches at once took 492 frames, 16.5 s), so
  h.reach makes one wide search (CloseEnoughMax max(near, 6)) in place of heights and 25 rings; the rings
  run only when that search fails in under 10 ms (off the grid), within 0.3 s. Live: no-route targets
  0.21-0.24 s (were 2.1-2.7 s), far routes 10-40 ms. h.path sets IsBidirectionalSearch true,
  SearchHorizon2 0 and SearchHorizon 32000 on every pooled request. The fork's Level.inl now releases an
  async path after its callback (built, not installed: the mod does not use async).
- 2026-12-13, End (pad: View + left trigger), "how far is left" (howFar, the player's wish): the walk's
  target while walking (walkWatch.goal), else the scanner's selection; the route from the character, then
  direction and straight distance. The scanner measures from the cursor, which stays put during a walk
  (why it said 157 m all the way). Player's test: works (23 presses in the logs).
- 2026-12-13, released v0.10.1 on the player's word (fixes: guide fallback, quests per playthrough, End).
  9bd91d9 "Release 0.10.1", tag pushed to origin and upstream; release on blindadventurer/BG3Access (latest):
  zip 20856735 B, Setup.exe 1.6 (912384 B), BG3Access-diagnostic.bat. Checks: 48 tests, check-lang OK,
  test-setup all pass. Setup.exe /check not run here: it needs elevation (a UAC prompt). SE submodule
  glos-access/bg3se bg3access-test2 (eee5efde). `just install` done with the game closed.
- 2026-12-13, a tester could not reach the level-up without OCR. Cause: the game has no key for it
  (HotBarLevelUpButton, StartLevelUp, shown only with a level to take, out of combat, alive); the
  keyboard's portraits are mouse-only and the Tab bar did not list the button; no notice says a level
  is ready. The level-up screen itself is read (a11y-graph-character) but was never walked whole on
  the keyboard (feats, ability editor, spell replacement unheard). Merged on the player's word
  (main 7fe81bf, pushed to origin and upstream): JeanStiletto's #41 (level-up button after the
  Character Sheet button in the Tab bar's Character stop; the sheet button says "Character Sheet, I";
  the keyboard stats column as a layer page "Character Sheet" after Inventory), #42 (the bar's lock and
  rows stop removed) and #43 (a BG3Access tab in the keyboard Options: navigation, key bindings, audio
  glossary of 44 sounds; Ctrl+Shift+M opens the same pages; "Restore navigation defaults" no longer
  resets keys). 48 tests, check-lang OK, every glossary sound file present; `just install` done.
  To hear: a character with a level ready -> Tab, Character stop, "Level Up", Enter, the whole
  level-up to Accept. Open on GitHub, unanswered by us: issue 34 (cutscene with an active map layer),
  issue 37's question (describe everything in character creation), issue 39's (letters by d-pad),
  gomods1/bg3#1 (they allow use with credit, ask to share progress). Not done: a notice when a level
  becomes available (keyboard players only learn it from the bar).
- 2026-12-13, the player's first keyboard level-up (Tav, Barbarian 1 -> 2, Trials of Tav save): reached
  through #41's Tab-bar button; one tab, no choices, "every choice is made" said. Probe of the live
  screen found: the primary ability as a row of its own, the HP strip as "28, 37", section captions
  read as rows, and "Character features" (DataTemplates_k ToggleFeaturesButton, h2e7c9702, a toggle
  that hides the list below) taken for a dead row. Now: the primary mark joins its ability ("Сила 17,
  Основная способность"), HP "с 28 до 37" (HealthFromTo), captions (h7d02199d cantrips, h2975f9c0
  spells, h7ba895aa actions, hbdc95889 Умения, h4c3d6eac class features) and the toggle are headings
  (role String). Pushed live and seen in a probe.
- Same day, experience: the mod said XP only from the overhead "+N" (on screen only) and from log
  lines inside a fight; out of a fight VMXpGainedEntry was dropped, so Trials' reward after a fight
  (AddExplorationExperience 100 + kill score x 10; kill XP is ServerExperienceGaveOut, tiny for weak
  foes) went unsaid. Now every XpGained log line is said, the same amount to several members said
  once ("Опыт: по 36 каждому из 4"), the overhead Experience line skipped (a11y-notices
  OVERHEAD_ELSEWHERE), and "<name> может повысить уровень" once per member when AvailableLevel >
  EocLevel (combat-host h.levels, polled each second; said at the first look after a load). Tests and
  check-lang pass; pushed live, XP not yet heard. The party there: all four at level 1 with 2 available.
- 2026-12-13, "Основная способность": the game's English is "Primary Ability" (h6836c376), and its
  Russian translation is inconsistent - rules texts say "характеристика" (Ability Check, Score,
  Modifier, Improvement), UI captions "способность" (Primary Ability, Spellcasting Ability, the
  Abilities caption). The player chose: only the level-up's primary mark, which the mod joins to its
  ability, is said in the mod's words (SheetPrimaryAbility, "основная характеристика", as the #41
  sheet says it); every other game text stays as the game shows it. Seen live in a probe.
- 2026-12-13, Gale's wizard level 2 (tabs: New level, Subclass, Spells 0/2, Prepare 5/5): the
  chosen-spell slots were heard as bare "Пусто" under "Выбор", the lists' headers "Выбрано" and
  "Доступно" stood as loose description rows, and the selector's caption "Заклинания" four times
  (sub-tab, sub-panel, over each list, some with a tooltip). Now the headers are only the zones'
  names, a caption with no value said before in the same stop is dropped (plainSeen), and Tab into a
  stop names the zone the cursor lands in when the snapshot sets zoneOnEntry (only the character
  screen's spell lists; the action bar is unchanged): "Выбор. Выбрано. Пусто, 1 из 2". Seen live in
  a probe; the Tab line itself not heard yet. "Gift of Alacrity" and "Magnify Gravity" come from the
  player's Spells of Exandria mod, which has no Russian text.
- 2026-12-13, F1-F4 felt seconds slow: the name is said in the frame ClientControl changes
  (probe-switch), but the world layer took the switch for a new place - h.scene is level/character,
  and a scene change dropped sight, every kept fact and route, the shroud cache, the unexplored
  search and its reach verdicts, the doors and story items; the 15 m jump check also compared two
  characters and wrote a false way back. Then the opening search's 29 routes (1.7 s, one route 25
  to 45 ms, never cut) ran again at ~30 ms nearly every frame. Live with probe-frame / probe-wrap
  (A11y/, Tick handlers timed through a wrapped Ext.Events.Tick:Subscribe, then `just push`):
  world-ui tick 100-600 ms of each second, frames of 150 ms. Now: h.level keys the level's caches
  (shroud, frontier, doors, story items), a switch on the same level forgets routes only
  (forgetFacts(nil,true)); the jump check needs the same character (lastPositionId); a background
  frame that runs over rests until the overrun, spread at WORK_BUDGET over 16 ms frames, is paid.
  Also seen: a11y-startup reader.tick ~146 ms a scan on the loading screen (only while loading;
  open). Heavy Rain in the background: 6 % CPU, 1 % GPU, not a cause. Not yet measured after.
- 2026-12-13, code review (high, 4052eaf..60526b0, 10 findings) fixed: XP lines merge only when
  every line of an amount names another member (two kills in one poll said as the game says them);
  "can level up" only for party members within 40 m (a camp companion holds PartyMember; none in
  this save to see live); reach verdicts and the unexplored search kept per character
  (h.reachableBy, h.frontierBy, h.frontierWho), given back on switching back; the background rest
  capped at 500 ms and cleared with no jobs; a dropped repeated caption gives its tooltip to the
  one kept; "Selected"/"Available" dropped only in gameplaySubPanel; the primary mark is always
  SheetPrimaryAbility (exception written into AGENTS.md); the playtest flush keeps its Tick id in
  _G.A11Y_PLAYTEST_TICK (two old copies from earlier reloads stay until the game restarts); the
  startup reader looks once a second at a screen already said. Probe after push: levels lists the
  four, all level 2.
- 2026-12-13, second review (high, 4 findings) fixed: "can level up" takes its members from the
  party's own view, me.PartyMember.Party.PartyView.Characters (live: the four portraits, in their
  order; one View for user 1; PartyComposition absent), the 40 m test only when that view is
  missing; whether a camp companion is left out of PartyView is still to see live with one in
  camp. A hot reload first saves the old journal's unsaved lines (_G.A11Y_PLAYTEST_FLUSH). After
  F1-F4 the previous character's unexplored openings are shown until the new one's search ends
  (h.frontierBorrowed). New combat test of h.levels.
- 2026-12-13, third review (high, 2 findings) fixed: a character's kept unexplored search is
  looked up whenever the kept one is not its own (F1, F2, F1 before the second search ended
  started a new search for the first and dropped the second's). A running search keeps its own
  character's verdict table, taken at its start, and goes on through a switch; a clear of the
  ways (door event, the layer acting, forgetFacts) bumps h.reachEpoch, which ends it, and now
  clears every character's verdicts (h.forgetReach). Harm out of a fight (h.party) takes the
  party from PartyView as h.levels does (shared partyMembers); live: both list the four.
- 2026-12-13, control review (high, 1 finding) fixed: forgetFacts (a dialogue's or a fight's
  end, a jump) clears only the verdicts; the characters' kept searches (h.frontierBy,
  h.frontierBorrowed) stay as the selected one's does, refreshed once stale, dropped on a level
  change in h.frontier. Four reviews today: 10, 4, 2, 1 findings.
- 2026-12-13, fifth review (high, 1 finding) fixed: a level change in h.context drops every
  character's kept search (h.frontierCache, h.frontierBy, h.frontierBorrowed); h.frontier saw the
  old level only through the selected one's search. Reviews today: 10, 4, 2, 1, 1 findings.
- 2026-12-13, released v0.11.0 on the player's word (number over 0.10.2: keyboard level-up, level-up
  page read, XP and "can level up", character sheet, mod settings in the Options, F1-F4 speed).
  547f7de "Release 0.11.0", tag pushed to origin and upstream; release on blindadventurer/BG3Access
  (latest; /releases/latest redirects to it): zip 20886749 B, Setup.exe 1.6 (912384 B, sha256
  20f1d99d..., the one setup.txt names), BG3Access-diagnostic.bat (same as 0.10.1's). Checks: 48
  tests, check-lang OK (Polish lacks 121), test-setup all pass, the zip's 51 Lua files match the repo.
  Notes EN first, RU folded. docs/keys.ru.md mentions the BG3Access tab since 42786de; docs/keys.pl.md does not yet in the Options.
- 2026-12-13 GO Mods' passages checked live (docs/ideas-from-go-mods.md, "Checked live"): the game
  routes through a passage with `CanUsePortals` for 1-2 of 11 near Tav, our PortalData knows all
  11; the move order goes through a passage the game routes through (proven once after a cutscene
  spoiled the first two tries). Candidate feature: portals in h.path, and using the passage item
  for the rest.
- 2026-12-13 Passages in the mod's walks (docs/world-navigation.md, "Passages on the way"): h.path
  allows portals out of a fight; the walk uses passages the game does not route through
  (setting usePassages, on), reads their size conditions and locks. Found on the way: the server
  never wrote the level index's "#level" line, so the client discarded every index since
  2026-08-06, and the index kinds were English on the server; both fixed. Not yet heard: a
  passage crossed by the walk itself and the walk on from the far side.
- 2026-12-14 The walk jumps itself (setting autoJump, on; docs/world-navigation.md "Jumps across
  gaps"): heard north of the windmill, the jump and the walk on to the goal. Hops now fan out
  and go on after a stall; a cursor walk kept its first hop's end as its goal (fixed). The game's
  move order to an edge once wandered 90 s where the route was 24 m: a walk gone over twice its
  route now goes on in 15 m legs of the mod's own route (not yet heard). h.path starts at the
  entity's position, not at `from`.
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
- 2026-12-14, merged PR #44 (JeanStiletto: the dialogue history reads again; a text block bound to
  a plain string no longer raises in the extender's __eq) and PR #46 (mojsior: Polish for the
  0.12 lines, keys.pl.md) as merges a7470ff and 4ecc570 on main, after installer 1.7. 48 tests,
  check-lang OK, `just install` done. Not pushed; the player wants one release for these and the
  installer once the rest is sorted. The history fix was heard by its author, not by the player.
- 2026-12-14, released v0.12.1 on the player's word, no posts (installer 1.7 for Trials archives,
  #44 dialogue history, #46 Polish). 1836ebc "Release 0.12.1", tag on origin and upstream;
  release on blindadventurer/BG3Access (latest; `Setup.exe /check` from GitHub found and unpacked
  it): zip 20908527 B, Setup.exe 1.7 (934912 B, sha256 0fbdafb1..., the one setup.txt names),
  BG3Access-diagnostic.bat. Same DLLs as 0.12.0; 48 tests, check-lang OK, test-setup all pass,
  the zip's 51 Lua files match the repo. GitHub shows #44 and #46 merged. Issue #45 left open:
  the player is unsure what the tester wants.
- 2026-12-14, handles of any shape (ecce4d2, issue #45): every handle check wanted Larian's
  h+8hex+g, so a class mod's handles ("he49c8d7b6c5c4288b3e0ab938aaa92d3be73") were read out
  as hex. Now one check by letters and length (Lang.isHandle; local copies where Lang may be
  absent) in graph-host text, pad loca, model, startup, combat-host, nav-server, nav ready
  prompts and Lang.t. Tests in graph-ui and localization; 48 pass, installed. Not heard: needs
  the Marksman mod. Open issues checked against the code the same day: #34 (film) fixed by
  bec5161 in 0.9.0 and seen in a tester's 0.12.0 log ("Идёт видеоролик; Escape пропускает его");
  #35 and #37 fixed by #40 in 0.10.0 (#37's question "describe everything in CC" stays open);
  #38 done for the keyboard (BG3Access tab in Options, #43, 0.11.0), the pad opens the mod
  settings with B + Start but not from the pad's Options; #13 not done (stable numbers wait for
  a room map); #45: the keyboard reactions page reads both switches with their state since
  2026-11-30, the pad's Reactions tab ("Opportunity Attack, Cost:, 1 of 13") does not. None of
  these was answered on GitHub: the player consults Jean and Alex privately first.
- 2026-12-14, on the player's word: answered and closed #34 (film fixed in 0.9.0), #35 and #37
  (fixed by #40 in 0.10.0; #37's question answered: appearance choices not described yet, the
  game names them only "Head 1..", on the list after gameplay). Open: #13, #38, #45.
- 2026-12-14, pad reactions (issue #45): the controller Reactions tab (Reactions_c.xaml
  InterruptItemTemplate, rows FocusableContent with DataContext ls:VMInterrupt) drew switches and
  price as icons, so a row was "Opportunity Attack, Cost:, 1 of 13". Now label = name, value =
  on/off + ask first/automatic (+ unavailable when CanUse is false), reason = "Cost: <names>"
  from Costs (ls:VMActionResource Name, MaxValue when over 1, Level as "level N"; none = the
  game's "Free"). A (UIAccept, ToggleEnabled) and X (UICreate, ToggleAsk) change it; only the new
  state is said. The keyboard page's on/off switch got the same price. Game XAML re-unpacked to
  the session scratchpad (gui/) with Divine -x "*/GUI/*.xaml". Offline test only; not heard.
