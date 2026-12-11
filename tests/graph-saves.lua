local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
SaveGraph = assert(loadfile(root .. "/lua/a11y-graph-saves.lua"))()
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
local function button(name, label, extra)
    local object = node("ls.LSButton", { Name = name }, label and { text(label) } or {})
    for k, v in pairs(extra or {}) do object.props[k] = v end
    return object
end
local now, published, queue, spoken, activated = 0, nil, {}, {}, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return "tr:" .. handle end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true } }
local model
-- The game's bindings: a selected save row moves SelectedSave, which enables
-- Load and shows the presenter with its Delete button.
local presenter, loadButton
local function selectSave(save)
    model.props.SelectedSave = save
    presenter.props.Visibility = save and "Visible" or "Hidden"
    loadButton.props.IsEnabled = save ~= nil and save.props.Validity == "Valid"
end
local function setExpanded(expander, value)
    expander.props.IsExpanded = value
    expander.children[1].props.Visibility = value and "Visible" or "Collapsed"
end
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "unreadable native button Content avoided")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
local focusedControl
function Ext.Graph.FocusControl(control, container)
    focusedControl = control
    if container and container.Type == "ListBoxItem" then selectSave(container.props.DataContext) end
    return true
end
function Ext.Graph.SetControlValue() error("the graph must not set game state directly") end
local scrolled = 0
function Ext.Graph.ScrollItemIntoView() scrolled = scrolled + 1; return true end
function Ext.Graph.Activate(o)
    if o.props.IsEnabled == false then return false end
    activated[#activated + 1] = o
    -- The arrow toggle is TwoWay with its Expander; the name button selects the playthrough.
    if o.expander then setExpanded(o.expander, not o.expander.props.IsExpanded) end
    if o.playthrough then model.props.SelectedPlaythrough = o.playthrough end
    return true
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys, ctrlKeys) published = { context = context, keys = keys, ctrlKeys = ctrlKeys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key, false, e.ctrl end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; nav.tick() end
local function key(nav, value, ctrl)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value, ctrl = ctrl }
    tick(nav)
