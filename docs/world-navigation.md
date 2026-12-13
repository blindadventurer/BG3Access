# World navigation

The players' key list is [keys.md](keys.md); this page is the design.

This is an altered port of WotR-access's exploration cursor, review scanner,
keyboard controls and navigation audio. It requires the BG3Access native Script
Extender build, both updated bootstraps, Lua modules and the sound assets.
`just build` builds these without installation; `just install` installs them when
the game is closed. See [third-party notices](../THIRD-PARTY-NOTICES.md).

The exploration cursor starts at the controlled character. Moving it explores
terrain without moving the party. The review cursor selects a nearby object
without moving the exploration cursor. Home transfers the exploration cursor to
that selected object. Backspace requests movement; Enter requests the game action
at the exploration cursor, and I requests the action on the review target.

| Keys | Action |
| --- | --- |
| Ctrl+Shift+A | Toggle navigation focus; off returns world keys to vanilla/legacy handling |
| Ctrl+Shift+M | Spoken mod settings: navigation settings, key rebinding, audio glossary |
| WASD or arrows | Move the exploration cursor continuously |
| Shift+WASD or Shift+arrows | Move the cursor by cells; default cell size is 5 feet |
| Q / E | Turn the navigation listener left / right |
| Shift+Q / Shift+E | Turn 45 degrees |
| Page Down / Page Up | Review next / previous object |
| Ctrl+Page Down / Ctrl+Page Up | Next / previous scanner category |
| Shift+Page Down / Shift+Page Up | Next / previous subcategory |
| Home or slash | Move exploration cursor to the review target |
| K / Shift+K | Read cursor / character position |
| I / Enter / Backspace | Act on review target / act at cursor / move to cursor |
| Shift+I | Open the game's own menu for the review target |
| C | Recenter cursor on the controlled character |
| Z / X / Shift+X | Current location / review description / cursor location |
| Period / comma / N | Review enemies / allies / neutral characters |
| M / B / V | Review interactables / points of interest / exits of the cursor's room |
| Shift plus a review shortcut | Review the previous entry in that group |
| Ctrl+comma / Ctrl+period | Browse the next walkable surface above / below |
| Semicolon | Ping the review target's route |
| Shift+Semicolon (Ö on a German keyboard) | In a fight: who can reach the planned spot next turn, else the character |
| Ctrl+Shift+O | Cycle continuous cursor, cell cursor and overlay off |
| Ctrl+Shift+F1 | Cycle wall tones: off, while moving, changes, continuous |
| Ctrl+F1 | Name the keys that matter here: cursor, acting, scanner, describe; in a fight its keys too |
| Ctrl+Shift+F2 | Cycle sonar: off, while moving, continuous |
| Shift+F1 / Shift+F2, held | Play wall tones / sonar while held |
| Y / apostrophe | Request game examination of review / cursor target |
| Tab | Open the action bar (combat HUD, `docs/combat.md`) |
| R / Shift+R | Character status / turn order |
| U / Shift+U | Who is around, in groups / the same as a list |
| L / Shift+L | Combat log: one line older / newer |
| O | While aiming: hit chance and damage breakdown |

While an action is readied (aiming), period and comma also aim at the creature they
announce and add the game's preview; I uses the action on it, Enter uses it at the
cursor and Backspace cancels it. In combat with nothing readied, I on an enemy attacks
it with the main hand, and the first Backspace
plans the walk (cost and what is left) and the second, on the same spot, walks.
With nothing readied, in a fight or out of one, I on an object that can be broken attacks it
once.
The game's own Tab, R, U, L and O, and the other actions on keys this layer owns,
are moved to Ctrl+key by `tools/rebind-vanilla.ps1` (run by `just install`).

When the cell cursor is primary, Shift uses continuous movement instead. Cells
belong to this accessibility overlay; BG3 still uses free-form movement. A cell
can be browsed off walkable ground, but the movement command requires a known
walkable surface and a complete game path. Floor browsing works in either mode.

The settings are the mod settings' Navigation page, beside Key bindings and the
Audio glossary; Ctrl+Shift+M opens them, and so does the BG3Access tab the graph adds
to the game's Options (`modTab` in a11y-graph-host, over the world's `n.settings`).
Settings use Up/Down to select, Left/Right to change, Space for help and Escape
to go back. On a binding row, Enter starts capture; press the new chord or Escape
to cancel. Conflicting chords are rejected. Settings are saved in
`Script Extender/A11y/world-navigation.json`. Outside these settings, Space keeps
BG3's existing action. Dialogue, context menus, text editing, UI graphs, controller
input and background windows release world input. Focus loss, reload, scene or
character changes and a 500 ms expired native lease discard pending commands.

Characters are sorted into enemies, allies, neutrals and corpses. A dead
character is neither an enemy nor an ally to the game, so death is checked first
(`Osi.IsDead` on the server, the `Death` component in the client fallback);
corpses use the corpse sonar sound, and the neutral list holds only living
characters. Corpses were a subcategory of Characters until 2026-12-07; a body is
searched as a chest is, and a player stepping through the living did not want
the dead among them, so they are now a subcategory of Interactables, beside
containers, and come with M.

The player's own party (the client's `PartyMember` component) are allies the
player already knows by name, and they walk with the cursor. A party member is
said by name alone, without "allies"; an allied stranger keeps the word. The
sonar leaves the party out unless the scanner is on Characters, all or allies,
and never pings the controlled character itself, which stands at the cursor.
The cursor's enter and leave sounds pass over the party in the same way.
No entry repeats the kind its list is made of: inside the enemies subcategory,
or on comma's review of allies, the kind word is left out.

Furniture and tableware are set aside. In the chapel of the Overgrown Ruins (2026-12-04) 16
chairs, 13 candles, 24 bedrolls, 8 benches and 11 tables stood among 206 object lines, and the
puzzle's cracked stones and levers were lost between them; in its kitchen some 45 forks,
plates, cups and milk cans filled the items. The game has no clutter or junk flag, and the item
template's `Unimportant` could not be read, but every object's stats inherit from a family
(`Object.txt`: `OBJ_Chair` using `_Furniture`, `OBJ_Candle` using `_LightSource`, a fork using
`OBJ_KitchenwareGeneric`). An object whose stats come down from `_Furniture`, `_LightSource` or
`_Decoration` is furniture, as long as it offers nothing but what furniture offers (chairs and
benches `Sit`, bedrolls `Lie`, candles and braziers `StoryUse`); one from the kitchenware,
plate, cup, bowl or bucket entries is tableware; an entry of the story's own (`QUEST_...`, the
camp's bedroll) is neither. With "Furniture and tableware only in their own subcategory"
(`hideFurnishings`, on by default) they are in no list but their own, "furniture" under
Interactables and "tableware" under Items, Everything included; a story mark or the game's map
marker keeps one in the lists. They stay in the scanner, so the cursor still names them and an
action still reaches one. With the setting off they are listed as before, and their own
subcategories hold them as well.

The scanner maps the controlled character's `SightEntityViewshed` sight GUIDs
through the game's `ServerSightAggregatedData` to visible entity handles. Network
peer identities and their local player slots are checked against character
ownership. A missing or stale
snapshot is reported as unavailable. It does not fall back to the level's full
entity list. Entity and place names come from the existing game localization
readers. Mod-owned words and settings labels have English and Russian vocabulary.
Points of interest include visible entities with the game's map-marker component;
exits use item portal components. Unknown categories remain empty when there is
no verified game entry.

Hazard scanning samples known ground and clouds along the same eight directions,
reporting the nearest encountered hazard of each surface type with the game's
surface name and description. It excludes invisible surface types. It does not
yet group every disconnected surface region or enumerate authored hazard volumes.

A walk says the hazard its route meets after "Moving": "ends in Fire" when the route's end
is in one, else "on the way: Fire, in 4 metres" for the first it crosses, sampled each metre
over the first 60 m. Ending in a hazard outranks crossing another, and the hazard the walker
already stands in is skipped until the route has left it (Rogue Trader Access's path preview:
"Ends in fire" over "Crosses fire", the starting tile skipped). In a fight the same part follows
the path length said where the cursor comes to rest, where it can still change the choice.

Terrain exploration remembers checked ground for the current character and scene
in the current Lua session. The live player does not carry an AI ground viewshed;
those components belong to gameplay lights and are not used as player visibility.
When that observer viewshed is absent, new ground requires a fresh entity sight
snapshot, the character's game-owned sight range, and an unobstructed game physics
ray at one metre above each ground point. Sight-through scenery is filtered using
the game's physics flags. Floor and ceiling hits remain blockers between levels.
This is a conservative physical visibility check, not the renderer's fog mask:
opaque scenery and items can limit discovery. It does not reconstruct all previously explored ground
from the save or combine remote party vision. Continuous browsing stops at a wall
or the boundary of known ground. Unexplored markers identify the last known point
along eight directions. Height remains part of surface sampling, object distance,
speech and route endpoint validation. A horizontal match on another floor is
never treated as a successful path. Coordinate path queries use a 0.25 m proximity
setting instead of the entity query's 3.5 m interaction stand-off, and the result
must still be complete and end within 0.6 m in full 3D. Spoken path length is geometric length;
remaining movement comes from the game's resource value. The controller applies
actual difficult-terrain, jump and action costs.

The copied WotR WAVs provide category sonar, route-result pings, compass feedback,
four directional wall loops and slope sounds. Wall tones report navigation or
physical obstacles; visibility boundaries alone do not count as walls. In
while-moving mode they remain active while a movement key presses against a wall.
Short movement taps queued between ticks also advance the cursor once.
Sonar uses stereo pan, distance
attenuation and pitch for relative height. Wall distance controls volume. The
slope tone was a loop, `up` or `down`, that sounded every change of the cursor's
height over a millimetre, pitched by their sum; the AI grid's floor is never
level, so it played over all walkable ground (heard 2026-12-09). It is now one
short `up` or `down` each time the cursor has climbed or dropped the game's
high-ground height since the last (`HighGroundThreshold` in Data.txt, 2.3 m: an
attack from that much above gains +2, from below loses 2; the tooltip says
2.5 m). A cursor set down somewhere new starts the count over; on the pad the
cursor follows the camera's spot or the walking character, and only a jump of
over 3 m does. Turning changes this navigation audio
listener. BG3's ambient/audio listener stays game-controlled. These cues use a
native WinMM stereo mixer rather than WotR's Unity/OpenAL backend.

`WorldUI.status()` and the bootstrap report include cursor, selected identity,
scanner availability, sight readiness, known tile count and native audio status.
The client action adapter scopes a temporary 3D picking target while calling the
game's task target preparation and activation functions. It does not use Osiris
coordinate movement or placement. Aiming a spell prevents the movement-only
command.

The September 30 gameplay test confirms that this direct callback adapter still
does not start walking or interaction tasks. Even valid ground commands return
`press=257 release=1` while `newTask=0 preview=-1 running=-1`; consumption of the
input event is not successful activation. The adapter presses and releases in
one Lua tick and restores picking before the game can update its task preview.
Inspection of the matching game executable shows that Action1 press starts task
preparation, while selection and entry into the running task happen in the
controller update. Action1 release clears the mouse press and hold time.

