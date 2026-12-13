# The Mazzle mod ecosystem — map, and what it offers BG3Access

Five mods by **Mazzle**, unpacked and read with `Divine.exe` on 2026-08-08. This
document exists so that nobody has to unpack them again to know what is inside:
it is the map a decision can be made from.

They are not five separate mods. They are **one library and four consumers**, and
the library is the part that matters to us.

## The five

**MazzleLib** — `Mazzle_Lib`, UUID `96bc14a7-733e-4bea-859d-3695d745efc1`, v1.8.0.
4.5 MB pak, ~2.1 MB of Lua across 161 files. Described on the tin as "Inspect",
which undersells it by a wide margin. This is a general-purpose spatial,
pathing, map and Noesis library. **The event hub for everything else.**

**RangeFinder** — `RangeFinder`, UUID `25c86046-21b6-4e80-8829-7e12e337e867`,
v2.3.0. ~900 KB of Lua. Visualises movement and attack ranges, paths, and
opportunity attacks. **A consumer of MazzleLib, not a producer** — see below.

**Maps Unleashed** — `Mazzle_Map_Tools`, UUID
`9bdb11b8-8989-4e12-9ed4-6840ec6ea7d9`, v1.3.1. Journal map unlocked,
right-click teleporting, location codex, level directory.

**KEN Helper** — "My Assistant KEN", `KEN_Helper`, UUID
`526aefe2-e85f-4795-b78c-26cac79c852f`, v1.2.0. 34 KB pak. Self-described as
"a library that reports Noesis happenings". A standalone extract of MazzleLib's
Noesis monitor — the same three files (`Noesis_Monitor`, `Noesis_Resolver`,
`Noesis_State`) with the same event names, published on its own.

**KnowEasier Noesis Debugger** — `KnowEasier`, UUID
`02d0f158-8217-47fa-a94d-5429c01acab4`, v1.2.4. An ImGui browser over the live
Noesis tree, with search, tracing and an inspector. A developer tool, and it
exposes a small public API.

## The two cross-mod mechanisms

This is the answer to "can BG3Access use RangeFinder's information". Both
mechanisms are Script Extender features, and Mazzle uses both in production.

### 1. `Ext.ModEvents` — typed events across mods

A mod registers an event name at bootstrap and throws payloads on it; any other
mod subscribes. From MazzleLib's `BootstrapServer.lua`:

```lua
Ext.RegisterModEvent("Mazzle_Lib", event_name)          -- publisher
Ext.ModEvents.Mazzle_Lib[event_name]:Throw(payload)     -- publisher
Ext.ModEvents.Mazzle_Lib["MapRightClicked"]:Subscribe(fn)  -- any other mod
```

### 2. `Mods.<ModTable>.<global>` — direct calls into another mod's table

Maps Unleashed calls straight into MazzleLib in its live server code:

```lua
local params = Mods.Mazzle_Lib.Paths:Get_Default_ML_Path_Params()
local path   = Mods.Mazzle_Lib.Paths:Get_Path_To_Location(character, from, to, params)
Mods.Mazzle_Lib.Paths:Travel(character, path, "Run")
Mods.Mazzle_Lib.IBB_Print("Could not find a route to that location.", 2.5)
Mods.Mazzle_Lib.Get_GUID_For_Character(character)
```

BG3Access already uses the same addressing for its own table
(`Mods.BG3Access.A11yBoot.loadDev`), so the pattern is known-good here.

## RangeFinder publishes nothing — MazzleLib does

Searched for `Ext.RegisterModEvent` and `:Throw` across RangeFinder: **no
results**. Every `ModEvents` line in RangeFinder is a `Subscribe`:

- `Ext.ModEvents.Mazzle_Lib["WorldRightClicked"]`
- `Ext.ModEvents.Mazzle_Lib["MapRightClicked"]`
- `Ext.ModEvents.Mazzle_Lib["ControllerModeChanged"]`
- `Ext.ModEvents.Mazzle_Lib["MenuOpened"]` / `["MenuClosed"]`
- `Ext.ModEvents.BG3MCM["MCM_Setting_Saved"]`
- `Ext.ModEvents.Mazzle_Docs["WindowClosed"]`