end
local function last() return spoken[#spoken] or "" end

-- Live lists are fed by a CollectionSortBehavior view that Lua cannot index.
local function sorted() return setmetatable({}, { __len = function() error("attempt to get length of a userdata value") end }) end
local function save(title, place, time, extra)
    local props = { Title = title, LevelName = place, TimeString = time, PlayTimeString = "3h 10m",
        Difficulty = "Balanced", Type = "Manual", Validity = "Valid" }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMSavegame", props)
end
local quick = save("QuickSave_8", "Chapel Entrance", "24/9/2026 12:00", { Type = "Quicksave" })
local manual = save("Before the fight", "Blighted Village", "23/9/2026 18:30")
local old = save("Ancient", "Nautiloid", "1/1/2024 10:00", { Validity = "TooOld" })
local tav = node("ls.VMPlaythrough", { ProtagonistName = "Tav", PlaythroughString = "tav-1", Saves = { manual, quick } })
local mira = node("ls.VMPlaythrough", { ProtagonistName = "Mira", PlaythroughString = "mira-1", Saves = { old } })
local expanders = {}
local function playthrough(vm, saves, expanded)
    local rows = {}
    for i, s in ipairs(saves) do rows[i] = node("ListBoxItem", { DataContext = s }, { node("ContentControl", { Name = "ControlRoot" }) }) end
    local content = node("ContentPresenter", { Visibility = expanded and "Visible" or "Collapsed" }, {
        node("ls.LSListBox", { Name = "PlaythroughSavegames", DataContext = vm, ItemsSource = sorted() }, rows) })
    -- The content first (setExpanded hides children[1]), then the header's arrow and name button.
    local toggle = node("ls.LSToggleButton", { Name = "ExpanderButton" })
    local name = node("ls.LSButton", { CommandParameter = vm }, { text(vm.props.ProtagonistName, "Content") })
    local expander = node("Expander", { Name = "Playthrough", DataContext = vm, IsExpanded = expanded },
        { content, node("DockPanel", { Name = "HeaderHolder" }, { toggle, name }) })
    toggle.expander, name.playthrough = expander, vm
    expanders[vm] = expander
    return node("ListBoxItem", { DataContext = vm }, { expander })
end
local holder = node("ListBox", { Name = "PlaythroughHolder", ItemsSource = sorted() },
    { playthrough(tav, { quick, manual }, true), playthrough(mira, { old }, false) })
presenter = node("Control", { Name = "PresenterControl", Visibility = "Hidden" },
    { button("DeleteBtn", "Delete save") })
loadButton = button("LoadSaveBtn", "Load game", { IsEnabled = false })
local close = button("CloseBtn", "Cancel", { CommandParameter = "CloseWidget" })
model = node("ls.DCSavegames", { ExistingPlaythroughs = { mira, tav } })
local widget = node("ls.UIWidget", { Name = "LoadGame", ContextName = "LoadSaveGames", DataContext = model }, {
    button("CloseButton", nil, { CommandParameter = "CloseWidget" }),
    text("h591bfe6bg8120g4708gb6f1gb814d019a85f"),
    holder, presenter, node("StackPanel", { Name = "ButtonsContainer" }, { close, loadButton }) })
local mainMenu = node("ls.UIWidget", { Name = "MainMenu" }, { button("ContinueButton", "Continue") })
canvas.children = { mainMenu, widget }

local snapshot = assert(Host.snapshot())
local tavKey, miraKey = "playthrough/tav-1", "playthrough/mira-1"
local quickKey, manualKey, oldKey = "save/tav-1/QuickSave_8", "save/tav-1/Before the fight", "save/mira-1/Ancient"
check(snapshot.key == "LoadGame", "the load screen wins over the main menu behind it")
check(entry(snapshot, tavKey).label == "Tav" and entry(snapshot, tavKey).expandable
    and entry(snapshot, tavKey).expanded == true, "a character is a header showing the game's expanded state")
check(entry(snapshot, miraKey).expanded == false, "a collapsed character reads collapsed")
check(entry(snapshot, quickKey).label == "QuickSave_8, Chapel Entrance, 24/9/2026 12:00"
    and entry(snapshot, quickKey).parent == tavKey, "a save is named by title, place and time under its character")
check(not entry(snapshot, oldKey), "a collapsed character's saves are not listed, as on screen")
check(entry(snapshot, quickKey).region == entry(snapshot, tavKey).region, "a character and its saves form one zone")
check(not entry(snapshot, "button/CloseButton") and not entry(snapshot, "button/ExpanderButton"),
    "the duplicate X and the arrow toggles are not separate entries")
check(not entry(snapshot, "button/DeleteBtn"), "Delete is hidden until a save is selected")
check(snapshot.back == "button/CloseBtn", "Escape presses Cancel")
check(snapshot.initialKey == tavKey, "without a selection focus starts on the first character")
local page = Host.tooltip(snapshot.context, quickKey)
local lines = {}
for _, line in ipairs(page and page.lines or {}) do lines[#lines + 1] = line.text end
local described = table.concat(lines, " ")
check(described:find("tr:h07880ddcgf66eg4c24g9fd5g6ad2c8cf67c3", 1, true) and described:find("3h 10m", 1, true)
    and described:find("Balanced", 1, true), "Space reads type, play time and difficulty")

check(Host.perform(snapshot.context, tavKey, "focus") and model.props.SelectedSave == nil
    and not model.props.SelectedPlaythrough, "focusing a character only hovers it")
check(Host.perform(snapshot.context, manualKey, "focus") and model.props.SelectedSave == manual,
    "focusing a save selects it through its ListBoxItem")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "button/DeleteBtn"), "the selected save's Delete button appears")
