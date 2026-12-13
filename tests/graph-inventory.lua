local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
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
local function tr(handle) return "tr:" .. handle end
local EQUIPMENT = "h091222a8ga54fg4ac6g862dg4b260b2c37f0"
local CLOSE = "h6fefa28bg2149g4cacga071gd95b236b2d0b"
local EMPTY = "h823595e6g550fg4614gb1ddgdcd323bb4c69"
local now, published, queue, spoken, activated, clicked = 0, nil, {}, {}, {}, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return tr(handle) end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true } }

-- View models in the shape of ref/bg3 Game/Inventory.lua and Game/Items.lua.
local function item(name, props)
    props = props or {}
    return node("ls.VMItem", { Name = name, Count = props.count or 1, IsNew = props.new == true,
        IsStolen = props.stolen == true, EntityUUID = props.uuid or name, Gold = props.gold,
        Description = props.description,
        Stats = node("ls.VMItemStats", { Weight = node("ls.Stat", { Value = props.weight }) }) })
end
local potion = item("Potion of Healing", { count = 3, new = true, gold = 50, weight = 0.1,
    description = "Drink to regain hit points.", uuid = "potion" })
local dagger = item("Dagger", { stolen = true, uuid = "dagger" })
local shield = item("Wooden Shield", { uuid = "shield" })
local sword = item("Longsword", { uuid = "sword" })
local used = {}
local useCommand = { CanExecute = function(_, target) return target ~= dagger end,
    Execute = function(_, target) used[#used + 1] = target end }
local character = node("ls.Character", { Name = "Tav" })
local player = node("ls.LocalPlayer", { SelectedCharacter = character, PartyGold = 1234 })
local alchemyRecipe = node("ls.VMRecipe", { CanBeCrafted = true })
local model = node("ls.DCAlchemy", { CurrentPlayer = player, UseGameObject = useCommand, SelectedRecipe = alchemyRecipe })

-- Context menus: a ContextMenu on each cell, filled and opened when ContextMenuOpening reaches it.
local function contextMenu(entries)
    local items = {}
    for i, e in ipairs(entries) do
        items[i] = node("MenuItem", { Header = node("ls.VMContextMenuItem", { Header = e[1], IsTitle = e.title == true,
            IsIndented = e.indented == true,
            IsEnabled = e.enabled ~= false }), IsEnabled = e.enabled ~= false })
    end
    return node("ls.ContextMenu", { IsOpen = false }, items)
end
local function cell(slot, entries)
    local menu = contextMenu(entries)
    -- No ToolTip here: Space falls back to the view model's description (the native tooltip
    -- path is covered by tests/tooltips.lua).
    local base = node("ls.LSEntityObject", { Name = "invCellBase", ContextMenu = menu })
    base.menu = menu
    return node("ListBoxItem", { DataContext = slot }, { node("Grid", {}, { base }) }), base
end
local slots, cells = {}, {}
local list = node("ListBox", { Name = "InventoryHolder", HasItems = true })
for i, it in ipairs({ potion, false, dagger }) do
    local slot = node("ls.VMInventorySlot", { Index = i - 1, Object = it or nil })
    slots[i] = slot
    local container, base = cell(slot, { { "Drink (Tav)" }, { "Send to", title = true }, { "Camp", indented = true },
        { "Learn Spell", enabled = false } })
    cells[i] = base
    list.children[#list.children + 1] = container
end

-- Equipment: LSButtons whose DataContext is the slot (SlotType, Item, IsEnabled).
local function equipment(slotType, it, enabled)
    local vm = node("ls.VMEquipmentSlot", { SlotType = slotType, Item = it, IsEnabled = enabled ~= false })
    local rootGrid = node("Grid", { Name = "root", ContextMenu = contextMenu({ { "Unequip" } }) })
    return node("ls.LSButton", { Name = "Equipment" .. slotType .. "Slot", DataContext = vm }, { rootGrid })
end
local light = equipment("Max", nil)
local helmet = equipment("Helmet", nil)
local mainHand = equipment("MeleeMainHand", sword)
local offHand = equipment("MeleeOffHand", shield, false)
local tabs = {}
for _, name in ipairs({ "InventoryToggleButton", "SpellbookToggleButton", "AlchemyToggleButton", "IllithidToggleButton" }) do
    tabs[name] = node("ls.LSRadioButton", { Name = name, IsChecked = name == "InventoryToggleButton",
        IsEnabled = name ~= "InventoryToggleButton" })
end
local close = node("ls.LSButton", { Name = "CloseButton" })
local lock = node("ls.LSToggleButton", { Name = "InventoryLockToggle", IsChecked = false })
-- The stats column (CharacterSheetTemplates_k CharSheetTabController): three TabItems, the
-- selected one's content drawn; rows are the elements with a tooltip, headings start sections.
local function tip() return node("ls.LSTooltip") end
local function tabItem(name, selected) return node("TabItem", { Name = name, IsSelected = selected },
    { node("Border", { ToolTip = tip() }, { node("Image") }) }) end
local summaryTab, skillsTab, detailsTab = tabItem("SummaryTab", true), tabItem("SkillsTab", false), tabItem("DetailsTab", false)
local summaryContent = {
    node("TextBlock", { Text = "Human", ToolTip = tip() }),
    node("StackPanel", { Name = "AbilityBlock", ToolTip = tip(),
        DataContext = node("ls.VMAbility", { HasSavingThrowProficiency = true, IsPrimary = true }) }, { text("STR"), text("17") }),
    node("StackPanel", { Name = "AbilityBlock", ToolTip = tip(), DataContext = node("ls.VMAbility", {}) }, { text("DEX"), text("12") }),
    text(tr("h3baf1fe2g7d16g4d77gbc35gc17a90fb27d6")),
    node("Border", { Name = "root", ToolTip = tip(), DataContext = node("ls.VMStatus", {}) }, { text("Blessed"), text("2") }),
    text(tr("h98a4ccfbg20f4g4294g9bf7g624c95711539")),
    node("Grid", { Name = "Object", ToolTip = tip(), DataContext = node("ls.VMResistance",
        { DamageType = "Fire", Full = "Resistant", NonMagical = "None", Magical = "None" }) }, { text("3") }),
    node("Grid", { Name = "Object", ToolTip = tip(), DataContext = node("ls.VMResistance",
        { DamageType = "Poison", Full = "None", NonMagical = "Immune", Magical = "Immune" }) }),
}
local skillsContent = {
    node("Border", { Name = "ProficiencyBonusLegend", ToolTip = tip() }, { text("Proficiency Bonus (+2)") }),
    node("Border", { Name = "SkillTitle", ToolTip = tip(), DataContext = node("ls.VMAbility", {}) }, { text("Strength"), text(" (+3)") }),
    node("Border", { Name = "GridRow", ToolTip = tip(), DataContext = node("ls.VMSkill", { IsProficient = true }) },
        { text("Athletics"), text("+5") }),
    node("Border", { Name = "GridRow", ToolTip = tip(), DataContext = node("ls.VMSkill", { IsProficient = true, IsExpert = true }) },
        { text("Stealth"), text("+7") }),
    node("Border", { Name = "GridRow", ToolTip = tip(), DataContext = node("ls.VMSkill", {}) }, { text("Arcana"), text("+0") }),
}
local tabContent = node("ContentPresenter", {}, summaryContent)
local infoPanel = node("Control", { Name = "CharacterInfoPanel" }, {
    node("TabControl", {}, { summaryTab, skillsTab, detailsTab, tabContent }) })
local sheet = node("Grid", { Name = "CharacterSheetPage" }, {
    infoPanel,
    node("Grid", { Name = "XPBar" }, { text("Level 3"), text("Experience") }),
    node("Control", { Name = "EquipmentHolder" }, { light, mainHand, helmet, offHand }),
    node("Grid", { Name = "InventoryColumn" }, { list,
        node("Control", {}, { text("12.5", "currentWeightText"), text("85", "maxWeightText") }) }) })
local popupList = node("ListBox", { Name = "PopOutInventoryHolder" })
local popupClose = node("ls.LSButton", { Name = "" })
local popup = node("ls.LSNineSliceImage", { Name = "EquipmentInvHolder", Visibility = "Collapsed" }, {
    node("DockPanel", {}, { popupClose, text("Melee Main Hand", "EquipmentFilterHeader") }), popupList })
local widget = node("ls.UIWidget", { Name = "CharacterPanel", ContextName = "Alchemy", DataContext = model }, {
    node("StackPanel", {}, { tabs.InventoryToggleButton, tabs.SpellbookToggleButton, tabs.AlchemyToggleButton,
        tabs.IllithidToggleButton }),
    node("StackPanel", { Name = "NameStack" }, { text("Tav") }),
    lock, close, sheet,
    node("Grid", { Name = "SpellBookPanel", Visibility = "Collapsed" }, {
        text("Prepared spells 1/2"),
        node("StackPanel", {}, { text("Level 1", "GroupName"),
            node("ls.LSButton", { Name = "Container", DataContext = node("ls.VMCharacterAction",
                { Name = "Bless", PrototypeID = "Bless", SpellSlotLevel = 1 }) }, { node("Image", { Name = "Checkmark" }) }),
            node("ls.LSButton", { Name = "Container", DataContext = node("ls.VMCharacterAction",
                { Name = "Command", PrototypeID = "Command", SpellSlotLevel = 1 }) }) }),
        node("ls.LSButton", { Name = "SlotButton", DataContext = node("ls.VMCharacterAction",
            { Name = "Bless", PrototypeID = "Bless", SpellSlotLevel = 1 }) }),
        -- The books (Tabs) and the reactions page (InterruptPanelTemplate), 2026-11-30.
        node("ListBox", { Name = "Tabs" }, {
            node("ListBoxItem", { IsSelected = true, DataContext = node("ls.VMSpellBook", { SpellBookType = "Class", Name = "Cleric" }) },
                { text("Cleric") }),
            node("ListBoxItem", { IsSelected = false, DataContext = node("ls.VMSpellBook", { SpellBookType = "TadPole" }) },
                { text("Tadpole") }) }),
        text("Level 2 counter"),
        node("ItemsControl", { Name = "InterruptList" }, {
            node("ls.LSToggleButton", { Name = "ToggleEnableButton", IsEnabled = true,
                DataContext = node("ls.VMInterrupt", { Name = "Shield", Id = "Shield", Enabled = true, Ask = false }) }),
            node("ls.LSToggleButton", { Name = "ToggleManagementButton", IsEnabled = true,
                DataContext = node("ls.VMInterrupt", { Name = "Shield", Id = "Shield", Enabled = true, Ask = false }) }) }) }),
    node("Grid", { Name = "AlchemyPanel", Visibility = "Collapsed" }, { node("Control", { Name = "AlchemyHolder" }, {
        node("Grid", { Name = "AlchemyRoot" }, {
            node("Grid", { Name = "RecipesList" }, {
                node("ls.LSToggleButton", { Name = "SortToggleButton", IsChecked = false }),
                node("ls.LSCheckBox", { Name = "AvailableRecipesButton", IsChecked = false }, { text("Filter by craftable") }),
                node("ScrollViewer", { Name = "RecipesScrollList" }, {
                    node("ContentPresenter", { Name = "PotionsList" }, {
                        node("ls.LSToggleButton", { Name = "ExpandToggle", IsChecked = true }, { text("Potions (1/2)", "GroupName") }),
                        node("ItemsControl", { Name = "RecipesList" }, {
                            node("ContentControl", { Name = "EntryRoot", DataContext = alchemyRecipe }, {
                                text("Potion of Healing", "Name"), node("Button") }),
                            node("ContentControl", { Name = "EntryRoot", DataContext = node("ls.VMRecipe", { CanBeCrafted = false, IsNew = true }) }, {
                                text("Potion of Speed", "Name"), node("Button") }) }) }),
                    node("ContentPresenter", { Name = "ElixirsList" }, {
                        node("ls.LSToggleButton", { Name = "ExpandToggle", IsChecked = false }, { text("Elixirs (0/1)", "GroupName") }) }) }) }),
            text("Potion of Healing", "ExtractResultName"),
            node("ls.LSButton", { Name = "CraftAllItemsButton" }, { text("Combine") }) }) }) }),
    node("Control", { Name = "PopoutFilters" }, { popup }) })
local hud = node("ls.UIWidget", { Name = "HotBar" }, { node("ls.LSButton", { Name = "EndTurn" }) })
canvas.children = { hud, widget }

function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not ((o.Type == "ls.LSButton" or o.Type == "ls.LSToggleButton") and name == "Content"),
        "unreadable native button Content avoided")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o)
    -- An open ContextMenu exposes its items; a closed one shows nothing.
    if o.Type == "ls.ContextMenu" and not o.props.IsOpen then return {} end
    return o.children
