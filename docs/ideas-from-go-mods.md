# Ideas from GO Mods' BG3 Access (gomods1/bg3)

Read 2026-12-12 at commit 2ee36dc (pushed 2026-12-06). GO Mods are Oriol Gómez and Guillem
León (https://gomods1.github.io); about twenty accessibility mods on
https://github.com/gomods1, none of them with a licence file. Their site says the code is
mostly written by language models and that they "do not claim true ownership of the code, only
of the design ideas". So: an idea we take from them is credited to them in
THIRD-PARTY-NOTICES.md, as the radar credits poe2-access ("the code is this project's own; the
idea is theirs"). We write our own code. Their data (the scene descriptions) is not taken
without their written permission.

Their mod: Script Extender Lua (~36,000 lines), a Rust `version.dll` proxy with a bridge for
Prism speech, sound and mouse. Tested only on 4.1.1.7398727 with the game in Spanish. It knows
our mod and ships our wall tones and object sounds (MIT, credited in their
`assets/sounds/NOTICE.md`).

Engine facts below are their measurements, not ours. Check each one live before building on it.

## How their walking works, against ours

Theirs (`Exploration/Travel.lua`, `TravelClicks.lua`, `Game/Paths.lua`): real mouse clicks.
They take the engine's route (`BeginPathfindingImmediate` + `FindPath`), click the farthest
route point that is on screen and within 12 m, check that the picked ground lies on the route,
wait until the character stops, and repeat. When the route runs under the HUD they turn the
camera with Q/E. Doors and ladders on the way are clicked like a sighted player clicks them (at
most 3 doors and 4 ladders per trip). Their own notes say finding a target can take 60-85 s.

Ours: the game's own move order (the click without a mouse or a camera) to the route's end, or
to the farthest point of the same route the game accepts (120, 80, 50, 30, 18, 10 m). When the
game refuses, the server walks a checked leg of at most 40-45 m. Ours is faster, does not
depend on what is on screen and keeps the camera still. Keep it. Take the pieces below.

## Worth taking, in order of value (autowalk first)

### 1. A larger search horizon for long walks (cheap, likely big)

Their fact (`Game/Paths.lua`, 2026-09-26): `SearchHorizon` (search tiles opened, 32000 by
default) is a real limit on long winding routes. In the Blighted Village the teahouse, the
goblin camp and Halsin's marker all failed with ErrorCause 1 at 32000 and were found at 64000
and above (the teahouse: 1088 nodes, a 270 m detour, 47 ms). A search that cannot succeed stops
when the reachable ground runs out: 48-59 ms at 128000 or 512000 alike.

Ours: `h.path` (`a11y-world-host.lua`) leaves the default 32000. The radar uses 500 on purpose
and should stay so. So some of our "no route" answers for far quest targets may be the horizon,
not the map.

Our version: walks and quest-target routes ask with 32000 first. On ErrorCause 1 they ask once
more with 256000. Log both costs. The radar and pings stay as they are. Check on a save with a
far target (goblin camp from the grove) that "no route" turns into a route.

### 2. Jumps across gaps (the autowalk rule's "jumps")

Theirs (`Game/Jumps.lua`, `Exploration/Explore.lua`): flood the walkable AI grid around the
character in 1 m cells. From each edge cell look 2-6 m out in 16 directions for walkable
ground at most 0.8 m higher (the jump's `TargetCeiling`) or 4 m lower, with a real hole in
between (no ground near the takeoff height), not itself in the flooded area. Keep a landing
only if it opens onto real ground (at least 80 walkable cells within 12 m: rock tops and window
ledges were a third of the raw results) and the engine's walk there fails or is more than 3
times the walk plus the jump. Group the landings 8 m apart. Enter walks to the edge, readies the
game's Jump and puts the place cursor on the landing. The game's own preview says whether it is
possible, Enter jumps. The case that made them build it: north of the Blighted Village windmill,
a 5 m gap was the only way to the Risen Road and the Mountain Pass. Tav's Jump reached 7.7 m
(`Projectile_Jump` `TargetRadius` 4.5 plus Strength). The companions jumped after him. Built
and listed, the full Enter flow not yet heard.

Our version, better:
- Part of the walk, not only a list. When the route to the target fails or is far longer than
  the straight line, look for a jump chain toward the target: a jump whose landing has a
  route, or a shorter route, to the target. Offer it in words ("the way needs a jump of 5 m,
  ahead left"), and do it on the player's key, never by itself.
- Range from the game, not from guesses. Read the reach the game computes for the character's
  Jump (and for Enhanced Leap or Misty Step when it has them), and confirm with the game's own
  targeting preview before the jump is offered.
- In the scanner. A jump is an exit of the room (V) and of the unexplored openings, so a gap in
  the fog is offered too.
- After landing: check that the party followed, and name who stayed behind.

### 3. Detours round dangerous surfaces

Their facts (`Game/Paths.lua`, `Game/SafeRoute.lua`): the engine's routes ignore surfaces, and
`UsePlayerWeighting()` changed nothing. Dangerous for a character means its own
`SurfacePathInfluences.PathInfluences` (Fire 40, Lava 700, WaterElectrified 100,
PoisonCloud 70...) at or above `ExtraData.DamagingSurfacesThreshold` (35). The tile's
`GroundSurface` and `CloudSurface` come from `Ext.Level.GetTileDebugInfo`. A route through the
burning nautiloid wreck on the Risen Road killed Tav. Their detour is their own A* on the AI
grid (1 m cells, `WalkBlock`, `WalkBlockItem` and `SlopeBlock` are walls, 1.5 m climb, one cell
of clearance, boxes of 20 m and then 60 m round the dangerous stretch, at most 40,000 cells).
It rejoins the engine route 4 m past the last dangerous point. Verified once: 105 m round a fire
across a gully, 51 ms.

Ours: we say a hazard on the route ("on the way: fire, in 12 m"), and stop for traps.

Our version: first the game's own way, as our rules ask. A sighted player's click-walk in BG3
does keep off fire where it can, so the game has a surface cost somewhere. Look in Ghidra for
where the player's move order weights surfaces, and whether the AiPath request has a field for
it that the extender leaves off, as it does ladders. If there is none, plan the detour as they
do, but feed its points to our own move order as legs. Use the controlled character's own
influences (immunities count), and keep saying the hazard when no detour exists.

### 4. A shut door on the only way

Their facts: a closed door the character cannot pass makes the search fail unless
`CheckLockedDoors` is false. With it false, the route found shows which door is in the way.
They walk up to it (1.5 m short) and use it, so a key in the pack opens it. A door's open leaf
can stand on the clicked ground; clicking there shut it again. Their fix was to look past an
open door.

Our version: when a route fails, search once more with `CheckLockedDoors` false. If that
succeeds, name the door and its state ("the way goes through a locked door, 20 m ahead"). Walk
to it, and use it with I as any door. Say "locked" and what the game offers (key,
lockpicking) instead of a bare "no route".

### 5. Visual descriptions of cinematic scenes (needs their permission for the data)

Theirs (`Describe/`, `Server/Scenes.lua`, `tools/scenes/`): 4,090 cinematic dialogues, 21,143
described nodes, 2,316 scene openings and 5,770 timed tracks. Also the 16 loading screen
paintings, the two intro films (`GUS_CGI01_Part1` 1:50, `GUS_CGI01_Part2` 4:04.5, Bink 2, no
subtitles) and the illithid brain. All of it in 14 languages, Russian among them. Written
offline by a model from the scene timelines (animations, emotions, camera) and the writers'
notes. The server reads `Ext.Utils.GetDialogManager().Dialogs`: each instance has
`DialogResourceUUID`, `ActiveDialog.FileName`, `CurrentNode.UUID` and
`IsPlayerWatchingTimeline`. Polled every 100 ms, it is sent to the client, which says the text
of that node, or a timed track from the node's start. Clauses that name an origin companion
more than 40 m away are left out (`Describe/Presence.lua`).

Routes:
- a) With their permission: take their JSON, keyed by dialogue file and node UUID, and say it
  from our dialogue reader. Before shipping, check it against our spoiler rule (names of
  characters not yet met, what is to come). Credit them.
- b) Without it: only our own descriptions. The loading screen paintings and the two films are
  small. All the dialogues would mean our own offline generation from the timelines, a large
  and costly job.

### 6. Smaller things we lack

- Signposts (`Game/Signposts.lua`, `Server/Signposts.lua`): signs are items with stats
  `OBJ_Signpost` (UseAction StoryUse). Reading one makes the reader say the directions as a bark
  in the combat log ("West: Baldur's Gate. East: Elturel"). They keep what each sign said with
  the save and list the signs read in this area. Ours: a "signs" subcategory in the scanner
  with the remembered text, and the directions said again on I.
- Credits (`Game/Credits.lua`): the main menu's Credits data context holds `Credits[]` (2,896
  entries). Each has `Line` (markup) and, for a heading, `Content[]` of names. Read them as a
  list of headings with names. Our main menu still marks Credits as unread.
- Characters coming into view (`Exploration/Arrivals.lua`): every second, living characters
  outside the party within a radius who were not around before, said once, grouped by name, with
  the nearest one's direction ("Goblin Guard, 2 Worg, 14 m, ahead left"). Quiet in a fight and in
  dialogue. Built after nine guards at the goblin camp came into view in silence. Ours would come
  from our sight snapshot and our groups (U). Ask the player before turning it on by default.
- A downed party member blocks the long rest and fast travel, and the game only says "you
  cannot travel". Name who is down and that Help or a heal gets them up.

## Second read, autowalk only (2026-12-13, commit 58fd866)

Their code had not changed since the first read except for an MIT licence (added 2026-12-13,
after Oriol's answer in gomods1/bg3#1: the descriptions, ideas and code may be used with
credit). Read again for walking: `Game/Paths.lua`, `Exploration/Travel.lua`,
`Exploration/TravelClicks.lua`, `STATUS.md`. What we already do the same way: ladders allowed in
routes (`CanUseLadders`), the stop distance (`CloseEnoughMin/Max`), the larger search horizon,
planning from a point along the way (`SourceAdjusted`), routes through doors to name a shut one,
routes off fire, jumps across gaps, one request for ground near a target with no route.

New to us:

- **Passages in routes (`CanUsePortals`).** We allow ladders only; they also set
  `path.CanUsePortals = true`. A route then goes through passages: items with the `ItemPortal`
  component that move the character when used (their examples: the entrance to the goblin worg
  pens, the entrance to the Shattered Sanctum, cave entrances). The checkpoint at the passage
  carries the portal entity (`Checkpoint.Portal`, without the `Ladder` component). Their walk goes
  up to the checkpoint before the portal, uses the passage item like a click, waits until the
  character stops, and goes on (at most 4 ladders and passages a trip). Their note: with both
  switches off the Nautiloid's bridge had no route at all. For us this would mean the game's own
  route across a cave entrance instead of "no route" or our door chain (PortalData), and the walk
  using the passage by itself. To check live first: how many of our "no route" targets get a
  route with portals on, what a passage checkpoint looks like in `path.Nodes`, whether our move
  order takes it on its own (as it climbs ladders) or the passage must be used (`h.act` with the
  item as target), and where the character lands.

  **Checked live 2026-12-13** (WLD_Main_A, Tav at 104.7,21.7,474.9, the eleven passages within
  140 m: hatches, stone doors, a burrow, a well, a crevice, a cave entrance; probes in
  `%LOCALAPPDATA%/.../Script Extender/A11y/probe-portal*.lua`, `probe-walk2.lua`):
  - With `CanUsePortals` the game found a route through a passage to its far side (the link's
    target from `PortalData`) for one hatch on the client (0b0b8659, 120 m) and two on the server
    (also 31c9e6b2, after a ladder). For the other nine both sides answer ErrorCause 1 at once,
    with portals on or off and with `CheckLockedDoors` off. Our `PortalData` router knows all
    eleven links. In a found route the passage is a node whose `Portal` is the passage item
    (no `Ladder` component), the node before it on the near side, the next one on the far side.
  - The game's own move order (`Ext.Navigation.ActAt`, move only) to the far side of the hatch
    that had a route: MoveTo walked straight toward the hatch for 25 s (about 95 m of 140) and
    ended by itself 37 m before it; the same order again from there installed and never moved.
    So the move order does not go through a passage, as GO Mods found with their clicks: the
    passage has to be used (the item as target, its use task walks there and goes through).
  - So `CanUsePortals` adds little to our routes: `PortalData` already gives the way and the
    passage for all eleven. What would help is a walk that, at the passage of its door chain,
    uses it by itself and goes on from the far side (today the walk ends at the door end and the
    player presses I). The first walk also shows that a long move order ends short of a far
    point it cannot reach; our walk sends legs, so this does not touch it.
- **Who stayed behind after a walk.** Four seconds after arriving they say the party members
  still more than 20 m away ("Far from the group: Gale, 40 metres"), as a sighted player sees
  them lag. Ours says the party's spread only in the field list.
- Their walk ends "arrived near it" when it stalls within a few metres of a point that is not
  itself reachable (a mark on a roof); ours does the same with the 6 m ground request.

Not for us: everything about aiming clicks (the camera turned with Q/E, the tactical camera for
ladders below an edge, a step back when the character's body hides a ladder or a body), since our
move order needs no screen.

## Not needed

Their Explore (eight compass directions, how far one can walk, the ground there) is covered
better by our cursor and the unexplored openings. Their Nearby, Places, Waypoints, marks and
sonar match ours, and their sonar sounds are ours.
