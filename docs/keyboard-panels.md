# Keyboard panels (2026-11-28)

The game's keyboard pages were checked one by one against the mod (Game.pak XAML extracted on
2026-11-28: 91 keyboard pages in Mods/MainUI/GUI/Pages, 7 in Mods/ModBrowser/GUI/Pages). The
pages below were added on that day. They are built from the authored names and tested offline
(`tests/graph-panels.lua`, `tests/graph-new-game.lua`, `tests/graph-inventory.lua`). **None of
them has been driven in the game yet.**

A controller page and its keyboard page share the ContextName (`Trade` and `Trade_c` are both
`Trade`), so every new adapter also checks the widget's x:Name.

| Page | Adapter | What works |
| --- | --- | --- |
| CharacterLevelUp | a11y-graph-character (same parts as character creation) | tabs (new level, class, subclass, deity, skills, spell replacement, spell preparation, feat), spell and passive choices, feats, the expertise editor, Accept, Close, class arrows, "every choice is made" |
| ReactionDecisionPopup | a11y-graph-reaction | the event's sentence, each character's reactions with cost and why one cannot be used, Confirm, Do not react |
| Trade | a11y-graph-panels `trade` | gold, price modifier, trader's goods, each party member's goods, offers in barter mode; Enter runs the double click's command (TradeItemCommand, MoveTradeItem, UseGameObject for a bag); mode switch, Balance, Barter, Add wares, Close |
| MakeCamp | `camp` | supplies chosen of needed, each supply toggled through the list's selection, Auto-select, Long rest / Partial rest, Cancel |
| CharacterPanel, Character Sheet page | a11y-graph-inventory | the layer's own page after Inventory: the stats column beside the bag (CharacterInfoPanel), its Summary, Skills and Detailed View tabs, each element with a tooltip as a row (Space opens it), headings as stops; proficiency, expertise, saving throw proficiency, primary ability and resistances, drawn as icons, said in words |
| CharacterPanel, spellbook page | a11y-graph-inventory | spells by level heading, prepared mark, the prepared list's removal, the panel's counters; Enter presses the spell's own button (ToggleCharacterAction) |
| JournalMap | `map` | journal tabs, region, waypoints by region, fast travel through the waypoint's button, why travel is refused |
| RewardPanel | `reward` | quest, receiver, given items, optional items (ToggleOptionalItemCommand), take the reward |
| SplitItem, LearnSpells, Examine, Combine, TadpolePowersTree, CharacterFullRespec | generic reader | text, buttons, list rows (selected as a click selects), sliders; the pad twins of SplitItem and Examine followed by the same entries |
| Pickpocket | a11y-graph-loot (with its pad twin Pickpocket_c) | the victim's items from `Container.Inventory.Slots`, each taken with its slot (TakeItemCommand) as a double click does, the difficulty, Steal and Close; read by the container reader rather than the generic one, since it is the same item model |
| ModBrowserHome, ModBrowserInstalled, ModBrowser (Download), ModBrowserSplashScreen, ModVerification, ModioSignIn, AccountManagement | generic reader | the installed list's enable switches named by their row, Home's tabs lent to the page beside it, the policy and verification buttons; the mod check a modal over the load list, Escape its Cancel |

Still not read: the map picture itself (the scanner and the place list stand in for it), the
alchemy page of the character panel, the mod browser's search box (text entry).

## Quest leads from dialogues (same day)

`tools/build-trigger-index.ps1` now also reads `Story/Dialogs/*.lsj` (9220 files, unpacked to
`%TEMP%\bg3access-dialogs`). A step moved by `DialogEnded` gives the dialogue's speakers; a step
moved by `FlagSet` gives the speakers of the dialogues that set the flag (at most 4 such
dialogues), or the character the rule names (`FlagSet(ORI_State_Recruited, S_Player_Laezel, _)`).
Speakers of more than 200 dialogues are the avatar and the companions' optional lines and are
left out. Act: `talk`. A speaker who is dead or already in the party is dropped.

Live on the beach after the crash (2026-11-28): "Find a cure" had no target; now it has one,
"Lae'zel, talk, 161 m".
