-- Following the game's own focus on the menu and settings twins: MainMenu_c, GameMenu_c, the
-- options pages (root Options_c), the controller bindings page, and the quest journal. Fixtures
-- use the x:Names of MainMenu_c.xaml, GameMenu_c.xaml, OptionTemplates_c.xaml,
-- ControllerOptions_c.xaml and JournalQuests_c.xaml.
-- The game drives these screens; the graph must never press, focus, scroll or set anything.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
JournalGraph = assert(loadfile(root .. "/lua/a11y-graph-journal.lua"))()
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
local now, published, spoken = 0, nil, {}
local driven = {}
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
function Ext.Graph.IsKeyboardMode() return false end
function Ext.Graph.CanOwnInput() return false end
-- Anything that drives the game is recorded; on a followed screen the record must stay empty.
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl", "SelectTab" }) do
    Ext.Graph[name] = function() driven[#driven + 1] = name; return true end
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log(s) error(s) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() end
function Host.release() published = nil end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
-- The menus wait 250 ms for their buttons to fade in before they attach.
local function settle() for _ = 1, 4 do tick() end end
local function last() return spoken[#spoken] or "" end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function nothingActivates(s)
    for _, row in ipairs(s.entries) do if row.activate or row.adjust then return false end end
    return true
end
local function button(name, caption, extra)
    local props = { Name = name }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props, { text(caption, "ButtonText") })
end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local function start() spoken, driven = {}, {}; Nav.start() end

-- MainMenu_c.xaml: QuitButton is the keyboard's QuitGameButton; the account buttons are prompts;
-- the mod warning is an image beside Continue; the footer TextBlocks have no x:Name.
local continue = button("ContinueButton", "Continue")
local quit = button("QuitButton", "Quit")
local menuModel = node("ls.DCMainMenu", { LegalLine = "Legal line", Data = node("Data", { VersionString = "v4.1" }) })
local mainMenu = node("ls.UIWidget", { Name = "MainMenu_c", ContextName = "MainMenu", DataContext = menuModel }, {
    node("Grid", { Name = "MainMenu" }, {
        node("Control", { Name = "buttonList" }, {
            node("Grid", { Name = "ContinueButtonContainer" }, { continue,
                node("Image", { Name = "SavegameHasUnofficialModWarningImage" }) }),
            node("Grid", { Name = "NewGameButtonContainer" }, { button("NewGameButton", "New game"),
                node("Image", { Name = "SettingsHaveUnofficialModWarningImage", Visibility = "Hidden" }) }),
            button("LoadGameButton", "Load game"), button("OptionsButton", "Options"), quit }),
        node("StackPanel", { Name = "BottomControllerHints" }, {
            prompt("SelectButton", "Select", "UIAccept"),
            prompt("SignUpButton", "Sign up", "UICreate", { IsEnabled = false, Visibility = "Collapsed" }),
            prompt("OpenAccountManagementButton", "Account: Tav", "UICreate", { IsEnabled = false }) }),
        node("StackPanel", {}, { prompt("SplitScreenKickButton", "Kick", nil, { Visibility = "Collapsed" }),
            node("LSNineSliceImage", { Name = "CurrentGameInfo" }, { text("Chapel, 3h") }) }),
        node("TextBlock", { Text = "v4.1" }), node("TextBlock", { Text = "Legal line" }) }) })
mainMenu.props.FocusedElement = continue
canvas.children = { mainMenu }
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "MainMenu/MainMenu", "the controller main menu is followed, with the keyboard's key")
check(snapshot.focusKey == "button/ContinueButton" and snapshot.focusSource == "FocusedElement",
    "the game's focused button is the cursor")
check(entry(snapshot, "button/QuitGameButton") and not entry(snapshot, "button/QuitButton"),
    "Quit shares the keyboard twin's key")
check(entry(snapshot, "button/ContinueButton").value == "tr:h61df9aeag7c90g43cbgaac8g1c3d458ebcee"
    and entry(snapshot, "button/NewGameButton").value == nil, "only a shown mod warning is read, beside its button")
local select = entry(snapshot, "button/SelectButton")
check(select and select.value == "A" and select.stop == "actions", "a prompt is its caption and its pad button")
check(not entry(snapshot, "button/SignUpButton") and not entry(snapshot, "button/SplitScreenKickButton"),
    "hidden prompts are not listed")
