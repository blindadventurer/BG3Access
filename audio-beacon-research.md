# The audio beacon — what exists, what is missing

The idea comes from the KOTOR accessibility mod this contributor works on, whose
`guidance_beacon` puts a 3D-positioned cue on the **next waypoint** of a computed
route and pulses it, so the player walks toward a sound rather than being
walked. It sidesteps the reason `a11y-nav.lua` dropped the clock bearing from
the spoken list — "a bearing is only worth hearing if you can act on it, and
there is no key that turns the character". A sound in the world needs no key
and no turning.

Porting that idea to BG3 needs three things: a route, a positioned emitter, and
a sound. Investigated 2026-08-08.

**Two of the three already exist in MazzleLib, documented and public. The third —
sound — is absent from MazzleLib but fully supported by the Script Extender:
`PostEvent`'s subject is a `Variant<EntityHandle, uint64>`, entities carry a
`SoundComponent` with a Wwise `SoundObjectId`, there is a
`SoundUsesTransformComponent` for positional sound, per-object RTPC for a
continuous distance cue, and `PlayExternalSound` for shipping our own tone.**

The map of the five Mazzle mods, their public APIs and the costs of depending
on them is `mazzle-ecosystem.md`, which travels with this document.

## 1. The route — solved twice over

- `Mods.Mazzle_Lib.Paths:Get_Path_To_Location(character, from, to, params)`
  returns a route or nothing.
- Underneath, that is `Ext.Level.BeginPathfindingImmediate` +
  `Ext.Level.FindPath`, which is plain Script Extender API we can call ourselves.

See `mazzle-ecosystem.md` for the trade-off between the two. For a read-only
beacon — a route consumed, never acted on — calling the extender ourselves is
very likely right: a slightly wrong final waypoint costs a slightly wrong cue,
not a drowned character.

## 2. The positioned emitter — solved, and carefully

This is the part worth reading closely, because it is exactly the "does it break
the game world" question, and Mazzle answered it in the data rather than in code.

### The spawn recipe

`Server/Object_Manager/Manager.lua`, `Get_Object_Internal`:

```lua
local object = Osi.CreateAt(object_template, x, y, z, 0, 0, "")
Osi.SetDetached(object, 1)
```

`Osi.CreateAt(templateId, x, y, z, temporary, playSpawn, spawnFinishEvent)` —
note `playSpawn = 0`, so **no spawn effect and no spawn sound**.
`Osi.SetDetached(object, 1)` then takes the object out of the systems that would
otherwise notice it.

Around that call sits a pooled manager: object groups, a running `Object_Count`
against an `ML_MaxObjects` cap, `Delete_With_Timer_If_Necessary`, and a
`Save_Object_Group` persistence layer. Spawning world objects is treated as a
budgeted resource, not a free action.

### The template that makes it harmless

`Public/Mazzle_Lib/RootTemplates/Invisible_Object.lsf`, converted with
`divine -a convert-resources -i lsf -o lsx`. Every flag that matters:

- `IsInteractionDisabled = True` — cannot be interacted with
- `WalkThrough = True` — no collision; the player walks through it
- `WalkOn = False` — cannot be stood on
- `CanClimbOn = False`
- `Wadable = False`
- `CanClickThrough = False` and `AttackableWhenClickThrough = False` — cannot be
  clicked or attacked
- `CanShootThrough = True`, `CoverAmount = 0` — **provides no cover in combat**,
  which is the one that would have been quietly exploitable
- `CastShadow = False`
- `IsPortal = False`
- `Faction = 00000000-0000-0000-0000-000000000000` — no faction
- `AiHint = 00000000-0000-0000-0000-000000000000` — no AI hint
- Geometry: `Radius 0.1`, `Height 0.002`, bounds `0.2 × 0.2 × 0.2`
- Tagged `ddf2ea0d-ad3e-4a5e-979a-783cd35ec2eb` (`ML_CONSTANTS.ORB_TAG`), so
  every one of them is findable and removable

There are also `Invisible_Object_CCT`, `Cube`, `Dull_Light`, `Avatar_Statue`, and
21 coloured `Orb_*` templates. Colour is applied afterwards as a **status**
(`Osi.ApplyStatus(object, "ML_VFX_Orb_" .. colour, -1.0, 1)`), not baked into the
template — so an emitter with no status is simply an invisible, inert point in
space.

