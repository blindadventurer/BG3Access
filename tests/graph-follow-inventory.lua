-- Following the game's own focus on the controller bag screens: Container_c, Pickpocket_c,
-- CharacterPanel_c, SplitItem_c, Examine_c and ActiveSearch. The fake trees use the x:Names of
-- the Patch 8 XAML. The game drives these screens; the graph must never press, focus, scroll or
-- set anything, and takes no key.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
LootGraph = assert(loadfile(root .. "/lua/a11y-graph-loot.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    local object = setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
    for _, child in ipairs(object.children) do child.parent = object end
    return object
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local now, published, spoken = 0, nil, {}
local keyboardMode, driven = false, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return "tr:" .. handle end } }
Pad = { HUD_WIDGETS = { HotBar = true, PlayerPortraits_c = true } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.Parent(o) return o.parent end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return keyboardMode end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "OpenContextMenu", "PressControl" }) do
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
-- Each change the fixture makes between ticks stands for a press on the pad (Pad.lastPad), as in
-- the game; padStill holds the pad still, where a settled screen keeps its last read.
local padStill = false
local function tick() now = now + 100; if not padStill then Pad.lastPad = {} end; tickFn() end
local function last() return spoken[#spoken] or "" end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function has(line, piece) return line:find(piece, 1, true) ~= nil end

local function item(name, extra)
    local props = { Name = name, Count = 1, EntityUUID = name:gsub("%s", "-") }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
-- Template.InventoryContainer / Template.InventoryListBoxItem: ListBoxItem (slot) > CellRoot (item).
local function cell(object)
    local cellRoot = node("ls.LSEntityObject", { Name = "CellRoot", DataContext = object })
    return node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = object }) }, { cellRoot }), cellRoot
end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local hotbar = node("ls.UIWidget", { Name = "HotBar_c", ContextName = "HotBar" }, { node("ls.LSButton", { Name = "Slot" }) })

-- Container_c: two open containers, the second one shown; the player's bag toggled on later.
local potion = item("Potion of Healing", { Count = 3 })
local dagger = item("Dagger", { IsStolen = true })
-- LootInventory.Slots: what the window's list is bound to, the source of "empty".
local function slots(...)
    local out = {}
    for i, object in ipairs({ ... }) do out[i] = node("ls.VMInventorySlot", { Index = i, Object = object }) end
    return node("ls.VMInventory", { Slots = out })
end
local chest = node("VMContainer", { Name = "Chest", LootInventory = slots(item("Coin")) })
local body = node("VMContainer", { Name = "Goblin", LootInventory = slots(potion, dagger) })
local player = node("ls.VMPlayer", { ContainerInventoryList = { chest, body },
    UIData = node("UIData", { CurrentContainer = body }),
    SelectedCharacter = node("ls.Character", { Name = "Tav" }) })
local containerModel = node("ls.DCContainerInventory", { CurrentPlayer = player })
local potionCell, potionRoot = cell(potion)
local daggerCell, daggerRoot = cell(dagger)
local emptyCell, emptyRoot = cell(nil)
local multiCancel = prompt("CancelMultiSelectButton", "Cancel selection", "UICancel", { Visibility = "Collapsed" })
local ownBag = node("ListBox", { Name = "CharacterListBox" }, { (cell(item("Rope"))) })
local playerInv = node("StackPanel", { Name = "PlayerInv", Visibility = "Collapsed" }, { ownBag })
local toggle = node("ls.LSToggleButton", { Name = "PlayerInvToggle", BoundEvent = "UITabNext", IsChecked = false },
    { node("ContentPresenter", { Name = "btn", Tag = "Open Inventory" }) })
local containerPad = node("ls.UIWidget", { Name = "Container_c", ContextName = "ContainerInventory", DataContext = containerModel }, {
    text("Goblin", "containerName"),
    node("StackPanel", { Name = "ListHolder" }, {
        node("ListBox", { Name = "ContainerListBox" }, { potionCell, daggerCell, emptyCell }), playerInv }),
    toggle, prompt("TakeAllBtn", "Take all", "UITakeAll"),
    node("ls:AlignableWrapPanel", { Name = "MainButtons" }, {
        prompt("PickUpButton", "Pick up", "UIAccept"), prompt("DropButton", "Drop", "UIAccept", { Visibility = "Collapsed" }),
        multiCancel, prompt("CloseWidgetButton", "Close", "UICancel") }) })
canvas.children = { hotbar, containerPad }
containerPad.props.FocusedElement = potionRoot
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Loot", "the controller container is followed by the loot adapter")
check(snapshot.title == "Goblin, 2 of 2", "the container is named with its place among the open ones")
check(snapshot.focusKey == "item/container/Potion-of-Healing", "the game's focused cell is found by its item")
check(entry(snapshot, "item/container/Potion-of-Healing").label == "Potion of Healing, quantity 3", "the item is its name and count")
check(entry(snapshot, "item/container/Dagger").label == "Dagger, stolen", "a stolen item says so")
check(entry(snapshot, "empty/container/3").label == "Empty", "an empty cell is heard as empty")
check(not entry(snapshot, "item/character/Rope"), "the player's own bag is not listed while it is hidden")
check(entry(snapshot, "button/PickUpButton").value == "A" and entry(snapshot, "button/TakeAllBtn").label == "Take all",
    "the prompts are listed with their pad button")
