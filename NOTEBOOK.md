# BG3Access notebook

The project's memory between sessions: a short summary (split 2026-12-16) of the state of the
work, decisions, pitfalls and open questions; details and history by topic in `notes/` (index
below); design docs for players and developers in `docs/`. Replace stale lines.

## Game and install

- Game: Baldur's Gate 3 (Larian). Build played and proven: 27290467 (bg3.exe 6aff07e4), 2026-12-14 (notes/installer-releases.md, v0.12.0); a tester's v4.76.31.656 was older than the proven 4.78.54.485 (same file, 2026-12-14).
- The mod: Lua on our build of the BG3 Script Extender (submodule external/bg3se, branch bg3access-test2 on glos-access/bg3se), speech through Prism. Repos: upstream glos-access/BG3Access is the main one since 2026-12-18 (player's decision with Alex: releases are built there by Actions, README links and the installer point there); origin blindadventurer/BG3Access is a copy kept in step, where the open outside PRs #47-#51 still live. Push to both; push or post only on the player's word.

- The mod is installed and loads from the player's usual shortcut (pak route: Mods\BG3Access.pak
  on in modsettings.lsx, no GustavX graft; loose Lua in `Script Extender\A11y`). Hot reload: `just push`; full rebuild and install with the game
  closed: `just install`.

## Stages (where the work stands)

One short line per area; the details and history are in the notes file named.

- 2026-12-02: harm out of a fight, trap and hazard warnings, the way back through a door
  (notes/hazards.md). Installed; waits for the player's live test.
- Goal list for the big live test: `ЦЕЛИ.txt` (goals 1-6 run in order; 7 needs the player
  in game; 8 is for Acts 2-3 later).