RangeFinder's own 34 `Ext.Net.CreateChannel` channels are **client↔server within
RangeFinder**, not a public API — and its `Server/Probe/` files are the same
engine as MazzleLib's `Server/Prober/`, one directory renamed.

**So: do not target RangeFinder. Target MazzleLib.** RangeFinder is what
MazzleLib's pathing looks like when you draw it on the screen; we want the
numbers, and the numbers are one layer down.

## MazzleLib's published events

All registered in `BootstrapServer.lua`, names in `Shared/ModEvents.lua`.

Noesis / UI:
- `UIOpened`
- `UIClosed`
- `MenuOpened`
- `MenuClosed`
- `ControllerModeChanged`

Map:
- `MapOpened`
- `MapClosed`
- `MinimapOpened`
- `MinimapClosed`
- `MapHoverCoordinatesChanged`
- `MapProjectionChanged`
- `MapLayoutChanged`
- `TravelZonesChanged`
- `MapRightClicked`

World:
- `WorldRightClicked`

Camera:
- `CameraSnapshotReceived`

Noesis event emission is gated by an MCM setting
(`ML_Send_Noesis_ModEvents`), so a consumer must handle it being switched off.

## What MazzleLib contains

Server, spatial:
- `Server/Paths/` — `Paths.lua`, `Analyze.lua`, `Distance.lua`, `Move.lua`,
  `Waypoints.lua`, `Visualize.lua`, plus **eleven** named pathing parameter
  configs (Basic, Hover, Click1/2, NorbClick, RideAutodrive, Unrestrained,
  MazzleOriginal, MCM, Default).
- `Server/Prober/` — the reachability engine: `Prober_Pathing`, `Prober_HB`,
  `Prober_Jump_Planes`, `Prober_Free_Movement`, `Prober_Simple`,
  `Prober_Preprocessing`.
- `Shared/Map/` — `Geometry`, `Location`, `Tile`, `Chasms`, `Find`, `Camera`,
  and six raycasters: `Raycast_CanFit`, `Raycast_Elevation`,
  `Raycast_Unobstructed`, `Raycast_Entities`, `Raycast_Water_Elevation`,
  `Raycast_Debug`.
- `Server/Object_Manager/` — `Find`, `Find_Closest`, `Count`, `Descriptions`,
  `Layout`, `Register`, `Object_Group`.
- `Server/Travel_Zones.lua`, `Travel_Zone_Curation.lua`.
- `Server/Game_Data/` — `Character`, `Jump`, `Move_Bonuses`, `Resources`,
  `Spells`, `Spell_DB`.

Client, UI:
- `Client/Noesis_Monitor.lua`, `Noesis_Resolver.lua` (44 KB), `Noesis_State.lua`
  — the Noesis watcher that produces the UI events above.
- `Client/MapUI_Monitor.lua`, `MapUI_Layout.lua`, `MapUI_IconManager.lua`,
  `MapUI_RoomMask.lua`, `MinimapUI_Monitor.lua`, `Map_Right_Click.lua`.
- `Client/Location_Selector.lua`, `Travel_Zone_UI.lua`, `Native_Tooltip.lua`,
  `Notifications.lua`, `Raycast_Entities.lua`, `InputManager.lua`.

Shared:
- `Shared/SDLKeys.lua`, `Shared/DB/` (a persistence layer over `Ext.Vars`),
  `Shared/MetaClass.lua`.

Mazzle also ships **four public API documents inside `Mazzle_Lib.pak` itself**:
`PUBLIC_MODEVENTS_API.md` (38 KB), `PATH_DESIGNER_API.md` (18 KB),
`NATIVE_TOOLTIP_API.md` (11 KB), `PUBLIC_SPELL_REQUEST_API.md` (2 KB).
`PATH_DESIGNER_API.md` opens with *"This document is the quick handoff for any
mod that depends on Mazzle_Lib"* and asks consumers plainly to *"treat
Mazzle_Lib as the display backend and call the public globals it exposes"*. So
the integration question does not need to be guessed at: the author has
published an API and invited dependency.

