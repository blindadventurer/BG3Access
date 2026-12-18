# Combat

Design for turn-based combat with the keyboard. Agreed 2026-11-20. The user-facing design is
copied from WH40KRTAccess (`src\RTAccess`), which went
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
level up while the game offers it, movement), Weapons (equipped weapons, weapon set, dual wield, light source), Actions, Resources
("1 of 2 left", in words: a German voice read "1/1" as a date; click = the game's filter,
and the filtering row adds "filter on", said again under the cursor when Enter switches it),
Reactions (on/off), Sections (the tabs; Custom is where 1–0 work),
Turn and rest (End turn, Cancel end turn, Flee, turn-based mode, rests, camp: only what the bar
shows), Turn order. The bar's own options (the lock and the rows) are left out: the rows only
change how many icons are drawn, and the lock only keeps a mouse from dragging slots. Labels are the game's: tab names, button
tooltips, input-event captions with their shortcut. Every button runs the command its click
runs in HotBar.xaml.

Actions is one stop with a zone per bar section in the bar's order (Common with the side bar,
Class, Items, Passives, Custom); arrows run through all, Ctrl+Up/Down jump between sections and
say the section's tab name. The Custom zone stays even when empty (drop target). Planned:
Backslash picks a slot up and Enter drops it, through the game's drag and drop commands
(argument shape not known yet). The bar's lock (`PlayerCharacterProperties.HotBarUnlocked`,
`LockHotBarCommand`) is not on this screen. In HotBar.xaml it gates only the mouse's drag
behaviour (`DragGameObjectGridBehavior.AllowDrag`); whether the commands check it too is not
known. If they refuse while the bar is locked, the move unlocks it, moves the slot and locks it
again, so the bar stays as the player left it: a locked bar keeps a resting palm on a touchpad
from dragging slots away unheard, and the keyboard player never needs it open otherwise.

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

A spell with variants (Knowledge of the Ages, Chromatic Orb) readies nothing when clicked: the
game shows its variants on the bar where the actions were (HotBar.xaml
`IsShowingAContainerWithVariants`, the `SingleHotBar`), the keyboard's half of the two-step deck
the pad opens as a fly-out. Enter clicks it as any slot, the bar stays open, and the cursor
lands on the first variant once the game lists them; nothing more is said, the spell's name is
in each variant. Escape there is the deck's own close button (`CloseFilterBtn`), and the cursor
lands on the spell again. Until 2026-12-09 the click closed the bar as if the spell were
readied, "Aiming Knowledge of the Ages" was said, and the variants had to be found by Tab.
Such a spell is known by its own `SpellVariants` list (Knowledge of the Ages: 5, each variant
none), traced as `variants <name>: N listed`. The open deck is no sign of one: it is still open
when a variant is pressed, and the first build, which took it for one, kept the bar open on
every variant and put the cursor back on the first instead of aiming (2026-12-09).

## Targeting

Readying an action returns focus to exploration and announces it: "Aiming Claws". Readying
another action while aiming announces the new one.

The mod says only what a sighted player can see; no tutorial hints and no reasons of its own.
Why an action cannot be used comes from the game (the preview's reason, the cursor text). It is
said first, before the hit chance, so a target that cannot be hit is known at the first word.

- Period / comma cycle enemies / allies; each entry adds the game preview:
  "Imp 2, 7 of 13 health, 4 m, 65% to hit, can kill, 1 of 3". The word the
  cursor shows under the hit chance comes after it, "Advantage" or "Disadvantage" (both when
  both apply), in the game's own words; the reasons only in O. It had been left out, and a 20%
  ranged shot with an enemy beside the archer gave no hint why (2026-12-04).
  The preview is read once the game's preview task (`InputController.PreviewTask`, a
  `CharacterTask_Spell` with its `Spell` and `Target`) names the aimed creature and the readied
  action, or a variant of it, or a higher level of it (`RootSpellID`: Cure Wounds at level 2 is
  previewed as `Target_CureWounds_2`, and had no preview until 2026-12-09), on a later tick once
  a frame has changed none of the game's answer (`answerSettled` in the combat host). The game
  works the answer out in steps, one frame each: the task takes the target, then its firing
  spot, then a verdict from the flight drawn the frame before, from wherever that flight
  started; with a walk to the firing spot the route comes back and the verdict is given again.
  Read a tick after the task named the point, a jump said "Path is interrupted!" (a flight still
  launched at the old spot) and "Not enough movement" (the room check still to come), and the
  final answer was another each time; the aim-frames record of 2026-12-10, 48 aims, settled 3 to
  6 frames after each aim on the answer that then stood. So what is compared, frame by frame,
  is the task's target, result, firing spot, verdict, reasons and route, the cast's targeting
  and the flight shown, while the flight starts at the cast's start and, for a creature, the
  result names it; an answer still changing a second after the match is read as it stands and
  traced. The result's target is the firing-spot search: it names the new creature once the
  search is done, a spot found or not, 1 to 13 frames in. The second fight that day showed why
  it counts: Fire Bolt on the spider on its web stood two frames at "blocked, 55%" from where
  Gale stood, then the game found a spot up on the web and allowed it at 65%; "blocked" was
  said. An open route request (`PathId`) was counted as unsettled at first and is not: one
  stayed open 19 frames on an answer long final, and that ettercap was never said. Replayed
  over both fights (70 aims), every aim the game took was read on the answer that then stood.
  The waits each part of the answer had before (whose firing spot, whose flight, whether the two
  agree, whose the HUD's task is) went the same day: in the 50 aims said under the settle rule
  none of them held an aim back, and the HUD task's own target was never once readable. Only the
  HUD tooltip's action is still checked, the HUD being a copy the settle rule does not watch. The numbers in `UIData` carry
  neither, and read a fixed 0.12 s after aiming they were at times the last target's: Command
  on Mari with the ranged attack's damage, Holy Flame with "Target cannot be self" and
  Lae'zel's main-hand damage (2026-12-05). After a second without it, "No preview for this
  target" is said and the game's task is traced in the combat trace (`log-<session>-combat-trace-<part>.txt`). A task that cannot be read
  counts as not naming it; the fixed wait that stood in for that case is gone (2026-12-07).
  The preview says what the game's cursor shows (`CursorText.xaml`), under its conditions: the
  hit chance only while `HitChanceDesc.ShowDescription` is on, "can kill", the attack of
  opportunity warning, the task's own lines, and "cannot be healed" with its cause. No damage:
  the game shows none on the cursor or the target. The target panel's hit chance and damage
  range are commented out in the game's files ("hidden as a test"; the Patch 8 files, which do
  not say since when, and the damage preview mods exist because no released version showed
  it), and the field behind them, `DamagePreviewWithResistances`, keeps the last damaging action's
  numbers: Hold Person said Healing Word's healing as "4 to 7 damage", and Healing Word "100% to
  hit" on every ally (2026-12-09). The action's damage is on its card (Space on the action bar).
