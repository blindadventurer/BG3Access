# First start, the mod policy, config.lsf and testers' silent starts

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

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