## The correction that changes the recommendation

**MazzleLib does not implement pathfinding. It calls the Script Extender, and so
can we.** From `Server/Paths/Paths.lua`:

```lua
local cpt_path = Ext.Level.BeginPathfindingImmediate(entity, {x, y, z})
self:Configure_Path_Parameters(cpt_path, entity, ml_pathing_params)
Ext.Level.FindPath(cpt_path)
```

`Ext.Level.BeginPathfindingImmediate(entity, targetPos) -> AiPath`,
`Ext.Level.FindPath(path) -> boolean` and `Ext.Level.BeginPathfinding(entity,
targetPos, opts)` are first-class extender API, confirmed in the extender's own
`ExtIdeHelpers.lua` (the IDE helpers bg3se publishes). **No dependency on
anyone is needed to get a route.**

And `AiPath` carries more than a line of points:

- `Nodes: AiPathNode[]` — each with `Position: vec3`, `Distance`,
  `DistanceModifier`, `Flags`, and **`Portal: EntityHandle`**
- `Checkpoints: AiPathCheckpoint[]` — `Position`, `Flags`, `Portal`
- `DestinationReached: boolean`, `ErrorCause: uint32` — a real answer to "is
  there a route", which is the thing `Osi.FindValidPosition` refused to give
- `AoOPositions: AiPathAoOPosition[]` — **opportunity-attack positions with
  distances**, straight from the engine
- `CanUseLadders`, `CanUsePortals`, `CanUseCombatPortals`, `CheckLockedDoors`,
  `Climbing`, and a large set of fall-damage cost fields

The `Portal: EntityHandle` on each node deserves its own line. `a11y-nav.lua`
documents at length that a level is not one walkable surface — the Emerald Grove
inner chambers sit at (-440, -4) while the grove is at (213, 476), so a
straight-line bearing to a room behind a door you are standing next to is
"exactly right and completely useless". The answer built for it was
`a11y-portaldata.lua`: 473 portals across 31 levels, extracted offline from
`Levels/<lvl>/Ai/navigationPortals.lsf`.

A path from `Ext.Level.FindPath` names the portals **on the actual route,
live**. That is the same problem solved from the front rather than the side.

### So what is MazzleLib still worth?

The corrections around the raw call, which are real and were expensive to find:

- **The bad-path-point bug.** `FindPath` sometimes returns a path whose last
  point floats above the target instead of failing or routing round — Mazzle's
  comment traces it to stacked tiles at different elevations with two standable
  areas. `Is_Bad_Path_Point`, `Rewind_Bad`, `Get_Closest_Point_In_Adjacent_Tile`
  and `Stitch_Paths` are the repair.
- **Parameter configuration.** `Configure_Path_Parameters` plus eleven named
  presets (Basic, Hover, Click1/2, NorbClick, RideAutodrive, Unrestrained,
  MazzleOriginal, Default, MCM). The raw `AiPath` has dozens of tunable fields
  and no obvious defaults.
- **The surface-move bug monitor** in `Paths/Move.lua`, if we ever drive movement
  rather than just read a route.
- The elevation/can-fit/water raycasters, and `Get_Elevation_Path`.

So the choice is honest and narrow: **call `Ext.Level.FindPath` ourselves and
re-learn those bugs, or depend on MazzleLib and get them for free.** For a
read-only beacon, calling it ourselves is very likely right — we consume a route
we never act on, so a slightly wrong last point costs a slightly wrong final
cue, not a drowned character.

## Audio: `PostEvent` takes an object handle

`Ext.Audio.PostEvent(objectHandle, eventName, [flags])`,
`Ext.Audio.SetSwitch(objectHandle, switchGroup, switchState)` and
`Ext.Audio.PlayExternalSound(objectHandle, pathOrName, resourceName, codec,
[volume])`.

