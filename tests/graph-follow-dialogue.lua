-- Following the game on the controller twins of dialogue, dice rolls, dialogue history, the
-- tutorials and the rest panel. The trees use the names in Dialogue_c.xaml, ActiveRoll_c.xaml,
-- DialogueHistory_c.xaml, Tutorial_c.xaml, TutorialPopup_c.xaml, RestPanel_c.xaml and Book_c.xaml.
-- The game drives these screens; the graph must never press, focus, scroll or take a key.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
DialogueGraph = assert(loadfile(root .. "/lua/a11y-graph-dialogue.lua"))()
TutorialGraph = assert(loadfile(root .. "/lua/a11y-graph-tutorial.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local now, published, queue, spoken = 0, nil, {}, {}
local keyboardMode, driven = false, {}
-- The game's own captions, as its localisation would give them.
local LOCA = {
    he162765ega290g4934ga287g65430dcac222 = "General Tutorial",
    h7bb9bbfbg5fc0g4728g9947g9a9e6c862e93 = "Roll Dice",
    he9e4a39fg8a5dg4ac5gacffgaea214260c69 = "Dialogue History",
}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return LOCA[handle] or handle end } }
Lang = { t = function(key, fallback) return LOCA[key] or fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return keyboardMode end
-- Anything that drives the game is recorded; on a followed screen the record must stay empty.
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl" }) do
    Ext.Graph[name] = function() driven[#driven + 1] = name; return true end
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log(s) error(s) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
local function last() return spoken[#spoken] and spoken[#spoken].text or "" end
local function has(s, word) return s ~= nil and s:find(word, 1, true) ~= nil end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
-- The pad's own HUD (an x:Name ending in _c) stands for the controller interface being up.
local hotbar = node("ls.UIWidget", { Name = "HotBar_c", ContextName = "HotBar" }, { prompt("unrelated", "Attack") })
local function quiet() return published == nil and #driven == 0 end

-- Dialogue_c: the reply rows come from DialogueTemplates.xaml, the same as on the keyboard.
local active = node("ls.ActiveDialogue", { ShowAnswers = true })
local body = node("TextBlock", { Name = "TextBodyContainer", Text = "[ForceUpdate]", Inlines = {
    node("Run", { Text = "Lae'zel: We must reach the helm." }) } })
local answerList = node("ls.LSListBox", { Name = "answerList" })
local function reply(index, value)
    local model = node("ls.DialogueAnswer", { AnswerIdx = index })
    local control = node("ls.LSButton", { CommandParameter = model },
        { text(tostring(index + 1) .. ".", "AnswerTextPrefix"), text(value, "AnswerText") })
    return node("ls.LSListBoxItem", { DataContext = model }, { control }), model
end
local rowA, modelA = reply(0, "[GITHYANKI] Who are you?")
local rowB, modelB = reply(1, "Continue.")
local buttons = node("ls.LSWrapPanel", { Name = "ButtonsContainer" }, {
    prompt("SelectButton", "Select", "UIAccept", { Visibility = "Collapsed" }),
    prompt("DialogueHistoryButton", "Dialogue History", "ToggleDialogueHistory"),
    prompt("StopListeningButton_Main", "Stop Listening", "UICancel"),
    prompt("TradeButton", "Trade", "UIRequestTrade") })
local dialogue = node("ls.UIWidget", { Name = "Dialogue_c", ContextName = "Dialogue",
    DataContext = node("ls.DCDialogue"), HasInputEnabled = true }, {
    node("Border", { Name = "DialogueContainer", DataContext = active }, { body }),
    node("Grid", { Name = "AnswersContainer", DataContext = active }, { answerList }),
    node("ListBox", { Name = "TooltipHolder" }), buttons })
canvas.children = { hotbar, dialogue }

local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Dialogue" and snapshot.focusKey == "line",
    "the controller dialogue is followed, on the line while there are no replies")
answerList.children = { rowA, rowB }
rowA.props.IsSelected = true
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == "reply/0" and snapshot.focusSource == "IsSelected", "the highlighted reply is the row the game selected")
check(entry(snapshot, "reply/0").label == "[GITHYANKI] Who are you?", "a reply keeps its tags, as the game renders them")
check(not entry(snapshot, "reply/0").activate and not entry(snapshot, "action/TradeButton").activate,
    "nothing in the conversation is the graph's to press")
check(entry(snapshot, "action/StopListeningButton_Main").value == "B", "a prompt is its caption and its pad button")
check(entry(snapshot, "action/TradeButton").value == "Y", "a prompt beyond the face-button table is named from the game's controller bindings")
rowA.props.IsSelected = nil
active.props.LocalHighlightedAnswer = modelB
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == "reply/1" and snapshot.focusSource == "LocalHighlightedAnswer",
    "with no row selected the model's highlighted answer is the cursor")
