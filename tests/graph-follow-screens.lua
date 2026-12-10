-- Following the game on the remaining controller screens: the camp's supplies (MakeCamp_c), the
-- reward chooser (RewardPanel_c), trade (Trade_c), the
-- difficulty screens (NewGameSettings_c, NewGameSettingsInformationPopup_c) and the context
-- menu the pad opens on X (WorldContextMenu, or a focused cell's own). The trees use the names in
-- the game's XAML. On a followed screen the graph must never press, focus, scroll or take a key.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
LootGraph = assert(loadfile(root .. "/lua/a11y-graph-loot.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
NewGameGraph = assert(loadfile(root .. "/lua/a11y-graph-new-game.lua"))()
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
local now, published, queue, spoken, logs = 0, nil, {}, {}, {}
local keyboardMode, driven = false, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return handle end } }
Lang = { t = function(key, fallback) return fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true, WorldContextMenu = true } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.Parent(o) return o.parent end
-- An attached property as the grid stamps it on a cell (LSGrid.Row, LSGrid.Column).
function Ext.Graph.ReadAttached(o, owner, name)
    local value = o.props[owner.Type:match("[^.]+$") .. "." .. name]
    return value ~= nil, value
end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return keyboardMode end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl", "OpenContextMenu" }) do
    Ext.Graph[name] = function(o) driven[#driven + 1] = { name = name, object = o }; return true end
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log(s) logs[#logs + 1] = tostring(s) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
-- Each change the fixture makes between ticks stands for a press on the pad (Pad.lastPad), as in
-- the game; padStill holds the pad still, where a settled screen keeps its last read.
local padStill = false
local function tick() now = now + 100; if not padStill then Pad.lastPad = {} end; tickFn() end
local function last() return spoken[#spoken] and spoken[#spoken].text or "" end
local function has(s, word) return s ~= nil and s:find(word, 1, true) ~= nil end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function quiet() return published == nil and #driven == 0 end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local function item(name, extra)
    local props = { Name = name, EntityUUID = name:lower() }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
-- The pad's own HUD (an x:Name ending in _c) stands for the controller interface being up.
local hotbar = node("ls.UIWidget", { Name = "HotBar_c", ContextName = "HotBar" }, { prompt("unrelated", "Attack") })
local function fresh() spoken, driven = {}, {} end

-- MakeCamp_c: the keyboard's x:Name, told apart by MakeCampHolder.
local bread, apple = item("Bread", { Count = 3 }), item("Apple")
local breadCell = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = bread }) })
local appleCell = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = apple }) })
local emptyCell = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot") })
local campModel = node("ls.DCMakeCamp", { SelectedSuppliesAmount = 40,
    CurrentPlayer = node("ls.Player", { RequiredPartySupplies = 80 }),
    PartyCampSupplies = node("ls.VMInventory", { Slots = { breadCell.props.DataContext, appleCell.props.DataContext } }) })
local camp = node("ls.UIWidget", { Name = "MakeCamp", ContextName = "MakeCamp", DataContext = campModel }, {
    node("Grid", { Name = "root" }, { node("Grid", { Name = "PanelHolder" }, {
        text("Camp supplies"),
        node("Grid", { Name = "MakeCampHolder" }, {
            node("StackPanel", { Name = "SuppliesPart" }, {
                node("ListBox", { Name = "SuppliesView" }, { node("ls.LSGrid", { Name = "ContainerGrid" },
                    { breadCell, appleCell, emptyCell }) }) }),
            prompt("StartRestBtn", "Partial rest", "UITakeAll") }),
        node("ls.AlignableWrapPanel", { Name = "ButtonHints" }, {
            prompt(nil, "Select", "UIAccept"), prompt(nil, "Auto-select", "ContextMenu"),
            prompt("CancelButton", "Cancel", "UICancel") }) }) }) })