BG3Access calls `Ext.Audio.PostEvent("Global", ev)` — the global object, so
**non-positional**. Wwise takes its 3D position from the emitter object, so
posting the same event on an entity *at* a location is what would make a sound
come from that location.

That is the open question for any beacon: what object do you post on when the
waypoint is bare ground? MazzleLib's `Server/Mazzle_Orbs/` spawns marker objects
in the world for exactly that kind of purpose (RangeFinder's orb channels drive
them). `audio-beacon-research.md` follows that thread to its end.

## What this is worth to BG3Access, ranked

### 1. Walking to a coordinate — the gap this closes exactly

`a11y-nav-server.lua` **refuses every bare coordinate**. `M.moveTo` is a hard
refusal that logs and returns false, and the header explains why in detail:
`Osi.CharacterMoveToPosition` does not path to a point, it *places* the
character there. Asked for (0, 500, 0) it did exactly that, and a player drowned
walking off a beach. `Osi.FindValidPosition` — which reads like the guard —
handed the same impossible point straight back unchanged, so it is no guard at
all. The layer therefore walks to **objects only**, in the same level.

MazzleLib solves precisely this:

- `Paths:Get_Path_To_Location(character, from, to, params)` returns a real route
  or nothing.
- `Paths:Travel(character, path, "Run")` generates waypoints and walks the
  character **along** them, with a completion callback and a monitor for a known
  surface-related move bug (`Server/Paths/Move.lua`).
- No route means no route: Maps Unleashed's caller says "Could not find a route
  to that location" rather than placing anybody.

This turns "walk to that map marker", "walk to that quest objective", "walk to
the coordinate I just heard" from refused into possible.

### 2. Noesis UI events instead of polling

`a11y-pad.lua` walks the Noesis tree on a timer, and its header records what
the naive version of that cost. `UIOpened` / `UIClosed` / `MenuOpened` /
`MenuClosed` / `ControllerModeChanged` are exactly the signals that would let a
scan be *triggered* rather than *timed*. KEN Helper is the same machinery in a
34 KB pak with no other baggage, which makes it the cheaper thing to evaluate.

### 3. Map readability

`Client/MapUI_Monitor.lua`, `MapUI_Layout.lua`, `MapUI_IconManager.lua` and
`MinimapUI_Monitor.lua` already model the map screen's geometry and icons, and
`MapHoverCoordinatesChanged` / `MapLayoutChanged` / `MapProjectionChanged`
publish it. BG3Access currently reads region names off the **minimap** widget
tree by hand (`a11y-nav.lua`, around the `M.anchors` code) and notes that the
map screen's own records are in map space and "do not convert".

Combined with item 1, a navigable map is the obvious feature: cycle markers,
hear name and bearing, press once to walk there.

### 4. `Object_Manager/Find_Closest` and `Descriptions`

Overlaps with what `a11y-nav.lua` builds out of
`Ext.Entity.GetEntitiesAroundPosition`. Probably not worth adopting — the
existing one works and is tuned for speech — but worth reading before extending
it.

## The costs, stated plainly

- **BG3 MCM becomes a dependency.** MazzleLib, RangeFinder, Maps Unleashed and
  KEN all use `Ext.ModEvents.BG3MCM["MCM_Setting_Saved"]` and ship an
  `MCM_blueprint.json`. MazzleLib guards it (`if Mods.BG3MCM and
  Ext.ModEvents.BG3MCM then`), so it may be soft — **verify before assuming**.
  BG3Access currently depends on nothing but the extender, and that is a real
  virtue for a mod aimed at players who cannot troubleshoot a load order by
  sight.
- **Size.** MazzleLib is a 4.5 MB pak. BG3Access's whole install is Lua and a
  DLL.
- **Dear ImGui.** RangeFinder, KnowEasier and KEN all build ImGui windows.
  BG3Access uses none, and ImGui is not screen-reader accessible. That is a
  reason to consume the libraries' *data*, never their UI.
