# Combat

Design for turn-based combat with the keyboard. Agreed 2026-11-20. The user-facing design is
copied from WH40KRTAccess (`E:\Games\modding\WH40KRTAccess`, `src\RTAccess`), which went
through several rounds of blind-player feedback; the BG3 data and commands were confirmed in a
live Nautiloid fight (probes `probes/probe-combat.lua`, `probes/probe-aim.lua`). This supersedes
the controller-era `combat-support-research.md`.

Nothing here drives the mouse. Every action goes through the game's own view-model commands or
the native task path already used by world navigation.

## Model

- Exploration stays the default layer in combat. The cursor and scanner keep working.
- Tab enters the HUD, a graph screen with stops: Status, Actions, Party, Combat, Gauges. Tab
  cycles stops (the graph's group cycling); Escape, or Tab past the last stop, returns to
  exploration and says so.
- Speech: anything caused by a key press interrupts. Automatic speech (turn changes, combat
  log) queues and is spoken in arrival order.
- Visual parity: say only what a sighted player can see. Health the game hides is "health
  unknown".

## Action bar (Tab screen)

The screen mirrors the game's bar left to right (agreed with the player 2026-11-20; layout in
"The game's action bar" below). Stops, Tab / Shift+Tab: Character (portrait, character sheet,
movement), Weapons (equipped weapons, weapon set, dual wield, light source), Actions, Resources
(click = the game's filter), Reactions (on/off), Sections (the tabs; Custom is where 1–0 work),
Turn and rest (End turn, Cancel end turn, Flee, turn-based mode, rests, camp: only what the bar
shows), Bar options (lock, rows), Turn order. Labels are the game's: tab names, button
tooltips, input-event captions with their shortcut. Every button runs the command its click
runs in HotBar.xaml.

Actions is one stop with a zone per bar section in the bar's order (Common with the side bar,
Class, Items, Passives, Custom); arrows run through all, Ctrl+Up/Down jump between sections and
say the section's tab name. The Custom zone stays even when empty (drop target). Planned:
Backslash picks a slot up and Enter drops it, through the game's drag and drop commands
(argument shape not known yet).

Per slot, in this order (RTAccess `ActionBarNodes.cs`):

1. "unavailable", only when it is
2. name
3. the game's reason it cannot be used
4. cost: action / bonus action / reaction, spell slot level
5. targeting: self / targets a creature / targets a point / area
6. range
7. uses left, cooldown, concentration
8. "has levels" for spells that can be cast at higher levels
9. "key Z"

Space opens the game tooltip in the existing tooltip reader. Enter readies the action; on an
unavailable slot it speaks the reason. Backspace opens and closes the level rows after a
spell that can be cast at higher levels.

## Targeting

Readying an action returns focus to exploration and announces it: "Aiming Claws". Readying
another action while aiming announces the new one.