Further executable inspection identified a native activation route that does
not require an OS pointer or screen coordinates. `CharacterTask::GetPriority`
prepares targets using the scoped picking state. The adapter then uses
`GetExecutePriority` and `CanExecute` to choose the game's eligible action,
excluding dummy tasks and restricting movement-only commands to MoveTo.
`InputController::SetRunningTask(task, false)` is client virtual slot 15 (the
verified build's thunk RVA 0x4245940 leads to 0x1b3ef90). It checks
`CanForceExecute` and the existing task's exit gate, creates a replacement of the
chosen type in the controller's task array, installs the prepared instance, and
snapshots the starting data. The next normal controller update calls the task's
`Enter` and `Update` functions. The adapter does not assign Ready/RunningTask or
call Enter directly. Installed/readiness diagnostics are distinct from actual
movement or interaction completion. CharacterTask's AP-description method also
needed to move before IsReady to match the executable's slots 34 and 35.

Walking to an object needs its approach point, rather than a route to its exact
transform centre. Read-only queries for the Illithid Pod and Nursery returned
complete entity-target routes, while precise coordinate routes to their centres
failed. Walking to an object now uses the endpoint of that complete approach
route as a movement-only destination. Review reachability uses the same query.
Ground cursor routes retain the strict coordinate checks; object approaches
still reject partial paths and endpoints on another floor. Neither query result
alone proves that the character has moved.

Validation includes the native release build, the game's Lua dialect, visibility
and stale-reply checks, separate cursors, blocked/partial routes, overlapping
floors, settings, key ownership and decoding/mixing every copied WAV. Live
read-only probes verified the sight GUID mapping, the peer/player-slot mismatch,
and physics occlusion on the Nautiloid. After reloading both Lua modules, a
read-only check of the production bridge delivered 13 visible entity entries;
the client scanner resolved all 13, and a nearby ground trace advanced while
obstructed and lower-floor samples remained unavailable. This did not move the
party or inject keyboard actions. The navigation port has been deployed;
automated checks and deployment hashes do not prove heard speech or audio.

The November 19 gameplay test on the Nautiloid confirmed movement through the
running-task path. Each Backspace command installed MoveTo and the character
arrived at the route endpoint, including one route that climbed about 4.7 m to
an upper level. Looting a corpse installed Loot (type 20). Using items with a
`UseAction` component did not work: only MoveTo reported a non-negative priority,
so the character walked toward the item instead of using it. Examination is not implemented;
`ActAt` refuses it before preparing a target.

Installed still is not done, and the player heard no difference: on 2026-12-10 lenar stood still
for four objects, three cocoons 2 to 4 m up and a backpack, each said as "Interacting with", and
nothing told why. So an interaction with an object on the keyboard now has the game's own answer
around this route, as I has in a fight (`h.actChecked`). The object is hovered first, as a click
would (the combat host's aim override), and the game's preview read: a refusal (`CanExecute`
false, with the game's reason lines) is said, and nothing installed, when the preview is one of
the object's own tasks (use, loot, pick up, talk and the like). On an object the character could
attack, the hover's preview is the default attack (`DefaultTargetAction`), and its "no" is the
attack's, not the interaction's: that one is logged (`interaction-preview-other`) and the
interaction goes ahead. An object out of reach
(over 2.5 m) is then followed (`h.followAct`): the character moving, or a screen over the world
(loot, dialogue, a menu), is the interaction under way; neither within 1.5 s and the game's
reason is read again and said, or "Nothing happened". An object within reach changes nothing
that can be watched (a lever, a door beside the character) and is not followed. The pad keeps the
route alone, since its target and preview are the game's own there. The records are
`interaction-refused` and `interaction-outcome`.
The preview is for the hover's own action, which need not be the task `ActAt` chose: a cocoon
2.5 m up that can be destroyed was previewed as possible with no reason, and lenar stood still
twice (2026-12-10). With no reason from the game, its pathfinder is asked for a way to the object,
as the scanner asks for reach, and "No way there", with the height when it is a metre or more,
is said; "Nothing happened" only when a way exists. The record carries `way`.

A read-only probe recorded the game's own picking state while the OS pointer
hovered targets. `PlayerPickingHelperInner2.Flags` is a hit kind. An item hover
sets `Flags=1`, `Item`, `Tooltip` and `PlaceableEntity`, while
`PlaceableObject` stays empty. A corpse hover sets `Flags=2` and only
`DeadCharacter`. Both hit slots hold the same hit. The adapter previously
zeroed `Flags`, filled only the first slot, and left `Tooltip` empty.

The executable explains the item-use failure. ItemUse's `GetPriority` (slot 9)
reads the `PlayerPickingHelper` through `PickingHelperManager.PlayerHelpers` and
returns -1 unless `Inner[0].Item` equals `Inner[0].Tooltip`. Dialog's
`GetPriority` takes its target only from `Inner[0].Tooltip`, and refuses when
bit `0x2` of `field_154_Flags` is set. Neither reads the hit-kind flag. The
adapter now builds the observed item and corpse layouts, and gives living
characters `Character` and `Tooltip`. These functions were located in the
Ghidra project's June 4 executable by byte patterns taken from the running
September 21 build (Steam build 25605617); the project's addresses do not match
the running game. Item use and dialogue with the corrected layout, examination,
and lower-floor routes still require live confirmation.

The living character's kind was read from the running build on 2026-12-09 (Steam,
`bg3_dx11.exe`, capstone over `.pdata`, no Ghidra). `Flags` is two bits rather than a kind
number: bit 0 an item, bit 1 a character, living or dead, the handle telling the two apart.
The mouse's raycast job sets `2` for every character it hits (`0x141c44a81`) and `1` for an
item (`0x141c44c73`), and the game's own hover for a chosen entity (`0x141c49310`) writes
`Character`, `Tooltip` and `field_58` and sets `2` (`0x141c495d7`). Living characters had been
written with `0`, a guess: attacks worked, but the game's `ContextMenu` on a party member
opened nothing and its cursor took the hit for ground ("target point unreachable"). They
are written with `2` now; the menu on a character still needs live confirmation.

On the pad, MoveTo refuses unless the game's pad cursor is out, so a walk to a point is
evaluated as the pointer path evaluates it. Found in a test on 2026-12-02, where dialogue,
loot and pickup ran from the pad but every walk to a point was refused before any candidate.
The controller's flags read 27 on the pad and 26 on the keyboard; the difference is
`ControllerMode`. In the installed
executable (the build whose `SetRunningTask` thunk is still RVA 0x4245940),
MoveTo's `GetPriority` (slot 9, RVA 0x4263090) tests that bit and, when it is set,
returns -1 unless a gate (RVA 0x1b41980) accepts. The gate accepts while the
player's pad cursor is out, that is while `GameCameraBehavior.TargetMode` is 1,
and in a few party states. The handler of `ToggleInputMode` (input event 0xC0,
the left stick click) is what flips `TargetMode` between 0 and 1, and
`CancelSelectorMode` (0xC1) sets it back to 0. So the pad's "aim and press A" is
the same MoveTo, allowed only in that cursor mode. Nothing else in MoveTo, its
`Enter`, or `SetRunningTask` reads the bit. On the pad a movement command evaluates
MoveTo with `ControllerMode` cleared for the priority calls alone, the way the
pointer path evaluates it, and puts the bit back before the task is installed.
The log names the second evaluation (`pad-pointer candidate`). Heard on 2026-12-03: walks
to exits and unexplored openings started from the pad and arrived.

The same test explains a character that would not walk with the stick: the camera
read `TargetMode` 1 and `SelectMode` true, the cursor mode above, switched on by a
stray left stick click; in it the stick steers the cursor, not the character. On the
pad the host now logs a `movement-state` record whenever the running or previewed
task, the camera's modes or whether the character moved changes, sampled once a
second.

The game's own menu for the scanner's object (Examine, Talk, Pick up...) opens with
Shift+I on the keyboard and B + X on the pad, beside I and B + A for its default
action, as the game itself pairs A and X with its own selection. It reuses the
combat host's aim override, which names the object to the hover as for a click; the
game's menu input then opens it: on the keyboard the game's `ContextMenu` event itself,
fired through the game's own dispatch by `Ext.Input.FireInputEvent`, X tapped through on
the pad. An injected right button, and later an injected Shift+I, opened the menu only
now and then, and not at all after the pad (2026-12-04): the game drops an injected key or
click before any binding while the keyboard and mouse belong to no player, which after the
pad they do not. On the pad the game moves along the menu and the graph follows it; on the
keyboard the game gives the menu no keys, so the graph drives it as it does the
inventory's Backspace menu: the arrows move, Enter chooses, Escape closes.

Y and apostrophe open the game's Examine page for the review and cursor target the same
way, with the game's `UIPinTooltip` event ("Examine entity" in the key settings). Until
2026-12-10 they went to `ActAt`, which refuses examination, and said only "Inspection
unavailable", so the one way to a creature's resistances was the menu. The menu cannot be
opened with an action readied: its event is taken as a cancel, and Shift+I went unanswered
six times during an aimed attack that day. A sighted player does not cancel either. The
cursor's card (`CursorText.xaml`, `ExamineInput`) turns that key into `ExamineCommand` on
whatever the hover names, readied action or not, and the Examine page opens as a substate
of the player's interface rather than in place of it. The pad has its own examine, d-pad
down on the game's target (`ExamineTarget` on `ActionResources_c`), and is left to it.
The event itself did nothing: fired sixteen times in game the same day, on a cocoon and with
Fire Bolt readied on an Ettercap, it was taken and no page opened. `ExamineInput` is an
`LSInputBinding` on the card, which hears the widget's own input, not the game's event
dispatch. The keys now run its command natively instead (`Ext.Graph.RunCommand`, as the
world menu's rows are run), so its parameter stays the game's boxed handle of the hover.
From 2026-12-08 to 2026-12-10 Shift+I opened nothing: every press was dispatched, and no
menu came, fifteen presses in two sessions. The fork had begun to send each event with the
raw input of the player's own binding, and read the binding table with an eight-byte entry
where the game keeps six (bg3_dx11.exe steps the table by index * 3 * 2). Every binding
after the first was read out of step: ContextMenu went out as raw input 260, which is no
input at all, and Action1 found no binding and kept the old default. The entry is six
bytes in the fork since 2026-12-10.

Every context, command, controller and cursor record, including path completion and endpoint
checks, terrain rejection reasons and audio state, goes to the layer's log (`a11y-log`, channel
`world-nav`): `Script Extender/A11y/log-<session>-world-nav-<part>.txt` and the extender log,
one line each, `[world-nav] <seconds> <kind> <compact JSON>`. These distinguish input
delivery and query results from actions actually completed in the game. Nothing is dropped: a
full part is sealed with a line naming the next one, and each launch or loaded save is a new
session. The same record again is counted and said once as "repeated: the line above N times in
all". Files and the extender log are written at most once a second. Until 2026-12-09 each record
was printed as JSON over a hundred lines, which cost 40 to 100 ms a record, and
`world-diagnostics.json` kept only the last 100.
A record with a field JSON cannot take is written with that field as text, and the log says so
once per kind. Before that, one such field lost every command record in silence (2026-12-04,
afternoon on). The radar's lines (`[radar]`) and the slow-tick lines below (`[world-time]`) go
through the same log, each in its own channel.

A world tick that takes 20 ms or more writes one `[world-time]` line to the extender log: the
whole tick, the game's monotonic time in seconds (so the gap between slow ticks shows), the
number of scanner items, each part of the tick in order (context, pad, walk and
hazard, publish, keys, pad chords, movement, refresh, room and cues, settle, audio), the parts of the context read that took a millisecond or more (gate, widgets,
character, hud, camera, movement state, level, picking, actor, jump, sight request, rooms), then every
command it ran, every scan (forced or not, its item count, and in brackets each part of the scan that took a
millisecond or more: visible, remembered, marks, quests, unexplored, other levels, room exits,
portals, hazards), every list rebuild and every
diagnostic record, each with its time and count. A combat tick of 20 ms or more writes its own
`[world-time] combat tick` line. The d-pad lagged on 2026-12-06, and the log could only say that
the world's Tick handler took 50 ms or more some 39 times a minute, not which part of it did.
A fast tick builds nothing but its laps.

## On the pad

The navigation keys have pad chords, through the extender fork's pad input (`PadInput.h`): hold
B for navigation, hold Back for information, and a lone tap of either goes back to the game. The
action ids are the keyboard's (`a11y-world-keys.lua`, `M.pad`), so each chord does what its key
does.

Hold B:
- A: act on the review target (I). X: the game's menu for it (Shift+I). Y: describe.
- RB / LB: next / previous subcategory.
- R3: exits (V). Back: objects (M). Start: navigation settings.
- Left trigger: in a fight, who can reach the planned spot (Shift+Semicolon). The triggers are
  chord buttons through the fork too (virtual buttons 22 and 23, pulled past half); one the
  layer takes is shown to the game at rest until it is let go.
- L3: the cursor to the review target (Home). In a fight the game's hover goes there too, a
  metre short of it on the character's side, so the game's own A walks there as Backspace does
  (A on the target itself is its action, and there is none on an ally). Out of a fight the
  cursor only jumps; nothing walks. A move of the stick or the camera gives it back to the game.
  In a fight the ground at the target must be ground the game can walk to; when it is not (an
  enemy on a gallery above the party, 2026-12-04: the game's A said "Not reachable" at Torgga),
  the cursor takes the end of the game's own route, said as the nearest reachable point, or
  "no route".
- A flick of the left stick: one cell of the cursor in that direction, as Shift with a movement
  key, given when the stick comes back to the middle; held out, it repeats as a held key does.
  While B holds the stick, the game is shown it centred.

Hold Back:
- A: where am I. B: position. Y: status, or while aiming the hit chance and damage. X: turn
  order. Start: who is around. LB / RB: combat log older / newer. R3: ping the review target's
  route. L3: markers.

Both triggers, pulled together, name the buttons that matter on the world: the game's stick, A
and X, the scanner, acting on and describing the review target, and in a fight the information
chords for it, each said with its action's own name from the keyboard table. B and both triggers
name every B and Back chord of the current layout, leaving out what only a fight answers while
there is none. The pair is one more virtual button in the fork (21, `TriggerPair`), and nothing
is held back for it: a trigger pulled alone stays the game's at once (LT its party management,
RT its shortcut wheel), and only from the moment both are off rest are both shown to the game at
rest. Whether the game still opens something from the first trigger's short pull is for a live
test to say. Under B, B + left trigger waits for the trigger to come back alone, so B and both
triggers never also asks who can reach the spot.

On followed screens Back means something else: Back alone opens the tooltip reader, Back + X
says the prompts and Back + Y gives the game its own Back (`docs/graph-kernel.md`). Both
triggers say the prompts and then those Back buttons.

Two layouts, the "Pad layout" setting:
- dpad (default): the scanner on the bare d-pad (left / right the previous / next object, up /
  down the category), describe on bare R3, the subcategory on B + d-pad left / right; the game's
  Jump and Sneak move to B + d-pad up / down. Bare buttons are taken only on the plain world HUD,
  except up and down, which stay the scanner's while an action is readied (not on the radial):
  left and right are then the game's target cycle, and the game's own up and down stay under B.
- chords: every scanner step under B with the d-pad, and the bare d-pad stays the game's.

"Pad chords" in the settings turns all of it off; the pad is then the game's alone.

The pad steers the camera, not a cursor of ours, so the layer follows it. In the game's pan mode
(a left stick click; the look-at point 3 m or more off the character), the exploration cursor
starts from where the camera looks, and the camera distance warnings stay on while it pans,
since they tell how far it has gone. The navigation listener faces the camera's way, read from
its eye or, when that cannot be read, from its rotation. "Keep the camera facing north" (on by
default, both devices) holds the camera north as Mazzle's Whispering Eye does, so the stick, the
listener and the wall tones' four directions mean the compass; turned off, the camera gets back the
turning speeds it had. We learned the values from Whispering Eye and traced them in the game
afterwards (2026-12-10, `bg3_dx11.exe`): 45 is the camera's own reset angle (0x141fea9e0), the
camera adds 45.0 to the yaw it stores as `RotationY` (0x141e0d790) and takes pi/4 off when it
builds the view (0x141feb9b0), so the view's bearing is `RotationY` minus 45, 0 along +Z, the
journal map's up. Its input handler (0x141e0ee20) turns the camera only through
`XRotationSpeed` and `XRotationSpeedMouse`, it passes input only to a camera whose `Camera`
component `AcceptsInput` (0x141e0b7ab), and it never recomputes `RotationY`, so a write holds.

The game's own target on the pad (its d-pad cycle, and what it picks by itself as the character
walks) is said with period's line, kind included, but without period's "3 of 4": that place
belongs to stepping through a category, and the game's pick is not one. Walking with the left
stick out of a fight, the camera on the character, moves and looks at once, and the party
following passes the game's target from one companion to the next; each was heard with its place
and its review earcon over the whole walk (2026-12-07). While the stick walks, and until the
character has stood still for the pad's settle time, a new target is named without the earcon.
A panned camera or a fight's cursor searches a world that stands still and keeps it.

## Fog, rooms and exits, aligned with WrathAccess and WH40KRTAccess (2026-11-20)

Known ground is the game's own explored layer (the shroud grid below), not a physics
line-of-sight test from the character. The old test refused ground behind any prop or door
frame, so the cursor stuck and wall tones fell silent. As in WrathAccess, fog does not stop
the cursor: it glides onto any walkable AI-grid ground, `fog_enter`/`fog_exit` play when it
crosses the fog boundary, and wall tones report walls under the fog as well. Hazards are still
only reported on explored ground. A blocked diagonal carries on along the free axis; tangent
sliding stays the opt-in "Slide along walls". Gliding is silent apart from earcons
(`object_enter`/`object_exit` on an object's footprint, and with "Hazard sounds under the
cursor", on by default, `hazard-zone` on crossing onto a dangerous surface and the same half an
octave lower on crossing off it); on settling the object under the cursor is named only when
it changed, and settling on a dangerous surface plays `hazard-zone` once more. That is for
sweeping fire quickly to find where it ends, without the route's "ends in" after each step.
A loop while over the surface, and naming it, were judged too much noise (2026-12-09); the
hazard is the hazard scanner's list, the same as the route's.

Home stands the cursor on walkable ground at the target.

"Footsteps under the cursor" (off by default; "Footstep volume" very quiet, quiet or medium) is
WrathAccess's terrain sound: one of the game's own steps each 0.75 m the cursor travels, so
its pace is heard, on the ground's material, from the centre, as the cursor's own. In
WrathAccess the listener sits on the cursor and its steps are centred too, and the layer
hears everything else from the cursor as well. Silent while the character itself walks (its
real steps play then; on the pad the cursor is the walking character) and across a jump of
the cursor. The material is the AI grid tile's (`Material` in the fork's `SampleTile`, the
`MaterialType` names: Stone, Wood, Grass, WaterPuddle and so on).