camp.props.FocusedElement = breadCell
canvas.children = { hotbar, camp }
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "MakeCamp" and snapshot.focusKey == "supply/bread",
    "the controller camp is followed on the focused supply, by the keyboard's camp reader")
check(snapshot.title == "Long rest. Supplies chosen: 40 of 80, not enough for a long rest",
    "its title is the rest, the total and what it buys: " .. snapshot.title)
check(snapshot.stopTitles.supplies:find("Supplies chosen: 40 of 80", 1, true) and not entry(snapshot, "supplies"),
    "the total heads the supplies, and is no row the game's cursor cannot reach")
check(entry(snapshot, "button/CancelButton").value == "B" and entry(snapshot, "button/StartRestBtn").value == "Y"
    and entry(snapshot, "button/ContextMenu").value == "X", "the prompts are listed with their pad buttons")
fresh(); Nav.start(); tick()
check(has(last(), "Supplies chosen: 40 of 80") and has(last(), "Bread, quantity 3") and has(last(), "1 of 3"),
    "opening says the total and the supply under the cursor: " .. last())
camp.props.FocusedElement = appleCell
tick()
check(has(last(), "Apple") and has(last(), "2 of 3") and not has(last(), "Supplies chosen"), "moving says the next supply only")
appleCell.props.IsSelected, campModel.props.SelectedSuppliesAmount = true, 80
tick()
check(has(last(), "Supplies chosen: 80 of 80, enough for a long rest") and has(last(), "Apple") and has(last(), "selected"),
    "a pick that changes the total says it with the supply: " .. last())
check(quiet(), "the camp takes no key and drives nothing")
Nav.stop()
local keyboardCamp = node("ls.UIWidget", { Name = "MakeCamp", ContextName = "MakeCamp", DataContext = campModel },
    { node("ListBox", { Name = "SuppliesView" }) })
canvas.children = { hotbar, keyboardCamp }
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard camp stays with the gamepad reader")

-- RewardPanel_c: what the quest gives, what to choose, and the choice.
local ring, sword, shield = item("Ring"), item("Sword"), item("Shield")
local rewardModel = node("ls.DCRewardPanel", { QuestName = "Save the Refugees", QuestDescription = "The grove is safe.",
    SelectedItems = {}, MaxSelectedItems = 1 })
local function rewardCell(it, slotProps)
    local slot = node("ls.VMInventorySlot", { Object = it })
    local container = node("Grid", { Name = "Container", DataContext = slotProps and slot or it })
    return node("ListBoxItem", { DataContext = slot }, { container }), container
end
local ringCell, ringContainer = rewardCell(ring)
local swordCell, swordContainer = rewardCell(sword, true)
local shieldCell = rewardCell(shield, true)
rewardModel.props.MandatoryItems = node("ls.VMInventory", { Slots = { ringCell.props.DataContext } })
rewardModel.props.OptionalItems = { swordCell.props.DataContext, shieldCell.props.DataContext }
local rewardPad = node("ls.UIWidget", { Name = "RewardPanel_c", ContextName = "RewardPanel", DataContext = rewardModel }, {
    node("Grid", { Name = "root" }, {
        node("StackPanel", { Name = "QuestInfo" }, { text("Rewards", "Title"), text("Save the Refugees", "QuestName"),
            text("The grove is safe.", "Description") }),
        node("StackPanel", { Name = "FixedSection" }, { text("You receive", "YouReceive"),
            node("ItemsControl", { Name = "MandatoryTreasure" }, { ringCell }) }),
        node("StackPanel", { Name = "OptionalSection" }, { text("Choose 0 of 1", "Choose"),
            node("ListBox", { Name = "OptionalTreasure" }, { swordCell, shieldCell }) }),
        text("Shadowheart", "CharacterName"),
        node("Grid", { Name = "AcceptContainer" }, { prompt("AcceptSelectionButton", "Accept", "UIEndTurn") }),
        node("StackPanel", { Name = "ButtonHints" }, { prompt("SelectItemButton", "Select", "UIAccept") }) }) })