**This is the technique to reuse, and there is no need to reinvent it.** If we
ever ship our own template rather than depending on MazzleLib, these are the
flags to copy, and the reason to copy them rather than start from a vanilla item
is that `CoverAmount = 0` / `CanShootThrough = True` pair — a beacon that gave
cover would be a combat exploit that no blind player would ever notice they were
using.

### The waypoint display API already does the sequencing

`PD_Display.Show_Path(display, location_list, options)` — server-side, API
version 7. Its advertised use cases include *"highlight the next checkpoint
during the race"* and *"hide or remove checkpoints as racers pass them"*, which
is the beacon's cursor logic under another name.

Relevant options:

- `selected_waypoint_index` — which waypoint is current
- `enable_proximity_guard` (default true) — hides waypoints you are close to
  while moving; there is a `Server/Mazzle_Lib/Proximity_Guard.lua` behind it
- `PD_Display.Delete_Waypoint`, `Disable_Waypoint`, `Destroy_Ring` — per-waypoint
  lifecycle
- ring/arrow colour and animation calls, all irrelevant to us

Everything else in that API is visual — rings, direction arrows, flashlight VFX,
colour animations.

## 3. The sound — not in MazzleLib, but fully supported by the extender

MazzleLib itself has no audio. Searched the whole library for `Ext.Audio`,
`PostEvent`, `PlayExternalSound`, `PlaySound`, `PlayEffect`: **one hit**, in
`Client/Status_Animations.lua`, and it *suppresses* a status-animation sound
rather than emitting one. It is a spatial, pathing, map and Noesis library, and
it will not hand us a beacon tone.

