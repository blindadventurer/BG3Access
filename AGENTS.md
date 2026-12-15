# Internationalization

- Use BG3's native localization system for all player-facing mod text. Keep matching English and Russian entries with stable `BG3Access` handles in `BG3Access/Mods/BG3Access/Localization/<Language>/bg3access.xml`, and resolve them through `Ext.Loca.GetTranslatedString` using the game's language.
- Reuse original game localization handles or already-rendered localized UI text for game-owned labels, names, descriptions, and values. Do not maintain copied game translations, separate Lua translation dictionaries, or an independent language override.
- One exception, chosen by the player (2026-12-13): the primary ability mark on the character sheet and the level-up page is said in the mod's words (`SheetPrimaryAbility`, "основная характеристика"), because the game's Russian tooltip "Основная способность" (h6836c376) contradicts its own rules texts, which call the six abilities "характеристики". Other game labels stay as the game renders them.
- Localize complete messages with numbered arguments so translations can change word order. Preserve numeric formatting and language-appropriate count forms. English text at call sites is only an emergency fallback for missing resources.
- Keep native localization resources available in both the enabled `.pak` and GustavX graft installation routes. Permanent resource changes require installation and a subsequent game restart. For testing, `just push` applies the mod's own changed handles to the running game until it exits (`Lang.loadOverrides`); it never writes game-owned handles.
- Validate localization changes with `tools/check-lang.ps1`, the relevant tests, and package/resource checks. Distinguish offline validation and deployed file hashes from actual in-game loading and heard speech.

# Notebook rules

`NOTEBOOK.md` carries the project from one session to the next.

- NOTEBOOK.md is a short summary (split 2026-12-16): read it whole at the start of every
  task, then the notes/<topic>.md file of the feature you work on (its index is in the
  summary's "Notes files"); search all of notes/ before calling something unknown. Design
  docs for players and developers stay in docs/.
- Before ending a task, update it: stage status, decisions and pitfalls that touch more
  than one feature in the summary; new proven facts (each with how it was proven) and
  the history of tries in the topic's notes file; one line per in-game test in
  notes/test-log.md. A new topic gets a new notes file and an index line.
- Keep the summary under about 300 lines: details move to their notes file word for
  word, never dropped.
- Replace stale lines rather than adding new ones on top: the notebook describes the
  project as it is now.