rewardPad.props.FocusedElement = ringContainer
canvas.children = { hotbar, rewardPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "RewardPanel" and snapshot.focusKey == "given/ring",
    "the controller rewards are followed on the focused item, by the keyboard's reward reader")
check(snapshot.title == "Save the Refugees. The grove is safe.", "the title is the quest: " .. snapshot.title)
check(snapshot.stopTitles.given == "You receive, For Shadowheart", "the items given are headed with who receives them")
check(snapshot.stopTitles.choose == "Choose 0 of 1" and entry(snapshot, "button/AcceptSelectionButton").value == "Y",
    "the choice is its own group and Accept is the game's Y")
check(not entry(snapshot, "choose/sword").activate and not entry(snapshot, "accept"), "choosing and accepting are the game's")
fresh(); Nav.start(); tick()
check(has(last(), "Save the Refugees") and has(last(), "Ring"), "opening says the quest and the item under the cursor")
rewardPad.props.FocusedElement = swordContainer
tick()
check(has(last(), "Choose 0 of 1") and has(last(), "Sword") and has(last(), "1 of 2"), "moving to the choice says its group: " .. last())
rewardModel.props.SelectedItems = { sword }
tick()
check(last() == "selected", "choosing the item is said as its state")
check(quiet(), "the rewards take no key and drive nothing")
Nav.stop()

-- Trade_c: read by the keyboard's trade reader, following the game. Both sides, each item's price,
-- and the gold heading the screen and each side's group. As in Trade_c.xaml, the party's bags are
-- Expanders whose items the model keeps in TradeInventories, not Inventory.Slots: the cells the
-- page shows are the rows (2026-12-07: a party listed from the model came out empty).
local potion, dagger = item("Potion", { TradePrice = 25 }), item("Dagger", { TradePrice = 5 })
local function stock(items)
    local out = {}
    for i, it in ipairs(items) do out[i] = node("ls.VMInventorySlot", { Index = i - 1, Object = it }) end
    return node("ls.VMInventory", { Slots = out })
end
local tradeModel = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 100, TraderInventoryGold = 500, CharacterOfferGold = 0,
    TraderOfferGold = 0, Trader = node("ls.Character", { Name = "Arron" }), TraderInventory = stock({ potion }),
    PartyCharacterInventories = { node("ls.VMPartyInventory", { OwnerObject = node("ls.Character", { Name = "Tav" }),
        TradeInventories = { stock({ dagger }) } }) } })
-- Each cell carries the place the grid stamps on it, counted from 0 as the game's own template
-- reads it; the grid draws its focused cell on top, so its children are not in reading order.
local function cell(props, row, column)
    props.Name, props["LSGrid.Row"], props["LSGrid.Column"] = "SlotRoot", row, column
    return node("Grid", props)
end
local potionSlot = cell({ DataContext = potion }, 0, 0)
local daggerSlot = cell({ DataContext = dagger }, 0, 0)
local emptySlot = cell({}, 0, 1)
local nextRowSlot = cell({}, 1, 0)
local bagHeader = node("ls.LSToggleButton", { Name = "ExpanderButton", IsChecked = true, Tag = "InventoryExpanderGroup" }, {
    node("ls.LSNineSliceImage", { Name = "GridHeader" }, {
        text("Tav", "CharacterName"),
        node("Control", { Name = "WeightDisplayControl" }, { text("92.9"), text("/"), text("120") }) }) })
local bag = node("Expander", { Name = "SingleInventoryRoot", IsExpanded = true,
    DataContext = tradeModel.props.PartyCharacterInventories[1] }, {
    node("DockPanel", { Name = "DockRoot" }, { bagHeader,
        node("ItemsControl", { Name = "TradeInventoryItemsControl" }, { node("ls.LSGrid", { Name = "InvGrid", Columns = 2 }, { nextRowSlot, daggerSlot, emptySlot }) }) }) })
