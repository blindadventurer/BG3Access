# Internationalization

- Use BG3's native localization system for all player-facing mod text. Keep matching English and Russian entries with stable `BG3Access` handles in `BG3Access/Mods/BG3Access/Localization/<Language>/bg3access.xml`, and resolve them through `Ext.Loca.GetTranslatedString` using the game's language.
- Reuse original game localization handles or already-rendered localized UI text for game-owned labels, names, descriptions, and values. Do not maintain copied game translations, separate Lua translation dictionaries, or an independent language override.
- Localize complete messages with numbered arguments so translations can change word order. Preserve numeric formatting and language-appropriate count forms. English text at call sites is only an emergency fallback for missing resources.
- Keep native localization resources available in both the enabled `.pak` and GustavX graft installation routes. Permanent resource changes require installation and a subsequent game restart. For testing, `just push` applies the mod's own changed handles to the running game until it exits (`Lang.loadOverrides`); it never writes game-owned handles.
- Validate localization changes with `tools/check-lang.ps1`, the relevant tests, and package/resource checks. Distinguish offline validation and deployed file hashes from actual in-game loading and heard speech.
