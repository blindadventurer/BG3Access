# Quest helper, guide coverage and the live test journal

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

- 2026-11-30 evening, first live test: the quest row "Find a cure" offered "someone, talk"
  (Lae'zel, 160 m off, 25 m up; unnamed because the seen list started that day). I gave "no path":
  the game's path query found no route at all (ErrorCause 1, 0 nodes). Fixed: walk() now goes
  the farthest routable stretch of 40/30/20/12 m toward a far target ("Moving toward it; N left
  after this"). The journal file was playtest-session.jsonl with no times: SE's Lua has no
  os.date; times now fall back to t+seconds. Pushed live, not yet heard.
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
- 2026-12-13, quest_state.json is one file for every save: a Trials save's "last" quest (Gale, "Найти
  Сердце Абсолют") was spoken on loading the story save. To fix: keep it per playthrough.
  Fixed the same day: A11y/quests-<lowest Avatar uuid>.json per playthrough (Nav.questStoreLoad,
  tests/nav-quests.lua); the old shared file is no longer read. Player's load: no Gale quest heard.