The steps are the game's recordings, played from our own bank, `BG3ACCESS_FOOTSTEPS`
(`BG3Access/Public/BG3Access/Assets/Sound/`, built by `tools/build-footstep-bank.py` from the
game's `MOVEMENT.bnk`). It is registered as the hazard prototype's fire bank is, by
`SoundBanks.lsf` and `GameplaySoundBanks.lsf` beside it and a Sound resource per event naming
its file (`Content/Assets/Sounds/BG3Access/[PAK]_Footsteps/_merged.lsf`), and loaded with
`Ext.Audio.LoadBank` at the first step: the game finds the bank by its registration but does
not load it itself. It holds no audio: like the fire bank it copies the game's sound objects
under new IDs and names the recordings by media ID, streamed (type 2), so they are read from
`SharedSounds.pak` when they play and stay in the player's game.

The game's own `Movement_Footstep` plays under a chain of switches the game sets on a character
before each step: `Steps_Type` (the footwear, the only one with a default, Leather), then
`Character_Weight`, `Steps_Speed` and `Material_Type`. The bank copies, per material, what that
chain plays for Leather, a heavy character and running: a random container of eight
recordings, or for water, deep water, wood and forest both containers of their layer, played
together. The copies are cut from their parents, where the 3D and the distance curve come from,
so they play in 2D, from the centre, as the cursor's own. They go to the effects bus
`SFX_Surfaces`, as the fire did, not to the footstep bus the game turns down
(`FootstepMixdownTime`, `Mix_Footsteps_Timer_RTPC`). Each material has three events,
`BG3A_Footstep_<Material>_<VeryQuiet|Quiet|Medium>`, at -6, 0 and +6 dB over the copied mixer
path's volume (very quiet, quiet, medium; medium the default). They are posted on the steered
character's own sound object: a 2D sound does not care where its object stands, but only an
object the game listens to is heard. 32 materials have a step; one without (Book, Scroll, Snow,
FoodSolid and the bank's `nothing` share one empty recording, or one the bank has no state
for) steps as Stone. The `footstep-bank` and `footstep` diagnostics log the loading and each
change of material with the game's answer.

What the way there taught about Wwise banks, all heard on 2026-12-09: the game refuses a bank
whose containers are written before their recordings, registered or not, loose or packed, and
Wwise writes children first, so the builder does too. A recording the bank marks as kept in
memory (stream type 0) is there only for the game's own event that loads it; our copies
posted silence until they were marked streamed. And only an object the game listens to sounds:
on the `HUD`, `Listener` and `PlayerEmitter` objects the game answered true to every post,
ours or its own step, and nothing was ever heard. The levels were tried at +6, +12 and +18 dB
first; +12 was too loud and +6 still rather loud.

A cell step reads, joined by "; ": bearing and distance from the party; "walkable",
"walkable, up/down X", "edge, drop X", "fall damage, drop X", "too high to climb, up X" or
"not walkable"; "fog of war"; the names of what is in the cell. The bands are the radar's
below.

Height bands. Until 2026-12-09 the cursor stopped at any change of height over the character's
step (`MovementStepUpHeight`, 0.6 m for the party), the radar called a rise over it a wall,
and the cell readout and the radar called a drop over 0.6 m an edge. But the game walks
further than a step. A route the player clicks climbs and drops ledges up to the template's
`WorldClimbingHeight` when `IsWorldClimbingEnabled` (2.1 m, `StepHeight` 0.6 m, in the
click routes MazzleLib recorded; both are the engine's defaults, set in the game's character
template constructor, which no party template changes), and the stick walks did the same: on 2026-12-08 they
climbed ledges of 0.6 to 1.8 m and dropped 0.7 to 1.9 m, mostly straight up or down, which
is the climb, not stairs. So the "40% stuck, mostly into walls and edges" of that day held
many a wall and edge the walk crossed. The host now gives each character a climb height: the
higher of its step, its climbing height (none when the template does not climb) and the Jump
spell's `TargetCeiling` (0.8 m, the most a jump rises, as Strength only adds range); 2.1 m
when the template cannot be read. A `climb-height` diagnostic logs each character's values
once. Until 2026-12-10 that log showed every character at step 0.45 with no climbing value:
the host read the template's values with `.Value`, but the extender hands them to Lua as plain
numbers and booleans, so every read failed and the fallbacks stood in. The climb height was
right by luck, since 2.1 m is the engine's own default (set in the game's character template
constructor, with step 0.6 m) and no party template changes either; the room map linked floor
by 0.45 m plus its margin instead of 0.6 m, and a summon or form with other values (a mephit
climbs 2.6 m, a bear steps 1 m) got the party's. The cursor glides up and down what that height allows. The radar and the cell readout
read a drop down to it, or a rise up to it, as walkable; a deeper drop is an edge (no way
back up), one deeper than the game's `FallDamageMinimumDistance` (4 m) a fall, which hurts;
a higher rise is a wall. A drop to an edge or a fall is one-way, which is why these two are
still said. What `TargetCeiling` means is not written anywhere; the pattern of the spells
that set it (small jumpers 2.5 and 3 m, levitation 18 m, a 9 m leap 32 m) says height, and
one readied Jump at a 1.5 m ledge would settle it. The room map still links floor by the step
height alone.