local trade = node("ls.UIWidget", { Name = "Trade_c", ContextName = "Trade", DataContext = tradeModel }, {
    node("Grid", { Name = "TradingModeCarousel" }, { node("ls.LSListBox", { Name = "TradingModeCarouselList" }, {
        node("ls.LSListBoxItem", { Name = "TradeTab", Content = "Trade", IsSelected = true }),
        node("ls.LSListBoxItem", { Name = "BarterTab", Content = "Barter" }) }) }),
    node("Grid", { Name = "TradeMainPanel" }, {
        node("ItemsControl", { Name = "PanelsContainer" }, { bag }),
        node("ItemsControl", { Name = "TraderInventoryContainer" }, { node("ls.LSGrid", { Name = "InvGrid", Columns = 7 }, { potionSlot }) }) }),
    node("ls.AlignableWrapPanel", { Name = "GlobalButtonPromptsHolder" }, {
        prompt("ActionButton", "Buy", "UIAccept"),
        prompt("BalanceOfferHolder", "Balance offer", nil),
        prompt("CloseWidgetButton", "Close", "UICancel") }) })
trade.props.FocusedElement = potionSlot
-- The page opens a moment before its grids are filled: it is not read until they are.
local filled = trade.children[2].children
trade.children[2].children = {}
canvas.children = { hotbar, trade }
check(Host.snapshot() == nil, "a trade page whose grids are not built yet is not read")
trade.children[2].children = filled
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Trade" and snapshot.focusKey == "trader/potion", "trade is followed on the focused ware")
check(snapshot.title == "Trade mode. Party gold: 100. Trader's gold: 500", "its title is the mode and the gold: " .. snapshot.title)
check(entry(snapshot, "trader/potion").label == "Potion, 25 gold" and snapshot.stopTitles.trader == "Arron, Trader's gold: 500",
    "a ware says its price, under the trader's name and gold")
check(snapshot.stopTitles["party/1"] == "Tav" and not entry(snapshot, "mode"),
    "each bag is headed by its owner; nothing the game's cursor cannot reach is a row")
check(entry(snapshot, "button/BalanceOfferHolder").value == "hold X" and entry(snapshot, "button/ActionButton").value == "A",
    "balancing is held X, buying is A")
check(entry(snapshot, "party/1/header").label == "Tav, Weight: 92.9 of 120, Party gold: 100" and entry(snapshot, "party/1/header").expanded == true,
    "a bag's header says its owner and weight once, and that it is open: " .. entry(snapshot, "party/1/header").label)
local emptyRow
for _, row in ipairs(snapshot.entries) do if row.label == "Empty" and row.stop == "party/1" then emptyRow = row break end end
check(emptyRow and emptyRow.parent == "party/1/header",
    "an empty cell is a row of the bag it sits in")
check(not entry(snapshot, "button/ExpanderButton"), "the bag's header is not a prompt")
fresh(); Nav.start(); tick()
check(has(last(), "Party gold: 100") and has(last(), "Potion, 25 gold"), "opening says the gold and the ware: " .. last())
check(not has(last(), "row"), "a grid of one row says no row or column: " .. last())
trade.props.FocusedElement = daggerSlot
tick()
check(has(last(), "Tav, Weight: 92.9 of 120, Party gold: 100") and has(last(), "Dagger, 5 gold") and not has(last(), "Tav. Tav"),
    "moving into a bag says its header once, then the cell: " .. last())
-- The A prompt follows the cell under the cursor (buy, sell, use, or off on an empty cell): the
-- screen is the same, so a move says the cell alone, never the gold again (heard 2026-12-07).
local actionPrompt = trade.children[3].children[1]
actionPrompt.props.Tag, actionPrompt.props.IsEnabled = "Sell", false
trade.props.FocusedElement = emptySlot
tick()
check(has(last(), "Empty") and not has(last(), "Dagger"), "the cursor on an empty cell says so: " .. last())
check(not has(last(), "Party gold") and has(last(), "row 1, column 2") and not has(last(), "of 3"),
    "a move inside the bag says the cell, its row and column and its place, not the gold: " .. last())
