# Trials of Tav

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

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
- Trials facts for the player: currency after each fight = max(RogueScore/2, kill score x (5 - rounds over the
  scenario's length, min 1)); Unlocks cost 10..2000. Enemies spawn at map spawn points, pulled closer only when
  over 40 m from the party, so often out of the 18.5 m sight. Player.Notify lines: "Round N", "Enemy X spawned",
  "N enemies left", "Teleporting back to camp in N seconds".