- Releases: latest v0.12.1 (2026-12-14, installer 1.7, on blindadventurer). From now on a tag pushed to glos-access builds the release there (Actions, `.github/workflows/package.yml`); every push to its main updates the `dev` prerelease. Before a release: `just prove` after the test run, commit proven.txt. The first release there must also go to blindadventurer with installer 1.8, so installers 1.7 update themselves to the one pointing to glos-access (notes/installer-releases.md, 2026-12-18). After it on main, not released: handles of any shape (ecce4d2) and the pad's Reactions tab read (offline only). notes/installer-releases.md, notes/github.md, notes/combat.md.
- First start: a Larian mod policy at 0 is proven to keep every mod from loading (installer 1.2 accepts it on the player's yes); why some testers' first start was silent is still open. notes/first-start.md.
- World navigation (quest guide on Delete, walks on the game's routes, places, shut doors, passages, jumps): built, partly heard (the walk's own jump heard 2026-12-14). notes/navigation.md; design in docs/world-navigation.md.
- Quest helper and guide coverage: goals 1-6 of the big live test done 2026-11-30. notes/quest-guide.md.
- Harm, traps and hazards out of a fight: built 2026-12-02, waits for a live test. notes/hazards.md.
- Level-up, XP, "can level up": keyboard level-up heard 2026-12-13. notes/levelup.md.
- Mod windows (IMGUI), alchemy, pad wheels: pad wheels heard 2026-12-13; alchemy checked live in parts (log-014). notes/screens.md.
- Trials of Tav for testers: the set and the installer's Trials choice built. notes/trials.md, notes/installer-releases.md.

## Notes files

Read the notes file of a feature before working on it; search all of notes/ (and docs/) before calling something unknown.

- notes/installer-releases.md: the testers' installer from 1.0 to 1.7 (launcher shortcut, Trials archives, 7-Zip and WinRAR), every release v0.7.0 to v0.12.1 with its checks, a tester's log bundle of 2026-12-14 (7z on Windows 10, an old SE crash dump).
- notes/first-start.md: the first start's pages (Eula, SensitiveSettings, gamma), the Larian mod policy in config.lsf (proven cause of a mod that never loads), installer 1.2's policy step, testers' silent starts, the limits of scripted restarts.
- notes/github.md: outside PRs (JeanStiletto, mojsior) reviewed and merged, test branches, the SE fork's branches on glos-access/bg3se, GitHub issues and where each stands.
- notes/navigation.md: the quest guide's walks (Delete, Backspace, I, Shift+Delete), server legs, route horizon, places and their points, shut doors, routes off fire, jumps, passages, hops, route timing, the F1-F4 world layer caches and the code reviews of 2026-12-13.
- notes/quest-guide.md: the quest helper's rows and targets, goals 1-6 (live test journal, guide coverage, trigger index, targets on other levels, rows with no target), quests kept per playthrough.
- notes/hazards.md: the party's death in the cave (2026-12-01) and the fixes: harm said out of a fight, walks stopped by harm or traps, hazardous surfaces, the way back through a door.
- notes/combat.md: the action bar's filters, attacks out of a fight (the cage, a readied attack the game does not show), the pad's Reactions tab.
- notes/camera-edge-panning.md: "Camera is far away" solved as the game's edge panning, how config.lsf keeps (or drops) DisableEdgePanning, Input Mode at Auto.
- notes/trials.md: how Trials of Tav starts and asks, the main menu freeze with its set on (MCM lock, SE fix), facts for the player (currency, spawns).
- notes/screens.md: the IMGUI mod windows reader (Trials, MCM), the alchemy page (keyboard and pad), the crafting test kit, the pad's quick menu and action wheel, item banners, pad walk chords.
- notes/levelup.md: the keyboard level-up (PRs #41-#43), the level-up page read, XP and "can level up", the primary ability wording, spell selection lists.
- notes/test-log.md: one line per in-game test from 2026-12-16 on; earlier tests are in the topic files under their dates.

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
- 2026-12-10, players complained the README was uninformative. Rewritten for players in English
  and Russian (README.md, README.ru.md): what it does, requirements, installer, update and
  removal, first steps, known problems, reporting, thanks. Full key lists docs/keys.md and
  docs/keys.ru.md, checked against lua/a11y-world-keys.lua, the combat and graph code and the
  localization labels. The developer part moved to docs/development.md. Thanks: Wrath Access is
  Bradley Renshaw's (now Darkvision, bradjrenshaw/darkvision-wotr), not Alex's; WH40KRTAccess
  is alex19EP's. Not confirmed: whether the name field typing bug is still there (listed as a
  known problem). Keep all four player pages in step when keys or the installer change.
- 2026-12-12: read GO Mods' BG3 Access (gomods1/bg3, no licence; their site claims only the
  design ideas). What to take and how ours would be better: `docs/ideas-from-go-mods.md`
  (search horizon for long walks, jumps across gaps, detours round surfaces, a shut door on
  the only way, scene descriptions with their permission, signposts, credits, arrivals).
  Player's decision: study their code and rebuild the ideas in our own code, credit them in
  THIRD-PARTY-NOTICES.md for each idea taken; their description data only with permission
  (asked in https://github.com/gomods1/bg3/issues/1, posted 2026-12-12). Answered the same day
  by Oriol Gómez (ogomez92, author of their commits): use the descriptions, ideas and code with
  credit; they added an MIT licence 2026-12-13 and asked us to share progress with them.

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
- MISTAKE 2026-12-12: a probe that recursed the WHOLE UI root (Ext.Graph.Children, depth 40, no visibility or
  count cap) from a Tick hung the game for minutes (not responding). Probes walk from a widget the host lists, with
  a count cap and visibility pruning, as the host's own walk does.
- Console probes: `console-send 'client'` before each probe; the console was left in server context once and
  Ext.Graph read nil there.

## Open questions

- Why some testers' first start is silent with no mod policy at 0 (notes/first-start.md).
- GitHub issues still open: #13 (stable numbers wait for a room map), #38 (the pad cannot open the mod settings from its Options), #45, #50 (Options tab place on pad vs keyboard, pad bindings page). Open PRs #47 (French), #48 (background skills), #49 (spell targeting): notes/github.md.
- Installer 1.7's WinRAR route is untried (notes/installer-releases.md).
- The startup reader's tick of ~146 ms on the loading screen (notes/navigation.md, 2026-12-13 F1-F4).

## Player's wishes and test plan

- Goal list for the big live test: ЦЕЛИ.txt; the player's memo docs/playtest-plan.md.
- Each notes file marks what is built but "not yet heard" and what to hear; group those into one live pass.
- Route beacon for walking with the pad's stick: a looping sound on the next turn of the game's
  route, not on the target (Discord wish, 2026-12-16; not started). notes/navigation.md, "Route beacon".
