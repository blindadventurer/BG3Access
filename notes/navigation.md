# World navigation: the quest guide's walks, routes, places, doors, passages, jumps, the world layer

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

- 2026-11-30 night, path probes (server and client, read-only): ErrorCause 3 comes with found
  routes too, it is not a failure; ErrorCause 1 with 0 nodes is "no route". Lae'zel stands on a
  rock (heights 26.7 and 22.8 at her spot): every route to her failed, the ground under her
  routes (235 m, 116 nodes, 49 ms on the client). Along the straight line toward her, 4 m points
  route and 8-48 m points do not (rocks, a ravine): straight-line hops are a poor fallback.
  WorldHost.reach now tries the target, then every height under it, then rings of 1.5/3/5 m.
  Delete pushed live. The player's first Delete: route found (236 m), but the game refused the
  move order itself ("no executable action for target", ActAt's MoveTo task) for a point that
  far into unexplored ground. Now the order goes to the farthest point of the game's route it
  accepts (120/80/50/30/18/10 m of walking) and the walk goes on leg by leg from each leg's end;
  Shift+Delete stops (an order at the character's feet). Server Osi.CharacterMoveToPosition is
  NOT used out of combat: on a point it cannot reach it places the character there. Pushed live,
  not yet heard.
- 2026-11-30, second try: still nothing. The controller refused EVERY point, even 10 m away; no
  task got a non-negative priority (console: prepare ... preview=-1 running=-1, no candidate
  lines). Tav had never moved in this session; server says CanMove 1, no dialogue, no fight.
  Cause of the controller refusal unknown (as in the Avernus fight). Now, when the controller
  refuses, the server walks a leg of at most 40 m of the route with CharacterMoveToPosition,
  after routing to it again itself (complete route, ends within 1 m, at most 45 m walked), and
  logs any jump over 4 m per tick; Shift+Delete stops it with PurgeOsirisQueue (as the game's
  scripts do). Dry run: first leg 35.4 m, accepted. Not yet walked.
- 2026-11-30, third try, HEARD: Delete walked by the server leg (about 24 m in 7 s), Shift+Delete
  stopped it (PurgeOsirisQueue). No jump over 4 m logged. A companion quest with no target sent
  the guide to an unexplored place 31 m off: arrived (2 m), the companion 2 m behind (followers
  follow a server walk). I on a character still goes through the controller and worked (dialogue);
  the controller refuses only MoveTo (cause unknown). Closing the journal threw "visual child
  count of type BaseObject" in the graph walk: children() now reads nothing from such an object.
  Not yet seen: a whole multi-leg walk to the end.
- 2026-11-30, the walk to the first quest target: two server legs, then a dialogue on the way
  (the walk timed out 14 m short), then Delete again: arrived (2 m). A fight began during a leg:
  the character had 0 of 9 m on its first turn, and I on an enemy 1.6 m away said "too far"
  (the mod's route check refused before the game was asked). Fixed: a fight purges the leg on
  the server; the attack trusts the game's preview. The captive hangs in a cage whose weak bottom
  (S_CHA_CageBottom, Health 5, CanBeTargeted, no use action) the scanner left out and nothing
  could attack. Now fixed items with health that an attack can target are "objects, can be
  broken", aimed at like creatures; the server lets an attack strike such an object out of a
  fight (within 20 m) by Osi.UseSpell. Pushed live, not yet heard.
- 2026-12-12, the player's walks to unexplored places (log-019, Blighted Village area): grove
  arrived through a door; goblin camp: one 30 m hop, then silence with 267 m left; Zhentarim
  hideout: no route; hidden vault: walked toward a shut gate (gate winch beside it), stopped
  19 m short (not explained yet). Causes found: (1) a place's point took the first floor at a
  probe, the camp's was 41 m under the party, off every route (route-horizon ErrorCause 3,
  door search ErrorCause 1). Now every floor at a probe is tried (GetHeightsAt) and the one on
  the party's island (Nav.regionOf) wins, chosen again on another island. (2) a hop's end
  just ended the walk. Now the walk is asked again from there (route, door, jump or the next
  hop), HOP_CHAIN 20 hops while each gains HOP_GAIN 5 m, else "No route toward the target".
  Also: a cursor key (W A S D, arrows, Shift too) stops a walk the mod started, once per press,
  not in a fight; the pad's left stick now stops the world navigator's walks too (it only knew
  the old Nav's). Keys: Delete goes to the selected scanner item (quest guide), I acts on it
  (walking to it first), Enter acts at the cursor, Backspace walks to the cursor, Shift+Delete
  stops. Offline tests and `just install` only; not heard yet. The door search froze one tick
  1.4 s (interactReview) - open.
  - Heard the same evening (log-021): W stopped walks (stoppedByPlayer x2). The owlbear's nest
    was "arrived at" four times, the target flipping between two points 1.4 m apart, the place
    never counted: its point stood just past its edge. Now a place's point is only ground
    inside its outline and heights (else the plain ground at its probe), and arriving at it
    marks it stood in (host.placeVisited). Open: an I walk to the cave exit got "native task
    installed" and never moved (stopped after 4 s, 46 m left), Backspace to the same spot
    walked at once; a 44 m walk to unexplored space took 76 s and stopped 27 m short.
  - The player then found why: the nest is inside a cave (another island), entered by a "cave
    entrance" object beside where the walk stopped. The party's-island preference had taken
    the ground outside, so the row never led to the entrance. Reverted: the floor nearest the
    place's own height (inside it) is its point again, and a place on another island is led to
    its entrance as before. The goblin camp case is therefore open again (hops go on now).
    The player finds Home + Backspace walks more exactly than I: I on a marker (unexplored
    space, exit, place) is walk(item) with the marker's near, Backspace goes to the cursor's
    exact ground. The player chose: Delete on a marker (not a quest marker) now walks onto its
    own ground (groundNear, no near), as Backspace does; I is left as it was, so its
    interactions stay untouched. Offline only.
- 2026-12-12, built (tests pass, installed, not yet heard in play): (1) a failed route with
  ErrorCause 1 is asked once more with SearchHorizon 256000, the ground around the target too
  (`h.reach`, log `route-horizon`; GO Mods' measurement); (2) the unexplored places list
  (Unexplored > places; nameless unless the `placeNames` setting; interiors led to through
  their door; docs/world-navigation.md "Unexplored places"). To hear: a far quest target that
  said "no route" before, and the places list in act 1.
- 2026-12-12, the places list checked on the game's data (tests/nav-routes.lua): no place lacks a
  door chain except four story-only islands (Rivington jungle, the city's djinni lamp, the
  Nightsong's prison, the intermezzo), listed "no known way in". The door router is now one
  search for all goals (Nav.routesFrom, 50 times faster in the city), and regionOf no longer
  reads the previous level's portals right after a level change.
- 2026-12-12, built (tests pass, not yet heard): a shut door on the only way (GO Mods' idea):
  "route through a shut door, 20 m" instead of "no route", I walks up to it
  (docs/world-navigation.md "A shut door on the only way"). To hear: a target behind a locked
  door or a portcullis; read `route-door` in the log (CheckLockedDoors is a field of our
  extender's path request).
- 2026-12-12, built (not yet heard): routes off fire. The extender's player weighting dropped
  the surface cost it computed (upstream bug, also in Norbyte/bg3se); fixed in our fork
  (external/bg3se Ai.inl, not pushed), and out of a fight every route asks for it
  (docs/world-navigation.md "Routes off dangerous surfaces"). To hear: walk past a burning
  patch in calm; the log's lastPath shows weighted=true and the search time.
- 2026-12-12, built (not yet heard): jumps across gaps in the walk (GO Mods' idea, our code,
  lua/a11y-world-jumps.lua): with no route and no shut door, I walks to the edge of a gap the
  Jump can cross, puts the landing under the cursor, the player readies Ctrl+Z and Enter jumps
  (docs/world-navigation.md "Jumps across gaps"). To hear: the gap north of the Blighted Village
  windmill toward the Risen Road; read `route-jump` in the log (time and candidates).
- 2026-12-13, live route measurements (WLD_Main_A, open ground near (89, 12, 443); probes A11y/probe-routes.lua,
  probe-async2.lua): far routes of 115-246 m found in 5-34 ms at once; a failing one (ErrorCause 1, horizon
  256000 spent) costs 67-97 ms each, so the ~1.6 s freeze is the sum of the retries (long horizon, heights
  under, rings), not one search. IsBidirectionalSearch and the click's fall costs changed neither time nor
  route here. A request from the pool keeps the last user's fields (IsBidirectionalSearch true once, false
  the next; SearchHorizon2 5971 left over), and ErrorCause/DestinationReached are stale on success (3).
  Checkpoints carry the game's climb/drop bits (Flags & 2, & 4; MazzleLib Analyze.lua) on far routes.
  Ext.Level.BeginPathfinding(entity, target, callback) works: the game's own search, spread over frames
  (246 m: 7 frames, 215 ms; failing: 19 frames, 666 ms; longest frame 34 ms, no freeze), same 229 nodes.
  Fork caveat: PathfindingSystem::Update releases the path before the deferred callback runs (Level.inl),
  so the callback reads a freed pooled path (InUse=false, data intact so far). Not yet used by the mod.
- 2026-12-13, the guide's fallback: async does not help (25 searches at once took 492 frames, 16.5 s), so
  h.reach makes one wide search (CloseEnoughMax max(near, 6)) in place of heights and 25 rings; the rings
  run only when that search fails in under 10 ms (off the grid), within 0.3 s. Live: no-route targets
  0.21-0.24 s (were 2.1-2.7 s), far routes 10-40 ms. h.path sets IsBidirectionalSearch true,
  SearchHorizon2 0 and SearchHorizon 32000 on every pooled request. The fork's Level.inl now releases an
  async path after its callback (built, not installed: the mod does not use async).
- 2026-12-13, End (pad: View + left trigger), "how far is left" (howFar, the player's wish): the walk's
  target while walking (walkWatch.goal), else the scanner's selection; the route from the character, then
  direction and straight distance. The scanner measures from the cursor, which stays put during a walk
  (why it said 157 m all the way). Player's test: works (23 presses in the logs).
- 2026-12-13, F1-F4 felt seconds slow: the name is said in the frame ClientControl changes
  (probe-switch), but the world layer took the switch for a new place - h.scene is level/character,
  and a scene change dropped sight, every kept fact and route, the shroud cache, the unexplored
  search and its reach verdicts, the doors and story items; the 15 m jump check also compared two
  characters and wrote a false way back. Then the opening search's 29 routes (1.7 s, one route 25
  to 45 ms, never cut) ran again at ~30 ms nearly every frame. Live with probe-frame / probe-wrap
  (A11y/, Tick handlers timed through a wrapped Ext.Events.Tick:Subscribe, then `just push`):
  world-ui tick 100-600 ms of each second, frames of 150 ms. Now: h.level keys the level's caches
  (shroud, frontier, doors, story items), a switch on the same level forgets routes only
  (forgetFacts(nil,true)); the jump check needs the same character (lastPositionId); a background
  frame that runs over rests until the overrun, spread at WORK_BUDGET over 16 ms frames, is paid.
  Also seen: a11y-startup reader.tick ~146 ms a scan on the loading screen (only while loading;
  open). Heavy Rain in the background: 6 % CPU, 1 % GPU, not a cause. Not yet measured after.
- 2026-12-13, code review (high, 4052eaf..60526b0, 10 findings) fixed: XP lines merge only when
  every line of an amount names another member (two kills in one poll said as the game says them);
  "can level up" only for party members within 40 m (a camp companion holds PartyMember; none in
  this save to see live); reach verdicts and the unexplored search kept per character
  (h.reachableBy, h.frontierBy, h.frontierWho), given back on switching back; the background rest
  capped at 500 ms and cleared with no jobs; a dropped repeated caption gives its tooltip to the
  one kept; "Selected"/"Available" dropped only in gameplaySubPanel; the primary mark is always
  SheetPrimaryAbility (exception written into AGENTS.md); the playtest flush keeps its Tick id in
  _G.A11Y_PLAYTEST_TICK (two old copies from earlier reloads stay until the game restarts); the
  startup reader looks once a second at a screen already said. Probe after push: levels lists the
  four, all level 2.
- 2026-12-13, second review (high, 4 findings) fixed: "can level up" takes its members from the
  party's own view, me.PartyMember.Party.PartyView.Characters (live: the four portraits, in their
  order; one View for user 1; PartyComposition absent), the 40 m test only when that view is
  missing; whether a camp companion is left out of PartyView is still to see live with one in
  camp. A hot reload first saves the old journal's unsaved lines (_G.A11Y_PLAYTEST_FLUSH). After
  F1-F4 the previous character's unexplored openings are shown until the new one's search ends
  (h.frontierBorrowed). New combat test of h.levels.
- 2026-12-13, third review (high, 2 findings) fixed: a character's kept unexplored search is
  looked up whenever the kept one is not its own (F1, F2, F1 before the second search ended
  started a new search for the first and dropped the second's). A running search keeps its own
  character's verdict table, taken at its start, and goes on through a switch; a clear of the
  ways (door event, the layer acting, forgetFacts) bumps h.reachEpoch, which ends it, and now
  clears every character's verdicts (h.forgetReach). Harm out of a fight (h.party) takes the
  party from PartyView as h.levels does (shared partyMembers); live: both list the four.
- 2026-12-13, control review (high, 1 finding) fixed: forgetFacts (a dialogue's or a fight's
  end, a jump) clears only the verdicts; the characters' kept searches (h.frontierBy,
  h.frontierBorrowed) stay as the selected one's does, refreshed once stale, dropped on a level
  change in h.frontier. Four reviews today: 10, 4, 2, 1 findings.
- 2026-12-13, fifth review (high, 1 finding) fixed: a level change in h.context drops every
  character's kept search (h.frontierCache, h.frontierBy, h.frontierBorrowed); h.frontier saw the
  old level only through the selected one's search. Reviews today: 10, 4, 2, 1, 1 findings.
- 2026-12-13 GO Mods' passages checked live (docs/ideas-from-go-mods.md, "Checked live"): the game
  routes through a passage with `CanUsePortals` for 1-2 of 11 near Tav, our PortalData knows all
  11; the move order goes through a passage the game routes through (proven once after a cutscene
  spoiled the first two tries). Candidate feature: portals in h.path, and using the passage item
  for the rest.
- 2026-12-13 Passages in the mod's walks (docs/world-navigation.md, "Passages on the way"): h.path
  allows portals out of a fight; the walk uses passages the game does not route through
  (setting usePassages, on), reads their size conditions and locks. Found on the way: the server
  never wrote the level index's "#level" line, so the client discarded every index since
  2026-08-06, and the index kinds were English on the server; both fixed. Not yet heard: a
  passage crossed by the walk itself and the walk on from the far side.
- 2026-12-14 The walk jumps itself (setting autoJump, on; docs/world-navigation.md "Jumps across
  gaps"): heard north of the windmill, the jump and the walk on to the goal. Hops now fan out
  and go on after a stall; a cursor walk kept its first hop's end as its goal (fixed). The game's
  move order to an edge once wandered 90 s where the route was 24 m: a walk gone over twice its
  route now goes on in 15 m legs of the mod's own route (not yet heard). h.path starts at the
  entity's position, not at `from`.

## Route beacon (wish, 2026-12-16; not started)

Asked on Discord (toto0545, 2026-12-15): a continuous sound that leads to quest targets and
objects until the player reaches them. The player's decision: worth trying, but on the next
turn of the game's route, not on the target itself. A beacon at the target leads into walls and
off cliffs, and Delete already walks the whole route. The beacon is for walking yourself.

- Who it is for: mainly the pad's left stick walk. The keyboard has no direct walk: WASD moves
  the exploration cursor and the character walks to it, so a beacon there would only lead the
  cursor along a route that Delete already walks.
- What already exists: the game's route as points (h.path, starting at the entity's position),
  the route ping (Semicolon / R3), the navigation listener facing the compass when "Keep the
  camera facing north" is on (the default). Pushing the stick toward the sound then moves the
  character that way. Slides along walls are heard as wall tone bursts (docs/world-navigation.md).
- How it would work: one looping sound on the next route point the character has not reached;
  past the point (within about 1 m, or closer to the one after), the beacon moves on; off the
  route by more than a few metres, route again. Arrival is said once. Pitch or rhythm can
  speed up as the point gets closer.
- Risks to prove first: whether route points are sparse corners or dense grid steps (thin them
  to corners); jumps, ladders, climbs and shut doors on the route, where the stick cannot go on
  (stop the beacon and say what to do, or offer Delete for that leg); whether a looping sound
  holds on one world point (the footstep and fire banks play the game's sounds on objects; a
  loop on a point is untried); the stick walk is full pace or stuck, so overshooting a corner
  is likely, and the next corner should already be heard as one gets close.
- Cheapest proof: a dev command that routes to the selected target and prints the route points
  (count, spacing, jumps) at a few places in Act 1; then the beacon with a test sound, heard by
  the player on the pad in one short pass. Claude cannot walk the stick itself yet: the mod has
  no virtual pad (session check item 6).
- No spoilers: it leads only to what the quest guide or the scanner may name already.