local account = entry(snapshot, "button/OpenAccountManagementButton")
check(account and account.stop == "account" and account.enabled ~= false and account.value == "X",
    "the account prompt is read in the account group, never as unavailable, with the button the game binds")
check(entry(snapshot, "text/LegalLine").label == "Legal line" and entry(snapshot, "text/VersionString").label == "v4.1",
    "the footer comes from the model, under the keyboard's keys")
check(nothingActivates(snapshot) and #driven == 0, "nothing on the controller main menu is the graph's to press")

start()
settle()
check(last():find("Main menu", 1, true) and last():find("Continue", 1, true), "opening says the menu and the game's button")
check(published == nil and Nav.speaks() and not Nav.owns(), "no keys are taken on the controller main menu")
mainMenu.props.FocusedElement = quit
tick()
check(last():find("Quit", 1, true) and last():find("5 of 5", 1, true) and not last():find("Main menu", 1, true),
    "the game moving down says the next button and its place")
local count = #spoken
tick()
check(#spoken == count, "a cursor that stays is not repeated")
check(#driven == 0, "following the main menu drives nothing")
Nav.stop()

-- GameMenu_c.xaml: Save, Load and the difficulty button are renamed; a blocked save explains itself
-- in the visible SaveError / LoadError text, not a tooltip; quick save and hold quick load are prompts.
local resume = button("ResumeButton", "Resume", { CommandParameter = "CloseGameMenu" })
local saveButton = button("SaveButton", "Save", { IsEnabled = false })
local gameModel = node("ls.DCGameMenu", { Data = node("Data", { VersionString = "v4.1" }) })
local gameMenu = node("ls.UIWidget", { Name = "GameMenu_c", ContextName = "GameMenu", DataContext = gameModel }, {
    node("StackPanel", { Name = "GameMenuButtonsList" }, { resume, saveButton,
        button("LoadButton", "Load", { IsEnabled = false }), button("CurrentGameSettings", "Difficulty"),
        button("OptionsButton", "Options"), button("MainMenuButton", "Main menu"),
        button("DisconnectButton", "Disconnect", { Visibility = "Collapsed" }), button("QuitButton", "Quit") }),
    node("StackPanel", { Name = "SaveLoadErrors" }, {
        node("TextBlock", { Name = "LoadError", Text = "Cannot save or load during a dialogue" }),
        node("TextBlock", { Name = "SaveError", Visibility = "Collapsed" }) }),
    node("StackPanel", { Name = "BottomPrompts" }, {
        prompt("SelectPrompt", "Select", "UIAccept"),
        prompt("QuickSave", "Quick save", "UIMessageBoxY", { IsEnabled = false }),
        prompt("QuickLoad", "Quick load", nil, { IsEnabled = false }),
        prompt(nil, "Resume", nil, { CommandParameter = "CloseGameMenuWidget" }),
        prompt("OpenFriends", "Friends", "UIMessageBoxX", { Visibility = "Collapsed" }) }) })
gameMenu.props.FocusedElement = resume
canvas.children = { gameMenu }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "GameMenu/GameMenu" and snapshot.focusKey == "button/ResumeButton",
    "the controller game menu is followed and starts on Resume")
local save, load = entry(snapshot, "button/SaveGameButton"), entry(snapshot, "button/LoadGameButton")
check(save and load and entry(snapshot, "button/CurrentGameSettingsButton") and not entry(snapshot, "button/SaveButton"),
    "renamed buttons share the keyboard twin's keys")
check(save.enabled == false and save.reason == "Cannot save or load during a dialogue"
    and load.reason == "Cannot save or load during a dialogue", "one shared error line explains both blocked buttons")
check(entry(snapshot, "button/QuickSave").value == "Y" and entry(snapshot, "button/QuickLoad").value == "hold X",
    "quick save is on Y, quick load a hold of X")
check(entry(snapshot, "button/command/CloseGameMenuWidget").value == "B", "the unnamed Resume prompt is on B")
check(not entry(snapshot, "button/OpenFriends") and not entry(snapshot, "button/DisconnectButton"), "hidden ones are not listed")
check(entry(snapshot, "text/VersionString").label == "v4.1", "the version comes from the model")
check(nothingActivates(snapshot), "nothing on the controller game menu is the graph's to press")

start()
settle()
check(last():find("Game menu", 1, true) and last():find("Resume", 1, true), "opening says the menu and Resume")
gameMenu.props.FocusedElement = saveButton
tick()
check(last():find("Save", 1, true) and last():find("unavailable", 1, true)
    and last():find("Cannot save or load during a dialogue", 1, true), "a blocked save says why, as the game shows it")
gameMenu.children[2].children[1].props.Text = "Cannot save or load in combat"
tick()
check(last() == "Cannot save or load in combat", "a new reason on the same button is said alone")
check(published == nil and #driven == 0, "following the game menu takes no keys and drives nothing")
Nav.stop()

-- An options page (GameOptions_c.xaml over OptionTemplates_c.xaml): rows are ContentPresenters in
-- the ItemsControl Options; headings are String rows the pad skips; tabs are a carousel ListBox.
local function vm(kind, props) return node(kind, props) end
local camera = vm("ls.VMOption", { ListItemType = "String", Text = "Camera" })
local invert = vm("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "INVERT_Y", Text = "Invert camera", Value = true, Enabled = true })
local speed = vm("ls.VMSliderSetting", { ListItemType = "Slider", OptionType = "CAMERA_SPEED", Text = "Camera speed", Value = 35.25, Enabled = true })
local interface = vm("ls.VMOption", { ListItemType = "String", Text = "Interface" })
local fast, slow = node("ls.VMEnumData", { Name = "Fast" }), node("ls.VMEnumData", { Name = "Slow" })
local textSpeed = vm("ls.VMComboBoxSetting", { ListItemType = "ComboBox", OptionType = "TEXT_SPEED", Text = "Text speed",
    SelectedItem = fast, ComboItems = { fast, slow }, Enabled = false })
local scaling = vm("ls.VMSliderSetting", { ListItemType = "Slider", OptionType = "UIScaling", Text = "UI scale", Value = 1 })
local optionsModel = node("ls.DCOptionsBase", { ActiveOptionsID = "GameOptions",
    Options = { camera, invert, speed, interface, textSpeed, scaling } })
local function row(model, content)
    return node("ContentPresenter", { DataContext = model }, { node("Grid", { Name = "Container" }, {
        text(model.props.Text, "label"), node("TextBlock", { Name = "PART_ValueLabel", Visibility = "Hidden" }),
        node("Control", { Name = "content", IsEnabled = false }, { content }) }) })
end
local invertRow = row(invert, node("ls.LSTickBox", { IsChecked = true }))
local speedRow = row(speed, node("ls.LSSlider", { Value = 35.25 }, { text("35.3", "SelectedOptionText") }))
local combo = node("ls.LSComboBox", { Name = "comboBox", Text = "Fast" })
local speedPreview = node("StackPanel", { Name = "PreviewHolder", DataContext = invert }, { text("Invert camera", "PreviewName") })
local textRow = row(textSpeed, combo)
local optionsPage = node("ls.UIWidget", { Name = "Options_c", ContextName = "GameOptions", DataContext = optionsModel }, {
    node("Grid", {}, { node("DockPanel", {}, {
        node("ls.LSButton", { Name = "PrevTabBtn", BoundEvent = "UITabPrev" }),
        node("ls.LSButton", { Name = "NextTabBtn", BoundEvent = "UITabNext" }),
        node("ListBox", { Name = "HeaderCarouselList" }, {
            node("ListBoxItem", { Content = "Gameplay", IsSelected = true, DataContext = node("ls.LSPanelData", { EventString = "GameOptions" }) }),
            node("ListBoxItem", { Content = "Keybindings", Visibility = "Collapsed", DataContext = node("ls.LSPanelData", { EventString = "KeybindingOptions" }) }),
            node("ListBoxItem", { Content = "Audio", DataContext = node("ls.LSPanelData", { EventString = "AudioOptions" }) }) }) }) }),
    node("StackPanel", {}, {
        text("Gameplay", "ListTitle"),
        node("ItemsControl", { Name = "Options", DataContext = optionsModel }, {
            node("ScrollViewer", { DataContext = optionsModel }, { node("ItemsPresenter", { DataContext = optionsModel }, {
                node("StackPanel", { DataContext = optionsModel }, {
                    node("ContentPresenter", { DataContext = camera }, { text("Camera") }),
                    invertRow, speedRow,
                    node("ContentPresenter", { DataContext = interface }, { text("Interface") }),
                    textRow,
                    node("ContentPresenter", { DataContext = scaling, Visibility = "Collapsed" }) }) }) }) }),
        node("ls.LSScrollViewer", { Name = "PreviewScroll" }, { speedPreview }) }),
    node("StackPanel", {}, {
        prompt("RestoreToDefaultButton", "Reset to default", nil),
        prompt(nil, "Close", "UICancel", { CommandParameter = "CloseWidget" }) }) })
optionsPage.props.FocusedElement = invertRow
canvas.children = { optionsPage }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "GameOptions/GameOptions" and snapshot.title == "Gameplay",
    "a controller options page is followed and titled by its selected tab")
check(snapshot.focusKey == "option/INVERT_Y", "the game's focused row container is the cursor")
check(entry(snapshot, "tab/GameOptions").selected and entry(snapshot, "tab/AudioOptions")
    and not entry(snapshot, "tab/KeybindingOptions"), "the tabs are read from the carousel, the hidden one left out")
check(not entry(snapshot, "option/String/Camera") and snapshot.regionTitles["option/String/Camera"] == "Camera"
    and entry(snapshot, "option/INVERT_Y").region == "option/String/Camera"
    and entry(snapshot, "option/TEXT_SPEED").region == "option/String/Interface", "headings title the rows below them")
check(not entry(snapshot, "option/UIScaling"), "the authored hidden row stays hidden")
check(entry(snapshot, "option/CAMERA_SPEED").value == "35.3" and entry(snapshot, "option/CAMERA_SPEED").valueSource == "SelectedOptionText.Text",
    "a slider says the value the slider shows")
check(entry(snapshot, "option/TEXT_SPEED").value == "Fast" and entry(snapshot, "option/TEXT_SPEED").enabled == false,
    "a list says its choice, and the option's own Enabled decides availability")
check(tostring(entry(snapshot, "button/RestoreToDefaultButton").value):find("X", 1, true)
    and entry(snapshot, "button/command/CloseWidget").value == "B",
    "close is on B; reset to default is held on the X the game binds to UICreate")
check(not entry(snapshot, "button/PrevTabBtn"), "the bumper glyphs carry no caption and are not listed")
check(nothingActivates(snapshot), "no row or tab is the graph's to press or adjust")

start()
tick()
check(last():find("Gameplay", 1, true) and last():find("Invert camera, on", 1, true) and last():find("1 of 3", 1, true),
    "opening says the tab and the focused setting, counted over settings only")
optionsPage.props.FocusedElement = speedRow
tick()
check(last():find("Camera speed, 35.3", 1, true) and last():find("2 of 3", 1, true) and not last():find("Camera.", 1, true),
    "the next setting in the same group")
optionsPage.props.FocusedElement = textRow
tick()
check(last():find("Interface. Text speed, Fast", 1, true) and last():find("unavailable", 1, true),
    "crossing a heading says it once")
textSpeed.props.SelectedItem, combo.props.Text = slow, "Slow"
tick()
check(last() == "Slow", "the game changing the value says the value alone")
check(published == nil and #driven == 0, "following the options takes no keys and drives nothing")
check(not Host.perform(snapshot.context, "tab/AudioOptions", "activate") and #driven == 0,
    "the host refuses to press a tab on a followed page")
Nav.stop()
-- The BG3Access tab on the pad (issue #50): listed after the game's tabs as on the keyboard; RB
-- opens it from the game's last tab; on it the layer takes the pad and runs the mod's pages; LB,
-- or B from the pages, goes back to the game's tab. The game's page is never driven.
do
    local Keys = assert(loadfile(root .. "/lua/a11y-world-keys.lua"))()
    local Audio = assert(loadfile(root .. "/lua/a11y-world-audio.lua"))()
    local Core = assert(loadfile(root .. "/lua/a11y-world.lua"))()
    local worldHost = { time = function() return now end, context = function() return nil end,
        translate = function(_, fallback) return fallback end, format = function(_, fallback, ...) return string.format(fallback, ...) end,
        speak = function() end, loadConfig = function() return {} end, saveConfig = function() end,
        cue = function() return true end, audioActive = function() end, stopAudio = function() end,
        publish = function() end, release = function() end, poll = function() end, held = function() return {} end,
        padMode = function() return true end }
    WorldUI = { nav = Core.new(worldHost, Keys, Audio) }
    driven = {}
    local s = assert(Host.snapshot())
    check(entry(s, "tab/BG3Access") and s.entries[3].key == "tab/BG3Access" and not s.padShoulders,
        "the tab follows the game's tabs; RB stays the game's while another tab than the last is chosen")
    local tabs = optionsPage.children[1].children[1].children[3].children
    tabs[1].props.IsSelected, tabs[3].props.IsSelected = false, true
    s = assert(Host.snapshot())
    check(s.padShoulders and s.padShoulders.RIGHT == "tab/BG3Access", "on the game's last tab RB opens the mod's")
    check(Host.perform(s.context, "tab/BG3Access", "activate"), "the tab opens")
    s = assert(Host.snapshot())
    check(s.padOwn and s.noGameFocus and s.title == "BG3Access" and entry(s, "mod/BG3Access/pages/keys").label == "Controller bindings"
        and not entry(s, "option/INVERT_Y") and s.back == "mod/back", "its pages stand in for the game's rows, and the layer takes the pad")
    check(s.initialKey == "mod/BG3Access/pages/navigation" and s.padShoulders.LEFT == "tab/AudioOptions",
        "it opens on its first page; LB goes back to the game's tab")
    check(s.padShoulders.RIGHT == "tab/BG3Access" and Host.perform(s.context, "tab/BG3Access", "activate")
        and assert(Host.snapshot()).padOwn, "RB stays on the tab, the game's page underneath untouched")
    check(Host.perform(s.context, "mod/BG3Access/pages/keys", "activate"), "A opens a page")
    s = assert(Host.snapshot())
    local first
    for _, e in ipairs(s.entries) do if e.stop == "mod" then first = e; break end end
    check(first.label == "Left stick, walk" and not first.activate and not first.adjust, "in pad mode the keys page is the pad's chords, read only")
    check(Host.perform(s.context, "mod/back", "activate"), "B goes up to the pages")
    s = assert(Host.snapshot())
    check(s.padOwn and entry(s, "mod/BG3Access/pages/navigation"), "the pages again")
    check(Host.perform(s.context, "mod/back", "activate"), "B from the pages leaves the tab")
    s = assert(Host.snapshot())
    check(not s.padOwn and entry(s, "option/INVERT_Y") and entry(s, "tab/BG3Access"), "the game's page is back, the tab still listed")
    Host.perform(s.context, "tab/BG3Access", "activate"); s = assert(Host.snapshot())
    check(Host.perform(s.context, "tab/AudioOptions", "activate"), "LB's entry, the game's tab")
    s = assert(Host.snapshot())
    check(not s.padOwn and entry(s, "option/INVERT_Y"), "LB leaves the tab too")
    check(#driven == 0, "the game's page is never driven")
    tabs[1].props.IsSelected, tabs[3].props.IsSelected = true, false
    WorldUI = nil
end

-- ControllerOptions_c.xaml: a diagram of what each button does; nothing on it takes focus.
local function binding(text_) return node("ls.VMControllerBinding", { Functionality = text_ }) end
local controllerModel = node("ls.DCControllerOptions", { ActiveOptionsID = "ControllerOptions",
    ButtonBack = binding("Open the map"), LeftTrigger = binding("Radial menu"), DPadUp = binding("Change character"),
    ButtonStart = binding("Game menu"), ButtonA = binding("Interact"), ButtonB = binding("Jump"),
    RightStick = binding("Camera") })
local function bindingItem(property)
    local model = controllerModel.props[property]
    return node("ls.LSListBoxItem", { DataContext = model }, { text(model.props.Functionality, "text") })
end
local controllerPage = node("ls.UIWidget", { Name = "Options_c", ContextName = "ControllerOptions", DataContext = controllerModel }, {
    node("ListBox", { Name = "HeaderCarouselList" }, {
        node("ListBoxItem", { Content = "Controller", IsSelected = true, DataContext = node("ls.LSPanelData", { EventString = "ControllerOptions" }) }) }),
    node("ls.LSListBox", { Name = "ControllerBindingList", IsEnabled = false }, {
        node("ls.LSListBoxItem", { DataContext = controllerModel }, { node("ls.LSListBox", { Name = "LeftBindings" }, {
            bindingItem("ButtonBack"), bindingItem("LeftTrigger"), bindingItem("DPadUp") }) }),
        node("ls.LSListBoxItem", { DataContext = controllerModel }, { node("ls.LSListBox", { Name = "LeftBindingsPS5", Visibility = "Collapsed" }, {
            bindingItem("ButtonBack") }) }),
        node("ls.LSListBoxItem", { DataContext = controllerModel }, { node("ls.LSListBox", { Name = "RightBindings" }, {
            bindingItem("ButtonStart"), bindingItem("ButtonA"), bindingItem("ButtonB"), bindingItem("RightStick") }) }) }),
    node("StackPanel", {}, { prompt(nil, "Close", "UICancel", { CommandParameter = "CloseWidget" }) }) })
canvas.children = { controllerPage }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "ControllerOptions/ControllerOptions" and not snapshot.focusKey,
    "the controller bindings page is followed, with no focus of its own")
check(entry(snapshot, "binding/1").label == "Open the map" and entry(snapshot, "binding/1").value == "View button"
    and entry(snapshot, "binding/3").value == "D-pad Up"
    and entry(snapshot, "binding/5").value == "A" and entry(snapshot, "binding/6").value == "B",
    "each binding names its button: the game's own words where it has them, else the layer's, or the prompt letter")
check(#snapshot.entries == 1 + 7 + 1, "the hidden PlayStation list is not read twice")
start()
tick()
check(last():find("Controller. Open the map, View button. Radial menu, Left trigger.", 1, true)
    and last():find("Camera, Right Stick", 1, true), "the whole diagram is read when it opens")
check(published == nil and #driven == 0, "the bindings page takes no keys and drives nothing")
Nav.stop()
-- The extender gave up waiting for the interface (issue #50, 2026-12-15): every read after that
-- raises until the update ends, and the list read with a failure put up with came back empty.
-- That update reads nothing; the next one reads the page whole and says it.
do
    local read, kids = Ext.Graph.Read, Ext.Graph.Children
    local busy = false
    local function refuse() error("Ext.Graph: the interface is busy in this update") end
    -- In the game the scan had read the focus before the list, so its own read cache answered
    -- it; here it is read after, so the fake answers it.
    Ext.Graph.Read = function(o, name)
        if busy and name ~= "FocusedElement" then refuse() end
        return read(o, name)
    end
    -- The game's page is walked list last: past a busy list nothing is left to raise.
    local c = controllerPage.children
    controllerPage.children = { c[1], c[3], c[2] }
    -- The game's focus stays on the page's tab (the tester's log: focus=tab/OpenControllerOptions).
    controllerPage.props.FocusedElement = c[1].children[1]
    Ext.Graph.Children = function(o)
        if o.props.Name == "ControllerBindingList" then busy = true end
        if busy then refuse() end
        return kids(o)
    end
    local ok = pcall(Host.snapshot)
    check(not ok, "a scan the interface was busy for is no reading of the page")
    start()
    local function tickBusy() busy = false; now = now + 100; tickFn() end
    tickBusy()
    check(#spoken == 0 and not Nav.status().active, "an update the interface was busy for says nothing")
    Ext.Graph.Children = kids
    tickBusy()
    check(last():find("Controller. Open the map, View button.", 1, true), "the next update reads the page whole: " .. last())
    Nav.stop()
    Ext.Graph.Read, Ext.Graph.Children = read, kids
    controllerPage.children, controllerPage.props.FocusedElement = c, nil
end
-- JournalQuests_c.xaml: each tree row is one ExpanderButton; the side panel's objectives are
-- ExpanderButtons too; tabs are the carousel ListBox Root; the buttons are prompts.
local function objective(description, done, steps)
    local list = {}
    for i, step in ipairs(steps or {}) do list[i] = node("ls.QuestStep", { Description = step }) end
    return node("ls.QuestObjective", { Description = description, IsCompleted = done == true, Steps = list })
end
local function questView(title, props)
    local quest = node("ls.Quest", { Title = title, IsDisabled = props.done == true, IsMainQuest = props.main == true,
        Objectives = props.objectives or {} })
    return node("ls.QuestView", { Quest = quest, MainItem = quest, QuestIsInProgress = not props.done,
        HasPlayerSeenLastUpdate = props.seen ~= false, IsExpanded = false, SubQuestViews = {} })
end
local healer = objective("Find a healer", false, { "We were taken by mind flayers." })
local nettie = objective("Talk to Nettie", true)
local cure = questView("Find a Cure", { main = true, seen = false, objectives = { healer, nettie } })
local crash = questView("Escape the Nautiloid", { main = true, done = true })
local dog = questView("Lost dog", { done = true })
local mainQuests = node("ls.QuestCategoryContainer", { QuestCategory = node("ls.QuestCategory", { Description = "Main Quest" }),
    QuestViews = { cure, crash, dog }, IsExpanded = true })
-- Archived is a keyboard filter only; the controller page has none.
local player = node("ls.JournalPlayer", { JournalItemContainers = { mainQuests }, QuestsFilter = "Archived",
    HideCompletedQuestsInCurrentList = true, SelectedJournalItemView = cure })
local journalModel = node("ls.DCJournalQuests", { CurrentPlayer = player })
local function treeRow(view, label, children)
    local toggle = node("ls.LSToggleButton", { Name = "ExpanderButton", DataContext = view }, { text(label, "Title") })
    return node("TreeViewItem", { DataContext = view }, { node("StackPanel", { Name = "Container" }, {
        node("ContentPresenter", { Name = "PART_Header" }, { toggle }),
        node("ItemsPresenter", { Name = "ItemsHost" }, children or {}) }) }), toggle
end
local cureRow, cureToggle = treeRow(cure, "Find a Cure")
local dogRow, dogToggle = treeRow(dog, "Lost dog")
local mainRow = treeRow(mainQuests, "Main Quest", { cureRow, dogRow })
local function objectiveButton(model)
    return node("ls.LSToggleButton", { Name = "ExpanderButton", DataContext = model, IsChecked = false },
        { text(model.props.Description, "Description") })
end
local healerButton, nettieButton = objectiveButton(healer), objectiveButton(nettie)
local journal = node("ls.UIWidget", { Name = "JournalQuests_c", ContextName = "JournalQuests", DataContext = journalModel }, {
    node("Control", { Name = "Navigation" }, { node("ListBox", { Name = "Root" }, {
        node("ListBoxItem", { Name = "TabQuests", Content = "h70f42b48g6d94g4fadga21egd28627f404d6", IsSelected = true }),
        node("ListBoxItem", { Name = "TabInspiration", Content = "h62619d26gd851g48a3g9c91ge21ad5928086" }) }) }),
    node("Grid", { Name = "MainPanel" }, { node("TreeView", { Name = "QuestsTreeView" }, { mainRow }) }),
    node("Grid", { Name = "SidePanel", DataContext = cure.props.Quest }, {
        text("Find a Cure", "Title"), node("ListBox", { Name = "ObjectivesList" }, { healerButton, nettieButton }) }),
    node("ls.AlignableWrapPanel", { Name = "ButtonHints" }, {
        prompt("ExpandBtn", "Expand", "UICreate", { Visibility = "Collapsed" }),
        prompt("ShowOnMapBtn", "Show on map", "UIDelete"),
        node("ls.LSToggleButton", { Name = "CompletedBtn", Tag = "Show completed", BoundEvent = "UIShowInfo", IsChecked = true }),
        prompt("CloseBtn", "Close", "UICancel", { CommandParameter = "CloseWidget" }),
        prompt("BackBtn", "Back", "UICancel", { Visibility = "Collapsed" }) }) })
journal.props.FocusedElement = cureToggle
canvas.children = { journal }
snapshot = assert(Host.snapshot())
local cureKey, dogKey = "category/Main Quest/Find a Cure", "category/Main Quest/Lost dog"
check(snapshot.follow and snapshot.key == "JournalQuests" and snapshot.focusKey == cureKey
    and snapshot.focusSource == "FocusedElement", "the controller journal follows the game's focused row")
check(entry(snapshot, dogKey) and not entry(snapshot, "category/Main Quest/Escape the Nautiloid"),
    "Hide Completed hides a finished main quest only, as the controller page does, and Archived does not apply")
check(not entry(snapshot, cureKey).selected, "the cursor is not also said as selected")
check(entry(snapshot, "tab/QuestsButton").selected and entry(snapshot, "tab/QuestsButton").label == "tr:h70f42b48g6d94g4fadga21egd28627f404d6"
    and entry(snapshot, "tab/InspirationButton"), "the carousel's tabs share the keyboard header's keys")
check(entry(snapshot, "objective/1").label == "Find a healer" and entry(snapshot, "objective/1").expandable
    and entry(snapshot, "objective/2").reason == "tr:h4e934f08g52c2g4645g9b8dg61882aecfce9",
    "the side panel's objectives are read for the focused quest")
check(entry(snapshot, "button/ShowOnMap").value == "Y" and entry(snapshot, "button/chkHideCompleted").label == "Show completed"
    and entry(snapshot, "button/Close").value == "B" and snapshot.back == "button/Close" and not entry(snapshot, "button/ExpandBtn"),
    "the shown prompts are read with their buttons")
check(nothingActivates(snapshot), "nothing in the controller journal is the graph's to press")

start()
tick()
check(last():find("Find a Cure", 1, true) and last():find("updated", 1, true), "opening says the journal and the focused quest")
journal.props.FocusedElement = healerButton
tick()
check(last():find("Find a healer", 1, true) and last():find("tr:hd8d98f58g7f2ag4621gbf38g92a0d26f29c2", 1, true),
    "moving into the objectives says the group and the objective")
healerButton.props.IsChecked = true
tick()
check(last():find("expanded", 1, true) and last():find("We were taken by mind flayers.", 1, true),
    "the game showing an objective's steps says them")
journal.props.FocusedElement = dogToggle
tick()
check(last():find("Lost dog", 1, true) and last():find("tr:h4e934f08", 1, true), "back in the tree, a finished side quest")
check(published == nil and #driven == 0, "following the journal takes no keys and drives nothing")
Nav.stop()

-- SensitiveSettings_c.xaml, the first start's content choice: the keyboard page's x:Name and
-- ContextName (FirstTimeSetup), told apart by its contentRoot; the options are ContentPresenters
-- in the ItemsControl Options, in the options pages' OptionStyle; Continue is a prompt.
local explicit = vm("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "ExplicitContent",
    Text = "Explicit Content", Value = true, Enabled = true })
local sensitiveModel = node("ls.DCSensitiveSettings", { Options = { explicit } })
local explicitRow = row(explicit, node("ls.LSTickBox", { IsChecked = true }))
local sensitivePad = node("ls.UIWidget", { Name = "SensitiveSettings", ContextName = "FirstTimeSetup", DataContext = sensitiveModel }, {
    node("Grid", { Name = "contentRoot" }, {
        text("Explicit Content", "Title"),
        node("StackPanel", {}, {
            text("This adventure contains mature and sensitive subject matter."),
            node("ItemsControl", { Name = "Options", DataContext = sensitiveModel }, {
                node("StackPanel", { DataContext = sensitiveModel }, { explicitRow }) }) }),
        prompt("NextButton", "Continue", "UIAccept", { CommandParameter = "OpenGammaCalibration" }) }) })
sensitivePad.props.FocusedElement = explicitRow
canvas.children = { sensitivePad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "FirstTimeSetup/FirstTimeSetup"
    and snapshot.title == "Explicit Content. This adventure contains mature and sensitive subject matter"
    and not entry(snapshot, "text/1"), "the pad content choice is followed, its header and explanation its title")
check(snapshot.focusKey == "option/ExplicitContent" and entry(snapshot, "option/ExplicitContent").value == true,
    "the game's focused switch is the cursor and says it is on")
check(entry(snapshot, "button/NextButton") and entry(snapshot, "button/NextButton").value == "A", "Continue is on A")
check(nothingActivates(snapshot), "nothing on the content choice is the graph's to press")
start()
tick()
check(last():find("mature and sensitive", 1, true) and last():find("Explicit Content, on", 1, true) and not last():find("..", 1, true),
    "opening says the explanation and the switch: " .. last())
explicit.props.Value = false
explicitRow.children[1].children[3].children[1].props.IsChecked = false
tick()
check(last() == "off", "the game flipping the switch says its state alone: " .. last())
check(published == nil and #driven == 0, "following the content choice takes no keys and drives nothing")
Nav.stop()
print("graph-follow-menus: " .. checks .. " checks passed")