check(not Host.perform(snapshot.context, "reply/1", "activate") and #driven == 0,
    "the host refuses to choose a reply the game drives")
active.props.LocalHighlightedAnswer = nil

-- Navigation: the line is said once without interrupting, the replies arrive silently, and each
-- move of the game's highlight says the reply with its place.
answerList.children = {}
spoken = {}
Nav.start()
tick()
check(#spoken == 1 and spoken[1].text == "Lae'zel: We must reach the helm." and spoken[1].interrupt == false,
    "the line is said once, without interrupting")
check(quiet() and Nav.speaks() and not Nav.owns(), "no keys taken and nothing driven; the graph speaks without owning the keyboard")
answerList.children = { rowA, rowB }
rowA.props.IsSelected = true
tick()
check(#spoken == 1, "the replies arrive silently, under the voice")
rowA.props.IsSelected, rowB.props.IsSelected = nil, true
tick()
check(has(last(), "Continue.") and has(last(), "2 of 2") and spoken[#spoken].interrupt == true,
    "the game moving the highlight says the reply and its place")
tick()
check(#spoken == 2, "an unmoved highlight is silent")
rowA.props.IsSelected, rowB.props.IsSelected = true, nil
tick()
check(has(last(), "Who are you?") and has(last(), "1 of 2"), "moving back says the first reply")
-- The single Continue/End answer uses continueList, selected in the XAML.
local endRow = reply(0, "End.")
endRow.props.IsSelected = true
dialogue.children[2].children = { node("ls.LSListBox", { Name = "continueList" }, { endRow }) }
check(assert(Host.snapshot()).focusKey == "reply/0", "a lone Continue reply is the cursor")
dialogue.children[2].children = { answerList }
tick()
check(quiet(), "following the conversation drove nothing")
-- No line to say (subtitles off, a narrated object): arriving is as quiet as on the keyboard, no
-- "Dialogue" title (heard 2026-12-03: said on every line of a conversation); moving says a reply.
Nav.stop()
local savedInlines = body.props.Inlines
body.props.Inlines = {}
rowA.props.IsSelected, rowB.props.IsSelected = true, nil
spoken = {}
Nav.start(); tick()
check(#spoken == 0, "with no line, opening a conversation says nothing more than the keyboard does")
rowA.props.IsSelected, rowB.props.IsSelected = nil, true; tick()
check(#spoken == 1 and has(last(), "Continue.") and has(last(), "2 of 2"), "moving says the reply alone, without a title")
Nav.stop()
body.props.Inlines = savedInlines
Nav.start(); tick()

-- DialogueHistory_c over the conversation: the keyboard's x:Name, told apart by bgFade. It opens
-- on the line said last.
local historyModel = node("ls.Widget")
local function historyLine(s) return node("TextBlock", { Text = s, DataContext = node("ls.HistoryItem", { BodyText = s }) }) end
local history = node("ls.UIWidget", { Name = "DialogueHistory", DataContext = historyModel }, {
    node("Grid", { Name = "bgFade" }, {
        text("Dialogue History"),
        node("ls.LSScrollViewer", {}, { node("StackPanel", { Name = "dialogueText" }, {
            historyLine("Shadowheart: Who are you?"), historyLine("Lae'zel: Tsk'va."), historyLine("Lae'zel: We must reach the helm.") }) }),
        node("StackPanel", {}, { prompt(nil, nil, "UICancel", { CommandParameter = "CloseDialogueHistory" }) }) }) })
canvas.children = { hotbar, dialogue, history }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "DialogueHistory" and snapshot.focusKey == "history/3",
    "the controller history is followed from its most recent line")
check(snapshot.padBrowse == "history", "the pad's d-pad walks the history lines")
check(entry(snapshot, "close").value == "B", "closing is the game's B")
local count = #spoken
tick()
check(#spoken == count + 1 and has(last(), "Dialogue History") and has(last(), "We must reach the helm")
    and has(last(), "3 of 3"), "opening says the title and the latest line")
check(quiet(), "the history takes no key and drives nothing")
canvas.children = { hotbar, dialogue }
count = #spoken
tick(); tick(); tick()
check(#spoken == count, "closing the history does not repeat the line")
-- The keyboard history keeps its x:Name and has no bgFade: it is not followed.
local keyboardHistory = node("ls.UIWidget", { Name = "DialogueHistory", DataContext = historyModel },
    { historyLine("Lae'zel: Tsk'va.") })
canvas.children = { hotbar, dialogue, keyboardHistory }
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard history still waits for the keyboard")
canvas.children = { hotbar, dialogue }

-- Book_c: ContextName Book, as the keyboard page. The tree holds no text; BookFullText on the
-- model is every page at once, and SourceItem names the book. Nothing takes focus, so the
-- d-pad walks the paragraphs; B closes and A picks it up, the game's own buttons.
_P = _P or function() end
A11y = A11y or assert(loadfile(root .. "/lua/a11y-menu.lua"))()
-- Russian text: "р" ends in the byte 0x80 and "Ц" in 0xA6, both also bytes of the ellipsis.
check(Host.sentences({ "Мастер", "Ход" }) == "Мастер. Ход" and Host.sentences({ "Конец…", "Ход" }) == "Конец… Ход"
    and Host.sentences({ nil, "Один", "" }) == "Один" and Host.sentences({}) == nil,
    "sentences end at real punctuation only, in Russian too, and skip empty parts")
local long = string.rep("Это мир и вор сэр дар. ", 40)
local cut = A11y.paragraphs(long)
check(cut and #cut > 1 and cut[1]:sub(-1) == ".", "a long paragraph is cut at a full stop, never after a Russian word ending in р")
local bookModel = node("ls.DCBook", { BookFullText = "And we row!<br>The spray in our faces.<br><br>- the crew",
    SourceItem = node("ls.Item", { Name = "Sea Shanties for Umberlee" }) })
local function bookPage(name, buttons)
    return node("ls.UIWidget", { Name = name, ContextName = "Book", DataContext = bookModel },
        { node("Grid", { Name = "Root" }, { node("ls.LSBook", { Name = "BookMain" }), node("StackPanel", {}, buttons) }) })
end
canvas.children = { hotbar, bookPage("Book_c", { prompt("PickupBtn", "Pick up", "UIAccept"),
    prompt("ControllerCloseBtn", "Close", "UICancel", { CommandParameter = "CloseWidget" }) }) }
snapshot = assert(Host.snapshot())
local lines = {}
for _, row in ipairs(snapshot.entries) do if row.stop == "book" then lines[#lines + 1] = row.label end end
check(snapshot.follow and snapshot.key == "Book" and snapshot.focusKey == "book/1",
    "the controller book is followed from its first paragraph")
check(#lines == 3 and lines[1] == "And we row!" and lines[3] == "- the crew", "every page is read, a line per <br>")
check(snapshot.padBrowse == "book", "the pad's d-pad walks the paragraphs")
check(entry(snapshot, "close").value == "B" and snapshot.back == "close", "closing is the game's B")
check(entry(snapshot, "action/pickup").value == "A", "picking it up is the game's A")
spoken, driven = {}, {}
Nav.stop(); Nav.start(); tick()
check(has(last(), "Book: Sea Shanties for Umberlee") and has(last(), "And we row!") and has(last(), "1 of 3"),
    "opening says the title and the first paragraph with its place: " .. last())
check(quiet(), "the book takes no key of the game's and drives nothing")
-- Book.xaml closes from its cross and from the dark surround (ModalClose), both CloseWidget.
canvas.children = { hotbar, bookPage("Book", { prompt("ModalClose", "Close", nil, { CommandParameter = "CloseWidget" }),
    prompt("BookCloseBtn", "Close", nil, { CommandParameter = "CloseWidget" }) }) }
keyboardMode = true
snapshot = assert(Host.snapshot())
check(not snapshot.follow and snapshot.key == "Book" and snapshot.initialKey == "book/1" and snapshot.back == "close",
    "the keyboard book opens on its first paragraph and Escape closes it")
local closes = 0
for _, row in ipairs(snapshot.entries) do if row.key == "close" then closes = closes + 1 end end
check(closes == 1, "the book's two close buttons are one Close")
spoken = {}
Nav.stop(); Nav.start(); tick()
check(has(last(), "And we row!"), "the keyboard book is read, not left unbuilt (2026-12-08): " .. last())
-- The pad screens below start from a graph that took no keys.
Nav.stop(); Nav.start()
published, driven = nil, {}
keyboardMode = false
canvas.children = { hotbar, dialogue }

-- ActiveRoll_c: the keyboard's x:Name and ContextName, told apart by MainRollPanel. The game's
-- FocusedElement is the row in focus. The bonus area as ActiveRoll_c.xaml builds it: modlist
-- (the roll's own modifiers), selectedboostmodlist (bonuses added) and BoostList, hidden until
-- the list opens, one ListBoxItem per nearby party member holding that member's boostmodlist.
local rollModel = node("ls.DCActiveRoll", { RollState = "WaitForStart", TargetNumber = 15,
    FinalResult = 20, Success = true, CanRespondToCommands = true })
local function bonus(name, value, model)
    return node("ListBoxItem", { DataContext = model or node("ls.BoostModifier") }, {
        node("Grid", {}, { text(value, "BonusTxt"), text(name, "label") }) })
end
local shadowheart = node("ls.Character", { Name = "Shadowheart" })
local guidanceModel = node("ls.BoostModifier", { Owner = shadowheart })
local guidance, bless = bonus("Guidance", "+1d4", guidanceModel), bonus("Bless", "+1d4")
local wisdom = node("ListBoxItem", {}, { node("Grid", {}, { text("+3", "BonusTxt"), text("Wisdom", "label") }) })
local portrait = node("ListBoxItem", { DataContext = shadowheart }, { node("Grid", { Name = "PortraitRoot" }, {
    node("ListBox", { Name = "boostmodlist", DataContext = shadowheart }, { guidance, bless }) }) })
local boostList = node("ListBox", { Name = "BoostList", Visibility = "Hidden" }, { portrait })
local addedList = node("ListBox", { Name = "selectedboostmodlist" })
local rollButton = prompt("rollTheDiceBtn", nil, "UIMessageBoxY")
local successButtons = node("Grid", { Name = "SuccessButtons", Visibility = "Collapsed" }, {
    node("ls.LSButton", { Name = "ContinueButton", BoundEvent = "UIAccept" }, { text("Continue") }) })
local roll = node("ls.UIWidget", { Name = "ActiveRoll", ContextName = "ActiveRoll", DataContext = rollModel }, {
    node("Grid", { Name = "Root" }, {
        node("Grid", { Name = "MainRollPanel" }, {
            node("Grid", { Name = "headerSection" }, { text("Persuasion", "SkillOrAbility"), text("Ability Check") }),
            node("Grid", { Name = "rollSection" }, { node("Grid", { Name = "DieHolder" }), rollButton }),
            node("Grid", { Name = "buttonGroup" }, { successButtons }),
            node("StackPanel", { Name = "ControllerHints" }, { prompt("CloseUIBtn", "Cancel", "UICancel") }) }),
        node("Grid", { Name = "BonusModifiers" }, {
            node("StackPanel", { Name = "TopNavigationList" }, { node("ListBox", { Name = "modlist" }, { wisdom }), addedList }),
            node("ls.LSNineSliceImage", { Name = "BoostListHolder" }, { boostList }) }) }) })
local function rowWith(s, word)
    for _, row in ipairs(s.entries) do if has(row.label, word) then return row end end
end
roll.props.FocusedElement = wisdom
canvas.children = { hotbar, dialogue, roll }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "ActiveRoll" and snapshot.focusKey == "modifier/1"
    and snapshot.focusSource == "FocusedElement", "the controller roll is followed on the focused modifier")
check(entry(snapshot, "modifier/1").stop == "modifiers" and not rowWith(snapshot, "Guidance"),
    "the roll's own modifiers are a group of their own, and the closed bonus list lists nothing")
check(not entry(snapshot, "roll") and entry(snapshot, "action/rollTheDiceBtn").value == "Y"
    and entry(snapshot, "action/rollTheDiceBtn").label == "Roll Dice", "rolling is the game's Y, not a click on the die")
check(entry(snapshot, "action/CloseUIBtn").value == "B" and not entry(snapshot, "action/ContinueButton"),
    "only the prompts on show are listed")
-- The game shows Roll Dice a moment after the difficulty class (heard 2026-12-03: never said).
rollButton.props.Visibility = "Collapsed"
roll.props.FocusedElement = nil
count = #spoken
tick()
check(has(last(), "Persuasion") and has(last(), "Difficulty class 15") and not has(last(), "Roll Dice")
    and not has(last(), "Wisdom") and not has(last(), "20") and spoken[#spoken].interrupt == false,
    "the roll opens with its line and difficulty, without the precomputed outcome: " .. last())
-- The game puts its cursor on the first modifier as the prompt comes up (heard 2026-12-07 as
-- the difficulty class cut off): the cursor is said after the line, not over it.
rollButton.props.Visibility = nil
roll.props.FocusedElement = wisdom
count = #spoken
tick()
check(#spoken == count + 2 and spoken[count + 1].text == "Roll Dice, Y" and spoken[count + 1].interrupt == false,
    "the prompt coming up later is said alone, after the line: " .. tostring(spoken[count + 1] and spoken[count + 1].text))
check(has(last(), "Wisdom") and spoken[#spoken].interrupt == false, "the cursor is said after it, not over it: " .. last())
-- The game's cursor never reaches the check: up at the first modifier says it, with its
-- difficulty class; any other press the game leaves in place says the row again.
local function padPress(button)
    Pad.navSerial, Pad.navButton = (Pad.navSerial or 0) + 1, button
    tick(); tick()
end
padPress("DPadUp")
check(has(last(), "Persuasion") and has(last(), "Difficulty class 15") and not has(last(), "Wisdom"),
    "up past the first modifier says the check and its difficulty class: " .. last())
padPress("DPadDown")
check(has(last(), "Wisdom") and not has(last(), "Difficulty class"), "down left in place says the row again: " .. last())
-- Opening the bonus list: the game moves its focus onto the first party member.
boostList.props.Visibility = nil
roll.props.FocusedElement = portrait
tick()
snapshot = assert(Host.snapshot())
local available = 0
for _, row in ipairs(snapshot.entries) do if row.stop == "available" then available = available + 1 end end
check(available == 2 and not rowWith(snapshot, "Guidance").activate, "the party member is no row of its own; a bonus is the game's to add")
check(has(last(), "Available bonuses") and has(last(), "Guidance") and has(last(), "from Shadowheart")
    and spoken[#spoken].interrupt == true, "the opened list says its group and the bonus under the cursor: " .. last())
roll.props.FocusedElement = bless
tick()
check(has(last(), "Bless") and has(last(), "from Shadowheart") and spoken[#spoken].interrupt == true,
    "the game moving its focus says the next bonus")
-- A bonus added: the list closes and the game's focus lands on it in the added row.
guidance.props.Visibility = "Collapsed"
local added = bonus("Guidance", "+1d4", guidanceModel)
addedList.children = { added }
boostList.props.Visibility = "Hidden"
roll.props.FocusedElement = added
tick()
check(has(last(), "Added bonuses") and has(last(), "Guidance") and has(last(), "from Shadowheart"),
    "the added bonus is said in its new group: " .. last())
-- One bonus per party member: adding Bless takes Guidance off again, said as one swap, the
-- new bonus last (heard 2026-12-07 as a silent swap).
boostList.props.Visibility = nil
roll.props.FocusedElement = bless
tick()
guidance.props.Visibility, bless.props.Visibility = nil, "Collapsed"
local addedBless = bonus("Bless", "+1d4", bless.props.DataContext)
addedList.children = { addedBless }
roll.props.FocusedElement = addedBless
count = #spoken
tick()
check(#spoken == count + 1 and has(last(), "Guidance") and has(last(), "swapped for")
    and last():find("Bless") > last():find("swapped for") and spoken[#spoken].interrupt == true,
    "a swap is one line, the new bonus last: " .. last())
boostList.props.Visibility = "Hidden"
tick()
rollModel.props.RollState = "StartRoll"
rollButton.props.IsEnabled = false
-- While the dice roll the game parks its focus on a row that is no choice.
roll.props.FocusedElement = node("ListBoxItem", { Name = "BlinkHl" }, { text("12") })
count = #spoken
tick()
check(#spoken == count, "nothing is said while the dice are rolling: " .. last())
rollModel.props.RollState = "ResultReady"
tick()
check(has(last(), "Success. Rolled 20"), "the result is said when shown: " .. last())
-- Continue comes up a moment later (heard 2026-12-07 as the result said twice).
successButtons.props.Visibility = "Visible"
count = #spoken
tick()
check(#spoken == count + 1 and last() == "Continue, A", "Continue coming up later is said alone: " .. last())
rollModel.props.RollState = "Finished"
count = #spoken
tick()
check(#spoken == count, "Finished does not repeat the result")
check(quiet(), "the roll took no key and drove nothing")
-- After a failure Continue is the unnamed button inside the ContinueBtn grid.
rollModel.props.Success, rollModel.props.FinalResult = false, 3
successButtons.props.Visibility = "Collapsed"
local buttonGroup = roll.children[1].children[1].children[3]
buttonGroup.children[#buttonGroup.children + 1] = node("StackPanel", { Name = "FailButtons" }, {
    node("Grid", { Name = "ContinueBtn" }, { node("ls.LSButton", { BoundEvent = "UIAccept" }) }) })
snapshot = assert(Host.snapshot())
check(entry(snapshot, "action/ContinueBtn") and entry(snapshot, "action/ContinueBtn").value == "A"
    and entry(snapshot, "action/ContinueBtn").label == "Continue", "Continue after a failure is the game's A")
check(has(snapshot.passiveSpeech.text, "Failure. Rolled 3. Continue, A"), "and is said with the result")
-- A keyboard roll (no MainRollPanel) is still the keyboard's.
canvas.children = { hotbar, node("ls.UIWidget", { Name = "ActiveRoll", ContextName = "ActiveRoll", DataContext = rollModel },
    { node("StackPanel", { Name = "headerSection" }, { text("Persuasion") }) }) }
none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard roll still waits for the keyboard")
Nav.stop()

-- Tutorial_c: title, a category line that is no part of the hint, the body with the pad's
-- buttons as pictures, and its prompt.
local event = node("ls.InputEvent", { IEventID = "UIAccept" })
local tutorialModel = node("gui.DCTutorial", { IsInitialized = false })
local tutorial = node("ls.UIWidget", { Name = "ModalTutorial_c", ContextName = "Tutorial", DataContext = tutorialModel }, {
    node("Grid", { Name = "bgFade" }, { node("StackPanel", {}, {
        text("Jumping"), text("General Tutorial"),
        node("TextBlock", { Text = "[ForceUpdate]", Inlines = {
            node("Run", { Text = "Press" }),
            node("InlineUIContainer", { Child = node("ContentControl", { Content = event }) }),
            node("Run", { Text = "to jump over gaps." }) } }),
        prompt(nil, "Finish", "UIAccept") }) }) })
canvas.children = { hotbar, tutorial }
none, reason = Host.snapshot()
check(none == nil and reason == "tutorial hidden", "nothing is read before the tutorial is initialized")
tutorialModel.props.IsInitialized = true
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Tutorial" and snapshot.title == "Jumping", "the controller tutorial is followed with its title")
check(entry(snapshot, "text").label == "Press A to jump over gaps.", "the pad button is named where its picture is")
check(snapshot.passiveSpeech.text == "Jumping. Press A to jump over gaps. Finish, A",
    "the whole hint is said with its prompt, the category left out: " .. snapshot.passiveSpeech.text)
spoken, driven = {}, {}
Nav.start(); tick()
check(#spoken == 1 and spoken[1].text == "Jumping. Press A to jump over gaps. Finish, A" and spoken[1].interrupt == false,
    "the tutorial is said once when it opens")
tick()
check(#spoken == 1 and quiet(), "and nothing more; no key taken, nothing pressed")
Nav.stop()

-- TutorialPopup_c: the keyboard's x:Name, told apart by TutorialsList. The bumpers move the
-- selection; the "Tutorial n / m" line is English literal text and is not read.
local function tab(title, selected)
    return node("ls.LSListBoxItem", { IsSelected = selected }, { node("StackPanel", {}, { text(title, "txt") }) })
end
local tabs = { tab("Movement", true), tab("Combat", false), tab("Resting", false) }
local tabList = node("ls.LSListBox", { Name = "TutorialsList", SelectedIndex = 0 }, tabs)
local popupBody = node("TextBlock", { Text = "Walk with the left stick." })
local popup = node("ls.UIWidget", { Name = "TutorialPopup", ContextName = "TutorialPopupContext" }, {
    node("Grid", {}, { node("StackPanel", {}, {
        node("Grid", {}, { tabList, node("StackPanel", {}, {
            prompt(nil, nil, "UITabPrev"),
            node("TextBlock", { Text = "[ForceUpdate]", Inlines = { node("Run", { Text = "Tutorial 1 / 3" }) } }),
            prompt(nil, nil, "UITabNext") }) }),
        node("StackPanel", {}, { node("ScrollViewer", {}, { popupBody }) }) }),
        node("StackPanel", {}, {
            node("ls.LSButton", { BoundEvent = "UIAccept" }, { text("Open in Journal") }),
            node("ls.LSButton", { BoundEvent = "UICancel", CommandParameter = "CloseWidget" }, { text("Close") }) }) }) })
canvas.children = { hotbar, popup }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "TutorialPopup", "the controller tutorial popup is followed")
check(snapshot.title == "Movement, 1 of 3. Walk with the left stick. Open in Journal, A. Close, B",
    "it is the selected tutorial, its place and the prompts: " .. snapshot.title)
check(not has(snapshot.title, "Combat") and not has(snapshot.title, "Tutorial 1"), "neither the other tabs nor the literal counter")
spoken, driven = {}, {}
Nav.start(); tick(); tick(); tick()
check(last() == snapshot.title, "the popup is said whole when it opens")
tabs[1].props.IsSelected, tabs[2].props.IsSelected, tabList.props.SelectedIndex = false, true, 1
popupBody.props.Text = "Attack with A."
tick(); tick(); tick()
check(last() == "Combat, 2 of 3. Attack with A. Open in Journal, A. Close, B" and spoken[#spoken].interrupt == true,
    "the bumper's move says the next tutorial whole: " .. last())
count = #spoken
tick()
check(#spoken == count and quiet(), "said once; no key taken, nothing pressed")
Nav.stop()
-- The keyboard popup (no TutorialsList) is unchanged.
canvas.children = { hotbar, node("ls.UIWidget", { Name = "TutorialPopup", ContextName = "TutorialPopupContext" },
    { text("Movement", "txt"), text("Walk with WASD.") }) }
none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard popup still waits for the keyboard")

-- RestPanel_c, controller only: the d-pad moves the selection; the description beside the list
-- belongs to the selected option.
local function option(name, caption, selected)
    return node("ListBoxItem", { Name = name, Tag = name, IsSelected = selected },
        { node("Grid", {}, { text(caption, "PageName") }) })
end
local options = { option("CampItem", "Go to Camp", true), option("ShortRestItem", "Short Rest (0/2)", false),
    option("LongRestItem", "Long Rest", false), option("FastTravelItem", "Fast Travel", false) }
local description = text("Travel to your camp.", "OptionDescription")
local warning = node("TextBlock", { Name = "OptionWarning", Text = "", Visibility = "Collapsed" })
local accept = node("ls.LSButton", { Name = "AcceptButton", BoundEvent = "UIAccept" }, { text("Confirm") })
local rest = node("ls.UIWidget", { Name = "RestPanel_c" }, {
    node("ListBox", { Name = "RestOptionsList" }, {
        node("StackPanel", {}, { prompt("prevButton", nil, "UIUp"), prompt("nextButton", nil, "UIDown") }),
        node("StackPanel", {}, options) }),
    node("StackPanel", {}, { description, warning }),
    node("StackPanel", {}, { accept, node("ls.LSButton", { BoundEvent = "UICancel", CommandParameter = "CloseWidget" },
        { text("Cancel") }) }) })
canvas.children = { hotbar, rest }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "RestPanel" and snapshot.focusKey == "option/CampItem",
    "the rest panel is followed on the selected option")
check(entry(snapshot, "option/CampItem").label == "Go to Camp", "an option is its caption, never its English Tag")
check(entry(snapshot, "action/AcceptButton").value == "A" and not entry(snapshot, "action/prevButton"),
    "the prompts are listed with their buttons, the d-pad's hidden buttons are not")
spoken, driven = {}, {}
Nav.start(); tick()
check(last() == "Rest. Go to Camp, Travel to your camp., 1 of 4", "opening says the panel and the selected option: " .. last())
options[1].props.IsSelected, options[2].props.IsSelected = false, true
description.props.Text = "Recover some hit points."
warning.props.Text, warning.props.Visibility = "No short rests left.", "Visible"
accept.props.IsEnabled = false
tick()
check(last() == "Short Rest (0/2), Recover some hit points. No short rests left., unavailable, 2 of 4",
    "moving says the option, its description and warning, and that it cannot be taken: " .. last())
check(quiet(), "the rest panel took no key and drove nothing")
Nav.stop()
print("graph-follow-dialogue: " .. checks .. " checks passed")