- **Licence is unknown.** No LICENSE file in any of the five paks. Nexus terms
  and the author's permission govern any code reuse. **Calling a published
  ModEvent or a documented `Mods.X` entry point is use, not copying** — that
  distinction is what makes the integration route viable where lifting code
  would not be.
- **A dependency the player must install.** Every one of these is a separate
  Nexus download. For this audience that is a real cost, and it argues for
  optional integration — detect and use if present, work as today if not.

## The recommended shape

Soft-detect, never hard-depend:

```lua
if Mods.Mazzle_Lib and Mods.Mazzle_Lib.Paths then
    -- walking to coordinates becomes available
end
```

That fits how the layer already treats its own optional modules in
`BootstrapClient.lua` — a missing data table costs one feature, not the layer.

Whether any dependency on another author's mod is wanted at all is the project
owner's call, which is why this document arrives in a pull request with no code
attached to it.

## MazzleLib 2.6.0, re-read for navigation (2026-12-13)

The player downloaded 2.6.0 (Nexus 18231, 2026-12-03); unpacked offline in the scratchpad, not
installed. Config.json RequiredVersion 27 (our fork 34), no module dependencies. Read for
routing and walking only. Findings, checked against the code where marked:

- No async search, no splitting, no cache. Every route is BeginPathfindingImmediate + FindPath;
  horizons 500 (distance queries), 800, 1600 (Default preset) or 32000, never raised on
  ErrorCause, which it never reads (nor DestinationReached). Our far-route freeze is not solved
  there. Our own fork has the async call: `Ext.Level.BeginPathfinding(entity, target, callback)`
  (external/bg3se Lua/Libs/Level.inl:183, CreatePathRequest with a callback) - untried by us.
- Reading the game's own path for a running move (checked, Client/Camera_Lead.lua): the
  character's `Pathing.PathId` -> `Ext.Level.GetPathById(id)`, with InUse, SearchComplete,
  GoalFound; Checkpoints shrink as the character walks, a replan shows as TargetAdjusted or the
  node count changing. Our fork has GetPathById (Level.inl:235).
- Drop and climb marked by the game (checked, Server/Paths/Analyze.lua:71): a path point's
  `Flags & 2` or `Flags & 4`. We infer climbs from heights.
- Click presets dumped from the game ("three paths are generated" on a click, checked,
  Pathing_Settings_Click1.lua): IsBidirectionalSearch=true, fall costs (min 4 m, 1000/2000/
  10000), PathType 0, SearchHorizon 32000. Our requests leave these at the extender's reset;
  whether bidirectional search is faster for far routes is to be measured.
  WorldClimbingRadius: Mazzle sets 0.249 because "SE copies -1"; our fork already falls back
  to MovingBound when the template gives a negative value (Ai.inl:126).
- A floating route end over stacked floors (end > 2 m above the target): rewind to a grounded
  point, route back from the next tile beyond the target, join (Server/Paths/Paths.lua:59-139).
- CharacterMoveToPosition ignores prone and similar interruptions (checked, Server/Mazzle_Lib/
  Task_Monitor.lua:681): a StatusAttempt listener for PRONE_ICE, PRONE_GREASE, WEB, PRONE,
  KNOCKED_DOWN, STUNNED... purges the queue and reapplies the status. Touches our server legs.
- Terrain: elevation by a CanWalkOn-only downward ray started between stacked floors, box-sweep
  fallback (Shared/Map/Tile.lua:260-303); water surface and depth from one vertical RaycastAll
  (hits named "Water" vs CanWalkOn hits); wall rays with RaycastAll and hit sorting (ignore water,
  characters, see/shoot-through). Jump reach grows with the drop (the spell's
  HasHighGroundRangeExtension); fall damage from 4 m, mult*maxHP*(h-4)/17.
- Equal or worse than ours: Paths:Travel is one CharacterMoveToPosition with a 12 s timeout and
  no stuck or teleport check; travel zones only name 227 hand-drawn areas (no routing); the
  Prober (RangeFinder's ranges) is many synchronous searches along a ray; no nearest-standable
  point to an off-grid target; jump planes sample heights only (no arc).