check(snapshot.initialKey == manualKey, "a reopened screen starts on the game's selection")
check(Host.perform(snapshot.context, quickKey, "activate"), "Enter loads a save")
check(model.props.SelectedSave == quick and activated[1] == loadButton,
    "Enter selects the save, then presses the game's Load button")

-- Navigation through the tree.
selectSave(nil)
activated = {}
local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(last():find("Tav, expanded, 1 of 2", 1, true), "opening announces the first character, its state and position")
local keys = {}
for _, k in ipairs(published.keys) do keys[k] = true end
check(keys.ESCAPE and keys.RETURN and keys.DOWN and keys.LEFT and keys.RIGHT, "the graph owns navigation and Escape")
local ctrlKeys = {}
for _, k in ipairs(published.ctrlKeys or {}) do ctrlKeys[k] = true end
check(ctrlKeys.UP and ctrlKeys.DOWN, "Ctrl+Up/Down are owned on the zoned list")
key(nav, "DOWN")
check(last():find("QuickSave_8", 1, true) and last():find("1 of 2", 1, true) and model.props.SelectedSave == quick,
    "Down enters the character's saves, counted within the character")
key(nav, "DOWN")
check(last():find("Before the fight", 1, true) and last():find("2 of 2", 1, true), "positions count per character")
key(nav, "DOWN")
check(last():find("Mira, collapsed, 2 of 2", 1, true) and #activated == 0 and expanders[mira].props.IsExpanded == false,
    "Down reaches the next character without expanding it")
key(nav, "DOWN")
check(last():find("Mira", 1, true) and expanders[mira].props.IsExpanded == false, "Down at the end stays")
key(nav, "RIGHT")
check(#activated == 1 and activated[1] == expanders[mira].children[2].children[1],
    "Right on a collapsed character presses its arrow")
tick(nav)
check(expanders[mira].props.IsExpanded == true and last() == "expanded", "the game's new state is announced")
key(nav, "RIGHT")
check(last():find("Ancient", 1, true) and last():find("tr:h4cb97c56g2888g45c4g8b54ga92efe29d05f", 1, true)
    and model.props.SelectedSave == old, "Right on an expanded character enters its first save, with the game's reason")