end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
local scrolled, opened, gameHandles = {}, {}, true
function Ext.Graph.ScrollItemIntoView(owner, it) scrolled[#scrolled + 1] = { owner = owner, item = it }; return true end
function Ext.Graph.FocusControl() return true end
-- Larian's ContextMenuFillBehavior handles the event and opens the cell's menu itself;
-- with gameHandles false the event only names the target, as Noesis would.
function Ext.Graph.OpenContextMenu(control)
    opened[#opened + 1] = control
    local menu = control.props.ContextMenu
    if gameHandles then
        if menu then menu.props.IsOpen = true end
        return true, nil
    end
    return false, menu and control or nil
end
local values = {}
function Ext.Graph.SetControlValue(o, name, value)
    values[#values + 1] = { object = o, name = name, value = value }
    o.props[name] = value
    return true
end
function Ext.Graph.ClickControl(o)
    clicked[#clicked + 1] = o
    for _, base in ipairs(cells) do if base.menu then base.menu.props.IsOpen = false end end
    return true
end
function Ext.Graph.Activate(o)
    if o.props.IsEnabled == false then return false end
    activated[#activated + 1] = o
    if o == helmet then
        popup.props.Visibility = "Visible"
        popupList.children = { node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = item("Leather Cap", { uuid = "cap" }) }) },
            { node("ls.LSButton", { Name = "" }) }) }
    end
    if o == popupClose then popup.props.Visibility = "Collapsed" end
    if o == lock then lock.props.IsChecked = not lock.props.IsChecked end
    return true
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys, ctrlKeys) published = { context = context, keys = keys, ctrlKeys = ctrlKeys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key, e.shift, e.ctrl end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; nav.tick() end
local function owns(value)
    for _, k in ipairs(published and published.keys or {}) do if k == value then return true end end
    return false
end
local function key(nav, value)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value }
    tick(nav)