Rooms (`a11y-world-rooms.lua`) are a Lua port of WH40KRTAccess's RoomSegmenter (from
WrathAccess's RoomMap). The host samples the AI grid into a 0.5 m raster over the explored
area of the level at the party's height (one layer, plus or minus 8 m), segments it in a
coroutine a few milliseconds per frame (about 0.5 s of game time on the Nautiloid) and rebuilds
when the explored area grows. It also rebuilt at once whenever the character stood 4 m off the
height it was built at, and in a fight on the spider ledges on 2026-12-08 every climb and drop
started a full build that knew nothing new. Now only a character beyond the layer rebuilds at
once; inside it, a rebuild waits until the ground the map sampled under the character's feet is
another floor, more than 2 m off, and the map is 5 s old. The map also belongs to the level now,
not to the character it was built for: each turn handed to the next party member in a fight threw
it away and built it again. The few milliseconds were first a count of 3000 steps, and the
loops that step once a row of the raster let a single frame run for seconds: in the Emerald
Grove on 2026-12-07 a build slice took 63 ms on average, more than a second 67 times and 12 s
at worst, while the player walked. The build now yields on the host's clock when the frame's
4 ms are spent, each loop weighing its step by the work in it. That held only in the loops
that paced: the furniture and small-room merges, the mask morphs, the watershed's ordering and
seeding and the filling of whole-raster tables had no pace at all, and the room part of a slow
tick still reached 2.2 s in a fight on 2026-12-08. Every loop over the raster or a list as long
now paces; offline a 520 by 520 build's longest slice fell from 146 ms to 10. Since 2026-12-10
the build is one job of the host's background work (`h.startJob`, `h.advanceJobs`): every long
map job runs as a coroutine, and all of them share the frame's 4 ms, taking turns to start a
frame, so the room build and the opening search below never stack their slices. The build's loops
hand the frame back through the same pace as the search (`h.pace`, asked every 200 weighed
steps), with no clock of their own. Two BG3 changes to the thresholds: a doorway may be up to 5 m
wide (Nautiloid passages are 4-5 m), and a split also needs a constriction, narrower than 0.6 of
the wider space, because a corridor's own cross-section otherwise read as a doorway every few
metres. Stairs need a 0.5 rise/run and a 1.5 m climb; the organic floor read as stairs at 0.35.
Each build numbers its rooms by centroid (south to north, west to east), and a rebuild numbers
them afresh. An attempt to keep numbers across rebuilds, by floor points saved per level, matched
almost nothing after the window moved: on 2026-12-08 its list held 6676 rooms of one level, and
matching and saving it froze the game for up to 1.3 s after each rebuild. Stable
numbers need a room map built once per level. Rooms are classed as in WH40KRTAccess: "Room 4, corridor", then
", 40% unexplored" or ", unexplored". The room is said when the cursor glides into another one
(not on fogged ground), with K, and with Z, which also says "unexplored" on a fogged spot.

Doors and exits are not Interactables: M lists containers and usable objects only, and doors,
ladders and gaps are under V and the Exits category (Ctrl+Page Up/Down). V cycles the exits of the cursor's room, nearest first: doors, ladders and transitions in or
within 1.5 m of the room, with ", leads to Room 4, corridor" or ", leads to unexplored room",
and the gaps to neighbouring rooms that have no door within 2.5 m, as "Exit to Room 4,
corridor" or "Exit to unexplored room" (the destination's middle still under fog). With none:
"No exits from this room", or "No room map yet". I or Backspace on a gap walks there.

Unexplored openings now cover the whole level instead of the scanner radius, and are named
"Unexplored space", plus the room they open into when its middle has been seen. Unlike the two
reference mods, openings the game cannot route to are left out: on the Nautiloid the fog
search also found walkable ground 30 m under the deck and a sealed area, and neither was a
lead. Openings only join across heights the party can step between (2.5 m).

## Unexplored openings from the game's fog of war (2026-11-20)

The "Unexplored" scanner category (Ctrl+Page Up/Down; no letter shortcut, L is the combat log) reads the game's own explored layer, the client shroud grid
(`Ext.Navigation.GetShroud()`: one byte per cell, 0 shrouded, 255 explored). The grid is in AI-grid tile
units of 0.5 m, not metres: column = (2x - MinX) * Scale, row = (2z - MinZ) * Scale, row 0 at `MinZ`
(4 m cells on the Nautiloid). The server reveal converts positions with floor(2x), floor(2z); reading the
bounds as metres put the explored area hundreds of metres from the party. `a11y-world-frontier.lua` keeps the unexplored cells that have walkable AI-grid ground and
touch explored walkable ground, groups touching cells into openings and places each on its walkable probe
nearest the cursor. It is the FrontierModel of WrathAccess and WH40KRTAccess. Fog over walls or sealed
pockets is never offered; results are cached for 2 s.

The memory chain behind `GetShroud` was reversed from bg3_dx11 v4.76.31.656 (NETMSG_SHROUD_UPDATE
handler); every link is checked for readable memory and the grid layout is validated before reading.
The grid was read again every half second. On WLD_Main_A (529 by 305 cells) each such read cost
70 to 80 ms on 2026-12-08, some 160 s of a 40-minute session, logged under whatever asked first:
the room part of the context, or a scan's remembered, hazards or unexplored part. It is now read
again only when the character has moved a metre and 2 s have passed, or after 10 s, and a read
of 5 ms or more writes a `[world-time] shroud read` line. Why one read costs that much is not
known yet: copying 160 KB should take well under a millisecond.
Open: on platform levels (the Nautiloid) the explored area did not line up with world positions; the
`frontier` diagnostic records the grid, the cursor's cell and `Ext.Navigation.GetSubgridInfo` to settle it.

## What a scan reads anew, and what it keeps (2026-12-07)

The d-pad lagged on 2026-12-06, and the timed session the next day put most of the scanner's own
time in reading, for every object every 0.4 s, all its component names with a match on each.
An entity's components, name and furniture mark are now read once and kept; its place,
health, death and the server's states are still read on every scan. The kept facts are
dropped:

- when the game creates or destroys `Death`, `InventoryMember`, `ItemDestroyed`, `HasOpened`
  or `InteractionDisabled` on the entity;
- for every entity on a new scene, a jump of more than 15 m, a fight beginning or ending, and
  a dialogue's end;
- for ten seconds after the layer acts on the entity, since the action lands after the walk;
- before the object is said (`h.recheck`);
- after about five seconds, whatever happened, staggered so they do not all expire at once.

Three records say whether these rules hold in the game: `facts-watch` once, with the event
names the extender took and refused; `facts-event` the first time each event arrives;
`facts-changed-unseen` when the timeout finds a change no event reported; and
`facts-stale-on-speech` when an object about to be said differed from the list. A switch of
category still scans, since only the cheap part is read anew.

How much of an unexplored opening's room is still fogged is kept per room until the map of
rooms or the explored area changes.

The second timed session (2026-12-07, afternoon) showed what the timeout found: 711 changes,
nearly all components the engine turns over constantly (sound rooms, outlines, culling,
one-frame markers), and 35 entities kept while the game was still streaming them in, with no
level component and often no name. So the timeout now logs only a change in a component the
scanner reads, or in the name, with a count of the others; and an entity without a level
component or a name is read anew on every scan, with a running total in `facts-loading`.

The same session found the two costs left in a category switch, both game route searches:

- **A spoken route.** Saying a far target searched its route again every time, and a target
  with no way there tried the ground around it as well: 470 to 700 ms on every switch back to
  one quest target 150 to 240 m away. The answer is now kept for ten seconds while the party
  stays within a metre of where it was asked (`h.keptRoute`). A target with no way there stays
  so within ten metres. Kept routes are dropped with the kept facts, on a watched game event
  on the target, and for ten seconds after the layer acts. All of them, and whether each
  opening can be reached, go only when the game destroys an item (an obstacle, a door broken
  down), since no other watched event opens or closes a way: were a death or a pickup
  anywhere to drop them all, each death in a fight would send every opening's route back to
  the game. A kept answer that the next search
  contradicts is logged as `route-changed`. Walks always search afresh.
- **Unexplored openings.** Each time new fog cleared, every opening was asked again whether
  the party reaches it: 67 to 250 ms. The answer is now kept per opening (its first fog cell)
  for thirty seconds, since a way within the level stays a way as the party walks, and
  dropped with the kept facts. The `frontier` record counts the routes asked and kept. In a
  day's walking (2026-12-07) it kept 1547 and asked 6256 again, up to 33 in one search, 0.86 s
  of frozen game: as the fog recedes an opening's first cell moves, and with it the opening's
  name. The answer is now kept on every fog cell of the opening, and an opening any of whose
  cells has one takes it.
  In play on 2026-12-10 the explored area changed seldom, searches came 31 to 437 s apart, past
  the thirty seconds, and each asked all 39 routes in the scan's frame: 0.85 to 0.92 s held.
  The search is now background work in the shared frame budget, one route a step and the fog
  walk paced by rows; the scan places the last finished search's openings until the new one
  ends. The `frontier` record gives the slices it took (`searchSlices`).
  It writes each route's verdict before it hands the frame back, and a clear of the kept facts
  while it runs ends it with nothing more written. Paced between asking a route and writing
  the answer, a door opened or facts forgotten in between would get the old answer back, and
  after a level change an old search running on would write the old level's answers under fog
  cell keys, which carry no level, for thirty seconds.

## Object state: doors and containers (2026-11-20)

The scanner speaks the state a sighted player sees, in the game's own words:

- **Doors:** open or closed, and locked. The server reads them with `Osi.IsOpened` and
  `Osi.IsLocked` and sends them in the sight snapshot as `states[uuid] = {open, locked}`.
  Locked is also sent for any other item carrying a lock component, such as a chest.
  One word is said: "open", else "locked", else "closed", since a locked door is closed and
  an open one can be walked through whatever its lock says. "Open" is the layer's own string:
  the game's handle for it is the button, and German reads it as "Öffnen", an order rather
  than a state (2026-12-08).
- **Containers and corpses:** "empty" when opened with nothing left, "not searched" when
  never opened. This mirrors the game's `ContainerState` in `WorldTooltips.xaml`, which shows
  "Name - Empty" and "Name*". The client reads `HasOpened` and the contents; contents of a
  never-opened container are not trusted, because they may not be replicated yet.

Levers and switches have no state in their templates (all of them are `StoryUse`), and many
lever puzzles keep their meaning in a story database of their own (for example
`DB_SHA_Trials_ElevatorPosition`). What a sighted player sees of them is kept in other places,
read since 2026-12-08 from the game's item scripts (Shared.pak, `Public/Shared/Scripts`), the
constellation scripts (`Mods/Shared/Scripts/constellations`) and the story goals:

- **Where a lever, button or plate stands.** The two-position item scripts
  (`PUZZLE_Lever_2ST`, `PUZZLE_ButtonOnOff`, `PUZZLE_PressurePlateOnOff`) keep it in the script
  variable `CurrentState`, 0 off (the closed pose), 1 on (the open pose), which the story itself
  reads with `GetVarInteger`. The server asks `Osi.GetVarInteger(item, "CurrentState")` for
  every usable object in sight and sends `switch` ("on", "off"). The spring-back scripts
  (`PUZZLE_Lever`, `PUZZLE_Button`, the base lever template) have the variable too, but swing
  back at once and keep no position; their scripts fire one `Event` where the two-position ones
  fire a pair, so an object answering `GetVarString(item, "Event")` says nothing. Constellation
  levers (`Lever.cln`) keep it in the blackboard fact `Cnst.AnimationState.CurrentState`, 0 and
  2 the two sides, 4 and 5 on the way; whether `GetVarInteger` reaches the blackboard is
  unverified, so the reading goes to the log (`object-state-reading`). An object with neither
  variable is not asked again (`M.noSwitch`).
