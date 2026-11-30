# Live test journal (2026-11-30)

The mod writes what happens in play to `Script Extender\A11y\playtest-<date>.jsonl`, one JSON
object per line, so that after a session Claude reads the file instead of asking the player
what went wrong. `tools/playtest-report.ps1` turns the files into `docs/playtest-report.md`.
That report names quests and places: it is for Claude, not read to the player.

## What is recorded

`lua/a11y-playtest.lua` (global `Playtest`, loaded right after `a11y-lang` in
BootstrapClient's ORDER) takes `record(kind, detail)` from the other modules:

- `screen`: a graph screen attached or let go (`H.blackbox` attach and detach).
- `activate`: every press on a graph screen (Enter, Escape's back, Backspace's secondary)
  with the row's key and label and whether the game took it (`a11y-graph-nav`, after
  `host.perform`). Focus moves are not recorded.
- `tooltip`: Space on a row, with whether a tooltip was found (the final answer of
  `openTooltip`, not the pending retries).
- `walk`: a walk started from the world layer (`a11y-world` walk(): Backspace, I on a quest
  target or a marker) with its route: `reached`, `noRoute`, `blocked` or `refused`, and
  the route's length.
- `arrive`: how that walk ended, watched every tick: `arrived` (within 2 m of the route's
  end), `stopped` (still for 4 s anywhere else), `timeout` (90 s), `replaced` (a new walk).
- `level`: the party entered another level (`a11y-world-host` scene change).
- `objective`: each quest's current objective once, then every change of it, with the number
  of targets the guide offers for it (`h.questRows`).
- `error`: Lua errors the layer catches (`H.log` in the graph host, the world and combat ticks
  in `a11y-world-ui`). A refused press is an `activate` event, not an error.

## Writing

`Ext.IO` has no append, so the file is rewritten from memory: the first event of a session at
once, then at most every 10 s from the game's tick, and only when something new came in. A day's
sessions share one file (the morning's lines are read back first). Past 400 KB or 4000 lines a
new part starts: `playtest-<date>-2.jsonl`. Every entry point is wrapped in pcall, so the
journal can never break a screen, and long messages are cut to 300 characters.

## Checked offline

- `tests/playtest.lua`: first event written at once, later ones on the flush interval, odd
  values kept as text, a failing encoder loses one event only, a later session appends, a full
  file rolls over.
- `tests/graph-ui.lua`: a press on the main menu reaches the journal with its row and `ok`.
- `tests/world-navigation.lua`: a walk is journaled with its route; reaching the target ends it
  as `arrived`, standing still short of it as `stopped`.
- `tests/playtest-report.ps1`: the report over `tests/fixtures/playtest-sample.jsonl`.

Not yet seen in the running game.

## For the player (no spoilers)

Nothing to do differently: play as usual. After a session say "готово", and Claude runs
`tools/playtest-report.ps1` and reads the report. The file is at
`%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Script Extender\A11y\playtest-<date>.jsonl`.
