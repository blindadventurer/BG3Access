# World navigation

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
| Ctrl+M | Spoken navigation settings and key rebinding |
| WASD or arrows | Move the exploration cursor continuously |
| Shift+WASD or Shift+arrows | Move the cursor by cells; default cell size is 5 feet |
| Q / E | Turn the navigation listener left / right |
| Shift+Q / Shift+E | Turn 45 degrees |
| Page Down / Page Up | Review next / previous object |
| Ctrl+Page Down / Ctrl+Page Up | Next / previous scanner category |
| Shift+Page Down / Shift+Page Up | Next / previous subcategory |
| Home or slash | Move exploration cursor to the review target |
| K or keypad 5 / Shift+K | Read cursor / character position |
| I / Enter / Backspace | Act on review target / act at cursor / move to cursor |
| C | Recenter cursor on the controlled character |
| Z / X / Shift+X | Current location / review description / cursor location |
| Period / comma / N | Review enemies / allies / neutral characters |
| M / B / V / L | Review interactables / points of interest / exits / unexplored boundaries |
| Shift plus a review shortcut | Review the previous entry in that group |
| Ctrl+comma / Ctrl+period | Browse the next walkable surface above / below |
| Semicolon | Ping the review target's route |
| Ctrl+O | Cycle continuous cursor, cell cursor and overlay off |
| Ctrl+F1 / Ctrl+F2 | Cycle wall tones / sonar: off, while moving, continuous |
| Shift+F1 / Shift+F2, held | Play wall tones / sonar while held |
| Y / apostrophe | Request game examination of review / cursor target |

When the cell cursor is primary, Shift uses continuous movement instead. Cells
belong to this accessibility overlay; BG3 still uses free-form movement. A cell
can be browsed off walkable ground, but the movement command requires a known
walkable surface and a complete game path. Floor browsing works in either mode.

Settings use Up/Down to select, Left/Right to change, Space for help and Escape
to close. On a binding row, Enter starts capture; press the new chord or Escape
to cancel. Conflicting chords are rejected. Settings are saved in
`Script Extender/A11y/world-navigation.json`. Outside these settings, Space keeps
BG3's existing action. Dialogue, context menus, text editing, UI graphs, controller
input and background windows release world input. Focus loss, reload, scene or
character changes and a 500 ms expired native lease discard pending commands.

The scanner uses the controlled character's server viewshed. A missing or stale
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

Terrain exploration remembers sight tiles for the current character and scene in
the current Lua session. It does not reconstruct all previously explored ground
from the save or combine remote party vision. Continuous browsing stops at a wall
or the boundary of known ground. Unexplored markers identify the last known point
along eight directions. Height remains part of surface sampling, object distance,
speech and route endpoint validation. A horizontal match on another floor is
never treated as a successful path. Spoken path length is geometric length;
remaining movement comes from the game's resource value. The controller applies
actual difficult-terrain, jump and action costs.

The copied WotR WAVs provide category sonar, route-result pings, compass feedback,
four directional wall loops and slope sounds. Sonar uses stereo pan, distance
attenuation and pitch for relative height. Wall distance controls volume; ascent
and descent use different loops and pitch. Turning changes this navigation audio
listener. BG3's ambient/audio listener stays game-controlled. These cues use a
native WinMM stereo mixer rather than WotR's Unity/OpenAL backend.

`WorldUI.status()` and the bootstrap report include cursor, selected identity,
scanner availability, sight readiness, known tile count and native audio status.
The client action adapter scopes a temporary picking target around the existing
game input controller's Interact/Examine callback. It does not use Osiris coordinate
movement or placement. Aiming a spell prevents the movement-only command.

Validation includes the native release build, the game's Lua dialect, visibility
and stale-reply checks, separate cursors, blocked/partial routes, overlapping
floors, settings, key ownership and decoding/mixing every copied WAV. These checks
do not prove game behavior. Live confirmation remains required for the actual
viewshed attachment, movement/interaction/examination callbacks, gameplay menu
transitions and heard audio in a multi-floor location. Nothing has been deployed
or the game started as part of this port.
