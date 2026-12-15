# Camera far away: the game's edge panning, config.lsf, Input Mode

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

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