check(entry(snapshot, "button/PlayerInvToggle").label == "Open Inventory", "the bag toggle is captioned by its hint")
check(not entry(snapshot, "button/DropButton"), "a hidden prompt is not listed")
check(#driven == 0, "reading the container drives nothing")

Nav.start()
tick()
check(has(last(), "Goblin, 2 of 2") and has(last(), "Potion of Healing, quantity 3"), "opening says the container and the cell under the cursor")
check(published == nil and Nav.speaks() and not Nav.owns(), "no keys are taken on the container the game drives")
containerPad.props.FocusedElement = daggerRoot
tick()
check(has(last(), "Dagger, stolen") and has(last(), "2 of 3") and not has(last(), "Goblin"), "the d-pad step says the next cell and its place")
containerPad.props.FocusedElement = emptyRoot
tick()
check(has(last(), "Empty") and has(last(), "3 of 3"), "an empty cell keeps the d-pad audible")
-- Taking the dagger: the cell stays focused and turns empty.
containerPad.props.FocusedElement = daggerRoot
tick()
daggerCell.props.DataContext = node("ls.VMInventorySlot", {})
daggerRoot.props.DataContext = nil
tick()
check(has(last(), "Empty"), "the taken item's cell is heard as empty")
-- The player's bag beside it: crossing into it names the side.
playerInv.props.Visibility = "Visible"
toggle.props.IsChecked = true
containerPad.props.FocusedElement = ownBag.children[1].children[1]
tick()
check(has(last(), "Tav") and has(last(), "Rope"), "crossing into the player's bag says whose it is")
-- Multi-select: the game picks, the graph says it.
multiCancel.props.Visibility = "Visible"
containerPad.props.FocusedElement = potionRoot
tick()
potionCell.props.IsSelected = true
tick()
check(last() == "selected", "picking an item in multi-select is said as a state change")
-- Another container: its name and place.
player.props.UIData.props.CurrentContainer = chest
containerPad.children[1].props.Text = "Chest"
tick()
check(has(last(), "Chest, 1 of 2"), "switching container names it with its place")
check(#driven == 0, "following the container drives nothing")
snapshot = assert(Host.snapshot())
check(not Host.perform(snapshot.context, "item/container/Potion-of-Healing", "activate") and #driven == 0,
    "nothing is taken by the graph")
-- A container reopened before its cells are filled: the game's focus is on nothing listed, so the
-- title alone is said, and the cell is said when the cursor lands, even where the graph already sat.
multiCancel.props.Visibility = "Collapsed"
local ropeRoot = ownBag.children[1].children[1]
local stray = node("Border")
containerPad.props.FocusedElement = potionRoot
tick()
player.props.UIData.props.CurrentContainer = body
containerPad.children[1].props.Text = "Goblin"
containerPad.props.FocusedElement = stray
tick()
check(last() == "Goblin, 2 of 2", "a container whose cursor is on nothing yet says its name alone")
local named = #spoken
tick()
check(#spoken == named, "a container still drawing its cells is not called empty")
containerPad.props.FocusedElement = potionRoot
tick()
check(has(last(), "Potion of Healing") and not has(last(), "Goblin"), "the cell is said when the game's cursor lands on it")
-- The last item taken and the game's focus on nothing listed: the graph's fallback is not said.
local containerList = containerPad.children[2].children[1]
local heard = #spoken
containerList.children = {}
containerPad.props.FocusedElement = stray
tick()
check(#spoken == heard, "after the item is taken, the graph's own guess is not said")
toggle.props.IsChecked = false
tick()
check(#spoken == heard, "a state change on the graph's guess is not said either")
body.props.LootInventory = slots()
tick()
check(#spoken == heard + 1 and last() == "empty", "once its slots hold nothing, the emptied container says it is empty")
tick(); tick()
check(#spoken == heard + 1, "empty is said once")
toggle.props.IsChecked = true
containerPad.props.FocusedElement = ropeRoot
tick()
check(has(last(), "Tav") and has(last(), "Rope"), "the game's cursor moving to the bag on its own names the side")
-- Opening on the bag beside the container: the container's name, then whose bag it is.
player.props.UIData.props.CurrentContainer = chest
containerPad.children[1].props.Text = "Chest"
tick()
check(has(last(), "Chest, 1 of 2. Tav. Rope"), "opening on the player's bag says it is the bag, not the container")
check(#driven == 0, "following the container still drives nothing")
Nav.stop()

-- Pickpocket_c: the same recipe over the victim's Container.
local coin = item("Gold", { Count = 12 })
local victim = node("VMContainer", { Name = "Merchant" })
local pickModel = node("ls.DCPickpocket", { Container = victim, CurrentPlayer = node("ls.VMPlayer", {
    SelectedCharacter = node("ls.Character", { Name = "Tav" }) }) })
local coinCell, coinRoot = cell(coin)
local pickPad = node("ls.UIWidget", { Name = "Pickpocket_c", ContextName = "Pickpocket", DataContext = pickModel }, {
    text("Merchant", "containerName"), node("ListBox", { Name = "ContainerListBox" }, { coinCell }) })
pickPad.props.FocusedElement = coinRoot
canvas.children = { hotbar, pickPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.title == "Merchant" and snapshot.focusKey == "item/container/Gold",
    "pickpocketing follows the victim's pockets like a container")
check(entry(snapshot, "item/container/Gold").label == "Gold, quantity 12", "a pocket item reads like a container's")

-- CharacterPanel_c: two bags, the paperdoll, the hint strip; the inventory tab first.
local gale = node("ls.Character", { Name = "Gale" })
local tav = node("ls.Character", { Name = "Tav", Equipment = node("ls.VMEquipment", { ShowAvailableEquipment = false }) })
local panelModel = node("ls.DCCharacterPanels", { CurrentPlayer = node("ls.VMPlayer", { SelectedCharacter = tav }) })
local book = item("Spellbook", { IsNew = true })
local bookCell, bookRoot = cell(book)
local rope = item("Rope")
local ropeCell, ropeRoot = cell(rope)
local function bag(character, cells, expanded)
    local header = node("ls.LSToggleButton", { Name = "ExpanderButton", Tag = "InventoryExpanderGroup" },
        { node("Grid", {}, { text(character.props.Name, "Title") }) })
    local expander = node("Expander", { Name = "SingleInventoryRoot", DataContext = character, IsExpanded = expanded }, {
        node("StackPanel", { Name = "PanelRoot" }, { header, node("ContentPresenter", { Name = "Content",
            Visibility = expanded and "Visible" or "Collapsed" }, { node("ListBox", { Name = "PlayerInventory" }, cells) }) }) })
    return expander, header
end
local tavBag, tavHeader = bag(tav, { ropeCell }, true)
local galeBag, galeHeader = bag(gale, { bookCell }, true)
local helmet = node("ls.VMEquipmentSlot", { SlotType = "Helmet" })
local boots = node("ls.VMEquipmentSlot", { SlotType = "Boots", Item = item("Leather Boots") })
local helmetRoot = node("ContentControl", { Name = "EquipmentButtonRoot", Tag = "Equipment", DataContext = helmet })
local bootsRoot = node("ContentControl", { Name = "EquipmentButtonRoot", Tag = "Equipment", DataContext = boots })
local campBoots = node("ls.VMEquipmentSlot", { SlotType = "VanityBoots", Item = item("Tasteful Boots") })
local campBootsRoot = node("ContentControl", { Name = "EquipmentButtonRoot", Tag = "Equipment", DataContext = campBoots })
local actionButton = prompt("ItemActionButton", "Read", "UIAccept")
local lock = prompt("ToggleInventoryLockButton", "Lock inventory", "UIMessageBoxY")
local tabs = node("Grid", { Name = "TabContentPresenter", Tag = "Inventory" }, {
    node("ContentPresenter", { Name = "InventoryContent" }, { node("Grid", { Name = "InventoryTabRoot" }, {
        node("StackPanel", { Name = "InventorPanel" }, { tavBag, galeBag }) }) }) })
local selectorCell = node("ls.LSEntityObject", { Name = "SlotRoot", DataContext = item("Iron Helmet") })
local selector = node("StackPanel", { Name = "EquipmentSelector", Visibility = "Collapsed" }, {
    text("Helmet"), node("ItemsControl", { Name = "EquipmentSelectionView" }, { selectorCell }) })
local filterBox = node("ls.LSCheckBox", { Name = "PartyInventoryButton", Content = "Party inventory", IsChecked = true })
local sortBox = node("ls.LSCheckBox", { Name = "Button", Tag = "Sort", Content = node("VMSort", { Name = "By weight" }) })
local filter = node("ContentPresenter", { Name = "InventoryFilter", Visibility = "Collapsed" }, {
    node("ls.LSNineSliceImage", { Name = "FilterRoot" }, { text("Filters"), filterBox, sortBox }) })
-- The 3D figure holds nothing to read: its subtree is never walked.
local paperdoll = node("Grid", { Name = "PaperDollGrid" }, { node("ls.LSPaperdoll", { Name = "PaperDoll" }) })
local panelPad = node("ls.UIWidget", { Name = "CharacterPanel_c", ContextName = "CharacterPanels", DataContext = panelModel }, {
    node("Grid", { Name = "CharSheetPanelRoot" }, { paperdoll, tabs, filter,
        node("Grid", { Name = "Equipment" }, { node("Grid", { Name = "EquipmentSlotsMainSection" }, {
            node("ContentPresenter", { Name = "HelmetSlot" }, { helmetRoot }),
            node("ContentPresenter", { Name = "BootsSlot" }, { bootsRoot }) }),
            node("Grid", { Name = "VanityArmorSlots" }, { node("ContentPresenter", { Name = "VanityBootsSlot" }, { campBootsRoot }) }),
            selector }),
        node("ls:AlignableWrapPanel", { Name = "Hints" }, { actionButton, lock,
            prompt("CloseWidgetButton", "Close", "UICancel") }) }) })
local portraits = node("ls.UIWidget", { Name = "PlayerPortraits_c", ContextName = "PlayerPortraits_c" },
    { node("ls.LSButton", { Name = "Portrait" }) })
canvas.children = { hotbar, portraits, panelPad }
panelPad.props.FocusedElement = tavHeader
driven = {}
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Inventory", "the controller character panel is followed by the inventory adapter")
check(snapshot.title == "tr:h283ce3cbg6733g4d4fgb15ag88eaac9d99fa, Tav", "its title is the carousel tab and the selected character")
check(snapshot.focusKey == "party/1" and entry(snapshot, "party/1").expandable, "a bag's header is the game's focus")
check(entry(snapshot, "item/2/Spellbook").reason == "new" and entry(snapshot, "item/2/Spellbook").parent == "party/2",
    "an item belongs to its owner's bag and says it is new")
check(entry(snapshot, "slot/Helmet").label == "tr:h58b71a66g5678g4147g937cg48c99e07c2d5: tr:h823595e6g550fg4614gb1ddgdcd323bb4c69",
    "an empty equipment slot is named by the game's own slot handle")
check(entry(snapshot, "slot/Boots").label == "tr:h7391420agc641g4cc8gae1bgb575af1ddf56: Leather Boots", "a filled slot says its item")
check(entry(snapshot, "button/ItemActionButton").value == "A" and entry(snapshot, "button/ToggleInventoryLockButton").value == "hold Y",
    "the hint strip is listed with the pad buttons, hold where the game holds")
check(#driven == 0, "reading the panel drives nothing")
local paperdollRead = false
local childrenOf = Ext.Graph.Children
function Ext.Graph.Children(o) if o == paperdoll then paperdollRead = true end; return childrenOf(o) end
Host.snapshot()
Ext.Graph.Children = childrenOf
check(not paperdollRead, "the 3D figure's subtree is not walked")

spoken = {}
Nav.start()
tick()
check(has(last(), "tr:h283ce3cbg6733g4d4fgb15ag88eaac9d99fa, Tav") and has(last(), "Tav, expanded"),
    "opening says the tab, the character and the bag header under the cursor")
check(published == nil and not Nav.owns(), "the panel takes no keys")
panelPad.props.FocusedElement = ropeRoot
tick()
check(last() == "Rope", "the d-pad into the bag says the item alone, a single item has no place to count")
panelPad.props.FocusedElement = bookRoot
tick()
check(has(last(), "Gale") and has(last(), "Spellbook, new"), "crossing into another bag says whose it is")
check(not has(last(), "Gale. Gale"), "the owner is said once, by the bag's header: " .. last())
panelPad.props.FocusedElement = helmetRoot
tick()
check(has(last(), "tr:h091222a8ga54fg4ac6g862dg4b260b2c37f0") and has(last(), "tr:h58b71a66g5678g4147g937cg48c99e07c2d5"),
    "moving to the paperdoll names the equipment group and the slot")
-- Camp shoes are "Boots" in the game's own words too: their section's heading tells them apart.
panelPad.props.FocusedElement = campBootsRoot
tick()
check(has(last(), "tr:hd0ce1dceg17fcg427cga007gad73bae7e0ab") and has(last(), "Tasteful Boots"),
    "crossing into the camp clothes says their heading: " .. last())
panelPad.props.FocusedElement = bootsRoot
tick()
check(has(last(), "tr:h091222a8ga54fg4ac6g862dg4b260b2c37f0") and has(last(), "Leather Boots"),
    "and back in the main section it is the equipment again: " .. last())
-- With the pad still, a scan reads the game's focus alone: a change elsewhere waits for the next
-- whole read (a second at most), and a moved focus is read at once.
tick(); tick(); tick(); tick(); tick()
padStill = true
for _ = 1, 5 do tick() end -- the pad counts as still after 400 ms
local heard = #spoken
local walkedBefore = Ext.Graph.Children
local childReads = 0
function Ext.Graph.Children(o) childReads = childReads + 1; return walkedBefore(o) end
tick()
local stillReads = childReads
padStill, childReads = false, 0
tick()
local wholeReads = childReads
padStill = true; for _ = 1, 5 do tick() end
heard = #spoken; childReads = 0; tick()
check(childReads == stillReads and stillReads * 2 < wholeReads and #spoken == heard,
    "a still pad on the same element reads the screen list alone, not the bags, and says nothing: " .. stillReads .. " of " .. wholeReads)
boots.props.Item = item("Iron Boots")
tick()
check(#spoken == heard, "a change the player did not make waits for the next whole read")
for _ = 1, 10 do tick() end
check(has(last(), "Iron Boots"), "and is heard within a second: " .. last())
panelPad.props.FocusedElement = campBootsRoot
heard = #spoken
tick()
check(#spoken == heard + 1 and has(last(), "Tasteful Boots"), "a moved focus is read at once, pad still or not: " .. last())
Ext.Graph.Children = walkedBefore
padStill = false
boots.props.Item = item("Leather Boots")
panelPad.props.FocusedElement = bootsRoot
tick()
panelPad.props.FocusedElement = helmetRoot
tick()
-- A on the slot: the selector opens and the game moves its focus into it.
selector.props.Visibility = "Visible"
tav.props.Equipment.props.ShowAvailableEquipment = true
panelPad.props.FocusedElement = selectorCell
tick()
check(has(last(), "Helmet") and has(last(), "Iron Helmet"), "the equipment selector opens with its slot and the item under the cursor")
selector.props.Visibility = "Collapsed"
tav.props.Equipment.props.ShowAvailableEquipment = false
panelPad.props.FocusedElement = helmetRoot
tick()
check(has(last(), "tr:h58b71a66g5678g4147g937cg48c99e07c2d5"), "closing the selector returns to the slot")
-- The filter drawer.
filter.props.Visibility = "Visible"
panelPad.props.FocusedElement = filterBox
tick()
check(has(last(), "tr:h8eb391adgf10dg4ff6g82e0gd51409b06d83") and has(last(), "Party inventory, selected"),
    "the filter drawer opens with the checked filter under the cursor")
panelPad.props.FocusedElement = sortBox
tick()
check(has(last(), "tr:h9414328dgbabeg4602g82c1g4c947c1c8e34") and has(last(), "By weight"), "the sort options are their own group")
filter.props.Visibility = "Collapsed"
-- A bumper turns the carousel: the tab is said, then the row the game focused.
local strength = node("ls.LSButton", { Name = "EntryRoot" }, { text("Strength"), text("14") })
tabs.props.Tag = "Features"
tabs.children = { node("ContentPresenter", { Name = "CharacteristicsContent" }, { strength }) }
panelPad.props.FocusedElement = strength
tick()
check(has(last(), "tr:hf47ecf7fg134ag450bgbd19g842767d4bf78, Tav") and has(last(), "Strength, 14"),
    "a new tab says its name and the focused row")
-- A sheet tab's feature group: its header (an Expander's ExpanderButton) and each row in it are
-- where the game's focus lands, and the rows belong to the header (2026-12-03 pad test).
local groupButton = node("ls.LSToggleButton", { Name = "ExpanderButton", Tag = "ExpanderGroup" }, { text("Conditions", "Title") })
local burning = node("ContentControl", { Name = "FocusableContent" }, { text("Burning", "Name") })
local conditions = node("Expander", { Name = "ExpanderButtonConditions", IsExpanded = true },
    { node("DockPanel", { Name = "DockRoot" }, { groupButton, burning }) })
local banner = node("ContentControl", {}, { text("Level 3 Cleric") })
local armour = node("ContentControl", {}, { text("Armour Class 12") })
tabs.children = { node("ContentPresenter", { Name = "CharacteristicsContent" }, { strength, conditions, banner, armour }) }
panelPad.props.FocusedElement = groupButton
snapshot = assert(Host.snapshot())
local groupKey = snapshot.focusKey
check(groupKey and entry(snapshot, groupKey).label == "Conditions" and entry(snapshot, groupKey).expandable
    and entry(snapshot, groupKey).expanded, "a feature group's header is a row with its expanded state")
tick()
check(has(last(), "Conditions") and has(last(), "expanded"), "the header is said with its state: " .. last())
panelPad.props.FocusedElement = burning
snapshot = assert(Host.snapshot())
check(entry(snapshot, snapshot.focusKey).label == "Burning" and entry(snapshot, snapshot.focusKey).parent == groupKey,
    "a condition is its own row inside its group")
tick()
check(has(last(), "Burning"), "the condition under the game's cursor is said")
-- A reaction (Reactions_c.xaml): its switches are icons and its price an icon, so the row was
-- heard as "Opportunity Attack, Cost:, 1 of 13" (issue #45). Now its name, state and price.
local slot = node("ls.VMActionResource", { Name = "Spell Slot", MaxValue = 1, Level = 1 })
local charges = node("ls.VMActionResource", { Name = "Endeavour Charges", MaxValue = 2, Level = 0 })
local rebuke = node("ls.VMInterrupt", { Name = "Hellish Rebuke", Enabled = true, Ask = true, CanUse = true,
    Costs = { node("ls.VMActionResource", { Name = "Reaction", MaxValue = 1, Level = 0 }), slot } })
local shot = node("ls.VMInterrupt", { Name = "Disarming Shot", Enabled = true, Ask = false, CanUse = false,
    Costs = { charges } })
local rebukeRow = node("ContentControl", { Name = "FocusableContent", DataContext = rebuke },
    { text("Hellish Rebuke", "Name"), text("tr:h8189a676g99feg436fgb9e6g7500c6690fb6:", "CostTxt") })
local shotRow = node("ContentControl", { Name = "FocusableContent", DataContext = shot }, { text("Disarming Shot", "Name") })
tabs.children = { node("ContentPresenter", { Name = "CharacteristicsContent" }, { strength, conditions, rebukeRow, shotRow }) }
panelPad.props.FocusedElement = rebukeRow
snapshot = assert(Host.snapshot())
local rebukeEntry = entry(snapshot, snapshot.focusKey)
check(rebukeEntry.label == "Hellish Rebuke" and rebukeEntry.value == "on, ask first"
    and rebukeEntry.reason == "tr:h8189a676g99feg436fgb9e6g7500c6690fb6: Reaction, Spell Slot, level 1",
    "a reaction row says its switches and its price: " .. tostring(rebukeEntry.value) .. " / " .. tostring(rebukeEntry.reason))
tick()
check(has(last(), "Hellish Rebuke") and has(last(), "ask first") and has(last(), "Spell Slot, level 1")
    and not has(last(), "Cost:,"), "the reaction is said whole: " .. last())
rebuke.props.Enabled = false
tick(); tick()
check(last() == "off", "A turns it off and only the new state is said: " .. last())
panelPad.props.FocusedElement = shotRow
snapshot = assert(Host.snapshot())
check(entry(snapshot, snapshot.focusKey).value == "on, automatic, unavailable"
    and entry(snapshot, snapshot.focusKey).reason == "tr:h8189a676g99feg436fgb9e6g7500c6690fb6: Endeavour Charges: 2",
    "an automatic reaction that cannot be used now, with a count in its price")
shot.props.Costs = {}
snapshot = assert(Host.snapshot())
check(entry(snapshot, snapshot.focusKey).reason == "tr:h8189a676g99feg436fgb9e6g7500c6690fb6: tr:ha37e3c9bg31f4g4ab3g8f70gd65ec2a913ce",
    "a reaction with no costs is free")
tabs.children = { node("ContentPresenter", { Name = "CharacteristicsContent" }, { strength, conditions }) }
panelPad.props.FocusedElement = burning
tick()
-- Focus on something no adapter lists: said by its own text, under a stop of its own.
panelPad.props.FocusedElement = banner
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == "unlisted/ContentControl/Level 3 Cleric" and entry(snapshot, snapshot.focusKey).label == "Level 3 Cleric"
    and entry(snapshot, snapshot.focusKey).stop == "unlisted", "an unlisted focus target is read by its text")
tick()
check(has(last(), "Level 3 Cleric"), "and said where the game's cursor is: " .. last())
-- A d-pad step to the next unnamed stat is a move, said once (2026-12-07: said twice, as a
-- press that left the focus, when every unnamed stat had one key).
local padSerial = 0
Host.padNavPress = function() return padSerial, "DPadDown" end
tick()
local heard = #spoken
padSerial = padSerial + 1
panelPad.props.FocusedElement = armour
tick(); tick(); tick()
check(#spoken == heard + 1 and has(last(), "Armour Class 12"), "the next unnamed stat is said once: " .. #spoken - heard)
Host.padNavPress = nil
-- The game's empty navigation anchor (after a bumper) has no text: nothing is said for it.
local anchor = node("Border", { Name = "WidgetNavigationPrimaryFakeElement" })
panelPad.children[1].children[#panelPad.children[1].children + 1] = anchor
panelPad.props.FocusedElement = anchor
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == nil, "the empty navigation anchor is not a row")
panelPad.children[1].children[#panelPad.children[1].children] = nil
-- A focus too large to capture (past the tooltip scan limit) stays unsaid; the screen still reads.
local many = {}
for i = 1, 3100 do many[i] = text("line " .. i) end
local huge = node("Grid", { Name = "WholePanel" }, many)
panelPad.children[1].children[#panelPad.children[1].children + 1] = huge
panelPad.props.FocusedElement = huge
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == nil and #snapshot.entries > 0, "a focus too large to capture leaves the screen read, unsaid itself")
panelPad.children[1].children[#panelPad.children[1].children] = nil
tabs.children = { node("ContentPresenter", { Name = "CharacteristicsContent" }, { strength }) }
panelPad.props.FocusedElement = strength
tick()
-- A character whose model Name reads nothing is named by its own bag header; on a tab without
-- bags the title is the tab alone, never "Inventory, Inventory".
tav.props.Name = nil
snapshot = assert(Host.snapshot())
check(snapshot.title == "tr:hf47ecf7fg134ag450bgbd19g842767d4bf78", "a sheet tab without the name says the tab alone")
tabs.props.Tag = "Inventory"
tabs.children = { node("ContentPresenter", { Name = "InventoryContent" }, { node("Grid", { Name = "InventoryTabRoot" }, {
    node("StackPanel", { Name = "InventorPanel" }, { tavBag, galeBag }) }) }) }
panelPad.props.FocusedElement = ropeRoot
snapshot = assert(Host.snapshot())
check(snapshot.title == "tr:h283ce3cbg6733g4d4fgb15ag88eaac9d99fa, Tav", "the bag header names the character: " .. tostring(snapshot.title))
tav.props.Name = "Tav"
check(#driven == 0 and published == nil, "following the panel drives nothing and takes no key")
Nav.stop()

-- SplitItem_c over the panel: the splitter wins and speaks its count.
local splitData = node("SplitItemData", { Item = item("Arrow"), TargetCount = 1, ItemCount = 20 })
local slider = node("ls.LSSlider", { Name = "Slider", Value = 1, Maximum = 20 })
local splitPad = node("ls.UIWidget", { Name = "SplitItem_c", DataContext = node("ls.Widget", {
    CurrentPlayer = node("ls.VMPlayer", { UIData = node("UIData", { SplitItemData = splitData }) }) }) }, {
    node("Grid", {}, { text("Arrow"), slider }),
    node("StackPanel", { Name = "ControllerHints" }, { node("ls.LSButton", { BoundEvent = "UIAccept" }, { text("Confirm") }) }) })
canvas.children = { hotbar, portraits, splitPad, panelPad }
snapshot = assert(Host.snapshot())
check(snapshot.key == "SplitItem" and snapshot.focusKey == "slider/Slider", "the splitter ranks over the panel it opens on, read by the keyboard's generic reader")
spoken = {}
Nav.start()
tick()
check(has(last(), "Arrow") and has(last(), "1 of 20"), "the splitter opens with the item and N of M: " .. last())
slider.props.Value = 5
tick()
check(last() == "5 of 20", "moving the stick says the new count alone: " .. last())
check(#driven == 0, "the splitter is not driven")
Nav.stop()

-- Examine_c: a creature's stat rows, then an item card.
local ac = node("ContentControl", { Name = "ACInfo" }, { text("Armour Class"), text("14") })
local strengthRow = node("ContentPresenter", { DataContext = node("Ability") }, { node("ContentControl", {}, { text("STR"), text("10") }) })
local target = node("ls.Character", { Name = "Goblin" })
local examineModel = node("ls.DCExamine", { CurrentPlayer = node("ls.VMPlayer", { UIData = node("UIData", { ExamineTarget = target }) }) })
local viewer = node("Grid", { Name = "CharacterViewer" }, { ac,
    node("ItemsControl", { Name = "AbilitiesRow", DataContext = target }, { node("StackPanel", {}, { strengthRow }) }) })
local examinePad = node("ls.UIWidget", { Name = "Examine_c", ContextName = "Examine", DataContext = examineModel }, { viewer,
    node("StackPanel", { Name = "ControllerHints" }, { prompt("CloseBtn", "Close", "UICancel") }) })
examinePad.props.FocusedElement = ac
canvas.children = { hotbar, examinePad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Examine" and snapshot.title == "Goblin" and snapshot.focusKey,
    "examine follows the focused stat row, by the keyboard's generic examine panel")
check(entry(snapshot, snapshot.focusKey).label == "Armour Class, 14", "a stat row is its label and value")
examinePad.props.FocusedElement = strengthRow.children[1]
snapshot = assert(Host.snapshot())
check(entry(snapshot, snapshot.focusKey).label == "STR, 10", "an ability inside a list is found by the row that holds it")
-- Examine_c's FeaturesListItemTemplate: the ManagedTooltip is on the ContentControl inside the item.
local feature = node("ContentControl", { ToolTip = "Attack a creature that leaves your reach." }, { text("Opportunity Attack") })
viewer.children[#viewer.children + 1] = node("ItemsControl", { Name = "FeaturesHolder", DataContext = target },
    { node("ContentPresenter", { DataContext = node("ls.VMPassive") }, { feature }) })
examinePad.props.FocusedElement = feature
snapshot = assert(Host.snapshot())
local featureTip = Host.tooltip(snapshot.context, snapshot.focusKey)
check(entry(snapshot, snapshot.focusKey).label == "Opportunity Attack" and featureTip
    and featureTip.lines[1].text == "Attack a creature that leaves your reach.",
    "a feature row reads the tooltip on the element inside it (2026-12-04, pad: \"No tooltip\")")
local card = node("ContentControl", { Name = "ItemTooltip" }, { text("Longsword"), text("1d8 Slashing") })
examinePad.children[1] = node("Grid", { Name = "ItemViewer" }, { card })
examinePad.props.FocusedElement = card
target.props.Name = "Longsword"
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == "card" and entry(snapshot, "card").label == "Longsword. 1d8 Slashing", "the item card is read whole")
check(#driven == 0, "examine drives nothing")

-- ActiveSearch: held A in the world, the rows of what is in reach.
local barrel = node("VMInteractable", { Name = "Barrel", EntityUUID = "b1", IsContainer = true, HasLoot = false, HasBeenOpened = true })
local purse = node("VMInteractable", { Name = "Purse", EntityUUID = "p1", HasIllegalInteraction = true })
local barrelRow = node("ContentControl", { Name = "FocusableContent", DataContext = barrel })
local purseRow = node("ContentControl", { Name = "FocusableContent", DataContext = purse })
local search = node("ls.UIWidget", { Name = "ActiveSearch", ContextName = "ActiveSearch", DataContext = node("ls.DCActiveSearch") }, {
    node("ItemsControl", { Name = "InteractableObjectsList" }, { barrelRow, purseRow }),
    node("Grid", { Name = "ControllerHints" }, { prompt("ActionBtn", "Open", "UIAccept") }) })
search.props.FocusedElement = barrelRow
canvas.children = { hotbar, search }
keyboardMode = true -- a controller-only screen is followed whatever the device flag says
spoken, driven = {}, {}
Nav.start()
tick()
check(has(last(), "tr:hd3ed8394g34a6g4e76g9a43gcaf52ddb2dd4") and has(last(), "Barrel, tr:h823595e6g550fg4614gb1ddgdcd323bb4c69")
    and has(last(), "1 of 2"), "Active Search opens with its title and the focused object, empty and placed")
search.props.FocusedElement = purseRow
tick()
check(has(last(), "Purse, tr:h884b6c13g5338g497dga91bg582640938cf9") and has(last(), "2 of 2"), "taking it would be theft, and that is said")
check(published == nil and #driven == 0, "Active Search takes no keys and presses nothing")
-- Released: the panel is gone, and the graph stands down.
canvas.children = { hotbar }
tick()
check(not Nav.speaks(), "the graph stands down when Active Search closes")
Nav.stop()

-- SpellBook_c: the pad's spellbook, its own screen. Groups are Expanders (ExpanderButton, Title and
-- the prepared count) over EntryRoot cells whose DataContext is the spell; the level groups are
-- ExpanderButtonFeatures. The three values under the portrait have no caption on screen. X lays
-- PreparePanel over the page, its own prepared list over the groups, Activated on a prepared spell.
do
    local function spell(name, level) return node("ls.VMCharacterAction", { Name = name, PrototypeID = name, SpellSlotLevel = level }) end
    local function cellOf(action) return node("ContentControl", { Name = "EntryRoot", DataContext = action }) end
    local function group(name, cells, ...)
        local header = node("ls.LSToggleButton", { Name = "ExpanderButton" }, { text(...), text(select(2, ...)) })
        return node("Expander", { Name = name, IsExpanded = true }, { header, node("ItemsControl", {}, cells) }), header
    end
    local missile, shield, sleep = spell("Magic Missile", 1), spell("Shield", 1), spell("Sleep", 1)
    local preparedCell, missileCell, shieldCell = cellOf(missile), cellOf(missile), cellOf(shield)
    local preparedGroup, preparedHeader = group("ManuallyPreparedTitle", { preparedCell }, "Prepared Spells", "1/4")
    local levelGroup = group("ExpanderButtonFeatures", { missileCell, shieldCell }, "Level 1 Spells")
    local dc = node("ContentControl", { Name = "SpellDCContainer" }, { text("14", "SpellDC") })
    local overlayMissile, overlaySleep = cellOf(missile), cellOf(sleep)
    local overlay = node("Border", { Name = "PreparePanel", Visibility = "Collapsed" }, {
        node("ItemsControl", { Name = "PreparedSpellsList" }, { overlayMissile }),
        (group("ExpanderButtonFeatures", { cellOf(missile), overlaySleep }, "Level 1 Spells")) })
    local gale = node("ls.Character", { Name = "Gale" })
    local book = node("ls.UIWidget", { Name = "SpellBook_c",
        DataContext = node("ls.DCSpellBook", { CurrentPlayer = node("ls.VMPlayer", { SelectedCharacter = gale }) }) }, {
        node("ListBox", { Name = "Navigation" }, { text("Wizard", "Label") }),
        node("Grid", { Name = "PaperDollGrid" }, { text("Should not be read") }),
        node("DockPanel", { Name = "GeneralPanel" }, { text("Spellbook", "PanelTitle"), preparedGroup, levelGroup }),
        node("StackPanel", { Name = "InfoPanel" }, { dc }),
        overlay,
        node("StackPanel", { Name = "ButtonHints" }, { prompt("ToggleListView", "List view", "UISwitchView"),
            prompt("CloseButton", "Close", "UICancel", { CommandParameter = "CloseWidget" }) }) })
    book.props.FocusedElement = missileCell
    canvas.children = { hotbar, book }
    keyboardMode = false
    local s = assert(Host.snapshot())
    local function labelled(label) for _, row in ipairs(s.entries) do if row.label == label then return row end end end
    check(s.follow and s.key == "Spellbook" and s.focusKey == labelled("Magic Missile").key,
        "the pad's spellbook is followed onto the spell the game's cursor is on, even where its spell stands twice")
    check(has(s.title, "Wizard") and has(s.title, "Gale"), "its title names the book and the character: " .. s.title)
    check(labelled("Prepared Spells, 1/4") and labelled("Prepared Spells, 1/4").expandable
        and labelled("Level 1 Spells").expandable, "each group is a header with its count")
    check(labelled("Magic Missile, tr:SpellbookLevel") or labelled("Magic Missile, level 1"),
        "outside a level group a spell says its level")
    check(labelled("Shield") and labelled("Shield").parent == labelled("Level 1 Spells").key,
        "inside a level group a spell is its name alone, under its group")
    check(labelled("tr:h1eb444a8g4504g4584g8848g63dbed07edee: 14") or labelled("Spell Save DC: 14"),
        "a value under the portrait is said with its name")
    check(entry(s, "button/CloseButton").value == "B", "closing is the game's B")
    for _, row in ipairs(s.entries) do check(not has(row.label, "Should not be read"), "the paper doll is not read") end
    book.props.FocusedElement = preparedHeader
    s = assert(Host.snapshot())
    check(s.focusKey == labelled("Prepared Spells, 1/4").key, "a group's header takes the cursor")
    -- X: the prepare overlay, over the page.
    overlay.props.Visibility = "Visible"
    missile.props.Activated = true
    book.props.FocusedElement = overlaySleep
    s = assert(Host.snapshot())
    check(s.key == "SpellbookPrepare" and s.focusKey == labelled("Sleep").key, "the overlay is its own screen, on the spell in focus")
    check(labelled("Magic Missile, tr:SpellbookLevel") or labelled("Magic Missile, level 1"),
        "the overlay's prepared list says the level")
    check((labelled("Magic Missile, tr:SpellbookPrepared") or labelled("Magic Missile, prepared")) ~= nil,
        "a prepared spell in a group is marked prepared")
    check(not labelled("Shield") and not labelled("tr:h1eb444a8g4504g4584g8848g63dbed07edee: 14"),
        "the page beneath the overlay is not read")
    spoken, driven, published = {}, {}, nil
    Nav.start(); tick()
    check(has(last(), "Sleep"), "opening says the spell in focus: " .. last())
    check(published == nil and #driven == 0, "the spellbook takes no keys and presses nothing")
    Nav.stop()
    -- Closed, in keyboard mode, as Active Search above leaves it for the keyboard checks below.
    canvas.children = { hotbar }
    keyboardMode = true
    Host.snapshot()
end

-- Alchemy_c: the pad's alchemy. Groups are Expanders RecipesExpander (ExpanderButton, the group's name
-- and count) over EntryRoot rows, DataContext the recipe; the recipe in focus is SelectedRecipe and its
-- crafting side (ExtractAndCrafting) is said with it.
do
    local healing = node("ls.VMRecipe", { CanBeCrafted = false, IsNew = true })
    local healingRow = node("ContentControl", { Name = "EntryRoot", DataContext = healing }, { text("Potion of Healing", "Name") })
    local header = node("ls.LSToggleButton", { Name = "ExpanderButton" }, { text("Potions", "GroupName"), text(" (0/1)") })
    local alchemy = node("ls.UIWidget", { Name = "Alchemy_c", ContextName = "Alchemy",
        DataContext = node("ls.DCAlchemy", { SelectedRecipe = healing }) }, {
        node("ListBox", { Name = "Navigation" }, {
            node("ListBoxItem", { Name = "SolutionsTab", IsSelected = true }, { text("Solutions") }),
            node("ListBoxItem", { Name = "ExtractsTab", IsSelected = false }, { text("Extracts") }) }),
        node("ScrollViewer", { Name = "RecipesScrollViewer" }, {
            node("Expander", { Name = "RecipesExpander", IsExpanded = true }, { header, node("ItemsControl", { Name = "RecipesList" }, { healingRow }) }) }),
        node("Grid", { Name = "ExtractAndCrafting" }, { text("Salt:"), text("Thieves' Parasol"), text("0/1"), text("Missing ingredients") }),
        node("StackPanel", { Name = "Hints" }, { prompt("CloseWidgetButton", "Close", "UICancel") }) })
    alchemy.props.FocusedElement = healingRow
    canvas.children = { hotbar, alchemy }
    keyboardMode = false
    local s = assert(Host.snapshot())
    local function labelled(label) for _, row in ipairs(s.entries) do if row.label == label then return row end end end
    local recipe = labelled("Potion of Healing, new, missing ingredients") or labelled("Potion of Healing, tr:AlchemyNew, tr:AlchemyMissing")
    check(s.follow and s.key == "Alchemy" and recipe and s.focusKey == recipe.key, "the pad's alchemy is followed onto the recipe in focus")
    check(has(s.title, "Solutions"), "its title names the tab: " .. s.title)
    check(labelled("Potions (0/1)") and labelled("Potions (0/1)").expandable and recipe.parent == labelled("Potions (0/1)").key,
        "a group is a header with its count, its recipes under it")
    check(recipe.reason == "Salt: Thieves' Parasol, 0/1. Missing ingredients", "the recipe in focus says what it takes: " .. tostring(recipe.reason))
    alchemy.props.FocusedElement = header
    s = assert(Host.snapshot())
    check(s.focusKey == labelled("Potions (0/1)").key, "a group's header takes the cursor")
    canvas.children = { hotbar }
    keyboardMode = true
    Host.snapshot()
end

-- The keyboard path is unchanged: the keyboard twins still wait for a keyboard key, and an
-- unadapted keyboard screen with a shared ContextName is not taken for its twin.
keyboardMode = false
canvas.children = { node("ls.UIWidget", { Name = "ContainerWidget", ContextName = "ContainerInventory", DataContext = containerModel }) }
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard container still waits for a keyboard key")
-- The game leaves the pad (any key, the mouse) and builds the keyboard twin before the extender
-- has seen a keyboard key: once the pad's interface was up and none of it is left, the screen is
-- read without taking keys, so the old pad reader stays quiet (2026-12-03, level-up).
canvas.children = { hotbar, panelPad }
assert(Host.snapshot())
local keyboardExamine = node("ls.UIWidget", { Name = "ContainerWidget", ContextName = "ContainerInventory", DataContext = containerModel })
canvas.children = { keyboardExamine }
local awaiting, why = Host.snapshot()
check(awaiting and awaiting.awaitingKeys and not awaiting.follow, "a keyboard screen after the pad is read: " .. tostring(why))
spoken, published = {}, nil
Nav.start()
tick()
check(#spoken > 0 and published == nil and Nav.speaks() and not Nav.owns(),
    "it is said, takes no key, and the graph speaks for it")
keyboardMode = true
tick()
check(published ~= nil and Nav.owns(), "the first keyboard key gives the graph its keys")
Nav.stop()
canvas.children = { node("ls.UIWidget", { Name = "Examine", ContextName = "Examine" }, { node("ls.LSButton", { Name = "CloseExamine" }) }) }
keyboardMode = true
none = Host.snapshot()
check(none == nil or not none.follow, "the keyboard examine panel is not read as its controller twin")
-- The keyboard's Examine (Examine.xaml: the sheet's lines, then CloseExamine): the lines stay
-- the page's content and the cursor walks them, not Close alone (2026-12-04).
do
    local kac = node("ContentControl", { Name = "ACInfo" }, { text("Armour Class"), text("14") })
    local ktarget = node("ls.Character", { Name = "Goblin" })
    local kmodel = node("ls.DCExamine", { CurrentPlayer = node("ls.VMPlayer", { UIData = node("UIData", { ExamineTarget = ktarget }) }) })
    ktarget.props.Name, ktarget.props.EntityUUID = "ResStr_123", "gale-uuid"
    local savedNav, savedEntity = _G.Nav, Ext.Entity
    _G.Nav = { nameOf = function(e) return e and e.name end }
    Ext.Entity = { Get = function(uuid) return uuid == "gale-uuid" and { name = "Gale" } or nil end }
    canvas.children = { node("ls.UIWidget", { Name = "Examine", ContextName = "Examine", DataContext = kmodel }, {
        node("ls.LSButton", { Name = "rotateRightBtn" }, { text("Rotate") }),
        node("Grid", { Name = "ItemInfoPanel" }, { kac,
            -- FeaturesListItemTemplate (CharacterSheetTemplates_k.xaml): the tooltip is the row's.
            node("Border", { Name = "root", ToolTip = "You can see in the dark up to 12 m." },
                { node("Grid", {}, { text("Darkvision", "NameLabel") }) }) }),
        node("ls.LSButton", { Name = "CloseExamine" }) }) }
    local k = assert(Host.snapshot())
    local function line(label) for _, e in ipairs(k.entries) do if e.label == label then return e end end end
    local darkvision = Host.tooltip(k.context, line("Darkvision").key)
    check(darkvision and darkvision.lines[1].text == "You can see in the dark up to 12 m.",
        "Space on a feature's name reads the tooltip of the row it sits in (2026-12-04: \"No tooltip\")")
    check(Host.tooltip(k.context, line("Armour Class").key) == nil, "a line with no tooltip above it still has none")
    check(line("Armour Class").stop == "content" and line("14").stop == "content",
        "the sheet's lines are content, not headings of Close")
    check(k.initialKey == line("Armour Class").key, "the page opens on its sheet, not on Close or the rotate button")
    local q, oldPoll = {}, Host.poll
    Host.poll = function() local e = table.remove(q, 1); if e then return e.context, e.key end end
    spoken, published = {}, nil
    Nav.start(); tick()
    check(has(last(), "Gale") and has(last(), "Armour Class"),
        "the keyboard's Examine opens on the sheet, titled by the companion's name: " .. last())
    q[#q + 1] = { context = published.context, key = "DOWN" }; tick()
    check(has(last(), "14"), "the arrows walk the sheet: " .. last())
    Nav.stop(); Host.poll = oldPoll
    _G.Nav, Ext.Entity = savedNav, savedEntity
end
-- An adapter that splits a stop (page, then equipment, then page again) no longer empties its
-- screen: the stop is kept whole, and the split is recorded once as a gap.
local realSnapshot, realGap, gaps = Host.snapshot, Host.recordGap, {}
Host.recordGap = function(what) gaps[#gaps + 1] = what end
Host.snapshot = function()
    return { key = "Split", title = "Split", context = "split:1", follow = true, focusKey = "b", entries = {
        { key = "a", label = "Alpha", stop = "page" }, { key = "s", label = "Slot", stop = "equipment" },
        { key = "b", label = "Beta", stop = "page" } } }
end
spoken = {}
Nav.start()
tick(); tick()
check(Nav.speaks() and has(last(), "Beta") and has(last(), "2 of 2"), "a split stop still builds its screen: " .. last())
check(#gaps == 1 and gaps[1] == "stop met twice: Split/page", "and the split is named once in the gaps")
Nav.stop()
Host.snapshot, Host.recordGap = realSnapshot, realGap
print("graph-follow-inventory: " .. checks .. " checks passed")
