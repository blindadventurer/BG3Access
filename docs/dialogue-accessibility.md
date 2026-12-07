# Dialogue accessibility

Keyboard dialogue uses the shared graph. It reads the visible speaker and
subtitle, rendered reply text (including race, class and skill tags), dialogue
history, and the active dice-check screen. Reply browsing does not choose an
answer. Enter invokes that answer's own button and `SelectAnswerCommand` with
the game's answer model.

- Up/Down browses the current group. The first arrow after new replies appear
  reads the first reply; it does not skip to the second one.
- Tab/Shift+Tab moves between replies, the current subtitle, bonuses, and actions.
- Home/End goes to the first/last entry in the group.
- Enter activates a reply or action. Disabled entries remain readable.
- Space opens the current entry's details; Escape returns from those details.
  On the subtitle when there are no replies, Space reaches the game's native
  skip binding.
- Open Dialogue History through the actions group. Escape invokes its actual
  Close action and returns to the conversation.

New subtitles queue without interrupting speech. Reply arrival is silent;
requested navigation interrupts to read the requested entry. Dialogue history
and dice overlays take priority over the conversation. Confirmation boxes,
menus, settings, loading, unknown interactive overlays, text editing, and an
open world context menu release or supersede dialogue input. Controller mode
retains the existing game controls and legacy dialogue reader.

The dice screen exposes the check, difficulty class, rendered modifiers,
available/selected boosts, Roll Dice, bonus flyout, reroll, continue, and cancel
controls when their templates display them. Modifiers, added bonuses and
available bonuses are separate groups, and a bonus names who gives it. Adding
or removing a bonus keeps the cursor on it and says its new group. Boost modifier rows invoke their
authored `MouseDown` handlers through `Ext.Graph.PressControl`; flyout buttons
invoke their authored `Click` handlers. Roll Dice invokes the
die's `MouseLeftButtonDown` handler. Results are read only in `ResultReady` or
`Finished`, using the game's localized success/failure handles. Hidden
precomputed outcomes do not affect speech or input context.

On the pad the check and its difficulty class are said once, as the roll opens,
and the game's cursor never reaches them; d-pad up at the first modifier says them
again. A prompt the game shows a moment later (Roll Dice, Continue) is said alone,
after the line, and the cursor the game moves at the same time is said after it
rather than over it. The game allows one bonus per party member: adding a second
from the same member takes the first off, said as one line that ends on the new
bonus ("Guidance swapped for Knowledge of the Ages"). The group names stay short,
since they are heard on every roll.

Each action re-resolves the widget, control, and model. Reply positions count
readable replies; activation retains the original model even when hidden or
empty rows are omitted. Replaced models, changed text, and changed controls
invalidate queued input. The single `continueList`/`ContinueAnswer` template is
handled alongside ordinary `answerList` replies.

The adapter is derived from `Dialogue.xaml`, `Dialogue_c.xaml`,
`DialogueTemplates.xaml`, `DialogueHistory*.xaml`, `ActiveRoll.xaml`, and
`DiceAnimation.xaml` in the installed `Game.pak`. Offline tests simulate those
control shapes, action routing, stale input, native localization, history,
tooltip return, and result timing. Native compilation and package checks do not
prove runtime template realization, input handling, or heard NVDA speech.
Those remain pending in-game validation. No game was launched or reloaded as
part of these checks.

The bootstrap loads `a11y-graph-dialogue.lua` before the graph host. Both package
and GustavX installation routes include the English/Russian native resources.
Install the rebuilt native runtime and resources with BG3 closed, then start
the game; a Lua-only reload cannot add `PressControl` or refresh localization.
