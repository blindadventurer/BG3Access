local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
NewGameGraph = assert(loadfile(root .. "/lua/a11y-graph-new-game.lua"))()
CharacterGraph = assert(loadfile(root .. "/lua/a11y-graph-character.lua"))()
GuardianGraph = assert(loadfile(root .. "/lua/a11y-graph-guardian.lua"))()
AbilitiesGraph = assert(loadfile(root .. "/lua/a11y-graph-abilities.lua"))()
CharacterCompletionGraph = assert(loadfile(root .. "/lua/a11y-graph-character-completion.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Navigator = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    if kind == "ls.LSButton" and props and props.Content and not children then
        children = { node("TextBlock", { Text = props.Content }) }
    end
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function button(name, label, fn, extra)
    local props = extra or {}; props.Name, props.Content = name, label
    local object = node("ls.LSButton", props); object.click = fn
    return object
end
local function str(s) return node("ls.LocaString", { Str = s }) end
local easy = node("ls.VMPreset", { Title = str("Explorer"), Description = str("Story focused.") })
local honour = node("ls.VMPreset", { Title = str("Honour"), Description = str("A single save.") })
local custom = node("ls.VMPreset", { Title = str("Custom"), Description = str("Choose your rules.") })
local model = node("ls.DCDMSettings", { Presets = { easy, honour, custom }, IsInCustomMode = false })
local itemsWrapper = setmetatable(node("ls.Collection", { Count = 3 }), {
    __len = function() error("ItemsSource is a BaseComponent, not an indexed collection") end,
    __index = function(_, key) if type(key) == "number" then error("BaseComponent has no numeric indexing") end end,
})
local presetList = node("ListBox", { Name = "PresetList", ItemsSource = itemsWrapper, SelectedIndex = 0 })
local main = node("ls.UIWidget", { Name = "MainMenu" }, { button("NewGameButton", "New game") })
local dm = node("ls.UIWidget", { Name = "DMSettings", DataContext = model })
local info = node("ls.UIWidget", { Name = "DMSettingsMoreInfo" })
local canvas = node("Canvas", {}, { main, dm })
local writes, clicks, focusContainer, focused, now = 0, 0, nil, nil, 0
local spoken, queue, published, errors = {}, {}, nil, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(s) return s end } }
function Ext.Graph.GetRoot() return canvas end
local propertyReads = {}
function Ext.Graph.Read(o, p)
    assert(o.props, "only current UI objects")
    assert(not (o.Type == "ls.LSButton" and p == "Content"), "native LocaString Content is unreadable")
    propertyReads[o] = propertyReads[o] or {}
    propertyReads[o][p] = (propertyReads[o][p] or 0) + 1
    return o.props[p] ~= nil, o.props[p]
end
function Ext.Graph.Children(o) return o.children end
-- An attached property as its owner stamps it on a child (DockPanel.Dock).
function Ext.Graph.ReadAttached(o, owner, name)
    local value = o.props[owner.Type:match("[^.]+$") .. "." .. name]
    return value ~= nil, value
end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl(control, container)
    focused, focusContainer = control, container
    if container then container.props.IsSelected = true end
    return true
end
function Ext.Graph.Activate(control)
    clicks = clicks + 1
    assert(control.props.IsEnabled ~= false, "disabled native control must not activate")
    if control.click then control.click() end
    return true