- O: full breakdown, the row the target panel shows under the health bar while aiming
  (`TargetInfo.xaml`, `ModifiersPresenter`): each bonus and penalty by name, and each advantage
  and disadvantage with its reason. It also said the base chance, which the game shows nowhere,
  until 2026-12-10.
- Shift+Semicolon (Ö on a German keyboard, the key right of L everywhere; B + left trigger on the
  pad), Rogue Trader Access's threat key: who can attack the planned spot on their next turn,
  else where the character stands, by name and in turn order: "Melee: Andorn, Haseid. Ranged:
  Mari", or "No enemy can reach". The same check as the safe tock below, by name; the ranged
  half is the same estimate.
- The planned spot (Rogue Trader Access's "desired position"). In a fight, with an action
  readied or not (since 2026-12-06), where the cursor comes to rest within the movement left (the pad's stick, W, A, S, D) or where
  the first Backspace plants a move is the planned spot. While it stands, a target's preview is
  the game's own answer from there, said as "From there": its targeting verdict (too far, out
  of sight, too high ...) and its hit chance with Advantage / Disadvantage, through the fork's
  `Ext.Navigation.ValidateFrom` and `GetHitChance`. It goes when the character moves, the turn
  passes or the fight ends; resting the cursor on the character gives it up. While it stands, places (a
  target's direction and distance, the scanner's) are said from it too. The game itself only ever
  previews from where the character stands or from the spot it would walk to first; the stick
  does not move that spot (logged 2026-12-05).
- Each new planned spot is heard as sounds, no words (2026-12-06; heard in the grove fight of
  2026-12-07: the school sound where a goblin was in Ray of Frost's reach and none 1.5 m further
  east, the bow, the safe tock, and no tock on grease). First what
  the character could attack from there: with a spell readied, that spell's school; with a
  weapon attack readied or nothing readied, a drawn sword when a melee attack reaches an enemy,
  else a drawn bow when a ranged one does. Each is the fork's `ValidateFrom` from the spot plus
  `ProjectilePathFrom` for the flight. Then a short tock when no enemy can attack the spot on
  its next turn:
  none can walk within 2.5 m of it on its full movement (the game's path search from that
  enemy), and none has it within its walk plus its longest damaging spell or attack range with
  a clear straight line from where it stands now; and the spot is not in a hazard (fire, acid, a
  poison cloud: the world layer's surface check). The enemy half is an estimate: corners an
  enemy could step round are not checked, and an unread spell book counts as a bow. All
  eleven sounds are our own cues of at most 0.35 s, `combat/<name>.wav`, cut from the game's
  own (`tools/cut-combat-cues.py`, which names each source): the game's events, played by name,
  chose a variant at random, and the bow's plays nothing without a weapon switch the layer
  does not set. Every spot's answer is logged as `[combat] <seconds> reach {json}`.
- A shot the game calls "Path is interrupted!" says what blocks it instead, from the game's own
  flight preview (the fork's `ClientSpellPreviewProjectilePath` on the cast entity): the creature
  or object in the way as "blocked by Spider Web", else "blocked", the metres to where the flight
  is cut off and how far up or down. The name stood alone until 2026-12-10, and "Spinnennetz, 35%
  to hit" sounded like a state of the target, not what is in the way. No direction: the target's ping gives it. From a planned spot the
  flight is checked the same way, through the fork's `Ext.Navigation.ProjectilePathFrom` (the
  preview writer's own steps, from a given standing spot), and what blocks it is measured from
  the planned spot.
- With no planned spot, the preview names the game's firing spot when the game would have the
  character walk before acting, first, since the game's numbers are from there: "firing spot
  route 14.5 m, 2 m higher, 49% to hit ..." (the cast's CastStartPosition; the length is the
  game's walking route there, to compare with the movement left, else the straight line).
  That is where "Not enough movement" on a ranged attack comes from: the shot is blocked from
  here and the nearest free spot is beyond the movement left.
- I uses the action on the selected creature; Enter uses it at the cursor; Backspace cancels.
- An object with hit points that the game lets be targeted (the scanner item's `targetable`:
  `Health` and `CanBeTargeted`, a barrel that opens too) is aimed at like a creature while an
  action is readied, and the game's preview answers for it. Enter with the cursor on a creature
  or such an object uses the action on it, not on the ground under it; an area or a ground-only
  action keeps the cursor's point. Enter goes the way I does (`useTarget`): a target not aimed
  at yet is aimed at first, and once the game's preview on it has come the action is used, or
  the game's refusal or "The game has not readied ..." is said and nothing is clicked (review
  of #49, 2026-12-16). A second Enter, or an I, while that preview is waited for uses the
  target once, not again when the preview comes; a preview that never comes for the target
  says "No preview for this target" and clicks nothing. Until 2026-12-15 I on an oil barrel
  said "No target" and Enter cast Fire Bolt at the ground. With nothing readied nothing
  changes: I on a barrel is still the world's interaction (`breakable` is as it was). Played
  on 2026-12-17 with Main Hand Attack: Enter on a Wooden Chest the scanner was on, and Enter
  on a Wicker Basket while the scanner was on a Vase (the aim moved, the click followed 38 ms
  later, the Vase was not touched). The refusal, "The game has not readied ...", the second
  press and the preview that never comes are tested offline only.
- An action used at the ground only, whose SpellFlags say it cannot target a character or an
  item (Jump), takes no creature as its target, and where the cursor rests is where it goes:
  no walking route and no planned spot there, but the game's own answer for that point once
  its preview is the action there ("Not enough space", "Target is too far!", else "can be used
  here", with "provokes attacks of opportunity" when the game warns of it; traced as "point
  preview"). Until 2026-12-09 a jump aimed at each spider said "No preview for this target" and
  every rest said the walking route. The answer is taken once it has settled (see "Targeting"
  above); until 2026-12-10 it was taken a tick after the match, and two jumps of seven said a
  passing verdict. Where the game takes no target at all (it empties the cast's target, likely
  beyond the jump's reach, and gives no reason), "No preview for this target" is still said: five
  such points on 2026-12-10, each about 4.6 m from Gale. Until 2026-12-10 the warning was left
  out: a jump that walked to its take-off spot out of an ettercap's reach drew its attack
  unannounced.
  The action stays readied afterwards (a second attack). Not on our turn: "Not your turn".
- I on an enemy with nothing readied attacks it with the main hand, as a click does.
- I on a breakable object ("can be broken") with nothing readied attacks it the same way, in
  a fight or out of one, one attack a press. The world's interaction readied the game's attack
  on a spider-silk cocoon and never struck (2026-12-11). An object the game offers no attack
  on is said so and not clicked. Out of a fight there is no turn to plan: when the game says
  the object is too far, I says so with the distance, and I again walks the game's route there
  (our hover let go first, since the game takes no walk while its attack preview stands), to
  the spot the game's own preview would attack from.
- Out of a fight, the outcome of a party member's own action is read from the log as in a fight
  (hit, damage, miss, resisted); another's action out of a fight stays unsaid.
- Several targets (Magic Missile's three darts) and a pool of hit points (Sleep's 24), read live
  on 2026-12-15 with `probes/probe-multi.lua`:
  - The readied slot's `MaxTargets` and `MaxTargetingHP` (0 without a pool). Readying says
    "Aiming Magic Missile, targets: 3" or "Aiming Sleep, targets: up to 6, hit points: 24".
  - The targets taken so far are the cast's own `ClientSpellCastTargeting.Targets`, one more
    after each click (`SpellTargetingState` stayed 1 throughout). Each one taken is said from
    that list, not from the key press: "Barton, target 1 of 3", with "hit points left: 22" for
    a pool. A click that only takes one target says no "Magic Missile on Barton"; the click
    that takes the last one is the cast and says it. A click the list does not grow after
    within two seconds says "The game refused the action", unless the list has shrunk or a
    cast is under way (`h.casting`): the game casting by itself once Sleep's pool is used up
    empties the list (review of #49; not seen live, where one target of 6 hit points left the
    pool at 18 and Shift+Enter cast). A target the game gives no name is said by its count,
    "targets chosen: 2 of 6".
  - The pool left is the limit less the current hit points of the targets taken. The task's
    own `HPTargetValues` and `TargetValues` (`CurrentSelection`, `CurrentValue`, `MaxValue`,
    `Remaining`) count the hovered target in and keep a stale value off a valid target (Sleep's
    numbers were still there with Magic Missile readied), so they are not used.
  - A target over the pool is the game's own refusal, "Too many Hit Points", said as any other.
  - Shift+Enter casts with the targets taken so far: the bar's `ForceCastCommand`, which the
    task's `CanForceCast` allows from the first target on. O adds "targets chosen: 1 of 3" and
    the pool left. With an action of one target it casts nothing and says "Fire Bolt takes
    only one target" (heard 2026-12-18); with a choice from the bar the game has not readied, "The game has not
    readied ...".
  - The targeting is read once a frame for all of this (`h.targeting`), and the answer said is
    checked against the game's on the 0.2 s poll.
  - The game can change its answer after it was said: Magic Missile on a creature 19.3 m off
    (range 18 m) was "100% to hit" 27 ms after the aim, and "Cannot Find Path" seconds later,
    once the game had looked for a way into range from a ledge. Every I then said only
    "Cannot Find Path" and clicked nothing (2026-12-15). The answer said is remembered, and one
    that differs and has held for 0.6 s is said in its place while the aim stands and nothing
    has been clicked (`followAnswer`); a preview that flickers never holds that long.
  - A second step after the target, seen live on 2026-12-15 with a Scroll of Revivify
    (`Teleportation_Revivify_Scroll`): the click on the body makes it the one target's
    `Target2` and turns `SpellTargetingState` to 2, and the task's Info then holds the game's
    prompt "Choose destination." (h23ecb62d...) beside its reason for the hovered place
    ("Target is blocked!" on the body itself, "Target can't be a creature."). Before it the
    Info holds "Choose target to resurrect." (h661a179b...) and the reason for each creature
    ("Target must be Dead.", "Can't target self."). Both prompts are said once, when their step
    begins, and left out of every answer. In the second step the aim on the body is let go and
    the action is aimed at the ground as Jump is (`c.destination`, `c.aimsAtGround`): the
    cursor's rest says the game's answer for the place, Enter uses it there, a place the game
    refuses is not clicked, and I says the prompt.
  - An item's slot (a scroll) has no `PrototypeID`: the readied spell is read from the cast
    (`ClientSpellCastState.Spell.Prototype`). Until then the scroll's name stood in for it, no
    preview ever matched, and every target said "No preview for this target".
  - Heard the same day: the scroll raised Shaladoor ("Choose destination.", "can be used
    here", then the cast). Two things were still wrong on the way. The task's `RootCastSpell`
    was not the cast's spell, so each answer was thrown away as another spell's ("No preview
    for this target"): with an item's slot that check is skipped. And a teleport's
    `AreaRadius` made it an area spell, its outline of the bodies it could raise said as
    "hits allies: Shaladoor, Gale": `h.areaKind` gives a Teleportation none.
  - An item thrown from its own slot (Caustic Bulb, 2026-12-17) is the game's `Throw_Throw`
    at `SpellTargetingState` 2 from the start, the item already its one target's `Target2`,
    that target's `TargetingType` "Throw". Taken for a second step it was aimed at the ground
    only: the scanner said nothing on any creature, and the cursor on a creature's own place
    was "Path is interrupted!". `h.targeting` marks it (`throw`) and it is aimed like any
    action: "49% to hit, Disadvantage, hits allies: Wyll" on a creature, and I threw it. The
    cursor's rest on open ground still says what the throw would catch there ("catches Wicker
    Basket", 2026-12-18). Enter at a place the game refuses says the reason and throws
    nothing, as in a second step (`c.thrown`), but for a refusal the click walks past
    (`walksFirst`): out of a fight the character walks into range and throws, so no refused
    place was found to hear it, and it is tested offline only. Seen with that one item; Throw
    from the bar, whose first step is what to throw, has not been heard since.
  - An item's slot names no spell for the tooltip either: with a Scroll of Ray of
    Enfeeblement and with the bulb the task's `RootCastSpell` was empty (2026-12-17), so
    whether the tooltip is still the last action's cannot be told there. What holds the answer
    back is the game's preview task naming the readied spell on the target
    (`h.previewMatches`): from Fire Bolt to the scroll the first answer waited 0.77 s for it.
  - Not done: taking one chosen target back (Backspace still cancels the whole action; the
    game's own input for it is not known). The second step is known from that one scroll;
    Revivify as a spell, and other spells with a second step, have not been seen.
- Who an area spell catches, from the game's own outline: the fork's
  `ClientSpellPreviewHighlights` on the cast entity (`ecl::spell_preview::HighlightsComponent`),
  a set of entities that the spell preview keeps each frame from the spell's own targeting
  (FUN_141ed98a0 on bg3_dx11), the chosen target and everyone only caught by the area alike; the
  spell task adds up its HP for a spell with an HP limit, Sleep's (FUN_141fbabd0). It is not the
  task's `HighlightTargets`: the spell task only clears that one, the hover outline of other
  tasks. Read statically on 2026-12-07; every answer is logged as `[combat] <seconds> area {json}`.
  - With a spell readied whose stats give it an area (`AreaRadius`, `ExplodeRadius`, a `Zone` or
    a `Wall`), the keyboard's cursor coming to rest aims the game there (the hover, as the
    mouse resting there would), and the set is said once the game has worked it out for that
    point, queued after the path: right after the spell preview system's update
    (`Ext.Entity.OnSystemPostUpdate("ClientSpellPreview")`), when the cast's own targeting,
    which that system reads (`ClientSpellCastTargeting`), names the point (its `Target` or
    `AdjustedTarget` within 1 m). No guessed wait. A point the game never answers for in a
    second is only logged, as the set then still belongs to an earlier aim. The answer: "hits allies: Lae'zel, you, catches Goblin, Goblin archer", or
    "catches nobody". WrathAccess's readout on the stop, not on every step. Allies come first
    and always by name; more than four others are counted ("catches 6 others"). The same set
    at the next rest is not said again. On the pad the game's cursor is already there. Resting
    on the creature aimed at keeps that aim: its preview and the others its area catches are the
    answer there (the point's aim had cleared Ice Knife's hit chance on the goblin, 2026-12-10).
  - After an aimed creature's preview, waiting in the same way for the game's answer for that
    creature, the others its area catches (Ice Knife's blast, a
    Fireball on a goblin): "85% to hit, hits allies: Lae'zel, catches Goblin
    archer". Not from a planned spot for a cone or a square, which turn with where the caster
    stands.
  - A cone or a square from the caster (`Zone`: Thunderwave) aimed at a creature is aimed at its
    place instead, since the game's preview of a zone names no creature: waiting for one said
    "No preview for this target" on every target (2026-12-10). The game pulls a point beyond the
    zone's reach in along the same line, so its answer counts when its aim lies within 10
    degrees of that direction from the caster. Who the zone catches is said on each creature
    chosen, "No preview for this target" when the game gives no answer, and I uses the zone at
    the creature's place. A zone chosen in the bar, not readied, is clicked once the game's
    preview is that zone at that place (its target within 1 m, or that way within 10 degrees),
    not on the creature, which it never names: every chosen zone was refused (2026-12-10).
  - A throw outlines the object thrown too; it sits in the thrower's inventory and is left out
    (it was said as "catches Spiked Bulb", 2026-12-10). An object that bursts when it breaks
    is previewed by the game with its template's own Throw action radius (`OnUsePeaceActions`,
    `FallbackPreviewRadius`, 4 m for the Spiked Bulb, whose destruction casts
    `Projectile_SpikedBulb` with `ExplodeRadius` 4). The throw's own outline does not hold that
    burst: the bulb missed the ettercap, broke, and hit three of the party with only the bulb
    said. So for such an object everyone in the fight (the party, out of one) within that
    radius of where the flight ends is caught as well, said first with the reach: "bursts, 4 m,
    hits allies: Astarion, Wyll, Gale, catches Ettercap". The aimed creature is named there too
    (a miss still bursts beside it), and so is a party member down at 0 HP.
  - What a spell leaves on the ground is not said: in the game's spell data the surface is as
    large as the blast or smaller in 145 of 150 spells with both, and the player knows the spell.
- Later: for area spells, period cycles the best aiming spots (most enemies, fewest allies).

On the pad the game's own target cycle is the list. Each d-pad step to a new target is said by
the world layer exactly as period says it, preview included; a target that stays is not said
again unless a press asked for it. The cycle offers what the party sees, as a sighted player
sees it, while the scanner lists what the acting character sees; a target the scanner does not
hold is read from the creature itself (`targetItem` in the world host, its side from the combat
host), with place, health and the one preview, but no place in a list. Before, those were said
by name alone (2026-12-04: Barton named bare 43 times in one fight); they are logged as
`target-outside-scanner`. The cycle holds only what the readied action may target in
reach (the spell's `CycleConditions`; Mage Armour: allies without armour within 1.5 m), so it
can hold one target or none. A press of previous or next target (d-pad left, right) is said in
one place only. While the cycle holds more than one, that is the game's target change: the game
moves its target a few frames after the press, and reading on the press said the old target
before the new one (heard 2026-12-04, every name twice). A cycle that cannot change is said on
the press itself, by the game's own count of what it holds (`SelectableObjects`): its one
target again, the one the game hovers when it keeps no selection, or "No target" when it holds
none. That is the pad's general rule for a press that moves nothing (`docs/graph-kernel.md`,
follow mode). The hover counts as that target only when the cycle holds it: with an action
just readied the game rests its hover on the character itself, which was said, with "Target
cannot be self", on the first press before every Sneak Attack (2026-12-05). The character
itself is a target when the cycle holds it (Mage Armour on Gale). The game's cursor text is not read on the pad: the game rewrites it by itself when a
turn begins and after every action ("Main hand attack, 75%"), and reading it cut the combat log
short (heard 2026-12-03).

## Movement

First Backspace plans: "Reachable, costs 6 of 9 m, 3 left." Second Backspace on the same spot
walks (to be replaced by plain left/right clicks, see the world-click rework). No time limit between presses.

A planned walk that would provoke attacks of opportunity says so after the route, queued:
"provokes attacks of opportunity". The answer is the game's own move preview, the
`ActiveTask.AoOWarning` behind the "Provokes Attack of Opportunity" line on a sighted player's
cursor (`CursorText.xaml`): on the keyboard the hover names the planned spot as a resting mouse
would (`previewWalk` in the combat host), on the pad the game's cursor already stands there. So
the player hears exactly what the game shows, and nothing when the game shows nothing; which
exemptions (Disengage, hiding, an enemy without its reaction) that flag already honours is being
read from the game, not assumed. It is read once the game's answer has settled (as above) after its preview task is a move
(`CharacterTask_MoveTo`) whose `Target.Position` lies within 1 m of the spot, so the warning is
that walk's; before 2026-12-07 it was read a fixed 0.12 s after the hover. The first version
also waited for the task's `PreviewPathCalculated`, and the fight that afternoon took it back:
four planned walks, the task's target exactly on the spot each time, and the flag never set, so
no warning could ever have been said. It is only traced now, with `PathDistance`, until someone
learns what it marks. A move preview that does not come within a second says nothing and is
traced. Rogue Trader Access names the enemy on its plant
line; the game's flag does not, so neither do we yet. A 4.4 m walk past Andorn drew one with no
warning (2026-12-05), which is why it is there.

Beyond this turn's movement (2026-11-28, the player's request), the move goes as far as the
movement allows along the game's own route:

- Planning says "Too far, 40 m. This turn 8.7 m of the way, 31.3 m still to go". The second
  press walks to that point and says "Moving 8.7 m toward Transponder, 31.3 m still to go".
- The cut point is the route's own nodes, measured from the character to the movement left
  minus 0.3 m. The game then gives its own route to within 1.5 m of that point; its end is
  where the party stops, and its length must fit in the movement left. When it does not, the
  cut steps back 0.5 m at a time. The first version snapped the cut onto ground with the
  cursor's surface check and never moved. A point on a 41 m straight leg floated 1.45 m above
  the ground under it, the check refused it, and the player heard only "too far". Live after
  the fix: the cut at 8.7 m cost 9.1 m by the game's route, so the next one back, 8.6 m, is
  used with 9 m left.
- Difficult terrain costs double in the game while the route's length is geometric, so a cut
  across it may still be refused. Not yet seen.
- Orders in a fight went through the story's own Osiris commands on the server
  (a11y-world-server) from 2026-11-28 to 2026-12-08. In the Avernus fight (live 2026-11-28)
  both ways the mod had were refused: the controller order (`Ext.Navigation.ActAt`) answered
  "no executable action for target", and the injected left click did nothing, on the ground
  or on an enemy, even with the game's preview saying it could.
  - Moves: `Osi.CharacterMoveToPosition(char, x, y, z, "Run", event)`, with the server's own
    check of the movement left (`M.combatMove`). Lae'zel 1.5 m, movement 9 -> 7.5.
  - Actions on a creature: `Osi.UseSpell(char, spell, target)` (`M.combatUse`). With the boar
    out of reach Lae'zel ran her movement and kept her action, which read as the game keeping
    its rules. It did not: a cast through UseSpell charges nothing. Live 2026-12-08 lenar shot
    Piercing Shot, an action and once a short rest, five times in one turn, and the game kept
    readying it, since it had never been charged (combat trace: five "server use" lines, no
    turn between them). The pad's A cannot do that, and the keyboard must not either.
  - Both are gone: an action and a move in a fight are the player's own click again, now as
    the game's `Action1` event (see "Using an action"), so the game casts or walks and charges
    the action, the cooldown and the movement itself, refusing what it refuses a sighted
    player. The click of 2026-11-28 had two causes for doing nothing, both found since: the
    wrong character below, and injected input dying while the keyboard and mouse belong to no
    player after the pad (2026-12-04, Shift+I).
  - Three of the game's refusals are ones its own click walks past: "Target is too far!",
    "Target is out of sight!" and "Path is interrupted!". A sighted player clicks through them
    and the character first walks to where the action can be used. I held them back as dead
    clicks until 2026-12-09, when both Jumps clicked at the cursor under "Target is too far! |
    Path is interrupted!" were made, and the player found creatures said to be blocked struck
    after a walk. I and the pad's A now click through them (any other reason beside them still
    refuses), and each such click is traced in `combat-trace.txt` two and eight seconds later
    ("walk-first"): how far the character went, the movement it cost and the log lines that
    came, to learn whether the game always finds the way.
  - It does not. On 2026-12-10 three clicks on a phase spider up in its web, under "Path is
    interrupted!" alone, moved nobody, cost nothing and drew no log line, and the player, who
    had heard only "Fire Bolt on Phase Spider", tried twice more. A click through these
    refusals that has done none of the three by the first look now says the game's reason
    after all, and is not followed further; a new click ends the watch on the one before. The
    first look came after two seconds, which was heard as a long wait the same day; a walk the
    game starts shows within frames, so it comes after one second now. A refusal says only the
    reason: "Path is interrupted!, 55% to hit" had sounded as if the bolt was cast after all.
  - A click the game accepts can do nothing too. On 2026-12-11, out of a fight, its preview said
    yes for the main-hand attack on a web 37.7 m of way off, the click went, and lenar neither
    moved nor struck while "Main Hand Attack on Web" was said. A click accepted with the game's
    firing spot a walk away is now followed by the same first look, and one that did none of the
    three says "Nothing happened".
- That refusal had a second cause. ClientControl was on two party members, Shadowheart and
  "Us" (the intellect devourer), and `Nav.me()` took the first, Us, whose turn it was not and
  whose input controller was inactive. Routes and cuts were then measured from Us while the
  game acted for Shadowheart, and the point clicks came back "cannot execute"
  (A11y/combat-trace.txt). `Nav.me()` now takes the character whose input controller is
  active, and keeps the last such one through an enemy's turn.
- The goal is kept across turns: each of our turns starts with "to Transponder: 31 m, about 4
  turns". It is dropped on arrival, at the end of the fight, or when a move in reach is
  planned somewhere else.
- I on an enemy with nothing readied: within reach the game walks and strikes, as before.
  When the game refuses and the enemy is beyond this turn's movement, the first I plans the
  walk ("Too far, 15 m. This turn 8.7 m of the way, 6.3 m still to go") and the second runs
  toward it as far as the movement goes ("Moving 8.7 m toward Imp 3, 6.3 m still to go"), and
  the enemy becomes the kept goal. One press walked at once until 2026-12-09, when a press
  meant for a Magic Missile the game had just used up sent Gale 8.5 m toward a spider 38 m
  away by its route. The plan holds for that enemy, turn and spot.
- The game's own handling of an out-of-range move order was not tried first; the move goes
  through the same controller order as a normal walk.

## Keys that answer

- R: status. Name, health, action, bonus action, reaction, movement, then the character's effects
  by name, buffs and harms alike, as the icons under its portrait and on the bar show them
  (`SelectedCharacter.StatusEffects`). R was meant to say them from the start, but the list it
  reads was never filled, and none was said until 2026-12-09. Their turns left are on the
  game's card.
- Shift+R: initiative order in one line.
- U: who is around, in groups, in a fight or out of one (since 2026-12-10; see
  `docs/world-navigation.md`, "Who is around, in groups").

Final keys must be checked against world navigation (L is taken) and the game defaults.

## Automatic

- "Your turn, Us, action, bonus action, 9 m" / "Imp's turn, enemy".
- Every combat log line: hits, misses, damage, saves, deaths, conditions. A line is new by
  the entry itself, not by its place: the game puts a late damage line or a death under its
  attack, above lines already shown, and reading only the end said the last line twice and
  lost the inserted one (2026-12-04). However many lines come at once, all are said: a cap of
  eight left a whole Ice Knife unsaid, a death among it (2026-12-06). Fewer entries than before
  is the game trimming a full log by more than it adds, and its new line is said as any other
  (the old place rule took it for a refill and said nothing). The one batch left out is
  the game's refill of the whole log after a load, known by no entry from before being left;
  it is logged as "log rebuilt" in the combat trace.
  Out of a fight only some lines are said (rolls, being spotted, harm, statuses, deaths); a heal
  on one of the party (`ls.VMHealedEntry`, "lenar healed Astarion by 12 hit points") is one of
  them since 2026-12-09, when a heal cast to try the spell levels went unsaid.
  A poll that finds the same count, first and last entry reads nothing more: any new line
  changes one of them. Every five seconds the whole log is read anyway, and a line found there
  under an unchanged count, first and last is logged as a warning (2026-12-07).
- The steered character's name when it changes (F1-F4, [ and ], a portrait click), in and out
  of a fight (2026-12-05). Not when the game loads, and in a fight not when a turn
  announcement made within 0.4 s, before or after the change, already names them.

## BG3 additions

- Reaction prompts: a graph screen with React / Don't react.
- End turn stays the game's Space. Optional: with an action or bonus action left, warn once
  and require a second press.

## On the pad

The pad is another input to the same fight, not another fight: what the keyboard says, the
pad says, from the same code. Checked live on 2026-12-03 unless said otherwise.

- The fight is read from whichever HUD widget is up (the pad's HUD has no `HotBar`). Turns
  ("Your turn: Shadowheart. Shadowheart: action, bonus action, reaction, 9 m movement";
  "Intellect devourer's turn, enemy"), the combat log and an end-turn request are said as on
  the keyboard. Turns have one source, the game's turn state read here: the game's own turn and
  fight-start banners (notification types `CombatTurn`, `CombatStarted`) are left out of the
  notices reader, which said each of our turns a second time ("Your turn. Lae'zel"). One of
  ours acting before the HUD lists the party in turn is not said until the list fills; it had
  been said as another's turn ("Lae'zel's turn") and never corrected (2026-12-04). One of the
  party at 0 in that list is named with the game's word, "Your turn: Tav, Gale Downed", so it
  does not sound as if it could act (2026-12-05: Gale named among those acting for four rounds
  while she lay dying).
- Actions come from the game's own radial, not from the Tab screen: the graph follows the slot
  under the stick, the spell variants fly-out and the quick menu on the view button, with the
  tooltip in the reader on Back (`docs/graph-kernel.md`). Choosing a slot is announced as a
  readied action is on the keyboard: "Aiming Fire Bolt". The radial is titled by its page, the
  bar the shoulder buttons turn to, in the name the keyboard bar gives it ("Common", the class's
  name, "Items"), with its place: "Cleric, page 2 of 3". It is not called "Radial menu", and an
  empty slot says nothing: the game plays its own sounds for both, and the words came before
  every slot of a fight, 115 times, and 36 empty slots as "empty" (2026-12-05).
- Targets are the game's own d-pad cycle, each said as period says it, preview included (see
  Targeting). A is the game's own confirm, where Enter and I are on the keyboard. A target the
  game will not take, it refuses in silence, so the A says the game's reason, as I does ("Can't
  reach destination"); the three it walks past are its own to carry out (see above). Heard missing on 2026-12-04: Charge, Sneak
  Attack and Sleep pressed again and again with nothing said. The A that picks the action on
  the radial does not count; it aims at the character itself.
- The reaction prompt is followed in the graph.
- The keys that answer sit under a held Back: Back + Y status (R; the aim breakdown, O, while
  aiming), Back + X turn order (Shift+R), Back + Start the summary (U), Back + LB / RB the log
  (L / Shift+L). End turn is the game's Y, cancel it the game's B.

Moving in a fight is not moving out of one. Out of a fight the left stick walks the character:
the running task is `MoveController`, and the camera's `SelectMode` is off. In a fight the game
never runs `MoveController`. On our turn `SelectMode` is on, the stick moves the game's own
selector over the ground, the preview task is `MoveTo` with its cost, and the character stays
where it is until A, when `MoveTo` runs and it walks. On an enemy's turn `SelectMode` goes off
again. So the stick is the pad's first Backspace, the plan, and A its second, the walk.

The pad's cursor follows that selector on our turn (the camera's look-at point), so the stick
plays the wall tones and sonar as W, A, S, D do. The camera is read every 0.2 s, so the cursor
counts as moving until it has stood still for 0.45 s; then the keyboard's resting line is said
once, "Path length, Remaining movement", in place of the game's cursor text; resting on the
character itself asks for no path, as there is nowhere to walk (the game finds no route to the
ground it stands on, which was said as "No path to cursor", 2026-12-04). Readying an action
or picking a target makes the game jump its selector onto the creature; as the keyboard's cursor
stays put while period and comma choose, the pad's does not follow those jumps while an action
is readied. A move the left stick makes with the action readied and the radial shut is
followed and heard as without one (2026-12-06), so a spot can be planned while aiming; the
first such push is logged as `pad-aim-stick`, with where the game had its selector.

The game moves that spot by itself as well: onto whoever acts, back to the character when our
turn begins, onto the target after an action. Each of those was said as if the stick had moved
it, the character and "No path to cursor" over the turn and the combat log (heard 2026-12-03
and 12-04). So the cursor follows the spot always but speaks only for a move the left stick
made, from the push until it has rested after the stick is let go (`Pad.leftStickPushed`, past
the walk-cancelling dead zone). A move the game made alone is logged once as
`pad-follow-quiet`. Out of a fight the pan mode keeps the same rule. The keyboard's cursor never
follows the camera and is moved only by its keys, so it had nothing to change.

B and a flick of the left stick step the cursor one cell, the keyboard's Shift+W, A, S, D, with
the same readout (`docs/world-navigation.md`, "On the pad"). A stepped cursor stays where it was
stepped until the game's own spot, its d-pad target or the character moves. In a fight, on our
turn, the game's hover is put on the stepped cell (the combat host's aim override, as B + X
uses it), so the game's own A acts there: walks there, or casts a readied action at it. After a
step the resting path line follows the cell readout instead of cutting it off, on the keyboard
too. The steps are `pad-step` records in the world diagnostics.

Still to compare by ear, since the pad has no Tab screen: what the screen gives that the pad's
HUD and radials may not. Spell slots and other resources (R names action, bonus action,
reaction and movement only), reactions on or off, Flee, casting at a higher level, the weapon
set and the light source.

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

**Native since 2026-12-03.** The hover a hit writes is built in one place, `WorldAction.h`
(`ClassifyHit`, `PlaceHover`, `AimHover`), and `Ext.Navigation.WriteHover(point, entity)` writes
it for the frame; the Lua post-update calls it and keeps only the timing (what is aimed, and
until when). The kind matters: an item is 1, a corpse 2, a living character 0, as ActAt has it.
A Lua copy that knew only dead or alive wrote an item as a living character when the object
menu (B + X, Shift+I) aimed at one, and the game then hung in its own update. Unlike ActAt,
WriteHover leaves the controller's `Selection` as it is; whether the pad's X wants the
selection set instead of the hover is still to hear.

## Using an action (live 2026-11-20)

Installing the client Spell task does not attack: `ActAt` on the aimed imp chose task type 4
(Spell, priority 25), installed it ready, and nothing happened; the combat log showed only the
imps' attacks. The task takes its target from the click. So use is the player's own click: the
aim override keeps the hover on the target (or on the cursor point for Enter), and the game's
`Action1` event, the one the left button and the pad's A are bound to, is fired through the
game's own dispatch (`Ext.Input.FireInputEvent`, as Shift+I fires ContextMenu), pressed and a
frame later released. The fork fires it with the raw input of the player's own binding of the
event (`InputScheme.InputBindings`), so it arrives as the left click. Until 2026-12-08 it was
`Ext.Input.InjectRawInput("left2", pressed, 1)` into the game's raw input injection queue
(`InputManager.InputInjects`), which the game drops while the keyboard and mouse belong to no
player: after the pad it took no injected right click (5 of 6 menus before the radial, 0 of 25
after), while the pad's own B + X always worked. On the pad, a move the layer gives (a goal, a
walk in a fight) is the pad's A tapped on the aimed point; a readied action the player uses
with A. A move with an action readied cancels it first, as a sighted player's right click
does, or the click would cast there. The OS cursor does not move. No AI or Osiris casting.

The OS cursor not moving has a price we met on 2026-12-10: in one game session not one fired
click did anything, sixteen attacks and three walks, while the game's preview under the hover
said yes each time and the same click on the same Ettercap had hit an hour before. The trace
said only that the event went out. So each fired click now traces what the game's dispatch
answered, which listener took it (by its vtable's place in the executable, comparable between
sessions), the player's device as the input manager keeps it, and where the game believes the
pointer is (`Ext.Graph.MouseOver`: over the interface or the world, the position, and the
element under it with its named ancestors). A click with the pointer resting on the interface is
the interface's, not the hovered target's; whether that was the session's trouble is for the
next dead click to tell.

It told the same evening: eleven attacks and four walks, every one with the game's pointer on
the action bar's background (`HotBar > HotbarsBg`), unmoved through a reload and a new turn. The
game keeps its own pointer, a position in window pixels that only its SDL pump writes, on a real
mouse movement; the interface works out from it what lies under the pointer, and a keyboard
player's pointer lies wherever it was left. So before every click the layer looks where the
game's pointer lies, and if that is the interface it rests the pointer on open world
(`Ext.Input.RestCursor`: the game's own pointer, then the game's own mouse motion event, so the
interface looks again, as after a real move; the OS pointer is not moved and the game does not
change device). The first spot is taken at the key press itself, so it settles in the two frames
the hover waits before any click; further spots are tried in turn, each looked at two frames
later. The click goes out once the game finds no interface under the pointer, or is not made and
that is said. An action's own sentence ("Attacking Imp", "Fire Bolt on Imp") waits for the click
to go, and a click not made says only why: "Attacking" was said for a click never made. Every
rest is traced with where the pointer was and where it went. The hover a click needs is held a
full second from the click itself: a readied attack from the bar is let go on the combat tick
after its click, and that release now waits.
With nothing readied, I on an enemy is the same click with a temporary hover (one second), the
game's default attack; the game readying its default attack under that hover is not announced
as aiming. Beyond this turn's reach I walks this turn's part of the route toward the enemy, as
a move, and keeps it as the goal. Where the route says beyond reach and the game's preview says
the attack can be made, the yes must hold for half a second: on a phase spider up in its web the
preview went yes and no every few frames, and a press that caught a yes attacked into nothing
instead of walking (2026-12-10). A yes that holds, as for an enemy beside a character with no
movement left, is an attack.

Tried and failed, live 2026-11-20: an SDL `SDL_MOUSEBUTTONDOWN`/`UP` pair pushed through SE's
`SDL_PollEvent` hook was ignored by the game (the hover readied the attack, nothing ran).

Hovering a creature or a body makes the game preview its default attack in `ActiveSlot` with
`SlotIndex` -1; a slot readied from a bar has its real index (0 and up). Only the latter is
"aiming". The pad's radial, though, readies the main-hand and ranged attacks into slot -1 as
well (2026-12-04: nothing was said, the HUD counted as plain, and A went to the scanner, so the
attack never reached the target while Charge, chosen the same way, did). The radial tells the
combat host which action the stick is on; slot -1 holding that action within two seconds is
readied, and stays so while the game keeps it. Lae'zel's ranged attack used by I on 2026-11-20 hit (5 piercing) and killed; two
earlier attacks (Hamstring Shot, Fire Bolt) logged only their "uses" line, cause unknown.

Fight state, turns and the roster come from the character's components
(`CombatParticipant.CombatHandle.CombatState.Participants`, `TurnBased.IsActiveCombatTurn`):
live 2026-11-20 the `CombatantsOverlay` widget was not found during a fight, so nothing was
announced. The overlay now only lends its order when present. It was looked up by its
`x:Name`, while widgets are found by their `ContextName` first, and the overlay's is
`Combatants` (`CombatantsOverlay.xaml`); it is now looked up by that.

Who counts as an enemy is the overlay's word too: each portrait's
`CurrentCombatant.PlayerRelation`, which the game tints the frame by (`TurnOrderLib.xaml`:
Enemy red, Ally green, Regular neutral, Player ours). It was the combat team, anyone outside the
party in a team other than ours, and the grove fight of 2026-12-07 showed why that was wrong:
Wyll, Zevlor, Aradin, Barth and Remira fight beside the party in a team of their own, each turn
of theirs was "enemy", the reach sounds tested them as targets and the safe tock as threats, and
an area spell would have counted them among the others instead of warning about them as allies.
For a creature the overlay does not show, the server's own relation from the world's last scan
decides (`Osi.IsEnemy`, the same word the scanner's categories come from), so the scanner and the
fight cannot disagree about it; the team decides only when neither is there. A relation the layer
does not know is logged once as a warning, as is whether the value reaches Lua as that word at all.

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

- **LeftPart**: `ClassIcon` button (opens the character panel, arg `ToggleCharacterPanel`; its
  tooltip is the `ToggleInventory` input event's caption and key), `Portrait` with `HealthLabel`
  ("10/10") and the tooltip "Double-click to centre the camera" (`h6f500b99`), which the class
  icon said by mistake until 2026-12-13.
- **LevelUpHolder**: `HotBarLevelUpButton` (`StartLevelUp`, parameter the selected character),
  text `he3ccedd0` ("Level Up"). Collapsed unless `Stats.Level.LevelUpAvailable`, and in combat,
  downed or dead; disabled while `UIData.AllowInteraction` is false. The game has no key for it.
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
