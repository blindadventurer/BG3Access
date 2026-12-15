# Combat: action bar, attacks out of a fight, reactions

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

- 2026-11-30: action bar filters, tooltips, reaction switches, quest helper fixes pushed live;
  filters heard working; the rest not yet heard.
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
- 2026-12-14, pad reactions (issue #45): the controller Reactions tab (Reactions_c.xaml
  InterruptItemTemplate, rows FocusableContent with DataContext ls:VMInterrupt) drew switches and
  price as icons, so a row was "Opportunity Attack, Cost:, 1 of 13". Now label = name, value =
  on/off + ask first/automatic (+ unavailable when CanUse is false), reason = "Cost: <names>"
  from Costs (ls:VMActionResource Name, MaxValue when over 1, Level as "level N"; none = the
  game's "Free"). A (UIAccept, ToggleEnabled) and X (UICreate, ToggleAsk) change it; only the new
  state is said. The keyboard page's on/off switch got the same price. Game XAML re-unpacked to
  the session scratchpad (gui/) with Divine -x "*/GUI/*.xaml". Offline test only; not heard.
