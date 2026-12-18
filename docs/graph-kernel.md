# Graph UI architecture and preparation

Decision: 2026-09-26. Use a Lua graph kernel and Lua screen recipes, supported by
native services in our Script Extender fork. This replaces the earlier all-C++
proposal. Native Prism speech remains the output path.

The first milestone is full keyboard access to the main menu and settings.
Gameplay accessibility remains part of the project: future inventory, dialogue,
targeting, and other adapters can use the same graph. Gameplay announcements that
do not represent navigation can use the speech service directly.

## Responsibilities

| Layer | Location | Responsibility |
| --- | --- | --- |
| Graph kernel | `lua/a11y-graph.lua` | IDs, builder, edges, groups, focus reconciliation, navigation operations, announcement composition |
| Navigator and screen manager | `lua/a11y-graph-nav.lua` | Active screen selection, semantic input handling, per-screen state, announcement timing, text normalization |
| Screen recipes | `lua/a11y-graph-host.lua` | Map game-owned labels, values, controls, and actions into graph nodes |
| BG3 host | `Ext.Graph` in the SE fork | Input interception, client update coordination, targeted UI reads, command invocation, object lifetimes |
| Speech | Existing C++ `Ext.Speech` service | Copy and queue speech, select Prism backend, interrupt, stop, and shut down |

The first host and navigator integration is implemented and builds. The first
DX11 test exposed missing control sounds and graph detachment on Video/Keyboard
tabs. The user confirmed sounds and tab navigation working on 2026-09-27; later
DX11 logs confirm scrolling beyond the initially realized rows and resolved Video
values. Keyboard identity corrections below pass a read-only live snapshot; full
keyboard navigation and activation still need a live test. The graph takes eligible main-menu/settings screens while
keyboard mode is active; on the controller layouts it follows the game instead (follow mode,
in "The controller twin in follow mode" and under "Save and load screens"). The retained gameplay readers serve explicitly supported
screens and world events; the generic UI fallback is removed. Full settings
coverage remains an unfinished milestone.

## Why this split

Both X4's Lua kernel and the C++ kernels in XCOM 2 and Stellaris separate graph
algorithms from engine integration. Native input and speech do not force the
kernel to be C++. Lua lets us iterate on navigation and screen recipes through
the existing development reload path.

XCOM 2's core includes additional table, flyout, role-navigation, and held-action
features. Those are useful reference implementations when a BG3 surface needs
them; adopting Lua does not make them impossible. We have not measured a graph
computation bottleneck. The existing BG3 reader's expensive property scans need
targeted reads and appropriate update timing regardless of core language.

X4's host is not portable wholesale: it accesses X4's Lua UI handlers and FFI.
BG3's UI is Noesis, exposed through SE. The kernel and its tests are the donor;
the host must follow BG3's actual threading and lifetime rules.

## Prepared files

- `lua/a11y-graph.lua`: standalone module returning the kernel table. No engine,
  input, file, speech, or global-registration dependencies.
- `tests/graph-kernel.lua`: X4's 95 conformance checks, loaded in an environment
  that exposes only the required Lua standard functions. Forbidden global reads
  or writes fail the suite even if an internal `pcall` catches the immediate error.
- `tests/native/CMakeLists.txt`: runs the suite with the same Lua dialect as SE.

Run `just test`. For a focused run after configuring and building the test host:

```powershell
ctest --test-dir build/native/tests -R '^graph-kernel$' --output-on-failure
```

Preparation checks on 2026-09-26: all 95 graph checks and the host-boundary check
passed under SE's Lua interpreter; all three suites in `just test` passed; and
`just pak` packaged 13 Lua modules. Scratch fault injections confirmed that a
failed conformance check returns a failing exit code and that an engine dependency
is detected even inside `pcall`. No game installation or live graph test was done.

The existing packaging scripts include flat `lua/*.lua` modules, so the kernel
needs no new staging rule. The bootstrap now loads `a11y-graph`, `a11y-graph-host`,
and `a11y-graph-nav` in that order, after the existing reader modules. The navigator
starts before the legacy reader and releases input on stop/reload. Installing this
Lua build requires the matching native runtime for graph support; without it,
native speech and the legacy readers continue to run.

## First host integration: 2026-09-26

The runtime adds `Ext.Graph.GetRoot`, `Read`, `Children`, `Activate`,
`SetControlValue`, `ScrollItemIntoView`, `FocusControl`, `SelectTab`, `IsAvailable`, `CanOwnInput`,
`SetInputContext`, `ResetInput`, `IsKeyboardMode`, and `PollInput`.
UI operations require SE's client update callback. They cannot be
called directly from an SDL key handler or an arbitrary console evaluation.

The SDL hook consults a native ownership table and queues key presses without
entering Lua. A 500 ms lease limits ownership if the client script stalls. The
queue holds 32 commands; overflow cancels the whole burst. Scope changes, Lua
initialization/destruction, game-state transitions, and focus loss invalidate
queued work. Captured key releases remain consumed after a normal context reset,
and held repeats cannot cross into a new context. Activation does not repeat.
Controller buttons and substantial axis movement release a keyboard screen's graph ownership;
a fresh navigation key permits the keyboard graph to reattach. The controller layout that
then comes up is followed, not owned (follow mode, below).

Native reads use SE's existing Noesis class cache and only requested properties.
Unlike broad `GetAllProperties`, these scans never ask for unsupported `TimeSpan`
fields. Dependency-property reads resolve evaluated binding, animated, and coerced
storage. Activation retains the control and calls its virtual `BaseButton::OnClick`.
The game handles toggle behavior, Click triggers, the original boxed command
parameter, and configured click sound. The adapter does not also execute the
command or write a checkbox value, which would duplicate game behavior.

Control changes use Noesis's `Destination_CurrentValue`, retaining bindings and
running the game's change events. Both keyboard and controller checkboxes now use
their virtual click path, including Checked/Unchecked callbacks where applicable.
Sliders and combo boxes use their own ValueChanged/SelectionChanged paths.

The screen adapter was derived from the installed game's `Game.pak`:
`Mods/MainUI/GUI/Pages/MainMenu*.xaml`, `*Options*.xaml`, and
`Public/Game/GUI/Library/OptionTemplates*.xaml`. Extracted files stay in ignored
`build/native/ui-reference`. Runtime labels and state come from the current UI.
No game assets are included in the source change.

### Initial keyboard model

| Key | Action |
| --- | --- |
| Up / Down | Move within the current group |
| Left / Right | Adjust the current slider/choice; otherwise follow graph edges |
| Shift + Left / Right | Use the slider's large step |
| Tab / Shift + Tab | Cycle groups and restore their remembered focus |
| Home / End | First / last entry in the group |
| Ctrl + Up / Down | Previous / next zone (region) inside the group, where a screen has zones |
| Right / Left on a tree header | Expand / collapse it through the screen's own control; on an expanded header Right enters its first child |
| Left on a tree child | Go to its header |
| Enter / keypad Enter | Activate the current button or checkbox |
| Escape | Invoke the screen's actual close command when one is available |
| Space | Open the focused entry's tooltip reader |

Ctrl/Alt/system shortcuts and ordinary text keys pass through, except Ctrl+F1, which
names the keys the graph takes on the focused entry (Enter where it activates, Backspace where
it has a right click, Left and Right where it adjusts, Space for the tooltip, Ctrl+Up/Down
where it has zones, Tab where the screen has more than one stop, Escape where it has a close
command; the arrows are left out, moving is the same everywhere), and Ctrl+Up/Down
while focus is in a stop with zones: entries carry `region`, the navigator calls
`setRegion` while building and `Graph:moveRegion` on the chord, and announces the
zone's `regionTitles` name when focus crosses into it. The navigator publishes those
two keys through `SetInputContext`'s optional third argument (the keys owned with
Ctrl held); `PollInput` returns Ctrl as a fourth value. Any other Ctrl chord, and
any chord with Alt or the system key, still reaches BG3. Focused text fields
and the actual key-binding capture overlay yield all graph ownership. The
keybindings page itself remains accessible, with a graph node for each binding
button. Unrecognized interactive
overlays also release it. The legacy reader's queued navigation/speech and focus
suppression are reset at the handover. `Mods.BG3Access.A11yBoot.graphStatus()`
reports the attached screen, focused graph ID, and latest adapter error.

### Tooltip pages

`a11y-tooltips.lua` supplies game-independent pages, lines with attached references,
and a graph reader. The interaction follows RTAccess's `TooltipPage`, `TooltipRef`,
`TooltipChooser`, and `TooltipScreen`: Space opens the first paragraph, Up/Down and
Home/End review the page, and Space or Enter follows references on the current line.
One reference opens directly; several open a chooser. Escape returns one level,
restoring the originating line, and then the original game control. Unattached
references remain at the end. Ordinary reading adds no spoken link suffix. There
are no F1 or Shift+Space actions.

Reader pages own navigation without invoking controls beneath them. Every push/pop
retires queued input from the previous scope. A changed game screen, modal, editing
capture, controller handoff, or focus loss discards the reader. Empty content says
"No tooltip" without opening a page. A 32-page limit bounds cyclic references.

`a11y-tooltip-source.lua` reads evaluated text and inline references through the
existing native host. It takes a complete TextBlock once and separately mines its
inlines; it skips hidden branches and overlapping tree paths. References contain
checked paths, object identities, and term identities, with no retained Noesis
objects. Each follow resolves the current source again. Shared tooltip content is
rejected when it belongs to another inline.

The current graph adapter supplies settings descriptions and authored control
tooltips. Settings prefer `Preview`/`PreviewHolder` with the focused row's exact
DataContext. The fallback reads that setting's own localized Description and
conditionally displayed ComboItems descriptions. Unresolved formatter arguments
wait up to one second for the matching preview; moving focus cancels the request.
Disabled settings remain readable and never borrow a previous setting's preview.

The source can follow authored string tooltip content and rendered contextual
cards associated with the correct owner. Supported graph screens can request a
card through its reflected Inline/PlacementTarget and IsOpen properties, waiting
for the native layout before reading. Pinned gameplay tooltips remain unsupported.
Native tooltip materialization still needs live validation.