end
local function last() return spoken[#spoken] or "" end

-- The grid's cells come a frame after the panel: until then the screen waits.
local generated = list.children
list.children = {}
check(not Host.snapshot(), "the panel waits for the inventory cells, so focus can start on the first item")
list.children = generated

local snapshot = assert(Host.snapshot())
local order = {}
for _, e in ipairs(snapshot.entries) do if e.stop == "equipment" then order[#order + 1] = e.key end end
check(table.concat(order, ",") == "slot/Helmet,slot/Max,slot/MeleeMainHand,slot/MeleeOffHand",
    "slots follow the panel's columns, not the tree's order")
check(entry(snapshot, "slot/Max").label == tr("haedaccc7gffa0g4a2fg99bcg6703ffbb8ad7") .. ": " .. tr(EMPTY),
    "the light source slot (SlotType Max) is named Light Source")
check(snapshot.key == "Inventory" and snapshot.title == "Tav", "the keyboard character panel is a graph screen titled by the character")
check(entry(snapshot, "tab/InventoryToggleButton").selected and not entry(snapshot, "tab/InventoryToggleButton").activate
    and entry(snapshot, "tab/SpellbookToggleButton").activate
    and entry(snapshot, "tab/InventoryToggleButton").label == tr(EQUIPMENT), "the page buttons are tabs under the game's names")
check(entry(snapshot, "summary/1").label == "Level 3", "the summary reads the rendered level")
check(entry(snapshot, "summary/2").label:find("1234", 1, true) and entry(snapshot, "summary/3").label == "Weight: 12.5 of 85",
    "party gold and the weight bar's rendered values are read")
check(not entry(snapshot, "summary/4"), "the character sheet column is not read as summary")
check(entry(snapshot, "slot/Helmet").label == tr("h58b71a66g5678g4147g937cg48c99e07c2d5") .. ": " .. tr(EMPTY)
    and not entry(snapshot, "slot/Helmet").secondary, "an empty slot is named by the game and says Empty")
check(entry(snapshot, "slot/MeleeMainHand").label:find("Longsword", 1, true) and entry(snapshot, "slot/MeleeMainHand").secondary,
    "a filled slot names its item and has a right click")
check(entry(snapshot, "slot/MeleeOffHand").enabled == false, "a disabled slot reads unavailable")
check(entry(snapshot, "item/potion").label == "Potion of Healing, quantity 3" and entry(snapshot, "item/potion").reason == "new",
    "an item reads its name, quantity and new flag")
check(entry(snapshot, "item/dagger").reason == "stolen" and not entry(snapshot, "item/2"), "empty cells are skipped")
check(entry(snapshot, "button/lock").role == "TickBox" and entry(snapshot, "button/lock").value == false,
    "the inventory lock is a checkbox")
check(snapshot.back == "button/close" and entry(snapshot, "button/close").label == tr(CLOSE), "Escape presses Close")
check(snapshot.initialKey == "item/potion", "focus starts on the first item")

-- The controller panel is not this screen.
widget.props.Name = "CharacterPanel_c"
check(not Host.snapshot(), "the controller panel is not adapted")
widget.props.Name = "CharacterPanel"

local page = Host.tooltip(snapshot.context, "item/potion")
local described = {}
for _, line in ipairs(page and page.lines or {}) do described[#described + 1] = line.text end
described = table.concat(described, " ")
check(described:find("Drink to regain", 1, true) and described:find("50", 1, true) and described:find("0.1", 1, true),
    "Space reads the item's description, value and weight")

local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(last():find("Potion of Healing", 1, true), "opening announces the first item")
check(owns("BACKSPACE"), "Backspace is owned on an item")
key(nav, "RETURN")
check(used[1] == potion, "Enter uses the item as a double click does")
tick(nav)
key(nav, "DOWN")
check(last():find("Dagger", 1, true) and scrolled[#scrolled].owner == list and scrolled[#scrolled].item == slots[3],
    "Down moves to the next item and scrolls it into view")
key(nav, "RETURN")
check(#used == 1 and last() == "unavailable", "an item the game refuses to use is not used")
tick(nav)

-- Backspace: the right click's ContextMenuOpening on the cell; the game opens its menu.
key(nav, "BACKSPACE")
check(opened[#opened] == cells[3] and cells[3].menu.props.IsOpen, "Backspace raises the right click on the item's cell")
tick(nav)
check(last():find("Dagger", 1, true) and last():find("Drink (Tav)", 1, true), "the open menu is announced with the item")
snapshot = assert(Host.snapshot())
check(snapshot.key == "InventoryMenu" and entry(snapshot, "menu/2").role == "Text"
    and entry(snapshot, "menu/4").enabled == false and snapshot.back == "menu/close",
    "the menu lists its titles, entries and their availability, and Close")
check(not owns("BACKSPACE"), "Backspace is not owned inside the menu")
key(nav, "DOWN"); key(nav, "DOWN")
check(last():find("Send to: Camp", 1, true), "an indented entry carries its title")
key(nav, "RETURN")
check(clicked[#clicked] == cells[3].menu.children[3], "Enter clicks the menu entry")
now = now + 2000
tick(nav); tick(nav)
check(Host.snapshot().key == "Inventory", "the inventory returns when the menu closes")

-- Without a handler, the menu Noesis names is opened at its target.
gameHandles = false
key(nav, "UP")
key(nav, "BACKSPACE")
check(cells[1].menu.props.IsOpen and cells[1].menu.props.PlacementTarget == cells[1],
    "an unhandled opening opens the target's own menu")
tick(nav)
check(last():find("Drink (Tav)", 1, true), "another menu opens on its first entry, not where the last one was left")
key(nav, "ESCAPE")
check(cells[1].menu.props.IsOpen == false, "Escape closes the menu")
now = now + 2000
tick(nav); tick(nav)
-- The same menu element opened again, as the game's one menu for world objects is, is a new
-- menu too: left on Close, it opens on its first entry again.
key(nav, "BACKSPACE")
tick(nav)
key(nav, "END")
key(nav, "ESCAPE")
now = now + 2000
tick(nav); tick(nav)
key(nav, "BACKSPACE")
tick(nav)
check(last():find("Drink (Tav)", 1, true), "the same menu opened again starts on its first entry: " .. last())
key(nav, "ESCAPE")
now = now + 2000
tick(nav); tick(nav)
gameHandles = true

-- Equipment: Enter shows the available equipment, a screen of its own until closed.
nav.stop()
nav = Nav.new(Host, K)
nav.start(); tick(nav)
key(nav, "TAB"); key(nav, "TAB")
check(last():find(tr("h091222a8ga54fg4ac6g862dg4b260b2c37f0"), 1, true) or last():find("Helmet", 1, true)
    or last():find(tr("h58b71a66g5678g4147g937cg48c99e07c2d5"), 1, true), "Tab reaches the equipment")
snapshot = assert(Host.snapshot())
local equipmentFocus
for _, e in ipairs(snapshot.entries) do if e.stop == "equipment" then equipmentFocus = equipmentFocus or e.key end end
check(equipmentFocus == "slot/Helmet", "the equipment stop starts on the first slot")
check(Host.perform(snapshot.context, "slot/Helmet", "activate"), "Enter on a slot presses it")
snapshot = assert(Host.snapshot())
check(snapshot.key == "InventoryAvailable" and snapshot.title == "Melee Main Hand"
    and entry(snapshot, "available/cap").label == "Leather Cap" and snapshot.back == "available/close",
    "the available equipment is listed under the popup's header; Escape closes it")
check(Host.perform(snapshot.context, "available/cap", "activate") and activated[#activated].Type == "ls.LSButton",
    "Enter on an available item presses its button")
check(Host.perform(snapshot.context, "available/close", "activate") and Host.snapshot().key == "Inventory",
    "Close returns to the inventory")

-- A worn item's right click opens the slot's menu (Unequip).
snapshot = assert(Host.snapshot())
check(Host.perform(snapshot.context, "slot/MeleeMainHand", "secondary"), "Backspace on a worn item raises its right click")
local slotMenu = mainHand.children[1].props.ContextMenu
check(slotMenu.props.IsOpen, "the slot's own menu opens")
snapshot = assert(Host.snapshot())
check(snapshot.key == "InventoryMenu" and snapshot.title == "Longsword" and entry(snapshot, "menu/1").label == "Unequip",
    "the slot's menu is the screen")
check(Host.perform(snapshot.context, "menu/close", "activate") and slotMenu.props.IsOpen == false, "Close shuts the menu")
now = now + 2000
check(Host.snapshot().key == "Inventory", "the inventory returns")

-- The Character Sheet page: the stats column, offered as the layer's own page after Inventory, so
-- the bag is not behind the stats (2026-12-13). The game stays on its inventory page.
snapshot = assert(Host.snapshot())
local tabOrder = {}
for _, row in ipairs(snapshot.entries) do if row.stop == "tabs" then tabOrder[#tabOrder + 1] = row.key end end
check(tabOrder[1] == "tab/InventoryToggleButton" and tabOrder[2] == "tab/CharacterSheet",
    "Character Sheet is the tab after Inventory: " .. table.concat(tabOrder, ","))
check(entry(snapshot, "tab/CharacterSheet").label == tr("hf76cbcb4g83ddg49d3gb01cgd00359f84713")
    and entry(snapshot, "tab/CharacterSheet").activate and not entry(snapshot, "tab/CharacterSheet").selected,
    "the sheet tab has the game's name and is not chosen while the bag is read")
local before = #activated
check(Host.perform(snapshot.context, "tab/CharacterSheet", "activate") and #activated == before,
    "choosing the sheet on the inventory page clicks nothing in the game")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "tab/CharacterSheet").selected and entry(snapshot, "tab/InventoryToggleButton").activate
    and not entry(snapshot, "tab/InventoryToggleButton").selected, "the sheet is the chosen tab, Inventory can be chosen again")
check(not entry(snapshot, "item/potion") and not entry(snapshot, "slot/Helmet") and not entry(snapshot, "button/lock"),
    "the sheet page reads no bag and no equipment")
check(not entry(snapshot, "summary/level") and snapshot.back == "button/close", "no stop of its own for the level, Escape still closes")
check(entry(snapshot, "sheettab/SummaryTab").selected and entry(snapshot, "sheettab/SkillsTab").activate
    and entry(snapshot, "sheettab/DetailsTab").label == tr("he8e3236cgbf7eg4975gb5d8g3f4e3c0663f5"),
    "the column's own tabs under the game's names, the drawn one selected")
local function sheetRow(label) for _, row in ipairs(snapshot.entries) do if row.key:find("^sheet/") and row.label == label then return row end end end
check(sheetRow("Level 3") and snapshot.initialKey == sheetRow("Level 3").key and sheetRow("Human")
    and sheetRow("Human").stop == sheetRow("Level 3").stop, "the Summary opens on the level, in the same stop as race and class")
check(sheetRow("STR, 17, proficient in saving throws, primary ability") and sheetRow("DEX, 12"),
    "an ability says its value and the marks drawn as icons")
local blessed, fire = sheetRow("Blessed, 2"), sheetRow("Fire, resistant")
check(blessed and snapshot.stopTitles[blessed.stop] == tr("h3baf1fe2g7d16g4d77gbc35gc17a90fb27d6"), "a condition sits under its heading")
check(fire and snapshot.stopTitles[fire.stop] == tr("h98a4ccfbg20f4g4294g9bf7g624c95711539") and sheetRow("Poison, immune"),
    "a resistance drawn as icons says its damage type and state, once")
check(not sheetRow(tr("h3baf1fe2g7d16g4d77gbc35gc17a90fb27d6")), "a heading is a stop's title, not a row")
check(Host.perform(snapshot.context, "sheettab/SkillsTab", "activate") and values[#values].object == skillsTab
    and values[#values].name == "IsSelected" and values[#values].value == true, "Enter selects the column's tab")
summaryTab.props.IsSelected = false
tabContent.children = skillsContent
snapshot = assert(Host.snapshot())
check(not sheetRow("Level 3"), "the level is the Summary's, not the skills'")
check(sheetRow("Athletics, +5, proficient") and sheetRow("Stealth, +7, expertise") and sheetRow("Arcana, +0")
    and sheetRow("Proficiency Bonus (+2)") and sheetRow("Strength,  (+3)"),
    "skills say proficiency or expertise, drawn as icons")
check(Host.perform(snapshot.context, "tab/InventoryToggleButton", "activate"), "Inventory can be chosen again")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "item/potion") and not entry(snapshot, "sheettab/SkillsTab"), "back on the bag")
Host.perform(snapshot.context, "tab/CharacterSheet", "activate")
check(Host.snapshot() and entry(Host.snapshot(), "sheettab/SkillsTab"), "the sheet again")
now = now + 5000
check(entry(assert(Host.snapshot()), "item/potion"), "a panel opened again starts on the bag")
summaryTab.props.IsSelected, skillsTab.props.IsSelected = true, false
tabContent.children = summaryContent

-- The spellbook page: each spell prepares or unprepares through its own button.
-- The player turned the page (a press: the host reads the screen whole after one).
sheet.props.Visibility = "Collapsed"
widget.children[6].props.Visibility = "Visible"
Host.inputSeen(now)
snapshot = assert(Host.snapshot())
check(not entry(snapshot, "page/unsupported") and not entry(snapshot, "item/potion"), "the spellbook page is adapted")
check(entry(snapshot, "spell/Bless").label == "Bless, level 1, prepared" and snapshot.stopTitles[entry(snapshot, "spell/Bless").stop] == "Level 1",
    "a prepared spell says so under its level's heading")
check(entry(snapshot, "spell/Command").label == "Command, level 1", "an unprepared spell has no mark")
check(entry(snapshot, "spell/Bless/prepared").label == "Bless, level 1, remove from prepared"
    and entry(snapshot, "spell/Bless/prepared").stop == "prepared", "the prepared list offers removal")
check(entry(snapshot, "spellbook/text").label == "Prepared spells 1/2", "the panel's counter is read")
local before = #activated
check(Host.perform(snapshot.context, "spell/Command", "activate") and #activated == before + 1,
    "Enter presses the spell's own button to prepare it")
local stopRuns, seenStops, lastStop = true, {}, nil
for _, row in ipairs(snapshot.entries) do
    if row.stop ~= lastStop then
        if seenStops[row.stop] then stopRuns = false end
        seenStops[row.stop], lastStop = true, row.stop
    end
end
check(stopRuns, "every stop of the spellbook is one run, so the graph builds")
local reactionsTab, clericTab
for _, row in ipairs(snapshot.entries) do
    if row.stop == "books" and row.label == "Reactions" then reactionsTab = row end
    if row.stop == "books" and row.label == "Cleric" then clericTab = row end
end
check(clericTab and clericTab.selected and reactionsTab and reactionsTab.activate and snapshot.stopTitles.books,
    "the spellbook's books are tabs; the tadpole one is the reactions page")
check(Host.perform(snapshot.context, reactionsTab.key, "activate") and values[#values].name == "IsSelected"
    and values[#values].value == true, "Enter selects a book as its click does")
local on, ask = entry(snapshot, "reaction/on/Shield"), entry(snapshot, "reaction/ask/Shield")
check(on and on.value == true and on.role == "TickBox" and on.stop == "reactions" and ask and ask.value == false
    and ask.label ~= on.label, "each reaction has two switches, on and ask first, with their states: "
    .. tostring(on and on.label) .. " / " .. tostring(ask and ask.label))
before = #activated
check(Host.perform(snapshot.context, "reaction/on/Shield", "activate") and #activated == before + 1,
    "Enter clicks the reaction's own switch")
-- Other pages offer only their tabs and Close.
widget.children[6].props.Visibility = "Collapsed"
widget.children[7].props.Visibility = "Visible"
snapshot = assert(Host.snapshot())
check(not entry(snapshot, "item/potion") and snapshot.back == "button/close", "the alchemy page keeps Close")
local function byLabel(label) for _, row in ipairs(snapshot.entries) do if row.label == label then return row end end end
local potions = byLabel("Potions (1/2)")
check(potions and potions.expandable and potions.expanded and potions.stop == "recipes", "an alchemy group is an open group")
local healing, speed = byLabel("Potion of Healing"), byLabel("Potion of Speed, new, missing ingredients")
check(healing and healing.parent == potions.key and healing.selected, "a recipe sits under its group, the chosen one selected")
local all = {}; for _, row in ipairs(snapshot.entries) do all[#all + 1] = row.label end
check(speed and not speed.selected, table.concat(all, " | ") .. " -- a recipe says it is new and lacks ingredients: " .. tostring(speed and speed.label))
local elixirs = byLabel("Elixirs (0/1)")
check(elixirs and elixirs.expandable and not elixirs.expanded, "a closed group")
local filter = byLabel("Filter by craftable")
check(filter and filter.role == "TickBox" and filter.value == false, "the filter is a checkbox with its state")
local combine = byLabel("Combine")
check(combine and combine.stop == "craft" and byLabel("Potion of Healing") and snapshot.stopTitles.craft,
    "the crafting side lists the result and its button")
before = #activated
check(Host.perform(snapshot.context, healing.key, "activate") and #activated == before + 1, "Enter on a recipe clicks its row")
before = #activated
local set = #values
check(Host.perform(snapshot.context, elixirs.key, "expand") and values[#values].name == "IsChecked" and values[#values].value == true,
    "Right opens a group through its toggle's IsChecked")
set = #values
check(Host.perform(snapshot.context, potions.key, "expand") and #values == set, "an open group is not touched by Right")
check(Host.perform(snapshot.context, potions.key, "activate") and values[#values].value == false, "Enter closes an open group")
nav.stop()
print("graph-inventory: " .. checks .. " checks passed")