key(nav, "RETURN")
check(#activated == 1 and last() == "unavailable", "Enter on an unloadable save does nothing")
old.props.Validity = "PatchNeeded"
check(entry(assert(Host.snapshot()), oldKey).reason == "tr:h878832dcg5cd8g42c2g8875gf4674c24c591",
    "a save that needs a game patch says so, in the game's words")
old.props.Validity = "TooOld"
tick(nav)
key(nav, "LEFT")
check(last():find("Mira", 1, true) and not last():find("Ancient", 1, true), "Left on a save goes to its character")
key(nav, "LEFT")
tick(nav)
check(expanders[mira].props.IsExpanded == false and last() == "collapsed", "Left on an expanded character collapses it")
snapshot = assert(Host.snapshot())
check(not entry(snapshot, oldKey), "its saves leave the list")
key(nav, "UP", true)
check(last():find("Tav", 1, true) and not last():find("QuickSave", 1, true), "Ctrl+Up jumps to the previous character")
key(nav, "DOWN", true)
check(last():find("Mira", 1, true), "Ctrl+Down jumps to the next character")
local count = #spoken
key(nav, "DOWN", true)
check(#spoken == count, "Ctrl+Down on the last character stays")
key(nav, "RETURN")
check(model.props.SelectedPlaythrough == mira, "Enter on a character presses its name, as a click does")
tick(nav)
key(nav, "UP")
check(last():find("Before the fight", 1, true) and last():find("Tav", 1, true),
    "Up from a character enters the previous character's last save, naming the character")
key(nav, "RETURN")
check(activated[#activated] == loadButton and model.props.SelectedSave == manual, "Enter loads the focused save")
tick(nav)
key(nav, "F1", true)
check(last():find("^Enter, activate%. Space, tooltip%. Ctrl%+Up and Ctrl%+Down, jump between zones%. Tab and Shift%+Tab")
    and not last():find("Backspace", 1, true), "Ctrl+F1 names the keys the graph takes on this save: " .. last())
key(nav, "TAB")
check(last():find("Actions. Delete save", 1, true), "Tab moves to the actions group")
check(#published.ctrlKeys == 1 and published.ctrlKeys[1] == "F1", "outside the zoned list Ctrl+arrows stay with the game, Ctrl+F1 is the graph's")
nav.stop()

-- Save screen: New save first, Enter on a save asks to overwrite it.
local overwrite = button("OverwriteSaveBtn", "Overwrite save", { IsEnabled = true })
local newSave = button("NewSaveBtn", "New save")
local saveWidget = node("ls.UIWidget", { Name = "SaveGame", ContextName = "Savegames", DataContext = model }, {
    text("h486511b4gb874g4982ga86agabbac4a0f203"), newSave, holder,
    node("StackPanel", { Name = "ButtonsContainer" }, { close, overwrite }) })
local gameMenu = node("ls.UIWidget", { Name = "GameMenu" }, { button("ResumeButton", "Resume") })
canvas.children = { gameMenu, saveWidget }
setExpanded(expanders[mira], true)
snapshot = assert(Host.snapshot())
check(snapshot.key == "SaveGame" and snapshot.initialKey == "button/NewSaveBtn", "saving starts on New save")
check(snapshot.entries[1].key == "button/NewSaveBtn", "New save comes before the list")
check(not entry(snapshot, oldKey).reason, "validity is a load concern only")
check(Host.perform(snapshot.context, "button/NewSaveBtn", "activate") and activated[#activated] == newSave,
    "New save presses the game's button")
check(Host.perform(snapshot.context, quickKey, "activate") and activated[#activated] == overwrite
    and model.props.SelectedSave == quick, "Enter on a save presses Overwrite for it")

-- The name popup over the save screen: the text box is edited natively.
local field = node("ls.LSTextBox", { Name = "SaveName", Text = "" })
local popup = node("ls.UIWidget", { Name = "SaveGamePopup", ContextName = "NewSavegamePopup",
    DataContext = node("ls.DCNewSavegamePopup") }, {
    text("New save", "TitleContainer"), text("Name your save", "SubtitleContainer"), field,
    node("TextBlock", { Name = "FeedbackContainer" }),
    button("CloseBtn", "Cancel", { CommandParameter = "CloseMessageBox" }), button("AcceptBtn", "Save") })
canvas.children = { gameMenu, saveWidget, popup }
snapshot = assert(Host.snapshot())
check(snapshot.key == "SaveName" and snapshot.title == "New save", "the name popup wins over the save list")
check(entry(snapshot, "name").nativeEdit and entry(snapshot, "name").label == "Name your save",
    "the name field is a native edit labelled by the subtitle")
check(entry(snapshot, "button/AcceptBtn") and snapshot.back == "button/CloseBtn", "Save and Cancel are actions")
nav = Nav.new(Host, K)
nav.start(); tick(nav)
keys = {}
for _, k in ipairs(published.keys) do keys[k] = true end
check(not keys.RETURN and not keys.LEFT and keys.TAB, "typing and Enter reach the game's text box")
check(last():find("text field", 1, true), "landing on the name says it is a text field: " .. last())
field.props.Text = "Camp"
popup.children[4].props.Text = "A save with this name already exists"
tick(nav)
snapshot = assert(Host.snapshot())
check(entry(snapshot, "name").value == "Camp" and entry(snapshot, "name").reason:find("already exists", 1, true),
    "the typed name and the game's feedback are read")
nav.stop()

model.props.RefreshSaveGames = true
canvas.children = { mainMenu, widget }
check(not Host.snapshot(), "the refresh spinner releases input")
print("graph-saves: " .. checks .. " checks passed")
