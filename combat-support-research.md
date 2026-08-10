# Fight support — what a battle asks, and where every number already lives

A plan, not a patch. It collects what live play has shown a fight costs a blind
player, what the layer already answers, and where the missing numbers are
sitting — in the extender for most of it, in MazzleLib for the rest (see
`mazzle-ecosystem.md`, which travels with this document). Written 2026-08-10
from played sessions and from the unpacked Mazzle paks; the pieces marked
*measured* have been watched happening, the pieces marked *untested* have not.

## What the layer already says in a fight

For orientation, so the gaps below are gaps and not forgetfulness:

- The turn passing and the target cursor are announced as the world's own
  events — the player presses left and right exactly to hear what comes next,
  so the target is checked every pass (`a11y-pad.lua`, the reader's combat
  section).
- The scanner's combat categories (`enemies`, `allies`) give each row a name,
  kind, "their turn" when it is, health, bearing, distance and list position
  (`a11y-nav.lua`, `describe`).
- Health on the character panel is said as "health N of M" (`a11y-pad.lua`).

## The gaps, smallest first

### 1. A combat row says two different "N of M" and neither is labelled

*Measured, live play 2026-08-08.* Out in the world a row's two numbers are
distinguishable because one carries "m". Inside a fight, on `enemies` or
`allies`, the row is three numbers and two of them are bare counts in one
sentence:

> Goblin, their turn, 12 of 30, two o'clock, 6 m, 3 of 7

`12 of 30` is hit points and `3 of 7` is where you are in the list. Nothing says
so, and the clock word between them reads as a fourth number, which is what
makes the line unparseable rather than merely ambiguous. `targetPhrase` has the
identical collision — its own comment already quotes the sentence.

The vocabulary exists: the character panel says "health N of M". Saying
`health` before the hit points at the two row call sites fixes both, and it is
the smallest change in this document. Not by dropping the list position (it is
the only thing that says how long the list is), and not by moving health behind
the details key (health is what the next decision is taken on; asking for it
one enemy at a time is the same wall reached by a longer road).

### 2. "Can I reach them, and what does the walk cost" has an engine answer

*The API is confirmed in the extender's IDE helpers; speaking it is untested.*
This is RangeFinder's whole reason to exist — it draws movement ranges, attack
ranges, paths and opportunity attacks on the screen. A blind player needs the
same answers as sentences, and the numbers RangeFinder draws come from one
layer down, most of them from the extender itself:

`Ext.Level.BeginPathfindingImmediate(entity, targetPos)` +
`Ext.Level.FindPath(path)` return an `AiPath` carrying:

- `DestinationReached: boolean` and `ErrorCause: uint32` — a real answer to
  "is there a route", which `Osi.FindValidPosition` refuses to give
- `Nodes[].Distance` and `DistanceModifier` — what the walk costs, against the
  movement the character has left (`Server/Game_Data/Move_Bonuses.lua` is
  Mazzle's worked example of reading movement resources)
- **`AoOPositions: AiPathAoOPosition[]` — opportunity-attack positions with
  distances, straight from the engine.** "Walking there provokes from the
  goblin and the worg" is one sentence away from this array, and it is the
  sentence a sighted player gets as red highlighting before every move
- `Portal: EntityHandle` per node — the door on the route, named live
- `CanUseCombatPortals`, climbing flags, fall-damage cost fields

The shape this suggests: the scanner already has a details key on a combat row.
Behind it, ask the engine for the route to that enemy and answer with what came
back — reachable or not, the cost, and who gets a free swing on the way. No
movement is driven; the route is read and thrown away, which is the same
read-only posture as the beacon proposal and carries the same safety argument.

MazzleLib's `Server/Prober/` is the heavier tool — a reachability engine
(`Prober_Pathing`, `Prober_Jump_Planes`, `Prober_Free_Movement`) that answers
area questions rather than one route, with jump planes and free-movement zones.
Worth knowing it exists; not the first tool to reach for.

### 3. The radial menus can be described but not operated

*Measured, and the whole entry is measurement.* `ls.Radial.SelectedIndex` is −1
whenever the stick is centred, so a slot only exists while an analog stick is
held at a sustained angle — the one gesture that cannot be done deliberately
without sight of the wheel. The quick menu's slots carry no name of their own at
all. And there is no keyboard route behind it: in mouse-and-keyboard mode
nothing moves the Noesis focus — `Focus()` unbound, Tab dead, arrows unbound,
injected UI events inert. Only a pad moves focus.

Injection is already ruled out by measurement: `DeviceEventInjects` accepts the
append and the engine drains the queue, but focus does not move — an injected
device event carries no `InputValue`, and a radial needs one. `InjectKeyPress`
reaches the game but not Noesis.

The cheapest experiment needs no mod change at all: `Radials_c.xaml` binds the
control to four named input events — `UIRadialLeft`, `UIRadialRight`,
`UIRadialUp`, `UIRadialDown` — currently on the left stick. If the native
control steps its selection by one per event rather than integrating an angle,
then rebinding those four to the d-pad makes the wheel discretely steppable.
`Ext.ClientInput.GetInputManager().InputDefinitions` and
`InputScheme.InputBindings` settle whether it does; `a11y-menu.lua`'s
`M.inputEvents` was written for exactly this class of question.

If rebinding fails, the fallback is a parallel focus-navigable widget shipped as
the layer's own XAML — `ModType="Extend"` on the `ActionRadials` state, a grid
with `FocusUp/Down/Left/Right` copied from `CharacterPanel_c.xaml`, fed from Lua
so no game binding lives in the XAML. Larian's own CrossplayUI and MazzleLib
both prove the mechanism; nobody has shipped the controller half from an add-on,
and a modal state may refuse an add-on's widget focus. Those are the two things
to prove, in that order — and this half is architecture, so it stays a written
proposal until it is wanted.

### 4. The party portraits are focusable and say nothing

*Measured from the XAML; the reader addition is untested.* The d-pad already
walks the party — `CharacterCore` in `PreloadedPlayerPortraits_c.xaml` carries
`Focusable="True"` and the move-focus handlers. What it cannot do is say who it
landed on: the node holds an `EntityRef` and no text. That is the same shape as
the inventory grid's records, which the layer already solved by reading the
model behind the node — and here the model is better than a record, because an
`EntityHandle` goes straight into `Ext.Entity.Get`, which is already how the
character panel reads statuses. One screen added to a reader that already
exists; in a fight it is the fastest "how is everyone doing" there is.

## What this is not

- Not automation. Nothing here presses a button for the player, drives a
  movement, or picks a target. Support means the same information a sighted
  player takes from the screen, at the moment they would take it.
- Not a MazzleLib dependency. Items 1, 2 and 4 are extender-only. The Prober
  and the `Game_Data` tables are conveniences to evaluate against the costs in
  `mazzle-ecosystem.md`, under the same soft-detect rule proposed there.
- Not settled. The order above is a proposal — smallest first, each item
  shippable alone — and every "untested" marker is a session that has to be
  played before its item is believed.

## The proposed order, one line each

1. Say `health` before hit points in the two combat rows — smallest diff, ends
   the number collision.
2. Behind the details key on a combat row: route, cost, and who gets a free
   swing — extender-only, read-only.
3. The party portraits speak — one screen on an existing reader.
4. The radial rebinding experiment, then and only then the XAML question.
