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
keyboard mode is active. The retained gameplay readers serve explicitly supported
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
Controller buttons and substantial axis movement release graph ownership; a fresh
navigation key permits the keyboard graph to reattach.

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
| Enter / keypad Enter | Activate the current button or checkbox |
| Escape | Invoke the screen's actual close command when one is available |
| Space | Open the focused entry's tooltip reader |

Ctrl/Alt/system shortcuts and ordinary text keys pass through. Focused text fields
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

The source can follow authored string tooltip content and an already rendered
contextual card associated with the correct owner. It does not yet request creation
of an unmaterialized gameplay tooltip, resolve raw-only LSTag references whose
inline tree does not exist, or attach the graph to gameplay/pinned-tooltip screens.
Those integrations require their game-owned activation path and live validation.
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