end
function Ext.Graph.SetControlValue(control, property, value)
    writes = writes + 1
    control.props[property] = value
    if property == "IsSelected" and control.onSelected then control.onSelected() end
    local dc = control.props.DataContext
    if dc and property == "SelectedIndex" then
        dc.props.SelectedValue = dc.props.Options[value + 1]
        control.props.Text = dc.props.SelectedValue.props.Name
    elseif dc and property == "Value" then dc.props.Value = value end
    return true
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.translate(key, fallback) return fallback or key end
function Host.log(s) errors[#errors + 1] = s end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.release() published = nil; queue = {} end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key, e.shift end end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local confirm = button("ConfirmBtn", "Start", function() model.props.IsInCustomMode = true end)
local cancel = button("CancelBtn", "Back", function() model.props.IsInCustomMode = false end)
local more = button("MoreInfoButton", "More information", function() canvas.children = { info, dm, main } end)
local close = button("CancelBtn", "Close", function() canvas.children = { main, dm } end,
    { CommandParameter = "CloseWidget" })
info.children = { node("TextBlock", { Text = "Honour rules" }), node("TextBlock", { Text = "Death ends the run." }), close }
dm.children = { node("Control", { Name = "TitleText", Tag = "Choose difficulty" }), presetList, more, confirm, cancel }
local function entry(snapshot, key)
    for _, e in ipairs(snapshot.entries) do if e.key == key then return e end end
end
local snapshot = assert(Host.snapshot())
check(snapshot.key == "DMSettings/presets", "difficulty takes priority over Main Menu")
check(entry(snapshot, "preset").value == "Explorer", "preset uses game localized Title.Str")
check(entry(snapshot, "preset/description").label == "Story focused.", "description is independently readable")
check(entry(snapshot, "preset/description").stop == "description", "description has its own Tab zone")
local crossplay = node("ls.LSToggleButton", { Name = "CrossplayBtn", DataContext = model }, {
    node("TextBlock", { Text = "Crossplay" }) })
dm.children[#dm.children + 1] = crossplay; model.props.Crossplay = false
check(entry(Host.snapshot(), "button/CrossplayBtn").value == false, "crossplay reads its authored binding without Nullable Bool")
model.props.Crossplay = true
check(entry(Host.snapshot(), "button/CrossplayBtn").value == true, "crossplay state refreshes from the model")
dm.children[#dm.children] = nil
local page = Host.tooltip(snapshot.context, "preset")
check(page and page.lines[1].text == "Story focused.", "Space opens selected preset description")
check(Host.perform(snapshot.context, "preset", "focus"), "preset can be focused")
check(focused == presetList and focusContainer == nil and writes == 0, "browsing does not select a list container")
check(not Host.perform(snapshot.context, "preset", "adjust", -1)
    and not Host.perform(snapshot.context, "preset", "adjust", 1) and writes == 0,
    "graph cannot replace native preset key handling with a property write")
presetList.props.SelectedIndex = 1 -- selection reported after the game handles its real key
snapshot = Host.snapshot()
check(entry(snapshot, "preset").value == "Honour", "new selected value is read back")
check(Host.perform(snapshot.context, "button/MoreInfoButton", "activate"), "Honour information invokes real button")
local modalSnapshot = Host.snapshot()
check(modalSnapshot.key:find("DMSettingsMoreInfo", 1, true) == 1, "modal wins regardless of widget traversal order")
check(not Host.perform(snapshot.context, "button/ConfirmBtn", "activate"), "parent context cannot start a game behind a modal")
check(#modalSnapshot.entries == 3 and modalSnapshot.back == "button/1", "modal exposes text and its real close action")
check(Host.perform(modalSnapshot.context, modalSnapshot.back, "activate"), "modal closes through the game button")
confirm.props.IsEnabled = false
local beforeClicks = clicks
check(not Host.perform(snapshot.context, "button/ConfirmBtn", "activate") and clicks == beforeClicks,
    "disabled confirmation never reaches the native click handler")
confirm.props.IsEnabled = true

local choices = { node("ls.Option", { Name = "Balanced" }), node("ls.Option", { Name = "Tactician" }) }
local choiceModel = node("ls.Setting", { Text = "Enemy aggression", ListItemType = "ComboBox",
    Options = choices, SelectedValue = choices[1] })
local toggleModel = node("ls.Setting", { Text = "Single save", ListItemType = "TickBox", Value = false })
local sliderModel = node("ls.Setting", { Text = "Camp cost", ListItemType = "Slider", Value = 2 })
local choiceControl = node("ls.LSComboBox", { DataContext = choiceModel, Text = "Balanced", SelectedIndex = 0 })
local toggleControl = node("ls.LSToggleButton", { DataContext = toggleModel, IsChecked = false })
toggleControl.click = function() toggleModel.props.Value = not toggleModel.props.Value end
local sliderControl = node("Slider", { DataContext = sliderModel, Value = 2, Minimum = 1, Maximum = 5,
    SmallChange = 1, LargeChange = 3 })
local choiceRow = node("ListBoxItem", { DataContext = choiceModel }, { choiceControl })
local toggleRow = node("ListBoxItem", { DataContext = toggleModel }, { toggleControl })
local sliderRow = node("ListBoxItem", { DataContext = sliderModel }, { sliderControl })
local optionsList = node("ListBox", { Name = "Options" }, { choiceRow, toggleRow, sliderRow })
model.props.CustomSettings = { choiceModel, toggleModel, sliderModel }
local preview = node("StackPanel", { Name = "SelectedItemDescription", DataContext = choiceModel }, {
    node("TextBlock", { Text = "Enemy tactics and aggression." }) })
dm.children[#dm.children + 1] = optionsList
dm.children[#dm.children + 1] = preview
model.props.IsInCustomMode = true
snapshot = Host.snapshot()
local choiceKey, toggleKey, sliderKey = "option/ComboBox/Enemy aggression", "option/TickBox/Single save", "option/Slider/Camp cost"
check(snapshot.key == "DMSettings/custom" and not entry(snapshot, "preset"), "custom page has its own navigation state")
check(entry(snapshot, toggleKey).value == false, "unchecked custom setting stays false")
check(Host.perform(snapshot.context, choiceKey, "adjust", 1), "custom choice uses Options collection")
check(choiceModel.props.SelectedValue == choices[2] and entry(Host.snapshot(), choiceKey).value == "Tactician",
    "custom choice reports SelectedValue and rendered Text")
check(Host.perform(snapshot.context, toggleKey, "activate") and toggleModel.props.Value,
    "toggle follows native click instead of writing model")
check(Host.perform(snapshot.context, sliderKey, "adjust", 1, true) and sliderModel.props.Value == 5,
    "large slider step clamps to actual maximum")
check(not Host.perform(snapshot.context, sliderKey, "adjust", 1), "slider upper bound is respected")
check(Host.perform(snapshot.context, sliderKey, "adjust", -1) and sliderModel.props.Value == 4,
    "small slider adjustment uses the real control step")
choiceControl.props.IsEnabled = false
check(entry(Host.snapshot(), choiceKey).enabled == false and not Host.perform(snapshot.context, choiceKey, "adjust", -1),
    "disabled custom choice remains readable but cannot change")
choiceControl.props.IsEnabled = true
page = Host.tooltip(snapshot.context, choiceKey)
check(page and page.lines[1].text == "Enemy tactics and aggression.", "custom choice reads only matching preview")
optionsList.children = { toggleRow, sliderRow }
local scrolled = 0
function Ext.Graph.ScrollItemIntoView(list, item)
    assert(list == optionsList and item == choiceModel)
    scrolled = scrolled + 1; optionsList.children = { choiceRow, toggleRow, sliderRow }; return true
end
check(not entry(Host.snapshot(), choiceKey).ready, "unrealized custom option remains in graph")
local ok, reason = Host.perform(snapshot.context, choiceKey, "focus")
check(not ok and reason == "pending" and scrolled == 1, "unrealized custom option requests native realization")
check(Host.perform(snapshot.context, choiceKey, "focus"), "realized option resolves fresh and focuses")

-- Existing navigator provides per-page cursor restoration and discards queued
-- actions when the topmost snapshot changes, including modal replacement.
model.props.IsInCustomMode = false
local nav = Navigator.new(Host, K); nav.start()
local function step(key, shift)
    if key then assert(published); queue[#queue + 1] = { context = published.context, key = key, shift = shift } end
    now = now + 100; nav.tick()
end
local function owns(key)
    for _, k in ipairs(published.keys) do if k == key then return true end end
    return false
end
step()
check(not owns("LEFT") and not owns("RIGHT") and owns("TAB") and owns("RETURN"),
    "only horizontal preset keys pass to the game's original handlers")
local beforeWrites, beforeNativeClicks = writes, clicks
presetList.props.SelectedIndex = 0; step()
check(spoken[#spoken] == "Explorer" and writes == beforeWrites and clicks == beforeNativeClicks,
    "native selection changes are announced without a second action")
step("RIGHT") -- a formerly captured key must not become a second adjustment
check(presetList.props.SelectedIndex == 0 and writes == beforeWrites, "stale captured preset arrow has no side effect")
step("SPACE")
check(nav.status().tooltipDepth == 1 and owns("LEFT") and owns("RIGHT"),
    "tooltip reader captures arrows even when opened from native-adjust selector")
step("ESCAPE")
check(nav.status().tooltipDepth == 0 and not owns("LEFT"), "closing tooltip restores native preset input")
step("TAB")
check(nav.status().focus == "preset/description" and owns("LEFT") and owns("RIGHT"),
    "first Tab lands in description and prevents difficulty changes from that zone")
check(spoken[#spoken]:find("Description. Story focused.", 1, true), "description zone is named on entry")
step("TAB", true)
check(nav.status().focus == "preset" and not owns("LEFT"), "Shift Tab returns to native difficulty selector")
check(spoken[#spoken] == "Difficulty, Explorer", "returning to difficulty speaks its short label and value without list role")
step("TAB"); step("TAB")
check(nav.status().focus == "button/MoreInfoButton", "Tab moves to difficulty actions")
step("RETURN"); step()
check(nav.status().screen:find("DMSettingsMoreInfo", 1, true) == 1, "navigator attaches to information modal")
step("ESCAPE"); step()
check(not published, "dismissed modal waits for the parent to settle")
now = now + 250; nav.tick()
check(nav.status().focus == "button/MoreInfoButton", "closing modal restores its invoking control")
step("DOWN"); step("RETURN"); step()
check(nav.status().screen == "DMSettings/custom", "confirm transition attaches custom page")
check(owns("LEFT") and owns("RIGHT"), "custom settings keep graph-owned horizontal adjustments")
step("ESCAPE"); step()
check(nav.status().screen == "DMSettings/presets" and nav.status().focus == "button/ConfirmBtn",
    "custom Back restores preset-page cursor")
nav.stop()

local msgModel = node("ls.DCMessageBox", { Context = "ConfirmNewGame" })
local accept = button("Btn", "Yes", nil, { BoundEvent = "UIAccept" })
local reject = button("Btn", "No", nil, { BoundEvent = "UICancel" })
local message = node("ls.UIWidget", { Name = "Dialog_box", ContextName = "MessageBox", DataContext = msgModel }, {
    node("TextBlock", { Text = "Confirm" }), node("TextBlock", { Text = "Start with these rules?" }), accept, reject })
local formattedMessage = message.children[2]
formattedMessage.props.Text = "[ForceUpdate]"
formattedMessage.props.Inlines = { node("Run", { Text = "Start with " }),
    node("Span", { Inlines = { node("Run", { Text = "these rules?" }) } }) }
canvas.children = { dm, message }
snapshot = Host.snapshot()
check(snapshot.back == "button/2" and #snapshot.entries == 4, "repeated message-box button names have distinct actions")
check(entry(snapshot, "text/2").label == "Start with these rules?", "popup reads formatted runs instead of ForceUpdate sentinel")
local tutorialModel = node("ls.DCMessageBox", { CheckBoxLabelProperty = "Enable tutorials", CheckBoxValueProperty = true })
local tutorialCheck = node("ls.LSToggleButton", { Name = "CheckBox", DataContext = tutorialModel })
tutorialCheck.click = function() tutorialModel.props.CheckBoxValueProperty = not tutorialModel.props.CheckBoxValueProperty end
local tutorialRow = node("StackPanel", {}, { tutorialCheck, node("TextBlock", { Text = "Enable tutorials" }) })
message.children[#message.children + 1] = tutorialRow
local tutorialSnapshot = Host.snapshot()
local tutorialKey = "button/3"
check(entry(tutorialSnapshot, tutorialKey).role == "TickBox" and entry(tutorialSnapshot, tutorialKey).value == true
    and not entry(tutorialSnapshot, "text/3"), "icon-only tutorial checkbox uses its sibling label binding and real value once")
check(Host.perform(tutorialSnapshot.context, tutorialKey, "activate")
    and entry(Host.snapshot(), tutorialKey).value == false, "tutorial checkbox clicks its native control and reports off")
tutorialCheck.props.IsEnabled = false
check(not Host.perform(tutorialSnapshot.context, tutorialKey, "activate"), "disabled tutorial checkbox cannot toggle")
message.children[#message.children] = nil
check(Host.perform(snapshot.context, "button/2", "activate"), "cancel action is independently invokable")
message.children[2].props.Text = "A different question"
check(not Host.perform(snapshot.context, "button/1", "activate"), "changed dialog body rejects stale queued confirmation")
message.children[#message.children + 1] = node("ls.LSTextBox", { Name = "Input", Text = "Camp" })
local named = Host.snapshot()
check(named and entry(named, "field").nativeEdit and entry(named, "field").value == "Camp" and named.initialKey == "field",
    "a text-entry dialog is typed into as the save name popup is, starting in its field")
message.children[#message.children] = nil
canvas.children = { dm, node("ls.UIWidget", { Name = "UnknownModal" }, { button("Go", "Go") }) }
check(Host.snapshot() == nil, "unknown interactive overlay still blocks new game actions")
canvas.children = { dm, node("ls.UIWidget", { Name = "LoadingScreen" }) }
check(Host.snapshot() == nil, "loading yields to passive reader")
canvas.children = { dm }; dm.props.Name, dm.props.ContextName = "DMSettings_c", "DMSettings"
check(Host.snapshot() == nil, "controller template is not driven as keyboard controls")
dm.props.Name = "DMSettings"
dm.children = { presetList, button("StartGameButton", "Start game"), button("CancelButton", "Back") }
local followed = Host.snapshot()
check(followed and followed.follow and not entry(followed, "button/StartGameButton").activate,
    "the shared-root controller layout is told by its authored controls and followed, never pressed")

-- Character creation uses selection controls, not settings containers. Browsing
-- must not call the native focus helper with a selectable container or target.
local customOrigin = node("ls.VMSelectableOrigin", { Id = "custom", Name = "Custom", IsCustom = true })
local storyOrigin = node("ls.VMSelectableOrigin", { Id = "story", Name = "Story hero", IsCustom = false })
local lockedOrigin = node("ls.VMSelectableOrigin", { Id = "locked", Name = "Taken hero", IsCustom = false,
    Enabled = false, DisableReason = "Another player chose this origin" })
local ccModel = node("ls.DCCharacterCreation", { CharacterCreationStep = "Origin",
    SelectableOrigins = { customOrigin, storyOrigin, lockedOrigin }, SelectedOrigin = customOrigin })
local function ccChoice(dc, selected)
    return node("ListBoxItem", { DataContext = dc, IsSelected = selected, IsEnabled = dc.props.Enabled ~= false }, {
        node("StackPanel", { Name = "base" }, { node("TextBlock", { Text = dc.props.Name }) }) })
end
local customItem, storyItem, lockedItem = ccChoice(customOrigin, true), ccChoice(storyOrigin, false), ccChoice(lockedOrigin, false)
local originList = node("ListBox", { Name = "customOrigins" }, { customItem })
local storyList = node("ListBox", { Name = "presetOrigins" }, { storyItem, lockedItem })
storyItem.onSelected = function()
    customItem.props.IsSelected = false; ccModel.props.SelectedOrigin = storyOrigin
end
local function ccTab(id, label, selected)
    return node("ListBoxItem", { Name = id, Tag = "internal_not_a_label", IsSelected = selected }, {
        node("TextBlock", { Name = "label", Text = label }), node("TextBlock", { Name = "selection", Text = "" }) })
end
local originTab, raceTab, abilityTab = ccTab("originTab", "Origin", true), ccTab("raceTab", "Race", false), ccTab("abilityTab", "Abilities", false)
local tabList = node("ListBox", { Name = "gameplayTabs" }, { originTab, raceTab, abilityTab })
local originPanel = node("StackPanel", { Name = "originPanel" }, {
    originList, storyList, node("TextBlock", { Text = "Choose a hero or create your own." }),
    node("TextBlock", { Text = "Hidden text", IsVisible = false }) })
local ccBack = button("ExitCC", "Leave creation")
local ccContinue = button("GameplayProceedButton", "Continue", nil, { IsEnabled = false })
local gameplay = node("Control", { Name = "gamePlayPage" }, { tabList, originPanel, ccContinue, ccBack })
local cc = node("ls.UIWidget", { Name = "CharacterCreation", ContextName = "CharacterCreation", DataContext = ccModel }, { gameplay })
canvas.children = { cc }
snapshot = assert(Host.snapshot())
local customId, storyId, lockedId = "choice/customOrigins/custom", "choice/presetOrigins/story", "choice/presetOrigins/locked"
check(snapshot.initialKey == customId and entry(snapshot, customId).selected, "creation starts on selected origin")
check(entry(snapshot, "tab/originTab").label == "Origin", "tab reads rendered caption, never internal Tag")
check(entry(snapshot, "text/originPanel/1").label == "Choose a hero or create your own."
    and not entry(snapshot, "text/originPanel/2"), "description excludes choice captions and hidden text")
check(not entry(snapshot, lockedId).enabled and entry(snapshot, lockedId).reason == "Another player chose this origin",
    "locked origin exposes its real disabled reason")
function Ext.Graph.ScrollItemIntoView() return true end
local realFocus = Ext.Graph.FocusControl
function Ext.Graph.FocusControl(control, container, ...)
    if control.Type == "ListBoxItem" then control.props.IsSelected = true end
    return realFocus(control, container, ...)
end
check(Host.perform(snapshot.context, storyId, "focus") and focused == cc and focusContainer == nil
    and not storyItem.props.IsSelected and ccModel.props.SelectedOrigin == customOrigin,
    "browsing a character choice does not commit it or focus its selectable container")
check(Host.perform(snapshot.context, storyId, "activate") and ccModel.props.SelectedOrigin == storyOrigin,
    "Enter selects through the live IsSelected dependency property")
check(not Host.perform(snapshot.context, lockedId, "activate"), "locked origin cannot be selected")
check(not Host.perform(snapshot.context, "button/GameplayProceedButton", "activate"), "incomplete character cannot continue")
local ccReader = Navigator.new(Host, K); ccReader.start()
local function ccStep(key)
    if key then assert(published); queue[#queue + 1] = { context = published.context, key = key } end
    now = now + 100; ccReader.tick()
end
ccStep()
check(ccReader.status().focus == storyId, "creation navigator lands on actual selected origin")
ccStep("TAB")
check(ccReader.status().focus == "text/originPanel/1", "creation descriptions have a separate Tab zone")
ccStep("TAB")
check(ccReader.status().focus == "button/GameplayProceedButton", "disabled Continue remains reachable for explanation")
ccReader.stop()
local elf = node("ls.VMSelectable", { Id = "elf", Name = "Elf" })
ccModel.props.SelectableRaces = { elf }
local elfItem = ccChoice(elf, true)
local raceList = node("ListBox", { Name = "raceListBox" }, { elfItem })
local racePanel = node("StackPanel", { Name = "racePanel" }, { raceList, node("TextBlock", { Text = "Elven traits." }) })
racePanel.props.IsVisible = false
gameplay.children[#gameplay.children + 1] = racePanel
raceTab.onSelected = function()
    originTab.props.IsSelected = false; originPanel.props.IsVisible = false; racePanel.props.IsVisible = true
end
snapshot = Host.snapshot()
check(Host.perform(snapshot.context, "tab/raceTab", "focus") and not raceTab.props.IsSelected,
    "browsing a section does not open it")
check(Host.perform(snapshot.context, "tab/raceTab", "activate"), "section selection uses real IsSelected path")
local raceSnapshot = assert(Host.snapshot())
check(raceSnapshot.key ~= snapshot.key and entry(raceSnapshot, "choice/raceListBox/elf")
    and not entry(raceSnapshot, customId), "section transition replaces old choices and context")
check(not Host.perform(snapshot.context, storyId, "activate"), "old origin action is rejected after a tab transition")
raceList.children = {}
function Ext.Graph.ScrollItemIntoView(list, dc)
    assert(list == raceList and dc == elf); raceList.children = { elfItem }; return true
end
ok, reason = Host.perform(raceSnapshot.context, "choice/raceListBox/elf", "focus")
check(not ok and reason == "pending", "unrealized character choice uses bounded native realization")
check(Host.perform(raceSnapshot.context, "choice/raceListBox/elf", "focus"), "realized choice is re-resolved on next operation")
canvas.children = { cc, message }; message.children[#message.children] = nil
check(Host.snapshot().key:find("MessageBox", 1, true) == 1, "character creation confirmation takes priority over parent")
canvas.children = { cc }
ccModel.props.CharacterCreationStep = "Naming"
check(Host.snapshot() == nil, "name-entry stage yields rather than claiming an unfinished editor")
ccModel.props.CharacterCreationStep = "Origin"
racePanel.props.IsVisible = false; raceTab.props.IsSelected = false; abilityTab.props.IsSelected = true
check(entry(Host.snapshot(), "pending-section") ~= nil, "unfinished section keeps tabs accessible and states its limitation")

-- Character documents keep inline links, including a card which Noesis must
-- materialize after the request. Every link is resolved from fresh UI objects.
local managedTip = node("ls.LSTooltip", { Inline = false, IsOpen = false, Content = node("ls.TooltipData") })
local term = node("ls.LSSpan", { Text = "Saving Throws", TagTooltip = "SavingThrow", ToolTip = managedTip })
local richText = node("TextBlock", { Text = "Wisdom helps Saving Throws.", Inlines = { term } })
local abilityTip = node("ls.LSTooltip", { PlacementTarget = false, IsOpen = false, Content = node("ls.VMAbility") })
local abilityName = node("Control", { Name = "AbilityName", ToolTip = abilityTip }, {
    node("TextBlock", { Text = "Wisdom" }) })
local proficiency = node("StackPanel", { Name = "ProficiencyBonus", ToolTip = "Add this bonus to proficient rolls." }, {
    node("TextBlock", { Text = "Proficiency bonus" }), node("TextBlock", { Text = "+2" }) })
local spell = node("ls.VMSpell", { Name = "Fire Bolt" })
local spellIcon = node("Grid", { Name = "base", DataContext = spell, ToolTip = "Deal fire damage." }, {
    node("TextBlock", { Text = "I" }) })
local spellButton = button("SpellPreview", nil)
spellButton.children = { spellIcon }
local abilityPanel = node("Grid", { Name = "abilityPanel" }, { richText, abilityName, proficiency, spellButton })
gameplay.children[#gameplay.children + 1] = abilityPanel
local function entryLabel(s, label)
    for _, e in ipairs(s.entries) do if e.label == label then return e end end
end
snapshot = assert(Host.snapshot())
local richEntry = assert(entryLabel(snapshot, "Wisdom helps Saving Throws."))
page = assert(Host.tooltip(snapshot.context, richEntry.key))
check(#page.lines[1].refs == 1, "character description retains its inline tooltip link")
local termTarget = page.lines[1].refs[1].target
local pendingPage, pendingReason = Host.tooltip(snapshot.context, richEntry.key, termTarget)
check(not pendingPage and pendingReason == "pending" and managedTip.props.Inline == term and managedTip.props.IsOpen,
    "following an unopened inline card requests its real owner and waits for rendering")
managedTip.children = { node("TextBlock", { Text = "Resist an effect." }) }
page = assert(Host.tooltip(snapshot.context, richEntry.key, termTarget))
check(page.lines[1].text == "Resist an effect.", "requested inline tooltip reads the game's rendered card")
Host.clearTooltips()
check(managedTip.props.IsOpen == false, "closing reader closes only the tooltip it opened")
local abilityEntry = assert(entryLabel(snapshot, "Wisdom"))
pendingPage, pendingReason = Host.tooltip(snapshot.context, abilityEntry.key)
check(not pendingPage and pendingReason == "pending" and abilityTip.props.PlacementTarget == abilityName,
    "ability tooltip is requested from its visible control")
abilityTip.children = { node("TextBlock", { Text = "Awareness and intuition." }) }
page = assert(Host.tooltip(snapshot.context, abilityEntry.key))
check(page.lines[1].text == "Awareness and intuition.", "ability card reads after native layout")
Host.clearTooltips()
check(not abilityTip.props.IsOpen, "ability popup closes with its reader")
local profEntry = assert(entryLabel(snapshot, "Proficiency bonus"))
check(profEntry.value == "+2", "tooltip owner keeps the visible proficiency value with its label")
check(Host.tooltip(snapshot.context, profEntry.key).lines[1].text == "Add this bonus to proficient rolls.",
    "proficiency tooltip is reachable in description zone")
local spellEntry = assert(entryLabel(snapshot, "Fire Bolt"))
local oldClicks = clicks
check(Host.perform(snapshot.context, spellEntry.key, "focus") and not Host.perform(snapshot.context, spellEntry.key, "activate")
    and clicks == oldClicks, "browsing a spell explanation does not select or cast it")
check(Host.tooltip(snapshot.context, spellEntry.key).lines[1].text == "Deal fire damage.",
    "icon-only spell tooltip uses the visible spell's name, not its level number")
local hiddenTip = node("Control", { IsVisible = false, ToolTip = "Secret", DataContext = node("ls.VMSpell", { Name = "Hidden spell" }) })
abilityPanel.children[#abilityPanel.children + 1] = hiddenTip
check(not entryLabel(Host.snapshot(), "Hidden spell"), "hidden tooltip owners are excluded")
-- The game names a feature only by NameCTS, a translated string object with its words on Text.
local featureIcon = node("Grid", { DataContext = node("ls.VMFeatureBoost", {
    NameCTS = node("ls.TranslatedString", { Text = "Darkvision" }) }), ToolTip = "See in the dark." })
-- Anything else that carries a NameCTS too keeps the name the game shows for it.
local details = node("ContentPresenter", { Name = "DetailsSection" }, { featureIcon,
    node("Grid", { DataContext = node("ls.VMSpell", { DisplayName = "Shield",
        NameCTS = node("ls.TranslatedString", { Text = "Shield of the context" }) }), ToolTip = "Raise a ward." }),
    -- A context string with a gap the game fills from its parameters as it draws it.
    node("Grid", { DataContext = node("ls.VMFeatureBoost", { NameCTS = node("ls.VMContextTransString", {
        Text = "Level [2] spell slots unlocked", Params = { node("ls.VMContextTransStringParam", { Text = "x" }),
            node("ls.VMContextTransStringParam", { Text = "1" }) } }) }), ToolTip = "Two slots." }) })
local summary = node("Control", { Name = "Summary" }, { node("StackPanel", { ToolTip = "Your initiative bonus." }, {
    node("TextBlock", { Text = "Initiative" }) }) })
gameplay.children[#gameplay.children + 1] = details
cc.children[#cc.children + 1] = summary
local detailsSnapshot = Host.snapshot()
local featureEntry = assert(entryLabel(detailsSnapshot, "Darkvision"))
check(Host.tooltip(detailsSnapshot.context, featureEntry.key).lines[1].text == "See in the dark.",
    "class details include icon-only feature tooltips")
check(entryLabel(detailsSnapshot, "Shield") and not entryLabel(detailsSnapshot, "Shield of the context"),
    "only a feature boost is named by NameCTS first; a spell keeps the name the game shows")
check(entryLabel(detailsSnapshot, "Level 1 spell slots unlocked"), "a context string's gap is filled from its parameter")
local summaryEntry = assert(entryLabel(detailsSnapshot, "Initiative"))
check(Host.tooltip(detailsSnapshot.context, summaryEntry.key).lines[1].text == "Your initiative bonus.",
    "visible character summary tooltips remain reachable")
check(summaryEntry.stop == "sheet" and featureEntry.stop == "description"
    and detailsSnapshot.stopTitles.sheet == "Character sheet",
    "the character sheet is a stop of its own, apart from the description of the choice")
do
    local sheetAt, descriptionAt
    for i, e in ipairs(detailsSnapshot.entries) do
        if e.stop == "sheet" and not sheetAt then sheetAt = i end
        if e.stop == "description" then descriptionAt = i end
    end
    check(sheetAt and descriptionAt and descriptionAt < sheetAt, "the character sheet comes after the description")
end
local countWisdom = 0
for _, e in ipairs(detailsSnapshot.entries) do if e.label == "Wisdom" then countWisdom = countWisdom + 1 end end
check(countWisdom == 1, "tooltip owner and its caption do not become duplicate description entries")
do -- The class's icon-only "Details" button opens its proficiencies pop-out.
    local loca = Ext.Loca.GetTranslatedString
    Ext.Loca.GetTranslatedString = function(s)
        if s == "hed33453fg7adfg4057g98c8g7ed6447c7475" then return "Details" end
        return loca(s)
    end
    local opened = false
    local detailsButton = node("ls.LSButton", { Name = "ClassDetailsButton" }); detailsButton.click = function() opened = true end
    gameplay.children[#gameplay.children + 1] = detailsButton
    local s = Host.snapshot()
    check(entry(s, "button/ClassDetailsButton") and entry(s, "button/ClassDetailsButton").label == "Details"
        and Host.perform(s.context, "button/ClassDetailsButton", "activate") and opened,
        "the class Details button is an action that opens the pop-out")
    table.remove(gameplay.children)
    Ext.Loca.GetTranslatedString = loca
end
richText.props.Inlines = { node("ls.LSSpan", { Text = "Saving Throws", TagTooltip = "SavingThrow", ToolTip = managedTip }) }
check(not Host.tooltip(snapshot.context, richEntry.key, termTarget), "rebuilt description rejects the old inline reference")

-- The main tab's visible selector lists are real ListBoxItems. Reading their
-- feature/spell subpages must not require mouse navigation or auto-selection.
local subItem = node("ListBoxItem", { DataContext = node("ls.VMSpellSelector", { Id = "cantrips" }), IsSelected = false }, {
    node("TextBlock", { Name = "label", Text = "Cantrips" }), node("TextBlock", { Name = "selection", Text = "1/2" }) })
local subList = node("ListBox", { Name = "subTabsSpellsList" }, { subItem })
abilityTab.children[#abilityTab.children + 1] = subList
local subPanel = node("ContentControl", { Name = "gameplaySubPanel", Tag = "ability" }, {
    node("TextBlock", { Text = "Choose cantrips." }), spellButton })
subPanel.props.IsVisible = false
gameplay.children[#gameplay.children + 1] = subPanel
subItem.onSelected = function()
    abilityTab.props.IsSelected = false; abilityPanel.props.IsVisible = false; subPanel.props.IsVisible = true
end
snapshot = Host.snapshot()
local subKey = "subtab/abilityTab/subTabsSpellsList/cantrips"
check(entry(snapshot, subKey).value == "1/2", "spell subtab exposes the game selection count")
check(Host.perform(snapshot.context, subKey, "focus") and not subItem.props.IsSelected,
    "browsing a nested tab does not select it")
check(Host.perform(snapshot.context, subKey, "activate"), "Enter opens the native spell subtab")
local subSnapshot = assert(Host.snapshot())
check(subSnapshot.context ~= snapshot.context and entryLabel(subSnapshot, "Choose cantrips.")
    and entryLabel(subSnapshot, "Fire Bolt"), "subtab context exposes its text and spell tooltip owners")
check(not Host.tooltip(snapshot.context, richEntry.key, termTarget), "subtab change rejects tooltip from previous section")

-- An action's authored tooltip is independent of its visible button caption.
ccBack.props.ToolTip = "Return to the main menu."
check(Host.tooltip(subSnapshot.context, "button/ExitCC").lines[1].text == "Return to the main menu.",
    "character action buttons use their actual tooltip")

-- Reproduce the summaryPanelContents and boostList templates: ability names
-- and scores share a tooltip owner; the three main stats have only icons.
local localized = {
    hfb735304g4b35g49e2gbabeg05b183cb6de1 = "Wisdom",
    h8c8cc7e3gdaf7g46d2g9d3bg04a31d8f0599 = "Initiative",
    hc410bc67g130dg4ccdgbb36g42bb0a72c08e = "Hit Points",
    hb827daf0gcc2eg4d22g99b8g23e9219cfca1 = "Movement Speed",
    h6836c376g7c23g42fbgb5ceg5b1cbf054975 = "Primary ability",
}
function Ext.Loca.GetTranslatedString(s) return localized[s] or s end
local score = node("TextBlock", { Name = "value", Text = "16" })
local primary = node("Image", { Name = "primary", ToolTip = "Primary ability" })
local abilityStat = node("StackPanel", { Name = "base", ToolTip = "Wisdom explanation",
    DataContext = node("ls.VMAbility", { Ability = "Wisdom", Value = 16 }) }, {
    primary, node("Control", { Name = "attrName" }, { node("TextBlock", { Text = "WIS" }) }), score })
primary.props.DataContext = abilityStat.props.DataContext
local function stat(id, value)
    return node("Grid", { Name = id, ToolTip = "Stat explanation" }, { node("TextBlock", { Text = value }) })
end
local initiative, health, movement = stat("statInitiative", "+1"), stat("statHealth", "12"), stat("statMovement", "9 m")
local simpleWeapon = node("TextBlock", { Name = "text", Text = "Simple weapons", ToolTip = "Simple weapon training." })
local weaponList = node("ItemsControl", { Name = "itemsControl" }, {
    node("StackPanel", { Name = "item" }, {
        node("Control", { Name = "label" }, { node("TextBlock", { Text = "Weapons - " }) }),
        simpleWeapon, node("TextBlock", { Name = "separator", Text = ", " }) }),
    node("StackPanel", { Name = "item" }, {
        node("Control", { Name = "label", IsVisible = false }, { node("TextBlock", { Text = "Weapons - " }) }),
        node("TextBlock", { Name = "text", Text = "Martial weapons", ToolTip = "Martial weapon training." }) }) })
summary.children = { abilityStat, initiative, health, movement, weaponList }
propertyReads = {}
local summarySnapshot = assert(Host.snapshot())
check(entryLabel(summarySnapshot, "Wisdom").value == "16, primary ability",
    "summary reads full localized ability name and rendered score, the primary mark joined: " .. tostring(entryLabel(summarySnapshot, "Wisdom").value))
-- The primary ability's icon is a mark on its ability, not a row of its own (heard 2026-12-13).
check(not entryLabel(summarySnapshot, "Primary ability"), "the primary ability mark is no separate row")
check(entryLabel(summarySnapshot, "Initiative").value == "+1", "initiative icon gains game-localized name and signed value")
check(entryLabel(summarySnapshot, "Hit Points").value == "12", "health icon gains game-localized name and maximum")
check(entryLabel(summarySnapshot, "Movement Speed").value == "9 m", "movement preserves rendered distance units")
check(not entryLabel(summarySnapshot, "16") and not entryLabel(summarySnapshot, "+1")
    and not entryLabel(summarySnapshot, "WIS") and not entryLabel(summarySnapshot, ", "),
    "summary excludes duplicate abbreviations, detached scores, and separators")
local weaponsEntry = assert(entryLabel(summarySnapshot, "Weapons: Simple weapons, Martial weapons"))
local weaponsPage = assert(Host.tooltip(summarySnapshot.context, weaponsEntry.key))
local weaponTarget
for _, line in ipairs(weaponsPage.lines) do
    check(line.text ~= ",", "proficiency document skips separator-only text")
    for _, ref in ipairs(line.refs or {}) do if ref.label == "Simple weapons" then weaponTarget = ref.target end end
end
check(weaponTarget and Host.tooltip(summarySnapshot.context, weaponsEntry.key, weaponTarget).lines[1].text == "Simple weapon training.",
    "grouping proficiencies retains each item's real tooltip link")
propertyReads = {}; Host.snapshot()
check(propertyReads[score].Text == 1 and propertyReads[score].Visibility == 1,
    "overlapping inspection walks read each native property only once")
score.props.Text = "18"
check(entryLabel(Host.snapshot(), "Wisdom").value == "18, primary ability", "the next snapshot never reuses cached property values")

-- CCLib skillProgressions (a background's or a race's skills): each skill is a SkillDisplayName
-- Control with its tooltip, on an ls.VMSkill that also names the Ability the skill uses. The
-- line is the skill, as the game draws it, then that ability (heard 2026-12-14: Outlander's
-- Athletics and Survival were said as "Strength" and "Wisdom" alone).
do
    localized.hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f = "Strength"
    local summaryChildren = summary.children
    local athletics = node("Control", { ToolTip = "Athletics explanation",
        DataContext = node("ls.VMSkill", { Skill = "Athletics", Ability = "Strength", IsProficient = true }) },
        { node("TextBlock", { Text = "Athletics" }) })
    summary.children = { abilityStat, node("TextBlock", { Name = "label", Text = "Skills - " }), athletics }
    local skillSnapshot = assert(Host.snapshot())
    local athleticsEntry = entryLabel(skillSnapshot, "Athletics")
    check(athleticsEntry and athleticsEntry.value == "Strength" and not entryLabel(skillSnapshot, "Strength"),
        "a skill's line says the skill, then the ability it uses: " .. tostring(athleticsEntry and athleticsEntry.value))
    check(entryLabel(skillSnapshot, "Wisdom").value == "18, primary ability", "an ability's line still says the ability")
    summary.children = summaryChildren
end

-- Quit confirmation is the same game-owned MessageBox, even without CC or
-- difficulty underneath it. Closing any modal must not announce a dying parent.
canvas.children = { main, message }
local quitSnapshot = assert(Host.snapshot())
check(quitSnapshot.modal and quitSnapshot.key:find("MessageBox", 1, true) == 1,
    "main-menu confirmation takes priority and exposes its actual controls")
local dialogNav = Navigator.new(Host, K); dialogNav.start(); now = now + 100; dialogNav.tick()
check(not spoken[#spoken]:find("Confirm. Confirm", 1, true), "dialog title is not repeated on its first text line")
local beforeDismiss = #spoken
canvas.children = { cc }; now = now + 100; dialogNav.tick()
check(not dialogNav.active and not published and #spoken == beforeDismiss,
    "briefly exposed character screen neither speaks nor captures input after confirmation")
canvas.children = { cc, node("ls.UIWidget", { Name = "LoadingScreen" }) }
now = now + 100; dialogNav.tick()
check(#spoken == beforeDismiss and not dialogNav.active, "loading cancels pending parent announcement")
dialogNav.stop()
canvas.children = { main, message }
local quitClicks = clicks
accept.click = function() canvas.children = {} end
check(Host.perform(quitSnapshot.context, "button/1", "activate") and clicks == quitClicks + 1,
    "confirmation Enter dispatches the real native button once")
canvas.children = { cc }
cc.props.Name = "CharacterCreation_c"
-- The controller root is followed (tests/graph-follow-character.lua), never driven by the keyboard recipe.
local padSnapshot = Host.snapshot()
check(padSnapshot ~= nil and (padSnapshot.follow and not padSnapshot.key:find("choice/", 1, true)
    and not Host.perform(padSnapshot.context, padSnapshot.entries[1].key, "activate")),
    "controller character creation is not driven through keyboard recipes")

-- Guardian shares the appearance editor, but its tabs and unnamed race list
-- must never resolve to the hidden player-character controls.
cc.props.Name = "CharacterCreation"
ccModel.props.CharacterCreationStep = "Companion"
function Ext.Graph.ScrollItemIntoView() return true end
local guardianRace = ccTab("raceTab", "Race", true)
local guardianGeneral = ccTab("generalTab", "General", false)
local guardianTabs = node("ListBox", { Name = "appearanceTabs" }, { guardianRace, guardianGeneral })
local guardianElf, guardianHuman = node("ls.VMRace", { Name = "Elf", Guid = "elf", Description = "Elven guardian." }),
    node("ls.VMRace", { Name = "Human", Guid = "human" })
ccModel.props.SelectableRaces = { guardianElf, guardianHuman }; ccModel.props.SelectedRace = guardianElf
ccModel.props.BodyTypeAndShape = "Female"
local elfGuardianItem, humanGuardianItem = ccChoice(guardianElf, true), ccChoice(guardianHuman, false)
humanGuardianItem.onSelected = function() elfGuardianItem.props.IsSelected = false; ccModel.props.SelectedRace = guardianHuman end
local guardianRaceList = node("ListBox", {}, { elfGuardianItem, humanGuardianItem })
local guardianPanel = node("Control", { Name = "appearancePanel" }, {
    node("TextBlock", { Text = "Race" }), guardianRaceList, node("TextBlock", { Text = "Elven guardian." }) })
local guardianBack = button("avatarGameplay", "Back", function() ccModel.props.CharacterCreationStep = "Origin" end)
local guardianFinish = button("ventureForth", "Venture forth", function() ccModel.props.CharacterCreationStep = "Finish" end)
local body1 = node("ls.LSRadioButton", { Name = "femaleBtn" }, { node("TextBlock", { Text = "1" }) })
local body2 = node("ls.LSRadioButton", { Name = "maleBtn" }, { node("TextBlock", { Text = "2" }) })
body2.click = function() ccModel.props.BodyTypeAndShape = "Male" end
local guardianPage = node("Control", { Name = "appearancePage" }, {
    node("Grid", { Name = "companionHeader" }, { node("TextBlock", { Text = "Choose your guardian." }) }),
    guardianPanel, guardianTabs, body1, body2, button("randomNew", "Random appearance"),
    node("Grid", {}, { button("randomCarouselPrev", nil, nil, { DataContext = ccModel }), button("randomCarouselNext", nil),
        node("TextBlock", { Name = "randomCarouselText", Text = "Random 3" }) }) })
gameplay.props.IsVisible = false
ccModel.props.RandomAppearanceIndex, ccModel.props.RandomAppearanceCount = 2, 5
cc.children = { gameplay, guardianPage, guardianBack, guardianFinish }
snapshot = assert(Host.snapshot())
check(snapshot.key == "Guardian/raceTab" and snapshot.title == "Choose your guardian.", "guardian uses its own live stage and title")
check(snapshot.initialKey == "choice/list1/elf" and not entry(snapshot, customId), "guardian lands on selected race and excludes avatar origin choices")
local beforeGuardianWrites, beforeGuardianClicks = writes, clicks
check(Host.perform(snapshot.context, "choice/list1/human", "focus") and ccModel.props.SelectedRace == guardianElf
    and writes == beforeGuardianWrites and clicks == beforeGuardianClicks, "browsing guardians does not commit appearance")
check(Host.tooltip(snapshot.context, "choice/list1/elf").lines[1].text == "Elven guardian.", "guardian race has its own model description")
check(Host.perform(snapshot.context, "choice/list1/human", "activate") and ccModel.props.SelectedRace == guardianHuman,
    "guardian race selection invokes the real ListBoxItem selection")
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "race change invalidates previously queued completion")
-- A race the game has not built a row for yet waits for its row instead of stopping the screen.
local guardianDwarf = node("ls.VMRace", { Name = "Dwarf", Guid = "dwarf" })
ccModel.props.SelectableRaces = { guardianElf, guardianHuman, guardianDwarf }
snapshot = Host.snapshot()
check(snapshot and entry(snapshot, "choice/list1/dwarf") and entry(snapshot, "choice/list1/dwarf").ready == false
    and entry(snapshot, "choice/list1/human").ready ~= false, "a guardian choice without its row waits, and the screen still reads")
ccModel.props.SelectableRaces = { guardianElf, guardianHuman }
snapshot = Host.snapshot()
check(entry(snapshot, "button/femaleBtn").selected
    and entry(snapshot, "button/femaleBtn").label == "Body type 1: feminine figure, slender and of average height"
    and entry(snapshot, "button/maleBtn").label == "Body type 2: masculine figure, slender and of average height",
    "guardian body buttons read displayed numbers and model selected state without Nullable Bool")
check(Host.perform(snapshot.context, "button/maleBtn", "activate") and ccModel.props.BodyTypeAndShape == "Male",
    "body type invokes its native radio button handler")
local generalHeader = node("ContentControl", {}, { node("TextBlock", { Text = "Piercing" }) })
local carouselText = node("TextBlock", { Name = "cTxt", Text = "None" })
local carouselPrevious = button("leftBtn", nil, function() carouselText.props.Text = "None" end)
local carouselNext = button("rightBtn", nil, function() carouselText.props.Text = "Ring" end)
-- Its items are a Noesis collection: a Count, no length.
local guardianCarousel = node("ListBox", { Name = "SelectablePiercingsListBox", SelectedIndex = 0,
    ItemsSource = node("Collection", { Count = 4 }) }, { carouselPrevious, carouselNext, carouselText })
local ageModel = node("ls.VMScalar", { Value = 0.2 })
local ageSlider = node("Slider", { DataContext = ageModel, Value = 0.2, Minimum = 0, Maximum = 1, SmallChange = 0.025, LargeChange = 0.1 })
local swatch = node("ls.LSToggleButton", { Name = "swatchSkinColourButton" }, { node("TextBlock", { Text = "Warm 1" }) })
-- CCSliderStyle rounds Maximum/40 for its step: a slider from 0 to 1 gets a step of 0.
local looks = { frecklesModel = node("ls.VMScalar", { Value = 0 }) }
looks.frecklesSlider = node("Slider", { DataContext = looks.frecklesModel, Value = 0, Minimum = 0, Maximum = 1, SmallChange = 0, LargeChange = 0 })
-- The beard greying picker's colours (ColorSwatchStyle): buttons named btn, the colour only in the model.
looks.greyButton = node("ls.LSButton", { Name = "btn", DataContext = node("ls.VMColour", { Name = "Grey 1", Id = "grey1" }) })
local generalBase = node("StackPanel", { Name = "basePanel" }, { generalHeader, guardianCarousel,
    node("StackPanel", { Name = "Age" }, { node("ContentControl", {}, { node("TextBlock", { Text = "Maturity" }) }), ageSlider }),
    node("StackPanel", { Name = "Freckles" }, { node("ContentControl", {}, { node("TextBlock", { Text = "Freckle Quantity" }) }), looks.frecklesSlider }),
    node("ContentControl", {}, { node("TextBlock", { Text = "Greying" }) }), node("ItemsControl", {}, { looks.greyButton }),
    node("ContentControl", {}, { node("TextBlock", { Text = "Skin colour" }) }), swatch })
local head1, head2 = node("ls.VMHead", { Guid = "", Id = "", Name = "" }), node("ls.VMHead", { Guid = "", Id = "", Name = "" })
ccModel.props.SelectableHeads = { head1, head2 }
local heads = node("ListBox", { Name = "SelectableHeadsListBox", SelectedIndex = 0, SelectedItem = head1 }, {
    node("ListBoxItem", { DataContext = head1 }, { node("TextBlock", { Name = "label", Text = "Head 1" }) }),
    node("ListBoxItem", { DataContext = head2 }, { node("TextBlock", { Name = "label", Text = "Head 2" }) }) })
generalBase.children[#generalBase.children + 1] = heads
-- The identity: two buttons around its value (CarouselButtonTemplate), under its header.
looks.identityText = node("TextBlock", { Name = "IdentityTxt", Text = "Male" })
looks.identityNext = button("NextIdentity", nil, function() looks.identityText.props.Text = "Female" end)
generalBase.children[#generalBase.children + 1] = node("ContentControl", {}, { node("TextBlock", { Text = "Identity" }) })
generalBase.children[#generalBase.children + 1] = node("Grid", { Name = "IdentityContainer" }, {
    button("PrevIdentity", nil, nil, { DataContext = ccModel }), looks.identityNext, looks.identityText })
ccModel.props.SelectedIdentity = "Male"
-- The hair tab's layout: the colour buttons docked below the style grid, listed before it.
looks.hairA = node("ls.VMHair", { Name = "Braids", Id = "braids" })
ccModel.props.SelectableHair = { looks.hairA }
generalBase.children[#generalBase.children + 1] = node("DockPanel", {}, {
    node("StackPanel", { ["DockPanel.Dock"] = "Top" }, { node("TextBlock", { Text = "Hair" }) }),
    node("StackPanel", { Name = "colorSwatches", ["DockPanel.Dock"] = "Bottom" }, {
        node("ContentControl", {}, { node("TextBlock", { Text = "Hair colour" }) }),
        node("ls.LSToggleButton", { Name = "swatchHairButton" }, { node("TextBlock", { Text = "Ash" }) }) }),
    node("DockPanel", {}, { node("ContentControl", {}, { node("TextBlock", { Text = "Hairstyle" }) }),
        node("ListBox", { Name = "SelectableHairListBox", SelectedIndex = 0, SelectedItem = looks.hairA }, {
            node("ListBoxItem", { DataContext = looks.hairA }, { node("TextBlock", { Name = "label", Text = "Braids" }) }) }) }) })
guardianGeneral.onSelected = function()
    guardianRace.props.IsSelected = false; guardianPanel.children = { generalBase }
end
snapshot = Host.snapshot()
check(Host.perform(snapshot.context, "tab/generalTab", "focus") and not guardianGeneral.props.IsSelected,
    "guardian section browsing does not switch tabs")
check(Host.perform(snapshot.context, "tab/generalTab", "activate"), "guardian tabs open through native selection")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "field/SelectablePiercingsListBox").value == "None, 1 of 4",
    "a list the game steps with its own buttons speaks its rendered value and its place")
-- A style list is one row the arrows step, saying the chosen style and its place.
check(entry(snapshot, "field/SelectableHeadsListBox").value == "Head 1, 1 of 2" and entry(snapshot, "field/SelectableHeadsListBox").role == "ComboBox"
    and not entry(snapshot, "choice/SelectableHeadsListBox/1"), "a style list is one list row, named by its rendered style even without native IDs")
check(Host.perform(snapshot.context, "field/SelectableHeadsListBox", "adjust", 1) and heads.props.SelectedIndex == 1
    and entry(assert(Host.snapshot()), "field/SelectableHeadsListBox").value == "Head 2, 2 of 2", "the arrows step the game's own selection")
check(not Host.perform(snapshot.context, "field/SelectableHeadsListBox", "adjust", 1) and heads.props.SelectedIndex == 1,
    "the last style does not step past the end")
heads.props.SelectedIndex, heads.props.SelectedItem = 0, head1
snapshot = assert(Host.snapshot())
local oldGuardianClicks = clicks
check(Host.perform(snapshot.context, "field/SelectablePiercingsListBox", "adjust", 1)
    and clicks == oldGuardianClicks + 1 and carouselText.props.Text == "Ring", "carousel uses real arrow button with game sound and handler")
check(Host.perform(snapshot.context, "slider/Age", "adjust", 1) and math.abs(ageModel.props.Value - 0.225) < 0.0001,
    "guardian slider retains native step and value binding")
check(entry(snapshot, "field/swatchSkinColourButton").label == "Skin colour"
    and entry(snapshot, "field/swatchSkinColourButton").value == "Warm 1", "colour picker opener speaks heading and selected colour")
-- Each header the game draws is a group of its own, its rows counted in it alone.
do
local piercing, age, skin = entry(snapshot, "field/SelectablePiercingsListBox"), entry(snapshot, "slider/Age"),
    entry(snapshot, "field/swatchSkinColourButton")
local head = entry(snapshot, "field/SelectableHeadsListBox")
check(snapshot.regionTitles[piercing.region] == "Piercing" and snapshot.regionTitles[age.region] == "Maturity"
    and piercing.region ~= age.region and head.region == skin.region and head.position.count == 2
    and age.speechPosition == false, "appearance rows are grouped under the headers the game draws")
check(piercing.role == "ComboBox" and age.role == "Slider", "a left/right carousel says it is a list, a slider a slider")
check(age.value == "20 percent", "a slider says its place in percent, not a fraction: " .. tostring(age.value))
check(Host.perform(snapshot.context, "slider/Freckles", "adjust", 1) and math.abs(looks.frecklesModel.props.Value - 0.01) < 0.0001,
    "a slider whose game step rounds to 0 still moves, by one percent of its range")
check(entry(snapshot, "choice/swatch/grey1") and entry(snapshot, "choice/swatch/grey1").label == "Grey 1",
    "a greying colour button is a choice named by its colour, and the page stays readable")
local identity = entry(snapshot, "field/identity")
check(identity and identity.label == "Identity" and identity.value == "Male, 1 of 3" and identity.role == "ComboBox"
    and Host.perform(snapshot.context, "field/identity", "adjust", 1) and looks.identityText.props.Text == "Female",
    "the identity is one list under its header, stepped by the game's own buttons")
local random = entry(snapshot, "field/randomCarousel")
check(random and random.label == "Random appearance" and random.value == "Random 3, 3 of 5" and random.stop == "actions"
    and not entry(snapshot, "button/randomCarouselPrev"), "the random look is one list saying which look it shows")
ccModel.props.RandomAppearanceCount = 0
check(entry(assert(Host.snapshot()), "field/randomCarousel").value == "empty",
    "with no random look made yet the random look is empty, not the game's dash")
ccModel.props.RandomAppearanceCount = 5
local place = {}
for i, row in ipairs(snapshot.entries) do place[row.key] = i end
check(place["field/SelectableHairListBox"] and place["field/swatchHairButton"]
    and place["field/SelectableHairListBox"] < place["field/swatchHairButton"],
    "colour buttons docked below the style grid are read after it, as drawn")
end
localized.h5ec59419gbcbag4572gbf24g259ad7f261f2 = "Confirm"
local skin1, skin2 = node("ls.VMColour", { Name = "Warm 1" }), node("ls.VMColour", { Name = "Warm 2" })
ccModel.props.SelectableSkinColours = { skin1, skin2 }
local pickerConfirm = node("ls.LSToggleButton", {}, { node("TextBlock", { Text = "Confirm" }) })
-- The picker's header, its colours, then an intensity slider whose caption comes last in the walk.
looks.intensity = node("Slider", { DataContext = node("ls.VMSliderSetting", { Text = "Intensity" }), Value = 0.5, Minimum = 0, Maximum = 1 })
local picker = node("Grid", { IsVisible = false }, {
    node("ContentControl", {}, { node("TextBlock", { Text = "Skin colour" }) }),
    node("ListBox", {}, { ccChoice(skin1, true), ccChoice(skin2, false) }),
    node("StackPanel", {}, { node("TextBlock", { Text = "Intensity" }), looks.intensity }), pickerConfirm })
guardianPanel.children[#guardianPanel.children + 1] = picker
-- Closed, the picker's colour list still holds the button's colour: the arrows step it.
swatch.props.DataContext = skin1
picker.children[2].props.SelectedIndex, picker.children[2].props.SelectedItem = 0, skin1
-- The game's collection has a Count and no length: "#" on it stopped every scan of the page (2026-12-11).
picker.children[2].props.ItemsSource = setmetatable(node("ls.Collection", { Count = 2 }),
    { __len = function() error("attempt to get length of a userdata value") end })
snapshot = assert(Host.snapshot())
check(entry(snapshot, "field/swatchSkinColourButton").value == "Warm 1, 1 of 2" and entry(snapshot, "field/swatchSkinColourButton").role == "ComboBox"
    and Host.perform(snapshot.context, "field/swatchSkinColourButton", "adjust", 1) and picker.children[2].props.SelectedIndex == 1
    and not picker.props.IsVisible, "a colour button steps its colour in the closed picker's list")
picker.children[2].props.SelectedIndex = 0
swatch.click = function() picker.props.IsVisible = true; generalBase.props.IsEnabled = false end
pickerConfirm.click = function() picker.props.IsVisible = false; generalBase.props.IsEnabled = true end
check(Host.perform(snapshot.context, "field/swatchSkinColourButton", "activate"), "colour opener invokes the native toggle")
local pickerSnapshot = assert(Host.snapshot())
check(pickerSnapshot.modal and pickerSnapshot.back == "button/confirm" and #pickerSnapshot.entries == 4,
    "colour picker confines navigation to colours, its slider and its own confirm control")
check(pickerSnapshot.title == "Skin colour", "a picker is titled by its own header, not its last slider: " .. tostring(pickerSnapshot.title))
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "open palette rejects stale completion action")
check(Host.perform(pickerSnapshot.context, pickerSnapshot.back, "activate") and not picker.props.IsVisible,
    "palette Escape can close through native Confirm toggle")
snapshot = Host.snapshot(); guardianFinish.props.IsEnabled = false
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "incomplete guardian cannot finish")
guardianFinish.props.IsEnabled = true
check(Host.perform(snapshot.context, "button/ventureForth", "activate") and ccModel.props.CharacterCreationStep == "Finish",
    "Venture forth invokes real completion only on explicit activation")
-- Ability point buy and bonuses dispatch only their authored buttons.
local function checkRemainingCreation()
ccModel.props.CharacterCreationStep = "Origin"
gameplay.props.IsVisible = true; abilityPanel.props.IsVisible = true
local score = node("ls.VMAbility", { Ability = "Strength", Value = 8 })
local scoreText = node("TextBlock", { Name = "value", Text = "8" })
local points = node("TextBlock", { Name = "AssignAbilityPointsValue", Text = "27" })
local reduce = button("ReduceAbility", nil, function() scoreText.props.Text = "8" end, { IsEnabled = false })
local increase = button("AddAbility", nil, function() scoreText.props.Text = "9"; points.props.Text = "26" end)
local scoreName = node("Control", { Name = "AbilityName", ToolTip = "Strength description." }, {
    node("TextBlock", { Text = "Strength" }) })
-- Live layout (2026-11-27): the AbilityRoot Grid reads no DataContext; its TemplatedParent,
-- the item's ContentPresenter, carries ls.VMAbility (the host read follows it).
local abilityRow = node("Grid", { Name = "AbilityRoot",
    TemplatedParent = node("ContentPresenter", { DataContext = score }) }, {
    scoreName, reduce, scoreText, increase })
local bonusModel = node("ls.VMAbility", { Ability = "Strength", Improvement = 0 })
local bonusButton = button("button", nil, function() bonusModel.props.Improvement = 2 end, { DataContext = bonusModel })
local bonusColumn = node("StackPanel", { Name = "BonusColumn" }, {
    node("TextBlock", { Name = "AbilityBonusTitle", Text = "+2" }), bonusButton })
local bonusPanel = node("StackPanel", { Name = "abilityBonusSelector" }, { bonusColumn })
local recommended = button("Recommend", "Recommended", function() scoreText.props.Text = "10" end)
local reset = button("Reset", "Reset", function() scoreText.props.Text = "8" end)
local editSkills = node("ls.LSToggleButton", { Name = "editSkillsButton" }, { node("TextBlock", { Text = "Edit skills" }) })
local skillsPopup = node("Grid", { Name = "skillsOverPanel", IsVisible = false })
abilityPanel.children = { abilityRow, bonusPanel, points,
    node("TextBlock", { Name = "AssignAbilityPointsTitle", Text = "Assign points" }), recommended, reset, editSkills, skillsPopup }
gameplay.children = { abilityTab, abilityPanel }
cc.children = { gameplay }; canvas.children = { cc }
snapshot = assert(Host.snapshot())
check(entry(snapshot, "ability/Strength").value == "8" and entry(snapshot, "ability/Strength").adjust,
    "ability row exposes its displayed score for horizontal adjustment")
beforeClicks = clicks
check(Host.perform(snapshot.context, "ability/Strength", "focus") and clicks == beforeClicks,
    "focusing ability score never spends points")
check(not Host.perform(snapshot.context, "ability/Strength", "adjust", -1) and clicks == beforeClicks,
    "point-buy lower bound is enforced by the game button")
check(Host.perform(snapshot.context, "ability/Strength", "adjust", 1), "point buy uses real increase button")
snapshot = Host.snapshot()
check(entry(snapshot, "ability/Strength").value == "9" and entry(snapshot, "ability/points").value == "26",
    "score and remaining budget are read back after native action")
check(Host.tooltip(snapshot.context, "ability/Strength").lines[1].text == "Strength description.",
    "score tooltip opens its real label owner")
check(Host.perform(snapshot.context, "bonus/+2/Strength", "activate")
    and entry(Host.snapshot(), "bonus/+2/Strength").selected, "bonus uses game MultiBinding click and reports selected mark")
check(Host.perform(snapshot.context, "ability/Recommend", "activate") and scoreText.props.Text == "10",
    "recommended scores invoke the game action")
check(Host.perform(snapshot.context, "ability/Reset", "activate") and scoreText.props.Text == "8", "reset invokes the game action")
local skill = node("ls.VMSkill", { Skill = "Athletics", Selected = false, Enabled = true })
local fixedSkill = node("ls.VMSkill", { Skill = "History", Selected = true, Enabled = false })
local skillName = node("Control", { Name = "text", DataContext = skill, ToolTip = "Climbing and jumping." }, {
    node("TextBlock", { Text = "Athletics" }) })
local fixedName = node("Control", { Name = "text", DataContext = fixedSkill, ToolTip = "Remember history." }, {
    node("TextBlock", { Text = "History" }) })
-- Live layout (2026-11-27): the checkBox Grid reads no DataContext; its images carry ls.VMSkill.
local checkbox = node("Grid", { Name = "checkBox" }, {
    node("Image", { Name = "checkHolder", DataContext = skill }), node("Image", { Name = "checkMark", DataContext = skill }) })
local hiddenCheckbox = node("Grid", { Name = "checkBox", DataContext = fixedSkill, Visibility = "Hidden" })
local skillCount = node("TextBlock", { Name = "ClassSkillsTitle", Text = "0/2" })
local skillConfirm = node("ls.LSToggleButton", {}, { node("TextBlock", { Text = "Confirm" }) })
skillsPopup.children = { node("TextBlock", { Name = "skillsTitle", Text = "Skills" }),
    node("ItemsControl", { Name = "skillInfo" }, { skillName, fixedName }),
    node("ItemsControl", { Name = "rollBonuses" }, { node("TextBlock", { DataContext = skill, Text = "+0" }),
        node("TextBlock", { DataContext = fixedSkill, Text = "+2" }) }),
    skillCount, node("ItemsControl", { Name = "selectableClassCheckboxes" }, { checkbox, hiddenCheckbox }), skillConfirm }
editSkills.click = function() skillsPopup.props.IsVisible = true end
skillConfirm.click = function() skillsPopup.props.IsVisible = false end
local routedClicks = 0
function Ext.Graph.ClickControl(control)
    routedClicks = routedClicks + 1
    assert(control == checkbox or control.mouseClick, "only authored interaction owners accept routed clicks")
    if control.mouseClick then control.mouseClick() else
        skill.props.Selected = not skill.props.Selected; skillCount.props.Text = skill.props.Selected and "1/2" or "0/2"
    end
    return true
end
check(Host.perform(snapshot.context, "ability/editSkillsButton", "activate"), "edit skills opens native toggle")
local skillSnapshot = assert(Host.snapshot())
check(skillSnapshot.modal and not entry(skillSnapshot, "ability/Strength") and skillSnapshot.back == "skills/confirm",
    "skills modal excludes parent controls and has its own close action")
check(not Host.perform(snapshot.context, "ability/Recommend", "activate"), "stale parent cannot change scores behind skills popup")
check(entry(skillSnapshot, "skills/Class/count").value == "0/2" and entry(skillSnapshot, "skills/info/History"),
    "skill limit and non-editable granted proficiency remain readable")
check(not entry(skillSnapshot, "skills/Class/History"), "hidden granted checkbox is not offered as editable")
check(Host.perform(skillSnapshot.context, "skills/Class/Athletics", "focus") and routedClicks == 0,
    "skill focus does not toggle")
check(Host.perform(skillSnapshot.context, "skills/Class/Athletics", "activate") and routedClicks == 1,
    "skill activation dispatches actual grid mouse handlers")
check(entry(Host.snapshot(), "skills/Class/count").value == "1/2" and entry(Host.snapshot(), "skills/Class/Athletics").selected,
    "selected skill and selection count refresh")
skill.props.Enabled = false
check(not Host.perform(skillSnapshot.context, "skills/Class/Athletics", "activate") and routedClicks == 1,
    "disabled model blocks mouse dispatch even when grid IsEnabled stays true")
check(Host.tooltip(skillSnapshot.context, "skills/Class/Athletics").lines[1].text == "Climbing and jumping.",
    "skill checkbox shares the correct skill-name tooltip")
check(Host.perform(skillSnapshot.context, skillSnapshot.back, "activate") and not skillsPopup.props.IsVisible,
    "skills Escape uses the actual Confirm toggle")

-- Class-specific spell, passive and equipment selections.
local selectableSpell = node("ls.VMSpellReference", { Spell = spell, Selected = false })
local selectSpell = button("SelectAvailableSpell", nil, function() selectableSpell.props.Selected = true end,
    { DataContext = selectableSpell, ToolTip = "Deal fire damage." })
local passiveModel = node("ls.VMCharacterCreationPassive", { Name = "Defense", Value = 0, Enabled = true })
local passiveOwner = node("ContentControl", { DataContext = passiveModel }, {
    node("TextBlock", { Name = "text", Text = "Defense", ToolTip = "Armor bonus." }) })
passiveOwner.mouseClick = function() passiveModel.props.Value = 1 end
local equipmentModel = node("ls.VMCharacterCreationEquipment", { Name = "Instrument", Value = 0, Enabled = true })
local equipmentOwner = node("ContentControl", { DataContext = equipmentModel }, {
    node("TextBlock", { Name = "text", Text = "Instrument", ToolTip = "Choose an instrument." }) })
equipmentOwner.mouseClick = function() equipmentModel.props.Value = 1 end
-- The chosen list keeps one empty slot per pick still to make (a reference with no spell).
local emptySlots = { button("DeselectAddedSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) }),
    button("DeselectAddedSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) }) }
subPanel.props.DataContext = node("ls.VMSpellSelector", { Id = "spells" })
-- The selector's caption is drawn again over each list, once with the game's tooltip, and
-- each list has its own header (live 2026-12-13: "Spells" four times, then "Selected").
subPanel.children = { node("TextBlock", { Text = "Spells" }), node("TextBlock", { Text = "Spells" }),
    node("TextBlock", { Text = "Spells", ToolTip = "Spells you know." }), node("TextBlock", { Text = "Selected" }),
    emptySlots[1], emptySlots[2], node("TextBlock", { Text = "Available" }), selectSpell, passiveOwner, equipmentOwner }
gameplay.children = { abilityTab, subPanel }
snapshot = assert(Host.snapshot())
local captions = {}
for _, e in ipairs(snapshot.entries) do
    if e.stop == "description" and (e.label == "Spells" or e.label == "Selected" or e.label == "Available") then
        captions[#captions + 1] = e.label
    end
end
check(#captions == 1 and captions[1] == "Spells",
    "the selector's caption is said once, and the lists' headers are left to the zones they name")
local spellsCaption
for _, e in ipairs(snapshot.entries) do if e.stop == "description" and e.label == "Spells" then spellsCaption = e end end
local captionTip = Host.tooltip(snapshot.context, spellsCaption.key)
check(captionTip and captionTip.lines and captionTip.lines[1] and captionTip.lines[1].text == "Spells you know.",
    "the dropped copy's tooltip opens on the caption kept")
local empties = {}
for _, e in ipairs(snapshot.entries) do
    if e.key:find("selection/DeselectAddedSpell/", 1, true) == 1 then empties[#empties + 1] = e end
end
check(#empties == 2 and empties[1].label == "empty" and empties[2].label == "empty"
    and not empties[1].selected and empties[1].key ~= empties[2].key,
    "empty chosen-spell slots are read as empty, not chosen, and keep the page readable")
local offered = entry(snapshot, "selection/SelectAvailableSpell/Fire Bolt")
check(empties[1].region == "spells/chosen" and empties[2].position.index == 2 and empties[2].position.count == 2
    and offered.region == "spells/available" and offered.position.index == 1 and offered.position.count == 1
    and snapshot.regionTitles["spells/chosen"] == "Selected" and snapshot.regionTitles["spells/available"] == "Available",
    "chosen and offered spells are two named lists, each counting its own places")
check(empties[1].key == "selection/DeselectAddedSpell/empty/1" and empties[2].key == "selection/DeselectAddedSpell/empty/2",
    "an empty slot is keyed by its place among the empty ones, not by the page's running number")
local unloaded = button("SelectAvailableSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) })
subPanel.children = { emptySlots[1], emptySlots[2], unloaded, selectSpell, passiveOwner, equipmentOwner }
check(Host.snapshot() == nil, "an offered spell the game has not loaded yet waits a scan instead of being said empty")
subPanel.children = { emptySlots[1], emptySlots[2], selectSpell, passiveOwner, equipmentOwner }
snapshot = assert(Host.snapshot())
check(Host.perform(snapshot.context, "selection/SelectAvailableSpell/Fire Bolt", "activate")
    and selectableSpell.props.Selected, "spell selection invokes native button")
check(Host.perform(snapshot.context, "selection/ls.VMCharacterCreationPassive/Defense", "activate")
    and passiveModel.props.Value == 1, "passive invokes its authored ContentControl mouse handler")
check(Host.perform(snapshot.context, "selection/ls.VMCharacterCreationEquipment/Instrument", "activate")
    and equipmentModel.props.Value == 1, "equipment invokes its authored ContentControl mouse handler")
passiveModel.props.Enabled = false
check(not Host.perform(snapshot.context, "selection/ls.VMCharacterCreationPassive/Defense", "activate"),
    "locked passive cannot dispatch")
subPanel.props.DataContext = node("ls.VMSpellSelector", { Id = "other-spells" })
check(not Host.perform(snapshot.context, "selection/SelectAvailableSpell/Fire Bolt", "activate"),
    "replaced selector model rejects old actions even if labels and tab remain unchanged")

-- Appearance and Naming can be UI-local transitions while the model says Origin.
ccModel.props.CharacterCreationStep = "Origin"
guardianPanel.children = { generalBase }
cc.children = { node("Control", { Name = "appearancePage" }, { guardianTabs, guardianPanel }),
    button("backToGameplayPage", "Back"), button("toNamingPage", "Proceed") }
snapshot = assert(Host.snapshot())
check(snapshot.key:find("Appearance/", 1, true) == 1 and snapshot.back == "button/backToGameplayPage",
    "player appearance reuses real editor independently of the model's Origin stage")
local nameField = node("ls.LSTextBox", { Name = "characterName", Text = "Tav" })
ccModel.props.Validity = node("ls.VMValidity", { Name = true })
local namingContent = node("StackPanel", { Name = "NamingContent" }, { nameField })
local continueName = button("namingToCompanion", "Proceed", function() ccModel.props.CharacterCreationStep = "Companion" end)
cc.children = { node("Control", { Name = "namingPage" }, { namingContent }),
    button("namingToGameplay", "Back"), continueName }
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/Naming" and entry(snapshot, "name").nativeEdit, "visible naming page wins over Origin model state")
nav = Navigator.new(Host, K); nav.start(); step()
check(nav.status().focus == "name" and focused == nameField, "name field receives native text focus")
check(owns("TAB") and owns("ESCAPE") and not owns("LEFT") and not owns("SPACE") and not owns("RETURN")
    and not owns("HOME"), "editing preserves cursor, text, whitespace and native Enter keys")
nameField.props.Text = "New name"; step()
check(entry(Host.snapshot(), "name").value == "New name", "native edited name is read back")
step("TAB")
check(nav.status().focus == "button/namingToGameplay" and owns("RETURN") and owns("LEFT"), "Tab leaves editing and restores graph actions")
ccModel.props.Validity.props.Name = false; continueName.props.IsEnabled = false
check(entry(Host.snapshot(), "name").reason == "Invalid name"
    and not Host.perform(snapshot.context, "button/namingToCompanion", "activate"), "invalid name is announced and native continuation stays disabled")
nav.stop()
ccModel.props.CharacterCreationStep = "Finish"
cc.children = { node("Control", { Name = "readyInfoPage" }, { node("TextBlock", { Name = "waitingMessage", Text = "Waiting for other players" }) }),
    button("CancelReady", "Back", function() ccModel.props.CharacterCreationStep = "Origin" end) }
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/Finish" and snapshot.back == "button/CancelReady"
    and entryLabel(snapshot, "Waiting for other players"), "ready stage exposes real waiting text and CancelReady")
check(Host.perform(snapshot.context, snapshot.back, "activate") and ccModel.props.CharacterCreationStep == "Origin",
    "ready cancellation invokes the native action")
end
checkRemainingCreation()
local function checkEscapeMenu()
    localized.h5bacb1e0geecag4473g9aa1g3f3ed207377e = "Invite player"
    local resumed = 0
    local resume = button("ResumeButton", "Resume", function() resumed = resumed + 1; canvas.children = {} end,
        { CommandParameter = "CloseGameMenu" })
    local save = button("SaveGameButton", "Save game", nil,
        { IsEnabled = false, ToolTip = "Cannot save during character creation." })
    local load = button("LoadGameButton", "Load game", nil, { ToolTip = "Cannot load now." })
    local optionPage = node("ls.UIWidget", { Name = "GameOptions" }, { button("Close", "Close", nil, { CommandParameter = "CloseWidget" }) })
    local optionsButton = button("OptionsButton", "Options")
    local pause = node("ls.UIWidget", { Name = "GameMenu" }, { resume, save, load, optionsButton,
        button("MainMenuButton", "Main menu", function() canvas.children = { message } end),
        button("QuitButton", "Quit", function() canvas.children = { message } end),
        button("inviteButton", nil), button("inviteButton", nil), button("inviteButton", nil),
        node("TextBlock", { Name = "VersionString", Text = "1.2.3" }) })
    optionsButton.click = function() canvas.children = { optionPage, pause } end
    canvas.children = { cc, pause }
    local s = assert(Host.snapshot())
    check(s.key == "GameMenu/GameMenu" and s.title == "Game menu" and s.initialKey == "button/ResumeButton",
        "Escape menu takes priority over character creation and begins on Resume")
    check(s.back == "button/ResumeButton", "Escape returns through native CloseGameMenu")
    check(not entry(s, "button/SaveGameButton").enabled and not Host.perform(s.context, "button/SaveGameButton", "activate"),
        "unavailable Save remains readable but cannot execute")
    check(Host.tooltip(s.context, "button/SaveGameButton").lines[1].text == "Cannot save during character creation.",
        "disabled Save exposes its real explanation on Space")
    check(not Host.tooltip(s.context, "button/LoadGameButton"), "enabled Load does not expose its disabled-only tooltip")
    check(entry(s, "button/inviteButton/1") and entry(s, "button/inviteButton/2") and entry(s, "button/inviteButton/3"),
        "repeated invite controls retain separate identities")
    check(entry(s, "button/inviteButton/1").stop == "multiplayer" and entry(s, "text/VersionString").stop == "information",
        "multiplayer slots and version information have separate Tab zones")
    local callsBefore = clicks
    check(Host.perform(s.context, "button/QuitButton", "focus") and clicks == callsBefore,
        "browsing Quit cannot execute its action")
    check(Host.perform(s.context, "button/OptionsButton", "activate"), "Options opens with native action")
    check(Host.snapshot().key == "GameOptions/GameOptions" and not Host.perform(s.context, s.back, "activate"),
        "settings own navigation above a still-visible Escape menu")
    canvas.children = { pause, message }
    check(Host.snapshot().key:find("MessageBox", 1, true) and not Host.perform(s.context, "button/QuitButton", "activate"),
        "confirmation dialog blocks stale Escape-menu actions")
    canvas.children = { pause }
    check(Host.perform(s.context, s.back, "activate") and resumed == 1 and Host.snapshot() == nil,
        "Resume dispatches once and releases the closed menu")
end
checkEscapeMenu()

-- Keyboard level-up (CharacterLevelUp.xaml + CCLib_k.xaml, Game.pak 2026-11-28): the same
-- tab, sub-panel and list shapes as character creation, read by the same adapter.
local function checkLevelUp()
    local loca = Ext.Loca.GetTranslatedString
    local handles = { h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close", hcbc3c9a8g9e80g4139g952bga971015c1f41 = "Add class",
        h7f2fb117g1f87g4849ga4b8gd864068066b8 = "Health increased", h7ba895aaga020g4cf0g9ec0g6a98f5eaaa3c = "Actions" }
    Ext.Loca.GetTranslatedString = function(s) return handles[s] or loca(s) end
    local tough = node("ls.VMSelectableFeat", { Id = "tough", Name = "Tough" })
    local alert = node("ls.VMSelectableFeat", { Id = "alert", Name = "Alert" })
    local lvModel = node("ls.DCCharacterLevelUp", { IsLevelUpComplete = false, SelectableFeats = { tough, alert } })
    local levelupTab = ccTab("levelupTab", "New level", true)
    levelupTab.children[2].props.Text = "Fighter"
    local featTab = ccTab("featTab", "Feat", false)
    local tabs = node("ListBox", { Name = "gameplayTabs" }, { levelupTab, featTab })
    -- The HP strip (CharacterLevelUp.xaml): its caption, the old and the new maximum; then the
    -- actions the level gives under their caption.
    local hpStrip = node("StackPanel", { ToolTip = "HP explanation" }, { node("TextBlock", { Text = "Health increased" }),
        node("StackPanel", {}, { node("TextBlock", { Text = "28" }), node("TextBlock", { Text = "37" }) }) })
    local actions = node("StackPanel", { Name = "Actions" }, { node("TextBlock", { Text = "Actions" }),
        node("TextBlock", { Text = "Reckless Attack", ToolTip = "Reckless Attack explanation" }) })
    local features = node("ls.LSToggleButton", { Name = "ToggleFeaturesButton", ToolTip = "Character features" },
        { node("TextBlock", { Text = "Character features" }) })
    local summary = node("StackPanel", { Name = "basePanel" }, { node("TextBlock", { Text = "Hit points +7" }), hpStrip, actions, features })
    local editSkills = node("ls.LSToggleButton", { Name = "editSkillsButton" }, { node("TextBlock", { Text = "Choose expertise" }) })
    local panel = node("Control", { Name = "gameplayPanel" }, { summary, editSkills })
    local accepted = false
    local finish = button("finishLevelUpButton", "Accept", function() accepted = true end, { IsEnabled = false })
    local close = node("ls.LSButton", { Name = "CloseLevelUpButton", CommandParameter = "CloseWidget" })
    local prevClass = node("ls.LSButton", { Name = "leftBtn" })
    local missing = node("Control", { Name = "MissingRequirementsError" }, { node("TextBlock", { Text = "Not every choice is made" }) })
    local intro = node("StackPanel", { Name = "LevelUpIntroPanel" }, { node("TextBlock", { Text = "Level!" }) })
    local grid = node("Grid", { Name = "levelUp" }, { tabs, panel, node("ContentControl", { Name = "gameplaySubPanel" }),
        missing, finish, close, prevClass })
    local widget = node("ls.UIWidget", { Name = "CharacterLevelUp", ContextName = "CharacterLevelUp", DataContext = lvModel },
        { grid, intro })
    canvas.children = { widget }
    local s = assert(Host.snapshot())
    check(s.key:find("CharacterLevelUp/", 1, true) == 1 and s.title == "Level up", "keyboard level-up is its own graph screen")
    check(entry(s, "tab/levelupTab").label == "New level" and entry(s, "tab/levelupTab").value == "Fighter",
        "level-up tab reads its rendered label and the class it raises")
    local texts = {}
    for _, e in ipairs(s.entries) do texts[#texts + 1] = e.label end
    local all = table.concat(texts, "|")
    check(all:find("Hit points +7", 1, true) and all:find("Not every choice is made", 1, true),
        "the gains and the game's missing-requirements text are readable")
    check(not all:find("Level!", 1, true), "the intro banner is not a stop")
    local hp, heading
    for _, e in ipairs(s.entries) do
        if e.label == "Health increased" then hp = e end
        if e.label == "Actions" then heading = e end
        if e.label == "Character features" then features = e end
    end
    check(hp and hp.value == "from 28 to 37", "the new hit points are said from the old to the new: " .. tostring(hp and hp.value))
    check(heading and heading.role == "String", "a section caption is a heading, not a row to press")
    check(features and features.role == "String", "the features list's toggle heads the list: " .. tostring(features and features.role))
    check(not entry(s, "pending-section"), "a read-only summary is not reported as unsupported")
    check(entry(s, "button/CloseLevelUpButton").label == "Close" and s.back == "button/CloseLevelUpButton",
        "the icon-only close button uses the game's Close and is Escape")
    check(entry(s, "button/AddClassButton") == nil and entry(s, "button/leftBtn").label == "Previous class",
        "the class carousel arrow has a spoken name")
    check(entry(s, "ability/editSkillsButton") and entry(s, "ability/editSkillsButton").label == "Choose expertise",
        "the expertise editor opens from the level-up summary")
    check(not entry(s, "button/finishLevelUpButton").enabled and not Host.perform(s.context, "button/finishLevelUpButton", "activate"),
        "Accept cannot run while choices are missing")
    check(not entry(s, "levelup/complete"), "completion is not claimed early")
    lvModel.props.IsLevelUpComplete = true; finish.props.IsEnabled = true
    grid.children = { tabs, panel, node("ContentControl", { Name = "gameplaySubPanel" }), finish, close, prevClass }
    s = assert(Host.snapshot())
    check(entry(s, "levelup/complete") and entry(s, "levelup/complete").stop == "actions", "completion is said beside Accept")
    check(Host.perform(s.context, "button/finishLevelUpButton", "activate") and accepted, "Accept runs the game's own button")
    -- Feat page: CCLib_k featsPanel, an already taken feat is disabled by the item style.
    local toughItem = ccChoice(tough, false)
    local alertItem = ccChoice(alert, false); alertItem.props.IsEnabled = false
    local featPanel = node("StackPanel", { Name = "featListPanel" }, { node("TextBlock", { Text = "Select a feat" }),
        node("ListBox", { Name = "featsList" }, { toughItem, alertItem }) })
    levelupTab.props.IsSelected, featTab.props.IsSelected = false, true
    panel.children = { featPanel }
    s = assert(Host.snapshot())
    check(entry(s, "choice/featsList/tough") and entry(s, "choice/featsList/tough").enabled, "feats are choices")
    check(not entry(s, "choice/featsList/alert").enabled, "a taken feat stays readable but cannot be chosen")
    check(Host.perform(s.context, "choice/featsList/tough", "activate") and toughItem.props.IsSelected, "a feat is chosen by Enter")
    Ext.Loca.GetTranslatedString = loca
    canvas.children = { cc }
end
checkLevelUp()
check(#errors == 0, table.concat(errors, "\n"))
print(string.format("%d new game graph checks passed", checks))