The Script Extender will. The audio surface is considerably larger than
`PostEvent`, and the pieces below are what make an entity-anchored beacon a
solved problem rather than an experiment. All from the extender's own
`ExtIdeHelpers.lua` and API documentation (bg3se's published IDE helpers).

### Entities are the engine's sound subject, throughout

This is the load-bearing fact.

```
--- @class SoundPostEventRequest
--- @field Subject Variant<EntityHandle,uint64>
--- @field Event   Variant<FixedString,SoundEvent,STDString>
--- @field Path    Variant<FixedString,SoundExternalPath>
--- @field Type    SoundEventType
--- @field Flags   SoundEventFlags
--- @field Seek    number
--- @field PlayerIndex uint8
```

`Subject` is a **variant of `EntityHandle` or `uint64`** — so `PostEvent` takes an
entity directly; there is no need to dig a Wwise id out by hand. And the
supporting evidence that this is how the engine works everywhere:

- `SoundComponent` on an entity, with
  `ActiveData: SoundComponentActiveData { Entity: EntityHandle, SoundObjectId: uint64, SoundSwitches: table }`
  — the per-entity Wwise game object, exposed and readable.
- `SoundUsesTransformComponent { Transform: vec3 }` — the component that makes an
  entity's sound follow a position. This is the positional half, named.
- `SkeletonSoundObjectsComponent { SoundEntities: EntityHandle[], Bones, Positions }`
  — the game anchors sound to entities per *bone*.
- `SoundSeekRequest`, `SoundSetRTPCRequest`, `SoundSetSwitchRequest` all carry
  `Entity: EntityHandle`.

And if the spawned orb turns out to lack a sound component,
**`EntityHandle:CreateComponent(type: ExtComponentType): BaseComponent`** exists —
components can be added from Lua.

### `SoundEventType` — the detail that would waste a day

```
Sound = 0, Music = 1, Ambient = 2, HUD = 3, CineHUD = 4
```

`HUD` and `CineHUD` are interface buses and will not position. **A beacon must be
`Sound` (0), possibly `Ambient` (2).** BG3Access's existing
`Ext.Audio.PostEvent("Global", ev)` is a HUD-style call on the global object, so
"we tried PostEvent and it wasn't positional" would be the wrong conclusion from
the right observation.

`SoundEventFlags`: `SoundCache = 1`, `UnloadCallback = 2`, `WaitForLoad = 4`,
`EnableGetSourcePlayPosition = 8`.

### RTPC — a better beacon than the KOTOR original

The KOTOR beacon re-posts a 3D one-shot every 800 ms because that engine gave it
nothing else. BG3 gives per-object **real-time parameter control**:

- `Ext.Audio.SetRTPC(objectHandle, rtpcName, value, [skipInterpolation])`
- `Ext.Audio.GetRTPC(objectHandle, rtpcName)`
- `Ext.Audio.ResetRTPC(objectHandle, rtpcName)`
- `Ext.Audio.SetSwitch(objectHandle, switchGroup, switchState)`
- `Ext.Audio.SetState(stateGroup, state)`

So the shape is a **looping event on the orb plus an RTPC driven by remaining
distance** — a continuous "getting warmer" instead of a pulse train. Pitch, rate
or volume, whichever the chosen Wwise event exposes. That is a better instrument
than the original, and it costs one `SetRTPC` per tick rather than a re-post.

### Our own audio file, not just the game's events

`Ext.Audio.PlayExternalSound(objectHandle, pathOrName, resourceName, codec, [volume])`
with `SoundExternalPath { Codec: AudioCodec, Path: string }`.

`AudioCodec`: `Bank`, `PCM`, `ADPCM`, `XMA`, `Vorbis`, `PCMEX`, `External`,
`OpusNX`, `Opus`, `OpusWEM`.

This removes the dependency on finding a suitable existing Wwise event. A beacon
tone can be shipped as a plain PCM or Vorbis file. Bank management is available
too if a proper Wwise bank is ever worth building:
`LoadBank` / `UnloadBank` / `PrepareBank` / `UnprepareBank` /
`LoadEvent` / `UnloadEvent`.

### Clean cancellation

`Ext.Audio.Stop([objectHandle])` — stop everything on one emitter. Also
`PauseAllSounds()` / `ResumeAllSounds()`. So disarming a beacon is one call
against the orb, not a fight with a queue.

### A second route, if the API misbehaves

`Ext.System.SoundRouting` is a live ECS system exposed to Lua:

```
--- @class SoundRoutingSystem:BaseSystem
--- @field PostEvent SoundPostEventRequest[]
--- @field Seek      SoundSeekRequest[]
--- @field SetRTPC   SoundSetRTPCRequest[]
--- @field SetSwitch SoundSetSwitchRequest[]
```

Requests can be observed — and pushed — directly. MazzleLib already subscribes to
it with `Ext.Entity.OnSystemUpdate("SoundRouting", …)`, which is a worked example
of reading the request stream. Useful both as a fallback and as a way to
*discover* which events the game itself posts on world objects, by watching what
flows through during normal play.

## What is actually left to prove

Much less than the shape of the feature suggests. The chain is documented end to
end; what remains is whether a **detached, `WalkThrough`, zero-faction,
invisible** object is accepted as a Wwise emitter, and whether the client can
address a server-spawned one.

The test, one console session:

1. Server: `Osi.CreateAt(<Invisible_Object template>, x, y, z, 0, 0, "")` a known
   distance to one side of the character, then `Osi.SetDetached(obj, 1)`.
2. Client: `local e = Ext.Entity.Get(guid)` — BG3Access already uses
   `Ext.Entity.Get`, so this half is routine.
3. Inspect: does `e.Sound` exist? Does `e.SoundUsesTransform`? If not,
   `e:CreateComponent("SoundUsesTransform")`.
4. `Ext.Audio.PostEvent(e, <looping event>, ...)` with type `Sound`, **not** HUD.
5. Listen, then walk past it. Does it pan and attenuate?
6. If yes: `Ext.Audio.SetRTPC(e, <param>, distance)` and confirm it responds.

Fallbacks in order, if step 5 fails: post on the raw
`e.Sound.ActiveData.SoundObjectId` instead of the entity; try `Ambient` instead
of `Sound`; try a template that is *not* detached; push a `SoundPostEventRequest`
into `Ext.System.SoundRouting` directly.

## If the sound does not work

The fallback is still worth building, and it is not a small consolation:

- Spoken next-waypoint cue: distance, and the portal on the route
  ("35 metres, through the wooden door") — the `Portal: EntityHandle` per path
  node makes that available and directly answers the "island" problem
  `a11y-nav.lua` documents at length.
- That needs no orb, no spawned object, and no MazzleLib at all — just
  `Ext.Level.FindPath`.

So the work splits cleanly: build the route reading and the spoken cue first
(dependency-free), then add the positional sound if the emitter test passes.

## Also found while looking: the Noesis Resolver

`PUBLIC_MODEVENTS_API.md` documents a public **Noesis Resolver** with core
functions, watch semantics, value watches, change-only watches and a path format.
Unrelated to the beacon, but it is a documented public API for watching Noesis
values — which is the other half of the polling problem in `a11y-pad.lua`.
