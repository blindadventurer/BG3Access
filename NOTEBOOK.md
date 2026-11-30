# BG3Access notebook

The project's memory between sessions. Design and history live in `docs/`; this file holds the
state of the work now, decisions, pitfalls and the test log. Replace stale lines.

## Where the work stands (2026-11-30)

- The mod is installed and loads from the player's usual shortcut (graft route, loose Lua in
  `Script Extender\A11y`). Hot reload: `just push`; full rebuild and install with the game
  closed: `just install`.
- Goal list for the big live test: `ЦЕЛИ.txt` (goals 1-6 run in order; 7 needs the player
  in game; 8 is for Acts 2-3 later).
- Goal 1 done: the live test journal (`docs/playtest-journal.md`) and
  `tools/playtest-report.ps1`. Not yet seen in the running game.

## Decisions

- No spoilers (player's rule 2026-11-29): the quest helper names only what the party has
  seen; see `docs/world-navigation.md`, "Quest helper without spoilers".
- Enter on game controls clicks the game's own button (Ext.Graph.Activate); a command run
  from Lua with a string parameter was refused or ignored.
- `docs/playtest-report.md` and `docs/guide-coverage.md` are for Claude only (they name quests).

## Pitfalls

- A stray `types.py` in `%TEMP%` crashed every Python run from there (access violation via a
  frida import). `tools/check-lua.ps1` now writes its script to `build\` and runs `py -3 -P`.
- Client Tick and the console stall while the game window is unfocused: probes and reload
  acknowledgements wait until the player is back in the game.
- Never walk the Noesis tree without a seen-set and a node cap (a probe hung the game,
  2026-11-30).

## Test log

- 2026-11-30: action bar filters, tooltips, reaction switches, quest helper fixes pushed live;
  filters heard working; the rest not yet heard.