A row without a tooltip of its own reads the nearest one above it, as the pointer does.
The game often draws a line as a TextBlock inside the Border or StackPanel that carries the
tooltip (the character sheet's features and abilities), and the reader once said "No tooltip"
there. `Ext.Graph.Parent` gives one step up the visual tree for this; on an extender without
it the reader looks only down, as before. The climb stops below the screen's root. Where a
row is bound to an item's ContentPresenter, the tooltip is looked for inside it instead
(Examine_c's features).

On a controller screen the place of the focused cell in a grid comes from the grid, not from
the order of the rows. An `ls:LSGrid` stamps each cell with the attached `LSGrid.Row` and
`LSGrid.Column`; `Ext.Graph.ReadAttached(cell, grid, "Row")` reads them through the grid, since
`Read` finds only names of the element's own class. The order of the grid's visual children is
no guide: the focused cell is drawn on top and so listed last, and every cell of a bag was once
said to be the last. The host gives the focused row one place, its number in reading order and
the number of cells, with its row and column where the grid has two rows and two columns or
more. The graph says it in one part: "row 2, column 3" where there are both, else "10 of 41".
On an extender without `ReadAttached` the graph counts the rows itself, as before.

Glossary terms (`<LSTag Tooltip="Advantage">`) are read without the popup.
`tools/build-glossary-index.ps1` turns the `TagTooltip` triggers of
`Public/Game/GUI/Library/Tooltips.xaml` into `a11y-glossarydata.lua`: 63 terms, each a
title and body handle. `a11y-glossary.lua` resolves those through the game's
localization, and typed `Spell`, `Status` and `Passive` links through the stats entry's
DisplayName and Description; a typed description with unfilled `[1]` arguments is not
offered. Live stat terms (ArmourClass, abilities, skills) and `ActionResource` stay on
the game's own card. The host sets `Tooltips.links`, so raw descriptions (combat
actions, inventory and loot items) gain links from their markup, and the Noesis source
marks a rendered `TagTooltip` inline as a glossary link. Glossary pages link onward
through their own markup. Spoken results still need in-game validation.
Tests simulate recursive references, choice visibility, stale owners, delayed
content, context changes, and input isolation; they do not prove in-game tooltip
behavior. No native ABI changes are required by this implementation.

### Checks and remaining work

`just test` passes eight suites: speech service, speech Lua adapter, graph kernel,
native input, graph UI, tooltips, startup reader, and gameplay reader. The tooltip
suite has 32 checks; the UI suite has 116 checks using simulated Noesis
objects: menu/settings entry and return, a checkbox, sliders, choices, group
navigation, rebuilt roots, disabled controls, transient read failures, modal and
editing handoff, controller handoff, stale activation, unnamed tab roots,
keybinding capture/resumption, tab focus restoration, missing mappings, background
window behavior, virtualized collections, recycled controls, rendered binding
labels, duplicate translated command names, identity across language changes,
deferred focus cancellation, and diagnostic traces. These simulations do
not validate Noesis's runtime ABI or the actual game handler results. The x64 SE
Game Release build passed with zero errors and one reported warning.

The first live gate is the main-menu -> settings -> checkbox -> close -> restored
menu-focus flow, with Russian speech and keyboard input. Then verify native value
conversion, callback threading, screen lifetime, scrolling, and performance.

Full graph ownership for confirmation dialogs, key-binding capture, text editing,
held reset actions, and every settings page is not complete. Those surfaces still
need dedicated handling. Full Keyboard navigation and activation need live validation.
Controller hold-to-reset is not converted to a tap. Sounds and tab navigation are
confirmed in DX11, as is scrolling beyond the initially realized rows. Vulkan remains unverified.

### Corrections after the first DX11 test

The user reported missing hover/click sounds and loss of graph navigation after
opening Video or Keyboard; the game remained responsive and Escape returned to
the menu. Runtime file logging was disabled during that run. The saved widget
record contains video options under `nil`, matching the unnamed root in
`VideoOptions.xaml`.

- Screen identity now prefers `ContextName`, falling back to `Name`. Video,
  Audio, and Keyboard XAML roots omit `x:Name`.
- `InputBindingVisible` releases graph ownership only while the real binding
  capture overlay is visible. Closing it restores the same binding slot.
- Tab activation carries graph focus into the new/rebuilt tab. Controller
  header selection explicitly invokes the game's `CustomEvent` once: the actual
  XAML runs that command from Prev/Next Click triggers, not SelectionChanged.
- `FocusControl` selects the settings row, requests `BringIntoView`, and calls
  Noesis keyboard focus. It then dispatches the authored hover event on the row
  template or button. The previous target's MouseLeave is resolved from the
  current snapshot; native code retains references only during the operation.
  This does not warp the OS cursor or force read-only mouse-over flags.
- Buttons and checkboxes use their virtual native click routine. No generic
  substitute sound IDs are hard-coded.
- Native mapping availability and window focus are checked before attaching.
  Background ticks cannot repeatedly reattach, focus controls, or announce.
- `[graph]` traces record attachment, detachment reason, focus, and action
  dispatch results. A dispatch result does not prove the resulting UI state.

The installed `ScriptExtenderSettings.json` enables `LogRuntime`, `EnableLogging`,
`LogCompile`, `LogFailedCompile`, and `EnablePerfMessages`, with `ClearOnReset=false`.
Logs are written under `%LOCALAPPDATA%/Larian Studios/Baldur's Gate 3/Script Extender Logs`
starting with the next launch. The installer preserves these settings.

Native reverse-engineering evidence (game 4.1.1.7398727, Ghidra analysis):

| Routine | DX11 address | Vulkan address |
| --- | --- | --- |
| UIElement::Focus(bool) | `1445de3f0` | `1445f6ad0` |
| UIElement::RaiseEvent | `1445df560` | `1445f7c40` |
| FrameworkElement::BringIntoView | `1445acb60` | `1445c5240` |
| MouseEventArgs constructor | `1446462e0` | `14465e9c0` |
| LSButton::OnClick | `142125710` | `142125c00` |

The four function patterns each matched exactly once in each analyzed executable.
They are registered through SE's binary mappings; runtime code uses no absolute
addresses. MSVC compiled the SDK's virtual OnClick member pointer to slot `0x478`;
both LSButton vtables were checked against their click routines. The DX11 call
chain raises Click, invokes the command, then plays SoundID/OverwriteClickSound.
These are static ABI checks, not confirmation of live audio, threading, scrolling,
or Vulkan behavior. The rebuilt SE passed compilation with zero errors and one
reported warning.

### Menu activation regression (2026-09-27)

The next DX11 run reached and focused menu buttons but Settings and Quit returned
`dispatched=false`. The native activation guard used the SDK C++ class name
`BaseButton`; BG3 registers that class as `ButtonBase`, so valid buttons were
rejected before their click routine ran. Ghidra confirms the `ButtonBase`
registration in DX11 at `144682ec0` and Vulkan at `14469b5a0`. The guard now checks
the reflected name and logs the control type and specific rejection reason.
The Lua simulations do not exercise this native reflection check. The following
DX11 test confirmed Settings activation, sounds, and tab navigation.

### Virtualized settings and binding labels (2026-09-27)

A read-only live capture found 97 Keyboard options but just 15 realized row
controls. `Options` in the page model holds the whole collection; the list uses a
`VirtualizingStackPanel`. Building from the visual tree therefore omitted rows.
The adapter now enumerates the model collection in game order, retaining semantic
IDs as controls are created or recycled. Native `ScrollItemIntoView(list, model)`
uses the same routine as Noesis `ListBox::ScrollIntoView`; then Lua resolves the
new controls on subsequent updates. Focus waits for realization with a bounded
timeout, and screen changes cancel it. The runtime keeps virtualization enabled
and preserves the option styles' rules for intentionally collapsed settings.

The live row enum is `KeyBinding`, unlike the XAML trigger spelling `Keybinding`.
BindingString also exposes a shared `ResStr_3455818087` handle for different keys;
its per-binding arguments are lost by the existing generic property reader.
The adapter matches binding objects from each row's `Bindings` collection to
their buttons, and reads the rendered TextBlock text. The capture contained `O`,
`S`, `W`, `Стрелка вниз`, and `Стрелка вверх`; blank slots say localized "unbound".
Unrealized rows wait for actual labels instead of announcing localization handles.

`ItemsControl::BringItemIntoView` was traced from the ListBox public wrapper at
DX11 `14463ef30` to `144626b10`; Vulkan's equivalent is `14463f1f0`. The mapping
pattern matches exactly once in each binary, and both bodies generate a missing
container through VirtualizingPanel before bringing it into view. The subsequent
DX11 run reached Game options 17 through 24 after realization. Vulkan execution
and full Keyboard scrolling still need in-game validation. Attachment
traces now include the full model count and realized row count. Row discovery no
longer reads inherited DataContext from every text/decoration, avoiding the
observed repeated LocaString conversion warnings during snapshots.

### Display values and speech logging (2026-09-27)

The user reported resolution spoken as `ResStr` followed by numbers. ComboBox
values previously came from `SelectedItem.Name`, exposing a dynamic localization
handle. The adapter now prefers the control's resolved `Text`, matching the XAML
binding, and filters unresolved `ResStr_`/`ls::` identifiers. Slider speech prefers
the visible `PART_ValueLabel.Text`, preserving the game's rounding, units, and
named scales. The numeric model value remains a fallback when no displayed label
is available; adjustment still uses the actual numeric control properties.

The shared `A11y.say` adapter now writes `[speech]` records into the enabled SE
runtime log: monotonic time, request number, interrupt flag, queue acceptance,
escaped utterance, and any submission error. This covers graph and legacy readers.
Acceptance means queued, not necessarily delivered or heard: a later interrupt can
replace speech. Earlier runtime logs have action/backend diagnostics but no full
utterance transcript. `[graph] value` records include the source field and selected
value when it is announced. A logging failure cannot suppress speech submission.
The next DX11 runtime log confirms resolution speech as `1920 x 1080` from
`control.Text`, plus resolved GPU, monitor, aspect ratio, refresh rate, and VSync
values. The user reported the remaining failure specifically on Keyboard.

### Duplicate Keyboard captions (2026-09-27)

The next run detached on Keyboard with `Duplicate setting identity:
option/KeyBinding/Камера назад`. Enumerating the complete model collection exposed
commands with identical translated captions in the normal camera and photo mode
sections. Rows 3 and 16 have different authored `Text` localization handles but
both translate to that caption. Several other camera captions also repeat.

Rows without `OptionType` now use the original `Text` identifier in their graph
key, retaining the translated string only as the spoken label. Pointer addresses
and realized positions are not persisted as identities. The duplicate identity
guard remains in place for actual conflicting authored IDs.

The regression fixture failed with the reported detachment before the fix. All
five suites now pass, including 92 UI checks: both equal-caption commands activate
their own controls, an offscreen duplicate realizes independently, and rebuilt
models plus changed translations preserve identity and remembered focus.
A separate read-only instance of the corrected adapter also scanned the running
DX11 Keyboard page: 97 model rows, 15 realized rows, 196 distinct graph entries,
and rendered `S` / `Стрелка вниз` values. This probe did not reload the mod, focus
controls, change bindings, or exercise navigation.

At the user's request, the client layer was then reloaded in the running game.
The first attempt found the remaining modules only in the package, unavailable to
`Ext.Require` during console reload. Staging all 15 loose modules and retrying
restored the layer; file hashes match the workspace. The runtime logs confirm
`GraphHost:loose`, Keyboard attachment with 196 entries / 97 options / 15 realized
rows, and the NVDA backend ready. Full Keyboard navigation and binding activation
still require user confirmation.

## Passive startup speech and gameplay reader scope (2026-09-27)

`lua/a11y-startup.lua` reads only the loading tips and splash prompt. It subscribes
to client updates and native speech, creates no graph nodes, and never claims
keys, changes focus, clicks, or dismisses the screen. LoadingScreen is named `root`
in XAML and identified by `ContextName="LoadingScreen"`. Its `LoadingHints` list
uses `VisibileHintIndex` (the game's spelling). The reader matches the selected
`LoadingHints[index + 1]` data object to the rendered TextBlock's `DataContext`.
The original Tag comparison was replaced after live testing (see below).
Read rendered text to retain translated substitutions, ignore
progress/debug text, and avoid reading both hints during a crossfade. Short
settling and duplicate suppression avoid repeated or partially assembled speech.

`SplashScreen.xaml` supplies the localized prompt in `splashContent`. Keyboard
mode binds `AnyKey`; mouse-down also closes it. Controller mode uses `UIAccept`.
Each path runs `CloseSplashAnim`, plays `UI_HUD_MainMenu_CloseSpashScreen`, and
invokes `CustomEvent("OpenMainMenu")` when the animation completes. The game's
`SkipSplashScreen` option bypasses the prompt. The graph yields to both startup
widgets, including when MainMenu already exists underneath.

The retained Pad module now allows automatic reading and review keys only for
its explicit gameplay/model screens or the recognized world HUD. It no longer
uses arbitrary text counts or focus to select an unknown screen. Unsupported UI
is silent and keeps its keys; it also blocks queued world actions behind it.
Dialogue, inventory, combat and navigation handlers remain. Stick cancellation
of an already ordered walk still works with an unsupported overlay open. The
automatic controller-device forcing and broad keyboard suppression are removed.
Shared speech markup cleanup now lives in A11y rather than depending on Pad.

Offline checks cover selected tips, crossfades, prompt changes, no native actions
or input capture, cancellation on screen exit, graph startup handoff, silent
unknown UI, and retained gameplay dispatch. These initial checks were offline;
the startup follow-up below records live evidence. Retained gameplay transitions
still need user testing.

## Startup tip and Main Menu verification (2026-09-28)

A captured DX11 launch showed the Russian loading tip about moving objects at
52 percent, while the old reader produced no tip speech. The new diagnostic
reported `selected=1 visibleTags=1624340840 matchingText=0`. SE's boxed numeric
conversion returns an address-derived value for this Tag. The startup reader now
uses the selected collection item's identity; it still reads only a visible
TextBlock's rendered text, ignores outgoing hints, and waits on missing or
invalid selection data. The native DLL is unchanged. Skip reasons are logged
only when they change.

After installing that correction, `Extender Runtime 2026-09-28 13-34-15.log`
recorded an accepted speech request for the Russian Detect Thoughts tip and
`[startup] screen=LoadingScreen hint=1`. The 16:34:20 window capture shows the
same text at 93 percent. Earlier capture frames contain the outgoing tip;
selection follows the new tip's data object during the transition. The user
confirmed hearing this tip through NVDA on that launch.

MainMenu.xaml reveals primary buttons 100 ms apart. The account panel was
previously the only visible action at attachment, so stable focus stayed on it
while the main buttons appeared. The adapter now requires a primary menu action,
and the navigator waits for the entry set to stay unchanged for 250 ms before
initial attachment. It chooses the first enabled main action on a fresh visit
and preserves remembered focus on returns. This does not delay already active
menu updates or settings navigation.

The menu has three Tab stops: main actions, account, and information. The account
button precedes its explanatory text; the signed-in variant retains the rendered
account state and username. Visible footer text becomes read-only graph entries.
Visible mod-warning icons add their authored localized meaning to the relevant
action. Space on Continue reads the visible CurrentGameInfo preview, including
protagonist, difficulty, location, and play time; hidden previews stay silent.

The live signed-out menu audit found seven main actions, the Larian account
button, LogInTxt, CreateAccountTxt, LegalLine, and VersionString. UserFeedback was
empty. These correspond to the adapter's twelve entries. The legal text includes
SE's appended runtime version. The live log confirmed initial focus and speech
on NewGameButton (`Новая игра, 1 из 7`), without the former count-update burst on
the account button. Signed-in, no-save/save, warning, and preview variations are
covered according to authored UI visibility; save preview and signed-in account
content have offline coverage rather than a live test in this session.

All eight test suites pass, including 136 graph host/navigation checks and 24
startup-reader checks. The Lua package builds, and the four changed Lua modules
were copied with matching hashes to both loose installation locations while the
game was closed. No native rebuild was needed.

## Kernel and host contract

1. **Keep the kernel independent.** It receives graph declarations and host
   callbacks. It does not call `Ext`, own a keyboard hook, or speak. Its persistent
   state holds identity, focus order, remembered stops, and expanded groups.
2. **Use stable content identities.** A structural key identifies the logical
   control across rebuilds. An optional reference token can follow a domain object
   that moves. Raw Noesis pointers and expired Lua proxies must not become durable
   graph state or be captured in callbacks that outlive their UI objects.
3. **Treat UI snapshots as temporary.** Read specific, verified properties. Resolve
   actions against the current screen and current control, with validity checks.
   The host decides when a render is current; the kernel cannot infer that a game
   handler left the UI unchanged. Avoid repeated full-tree property enumeration.
4. **Separate input capture from UI work.** SE currently dispatches cancellable
   input from the SDL thread. The native host must decide immediate consumption
   from a published ownership policy and deliver navigation commands to a verified
   UI-safe execution context. Lua graph builds and game actions must not be placed
   in the SDL callback merely because `Ext.Events.KeyInput` permits a callback.
5. **Bound and invalidate queued input.** Commands belong to a screen/lifecycle
   generation. Screen changes, focus loss, reloads, and shutdown must release
   capture and discard obsolete commands. Track consumed key presses and releases
   consistently. Verify ordering at transitions before enabling keyboard ownership.
6. **Preserve editing and binding capture.** Text fields and key-rebinding dialogs
   need their own ownership policy. Ordinary editing keys must reach the game;
   multiline Enter remains a newline. The graph must not capture arbitrary keys
   intended for a new game binding.
7. **Invoke the real action.** Use the control's actual command/handler and its
   verified parameter. Check availability where supported and read back the visible
   result. A call returning without error does not establish successful activation.
   Do not try multiple action variants after one might have taken effect.
8. **Keep speech and localization centralized.** Use the game's localized text for
   game content. Install localized position/state hooks from the host and use the
   existing language modules for mod-owned words. Normalize and emit at one
   navigator boundary through `Ext.Speech`; the kernel only composes text.
9. **Migrate one screen at a time.** Suppress the legacy reader only for a screen
   the graph actually serves. Reset its announcement state at ownership changes.
   Failed discovery must not leave an invisible input grab or silently swallow a
   screen. Lua reload must invalidate native registrations and queued work.

Gameplay actions will use the appropriate existing client or server mechanism for
that operation. The UI graph remains on the client; it must not bypass game rules
or expose information unavailable to the player.

## First integration milestone

1. Map the keyboard/mouse main menu and settings UI: active roots, stable IDs,
   localized labels, enabled/selected state, focus write-back, command parameters,
   and the safe execution context. Recheck old experiment conclusions against the
   current build; the early claim that BG3 has no `ICommand` was later disproved.
2. Implement the minimal native input/host boundary and a Lua navigator. Confirm
   reload cleanup, screen transitions, and input release before claiming a screen.
3. Complete a vertical slice: enter the main menu, announce and activate Settings,
   change one setting through its real control, return, and restore menu focus.
4. Expand to every main-menu item and settings tab, toggle, slider, choice,
   scrollable group, key-binding editor, and apply/cancel/confirmation flow.
5. Validate keyboard-only behavior in game, speech in English/Russian, focus after
   UI rebuilds, rapid input, editing, and transitions. DX11 and Vulkan need their
   own live checks. A build, a package, or an offline test cannot prove these.

## New-game difficulty adapter: 2026-09-28

`lua/a11y-graph-new-game.lua` adds the keyboard `DMSettings` recipe from
`NewGameSettings.xaml`, the `DMSettingsMoreInfo` explanation, and ordinary
ordinary `MessageBox` confirmations, including the main-menu quit prompt. This is
the difficulty portion of the new-game flow. The initial character-creation
recipe and the remaining keyboard creation steps are described below.

The preset is an adjustable graph entry with its current game-localized title.
While it is focused, the graph passes Left/Right to BG3's original keyboard
handlers, including the difficulty buttons' `LSButtonPressed` path and sounds.
Snapshots announce the resulting value; the adapter does not also write the
selection or synthesize a sound. Tab cycles through difficulty, description, and
actions. The description is also available through Space. The description zone,
actions, and tooltip reader capture horizontal keys normally, and custom settings
retain their existing graph adjustment behavior. Focus does not pass a choice
container to the native settings-row selection helper. Start, Back, reset, more
information, and crossplay invoke the actual visible buttons. The Start button's
current game binding decides whether to open custom settings or begin a game.

Custom rows come from `CustomSettings`, retain their identities across native
container realization, and use the actual controls' enablement and slider steps.
Their combos bind `Options`/`SelectedValue`, unlike ordinary settings' combo
fields. Disabled choices remain readable; actions never write the game model
directly. Matching `SelectedItemDescription` panels supply the tooltip reader.

Preset and custom pages keep separate graph cursors. Recognized dialogs take
priority over the underlying menu; closing them restores the saved parent cursor.
Changed dialog text invalidates queued actions. Unknown interactive overlays,
text-entry dialogs, and loading/splash screens release graph ownership. Controller
difficulty uses different action names and display-only custom controls despite
sharing the same root name; this first recipe yielded on that layout, which is followed since
2026-12-03 ("Camp, rewards, trade, difficulty and the X menu on the controller").

Validation: `tests/graph-new-game.lua` exercises selection bounds, custom values,
disabled actions, realization, tooltip association, modal priority/restoration,
and stale confirmation rejection with staged UI objects. These checks do not prove
native callbacks, sound, speech, or the transition into character creation in a
running game. No native runtime change is required by this slice.

The first live deployment exposed a reflection distinction absent from the mock:
`PresetList.ItemsSource` returns a `BaseComponent` with `Count` but no Lua length
or numeric indexing. `DCDMSettings.Presets` exposes the same native collection as
SE's indexable `BaseCollection` (five entries in the capture). The adapter now
reads the authored model property; the regression fixture deliberately rejects
length/index operations on the `ItemsSource` wrapper.

Speech announces the difficulty label and current value when focus enters the
selector, without a redundant list role. Changes on the same focused entry
announce only the changed value or state. The navigator retains full focus
announcements when moving between entries and suppresses unchanged snapshots.
This also shortens toggle and other setting feedback without hiding their state.

## Initial character-creation adapter: 2026-09-28

`lua/a11y-graph-character.lua` maps the keyboard `CharacterCreation.xaml` main
section tabs, origin, race, subrace, class, subclass, deity, and background lists.
Tab moves between sections, choices, descriptions, and actions. Labels come from
rendered game text or the authored model's localized names; disabled choices
retain their game-provided reason. Visible buttons retain their native actions.

Browsing uses graph focus and hover without focusing a selectable ListBoxItem.
Enter sets the real control's `IsSelected` dependency property, retaining the
game's binding and selection handlers. Model collections supply virtualized
choices; scrolling realizes their controls before action-time re-resolution.
Bindings are rebuilt each inspection, and changing section invalidates queued
actions from the previous page. Ordinary confirmation dialogs take priority.

Visible spell, passive, and equipment subtabs are reachable through their real
ListBoxItems. Their descriptions and tooltip owners are readable. The September
29 extension below adds the remaining keyboard creation controls. The controller layout is
followed since 2-3 December ("The controller twin in follow mode").

The staged fixtures in `tests/graph-new-game.lua` check browsing versus selection,
disabled choices, visible descriptions, section transitions, stale actions,
realization, and dialog priority. All nine test suites pass. The actual Noesis
selection callbacks and character-creation speech still require in-game testing;
mock selection events and deployment hashes do not establish those behaviors.

Character descriptions now retain their TextBlock roots instead of flattening
them into strings. Space captures the current rendered document and inline links;
Enter or Space follows a link, and Escape returns. Visible tooltip owners in the
authored gameplay panels, subpanel, class details, and summary become description
entries, including ability/proficiency controls and spell/feature icons. Hidden
owners are excluded. Reading icons does not activate their surrounding buttons.
The existing action buttons retain their own tooltips, and disabled choices use
their actual tooltip when present, with the game-provided reason as fallback.

Tooltip requests resolve owners and paths again on every attempt. A closed card
is opened with its existing Noesis ownership/open properties; the reader waits up
to one second for rendered content, including nested requests. Navigation and
Escape cancel pending reads; leaving the reader closes still-associated popups
opened by the graph. Shared cards belonging to a different owner are never read
as the requested card. This uses existing reflection, without a new native ABI.

The nine suites pass with 140 new-game/character checks and 40 tooltip checks.
These include inline preservation, delayed cards, timeout/cancellation, stale
references, passive icon browsing, summary and feature tooltips, and nested tab
navigation. The September 28 live log confirms origin browsing, selecting Laezel,
reading origin descriptions, and returning from the origin introduction. Native
generation of every tooltip type remains unverified.

The summary now groups each ability's full game-localized name with its rendered
score. Initiative, health, and movement use the game's stat-name localization
handles and retain rendered signs and distance units. Proficiency lists become
one entry per authored list; Space preserves the individual tooltip links.
The character description stop suppresses navigation ordinals ("1 of 25") so
they do not compete with the actual stat values.
Separator-only text is excluded, including inside the document reader.

Button captions come from rendered text instead of unsupported LocaString
Content reads. MessageBox and crossplay checkbox states use their authored model
bindings instead of unsupported Nullable Bool properties. Each inspection caches
property reads and child enumeration locally, discarding that cache before any
action or subsequent inspection. No native UI objects survive in this cache
between ticks, and action-time re-resolution remains mandatory.

MessageBox priority no longer depends on difficulty or character creation being
present. After closing a modal, the parent must settle for 250 ms before speech
and input ownership resume; loading cancels that pending announcement. Dialog
titles do not repeat when the first focused line already contains the title.
The September 29 regression fixtures cover these corrections. BG3 was closed
during validation; corrected live speech and scan timings still need testing.

### Guardian selection

`a11y-graph-guardian.lua` handles the keyboard `Companion` step using the visible
`appearancePage`, `appearanceTabs`, and `appearancePanel` from CCLib_k.xaml.
Tab moves between sections, choices, description, and actions. Enter selects a
race, subrace, body type, head, hair, makeup, tattoo, or color through the native
control. Browsing ListBoxItems only scrolls and hovers; it does not select them.
Left/Right invoke the authored carousel arrow buttons or adjust a slider using
its native bounds, step, and binding. Space uses the shared tooltip reader.

Body-type state comes from `BodyTypeAndShape`; color-option and heterochromia
checkboxes use their model values, avoiding unsupported Nullable Bool reads.
Labels come from rendered game text, including sibling checkbox labels and
decorated section headings. Empty choice IDs fall through to other authored
identities or a bounded index; the ordered model identities also enter the
context so rebuilt or filtered lists reject queued actions from old choices.

Visible color-picker Confirm toggles establish a modal boundary inside the
character widget. Navigation is confined to the picker until Confirm or Escape
activates that same native toggle. Random appearance, previous/next random
character, Back, and Venture Forth retain their game-owned button handlers.
Disabled completion is rejected. Camera rotation/zoom and multiplayer invitation
controls remain on the game's native input path.

September 29 live inspection verified all seven tabs available for the current
drow guardian: race, subrace, general, body art, eyes, makeup, and hair. Skin, eye,
hair, highlight, and gray-hair pickers opened and closed through real controls,
returning to Race after inspection. Localized labels, selected body type, and
current appearance values were captured. The inspection did not select new
appearance values, randomize, or activate Venture Forth. Those actions have
fixture coverage; user keyboard/speech confirmation and race-specific extra
tabs remain live-test work. The Lua adapter was deployed and hot-reloaded.

### Remaining keyboard creation steps: September 29

`a11y-graph-abilities.lua` maps point-buy rows to their real Increase/Decrease
buttons, including native bounds and sounds. Remaining points are a separate
readable entry. Bonus columns use their authored Select/DeselectAbilityBonus
buttons and boxed MultiBinding parameters. Reset and Recommended retain their
native commands and enabled state. Description rows omit position counts.

The skills overlay is a separate graph context and modal boundary. Race, class,
and expertise columns expose visible checkboxes and their selected/allowed
counters. All skill labels, roll bonuses, and grant sources remain readable in
the description zone, including granted skills whose checkbox is hidden.
Space opens the corresponding skill label's tooltip; Escape invokes the native
Confirm toggle. Old parent actions cannot execute behind the popup.

Spell/cantrip selection and preparation use the actual Select/Deselect buttons.
Passive and equipment rows use their authored ContentControl interaction
handlers. `Ext.Graph.ClickControl` raises typed MouseLeftButtonDown/Up events
for non-button controls, retaining the game's command parameters and sounds;
it rejects disabled/detached controls and ButtonBase objects. ButtonBase still
uses `Activate` and its virtual OnClick. Lua re-resolves controls and model
enabled state before every action. Selector model identity enters the context
so a rebuilt page rejects stale actions even when labels remain the same.

The appearance adapter is shared by player and guardian. It also maps identity,
voice preview, genitals, draconic scales, and their real toggle/color controls.
`Graph.Read` now handles ToggleButton.IsChecked's Nullable<bool> storage for
the appearance-only toggle whose state has no model binding. UI-local visible
panels identify Appearance and Naming because CharacterCreationStep can remain
Origin while either is open.

`a11y-graph-character-completion.lua` exposes the native name field, name
validity, Continue/Back, and the ready/waiting page with CancelReady. While the
name field has graph focus, only Tab and Escape are captured; typing, Space,
cursor movement, selection, clipboard shortcuts and Enter stay with the game.
Tab leaves editing. Completion always requires explicit activation of the
game's enabled button. Standard confirmation popups keep their existing modal
priority. Loading then releases graph ownership to the passive loading reader.

Validation: the native runtime builds and all nine offline suites pass, including
174 new-game/character checks. Fixtures cover native action routing, disabled
limits, tooltip ownership, stale contexts, popup boundaries, native name keys,
and the ready-stage back action. The game was closed during this extension;
in-game speech, sounds, selection effects, race/class variants, and the complete
transition into gameplay still require live testing. Camera rotation/zoom and
multiplayer invitations remain on the game's native input path.

September 30 crash correction: the first live New Game load produced an access
violation in `Graph.Read` while the appearance adapter read
`displayGenitalsToggle.IsChecked`. The extender dump's Lua stack and matching
native symbols identified the new Nullable<bool> branch dereferencing address
`0x1`. Noesis stores this small value inline in its ValueStorage slot (that
value means present and unchecked), including complex values' selected storage
slots. `GraphValue.h` now copies the slot bytes into the SDK Nullable<bool>
instead of treating those bytes as a pointer. The native `graph-value` regression
suite covers the captured crash value, indeterminate state, and both SDK boolean
states. All ten offline suites pass; a new live launch is still required.

### The controller twin in follow mode (2026-12-02)

`CharacterCreation_c` shares the keyboard page's ContextName and `DCCharacterCreation`,
so for months the only thing that kept the keyboard recipe off it was the host's
`IsKeyboardMode` gate; the adapter's own guard compared `widget.name`, which is the
ContextName on both, and could never fire. Its test passed only because the fixture
had no ContextName. The fixture now carries the real one, and the adapter tells the
twins apart by the root's `x:Name`, as the saves adapter does.

The controller screen is not the keyboard page with other names. Its pages are
Visibility flips (`gamePlayPage`, `namingPage`, `daisyPage`, `readyInfoPage`), and
`CharacterCreationStep` is set only on the way into appearance, naming and the guardian,
never back, so the step goes stale and is not used at all: the visible page decides.
Appearance is a tab, the skills are three tabs of their own (`raceSkillsTab`,
`skillsTab`, `expertiseTab`), the subtabs sit inline in the tab bar, and a disabled
tab collapses to nothing, so the bumpers never reach it and it is not offered. Most of
all, every carousel commits its press: d-pad right on the race carousel is the next
race on the model, not a hover. There is nothing to browse without choosing.

So the adapter declares `CharacterCreation_c` in its `CONTROLLER` set (with the level-up,
respec and appearance twins since) and reads the
screen in follow mode, keeping its recipe beside the keyboard one rather than in a new
module (whether level-up and respec should later share it is a question for the
maintainer). The tab the bumpers turned is the page title, "Race, 2 of 6", with
points or skills chosen of allowed on the tabs that have them and "a choice is needed"
from the same model conditions the game colours the tab by. Under it are rows, one per
place the game's focus can land: the authored `base` of each CCLib_c carousel, list
button and toggle, and the spell icons. A carousel says its tab's name or its own
title, the committed value and its place ("Elf, 1 of 3"); a locked origin says the
game's reason. The ability tab's rows say the score and the points still to spend,
skills their bonus and "granted" when the background already gives them, spells which
group they are in and whether the class may take them. The appearance tab and the
guardian page share one recipe in the guardian adapter: rows keyed by their list's
`Tag` or `x:Name`, sliders read from their record as a percent (the bar is a picture),
the sub-headers spoken as the focus crosses them, and the icon grid behind A said by
item name. Captioned buttons anywhere on the page are its prompts, each with the pad
button that raises it, "hold" for Venture Forth.

Staying on a row, the navigator says only what changed, which is what a carousel needs:
each committed value is heard as it commits. A held repeat button speaks every value,
each interrupting the last, so the final one is what stays. A d-pad press the game
answers without moving its focus (a list of one, an end it does not wrap past; it still
plays its click) says the element again. The press is counted where every pad event
arrives (`a11y-pad.lua`, `GraphHost.padNavPress`) and weighed on the frame after the
one that saw it, so a focus the game moves a frame late is a move, said once. The
world's target cycle follows the same rule (`docs/combat.md`). The naming and ready pages
hold no focus until A, so each is said whole when it opens: the name or "empty", that
it is typed with the keyboard, its validity, and the prompts. The game has no
on-screen keyboard on PC; a sighted pad player types the name too, and the first key
brings up the keyboard page, where the recipe above takes over.

`tests/graph-follow-character.lua` builds the controller tree from the real XAML names
and checks every page with no key taken and nothing driven. What has not been heard:
where `FocusedElement` really lands on each row (the base, or something inside it),
whether `ItemsSource.Count` is readable for the appearance carousels' "n of m", whether
a repeat button commits once per press or several times, the summary sheet once it
and takes the focus. The prompts' pad buttons come from the host's `EVENT_BUTTON`, taken from
the game's default controller bindings (`controller_1.json`): `UICreate` is X, `UISort` the
left stick press, `UIShowInfo` the right stick press.

### Level-up, respec and the appearance page on the pad (2026-12-03)

The question about level-up and respec above answered itself once their controller pages
were read: they are the same CCLib_c parts in a different shell, so the adapter claims
them too and reads them with creation's controller recipe. `CharacterLevelUp_c` has no
`gamePlayPage`; its page is the `levelUp` grid. `CharacterRespec_c` (Withers) has a
`gamePlayPage` like creation's. `CharacterFullRespec_c` is the `fullRespec` grid with the
subclass and spell-preparation tabs only. `CharacterChangeAppearance_c` (a hireling's
look) is creation's appearance panel and two prompts, read as the guardian page is and
titled with the game's "Appearance". Each keys its pages under its keyboard screen
(`CharacterLevelUp/...`, `CharacterRespec/...`), so a step is the same place on both
devices.

What differs is the tab bar. Creation's controller tabs carry their names
(`gameplayTabTemplate2`); these pages use `gameplayTabTemplate`, a dot per step and not a
word anywhere, and their selector subtabs are dots too. A dot is named by its Tag, from
the game's handles where it has one (Feat, Draconic Bloodline, Name) and from ours where it
has none (New level, Spell replacement), and a selector's dot by the selector's own
`Title`. The strip is a sequence driven by `SubListBoxBehavior`: Y on Continue goes on and
B goes back, both the game's.

Three prompts draw their caption in their template instead of their Tag: Continue
(`nextButtonTemplate`) and respec's Confirm (`confirmButtonTemplate`), each read from its
`text` TextBlock. Accept on the last level-up step, Exit (`CancelLevelUpButton`) and the
appearance page's Confirm and Exit are held, which their unreadable Content alone says, so
they are listed by name; respec's Confirm shares the appearance page's x:Name and is
pressed, so the held one is named with its page. The spell-replacement step's two icons,
`outSpell` and `inSpell`, are rows named by the heading above each and valued by the spell
the model holds there. Respec's last step holds no focus and shows the name over the
character, so the name joins the step's title. A finished level-up adds the keyboard's
"every choice is made" row.

`CharacterFullRespec_c` keeps a ContextName of its own, which the keyboard page's generic
panel answers to; the host ranks it and routes it to the character adapter when the
character adapter claims it, and the keyboard page stays the panel's. The legacy reader's
level-up pass gave up these four twins the same day (its screen titles, level-up and
budget watchers and the record reader); the keyboard `CharacterLevelUp` stayed in its
lists for the layout switch that leaves `IsKeyboardMode` behind, until that switch was
heard on 2026-12-03 and the graph took it (the follow-mode paragraphs under "Save and load
screens", below). `CharacterAssign_c` is
not followed: the keyboard graph does not read `CharacterAssign` either, and it is the
multiplayer screen that hands characters to players.

`tests/graph-follow-character.lua` builds all four from the XAML names. Not yet heard: the
level-up's opening, where the intro banner fades and the tab bar and prompts start at
opacity 0 until their storyboard runs; whether a selector's `Title` reads as a word; where
the focus lands on the replacement icons and in their choose panels; and the feat and
ability editors on the level-up, which reuse creation's rows unchanged.

Heard on 2026-12-03: the list of what the new level gives (`animatedLevelUpItems`: the hit
points, the class's new features) is a ListBox, so its items were read as a carousel and
each borrowed the heading above the list, three in a row saying "You gain the following:".
They are read-only rows now, each with its own text.

### Escape menu: September 30

The keyboard `GameMenu` uses the menu adapter with initial focus on Resume.
Arrows browse the real buttons; Enter invokes their native handlers and sounds.
Escape invokes `CloseGameMenu` through Resume. The eight main actions are
separate from the multiplayer slots and version-information Tab zones.
Repeated icon-only invite buttons use the authored localized tooltip label and
distinct identities. Save/Load explanations are available on Space only while
those controls are disabled, matching their ToolTipService condition.

Settings, difficulty, and confirmation dialogs take priority over a still-visible
GameMenu; old menu actions cannot execute behind them. Save/load browsers and
multiplayer-management screens are separate surfaces, not made accessible by
this menu recipe. The existing unsupported-overlay rule still yields to them.

The live read-only capture found all eight menu buttons and three invite slots.
Offline coverage checks default focus, disabled actions/tooltips, duplicate
slots, native Resume, and nested-screen priority (186 new-game/character/menu
checks). After Lua deployment and hot reload, the live console recorded Russian
menu labels, opening/closing Options, restoration of the Options menu entry, and
Resume dispatch followed by graph detachment. Heard output and the other actions
remain unconfirmed; save, quit, and invitations were not activated by diagnostics.

## Donor and permitted differences

Source: `E:/Games/modding/X4Foundations`, commit
`0b64330ba6206b502e25e67acdbcb05b3c696b5e`, inspected on 2026-09-26.
The two donor files had no reported Git modifications at import.

| Donor file | SHA-256 at import |
| --- | --- |
| `src/x4access/ui/graph/kernel.lua` | `CB8B2CD3ABFC15E6A7E6B7576B29C6D22E1B4A3514118B17B5BE3373BDD8D66B` |
| `tests/lua/test_graph.lua` | `58E233F5EB7638F86F85A9DA7A47B4974BFC022F60090674853B324C5A67DE97` |

The X4 MIT copyright and permission notice are retained in both imported files.
The kernel algorithms are unchanged. Port differences are the attribution and
documentation header, removal of the `X4AG` global registration, and test loading
through a restricted environment. The test runner raises on failures because a
standalone Lua interpreter does not turn a returned `false` into a failing exit
code.

The donor follows Draft 2 of the external reference at
`E:/Games/modding/WH40KRTAccess/docs/graph-a11y-spec.md`; no copy is added here.
Its deliberate omissions remain: unused `NextSuggestedMove`, and mixed menu/raw
mode stitching within one stop. Mixed stops are rejected explicitly. Additional
features should be driven by actual BG3 screens and checked against the other
ports' tests.

## Loot window

`lua/a11y-graph-loot.lua` adapts the keyboard loot window, `Container.xaml` (`x:Name` `ContainerWidget`,
ContextName `ContainerInventory`, `gui::DCContainerInventory`). Its slots are icons, so the adapter reads the view
models: `CurrentPlayer.ContainerInventoryList[]` gives each open container's name,
and `LootInventory.Slots[].Object` gives the item (`Name`, `Count`, `IsStolen`,
`Description`, `Gold`, `Stats.Weight.Value`). Each container is one group; empty
slots are skipped and an empty container says so. Enter runs
`TakeItemCommand.ActionCommand(item)`, the slot's double-click action; the Take all
entry runs `TakeAllAndCloseCommand`. Space opens the item's description, value and
weight. Escape is left to the game, which closes the window. The persistent HUD
does not count as an overlay. Ext.Graph has no parameterised command call, so the
adapter uses SE's Noesis `CanExecute`/`Execute` bindings and refuses a command the
game reports as unavailable.

The view-model facts come from `ref/bg3` (`Game/Container.lua`, verified there on
2026-09-24) and were checked against the current `Container.xaml` and
`DataTemplates.xaml` on 2026-11-19. `tests/graph-loot.lua` covers the adapter against simulated objects;
taking items in the running game still needs a live test.

The controller container (`Container_c`, the same ContextName) and the pickpocket screen
(`Pickpocket_c`, ContextName `Pickpocket`, a near copy over the victim's `Container`) are
followed. They show one container at a time, so the cells are read from the tree rather than
from the list of containers: the realized `ListBoxItem`s of `ContainerListBox`, and of
`CharacterListBox` once `PlayerInvToggle` shows the player's own bag beside it. Empty cells
are entries too, "Empty", so every step of the d-pad is heard, and an item taken from under
the cursor turns its cell into one. The game's focus is the cell's `CellRoot`, whose
DataContext is the item. The container and the player's bag are separate groups, so crossing
from one to the other says whose cells these are; the title is the container's name and,
with several open, its place among them ("Goblin, 2 of 2"), said again when the pad switches
container. Because the title names the container (`titleStop`), a window that opens with the
cursor on the player's bag says the bag's owner after it: hearing only the corpse's name
before a bag item once led a player to press A and give a stack of scrolls to the corpse.
When the last item is taken the game's focus often rests on nothing listed for a moment, and
the graph's own fallback (the first prompt, "Open Inventory, right bumper", or the other
side) is not the game's cursor, so nothing is said until the game's cursor lands; the same
holds for a container reopened before its cells are filled, which says its name alone and
then the cell, even where the graph already sat. While it waits, neither the fallback's moves
nor its state are said (a toggle under it turning "selected" once spoke for nothing the
player was on). A container with nothing on its side says "empty" (the game's own word) after
its name. A container being filled has no cells for a moment and looks empty, but the slots
the list is bound to (`CurrentContainer.LootInventory.Slots`) are right from the window's first
frame, empty or full, and change with the cells when an item is taken, so "empty" is read from
them and said at once. The window's tree is never walked per frame for this: walking it,
counting each cell, stalled the game two seconds a frame.

While several items are being picked (the game shows `CancelMultiSelectButton`),
a picked cell says "selected". The visible prompts are listed as actions with their pad
button. Nothing is taken by the graph. The old `Loot_c` name does not exist in Patch 8.

## Save and load screens

`lua/a11y-graph-saves.lua` adapts the keyboard `LoadGame.xaml` (ContextName
`LoadSaveGames`), `SaveGame.xaml` (`Savegames`), both `ls:DCSavegames`, and the
name popup `SaveGameInputSaveNameDialog.xaml` (`SaveGamePopup`, ContextName
`NewSavegamePopup`). The save rows' Runs render nothing readable, so labels come
from the save view models: title, place (`LevelName`) and time; Space adds the
save type, play time, date and difficulty under the game's own captions.

The list follows what a sighted player sees. Each playthrough is a focusable header
(`ProtagonistName`) that reports the real `Expander.IsExpanded`; only an expanded
playthrough lists its saves, and the graph never expands or collapses one on its own.
Right on a collapsed header and Left on an expanded one press the header's arrow
(`ExpanderButton`); Right on an expanded header enters its first save, and Left on a
save returns to its header. Enter on a header presses its name button
(`SelectPlaythroughCommand`), as a click does. Saves are counted within their
character. All headers and saves are one group with a zone per character: Up/Down
run through the visible list, Ctrl+Up/Down jump between characters. Focusing a save
selects its real `ListBoxItem` (as the game's own arrow keys do), whose TwoWay
`IsSelected` moves the list's `SelectedItem` and so the widget's `SelectedSave`; an
unrealized playthrough is scrolled into view first.
Enter on a save presses the screen's own Load button (`DoLoad`) or, when saving,
Overwrite, which asks through the game's message box. On the load screen a save
the game will not load carries its reason from `SavePresenterTemplate`. Saving
starts on New save; the name popup's text box is a native edit, so typing and
Enter (`DoSaveWithName`) reach the game, and the game's feedback (name exists,
storage full) is read on the field. Escape presses Cancel. The screens rank above
the game menu and main menu; the popup ranks above the save list. While
`RefreshSaveGames` shows the spinner the graph releases input.

The navigator renders entries with `expandable`/`expanded` as kernel groups
(`beginGroup`) and entries with `parent` as their children. Group headers are
chained as rows of their level, so Up/Down reach them and positions count among
sibling headers and, separately, within each group.

`tests/graph-saves.lua` covers the adapter against simulated objects. Selection,
loading, overwriting and naming a save in the running game still need a live
test.

The controller screens (`LoadGame_c`, `SaveGame_c`, the same ContextNames and
`DCSavegames`) are read in follow mode. The game drives them: the d-pad moves its own
focus and every press is the game's, so the graph presses, focuses and scrolls
nothing, and takes no keys. Every focus change runs `SelectPlaythroughCommand` and
`SelectSavefileCommand` with the focused element's model, so `SelectedPlaythrough`
(on a character) or else `SelectedSave` is the game's cursor; the Noesis focus lags
behind it. The graph sits its cursor there and speaks what changed, with the same
keys, labels and descriptions as the keyboard screens. The list virtualises its rows,
so a save's place is its list's `SelectedIndex` among the character's `Saves`. On the
save screen New save (a `ContentControl` tagged `NewSave`) is the cursor until
something is selected. The prompts (`ButtonPrompts`) are listed as actions, each its
caption and the pad button that raises it, "hold" for a held one.

The name box that opens over the save screen on the pad,
`SaveGameInputSaveNameDialog_c.xaml`, kept the keyboard's `x:Name` (`SaveGamePopup`)
and ContextName, so the keyboard reader took it for its own, found the keyboard
waiting, and the pad heard nothing at all. It is told apart by `ChangeNameBtn`, a
prompt only the controller box has, and read by the keyboard's recipe in follow mode
(2026-12-03). All three of its buttons are prompts: A saves, Y puts the game's focus
into the `SaveName` text box to type, B closes. Nobody arrows through a box the game
drives, so it is said whole when it opens, as the controller message box is: the
title, the name already in the box, and each choice with its button. Once Y has put
the focus in the text box the name is the cursor, and a name changed there is said.
The graph types nothing and presses nothing.

The host chooses follow mode from the screen, never from `IsKeyboardMode`: a root
whose `x:Name` an adapter declares in its `CONTROLLER` set (the menu and settings recipe
in the host keeps its own). That is a twin's `_c` name, or the plain name of a screen
that exists only on the pad (Active Search is `ActiveSearch`). A number in place of
`true` ranks a screen that opens over another followed one, as the stack splitter does
over a bag. An adapter that knows the game's
cursor from its model sets `snapshot.focusKey` itself; otherwise the host finds it: the
widget's `FocusedElement` (read live on every controller screen tried), else the chain
of `IsKeyboardFocusWithin` down to `IsFocused`, matched to an entry by its control,
container or hover, then by view-model, then by the container that holds it, found by
climbing from the focused element (`Graph.Parent`) rather than searching every container.
When nothing matches, the focused element is read by its own text as one entry under a
stop of its own, keyed by its name or class and its text, and the host records it (below);
the game's empty navigation anchors (`WidgetNavigationPrimaryFakeElement` and its twin, where
a bumper or a screen's edge parks the focus) have no text and stay unsaid, and a d-pad press
onto them says nothing, as an edge does. The navigator keeps every stop whole, whatever order an adapter
lists them in, so a fallback entry never reopens a stop and leaves a page unbuilt ("empty
graph"). A controller screen no adapter declares is not followed and is left to the game.

What the graph does not know yet on the pad is kept in
`Script Extender/A11y/graph-gaps.json`, counted, with the first and last time and one
example, beside `graph-issues.json` (the screens it had to give back): a focus target no
adapter lists, by screen, class, `x:Name` and Tag; a stop an adapter split; a character whose model name did not read. The screen is
still read; the record names the adapter to teach.

A keyboard screen can come up while the extender still counts the pad: the game builds
its keyboard twins on any key or on the mouse, the extender's flag turns only on a
navigation key. Once the game's controller interface has been up and no `_c` widget is
left, such a screen is read without taking keys until that key comes, so the old reader
stays quiet (heard 2026-12-03: level-up went over to its keyboard twin and the old reader
said "Level up, 23 lines"). `GraphUI.speaks()` is true on a followed screen while
`GraphUI.owns()` stays false, and the gamepad reader stands down on the first. A
device change swaps the twins a few frames apart; within 1.5 seconds the other twin
of the same screen continues where the cursor was, without the title, and says the
entry only if the cursor moved. `tests/graph-follow.lua` covers it.

The menu and settings recipe in the host follows its own twins the same way:
`MainMenu_c`, `GameMenu_c` and the options pages, whose controller roots are all named
`Options_c` while keeping each page's ContextName. The recipe is the keyboard one with a
few differences the controller files force. Some buttons are renamed (`QuitButton` on
the main menu, `SaveButton`, `LoadButton` and `CurrentGameSettings` on the game menu);
they keep the keyboard twin's keys, so the cursor survives a device change. The
controller main menu shows its mod warnings as icons (`*WarningImage`) rather than
grids, and its footer TextBlocks have no `x:Name`, so the legal line and version come
from the model (`LegalLine`, `Data.VersionString`) under the keyboard's `text/` keys.
The controller game menu has no tooltip on a blocked Save or Load; it writes the reason
in visible `SaveError` / `LoadError` text, which becomes the entry's reason. When both
are blocked for one cause the game shows a single line in `LoadError`, and Save borrows
it.

Every bottom-bar button is a prompt (`ControllerButtonHint`, captioned by `Tag`): Select,
quick save, the held quick load, the unnamed Resume prompt on B, the account prompts,
reset to default (held) and Close. They are read-only entries with their pad button from
the host's `EVENT_BUTTON` (the game's default controller bindings: `UICreate` is X,
`UIKickPlayer` the left stick press), "hold" for a held one, and no button at all for an
event the table does not know, rather than a guess. The
account prompts are authored disabled and unfocusable and still answer their button,
so they are never said as unavailable.

On an options page the rows are `ContentPresenter`s in the `ItemsControl` `Options`, not
`ListBoxItem`s, and the game's `FocusedElement` is the row itself. Headings (`String`
rows) cannot take the pad's focus; they are left out of the list and title the rows
below them as regions, said once when the cursor crosses into a new group, so "3 of 12"
counts settings only. The inner controls are disabled whenever the row is not focused,
so availability is the option's own `Enabled`, as on the keyboard. An ordinary slider
hides `PART_ValueLabel` and shows its value in `SelectedOptionText`, which is read
first. The tab carousel is read as before, its selected tab the page's title; a bumper
builds a new page, so the tab and the focused setting are said together. The
controller bindings page (`ControllerOptions_c`) has nothing focusable: it is a picture
of the pad with what each button does. Each visible list item's `Functionality` is read
with its button, named by the game's own words for the D-pad and the sticks, by the
layer's for the triggers, bumpers, View and Menu, and by the prompt letter for the face
buttons; the PlayStation and Switch lists are read instead when the game shows them.
Nobody can arrow through it, so the whole list is said when it opens, like a
controller message box. `tests/graph-follow-menus.lua` covers the four screens.

## Quest journal

`lua/a11y-graph-journal.lua` adapts the keyboard `JournalQuests.xaml` (`x:Name`
`JournalQuest`, ContextName `JournalQuests`, `ls:DCJournalQuests`). The controller
page `JournalQuests_c` shares the ContextName, so the host matches the keyboard
widget by its `Name` as well; the controller page is followed (below).
The XAML and `JournalTemplates.xaml` were extracted on 2026-11-20 into the ignored
`build/native/ui-reference`.

Stops, in Tab order:

| Stop | Entries |
| --- | --- |
| tabs | The journal header's Map, Quests, Inspiration, Dialogue and Tutorials buttons (`CustomEvent ToggleJournal*`). Quests is selected; its Command is null, so it is not activatable. The other pages are not graph screens yet. |
| quests | The quest tree. Each category (`QuestCategory.Description`) is a header and a zone; quests are its children and a quest with `SubQuestViews` is a header of its own. |
| objectives | The right panel as drawn for the selected item: its title, the `ObjectivesLabel` caption (or "Quest Completed!"), each objective with Complete when `IsCompleted`, and each step. |
| actions | Hide Completed (checkbox, Current filter only), Show on Map (only when the quest has map markers) and Close (`CloseWidget`), which Escape presses. |

The TreeView virtualizes with pixel scrolling, so the tree's order and expansion come
from the view models (`CurrentPlayer.JournalItemContainers` → `QuestViews` →
`SubQuestViews`, `IsExpanded`; shape recorded in `ref/bg3` `Game/Journal.lua`). The
item style's filters are mirrored: the Archived list shows only disabled items, and
Hide Completed removes disabled quests and categories with no quest in progress.
A quest reads its title (`Item.Title`), Complete when `Item.IsDisabled`, and updated
when `HasPlayerSeenLastUpdate` is false. Space reads any quest's objectives and steps
from its view model, selected or not.

The arrows move only the reader's cursor: the row under it is scrolled into view
(`Ext.Graph.ScrollItemIntoView`, now accepting any `ItemsControl`) and the game's
selection, keyboard focus and sounds stay as they were. An unrealized row is brought
into view through its nearest realized owner: the tree for a category, the parent's
`TreeViewItem` for a quest. Enter on a quest, header or not, clicks its row: the
`MouseLeftButtonDown` raised on the template's root `Grid` plays the template's
`UI_Shared_Select`, then reaches the `TreeViewItem`, which selects itself; its
`IsSelected` binding runs `QuestsTreeViewSelectionChanged` and refills the right panel.
If the row is still not selected afterwards, the host sets `IsSelected` on the
`TreeViewItem` container directly (as for `ListBoxItem`), without the sound. The quest
shown in the panel reads selected. Right on a collapsed header and Left on an expanded
one, and Enter on a category, press its own arrow (`QuestCategoryExpander` or
`Expander`, TwoWay with `IsExpanded`, whose Click also runs `ToggleJournalExpander`).
Ctrl+Up/Down jump between categories.

Sounds, from `JournalTemplates.xaml` and `JournalQuests.xaml`: the arrows are plain
`ToggleButton`s with no sound, as with the mouse; Close (`UI_HUD_Panel_Close`), Hide
Completed (`UI_HUD_Journal_HideCompleted`), Show on Map (`UI_Shared_Accept`) carry a `SoundID`, which
`Activate` plays; the page buttons go through the same `Activate` path (their style is
in the Core library, not extracted); the widget plays its own open and close sounds. The tree rows have no hover sound.

The navigator's tree groups now nest: it keeps a stack of open groups and closes
them until the entry's `parent`, so a sub-quest sits in its quest's group inside the
category's group.

The legacy gamepad reader still files the open journal into its quest book once a
second while the graph owns the screen, so the world's quest commands keep the
objectives after the journal closes.

`tests/graph-journal.lua` covers the adapter and navigation against simulated objects.
Whether the bubbled row click selects in Noesis, realization through a
`TreeViewItem` owner, and the select sound in the running game still need a live test.

The controller page, `JournalQuests_c.xaml`, is the same model in another layout, and
the game drives it. Each tree row is a single `ExpanderButton`, the focus target and the
arrow at once; the widget's `FocusedElement.DataContext` is the game's cursor, and its
change runs `QuestsTreeViewSelectionChanged`, so on the pad the selection simply is the
cursor and is not said as "selected". The tree is the keyboard one, with the page's own
filter: Hide Completed hides only finished main quests, and there is no Archived list.
Beside the tree, `SidePanel` shows the focused quest's objectives as `ExpanderButton`s the
cursor can move into; an objective is read with Complete, and while the game shows its
steps (A), with them. The tabs are the carousel `Root` (`TabQuests`...), kept under the
keyboard header's keys; Show on Map, Hide or Show Completed and Close are prompts read
with their buttons. Whether `FocusedElement` names the row there, and whether moving
into the objectives leaves `SelectedJournalItemView` alone, still need a live check; the
model's selection is the fallback cursor. `tests/graph-follow-menus.lua` covers it.

The journal's other controller pages are left unfollowed on purpose (checked 2026-12-03).
`JournalInspiration_c`, `JournalDialogues_c` and `JournalTutorials_c` are reached on the pad
by the bumpers from the quest page (`TabInspiration`, `TabDialogues`, `TabTutorials` in
`JournalTemplates_c.xaml`), but their keyboard twins (`JournalInspiration`,
`JournalDialogues`, `JournalTutorials`) are not graph screens yet, so there is no keyboard
reading for the pad to follow; claiming them would make the pad a reader of its own. They
are silent on both devices alike, and the old pad reader never knew them either.
`JournalCombatLog_c` is opened on the pad from the X menu (`OpenJournalCombatLog`); the
keyboard's `JournalCombatLog` state loads no page at all. The log itself is read on both
devices by the same world command, L and Shift+L on the keyboard and Back with a bumper on
the pad (`h.logLines` in `a11y-combat-host.lua`), so the page adds nothing to follow. When
the keyboard pages become graph screens, their controller twins follow as the quest page
does: the tree or list from the model, `FocusedElement.DataContext` as the cursor, and the
`SidePanel` that each binds to it as the focused entry's text.

## Character panel inventory

`lua/a11y-graph-inventory.lua` adapts the keyboard `CharacterPanel.xaml` (`x:Name`
`CharacterPanel`, ContextName `Alchemy`, `ls:DCAlchemy`); the controller `CharacterPanel_c` is
followed, below. The XAML and `CharacterSheetTemplates_k.xaml`,
`CharacterSheetTemplates.xaml` and `DataTemplates*.xaml` were extracted on 2026-11-20 into the
ignored `build/native/ui-reference`.

| Stop | Entries |
| --- | --- |
| tabs | Equipment, Spellbook, Alchemy and Illithid Powers (`CustomEvent Toggle*`), under the game's tooltip names. Only the inventory page is adapted; another page shows its tabs, a "not available yet" line and Close. |
| summary | The rendered `Level N`, party gold (`CurrentPlayer.PartyGold`) and the weight bar's rendered `currentWeightText` / `maxWeightText`. |
| equipment | One entry per slot button (DataContext the slot VM: `SlotType`, `Item`, `IsEnabled`), named by `SelectedEquipmentSlotTextBlockStyle`, with the worn item or Empty. Enter presses the slot (`ShowAvailableEquipmentDelayedCommand`). |
| items | The realized `InventoryHolder` rows (the `LSGrid` panel does not virtualize), so the game's filter and sort apply. Name, quantity, new, stolen. Enter runs `UseGameObject(item)`, the double click. |
| actions | Lock Inventory (checkbox) and Close, which Escape presses. |

While the available-equipment popup (`EquipmentInvHolder`) is shown it is the screen: its
header, the `PopOutInventoryHolder` items (Enter presses the item's button, which equips it)
and Close (`HideAvailableEquipmentCommand`). Space reads an item's native tooltip, found on
demand (`findTooltip`), else its description, value and weight. Arrows only scroll a row into
view. Party members switch with the game's own `[`, `]` and F1-F4, which the graph leaves alone.

**Backspace is the graph's right click.** An entry with `secondary = true` owns Backspace and
the navigator performs the `secondary` action. On an item or a worn slot it calls the new
`Ext.Graph.OpenContextMenu(element)`: it raises `ContextMenuOpening` with
`ContextMenuEventArgs` on the cell (the deepest element carrying a `ContextMenu`), as Noesis'
`Mouse::OpenContextMenu` does on a right button up, so Larian's `ContextMenuFillBehavior`
(FillCommand `ContextActionMenuFill`) sees the same event. It returns `handled` and the
`targetElement`; when the game did not handle it, the adapter opens that element's
`ContextMenu` (`PlacementTarget`, `IsOpen`). No OS mouse input is used. The open menu then
becomes the screen: `MenuItem` entries read from their Header view model (`Header`, `IsTitle`,
`IsEnabled`), Enter raises a click on the entry (`ClickControl`), and Close or Escape sets
`IsOpen` false. A requested menu that does not open within a second is forgotten.

`tests/graph-inventory.lua` covers the adapter, Backspace and both menu paths against
simulated objects. Still unverified in the running game: whether the raised event fills and
opens the game's menu, whether `ClickControl` on a `MenuItem` runs its entry, the slot popup,
and `UseGameObject` from the graph.

### On the pad

The controller panel (`CharacterPanel_c`, ContextName `CharacterPanels`, body
`PreloadedCharacterPanel_c.xaml`) is a different screen, not a copy: every party member's bag
at once, each an `Expander` `SingleInventoryRoot` with its header button and a grid of cells, a
paperdoll of `EquipmentButtonRoot` slots, and a carousel the bumpers turn, whose choice is
`TabContentPresenter.Tag`. The adapter follows it. The title is the tab and the selected
character, said again when either changes; the tabs are named by the carousel's own handles.
On the inventory tab the bags are one group with a zone per character, so the d-pad crossing
from Tav's cells into Gale's says Gale; a bag header is a group that reports the game's
expanded state, and each cell is its item, with new and stolen, or Empty. The slots use the
keyboard's slot handles, and each paperdoll section is a zone named by its heading on screen
(camp clothes, melee, ranged, light; the main section is the equipment): the game calls camp
shoes "Boots" as it does the real ones, and on 2026-12-03 the two were heard as two boots. When A on a slot opens `EquipmentSelector` (while
`Equipment.ShowAvailableEquipment`), the selector is the screen, titled by its slot, until it
closes; when `UIFilter` opens `InventoryFilter` (or the selector's `EquipmentFilter`), the
drawer is the screen, its filters and sort options in two groups and the checked ones
"selected". On the other tabs the rows are the elements the game's focus lands on, as on the
examine sheet: the stat entries (`EntryRoot`), each condition, resistance, feature and skill
(`FocusableContent`), the experience bar, the level-up button and the weapon lines; a group's
header (an `Expander`'s `ExpanderButton`) is a group that reports its expanded state, with its
rows inside. Until the pad test of 2026-12-03 only the `EntryRoot` rows were listed, so a
bumper or a group header left the game's cursor on nothing the graph knew. When the model's
`Name` reads nothing the selected character's own bag header names it, and a tab with no bags
is titled by the tab alone, never "Inventory, Inventory". The `Hints` strip is listed as actions,
each with its pad button, "hold" for the inventory lock and the multi-select start; picked
cells say "selected" while the game shows `CancelMultiSelectButton`.

One smaller pad screen belongs here, and two went back to their keyboard readers. The stack
splitter (`SplitItem_c`) is the keyboard's generic split panel following the game (`pad` in its
spec, claimed at rank 9 so it is over the bag it opens on): the item heads the screen, the
slider says "N of M" on the pad, so the stick says each new count alone, and with no focused
element the slider is the cursor. Generally, on a generic pad twin a line of text is never a row
the game's cursor would have to reach: a line heading controls is said as the cursor moves into
them, the lines before the first control join the screen's title (unless the title already says
them), as the keyboard's overview rows head the screen on trade, camp and rewards. Examine
(`Examine_c`, ContextName `Examine`) is the keyboard's generic examine panel following the game,
with three spec options the generic reader gained for it: `rows` (named rows such as `ACInfo`,
`true` for any class), `lists` (the items of `AbilitiesRow`, `StatusHolder`, `FeaturesHolder`,
`SavingThrowRow`, each read as its label and value) and `card` (`ItemTooltip`, where the focus
stays, read whole as one entry); `subject` titles the page by the examined creature or item on
both devices. Active Search
(`ActiveSearch`, held A in the world) lists `InteractableObjectsList` in the game's order,
each object with its count, "Empty" for an opened container with nothing left, and "Steal"
where taking it is a crime, under the game's "Search Results". Whether it stays open after A
is released only changes how long the graph speaks for it.

The X menu, the sort popup and trade are followed now (the sections on the controller screens
below). Still to hear in the game: whether `FocusedElement` really is `CellRoot` on every grid,
how the d-pad reaches the paperdoll, whether a container's grid virtualises its cells, and
whether the HUD around Active Search counts as an overlay. `tests/graph-follow-inventory.lua`
covers these screens against simulated trees built from the XAML names.

The bags were read whole ten times a second, and on 2026-12-07 a slow-scan line in the log
(written when one read takes 10 ms or more, with its parts and the elements walked) put a read of
`CharacterPanel_c` at 17.5 ms, nearly all of it the recipe: every party member's cells, each with
its description, value and weight. The contract asks for live reads and no repeated full-tree
enumeration, and a followed screen only needs to know where the game's focus is. So an adapter
can name the twins that change only when the player acts (`SETTLED`: the bags, trade, combine).
There, once the pad has been still for 400 ms, a scan reads only the game's focus and its view
model; while both are the same element and model, the last read stands, for a second at most. Any
pad button, a moved focus or another screen reads the whole screen again, so nothing is reused
across a change the player makes; a change nobody pressed for is heard within that second. An
item's description, value and weight are read on the pad only when they are asked for
(`description` may be a function). The walk skips the parts the keyboard's walk skips, in one list (`UNREAD`):
the pad's 3D figure (`PaperDollGrid`) as the keyboard's paperdoll; the pad's stat column stays,
as the game's focus lands on its level-up button, attack lines, ratings and stat entries.

The keyboard had the same cost and no rule at all: in an evening's session on 2026-12-08 a read of
the action bar took 17 ms on average, the journal 12.6, the bags 11.6, the loot window 8.1, each
ten times a second and on every key. So the rule moved into the host and is now one for both
devices (`H.snapshot`). A screen says how it changes: a controller twin in its adapter's `SETTLED`
set, as before, or a read that carries `settled = true`, or a read with a `mark`, a function the
host calls to learn what the adapter knows can change on its own. Such a screen is read whole
when the player pressed something (a key or pad chord reached the graph, an action ran, or the
pad moved at all) within the last 400 ms; when its mark changed, the mark being the widget, the
game's focused element and its view model, and the adapter's own part; for the first second after
it came up, since screens fill in after they open; and at the latest a second after the last whole
read. In between a scan reads the widget list and the mark, and the last read stands. No action
uses a kept read: `H.perform` and the tooltip reader inspect the live screen. A screen that says
nothing is read on every scan, as before. What the rule saved is counted in the log, one line per
screen every thirty seconds and when it goes: `refresh HotBar: whole 25 (input 10, mark 6,
interval 9) 14.2 ms avg, kept 270 0.4 ms avg`, the reasons being input, mark, interval, arrival,
and first. A keyboard read of 10 ms or more is a `slow scan keyboard` line, as the pad's is, and a
kept scan that is still slow, an adapter's mark costing too much, is a `slow kept scan` line.

The journal says it is settled, its controller twin with it: its list changes when the player
acts or the game's focus moves, and a quest the story updates while it is open is heard within
the second. The
keyboard's bags mark nothing of their own, as their pad twin, except that while a context menu
Backspace asked for has yet to open every scan reads, to find it. The loot window's mark is which
item lies in each slot, so an item taken, by a key or by the game, is read at once; a count
changing in place waits for the second. The save list is left reading every scan for now: its
details may arrive after the selection moves, and how late has not been heard.

The action bar marks what changes on it without a key, read from the view model and the combat
layer, never from the tree: its character, deck and switches; resources and movement left, from
the bar's preview and the character's own, so an action spent is heard at the next scan; the
fight, whose turn it is and who acts, and the turn order's length, health and who acts now, so a
turn passing is heard at once. A slot's own state alone (a cooldown, a count), the reactions'
switches and a caption wait for the second. While a resource filter is on, the bar has no mark
and is read whole on every scan, as before: a crash in the filtered bar (`SingleHotBar`) is still
being looked into, and what is read there stays as it was.

A keyboard screen may move the player on where the game does: a snapshot's `landKey` names the
entry the cursor goes to. The navigator focuses it once, as soon as the entry is listed, and says
the move as any move; while the screen keeps naming the same key the player walks on from it.
The action bar uses it for a spell's variants deck and for the way back (`docs/combat.md`).

A kept read holds no game object anyone touches again. The extender ends the lifetime of every
game object it hands to Lua when the event call that fetched it returns, so a control or a view
model is dead at the next tick, and touching it fails with "whose lifetime has expired". The first
version of this rule kept the action bar's named controls and resource buttons between reads, to
spare the walk of up to 6000 elements that finds them; on 2026-12-09 every read of the bar then
failed on a kept control and the bar detached at once ("adapter error"). The bar walks for them on
every whole read again, and the whole reads are what the rule makes rare. For the same reason a
mark is handed the live widget (`snapshot.mark(widget)`) and reads the view model from it, never
the one of the read it came with. A mark that fails is a `mark failed` line, once per error: the
screen then never keeps a read, and that would otherwise go unnoticed.

An update the interface was busy for cannot hand the graph half a screen, though for a day this
file said it could. The extender takes the game's interface lock at the first Graph call of an
update and keeps it until the update ends; when its 150 ms wait gives up, that call and every
later one in the update raise, as the refusal is cleared only when the update ends. The
navigator's first call is `PollInput`, so a busy update raises there, before any read and before
a key leaves the extender's queue, and the tick skips it whole. Only `Ext.Input.FireInputEvent`
lets the lock go in the middle of an update, and nothing on the graph's way fires one. The pad
Options pages a tester's log showed without their settings (issue #50, 2026-12-15, `options=0`)
were attach lines, and an attach line is written once, at a screen's first read: by all the log
shows, they caught pages the game had not filled yet, and the busy updates around them were the
game holding its lock as it filled them. Later reads of the same screen leave no line. A
check at the end of `inspect` that threw away a scan the interface was busy for (#51) was taken
out again on review (2026-12-18): it could never fire.

## Tutorials and notifications

`lua/a11y-graph-tutorial.lua` adapts the keyboard tutorial windows from
`Tutorial.xaml` (`ModalTutorial`) and `TutorialPopup.xaml` (`TutorialPopup`). Both
can stay in the tree with collapsed content, so they claim input only while a text
is visible, and then rank above dialogue and loot. The title, step and rendered
text (with the player's key names) are spoken when the window opens or turns a
page. The text is one group; the buttons are another. The page icon buttons are named
Previous page and Next page. Enter clicks the real button. In `ModalTutorial`, the
game binds Escape to FinishTutorial, so the graph leaves Escape alone; in
`TutorialPopup`, Escape presses its Close button.

`lua/a11y-notices.lua` reads the `Notifications` banner and `SideTutorials` cards in
`NotificationWidget` every 250 ms, and in its controller twin `Notification_c`: it finds
widgets by ContextName (`Notifications`, `Overheads`, `Dialogue`), which both twins share,
so it reads on the pad too. While it runs, the old pad reader leaves the ambient subtitle to
it instead of saying it a second time. It speaks visible rendered text
when it appears, without interrupting, and forgets it when it disappears, so a
repeated notification is spoken again. It takes no input. `tests/graph-tutorial.lua`
covers both against simulated objects; neither has been heard in the game yet.

### Subtitles and overhead text (2026-11-20)

Rule: speak only what a sighted player can see, so the game's own settings decide.

- Dialogue lines are read from the visible TextBodyContainer. With subtitles off the game collapses
  DialogueContainer and nothing is read; the speaker name is read only when the DisplaySpeaker
  option fills the speakerName span.
- `a11y-notices.lua` walks the visible OverheadInfo tree. `InnerDialogSubtitle` (the ambient
  subtitle, faded by Opacity) is read as rendered, "Speaker: line". Every visible text over a
  character on screen is read: barks, status messages, damage numbers, the targeting text, and
  passive rolls once Finished, as their own text, which names the outcome ("Saved!", "[1]
  Failed"). Until 2026-12-10 a Success/Failure word of ours from the roll's view model followed
  it, and the outcome was said twice. The death saving throw overhead is icons only and not read.
  Characters off screen are collapsed, and so not read.
- Each text is spoken once while it shows, without interrupting. A bark repeating the subtitle beside
  it is said once, and a line the dialogue window shows (`ActiveDialogue.BodyText`) is left to the
  dialogue reader.

## Dialogue, dice, tutorials and rest on the controller (2026-12-02)

These controller screens are now read in follow mode, like the save screens: the game moves
its own cursor and presses everything, and the graph speaks where the cursor is.
Conversations, rolls and the reaction prompt were heard on the pad on 2026-12-03; the others
wait for the next live test. `tests/graph-follow-dialogue.lua` covers them against simulated
trees with the names in the game's XAML.

Three of the twins keep the keyboard page's `x:Name`, so a name ending in `_c` cannot tell
them apart: `ActiveRoll_c.xaml` is `ActiveRoll`, `DialogueHistory_c.xaml` is
`DialogueHistory`, and `TutorialPopup_c.xaml` is `TutorialPopup`. An adapter's `CONTROLLER`
set may therefore map a name to an element only the controller layout names (`MainRollPanel`,
`bgFade`, `TutorialsList`), and the host looks for it near the root. The keyboard pages have
none of the three.

- `Dialogue_c` has no Noesis focus at all. The highlighted reply is
  `ActiveDialogue.LocalHighlightedAnswer`, bound to `answerList.SelectedItem`, so the reply row
  with `IsSelected` is the cursor, and the model's highlighted answer when no row says so. The
  line is still spoken once without interrupting, and the replies still arrive in silence
  under the voice, which is what the gamepad reader learnt to do; but each move of the game's
  highlight is the player's own and is said at once with its place, "Continue., 2 of 2".
  Reply tags are part of the reply as the game renders it. The dialogue prompts (Stop
  Listening, Trade, Attack, history) are listed with the pad button that raises them where it
  is known. What the controller shows when tags are explained (`TooltipHolder`, cycled by left
  and right) is not read yet: what a tag object carries has to be read in the game first.
- `ActiveRoll_c` is followed on the row the widget's `FocusedElement` names. Rolling is
  the game's Y (`rollTheDiceBtn`), never a click on the die. The prompts on show (roll, roll
  again, try again, continue, close) are said with the phase that brings them, "Roll Dice, Y"
  after the difficulty class and "Continue, A" after the result. The game shows Roll Dice a
  moment after the difficulty class (heard 2026-12-03: it was then never said), so the phase's
  speech is told in parts (`passiveSpeech.parts`) and a prompt that comes later is said alone.
  The result is still said only at `ResultReady`.
  The bonus area holds three kinds of row, and they are three groups on both devices:
  "Modifiers" (`modlist` and the advantage list, the roll's own, only to read), "Added
  bonuses" (`selectedboostmodlist`) and "Available bonuses" (each party member's
  `boostmodlist`), each bonus as the game renders it with who gives it, "…, from Shadowheart". On the pad
  the bonus list (`BoostList`) holds one `ListBoxItem` per party member around its bonuses; it
  is no row of its own (heard as one more "bonus" in a list of nine), and the game's focus on
  it stands for its first bonus. Opening the list, adding a bonus and a prompt coming up each
  rebuild the screen; the roll sets `rebuildScope`, so the cursor is kept across a rebuild and
  said where it stands somewhere new: the game's focus moved, or the bonus under the cursor went
  from available to added. A bonus is keyed by its view-model, so the keyboard cursor follows
  it into the added group. While the dice roll the game's focus is not followed
  (`noGameFocus`); it parks on rows that are no choice.
- `DialogueHistory_c` takes no focus; the right stick scrolls it. It opens on the line said
  last, with its place. The d-pad up and down there belong to the graph, which walks the lines
  with a cursor of its own (see the pad section below); the game's stick still scrolls.
- `Book_c` and the keyboard's `Book` (ContextName `Book` on both) are read by the dialogue
  adapter as the history is. `ls:LSBook` lays out `BookFullText` itself, so the tree holds no
  text and the model holds every page at once: it is cut at each `<br>` and at a sentence end
  past 600 bytes (`A.paragraphs`, shared with the mod descriptions), titled by the item it was
  opened from, and opens on its first paragraph. Nothing in it takes focus, so the d-pad walks
  the paragraphs (`padBrowse = "book"`); B closes and A picks it up, the game's own buttons. It
  ranks over the inventory it is opened from. The legacy reader's book pass went with it
  (2026-12-03): on the pad that pass read the first paragraph and left the rest under
  PageDown, which a pad does not have.
- `Tutorial_c` (`ModalTutorial_c`) is read whole when it opens, like the keyboard window, but
  its title has no name and a category line ("General Tutorial") follows it; the category is
  recognised by the game's five captions and left out. The controller body shows each pad
  button as a picture inside the sentence; where the picture's input event (`IEventID`) has a
  known button, its name is said in that place. Its single prompt, Finish on A, ends it.
- `TutorialPopup_c` is a strip of every waiting tutorial, switched with the bumpers. The
  selected tutorial is said whole with its place, counted from the list, because the window's
  own "Tutorial 1 / 3" line is English text; then its prompts. A change waits 150 ms for the
  description, which the game generates after the selection moves.
- `RestPanel_c` exists only on the controller; on the keyboard the same choices are hotbar
  buttons. It is read by the dialogue adapter, which already holds the other screens of this
  flow. Each option is its caption (never its English `Tag`), and the selected one carries the
  description and warning beside the list, and "unavailable" when the game will not accept it.

The camp's supply grid and the reward panel were left out here; a later section takes them up.

## The tooltip reader on the pad (2026-12-02)

A followed screen used to be one the graph only spoke on: the game moved the cursor and pressed
everything, and the graph took no input at all. That left the pad player without what Space
gives the keyboard player, the reader of the tooltip pages above, and the decision was that the
pad should get exactly that reader and nothing new: moving over an entry stays short (name,
state, place), and the details live in the reader, the way RTAccess and the games before it
do it.

So the navigator publishes a pad context of its own (`SetPadContext`, polled with `PollPad`),
and only on a followed screen. On a keyboard screen it publishes nothing, and when the screen
goes, the graph stops or the module is reloaded it resets the context it published, and only
that one: the world layer owns the pad the rest of the time, and is not active while a graph
screen speaks. The chords switch of the navigation settings (`Pad chords`, read through
`IsPadEnabled`) turns this off with the rest. The buttons are the ones `a11y-world-keys.lua`
already names, through `padChord`, and the reader's bare buttons are the bare buttons of the
navigation settings menu (`padMenu`): there is no second button table.

- Back alone opens the reader on the entry under the game's cursor, through the same
  `openTooltip` as Space; "No tooltip" when there is none. The game binds Back to pinning a
  tooltip (`UIPinTooltip`) and, on some screens, to switching mode (`UISwitchMode`), neither of
  which a blind player can use as it stands; the extender gives a context that binds a modifier
  alone that modifier's lone tap as a command instead of replaying it, and Back + Y hands the
  game its own Back (`TapPad`). One screen differs: on the action radial a tooltip is better
  pinned, so the combat adapter names the button that pins it (`padPin`, the right stick
  press, the radial's `PinTooltipBinding`) and Back presses that for the game; the pinned
  tooltip is then a followed screen of its own (below).
- Back + X says what can be pressed: every entry whose value is a pad button (the prompts the
  adapters list with `buttonName`), label and button, in screen order, and "unavailable" after
  a disabled one. The host recognises such a value with `isPadButton`.
- Both triggers pulled together (the fork's `TriggerPair`) say the same prompts, then the
  layer's own buttons: Back for the tooltip reader and Back + Y for the game's Back; inside the
  reader, its own. Only the bare pair is bound here: under B it would make B a modifier and hold
  back the game's own B on every screen.
- While the reader is open, and only then, the d-pad, A and B are the graph's as bare buttons,
  mapped onto the reader's own keys: up and down are the lines, left and right the first and
  last line (Home and End), A follows the line's reference (Enter), B goes back one level
  (Escape) and, at the top, closes the reader and gives the buttons back to the game. Back
  inside the reader follows, as Space does there. Everything else stays the game's, and a
  cursor the game moves anyway (the stick, a bumper) discards the reader, as a focus change
  does on the keyboard.

Back is a modifier now on followed screens, held back as it is in the world; its lone tap is
the reader's.

The dialogue history has no cursor of the game's to follow, so its adapter marks the stop the
pad may walk (`padBrowse = "history"`): the bare d-pad up and down move the graph's own cursor
there, each line with its place, the last one repeated at the end. Once the d-pad has moved it,
the game's unchanging focus no longer pulls it back to the newest line, until the screen
changes.

A page of the layer's own can stand on a screen the game drives: the BG3Access tab of the pad's
Options (issue #50, 2026-12-15: the keyboard had the mod settings in the Options, the pad no way
in). The host lists the tab after the game's tabs on the pad too, and names the bumper that
reaches it (`padShoulders = { RIGHT = "tab/BG3Access" }`) only while the game's last tab is
chosen; the navigator then takes that bumper and activates the entry. On the tab the snapshot
says `padOwn`: the navigator takes the d-pad, A and B and runs them as the arrows, Enter and
Escape on the graph's own cursor (`noGameFocus`, opening on `initialKey`), holds every other
button back from the game's page underneath (X, Y, Menu, both stick presses, each trigger; View
stays the reader's, both triggers the key list), and takes LB to go back to the game's tab. The
left stick still reaches that page: the extender hides it from the game only under a held
modifier, for the flicks. The host runs an
entry of the layer's own (`binding.layer`) on a followed screen as on a keyboard one; every
other press there stays the game's.

The world's describe (B + Y, and bare R3 in the d-pad layout) was looked at too. It speaks one
line, the template's description or name, rather than a page, and so does X on the keyboard;
the pad gets no more than the keyboard, so it was left as it is.

The action radial takes its reader page from the panel the game draws beside the wheel
(`ActionButton`: the name, the description, why it cannot be used), and keeps the last slot
while the stick passes between two, so the wheel is not announced as opened again before every
slot. A conversation followed on the pad arrives as quietly as on the keyboard: no screen title
on each new line, only the replies as the game's highlight moves.

`tests/graph-follow-reader.lua` checks this against a simulated pad context: only the two Back
chords and bare Back while the reader is closed, the lines, a nested page and the way back, prompts, the
history's d-pad, and nothing published on a keyboard screen or with the chords off. Not heard
in the game yet: whether Back held back as a modifier costs any followed screen something it
binds to Back (pinning a tooltip, `UIPinTooltip`), whether the world really publishes nothing
over every followed screen (Active Search sits on the world HUD), and whether a tooltip owner
resolves on the controller twins as it does on the keyboard pages.

### Pinned tooltips and the game's own cards on the pad

A pinned tooltip (`PinnedTooltips_c`) is a modal state of the game's over the page it was pinned
on: R3 on the action radial (or Back there, above), Back on other pages. The panels adapter
follows it as a generic panel with `documents`: the selected item of the `PinnedTooltips` list is
the tooltip, read in the reader's own lines, and the d-pad walks them as a book's paragraphs;
the terms it explains (`ChildTooltips`, a Grid `Container` each, where the game's d-pad goes) are
the reader's links, not rows of their own. A pins the focused term, B removes one, `UIDelete`
clears them.

On the pad's pages the game opens and builds the focused element's tooltip itself: the page runs
`ShowTooltipOnUIElementCommand` on its `FocusedElement`, the card's data (`TooltipExtender.Data`)
exists about 0.1 s after the focus lands and the card is whole at about 0.4 s. The reader reads
that card where it stands and never re-places, reopens or writes it: re-placing an open card
closes it and empties its content binding, which is what left the level-up's spells reading "No
tooltip" until it was found. A shared card (`CCSpellRefTooltip` on spell buttons) may hang on
another element than the row but is bound to the row's `DataContext`; `associatedTip` in
`a11y-tooltip-source.lua` accepts it. A card the game hides while its data is empty (an empty
spell slot) is "No tooltip" at once.

Whether the game opens the card on every followed screen is not known yet. Each request on a
followed screen therefore logs once per outcome (`tooltip follow screen=... key=...`): "game card
read", "reader opened" with whether the card was open and on the row, or "no card" with the
reason. The live test decides from those lines where waiting for the game's card is enough.

## Camp, rewards, trade, difficulty and the X menu on the controller (2026-12-03)

The rest of the controller plan's screens are read in follow mode too. As before, nothing here
has been heard in the game yet; `tests/graph-follow-screens.lua` covers them against trees with
the game's XAML names, and asserts that no key is taken and nothing is pressed.

Two of the twins keep the keyboard's x:Name again and are told by a control only the controller
layout names: the camp (`MakeCamp`, by `MakeCampHolder`) and the difficulty screens
(`DMSettings` by `StartGameButton`, `DMSettingsMoreInfo` by `CancelButton`). The new-game
adapter used to refuse a `DMSettings` holding `StartGameButton` as a controller layout it could
not drive; it now follows it, and `tests/graph-new-game.lua` says so.

The item screens are read by the loot adapter, which already knew the item view models:

- **Camp.** Read by the keyboard's camp reader (`a11y-graph-panels.lua`, `camp`), following the
  game: the game's cursor walks `SuppliesView`; A picks a supply (`IsSelected`). The total
  (`SelectedSuppliesAmount` of `RequiredPartySupplies`) and whether it buys a long rest, a row on
  the keyboard, head the screen and the supplies on the pad, so a pick that changes the total
  says it again with the supply, and a plain move says only the supply.
- **Rewards**: one reader for both layouts, the keyboard's (`a11y-graph-panels.lua`, `reward`),
  following the game on `RewardPanel_c`. What is received and what can be chosen are two groups;
  a chosen item is "selected". On the keyboard the quest's description and the receiver are rows,
  Enter presses the item's own button and Accept. On the pad, where the game's cursor never
  reaches those rows, the quest's name and description are the title, the receiver heads the
  items given, the game's own captions ("You receive", "Choose 0 of 1") name the groups, the game
  presses everything, and the prompts carry their buttons (Accept is Y, UIEndTurn).
- **Trade** (`Trade_c`). Read by the keyboard's trade reader (`a11y-graph-panels.lua`, `trade`),
  following the game: the same groups and rows from the same `DCTrade`, each row bound to the
  `SlotRoot` cell the game's cursor walks. Each item says its trade price (`TradePrice`, on both
  devices now). The gold the keyboard lists as rows is out of reach of a cursor the game drives,
  so on the pad it heads the screen (mode, both sides' gold, the price modifier) and each group:
  the trader's goods with the trader's gold, each bag with the party's gold, the offers in barter
  with the gold offered. Moving into a group says it, and a sale says the new gold with the cell.

On the difficulty screen the game selects each preset as its focus reaches it, so the cursor
stays on the one preset entry and says the new preset with its description as it changes. In
custom mode the focused row is a Grid `Container` whose model is the row; its control stays
disabled until the game focuses the row, so only the model says whether it can be changed. The
"more information" popup is read whole on arrival with its prompt.

The menu the pad opens on X is followed wherever it opens. A world object's menu belongs to
`WorldContextMenu`'s `WorldContextEntity`: the host used to stand down while it was open; now it
ranks the open menu above every other screen and the inventory adapter reads it. On a followed
screen, an open `ContextMenu` on the widget's `FocusedElement` (or under it) is read before the
screen. Either way the rows are labelled as for the Backspace menu, the row the game is on is
the menu's `FocusElement`, and the title counts the choices ("Actions, 3"). Which of the two
carried a menu is logged once per menu (`context menu open on ...`), because only the game can
say where the pad's inventory menu lives.

The loading screen's tips and the splash prompt are not graph screens, but they had the same
hole the controller tutorials had: the game draws the button as a picture inside the sentence,
and the rendered text skips it ("Verwende , um die Kamera zu drehen.", heard live). The startup
reader now names the picture where it stands, with the tutorial adapter's
`TutorialGraph.inputGlyphText`: the pad's button on the controller layout, the key's `Shortcut`
on the keyboard one. A text without a picture is read exactly as before.

## The keyboard panels on the controller (2026-12-03)

The panels read by `a11y-graph-panels.lua` had no controller claim at all, and `PanelsGraph`
was not among the host's followers. It is now, and its `M.CONTROLLER` lists the twins of its
pages, read by the same readers (the pad is another input, not another product). Nothing here
has been heard in the game yet; `tests/graph-follow-panels.lua` covers each against a tree with
the game's XAML names, and asserts that no key is taken and nothing is pressed.

- **Map** (`JournalMap_c`). No tabs on the pad; the region is `SubRegionName`. The waypoints
  show only while Y (`WaypointBtn`) holds the list open: each is a focusable ContentControl
  `Container`, and A travels there. A shut list is not "no waypoints discovered", so that line is
  only said when the list is up and empty. Opening the list changes rows, not the screen: the
  title is not said again. `OverviewMap_c` is not the map's pad form but a picture of the world
  with one line and an OK button, and the keyboard has no reader for it either; left alone.
- **Combining, inserting and learning** (`Combine_c`, `Insert_c`, `LearnSpells_c`). The
  ingredients, the slots and the bag are icons: a list item with no text is named by its model
  (a slot's item, or an item), and an empty slot is said as empty. The scrolls are not list
  items but `LSNineSliceImage` rows named `Container`, inside an outer Grid of the same name, so a
  pad row is matched by x:Name and class. The keyboard `Insert` page had no reader; it is read
  generically now, like `Combine`.
- **Illithid powers** (`TadpolePowersTree_c`). Each power is a Grid `Container` over an icon; it
  is named by `Power.DisplayName` (else `Name`) of its `ls:VMTadpolePower`, with its `State`
  (Hidden, Disabled, Enabled, Active in the XAML's own comment) said as locked, not reachable
  yet, can be unlocked, unlocked. Which of the two names the model carries is not known yet.
- **Sorting the bag** (`Sort_c`, ContextName `SortInventoryContext`) and **the surfaces**
  (`ExamineSurfaces_c`, no ContextName) are controller-only. The sort list is not focusable and
  the d-pad moves its selection, so with no `FocusedElement` the selected order is the cursor.
- **The mod manager** (`ModBrowserHome_c`, `ModBrowserInstalled_c`, `ModBrowser_c`,
  `AccountManagement_c`, and the splash and mod.io pages, which keep the keyboard's x:Name and
  are told by `ModioPrivacyBtn` and `rootPanel`). Home's controller page lends its tabs as the
  keyboard one does. On the installed list the focus sits on the row's `contentHolder` and the
  switch is an `LSCheckBox` drawing an icon, so the row says on or off from `EnabledCurrent`. A
  check box with its own caption (the policy page) is a tick box on both layouts now. The legacy
  reader's mod manager pass (`MOD_SCREENS`, `modTick`, the card reader) went with it: the
  graph reads the page, and the old reader was quiet under it anyway.
- **The first start** (`Eula_c`, `SensitiveSettings_c`, `GammaCalibration_c`,
  `HDRCalibration_c`). The keyboard pages came in with 0.7.1; their pad twins follow the same
  readers. Two of them keep the keyboard's x:Name and are told by an element only they have:
  the licence by its `Title`, the content choice by its `contentRoot`, which is why the host's
  own twin list now takes a string claim as the adapters' lists do. Every button on them is a
  prompt, so the licence is its title and its lines, then Accept on A, Scroll, the terms on X
  and the privacy policy on Y. The content choice is an options page: its explanation joins the
  title on the pad, since the game's cursor stands only on the switch. Gamma's slider steps by
  0.01 between 0.5 and 1.5, and is no count: the pad says "1.01", not "1.01 of 1.5"; only a
  slider that moves by whole steps (the splitter) says "of". While making these, two things
  turned up on the keyboard side: the content choice's ContextName is `FirstTimeSetup`, which a
  widget is known by before its x:Name, so the page was never claimed; and the keyboard HDR page
  has no x:Name at all, so it is now known by its ContextName. All of this is offline only: the
  pages show on a profile that has not accepted the licence (`ShowFirstTimeSetup` in
  `config.lsf`), and the HDR page only with an HDR display.
- **The party line** (`PartyLineActive_c`, ContextName `PartyLine`, from
  `PlayerPortraitsActive_c.xaml`). LT opens it, the d-pad walks the portraits, A takes the one it
  is on. A player who tried it on 2026-12-03 heard nothing at all, and the probes showed why: the
  page was on the old reader's `HUD_WIDGETS`, put there so that the controller HUD would count as
  the world, and so the open line was treated as part of the HUD the world speaks over. It
  had never been read, on either device. The keyboard has no such page: its portraits are clicked
  on the HUD. Each portrait is an `LSEntityObject` named `CharacterCore` whose model is the
  character, and the game's focus is that element, so a row is bound to it and says the name,
  health (or dead; down, the game's own status among the effects names it, since 2026-12-10),
  its effects by name (`StatusEffects`, the icons the portrait shows;
  since 2026-12-09), summon or follower, acting now, concentration with its spell, level
  up, and chosen for grouping. The one in control is selected. The linked groups come from the
  model's `Data.Players[].PartyGroups[].Characters[]`; with more than one, each is a stop and is
  named when the cursor enters it. A summon or follower is not in those lists and goes with the
  portrait before it. The page is claimed only while a portrait holds the focus, and its resting
  twin `PartyLine_c` stays on the HUD list and is never read. `PartyLineActive_c` left the HUD
  list, so while the line is open the old reader's scope is no longer the world and the world
  layer stands aside, as it does for the radial. The line leaves the tree when it closes, and
  the world comes back. Which pad buttons raise `GroupingSelect` and `GroupingSplit` is not in
  the event table yet, so those two prompts are said without their button.

On every followed panel the prompts (LSButtons with a `BoundEvent`) are listed with the pad
button they raise, and the screen's context stays the same while it is up, so a row that changes
is said as a row.

Writing the test showed that every twin sharing a keyboard panel's ContextName fell to that
panel: `P.find` hands back the first panel of a ContextName when no page matches, and the host
asked the panels before the loot and inventory adapters. `Pickpocket_c`, `Trade_c`,
`RewardPanel_c`, the controller camp, `SplitItem_c` and `Examine_c` were read by the keyboard's
generic reading whenever `PanelsGraph` was loaded, which the earlier tests did not load. The host
now leaves a twin another follower claims to that follower.

Not claimed here, and why: `ModVerification_c` is the new-game adapter's already;
`CharacterFullRespec_c` has a keyboard panel but belongs with the character screens;
`Henchmen_c` carries the ContextName `CharacterCreation` and so would belong to the character
adapter, which does not claim it yet; `SpellBook_c` and `Alchemy_c` (`AlchemyPanel_c.xaml`, ContextName `Alchemy`) are the
pad's pages of the character panel, whose keyboard reading is the inventory adapter's, and
should be followed there rather than read generically beside it.

## Popups on the controller: the game-over box, reactions and the quick menu (2026-12-03)

The pad's last popups are followed by the graph too, and the old reader's copies of them are
gone.

**The game-over box.** When the party fell on the pad (heard 2026-12-03), the game pushed
`GameOverMessageBox`, whose widget is the same `MessageBox_c.xaml` the graph already followed
over the save screens, and still the old pad reader read it, its sentence four times over. The
graph had stood aside: the box opens over the controller HUD, which stays visible, and the
portraits there are buttons. The host yields to an unknown interactive widget, in case it is a
modal over the screen it found, and it did not know the portraits were HUD: the pad reader's
`HUD_WIDGETS` lists the controller HUD by x:Name (`PartyLine_c`), while the host names widgets
by ContextName (`PartyLine`). The host now looks a widget up by both names, and a message box
(or the mod check) counts the HUD as HUD the way a dialogue or a loot window does: the game
raises both as modal states, so nothing can be a modal over them. The box's text is collected
once per sentence, however many TextBlocks carry it.

**Reactions.** `ReactionDecisionPopup_c.xaml` shares the keyboard prompt's ContextName and view
models, and the reaction adapter now reads both layouts from one table of their names: the pad's
event is `EventRoot`, its call to choose `ReactionCTAText`, each reaction a `FocusableContent`
button whose `VMInterruptDecision` says `Decision` "Use" once chosen (it is no toggle), and the
spell being cast, `SourceSpell`, is a place of its own because the game's focus can rest there.
The game's cursor is the widget's `FocusedElement`. The four prompts (Select, Confirm selection,
Tooltips, Skip all) are captioned by their Tag and carry their buttons (Confirm is Y,
`UITakeAll`). On the pad a choice or a prompt coming alive leaves the screen the same, so it is
said as a state ("selected"), not as the prompt again.

**The action radial.** The pad's actions come from the game's radial (`ActionRadials.xaml`,
x:Name `ActionRadials`, ContextName `HotBar`), which the combat adapter follows: the game turns
it with the stick and the bumpers, and the graph says the slot under the stick as the keyboard's
action bar says a slot. `HotBarList.Tag` is the page the stick last moved on, its `ItemsSource`
the twelve slots the wheel draws, and `ActionRadials.Tag` the slot under the stick, nil at rest.
Between two slots the stick passes a moment with nothing under it; the radial is still open, so
the last reading stands until the next slot instead of the screen closing and opening again, and
it is the reading that stands, not the slot, which the game frees. The panel beside the wheel
(`ActionButton`: name, description, why it cannot be used) is the radial's tooltip; Back pins it
for the game (above). The radial is modal in the game's own state machine (`Controller.xaml`):
the HUD around it stays visible, and none of it is taken for an overlay while it is open.

**The quick menu and the variants fly-out.** The pad has two more wheels beside the action
radial, and the combat adapter follows both the way it follows the radial. The quick menu
(`ShortcutsMenu_c.xaml`) carries the main menu's ContextName, `GameMenu`, so only its x:Name
(`shortcutsMenu`) tells it apart; its items are named by nothing but a Tag (`CharacterSheet`,
`LongRest`, `Map`), and the game writes the caption and description of the one under the stick
into `ActionTitle` and `Description` beside the wheel. So the item under the stick is said as the
game captions it, and the others by the caption the game's own trigger would give them, from a
table of their handles. A closed item (a long rest in a fight) is unavailable; the description,
the supplies a long rest needs, and why saving is refused are the item's page for the tooltip
reader. As on the radial, the last item stands while the stick is at rest. The prompts carry
their buttons, Quickload held. The old pad reader read this menu as a second radial; it no
longer does.

The fly-out (`SelectionFlyOut_c.xaml`) is what the radial opens for a spell with variants
(Chromatic Orb and its elements). It is ranked over the radial, titled by the spell it was
opened from (`ParentControl`'s slot), and each variant is said as the radial says a slot, the
cursor on `OptionsContainer.LocalFocus`.

**A box that asks for a name.** `MessageBox_c` and the keyboard's `MessageBox` carry a text field
(`MessageBoxTemplates`' `Input`) when the game asks for a name. The new-game adapter used to
refuse such a box, and the old pad reader read it instead. It now reads the field with the box:
on the keyboard it is typed into the way the save name popup's is (`nativeEdit`, the cursor
starting there); on the pad the game types into it with its own keyboard, so the field is read
with what it holds as part of the box said whole on arrival.

`tests/graph-follow-popups.lua` covers the popups of this section against simulated trees.

**What the old pad reader still reads.** The old reader (`a11y-pad.lua`, `readerTick`) speaks only
where the graph does not, so every popup the graph follows on the pad made one of its passes
dead. Each was checked against the graph's claims and is gone where the graph reads the screen on
both devices:

- the confirmation box (`messageBox`): the new-game adapter, `MessageBox_c` followed on the pad;
- the world context menu (`contextTick`): the inventory adapter, `WorldContextMenu` while open;
- the dice roll (`rollTick`): the dialogue adapter, `ActiveRoll` by `MainRollPanel` on the pad;
- the tutorial modal (`tutorialTick`): the tutorial adapter, `ModalTutorial_c`;
- the slot reader (`slotTick`): `Container_c` and `Trade_c` by the loot adapter, `CharacterPanel_c`
  by the inventory adapter. Its "Taken:" line for an item lifted from a container had not been
  heard since the graph began following those screens; the graph has no such line yet.

The rest went the same way once the graph read their screens too: the keyboard camp is the
panels adapter's (`MakeCamp`, "Supplies chosen: 12 of 40"), the pad's level-up and respec screens
the character adapter's (`CharacterLevelUp_c`, `CharacterRespec_c`, `CharacterFullRespec_c`), the
action radial is followed, and conversations, saves and the typing echo were the graph's earlier.
So the old reader now keeps to the world (`readerTick` takes the "world" scope only): it is quiet
on every screen, which also ends the moment, after a modal closed, when it read the screen the
graph was about to attach and the graph then said it again. Its screen readers (`campTick`,
`ccStepTick`, `radialTick`, `dialogueTick`, `saveTick`, `levelUpTick`, `budgetTick`, `editTick`)
are removed. What stays is what the world and other modules use: the world pass (walk and stop
checks, the scanner's rebuild, level, place, camera and quest watches, ambient subtitles, the
saving notice, a raised tooltip), `findWidgets`, `readerScope`, `HUD_WIDGETS`, `contextPopup`,
the journal book, and the speech and localisation helpers.

Quiet on every screen, it still cost 47 s of slow frames in an evening's session on the keyboard
(2026-12-08), about 10 ms each time, nearly all of it in the world. Two things there were nobody's
any more. The scanner's rebuild swept the level once a second for a list only the reader's own
keys read (`M.KEYS`: Page Up and the rest), and those reach it only where the world layer does not
own the keyboard; each of them takes the list again when it has gone stale, so the sweep now runs
only for a minute after one of them was used. And the widget list, walked on every frame to learn
whether this was the world, is walked once a pass (five times a second), or at once when a key or
the stick's stop is waiting. The rest of the pass stays as it was, on both devices: the walk and
stop watches, level, place, camera and quest, the raised tooltip, the saving notice and the
subtitle check that gives way to the notices module. A pass of 10 ms or more is logged by its
parts, `[pad] slow pass: world 14.2 ms (list sweep 0.0), the rest 1.1 ms`, which says whether
what is left is worth its own look.