trade.props.FocusedElement = nextRowSlot
tick()
check(has(last(), "row 2, column 1") and not has(last(), "of 3"), "the cell after a row's last one starts the next row: " .. last())
actionPrompt.props.Tag, actionPrompt.props.IsEnabled = "Buy", nil
trade.props.FocusedElement = bagHeader
tick()
check(has(last(), "Weight: 92.9 of 120, Party gold: 100") and not has(last(), "/"), "the cursor on the bag's header says it whole, with the gold: " .. last())
trade.props.FocusedElement = daggerSlot
tick()
local heard = #spoken
tradeModel.props.TradePartyGold, tradeModel.props.TraderInventoryGold = 105, 495
tick()
check(#spoken == heard, "a sale does not say the screen's title again: " .. last())
check(has(entry(assert(Host.snapshot()), "party/1/header").label, "Party gold: 105"), "the bag's header carries the new gold")
-- After a barter the game parks its cursor on one of its empty navigation anchors, and the d-pad
-- may not leave them (heard 2026-12-07): a press there repeats nothing, as at an edge.
local anchor = node("Border", { Name = "WidgetNavigationPrimaryFakeElement" })
trade.children[#trade.children + 1] = anchor
local padSerial = 0
function Host.padNavPress() return padSerial, "DPadRight" end
trade.props.FocusedElement = anchor; tick()
heard = #spoken
padSerial = padSerial + 1; tick(); tick()
check(#spoken == heard, "a press onto the game's empty anchor says nothing, not the last cell: " .. last())
-- The game steps between its two anchors on each press; each is recorded once, as having no text.
local twin = node("Border", { Name = "WidgetNavigationSecondaryFakeElement" })
trade.children[#trade.children + 1] = twin
local gaps, quietTrace = {}, Host.trace
Ext.IO, Ext.Json = { LoadFile = function() end, SaveFile = function() end }, { Parse = function() end, Stringify = function() return "" end }
function Host.trace(s) if tostring(s):find("^gap: unlisted focus") then gaps[#gaps + 1] = s end end
for _, at in ipairs({ twin, anchor, twin, anchor }) do trade.props.FocusedElement = at; padSerial = padSerial + 1; tick() end
Host.trace, Ext.IO, Ext.Json = quietTrace, nil, nil
check(#gaps == 1 and has(gaps[1], "SecondaryFakeElement") and has(gaps[1], "(no text)"),
    "the anchors are recorded once each, as having no text: " .. table.concat(gaps, " | "))
table.remove(trade.children)
heard = #spoken
padSerial = padSerial + 1
trade.props.FocusedElement = daggerSlot; tick(); tick(); tick()
check(has(last(), "Dagger") and #spoken == heard + 1, "the cursor's landing back on its cell is said once: " .. last())
Host.padNavPress = nil
table.remove(trade.children)
check(quiet(), "trade takes no key and drives nothing")
Nav.stop()

-- NewGameSettings_c: the keyboard's x:Name DMSettings, told apart by StartGameButton.
local balanced = node("ls.VMPreset", { Title = "Balanced", Description = "The intended experience." })
local tactician = node("ls.VMPreset", { Title = "Tactician", Description = "A real challenge." })
local presetList = node("ListBox", { Name = "PresetList", SelectedIndex = 0 }, {
    node("ListBoxItem", { DataContext = balanced }, { node("Grid", { Name = "base" }, { text("Balanced", "Title") }) }),
    node("ListBoxItem", { DataContext = tactician }, { node("Grid", { Name = "base" }, { text("Tactician", "Title") }) }) })
local dmModel = node("ls.DCDMSettings", { IsInCustomMode = false, Presets = { balanced, tactician } })
local dm = node("ls.UIWidget", { Name = "DMSettings", ContextName = "DMSettings", DataContext = dmModel }, {
    text("Difficulty", "TitleText"), presetList,
    node("StackPanel", { Name = "ButtonPrompts" }, {
        prompt("CancelButton", "Back", "UICancel", { CommandParameter = "CloseWidget" }),
        prompt("StartGameButton", "Start", "UIAccept"),
        prompt("RestoreToDefaultButton", "Reset to default", nil, { Visibility = "Collapsed" }) }) })
canvas.children = { dm }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.focusKey == "preset" and entry(snapshot, "preset").value == "Balanced"
    and entry(snapshot, "preset").reason == "The intended experience." and not entry(snapshot, "preset").nativeAdjust,
    "the controller difficulty is followed on the preset, with what it means")
check(entry(snapshot, "button/StartGameButton").value == "A" and not entry(snapshot, "button/StartGameButton").activate,
    "starting is the game's A")
fresh(); Nav.start(); tick()
check(has(last(), "Balanced") and has(last(), "The intended experience."), "opening says the preset")
presetList.props.SelectedIndex = 1
tick()
check(last() == "Tactician, A real challenge.", "the game's next preset is said with its description: " .. last())
-- Custom settings: rows are Grid Containers; the control stays disabled until the game focuses it.
local permadeath = node("ls.OptionRow", { ListItemType = "TickBox", Text = "Permadeath", Value = false, Enabled = true })
local tick_ = node("ls.LSTickBox", { Name = "tickBox", IsEnabled = false })
local row = node("Grid", { Name = "Container", DataContext = permadeath }, { text("Permadeath", "label"), tick_ })
dmModel.props.IsInCustomMode, dmModel.props.CustomSettings = true, { permadeath }
dm.children[#dm.children + 1] = node("ItemsControl", { Name = "Options" }, { node("ContentPresenter", {}, { row }) })
dm.props.FocusedElement = row
tick()
snapshot = assert(Host.snapshot())
local key = "option/TickBox/Permadeath"
check(snapshot.focusKey == key and entry(snapshot, key).enabled and not entry(snapshot, key).activate,
    "a custom row follows the game's focus and is changeable by the model, not the idle control")
check(has(last(), "Permadeath"), "entering custom settings says the focused row: " .. last())
permadeath.props.Value = true
tick()
check(last() == "on", "the game changing the row is said as its value")
check(quiet(), "the difficulty takes no key and drives nothing")
Nav.stop()
local moreInfo = node("ls.UIWidget", { Name = "DMSettingsMoreInfo" }, {
    text("Honour mode"), text("One save, no reloads."),
    prompt("CancelButton", "Close", "UICancel", { CommandParameter = "CloseWidget" }) })
canvas.children = { dm, moreInfo }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.title == "Honour mode. One save, no reloads.. Close, B",
    "the more-information popup is read whole with its prompt: " .. tostring(snapshot.title))

-- The world object menu: WorldContextEntity's ContextMenu, followed while it is open.
local function menuItem(label, extra)
    local props = { Header = node("ls.ContextMenuEntry", { Header = label }) }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.MenuItem", props)
end
local open_, pick, examine = menuItem("Open"), menuItem("Pick up"), menuItem("Examine")
local menu = node("ls.ContextMenu", { IsOpen = false }, { open_, pick, examine })
local world = node("ls.UIWidget", { Name = "WorldContextMenu" }, {
    node("ls.LSEntityObject", { Name = "WorldContextEntity", ContextMenu = menu }) })
canvas.children = { hotbar, world }
none, reason = Host.snapshot()
check(none == nil and reason ~= nil, "a closed world menu is no screen")
menu.props.IsOpen, menu.props.FocusElement = true, pick
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "ContextMenu" and snapshot.focusKey == "menu/2"
    and snapshot.focusSource == "WorldContextEntity/FocusElement", "the open world menu is followed on the game's row")
check(snapshot.title == "Actions, 3" and entry(snapshot, "button/UICancel").value == "B", "it says how many, and B closes")
fresh(); Nav.start(); tick()
check(has(last(), "Actions, 3") and has(last(), "Pick up") and has(last(), "2 of 3"), "opening says the menu and the row: " .. last())
check(has(table.concat(logs, "|"), "context menu open on WorldContextEntity"), "which element carried the menu is logged")
menu.props.FocusElement = examine
tick()
check(has(last(), "Examine") and has(last(), "3 of 3"), "the game's next row is said")
menu.props.IsOpen = false
tick()
check(quiet(), "the menu took no key and drove nothing")
Nav.stop()
-- On the keyboard (Shift+I) the game gives the world menu no keys (heard 2026-12-04): the graph
-- drives it as it drives Backspace's menu, Enter clicking the row and Escape closing it.
keyboardMode = true
canvas.children = { world }
menu.props.IsOpen, menu.props.FocusElement = true, nil
snapshot = assert(Host.snapshot())
check(not snapshot.follow and snapshot.key == "InventoryMenu" and snapshot.title == "Actions, 3"
    and snapshot.back == "menu/close", "the world menu is a keyboard screen on the keyboard: " .. tostring(snapshot.key))
fresh()
check(Host.perform(snapshot.context, "menu/3", "activate") and driven[#driven].name == "ClickControl"
    and driven[#driven].object == examine, "Enter on a row with no command clicks it")
-- The game's generated rows carry ContextActionPressed with their ActionId: the fork runs it
-- with the row's own boxed parameter (a parameter read into Lua came back unboxed and refused).
function Ext.Graph.RunCommand(o) driven[#driven + 1] = { name = "RunCommand", object = o }; return true end
examine.props.Command = node("ls.Command")
check(Host.perform(snapshot.context, "menu/3", "activate") and driven[#driven].name == "RunCommand"
    and driven[#driven].object == examine, "Enter on a row with a command runs it natively")
examine.props.Command, Ext.Graph.RunCommand = nil, nil
check(Host.perform(snapshot.context, "menu/close", "activate") and driven[#driven].name == "SetControlValue"
    and driven[#driven].object == menu, "Escape closes the menu")
-- The game's one world menu, closed by the game and opened again, is a new menu: it opens on its
-- first entry, not where the last was left (2026-12-10: the next Shift+I opened on Close).
local opened = assert(Host.snapshot()).context
check(assert(Host.snapshot()).context == opened, "a world menu still open stays the same menu")
menu.props.IsOpen = false
check(Host.snapshot() == nil, "the game closing the world menu leaves no screen")
menu.props.IsOpen = true
check(assert(Host.snapshot()).context ~= opened, "opened again after the game closed it, it is a new menu")
keyboardMode = false
-- A menu the pad opens on a focused cell of a followed screen is read over that screen.
local cellMenu = node("ls.ContextMenu", { IsOpen = true, FocusElement = nil }, { menuItem("Use", { IsHighlighted = true }),
    menuItem("Drop") })
local cellRoot = node("Grid", { Name = "CellRoot", ContextMenu = cellMenu })
local container = node("ls.UIWidget", { Name = "Container_c", ContextName = "ContainerInventory",
    DataContext = node("ls.DCContainerInventory", { CurrentPlayer = node("ls.Player") }) }, {
    node("ListBox", { Name = "ContainerListBox" }, { node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = bread }) },
        { cellRoot }) }) })
container.props.FocusedElement = cellRoot
canvas.children = { hotbar, container }
snapshot = assert(Host.snapshot())
check(snapshot.key == "ContextMenu" and snapshot.focusKey == "menu/1" and snapshot.focusSource == "FocusedElement/IsHighlighted",
    "a cell's own menu is followed over its screen")
cellMenu.props.IsOpen = false
snapshot = assert(Host.snapshot())
check(snapshot.key == "Loot", "closed, the screen is read again")
print("graph-follow-screens: " .. checks .. " checks passed")
