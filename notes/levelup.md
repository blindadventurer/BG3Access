# Level-up, experience and the character sheet

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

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