The mod says only what a sighted player can see; no tutorial hints and no reasons of its own.
Why an action cannot be used comes from the game (the preview's reason, the cursor text).

- Period / comma cycle enemies / allies; each entry adds the game preview:
  "Imp 2, 7 of 13 health, 4 m, 65% to hit, 3 to 9 damage, can kill, 1 of 3".
- O: full breakdown (base chance, each advantage, disadvantage and modifier, damage range).
- I uses the action on the selected creature; Enter uses it at the cursor; Backspace cancels.
  The action stays readied afterwards (a second attack). Not on our turn: "Not your turn".
- I on an enemy with nothing readied attacks it with the main hand, as a click does.
- Several targets: "Target 2 of 3 chosen", and a way to cast with fewer.
- Later: for area spells, period cycles the best aiming spots (most enemies, fewest allies).

## Movement

First Backspace plans: "Reachable, costs 6 of 9 m, 3 left." Second Backspace on the same spot
walks (to be replaced by plain left/right clicks, see the world-click rework). No time limit between presses.

## Keys that answer

- R: status. Name, health, action, bonus action, reaction, movement.
- Shift+R: initiative order in one line.
- U: fight summary. Enemy count, how many in reach, allies, nearest enemy.

Final keys must be checked against world navigation (L is taken) and the game defaults.

## Automatic

- "Your turn, Us, action, bonus action, 9 m" / "Imp's turn, enemy".
- Every combat log line: hits, misses, damage, saves, deaths, conditions.

## BG3 additions

- Reaction prompts: a graph screen with React / Don't react.
- End turn stays the game's Space. Optional: with an action or bonus action left, warn once
  and require a second press.

## Data and commands (live, 2026-11-20)

`HotBar` widget, `gui::DCHotBar` data context:

| Purpose | Source |
| --- | --- |
| Slots | `CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.KeyboardHotBars[]`: `HotBarType` (CommonHotBar, ClassHotBar, ItemHotBar, PassivesHotBar, FixedSideBar, CustomHotBar), `SlotList[]` of `ls.VMHotBarSlot` (`CanUse`, `HotKey`, `SlotType`, `Content`) |
| Slot content | `ls.VMCharacterAction`: `Name`, `MainCost`, `CostSummary[]`, `TargetingType`, `PrototypeID`, `SpellSlotLevel`, `SpellUpcast[]`, `SpellVariants[]`, `IsConcentrationSpell`, `CooldownType`, `MaxTargets`, `ShortDescription` |
| Ready, cancel | `UseSlotCommand(slot)`, `ActionCancelCommand` (both confirmed) |
| Use on creature | `TargetGameobjectCommand(combatant VM)` (confirmed by ref/bg3, not yet here) |
| Other | `ForceCastCommand`, `EndTurn`, `CancelEndTurn`, `LaunchUpcastCommand`, `ReleaseConcentrationCommand`, `SwitchWeaponSetCommand`, `InterruptChangeAskCommand`, `SelectActiveCharacterCombatant` |
| Preview | `CurrentPlayer.UIData`: `ActiveSlot`, `ActiveTask` (`PreviewType`, `CanExecute`, `CanForceCast`, `LethalOutcome`, `AoOWarning`, `Info[]`), `HitChanceDesc` (`TotalHitChance`, `BaseHitChance`, `Advantages`, `Disadvantages`, `Modifiers`), `DamagePreviewWithResistances` (`Min`, `Max`), `MovementResourceCostPreview`, `ActionResourcesCostPreview`, `CurrentPartyCharactersInTurn` |
| Turn order | Entity components (see "Using an action"); `CombatantsOverlay` data context `Combatants[]`: `Order`, `CurrentCombatant` (`ls.Character`: `Name`, `EntityUUID`, `IsCurrentTurn`). Names can be unresolved (`ResStr_…`); fall back to the entity's name. Health comes from the entity. |
| Resources | entity `ActionResources`: ActionPoint, BonusActionPoint, Movement, ReactionActionPoint |

## Open problem: the preview follows the mouse

`probe-aim` (2026-11-20): with Claws ready, the `ActiveTask` described the location under the
physical pointer ("Место вне досягаемости") and `HitChanceDesc` / damage stayed 0.
`CycleNextObjectCommand` executes but does nothing in keyboard mode: `CanCycleTargets` is false
and `PickingHelper.Selection` stays empty; that cycle belongs to the controller.

So the hover must name our target for as long as we aim. `ActAt` already writes the player
picking helper (`TargetOverride`, `Inner` hit slots), but restores it when the call returns. The
next native step is a persistent aim override in `ClientNavigation.inl`: set a target entity
or point, reapply it after the game's per-frame picking update until cleared, and clear it on
cancel, use, turn end, or loss of keyboard ownership. Then read the preview from `UIData`.

The per-frame update is the `ecl::PickingHelperManager` ECS system (`PickingHelper` in
`ExtSystemType`). SE already offers `Ext.Entity.OnSystemPostUpdate("PickingHelper", fn)`, which
runs right after it, so no new engine hook is needed. `probe-aim`'s `aim(name)` writes a
character hover there every frame; `aim(name, "pre")` tries the pre-update instead. Next launch:
ready an attack, `aim` an enemy, and read `state`. A filled `HitChanceDesc` means the override
can live in Lua (or as a small native `ApplyAim` sharing ActAt's hit construction).

**Solved, live 2026-11-20 (Nautiloid helm, Main Hand Attack on an imp):** with the post-update
write, the next read gave `ActiveTask.CanExecute=true`, `HitChanceDesc` total 85 / base 85 /
melee, damage 2-7, one observable damage preview. The physical pointer played no part. After
`aim(nil)` and `ActionCancelCommand` the task returned to MoveTo. The override stays in Lua.
The write must skip dead targets' character slot (corpses use `DeadCharacter`, as in ActAt).

## Using an action (live 2026-11-20)

Installing the client Spell task does not attack: `ActAt` on the aimed imp chose task type 4
(Spell, priority 25), installed it ready, and nothing happened; the combat log showed only the
imps' attacks. The task takes its target from the click. So use is the player's own click: the
aim override keeps the hover on the target (or on the cursor point for Enter), and
`Ext.Input.InjectRawInput("left2", pressed, 1)` (added to our SE build, `ClientInput.inl`)
puts the left button press and, a frame later, its release into the game's own raw input
injection queue (`InputManager.InputInjects`). `left2` is bound to the game event `Action1`
("Interact"), and also to `UILeftMouse` / `WidgetMouseLeft` (probe-keys raw dump). The OS
cursor does not move. No AI or Osiris casting. With nothing readied, I on an enemy is the
same click with a temporary hover (one second), the game's default attack; the game readying
its default attack under that hover is not announced as aiming.

Tried and failed, live 2026-11-20: an SDL `SDL_MOUSEBUTTONDOWN`/`UP` pair pushed through SE's
`SDL_PollEvent` hook was ignored by the game (the hover readied the attack, nothing ran).

Hovering a creature or a body makes the game preview its default attack in `ActiveSlot` with
`SlotIndex` -1; a slot readied from a bar has its real index (0 and up). Only the latter is
"aiming". Lae'zel's ranged attack used by I on 2026-11-20 hit (5 piercing) and killed; two
earlier attacks (Hamstring Shot, Fire Bolt) logged only their "uses" line, cause unknown.

Fight state, turns and the roster come from the character's components
(`CombatParticipant.CombatHandle.CombatState.Participants`, `TurnBased.IsActiveCombatTurn`):
live 2026-11-20 the `CombatantsOverlay` widget was not found during a fight, so nothing was
announced. The overlay now only lends its order when present.

## Order

1. Persistent aim override and preview read-back. Done (Lua, `a11y-combat-host.lua`).
2. HUD on Tab: Status, Actions and Turn order stops; Enter readies; automatic turn speech.
   Built (`a11y-graph-combat.lua`), not yet tried in game.
3. Targeting keys: period/comma with preview and O work (live 2026-11-20). I and Enter now
   click through the injected raw left button; not yet tried.
4. Combat log (L / Shift+L, new lines queued), R, Shift+R, U. The log renders correctly
   (live); the rest not yet tried.
5. Two-press movement: built, not yet tried. Reactions: to do.
6. Area-spell aiming spots; end-turn confirmation: to do.

Vanilla keys: `tools/rebind-vanilla.ps1` moves the game's actions on the mod's keys to
Ctrl+key (Sneak, Map, Tadpole powers, Character, Shove, Inventory, Spellbook, Throw, Jump,
Short rest, Tactical camera, Reactions, Party view, Dual wielding, Turn-based mode) in
`PlayerProfiles\Public\inputconfig_p1.json`. F1-F4 stay. Written 2026-11-20; whether the
game loads it is checked at the next launch.

Code: `a11y-combat.lua` (pure, tested in `tests/combat.lua`), `a11y-combat-host.lua` (game
reads, commands, the aim override), `a11y-graph-combat.lua` (the Tab screen); world
navigation hands it each announced creature and first refusal of each key.

## The game's action bar, as a sighted player sees it (live 2026-11-20)

Mapped read-only with `probes/probe-hotbar.lua` (`PH.run()` tree, `PH.tips()` tooltips), out of
combat, keyboard layout (`DCHotBar.Layout = Common`, `NumberOfRows = 2`). Left to right:

- **LeftPart**: `ClassIcon` button (opens the character panel, arg `ToggleCharacterPanel`),
  `Portrait` with `HealthLabel` ("10/10").
- **WeaponSlots**: `MeleeWeapon` / `RangedWeapon` buttons (ls.VMItem; `UseMeleeWeaponCommand`,
  `UseRangedWeaponCommand`), `WeaponSetSwitcher`: `MeleeToggle` / `RangedToggle` radio buttons,
  `DualWieldToggle`, `LightSourceToggle` (tooltip "Вкл./выкл. источник света").
- **Concertina** of six bars side by side, each a ListBox of slots (`ls.VMHotBarSlot`:
  `SlotIndex`, `HotKey` text, `BoundEvent`, `CanUse`, `IsActive`, `IsNew`, `Content`), with a
  sizer (`PART_SizerThumb`/`Shutter`) to resize: CommonHotBar (12), ClassHotBar, ItemHotBar,
  PassivesHotBar, FixedSideBar, CustomHotBar (empty here). Bars carry `CellColumns`,
  `SavedCellColumns`, `NumberOfBars`, `LastUsedColumn`.
- **ActionResources**: one `VMActionResourceCostPreview` per resource (action, bonus, spell slots
  with levels), each with a tooltip, plus `CantripResourceButton` (`FilterCantripsCommand`;
  resources filter the bar via `FilterActionResourceCommand`).
- **ActiveInterruptList**: `ReactionsLineBtn` (arg `ToggleInterrupts`) listing `ls.VMInterrupt`
  (PlayerCharacterProperties.Interrupts).
- **BottomLinks** (deck tabs): `HotbarDeckButton_Reset`, `_Common`, `_Class`, `_Items`,
  `_Passives`, `_Custom` (`SetCurrentShownDeckCommand`, `SetIsShowingCustomDeckCommand`,
  `IsShowingCustomDeck`).
- **RightPart**: `MovementCircle` (movement left), `EnterFTBButton` (turn-based mode,
  `ToggleTurnBasedMode`), `RestMenu` (short rest, long rest, go to camp; tooltip "Меню лагеря и
  отдыха"), `hotbarOptions`: `LockHotbarButton` ("Блокировка переключения панели быстрого
  доступа", `LockHotBarCommand`, `PlayerCharacterProperties.HotBarUnlocked`),
  `IncreaseHotbarRowsButton` ("Добавить строки"), `DecreaseHotbarRowsButton` ("Убрать строки").
- Keyboard shortcuts on the bar itself: `LaunchJump/Shove/Throw/HideActionBinding`, shown as the
  Common slots' `HotKey` (Ctrl+Z, Ctrl+V, Ctrl+X, Ctrl+C). Number keys (`UISelectSlot1..12`)
  act on the Custom bar only; it is filled by dragging (`DragSlotCommand`,
  `DragCharacterActionCommand`, `DropOnHotBarCommand`, `SwapSlotCommand`, `ClearSlotCommand`).
- Combat-only parts (End turn, Flee) were not visible out of combat: `EndTurn`, `CancelEndTurn`,
  `Flee`, `PlayerCharacterProperties.CanEndTurn` / `EndTurnRequested` / `CanFlee`.

Button `Command` bindings do not read through `GetProperty` (nil); the command names above come
from the DCHotBar property list and the element names.
