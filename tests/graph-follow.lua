-- Following the game's own focus on controller twins: LoadGame_c, SaveGame_c and the name box over it.
-- The game drives these screens; the graph must never press, focus, scroll or set anything.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
SaveGraph = assert(loadfile(root .. "/lua/a11y-graph-saves.lua"))()
NewGameGraph = assert(loadfile(root .. "/lua/a11y-graph-new-game.lua"))()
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
local now, published, queue, spoken, traces = 0, nil, {}, {}, {}
local keyboardMode, driven = false, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return "tr:" .. handle end } }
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
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl", "SelectTab" }) do
    Ext.Graph[name] = function() driven[#driven + 1] = name; return true end
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log(s) error(s) end
function Host.trace(s) traces[#traces + 1] = s end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
local function last() return spoken[#spoken] or "" end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end

local function save(title, place, time, extra)
    local props = { Title = title, LevelName = place, TimeString = time, PlayTimeString = "3h 10m",
        Difficulty = "Balanced", Type = "Manual", Validity = "Valid" }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMSavegame", props)
end
local quick = save("QuickSave_8", "Chapel Entrance", "24/9/2026 12:00", { Type = "Quicksave" })
local manual = save("Before the fight", "Blighted Village", "23/9/2026 18:30")
local oldest = save("Arrival", "Nautiloid", "20/9/2026 09:00")
local ancient = save("Ancient", "Nautiloid", "1/1/2024 10:00", { Validity = "TooOld" })
local tav = node("ls.VMPlaythrough", { ProtagonistName = "Tav", PlaythroughString = "tav-1",
    Saves = { manual, quick, oldest } })
local mira = node("ls.VMPlaythrough", { ProtagonistName = "Mira", PlaythroughString = "mira-1", Saves = { ancient } })
local model = node("ls.DCSavegames", { ExistingPlaythroughs = { tav, mira } })

-- SaveLoad_c.xaml: Expander "Playthrough" > content (ListBox PlaythroughSavegames, recycled rows)
-- and the header, whose LSToggleButton ExpanderButton is the focus target and caption.
local lists, expanders = {}, {}
local function playthrough(vm, realized, expanded)
    local rows = {}
    for i, s in ipairs(realized) do
        rows[i] = node("ListBoxItem", { DataContext = s }, { node("ContentControl", { Name = "ControlRoot" }) })
    end
    local list = node("ListBox", { Name = "PlaythroughSavegames", SelectedIndex = -1 }, rows)
    local content = node("ContentPresenter", { Visibility = expanded and "Visible" or "Collapsed" }, { list })
    local toggle = node("ls.LSToggleButton", { Name = "ExpanderButton", IsChecked = expanded },
        { text(vm.props.ProtagonistName, "Title") })
    local expander = node("Expander", { Name = "Playthrough", DataContext = vm, IsExpanded = expanded },
        { content, node("DockPanel", {}, { node("Grid", {}, { toggle }) }) })
    lists[vm], expanders[vm] = list, expander
    return node("ContentPresenter", {}, { expander })
end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local loadButton = prompt("LoadBtn", "Load game", "UIAccept")
local strip = node("StackPanel", { Name = "ButtonPrompts" }, {
    loadButton, prompt("DelBtn", "Delete save", "UIMessageBoxX"),
    node("ls.LSButton", { Name = "DelCampaignBtn", Tag = "Delete campaign", IsEnabled = false, Visibility = "Collapsed" }),
    prompt("BackBtn", "Back", "UICancel", { CommandParameter = "LoadGameClose" }),
    prompt("RetrySyncBtn", "Retry", "UIMessageBoxY", { Visibility = "Collapsed" }) })
-- Only two of Tav's three saves are realized: the list recycles its rows.
local savesList = node("ItemsControl", { Name = "SavegamesList" },
    { playthrough(tav, { quick, manual }, true), playthrough(mira, { ancient }, false) })
local loadPad = node("ls.UIWidget", { Name = "LoadGame_c", ContextName = "LoadSaveGames", DataContext = model }, {
    text("h591bfe6bg8120g4708gb6f1gb814d019a85f"),
    node("StackPanel", { Name = "SavegamesListHolder" }, { savesList }),
    node("Control", { Name = "PresenterControl" }), strip })
local mainMenu = node("ls.UIWidget", { Name = "MainMenu_c", ContextName = "MainMenu" })

-- The game's cursor, as LoadGame_c.xaml's FocusChanged commands and triggers move it.
local function gameFocus(target)
    model.props.SelectedPlaythrough, model.props.SelectedSave = nil, nil
    for _, list in pairs(lists) do list.props.SelectedIndex = -1 end
    if target.props.ProtagonistName then
        model.props.SelectedPlaythrough = target
        loadButton.props.Tag = "Collapse list"
        return
    end
    model.props.SelectedSave = target
    loadButton.props.Tag = "Load game"
    for vm, list in pairs(lists) do
        for i, s in ipairs(vm.props.Saves) do
            -- SelectedIndex counts the game's sorted order: newest first.
            if s == target then list.props.SelectedIndex = vm == tav and ({ 2, 1, 3 })[i] - 1 or i - 1 end
        end
    end
end

canvas.children = { mainMenu, loadPad }
gameFocus(tav)
local snapshot = assert(Host.snapshot())
local tavKey, miraKey = "playthrough/tav-1", "playthrough/mira-1"
local quickKey, manualKey = "save/tav-1/QuickSave_8", "save/tav-1/Before the fight"
check(snapshot.follow and snapshot.key == "LoadGame", "the controller load screen is read in follow mode")
check(snapshot.focusKey == tavKey and snapshot.focusSource == "SelectedPlaythrough",
    "on a character the game's cursor is SelectedPlaythrough")
check(entry(snapshot, tavKey).expanded == true and entry(snapshot, miraKey).expanded == false,
    "a character shows the game's expanded state")
check(entry(snapshot, quickKey) and not entry(snapshot, "save/mira-1/Ancient"), "a collapsed character lists no saves")
check(not entry(snapshot, tavKey).activate and not entry(snapshot, quickKey).activate, "nothing is pressed by the graph")
check(entry(snapshot, "button/LoadBtn").label == "Collapse list" and entry(snapshot, "button/LoadBtn").value == "A",
    "a prompt is its caption and its pad button")
check(entry(snapshot, "button/DelBtn").value == "X", "delete is on X")
check(not entry(snapshot, "button/DelCampaignBtn") and not entry(snapshot, "button/RetrySyncBtn"),
    "hidden prompts are not listed")
check(snapshot.back == "button/BackBtn", "the pad's B prompt is the screen's back")
gameFocus(quick)
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == quickKey and snapshot.focusSource == "SelectedSave", "on a save the cursor is SelectedSave")
check(entry(snapshot, quickKey).position.index == 1 and entry(snapshot, quickKey).position.count == 3,
    "a save's place comes from the game's list, not from the rows it realized")
check(#driven == 0, "reading the controller screen drives nothing")

-- Navigation: the game moves, the graph speaks.
gameFocus(tav)
Nav.start()
tick()
check(last():find("tr:h591bfe6bg8120g4708gb6f1gb814d019a85f", 1, true) and last():find("Tav, expanded", 1, true),
    "opening says the screen and the character the game focused")
check(published == nil, "no keys are taken on a screen the game drives")
check(Nav.speaks() and not Nav.owns(), "the graph speaks for the screen without owning the keyboard")
local count = #spoken
tick()
check(#spoken == count, "nothing is repeated while the game's cursor stays")
gameFocus(quick)
tick()
check(last():find("QuickSave_8, Chapel Entrance", 1, true) and last():find("1 of 3", 1, true)
    and not last():find("tr:h591bfe6b", 1, true), "moving to a save says it and its real place, without the title")
gameFocus(manual)
tick()
check(last():find("Before the fight", 1, true) and last():find("2 of 3", 1, true), "the next save follows")
gameFocus(mira)
tick()
check(last():find("Mira, collapsed", 1, true), "a character after the saves says its state")
expanders[mira].props.IsExpanded = true
tick()
check(last() == "expanded", "the game expanding the character is said as a state change")
check(#driven == 0, "following drives nothing")
-- The fork's window focus (Ext.Graph.IsWindowFocused): a followed screen is not read in the background.
local focused = false
function Ext.Graph.IsWindowFocused() return focused end
local unfocused, why = Host.snapshot()
check(unfocused == nil and why == "game window unfocused", "a followed screen is not read while the game is in the background")
focused = true
check(Host.snapshot() ~= nil, "it is read again once the window has focus")
local status = Nav.status()
check(status.follow and status.focus == miraKey, "the status reports follow mode and the game's cursor")

-- A keyboard key swaps in the keyboard twin a few frames later; the cursor carries over unspoken.
gameFocus(quick)
tick()
count = #spoken
local holder = node("ListBox", { Name = "PlaythroughHolder" }, {
    node("ListBoxItem", { DataContext = tav }, { node("Expander", { Name = "Playthrough", DataContext = tav, IsExpanded = true }, {
        node("ContentPresenter", {}, { node("ls.LSListBox", { Name = "PlaythroughSavegames" }, {
            node("ListBoxItem", { DataContext = quick }), node("ListBoxItem", { DataContext = manual }) }) }),
        node("DockPanel", {}, { node("ls.LSToggleButton", { Name = "ExpanderButton" }),
            node("ls.LSButton", { CommandParameter = tav }, { text("Tav", "Content") }) }) }) }) })
local loadKeys = node("ls.UIWidget", { Name = "LoadGame", ContextName = "LoadSaveGames", DataContext = model }, {
    text("h591bfe6bg8120g4708gb6f1gb814d019a85f"), holder,
    node("StackPanel", { Name = "ButtonsContainer" }, {
        node("ls.LSButton", { Name = "LoadSaveBtn" }, { text("Load game") }),
        node("ls.LSButton", { Name = "CloseBtn", CommandParameter = "CloseWidget" }, { text("Cancel") }) }) })
canvas.children = { mainMenu }
keyboardMode = true
tick()
canvas.children = { mainMenu, loadKeys }
tick()
check(#spoken == count, "the keyboard twin on the same save says nothing, not even the title")
check(published ~= nil and Nav.owns(), "the keyboard twin takes the keys back")
check(driven[#driven] == "FocusControl", "the keyboard twin's hover is put back on the cursor")
local traced = false
for _, line in ipairs(traces) do if line:find("twin screen=LoadGame", 1, true) then traced = true end end
check(traced, "the swap is traced, never spoken")
-- And back to the pad, the game's cursor elsewhere: the entry alone.
driven = {}
gameFocus(tav)
keyboardMode = false
canvas.children = { mainMenu }
tick()
canvas.children = { mainMenu, loadPad }
tick()
check(last():find("Tav", 1, true) and not last():find("tr:h591bfe6b", 1, true), "a swap to a new place says the entry only")
check(#driven == 0, "the controller twin is not driven after a swap")
Nav.stop()

-- Outside the grace window the same screen is a new arrival again.
spoken = {}
Nav.start()
tick()
check(last():find("tr:h591bfe6b", 1, true), "a fresh visit says the title")
Nav.stop()

-- The save screen: New save is the cursor before anything is selected.
local newSave = node("ContentControl", { Tag = "NewSave" }, { text("tr:hba968e69g5b87g49fdg875dg1f84d53c2b90") })
local savePad = node("ls.UIWidget", { Name = "SaveGame_c", ContextName = "Savegames", DataContext = model }, {
    text("h486511b4gb874g4982ga86agabbac4a0f203"),
    node("StackPanel", { Name = "SavegamesListHolder" }, { node("ItemsControl", { Name = "SavegamesList" },
        { newSave, savesList.children[1], savesList.children[2] }) }),
    node("StackPanel", { Name = "ButtonPrompts" }, { prompt("OverwriteBtn", "New save", "UIAccept"),
        node("ls.LSButton", { Name = "DelCampaignBtn", Tag = "Delete campaign" }),
        prompt("BackBtn", "Back", "UICancel", { CommandParameter = "SaveGameClose" }) }) })
canvas.children = { mainMenu, savePad }
model.props.SelectedPlaythrough, model.props.SelectedSave = nil, nil
snapshot = assert(Host.snapshot())
check(snapshot.key == "SaveGame" and snapshot.focusKey == "button/NewSaveBtn" and snapshot.focusSource == "NewSave",
    "saving starts on New save, with the keyboard's key")
check(entry(snapshot, "button/NewSaveBtn").label == "tr:hba968e69g5b87g49fdg875dg1f84d53c2b90"
    and snapshot.entries[1].key == "button/NewSaveBtn", "New save comes first and is named by the game's handle")
check(entry(snapshot, "button/DelCampaignBtn").value == "hold X", "a held prompt says hold")
check(not entry(snapshot, "save/mira-1/Ancient").reason, "validity is a load concern only")
check(not Host.perform(snapshot.context, "button/NewSaveBtn", "activate") and #driven == 0,
    "the host refuses to press anything on a followed screen")

-- The name box over the save screen (SaveGameInputSaveNameDialog_c.xaml) keeps the keyboard's
-- x:Name and ContextName; ChangeNameBtn tells it apart. It is read whole when it opens, and the
-- name is the cursor once Y has put the game's focus into the TextBox.
local nameField = node("ls.LSTextBox", { Name = "SaveName", Text = "Before the bridge" })
local namePad = node("ls.UIWidget", { Name = "SaveGamePopup", ContextName = "NewSavegamePopup", DataContext = model }, {
    text("Save game", "TitleContainer"), text("Name your save", "SubtitleContainer"),
    node("Grid", { Name = "SavefileNameContainer" }, { nameField }),
    node("TextBlock", { Name = "FeedbackContainer" }),
    node("StackPanel", { Name = "ButtonContainer" }, {
        prompt("AcceptBtn", "Save", "UIAccept"), prompt("ChangeNameBtn", "Change name", "UIMessageBoxY"),
        prompt("CloseBtn", "Cancel", "UICancel", { CommandParameter = "CloseMessageBox" }) }) })
canvas.children = { mainMenu, savePad, namePad }
driven = {}
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "SaveName" and not snapshot.focusKey,
    "the controller name box is followed over the save screen, with no cursor before the game focuses the name")
check(snapshot.title == "Save game. Name your save: Before the bridge. Save, A. Change name, Y. Cancel, B",
    "its title holds the box whole: the name in it and the pad's choices: " .. tostring(snapshot.title))
check(not entry(snapshot, "name").nativeEdit and not entry(snapshot, "button/AcceptBtn").activate
    and entry(snapshot, "button/ChangeNameBtn").value == "Y" and snapshot.back == "button/CloseBtn",
    "nothing in it is the graph's to type into or press")
spoken = {}
Nav.start(); tick()
check(last() == snapshot.title, "the box is said once, whole, when it opens")
namePad.props.FocusedElement = nameField
tick()
check(last():find("Name your save", 1, true) and last():find("Before the bridge", 1, true),
    "the game's focus in the name says the name: " .. last())
nameField.props.Text = "Before the bridge 2"
tick()
check(last():find("Before the bridge 2", 1, true), "typing on the game's keyboard says the new name: " .. last())
check(published == nil and #driven == 0, "no keys taken, nothing typed or pressed")
Nav.stop()
-- The keyboard name box still waits for the keyboard.
local nameKeys = node("ls.UIWidget", { Name = "SaveGamePopup", ContextName = "NewSavegamePopup", DataContext = model }, {
    text("Save game", "TitleContainer"), node("ls.LSTextBox", { Name = "SaveName", Text = "x" }),
    node("ls.LSButton", { Name = "AcceptBtn" }, { text("Save") }), node("ls.LSButton", { Name = "CloseBtn" }, { text("Cancel") }) })
canvas.children = { mainMenu, savePad, nameKeys }
local noName, why = Host.snapshot()
check(noName == nil and why == "controller input", "the keyboard name box is not followed")

-- A controller message box over the load screen holds no focus: it is read whole on arrival.
local boxModel = node("ls.DCMessageBox", { TitleProperty = "Missing mods" })
local box = node("ls.UIWidget", { Name = "MessageBox_c", ContextName = "MessageBox", DataContext = boxModel }, {
    text("Missing mods", "Title"), text("Load anyway?", "Message"),
    node("ItemsControl", { Name = "ActionsList" }, {
        node("ls.LSButton", { Name = "Btn", Tag = "Yes", BoundEvent = "UIMessageBoxA" }),
        node("ls.LSButton", { Name = "Btn", Tag = "No", BoundEvent = "UIMessageBoxB" }) }) })
canvas.children = { mainMenu, loadPad, box }
keyboardMode = false
driven = {}
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.modal and not snapshot.focusKey, "the controller message box is followed, with no focus of its own")
check(snapshot.title == "Missing mods. Load anyway?. Yes, A. No, B", "its title holds the whole box with the pad buttons")
check(not entry(snapshot, "button/1").activate, "its buttons are the game's to press")
spoken = {}
Nav.start(); tick()
check(last() == "Missing mods. Load anyway?. Yes, A. No, B", "the box is said once, whole, when it opens")
check(published == nil and #driven == 0, "no keys taken, nothing pressed")
Nav.stop()

-- The game-over box (GameOverMessageBox, MessageBox_c.xaml) opens over the controller HUD, whose
-- portraits are buttons. The pad reader lists that HUD by x:Name (PartyLine_c) while the graph
-- names widgets by ContextName (PartyLine); the box is modal, so the HUD never counts as a modal
-- over it, and a sentence two TextBlocks carry is said once.
local overModel = node("ls.DCMessageBox", { Context = "GameOver" })
local over = node("ls.UIWidget", { Name = "MessageBox_c", ContextName = "MessageBox", DataContext = overModel }, {
    text("Game over", "Title"), text("Your party has been defeated ...", "Message"),
    text("Your party has been defeated ..."),
    node("ItemsControl", { Name = "ActionsList" }, {
        node("ls.LSButton", { Name = "Btn", Tag = "Main menu", BoundEvent = "UICancel" }),
        node("ls.LSButton", { Name = "Btn", Tag = "Load game", BoundEvent = "UIAccept" }) }) })
local partyLine = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine" }, { node("ls.LSButton", { Name = "Portrait" }) })
Pad.HUD_WIDGETS.PartyLine_c = true
canvas.children = { partyLine, over }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.modal, "the game-over box is followed over the HUD")
check(snapshot.title == "Game over. Your party has been defeated .... Main menu, B. Load game, A",
    "the box is whole, each sentence once: " .. snapshot.title)
spoken = {}
Nav.start(); tick()
check(#spoken == 1 and last() == snapshot.title, "the game-over box is said once when it opens")
tick(); tick()
check(#spoken == 1 and published == nil and #driven == 0, "and not again; no keys taken, nothing pressed")
Nav.stop()
-- A box that asks for a name holds a text field; on the pad the game types into it, and the box is
-- read whole with what the field holds (the old pad reader read these, and is gone).
over.children[#over.children + 1] = node("ls.LSTextBox", { Name = "Input", Text = "Tav" })
snapshot = assert(Host.snapshot())
check(snapshot.follow and entry(snapshot, "field").value == "Tav" and not entry(snapshot, "field").nativeEdit
    and snapshot.title:find("text field, Tav", 1, true), "the pad's text field is read, not typed into: " .. snapshot.title)
table.remove(over.children)
Pad.HUD_WIDGETS.PartyLine_c = nil

-- The controller mod check: the game's cursor walks the mod rows.
-- Each row carries the marker Tag="noEdit" (ModVerification_c.xaml); heard live as the label once.
local rowA = node("ContentControl", { Name = "contentHolder", Tag = "noEdit", DataContext = node("VMMod") }, { text("Some Mod") })
local rowB = node("ContentControl", { Name = "contentHolder", DataContext = node("VMMod") }, { text("Other Mod") })
local check_ = node("ls.UIWidget", { Name = "ModVerification_c", ContextName = "ModVerification" }, {
    text("Mods changed", "Title"), text("This save uses different mods.", "SubTitle"),
    node("ListBox", { Name = "ModList" }, { node("ListBoxItem", {}, { rowA }), node("ListBoxItem", {}, { rowB }) }),
    node("StackPanel", {}, {
        node("ls.LSButton", { Name = "ActionButton", Tag = "Toggle", BoundEvent = "UIAccept" }),
        node("ls.LSButton", { Name = "StartGameButton", Tag = "Continue", BoundEvent = "UIMessageBoxY" }),
        node("ls.LSButton", { Name = "CancelButton", Tag = "Cancel", BoundEvent = "UICancel" }) }) })
check_.props.FocusedElement = rowA
canvas.children = { mainMenu, loadPad, check_ }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.focusKey == "mod/Some Mod", "the mod check follows the game's focused mod row")
check(not snapshot.title:find("noEdit", 1, true) and not entry(snapshot, "mod/noEdit"), "a marker Tag is never spoken as a caption")
check(snapshot.title:find("Mods changed. This save uses different mods.", 1, true)
    and snapshot.title:find("Continue, Y", 1, true) and snapshot.title:find("Cancel, B", 1, true)
    and not snapshot.title:find("Some Mod", 1, true), "its title holds the explanation and the pad's choices, not the rows")
spoken = {}
Nav.start(); tick()
check(last():find("Continue, Y", 1, true) and last():find("Some Mod", 1, true), "opening says the box, then the mod under the cursor")
-- The list's own header text changing must not make the box a new screen.
local header = text("Mods changed in this save", "ListHeader")
check_.children[3].children[#check_.children[3].children + 1] = header
local before = #spoken
tick()
check(#spoken == before, "a changing list header does not repeat the box")
check_.props.FocusedElement = rowB
tick()
check(last():find("Other Mod", 1, true) and not last():find("Mods changed", 1, true), "the game moving to the next mod says that mod only")
check(#driven == 0, "nothing in the mod check is pressed by the graph")
Nav.stop()

-- The keyboard path is unchanged: a keyboard screen while the pad was last used is not read.
canvas.children = { mainMenu, loadKeys }
keyboardMode = false
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "a keyboard screen still waits for a keyboard key")
-- A controller screen no adapter claims is left alone (Trade_c is claimed by the panels adapter,
-- which this test does not load).
canvas.children = { node("ls.UIWidget", { Name = "Trade_c", ContextName = "Trade" }, {
    node("ls.LSButton", { Name = "TradeButton" }, { text("Trade") }) }) }
none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "a controller screen without a follow adapter is left alone")
-- The action radial (ActionRadials, ContextName HotBar): followed on the pad, modal over the
-- interactive HUD around it, saying the slot under the stick in short with its place.
CombatGraph = assert(loadfile(root .. "/lua/a11y-graph-combat.lua"))()
local function radialSlot(name) return node("ls.VMHotBarSlot", { CanUse = true, SlotType = "Spell",
    Content = node("ls.VMCharacterAction", { Name = name, MainCost = "Action", CostSummary = {}, SpellUpcast = {} }) }) end
local rage, bolt = radialSlot("Rage"), radialSlot("Fire Bolt")
local emptySlot = node("ls.VMHotBarSlot", { CanUse = false, SlotType = "None" })
local page = node("ls.PageView", { ItemsSource = { rage, bolt, emptySlot } })
local hotBarList = node("ls.LSListBox", { Name = "HotBarList", Tag = page })
local radial = node("ls.UIWidget", { Name = "ActionRadials", ContextName = "HotBar", Tag = rage }, { hotBarList })
local portraits = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine" }, { node("ls.LSButton", { Name = "Portrait" }) })
canvas.children = { portraits, radial }
keyboardMode = false
local radialSnapshot = Host.snapshot()
check(radialSnapshot and radialSnapshot.key == "CombatRadial" and radialSnapshot.follow, "the radial is followed over the HUD")
Nav.start(); tick()
check(not last():find("Radial menu", 1, true) and last():find("Rage", 1, true), "opening says the slot, not the wheel: " .. last())
radial.props.Tag = bolt; tick()
check(last() == "Fire Bolt, action, 2 of 3", "the stick moving says the slot and its place: " .. last())
local heard = #spoken
radial.props.Tag = emptySlot; tick()
check(#spoken == heard, "an empty slot under the stick says nothing; the game plays its sound: " .. tostring(spoken[#spoken]))
check(#driven == 0, "nothing in the radial is pressed by the graph")
Nav.stop()
print("graph-follow: " .. checks .. " checks passed")