- **Lit.** Torches, candles and braziers tie their flame and light to the `BURNING` status
  (the `BurningItem` script's `StatusDrivenLight`), and the story lights and puts out braziers
  with it. The client reads the item's `StatusContainer`; "lit" is said only with the setting
  "Say which lights are lit" on (`sayLit`, off by default: every torch would have it).
- **Glow and other visible effects.** A status with a `StatusEffect` on an item shows on it:
  the druid library's runes, active gems, a door's arcane lock. It is said in the game's own
  name when the game shows that name (no `DisablePortraitIndicator`), else "glowing" for the
  light group (`SG_Light`) and "with a visible effect" for the rest; most of these have only a
  placeholder name (`%%% EMPTY`, German "LEER"), which counts as none. It is told by the
  placeholder's own text in the player's language, read from one of its handles, so no
  language's word for it is written in the layer. Surface statuses (`SG_Surface`) come from the
  ground and are left out. Each status is logged once with its first object
  (`object-status-look`), so a status that sits on everything can be found and ruled out.
- **Facing.** Said only for an object the story turned or moved (`ItemRotateY`, `ItemMoveTo`),
  which the server item flag `TransformChanged` is taken to mean; every chest has a facing and
  saying it would be noise. Whether the flag stays set, and survives a save, is unverified; the
  flags go to the log with the switch reading, and each facing said to `object-facing`, with
  both quaternion readings.

None of this is said for an object remembered out of sight, as a door's state is not. Sockets
need nothing more: filling one mostly replaces the item with one of a new name ("Leerer Sockel",
then "Rune des Elchs"). A few keep their name filled and empty; they are still open. Whether the
server item flag `Activated` is a general on/off is unverified; it is in the logged flags.

Door detection accepts both `IsDoor` and `Door`: the client's component set turns
`eoc::item::DoorComponent` into `Door`, so a check of `IsDoor` alone may have dropped doors
(unconfirmed in game).

## Hidden (2026-12-06)

A sighted player who sneaks has two things the blind player did not: the sun on the cursor,
which shows the light where it points (full, half or hollow for clear, lightly and heavily
obscured), and the sneak cones, each creature's sight drawn on the ground (the game's "Show
Sneak Cones", for creatures within about 30 m). So while the character is hidden (the game's
SNEAKING status), the cursor coming to rest says, queued after the rest, the light there when it
differs from the last spot said, in the game's own words ("Lightly Obscured"), and who would
notice the character there: "seen by Andorn", "Stealth check, Haseid". A spot no one sees says
nothing more. It is the same in a fight and out of one.

Who notices is the game's rule, as its own tooltips state it and its sight setup confirms
(read from the executable on 2026-12-06): a creature sees up to its sight range (16 m by
default) inside its cone (90 degrees by default, up and down too), and every creature has at
least 2 m of darkvision. In a clear area anyone who sees the spot sees the character. Lightly
obscured, it rolls against Stealth, unless the spot is within its darkvision, where it sees it.
Heavily obscured, only a creature close enough for its darkvision notices, and then with a
roll. Distance counts only through the sight range and that darkvision zone. The odds are not
said: what the roll is made against was not found.

The light at the spot, the cone with the range, and the line of sight are the game's own tests,
asked through the fork's `Ext.Navigation.SightAt(observer, position, target)`, the character as
the target standing there; without a target it gives the light alone. The light is the function
behind the cursor's sun, the cone the one behind the game's IsInSightPyramid condition, the line
of sight the check the attack of opportunity preview makes. Creatures the scanner leaves out (hidden or invisible ones, the no-spoilers rule) are
not asked, as a sighted player sees no cone for them either.

## Jumps across gaps (2026-12-12)

The game's routes take ladders and portals, never a free jump. GO Mods found a 5 m gap north of
the Blighted Village windmill that was the only way from the village to the Risen Road, and a
way to look for such gaps (their Game/Jumps.lua). Ours (`a11y-world-jumps.lua`, our own code)
is part of the walk: when I or Backspace finds no route and no shut door, `h.jumpToward` floods
the walkable ground round the character in 1 m cells out to 20 m (1 m of climb between cells,
WalkBlock, SlopeBlock and WalkBlockItem bar), and from each edge cell looks 2 m to the Jump's
reach out in 16 directions for ground at most the Jump's `TargetCeiling` higher (0.8 m) or 4 m
lower, outside the flooded ground, with a real hole on the way (no ground at all, blocked or not,
within 1.5 m of the takeoff's height, so a wall is no gap). The reach is `Projectile_Jump`'s
`TargetRadius` plus 1.5 m (6 m by default; Strength lengthens it, and the game's preview at the
edge has the last word). Only landings nearer the target than their takeoff are kept, grouped
3 m apart, and tried cheapest first (walk to the takeoff, the gap, the line on to the target),
at most eight and 0.6 s: a jump is offered when the game routes from its landing to the target
(a route from the landing: `SourceAdjusted`, the long horizon when the default runs out) and to
its takeoff from the character.

It is said and walked: "The way needs a jump of 5 m; walking to the edge, 12 m". At the edge the
landing goes under the exploration cursor. With "Jump across gaps on the way" on (autoJump, the
default, 2026-12-14) the walk jumps itself: the combat layer's `c.useAtPoint` readies the game's
Jump from its bar (`h.readyAction`: the bar's own UseSlotCommand on the slot whose PrototypeID
is Projectile_Jump, the first of CommonHotBar), aims it at the landing, waits for the game's
preview of that point, and clicks there only when it can be used ("Jumping across, 7 m"); a
refusal is cancelled and said with the game's reason and the player's own way. Landed (within 3 m
of the landing, still for 0.5 s) and once scanned there, the walk goes on toward the same target,
at most four jumps in one walk; no landing within 12 s says so. Off, or on the pad: "At the edge;
the landing is under the cursor, 5 m ahead. Ctrl+Z readies the jump, Enter jumps", the game's own
Jump followed by the combat layer and Enter using it at the cursor. Never in a fight.

Heard in play 2026-12-14 north of the Blighted Village windmill (gap 5 m, takeoff -8.6,33.5,492.5,
landing 5 m north, goal -8.6,33.5,516.5, which no route reaches from the village): "Дальше нужен
прыжок на 5.0 м; иду к краю, 23.1 м", "Прыгаю, 6.9 м", "Иду", "На месте; цель рядом". On the way
there two older faults of the hops showed and were fixed: a walk to the cursor took its first
hop's end for its goal and "arrived" 88 m short, and the straight line to the goal ran onto the
ravine floor, so hops now fan out 20 and 40 degrees to each side (only one ending nearer counts,
0.6 s of searches at most); a hop that stands still on the way goes on from there. Once the
game's own move order to the edge (a 24 m route from 3.3,33.8,481.0 to -8.25,33.5,492.75,
logged "controller-action ... native task installed, accepted") went round the village for 90 s
and the walk timed out 12 m short; the same order from there took 6 s, so the start mattered
(probably party members in a narrow spot; not reproduced). Since then a walk that has gone more
than twice its route plus 20 m without getting there is walked again in legs of 15 m to the
points of the mod's own route from where the character stands (journal "detour"); not yet
heard in play. Note: h.path starts at the entity's own position whatever `from` says (live:
a route "from" 3.3,33.8,481.0 began where Tav stood, 100 m away). Logged as `route-jump` (candidates, tried, time).
One jump per walk: a second gap beyond the first is found from the landing on the next press.

Not done yet from the ideas: Enhanced Leap and Misty Step, jumps in the
scanner and the exits list (V), and saying who of the party stayed behind after a jump.

## Routes off dangerous surfaces (2026-12-12)

GO Mods found the extender's routes go straight through fire and `UsePlayerWeighting()`
changed nothing. The reason is in the extender: its port of the game's player weight function
(`CheckPlayerWeightCell`, BG3Extender/GameDefinitions/Ai.inl, upstream since 2024-12-30 and still
so in Norbyte/bg3se) computes the surface cost and never adds it to the tile's score, and a
request made from Lua carries no surface influences to weigh. Our fork adds the cost and, when
the request has none, copies the source character's `SurfacePathInfluences` component (its
immunities count). Units as the port has them: a surface under the tile costs twice its
influence, one only round it a fifth; influences under `DamagingSurfacesThreshold` count at most
12. Traps (+500 on the tile), obstacles (+20) and characters in the way (+200) are weighted too.

`h.path` asks for the weighting on every route out of a fight, so the routes we say, the leg
points we order and the hazard said "on the way" are those of a sighted player's click-walk,
which keeps off fire where it can; a hazard is still said when the only way crosses it. In a
fight the route stays the plain one. Ghidra was not used: the game's own function was not
compared (the project's Ghidra holds no BG3 binary yet), so the units are the port's. Not yet
heard: a walk past a burning patch in calm, with `weighted=true` and its duration in the log.

## A shut door on the only way (2026-12-12)

GO Mods' finding (docs/ideas-from-go-mods.md, 4): a door the character cannot open on its way
(their case, the grove's portcullis) fails the game's search, while the same search with
`CheckLockedDoors` off goes through it. When a route fails, `h.doorOnWay` asks once more that
way (the long horizon too when the default runs out) and takes the first door the route passes
within 2 m of (the client's `IsDoor` entities, kept per scene in 4 m cells). A quest target then
says "route through a shut door, 20 m to it" instead of "no route": named once the party has
seen the door, and "locked" when it is in sight and the server says so (a door's state is not
known out of sight). I or Backspace walks up to the door (the game's approach to it as an
object, else the ground within 1.5 m) and says "At the shut door; M selects it, I acts on it" on
arrival: opening it, with a key, a lockpick or a lever, is the player's. Not in a fight. Kept as
routes are, 10 s while the party stands; logged as `route-door`.

Not yet heard in play. Our extender's path request has `CheckLockedDoors` as a writable field
(external/bg3se, Ai.h and the property map, beside `SearchHorizon`); next to it stands
`AvailableKeys`, which suggests the game passes a locked door the character has the key for.

## Unexplored places (2026-12-12)

The player's idea: a list of the places not yet visited, to know where to head while the world
happens on the way. Under Unexplored, the "places" subcategory (`h.unexploredPlaces` in
`a11y-world-host.lua`) lists the named places of the level (`a11y-placedata.lua`: the story's
subregions with their outlines, 50 in WLD_Main_A, 30 in SCL_Main_A, 110 in the city) that the
party has neither stood in nor seen at least half of on the game's map (64 fog probes per
outline at most). Stood-in places and the islands stood on are kept with the playthrough's seen
list (`A11y/seen-<avatar>.json`, `places` and `regions`). Explored on the map counts only on an
island the party has stood on, since the map is one layer and fog cleared over the ground must
not pass for a cave under it. A place inside another unexplored place is left to the larger
one. Rows have no name unless `placeNames` is on (off by default: a name can tell what waits
there). They are only in this subcategory: not in Everything and not in the quick-list keys.

No place is dropped for want of a way in (the player's condition). A place on another walkable
island of the level is led to through the navigation portals (`Nav.routeTo` with
`uncapped`, no length cap, since an interior stands hundreds of metres off its building): the
row stands at the first portal's door end, "entrance", named by what stands there (the level
index) once the party has seen it. With no chain known it stays listed, "no known way in", at
the place's own point. The answer is kept per place and island. The walk is the usual one
(`h.reach`, the long search horizon when the default runs out); a row resolves without sight or
ground under it, so I does not fall back to the cursor.

Not yet heard in play. A place reached only through a hidden door is led to that door's spot:
the player chose not to drop entrances.

Checked offline on the game's data (2026-12-12, `tests/nav-routes.lua`): every place of act 1,
the Shadow-Cursed Lands, Rivington and the city has a door chain from the island where most of
its places stand, except four islands the game reaches only by its own means and no portal
leads into: WYR_Jungle_SUB (Rivington), LOW_DjinniTrap_Lamp_SUB (the city),
SHA_Temple_SUB_NightsongPrison (the Shadow-Cursed Lands) and INT_Intermezzo_SUB. They stay
listed, "no known way in". Four places of END_Main lie more than 250 m from any portal, have no
island and are walked to straight. A few islands have no portal out (a one-way arrival); from
there every place says "no known way in" until the party walks off. The router is one search
from the character for all goals (`Nav.routesFrom`): 14 ms for the city's places, where a search
per place took 770 ms; its answers match the old router on 12,380 routes. The same check found
that a region asked right after a level change was read from the previous level's portals; fixed
in `portalPoints`.

## Ladders and quest targets (2026-11-27)

**Ladders.** `Ext.Level.BeginPathfindingImmediate` leaves `CanUseLadders` off, while the
player's own walk climbs ladders. Every route check (walking, review pings, the
"Unexplored" filter) therefore failed between the Nautiloid's decks: from the lower deck
(y 2.7) the helm, Shadowheart's pod and the transponder had no route at all (ErrorCause 3),
and with ladders allowed the game found 63 m, 101 m and 195 m through two ladders. Route
queries now allow ladders. An object approach is accepted when its endpoint is within the
game's interaction range (CloseEnoughMax + 0.5 m) in full 3D, not within 0.6 m of height:
the pod hangs 2.3 m above the floor the game approaches it from. In play the party then
climbed to the upper deck and I on the pod opened its dialogue, which also confirms item
use through the corrected picking layout.

**Quest targets** is the second scanner category (Ctrl+Page Down from Everything). Its rows
are the quest markers the game's own map and minimap draw: in the HUD data context,
`CurrentPlayer.WorldMap.Markers`, the rows with `Type` "QuestMarker". `WorldPos` is x,z,
`Height` is y, `Name` is the marker label handle and `JournalItemView.Quest.Title` the quest.
On the Nautiloid they read "Helm" (Escape the Nautiloid) and "Captive" (Rescue the Illithid's
Captive). The game adds and removes these as objectives change, so the list needs no step
tracking and shows only what a sighted player sees; the same collection also lists party and
neutral characters (Type CharacterParty, CharacterNeutral, Player). The last list is kept for
the scene while a panel hides the HUD.

A row reads: label, "quest target", the quest, the game's route length and its ladders
("Helm, quest target, Escape the Nautiloid, route 45.2 metres", "... route 101.3 metres,
2 ladders"), then bearing and distance, or "no route". A quest point need not be walkable
ground, so its route ends at walkable ground within 3 m in 3D; I or Backspace walk there.
Ladders are counted from the route nodes that carry a portal entity.

Steps the game does not mark are not quest targets. Shadowheart's rune ("Otherworldly Rune",
`LOOT_MF_Rune_Key_A`) lies in the inventory of the "Dead Thrall" on the upper deck; it is a
story item (`Osi.IsStoryItem`), the pod is not a lock keyed to it, and the game puts its marker
only on the pod.

**Story item hints** (navigation settings, Ctrl+Shift+M, on by default) cover such steps
without listing anything across the level. The sight snapshot marks, with the game's
`Osi.IsStoryItem`, a story item lying in sight (`story`) and a body or container in sight
that holds one, one container deep (`storyInside`); living characters are skipped, since the
party carries story items too. The row then says the game's own "story item"
(`h489da407g8c63g442bgb59dg4f13763ceedd`): "Dead Thrall, corpses, not searched, inside: story
item". A sighted player cannot see a body's contents before searching it, so this is a hint
beyond the screen and can be turned off. Live check: the server finds the rune in the Dead
Thrall; the spoken row is not yet heard in play.

Other map data in the same context, not used yet: `WorldMap.Rooms` (room polygons with
`RoomState` Shrouded, SemiShrouded or Visible and a `Floor`), `CurrentBuilding.Floors`,
`WorldMap.Floor`, and `CurrentPlayer.Overheads` and `WorldText` (empty when read).

## Quest helper without spoilers (2026-11-30)

The player's rule (2026-11-29): hints say only where to go and what to do now, as a sighted
player would see it; never a name not met yet, what a chest holds, or a fight to come. The
quest helper below was built before the rule and is now held to it at every level:

- `h.noteSeen` keeps every entity id the sight snapshot ever held, all levels together, in
  `A11y/seen-<avatar UUID>.json`, one file per playthrough (saved at most every 5 s). `h.seen(id)` is that set or sight now. It
  starts empty on 2026-11-30, so people met before (the Nautiloid) are named once seen again.
- A script target or a journal objective's object is named only when seen. Otherwise it is
  said by what the step wants: "someone, talk", "item, take", "target, go there".
- A story item in a chest or on a body is that chest or body with the act "search"; the item
  is never named. A body not seen yet is "body" (its name would be someone not met).
- Steps won by "defeat" are no target at all: they tell of a fight, and of a choice the game
  has not offered yet.
- Enemies and neutrals who sneak (SNEAKING status) or are invisible (`Osi.IsInvisible`)
  are left out of the sight snapshot, so the scanner gives no ambush away.
- "Other story items" lists only items lying in the open where the party has seen them.
- The scanner no longer says "inside: story item" on a body or chest; "story item" stays on an
  item in sight.

Checked offline (`tests/world-host.lua`, `tests/world-navigation.lua`); pushed live
2026-11-30, not yet heard in play.

The sections below describe the helper as first built; the rules above override them where
they differ (the "inside: story item" and "on the body" lines no longer exist).

## When a quest has no target (2026-11-30, goal 5)

The no-spoilers rule's own words: when the game shows no target, say so plainly with the
immediate action. A quest row with no target on this level and none on another (all help
levels but "off"):
- in a fight: "Fight; when it is quiet, a target will appear" (`noTarget="combat"`), with
  nothing to walk to; I on the row says the same;
- otherwise: "No target on the map", then the nearest unexplored opening of the fog as the
  row's target ("unexplored place", route, direction, distance), walked to with I or Backspace
  (`noTarget="map"`, target `explore`);
- with nothing left unexplored: "No target on the map, and this level is explored: look in the
  journal" (`noTarget="explored"`).

Checked offline (`tests/world-host.lua`, `tests/world-navigation.lua`); not yet heard in play.

In play (2026-12-04) this had a cost nobody had heard offline: every quest without a target took
the same nearest unexplored place, so four or five rows in Quest targets said one point, and the
category had to be stepped through past them each time. The player wanted the category to hold
only quests there is somewhere to walk for. "Hide quests without a target" in the navigation
settings (`hideTargetless`, off by default, so the rule above stands for whoever wants the
category as a short journal) leaves out a quest row that has no target or only the stand-in
above (`noTarget` set: combat, map or explored). A quest led to another level (a shrine, a
passage toward the target) keeps its row, and so do Other story items. Rows hidden this way are
only kept out of the list: the journal and the quest helper's level are untouched, and a quest
comes back the moment the game marks something for it.

## Passages on the way (2026-12-13)

A passage is an item with `ItemPortal` that moves the party when used: a hatch, a stone door, a
burrow, a well, a cave entrance. Its far side is often another island of the level, placed
hundreds of metres off in the level's coordinates.

**Routes.** `h.path` sets `CanUsePortals` out of a fight (GO Mods' requests do; set both ways,
as a pooled request keeps its last user's settings). The game then routes through a passage when
it can: a route's node carrying the passage item (no `Ladder` component) stands at the item, and
the next node is already on the far side. `nodes` holds the route up to the first passage (the
part legs are cut from), `destination` is the real end, `cost` leaves out the step through, and
`passages` lists each one (`id`, `position`, `landing`). Ladders are counted apart. The route is
said "through a hatch" with what the level index calls the thing once the party has seen it,
else "through a passage" (a hidden hatch is not given away). Live (WLD_Main_A near the blighted
village, eleven passages within 140 m of Tav): the client routed through one, the server through
two; the other nine answer ErrorCause 1 with portals on or off, and with `CheckLockedDoors` off.

**The move order goes through.** The game's move order (`Ext.Navigation.ActAt`, move only) to
the far side of the hatch that had a route walked to it and through it by itself (14 s for the
last 37 m, then one sample later on the far side). Two earlier tries stopped short while a
goblin cutscene was running. So a route through a passage is walked as any other.

**Passages the game does not route through.** When a walk of the mod (Backspace, Delete, the
quest guide, an unexplored place's entrance row) finds no route and the goal is on another
island, `h.passageOnWay` takes the first passage of the chain (`Nav.routeTo`, uncapped, as the
entrance rows) and the thing at its near end (`h.portalThingAt`). The walk goes to it and on
arrival (`usePassage`), with the setting "Go through passages on the way" on (the default, the
player's choice), uses it as I does (`host.actChecked`: the game's reason when it refuses). A step
of more than 8 m between two ticks is the passage having moved the party; 1.5 s later, once a scan
has run, the same walk is started again toward the same target, found afresh in the list (a
place's row moves from its entrance to the place). At most four passages a walk; no jump within
15 s says "The passage did not take the party". With the setting off the walk stops at the
passage and says it is in the exits (V) and I goes through. I on an object, and moves in a
fight, are the game's own click and do not change: the game routes them itself.

**What keeps a passage from a plain walk.** `h.passageUsable` reads the passage's own Teleport
use: its `Conditions` made of `Tagged(<tag>, context.Source)` joined by "or" are checked against
the walker's tags (`Tag.Tags`, named through `Ext.StaticData`); anything else, and
`InteractionDisabled`, keeps it out. Live 2026-12-13 near the blighted village: the stony crevice
c18fb5f5 asks WEIGHT_SMALL or WEIGHT_TINY (the four in the party are WEIGHT_MEDIUM; I on it did
nothing three times), a burrow only WEIGHT_TINY. Such a passage is not walked to: "No route; the
way on is through …, which cannot be used plainly, only a small character fits through". A
locked passage (`h.passageLocked`, the server's object states, as for doors on the way) is not
tried: the walk says it is locked and that a key or picking the lock opens it (the old wooden
doors c899d16c: the walk got there, used them, and the game showed that a key or lockpicking was
needed). A passage not yet resolved when the walk gets there (the first tick after a reload) is
asked again 1.5 s later; a walk stopped within 6 m of the passage has got there (the game's
approach to the crevice stopped 3.9 m off its portal end).

Heard in play 2026-12-13: the walk to the old wooden doors and their use ("Иду к проходу на
пути: Ветхие деревянные двери, 71 м", "Прохожу: …"), and the locked answer at them. Not yet
heard: a passage actually crossed by the walk and the walk on from the far side.

## The way to a target on another level (2026-11-30, goal 4)

Which level a target stands on:
- the journal's own markers carry it in the files (`QuestData.mk` level names): an open
  objective whose marker stands on another level marks its quest as led elsewhere;
- a script object's level is not in the goal or dialogue files (it lives in each level's
  templates). The client asks the server, which answers with the game's own query
  `Osi.GetRegion(object)` (the story uses it the same way: `GetRegion(S_Player_Laezel,
  "CRE_Main_A")`). The question rides on the 3 s quest request (`regions`, at most 64 ids,
  only objects the client does not hold), and the answers are kept in `h.regions`.

When every target of an open quest is on another level (guide and lead levels):
- a fast-travel shrine of that level the save has found (`Nav.wpUnlocked`, `PlaceData.wp`) is
  the target: "target in another area, fast travel: <shrine>". I says to open the map
  (Ctrl+M) and travel there;
- otherwise the nearest unexplored opening on this level: "target in another area, passage
  toward the target", with route, direction and distance, walked to with I or Backspace;
- the area is named ("target in <area>") only once the party has been there
  (`h.noteLevel`, kept with the seen list of the playthrough).

Portals (`PortalData`) join the islands of one level and are not level transitions, so the
exact door that leads to another level is not known offline; the unexplored opening stands in.
Checked offline (`tests/world-host.lua`, `tests/world-navigation.lua`); not yet heard in play.

## More targets from the story scripts (2026-11-30, goal 3)

`tools/build-trigger-index.ps1` now reads every way the game moves a journal step, not only a
rule whose event names an object right before a QuestUpdate:

- the journal's tables `DB_QuestDef_State(FLAG, quest, step)` and
  `DB_QuestDef_State_ConditionalFlag(...)` (about 640 flags), and every QuestStep's
  `DialogFlagGUID` in `Story/Journal/quest_prototypes.lsx` (3543 step flags): the dialogues that
  set the flag give their speakers as "talk" targets (at most 4 dialogues per flag, speakers of
  more than 200 dialogues left out, as before); a rule on an object that sets the flag
  (`SetFlag` after Opened, AddedTo, UseFinished, EnteredTrigger, a book) gives that object;
- `DB_QuestDef_BookReadState(quest, step, BOOK)`: that book, "read";
- procedures that update the journal: `PROC_ORI_Laezel_QuestUpdate_RespectPriority(character,
  "quest", "step")` has QuestUpdate's shape; a one-string procedure such as
  `PROC_ORI_Gale_JournalUpdate("FindBook")` is traced to the quest its definition updates;
- a subquest's step moved through its parent's id (`QuestUpdate("DEN_Conflict", "AoD_Started")`
  for DEN_Conflict_SUB_AoD) goes to the one subquest that owns the step (361 entries).

Two old faults were fixed on the way: a one-argument event (`Opened(chest)`, `Died(x)`) came
back from Split-Args as a bare string, so its first letter was taken for the object and every
such rule was skipped; and a QuestUpdate whose first argument had a cast
(`QuestUpdate((CHARACTER)S_Player_..., ...)`) did not match. Defeat rules still give no target.
Checked offline by `tests/trigger-index.ps1` over `tests/fixtures/trigger-index`.

## Quest helper (2026-11-28)

"Quest helper" in the navigation settings (Ctrl+Shift+M) replaces the "Story item hints"
switch and has four levels. A saved config with story hints off starts at "off".

- **off**: only what a sighted player sees. Quest targets lists the map's own markers.
- **hints** (default, the old story hints on): adds the story-item marks on bodies and
  containers in sight ("inside: story item").
- **guide**: adds two kinds of rows to Quest targets. The first is the object each open
  journal objective points at, through the game's journal tables (objective -> marker ->
  UUID, `Nav.questTasks` and `Nav.questMarks`), when the map draws no marker within 3 m of it.
  Such a row also says the objective's text. The second is the level's story items lying
  loose or held by a body or a container, on explored ground only: "Otherworldly Rune, story
  item, on the body: Dead Thrall, route ...".
- **lead**: guide without the explored-ground limit. The player hears the levels as "help"
  and "guide" (Russian "помощь" and "проводник"); the ids stay guide and lead.

The story items come from the server (`WorldServer.storyItems`) because the client drops a
far body's inventory: the rune on the Dead Thrall 107 m away was missing on the client and
found on the server among 1037 items, in 5-6 ms. The list rides on the sight request every 3 s
while the helper is at guide or lead. Left out are what the party carries, what a living
character carries (the helper never points at someone to rob), and items with no level of
their own. The last were 18 of 25 on the Nautiloid: global story items of later acts (the
Netherstones, the Orphic Hammer), loaded with placeholder positions.

Live check on the Nautiloid: the server listed exactly the rune, both objectives resolved to
the captive and the helm, and the rune's ground was still fogged, so guide left it out and
lead listed it. The fog grid (`Ext.Navigation.GetShroud`) answers only inside the client
tick, not from the console. The rows have not yet been heard in play.

Not built yet: what to do at the target (talk, take, use) and the step after the current one.
The journal's step table lists steps in authoring order, with alternative routes side by
side, so it cannot say which step comes next. The story scripts can say it. The
Osiris goal sources ship readable in Gustav.pak and GustavX.pak (811 files under
`Story/RawFiles/Goals`). Each `QuestUpdate` sits in a rule that names its trigger, for example
`AddedTo(S_TUT_TransformChamber_PodKey_19df3203-...)` -> "FoundRune": the same rune the server
list finds. Of 2125 quest updates, about 200 are driven straight by an entity event (AddedTo,
EnteredTrigger, Opened, a death), 171 by the end of a dialogue, 486 by a flag and 577 by a
procedure. Flags and procedures have to be traced back to the dialogue or rule that sets
them.

### One row per quest, following (2026-11-28)

Quest targets now lists one row per open quest instead of one per marker. A row says the quest
and its current objective, then its first target: "Rescue the Illithid's Captive, Find a way
to free the captive. Captive, route 60 metres, ..., target 1 of 2, 2 of 3". Shift+Page Up/Down
steps through that quest's targets; I and Home act on the chosen target. Home puts the
cursor at the end of the game's route to the target, the nearest point the party can be
brought to, and says how far that is from the target when it is more than 1 m ("nearest
reachable point, 2.3 metres from it"). Backspace then walks there, and the scanner searches
around that spot. On the captive's pod, which hangs 2.3 m above its floor, the cursor used to
sit on the pod itself and Backspace said "no path". Objects with no ground at them get the
same treatment. When the story moves
on, the objective and the targets change with it. Quest rows are left out of Everything.

- The quests come from the HUD's own journal list (`CurrentPlayer.JournalItemContainers` ->
  `QuestViews` -> `Quest.Title`, `IsMainQuest`, `Objectives` with `Description` handle and
  `IsCompleted`), which is current whether or not the journal was opened. The quest id comes
  through an objective handle (`QuestData.oh`), and falls back to the title.
- The game has no tracked quest: the HUD holds only the journal's selection and the "Show on
  map" command. Ctrl+Shift+F (free in the game and NVDA) follows or unfollows the selected
  quest, saved by quest id in `A11y/quest-follow.json`. The order is followed first, then main
  quests, then the journal section's priority, then distance.
- At help and guide levels, a quest's targets add the objects its story scripts name, from
  `lua/a11y-questtriggers.lua` (tools/build-trigger-index.ps1): 69 objects that move 88
  quest steps by take, open, read, use, go or defeat. The act is said ("Otherworldly Rune,
  story item, take, on the body: Dead Thrall"). Story items that no open quest names get an
  "Other story items" row.
- After the Nautiloid (2026-11-28), on Act 1's map at the guide level, Quest targets filled
  with story items of quests not yet open, and the finished "Escape the Nautiloid" kept its
  row. Since then:
  - script targets count only for the objective open now. The step's objective comes from
    `QuestData.steps`, and later steps of the quest are not offered;
  - story items no open quest names ("Other story items") need explored ground and the
    scanner's range, at both help levels;
  - a quest has no row once a step whose objective is `<quest>_COMPLETION` is reached, or
    once the story closed it. The server answers `DB_QuestIsClosed` with the step query.
- A script target drops out in any of these cases:
  - every step it moves is reached. The server answers this every 3 s for all steps of the
    open quests, by the game's `Osi.QuestUpdateIsUnlocked(character, quest, step)`. The steps
    heard live (`Nav.stepsHeard`) and the journal entries the HUD holds count too;
  - the party carries the item (for take);
  - the target is dead (for defeat).

  The HUD's journal copy (`JournalItemContainers`) is rebuilt only when the journal opens.
  After the rune was taken the game said the journal was updated and the server answered
  FoundRune = 1, but the HUD still listed only FindCaptive. For the same reason the newest
  step heard this session gives a row its objective ahead of the HUD's.
  Live: once the rune was picked up it stood on Tav and was still offered. Now it is gone, and
  the captive quest keeps only the pod.
- Live on the Nautiloid: two rows, Escape the Nautiloid (helm) and Rescue the captive
  (captive). The rune is added at the guide level only, because its ground is fogged.
  `QuestTriggers` is a new module in BootstrapClient's list, so it loads by itself only after
  a game restart. In this session it was loaded by hand from the console.

## Remembered objects and own marks (2026-11-27)

Both are navigation settings (Ctrl+Shift+M), on by default, so a player who wants only what
the screen gives a sighted player can turn them off, as with story item hints.

**Remember seen objects.** Doors, containers, usable objects, items, exits, traps and bodies
that were in sight stay in the scanner once out of sight, as "Chest, containers, seen
earlier, ...", at the place they were last seen and within the scanner range. Living
characters are not remembered, since they move. A body remembered and alive again (most likely a fight
reloaded: the memory file does not go back with the save) is forgotten, not listed. On
2026-12-04 such bodies were listed as the living creatures they were, with their side from the
fight; on 2026-12-05 that turned out to list five bandits out of anyone's sight, live place and
health included, "seen earlier", while the game's own target cycle left them out. A creature is
in the scanner only while it is in sight.
A body tells no hit points: every body read up to 2026-12-06 said 0 of its maximum, 368 times,
and that it is a body is said by its kind. A character at 0 who is not dead is downed (dying or
knocked out) and is said with the game's own word for it, "Downed" ("Sterbend"), not as "0 of
14": Gale lay dying for four rounds of a fight heard just as a body is (2026-12-05).
After its health a living creature's effects are said, as the target panel shows them under its
health bar when it is hovered: each status with a name that the game does not keep off the
portraits (`DisablePortraitIndicator`), then "concentration" and the spell it holds. Until
2026-12-10 a burning spider or a caster holding a spell was heard only by name and health; a
sighted player saw both at a glance. Each status is logged once (`creature-status`) with the name
it was said under, or false when it was left out, so a status said that the panel does not show
can be found.
Since the effects are said, a downed creature's state comes from them alone: the game's own
status (`DOWNED`, "Sterbend"), and the word of ours from its 0 is no longer said beside it. With
both, Astarion was heard as "Sterbend, Bedroht, Sterbend" (2026-12-10). The same holds for the
party list and for R, which say the effects too; the turn order and the harm report, which say
none, keep the word.
When the client still holds the object it is
re-read on every scan: one picked up or no longer usable is forgotten, and an emptied one
drops out with "Hide searched empty containers and bodies". I or Backspace walk to it (the
game's approach to the object, or within 3 m of where it was last seen). The setting takes an
emptied one out of the lists, not out of the world: the exploration cursor resting on it, or
the pad's target passing over it, says "Imp, corpses, empty" without a place in a list. Before
2026-12-03 the pad's target found it nowhere and said its bare name, which a player took for
a body still worth searching.
It is not lost to the lists either: a subcategory of its own, "searched", the last under
Interactables, holds emptied bodies and containers together and nothing else. Before 2026-12-07 nothing listed them, and a looted drow could be found
only by running the cursor over it. With the setting off they are in the lists again,
"searched" is empty, and the subcategory keys pass it over as they pass every empty one.

**Own marks.** Ctrl+Shift+B (free in the game's bindings and away from NVDA's Insert,
CapsLock and numpad) places a mark where the exploration cursor stands, named after the
object there or the room: "Mark placed: Mark 2, Room 4, corridor". Marks are the third
scanner category, after Quest targets, at any distance; I or Backspace walk to one, and
Ctrl+Shift+B with a mark selected removes it.

Both lists are kept per level in `Script Extender/A11y/seen-<level>.json` and
`marks-<level>.json`, so they survive save loads and restarts. They are shown only where the
game's own map is explored in the current save (the shroud grid, checked live on the
Nautiloid: visited places explored, the Dead Thrall's corridor and the helm not), so another
playthrough of the same level does not inherit them. Tests cover both; in play the binding
and settings are confirmed, the lists themselves are not yet heard.
## Wall tones that sound only when the way changes (2026-12-02)

"Changes" is a fourth wall-tone mode (Ctrl+Shift+F1 cycles off, moving, changes and
continuous, and from continuous back to off; or the Wall tones row in settings). The four directions of the wall tones, ahead, behind, right and left of the listener,
stay; what changes is when they sound. Each direction answers one question about the cursor: can
a body walk on this way, and what stops it? A direction sounds once when that answer flips and
the flip has held for a little travel, and is silent otherwise. Gliding down a corridor or
standing still is quiet; a side opening, a wall ahead, a door, an edge, a fall or fire is heard once.
Holding Shift+F1 still plays the continuous tones. A wall is a rise over the climb height or a
tile flagged `WalkBlock`, `WalkBlock2`, `WalkBlockItem`, `StaticBlock` or `GenericBlock`. A
`Blocker` tile never reaches the radar with its flag: the extender's height and tile reads skip
it, so it is a spot with no floor ("void").

The rules are those of the radar in Diablo II Resurrected Access (d2r-access, Ali-Bueno), which found the same trouble with continuous
tones: its own were off by default, and a first version sounding every change of distance gave
538 cues in ten minutes. A wall, door, edge or hazard must hold for 0.5 m of travel, an
opening for 1 m (the narrowest real passage measured on the Nautiloid's floor), or 0.1 s once
the cursor stands still. Backing away from a wall is not an opening, so walking at it again
warns again. After leaving a corridor, the way just come through is taken as read once. A
direction opens at most every half second; blockers never wait. A small obstacle standing alone,
a pillar or crate at most 2.5 m across with floor all round it, has its own lighter cue.

What a direction reaches is measured as a body, not a ray: a lane 1.5 m wide on the AI grid,
through which a body of one tile must fit, so a half-metre slit is not an opening and a one-metre
doorway is. Within the lane, a simulated walk, as grimdark (ahicks92's Grim Dawn access mod) does it, asks the game's pathfinder how far pushing
that way carries a body, step by step from the walk's own point. A wall the body would slide
along, or a pillar it would be steered round, is therefore open. A straight walkable step asks
no route. After a poll's first walk, routes stop once 12 ms have been spent, and each route
searches no further than 500 (the horizon MazzleLib, a BG3 mod library, uses for distance checks;
`SearchHorizon` counts the 0.5 m search tiles a search opens, the game's default is 32000, and
in our logs a spent 32000 cost 19 to 46 ms where 500 stays under 1 ms). Reach 2 m or less is blocked, 3 m or more
open, and between the two the last answer stands. A hazard is any surface of the hazard scanner's
list; on the walker's own line it warns from 4 m and is never called open. The pathfinder routes
round fire and over drops, so fire on the line, an edge, a fall or a door stands as the lane sees it.
Edges, falls and walls of height are the height bands above.

A wall is a 0.18 s burst of that direction's own wall tone, and a small obstacle a shorter
burst. An opening was first the same burst a fifth higher; heard in game, a pitch step did not
set it apart from a wall. It is now a whistle, the open way of poe2-access's second voice:
rising ahead, level to the sides, falling behind (`radar/open-ahead`, `-side`, `-behind`). An
opening is unexplored when the game's map is still fogged on its line within 6 m past the
reach, and an unexplored opening is `unknown` instead, the sound the sonar plays for unexplored
ground, so a room half seen says which ways lead somewhere new. Not the exit earcon
`transition`: the sonar plays that for real exits, and a fogged opening is not one. A door is
the door earcon, an edge `radar/edge`, a short low gust falling away (rendered by
`tools/render-edge-sound.py`; not `down`, which the height tone plays), and a hazard
`hazard-zone`; a fall is `hazard-zone` too, since a drop that hurts is a hazard. Each is panned as its direction's tone, quieter the further
away the way ends or opens, and behind is pitched lower as well as quieter. A `radarSounds`
table in `world-navigation.json` (keys `wall`, `small`, `open`, `unexplored`, `door`, `edge`,
`fall`, `hazard`) can name any other navigation sound, or `tone`. Turning the listener, or a jump of the cursor over 3 m, starts
over silently.

The decision is `a11y-world-radar.lua` and makes no game calls; `h.radar` in the host gives it
the AI grid's heights and tile flags (answered for a second; the flags through the fork's
`Ext.Navigation.SampleTile`, beside `SampleSurface`, since `Ext.Level.GetTileDebugInfo` keeps one
shared record and hands back the previous tile when it finds none; on an extender without
`SampleTile` the host refuses a debug answer that names the tile of the last column asked for
another column, though the radar asks only where `GetHeightsAt` has just found floor over the same
tiles, so such a miss is next to impossible) and the pathfinder, and
`tests/world-radar.lua` runs it on drawn maps. It follows a point: the exploration cursor now,
and any other point, such as a camera's aim, needs only a different argument. It is asked every
50 ms while that point moves or the listener turns, and for half a second after, the time its
own rule needs to confirm a change once the point stands; then not again until it moves. What
it still waited on when it went quiet is logged as `radar-rest-waiting`.

A walk with the stick in the "changes" mode on 2026-12-07 stuck 171 times in 37 minutes, and
the log could say where but not what was heard: the radar wrote none of its verdicts. It now
keeps a log of its own, `[radar]` lines in the extender log. A poll that decided something
writes where and what, each direction's verdict, sounded or silent, with its reach and what
stopped it, and a start-over with its reason (a turn or a jump, and by how much). While the
stick is pushed or the character moves, a `walk` line every quarter second says where the
stick pushed (the listener facing plus the stick's angle), where the character went and how
fast, and calls it free, a slide (more than 25 degrees off the push) or stuck (under
0.15 m/s): the two cases a walker heard as the same silence. The next walk (2026-12-08) showed
the game's stick walk moving at full pace or not at all (810 of 838 stuck samples at 0.00 m/s),
and that a turning stick reads as a slide while the character turns. A slide is now heard, stuck
stays silent: with the stick held (turned 10 degrees or less since the last sample) and the walk
off the push two samples in a row, each sample plays a soft 0.12 s burst of the wall tone on the
wall's side, across the push on the side the walk turned away from; the walk line ends
"heard right" and the like. Of that walk's 269 samples off the push, 33 such slides remained.
The lines are kept in a list and
written together once a second, with no JSON, because a diagnostic record cost 5 to 8 ms in
the same session's tick timing; a write that takes a millisecond or more says so in the next
batch. The thresholds
come from a prototype on D2R Access's radar rules, walked seven times on the Nautiloid with a
character steered by a controller (2026-11-30), where it was judged functional. The wall-tone
"changes" mode on this port was heard in the game on 2026-12-03 (the pitch step above); the
whistle, the unexplored and edge sounds and `SampleTile` are still to be heard.

## Who the scanner lists: what the party sees, and the minimap (2026-12-08)

The scanner listed what the controlled character had in its own line of sight: the engine's
viewshed of that one character (`SightEntityViewshed`, read in `a11y-world-server.lua`). A
sighted player has more than that on screen. Every party member's sight shows, and the minimap
shows the people around whether or not anyone has a line to them. Two things were measured
before this changed.

Whose sight. Over 160 party turns, logged from the game's own `Saw` events (mostly the bandits
under the chapel, a few on the Nautiloid and at the Grove gate; Osiris sends them only for some
story characters), the acting character saw 42 percent of the enemies, another party member
alone saw 29 percent, and nobody in the party the rest. In 78 of the 160 turns, every second one, an enemy
stood that only a companion saw. Switching characters made the enemy appear and disappear,
which a sighted player never sees. So the scanner now takes the viewshed of every party member
on the level (`DB_PartyMembers`), and the rules that hide things from it apply to all of it.

The minimap. Its rule was read from `bg3_dx11.exe` (Patch 8, `gui::WorldMapMarkerSystem`): a
character gets a marker when it is on the party's level and within any party member's `Sight`
(18.5 m for the heroes), measured in three dimensions, all around and with no line of sight;
and not when it is dead, ambushing, invisible, sneaking, or standing in a room the party has
not uncovered (the same flag that fades it out on screen). Party members always show, with an
arrow at the map's edge when they are outside it. Held against the game's own markers in play,
that reading agreed on 1,658 of 2,050 lines; the rest were dead goblins without a marker (as the
rule says), traders, whose marker shows at any distance, markers arriving a second or three
after a load, and jitter at 17 to 19 m. The scanner had left out, for one, the Grove's children
on the ledge 7 m above the square: the game put them on the minimap and often on screen, and
no line of sight ever reached them.

So the scanner now reads the people from the minimap's own markers, from the HUD data context
the quest markers come from (`WorldMap.Markers`, each with its `GameObject`'s `EntityUUID`), and
offers them as seen: `CharacterEnemy`, `CharacterFriendly`, `CharacterNeutral`, `Trader` and
`CharacterParty`. A trader counts only within the controlled character's sight range, since its
marker shows at any distance. What the server has already sided keeps its side. The minimap is
read with the quest markers, in one walk over the markers, once a second by the scan; a reading
more than two seconds old is not used, so while the minimap cannot be read (a dialogue, a
cutscene) the people last on it are not kept as seen. A minimap that cannot be read at all, a
list of sight cut at its limit, and traders left out for want of a sight range are each logged
when they begin and end. The party's
own markers came last (2026-12-10): without them a member no one else could see dropped out of
the allies, lenar 11 m down in the phase spiders' pit while the others stood at its edge.

## Who is around, in groups (2026-12-10)

Stepping through the enemies with period, each with its ping, places them one at a time. By
the eighth the first two are forgotten, and whether the third and fourth stood together or
apart is lost. U was a fight summary: how many on each side, the nearest enemy and its
distance. It said nothing of where anyone stood. Now U gives the shape of the field instead,
in one line: "5 enemies, 4 allies. Party together, except Astarion far north. 2 Goblin close
north. Spider far west, above." Shift+U gives the same as a list, one line each, in the
navigation settings' menu (below).

Who is counted is the scanner's people, so U and period always speak of the same creatures,
under the same rules of sight. A creature seen earlier is left out, as the game's minimap
leaves it out. The party alone comes from the game's own list of members on this level,
wherever they stand, since a sighted player has every portrait and every member on the minimap:
a companion 60 m off, beyond the scanner's range, is still said to be apart. Companions waiting
in camp are on the camp's level and are not counted. An ally outside the party, a summons or a
friendly stranger, is a group like any other, after the enemies and before the neutrals; in the
Grove the tieflings would otherwise have been "the party, apart". U works out of a fight too, as a sense of who is near; in a market that can be
many groups, and U says three and counts the rest ("and 2 more groups").

Groups are chains, not circles. A creature joins a group when it stands within 9 m of any
member and no more than 2.3 m above or below it; 2.3 m is the game's high ground, so archers on
a ledge are a group of their own. A radius around a centre imposes a size and cuts or merges at
random, where a chain follows the real shape. The 9 m was tried on the game's own placements of
the 48 fights of three or more in Act 1 and the Underdark (`Levels/WLD_Main_A/Characters`, by
CombatGroupID): it left one group in 15 fights, a main group with one or two apart in 28, and
everyone alone in 5. At 3 m most fights fell apart into single creatures (23); at 18 m nearly all
were one group (38). Those are the places before a fight, though, and a fight spreads people
out: every U and Shift+U is logged with every person counted and where (`field-summary`,
`field-list`), so real fights can say whether 9 m holds.

The words are kept short, the distance before the direction: "close" up to 9 m, no word to 18
m, "far" beyond. They are fixed numbers, not the movement left, so the words do not shift as a
turn is spent. The direction is the compass the scanner already speaks; a group that fills
more than a quarter of the circle is said from one end to the other ("north to east"), more
than half, "around". A member standing right at the point places are said from has no
direction and does not make its group "around": the cursor resting on one goblin of two says
where the other is. Same names count together: "2 Goblin, 1 Worg". The game's names are
singular, and no plural is built for them.

Places are said from where the scanner says them from: the planned spot in a fight, otherwise
the cursor. Each character therefore has its own view of the field, which in a fight is the
view of whoever acts. When the cursor stands more than 3 m from the character, or a spot is
planned, the line begins "From the cursor:" or "From the planned spot:", so a changed view is
heard as such and not as wrong directions. The party is judged from the character wherever
the cursor is: "Party together", "Party together, except ...", or "Party apart: ...".

The list is the navigation settings' own menu, opened with rows of its own instead of a second
menu beside it: Up and Down, Home and End, Escape, "3 of 7" and the pad's menu buttons are the
same. Each group's line pings the member nearest its centre, as period pings a creature. Enter
opens a group into its members, Escape goes back, and Enter on a member chooses it in the
scanner as period would. The party's members are said from the character, as the party's line
is. Where Enter has nothing to open or choose (the counts, a member beyond the scanner's
range), it says the line again rather than nothing. The list is read once, when it opens, so its lines do not move while
it is read. Shift+U has no pad chord yet.
