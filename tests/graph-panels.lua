-- Keyboard panels added 2026-11-28 from the game's XAML (Game.pak): the reaction prompt and
-- the panels after it. Fixtures follow the authored names; nothing here ran in the game.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
ReactionGraph = assert(loadfile(root .. "/lua/a11y-graph-reaction.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function textBlock(s, name) return node("TextBlock", { Text = s, Name = name }) end
local clicks = {}
local function button(name, label, extra, kind)
    local props = extra or {}; props.Name = name
    return node(kind or "ls.LSButton", props, label and { textBlock(label) } or {})
end
local loca = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(h) return loca[h] or h end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true, Overlay = true } }
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name) return o.props[name] ~= nil, o.props[name] end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.Activate(control)
    assert(control.props.IsEnabled ~= false, "disabled control must not run")
    clicks[#clicks + 1] = control.props.Name
    if control.click then control.click() end
    return true
end
function Ext.Graph.SetControlValue(control, property, value)
    control.props[property] = value
    if control.onSet then control.onSet(property, value) end
    return true
end
function Host.time() return 0 end
function Host.speak() end
function Host.log() end
function Host.trace() end
function Host.translate(key, fallback) return fallback or key end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function labels(s)
    local out = {}
    for _, row in ipairs(s.entries) do out[#out + 1] = row.label end
    return table.concat(out, "|")
end

-- Reaction prompt (ReactionDecisionPopup.xaml) ------------------------------------------
loca.hb49a2b0ag17d5g4171g9060gffc9684f2189 = "Choose a reaction."
local shadowheart = node("ls.Character", { Name = "Shadowheart" })
local shieldDc = node("ls.VMInterruptDecision", { Id = "Shield", Name = "Shield", Enabled = true })
local rebukeDc = node("ls.VMInterruptDecision", { Id = "Rebuke", Name = "Hellish Rebuke", Enabled = false })
local shield = button("ReactButton", nil, { DataContext = shieldDc, IsChecked = false }, "ToggleButton")
shield.children = { textBlock("Shield", "Name"), textBlock("1st level slot") }
local rebuke = button("ReactButton", nil, { DataContext = rebukeDc, IsEnabled = false }, "ToggleButton")
rebuke.children = { textBlock("Hellish Rebuke", "Name"), textBlock("Spell not prepared.", "AvailableMsg") }
local person = node("StackPanel", { Name = "InterruptorRoot", DataContext = node("VM", { Character = shadowheart }) },
    { shield, rebuke })
local event = node("Grid", { Name = "InterruptEventRoot" }, {
    node("StackPanel", {}, { textBlock("Imp attacks Shadowheart: 14 to hit."), textBlock("Choose a reaction.", "ReactCTA") }),
    node("ScrollViewer", {}, { person }) })
local accept = button("AcceptReactButton", "Confirm")
local decline = button("DoNotReactButton", "Do not react")
local popup = node("Border", { Name = "InterruptPopup" }, { event, accept, decline })
local reaction = node("ls.UIWidget", { Name = "ReactionDecisionPopup", ContextName = "ReactionDecision" }, { popup })
local hotbar = node("ls.UIWidget", { Name = "HotBar", ContextName = "HotBar" })
popup.props.Visibility = "Collapsed"
canvas.children = { hotbar, reaction }
check(Host.snapshot() == nil, "a hidden reaction prompt claims nothing")
popup.props.Visibility = "Visible"
local s = assert(Host.snapshot())
check(s.key == "Reaction" and s.modal and s.title == "Choose a reaction.", "the prompt is a modal screen titled by the game")
check(labels(s):find("Imp attacks Shadowheart: 14 to hit.", 1, true) == 1, "the event's own sentence comes first")
local shieldKey, rebukeKey = "react/1/1/Shield", "react/1/1/Rebuke"
check(entry(s, shieldKey).label == "Shadowheart: Shield" and entry(s, shieldKey).value == "1st level slot",
    "a reaction names who reacts, with what, and its cost")
check(s.initialKey == shieldKey, "the cursor starts on the first usable reaction")
-- The slot level the option draws as a roman numeral, twice, is no name (2026-12-09).
shield.children = { textBlock("II"), textBlock("Shield", "Name"), textBlock("II") }
s = assert(Host.snapshot())
check(entry(s, shieldKey).label == "Shadowheart: Shield" and entry(s, shieldKey).value == "level 2 spell",
    "the slot level is said once, after the name: " .. tostring(entry(s, shieldKey).value))
shield.children = { textBlock("Shield", "Name"), textBlock("1st level slot") }
s = assert(Host.snapshot())
check(not entry(s, rebukeKey).enabled and entry(s, rebukeKey).value == "Spell not prepared.",
    "an unusable reaction says why")
shield.click = function() shield.props.IsChecked = true end
check(Host.perform(s.context, shieldKey, "activate") and shield.props.IsChecked, "Enter chooses through the game's toggle")
s = assert(Host.snapshot())
check(entry(s, shieldKey).selected, "the chosen reaction reads as chosen")
check(not Host.perform(s.context, rebukeKey, "activate"), "an unusable reaction is not pressed")
check(entry(s, "button/AcceptReactButton").label == "Confirm" and entry(s, "button/DoNotReactButton").label == "Do not react",
    "confirm and decline are the game's buttons")
check(Host.perform(s.context, "button/DoNotReactButton", "activate") and clicks[#clicks] == "DoNotReactButton",
    "declining presses the game's own button")
popup.props.Visibility = "Collapsed"
canvas.children = {}

-- Model commands as the SE Noesis binding exposes them (ActionCommand holder).
local executed = {}
local function command(name, refuse)
    local cmd = node("ls.DelegateCommand")
    function cmd:CanExecute() return not refuse end
    function cmd:Execute(parameter) executed[#executed + 1] = { name = name, parameter = parameter } end
    return node("ls.VMCommand", { ActionCommand = cmd })
end
local function last() return executed[#executed] or {} end

-- Trade (Trade.xaml) -------------------------------------------------------------------
local function item(name, extra)
    local props = { Name = name, Count = 1 }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
local function slots(items)
    local out = {}
    for i, it in ipairs(items) do out[i] = node("ls.VMInventorySlot", { Index = i - 1, Object = it }) end
    return node("ls.VMInventory", { Slots = out })
end
local sword = item("Longsword", { EntityUUID = "sw", Gold = 30 })
local potions = item("Potion of Healing", { EntityUUID = "po", Count = 2, Gold = 50 })
local bag = item("Pouch", { EntityUUID = "bag", Inventories = { node("Inv") } })
local tradeModel = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 120, TraderInventoryGold = 900,
    PriceModifierPercentage = 110, TraderInventory = slots({ sword }),
    PartyCharacterInventories = { node("ls.VMCharacter", { Name = "Tav", Inventory = slots({ potions, bag }) }) },
    CharacterOffer = slots({}), TraderOffer = slots({}),
    TradeItemCommand = command("TradeItemCommand"), MoveTradeItem = command("MoveTradeItem"),
    UseGameObject = command("UseGameObject") })
local toggle = button("TradeBarterToggleBtn", nil, {}, "ls.LSToggleButton")
toggle.children = { textBlock("Trade"), textBlock("Barter") }
local closeTrade = button("TradeCloseBtn", nil, {})
loca.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
local finishBarter = button("BarterBtn", "Barter", { Visibility = "Collapsed" })
local tradeWidget = node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = tradeModel },
    { toggle, closeTrade, finishBarter, button("WaresButton", "Sell wares") })
canvas.children = { hotbar, tradeWidget }
s = assert(Host.snapshot())
check(s.key == "Trade" and s.initialKey == "trader/sw", "trade opens on the trader's goods")
check(entry(s, "trader/sw").label == "Longsword, 30 gold", "a trader's item says its price")
check(entry(s, "gold/party").label == "Party gold: 120" and entry(s, "prices").label == "Prices: 110%",
    "gold and the price modifier are read from the model")
check(entry(s, "party/1/po").label == "Potion of Healing, quantity 2, 50 gold" and s.stopTitles["party/1"] == "Tav",
    "each party member's goods are their own stop")
check(Host.perform(s.context, "trader/sw", "activate") and last().name == "TradeItemCommand" and last().parameter == sword,
    "in trade mode Enter buys or sells as the double click does")
check(Host.perform(s.context, "party/1/bag", "activate") and last().name == "UseGameObject", "a bag opens instead of selling")
check(entry(s, "button/TradeBarterToggleBtn").label == "Switch to barter", "the mode toggle says what it does")
check(not entry(s, "button/BarterBtn") and entry(s, "button/WaresButton").label == "Sell wares",
    "hidden barter buttons are left out, Sell wares is offered")
check(s.back == "button/TradeCloseBtn" and entry(s, "button/TradeCloseBtn").label == "Close", "Escape closes through the game's button")
tradeModel.props.Mode = "Barter"
tradeModel.props.CharacterOffer = slots({ potions }); tradeModel.props.CharacterOfferGold = 10
finishBarter.props.Visibility = "Visible"
s = assert(Host.snapshot())
check(entry(s, "offer/po") and entry(s, "gold/offer").label == "Your gold offered: 10", "barter lists our offer and its gold")
check(Host.perform(s.context, "trader/sw", "activate") and last().name == "MoveTradeItem", "in barter mode Enter moves an item to the offer")
check(entry(s, "button/BarterBtn").label == "Barter", "barter can be concluded")
canvas.children = {}

-- Camp supplies (MakeCamp.xaml) -----------------------------------------------------------
loca.h54a9edbag9cf2g4f2egb188g1431d56c3159 = "Long rest"
local bread = item("Bread", { EntityUUID = "br", Count = 3 })
local apple = item("Apple", { EntityUUID = "ap" })
local breadSlot = node("ls.VMCampInventorySlot", { Object = bread, SelectedAmount = 3 })
local appleSlot = node("ls.VMCampInventorySlot", { Object = apple, SelectedAmount = 0 })
local campModel = node("ls.DCMakeCamp", { SelectedSuppliesAmount = 12,
    CurrentPlayer = node("ls.Player", { RequiredPartySupplies = 40 }),
    PartyCampSupplies = node("ls.VMInventory", { Slots = { breadSlot, appleSlot } }),
    CancelCampCommand = command("CancelCampCommand") })
local breadItem = node("ListBoxItem", { DataContext = breadSlot, IsSelected = true })
local appleItem = node("ListBoxItem", { DataContext = appleSlot, IsSelected = false },
    { node("Grid", {}, { node("ls.LSEntityObject", { ToolTip = "Apple. Restores 1 hit point." }) }) })
local campWidget = node("ls.UIWidget", { Name = "MakeCamp", ContextName = "MakeCamp", DataContext = campModel }, {
    node("ls.LSListBox", { Name = "SuppliesView" }, { breadItem, appleItem }),
    button("AutoSelectBtn", "Auto-select"), button("StartRestBtn", "Partial rest") })
canvas.children = { hotbar, campWidget }
s = assert(Host.snapshot())
check(s.key == "MakeCamp" and s.title == "Long rest" and s.initialKey == "button/AutoSelectBtn", "the camp opens on Auto-select")
check(entry(s, "supplies").label == "Supplies chosen: 12 of 40, not enough for a long rest",
    "how much is chosen against the need, and what it buys")
check(entry(s, "supply/br").label == "Bread, quantity 3, using 3" and entry(s, "supply/br").selected, "a chosen supply says so")
local appleTip = Host.tooltip(s.context, "supply/ap")
check(appleTip and #appleTip.lines > 0, "Space on a supply reads the game's own item tooltip")
check(Host.perform(s.context, "supply/ap", "activate") and appleItem.props.IsSelected, "Enter adds a supply through the list's own selection")
check(Host.perform(s.context, "button/StartRestBtn", "activate") and clicks[#clicks] == "StartRestBtn", "rest starts by the game's button")
check(entry(s, "button/StartRestBtn").label == "Partial rest", "the button says whether the rest is partial")
check(s.back == "cancel" and Host.perform(s.context, "cancel", "activate") and last().name == "CancelCampCommand",
    "Escape cancels the camp through its own command")
canvas.children = {}

-- Map and fast travel (JournalMap.xaml) ----------------------------------------------------
loca.h7b064d66g5d48g4f9dg93c7g020e32c40def = "Map"
loca.h70f42b48g6d94g4fadga21egd28627f404d6 = "Quests"
local grove = button("WaypointEntryButton", "Emerald Grove", { DataContext = node("ls.VMWaypoint", { Id = "grove" }) })
local ruins = button("WaypointEntryButton", "Overgrown Ruins", { DataContext = node("ls.VMWaypoint", { Id = "ruins" }), IsEnabled = false })
local mapModel = node("ls.JournalMap", { CurrentPlayer = node("ls.Player", { TravelError = "None" }) })
local mapWidget = node("ls.UIWidget", { Name = "JournalMap", ContextName = "JournalMap", DataContext = mapModel }, {
    button("MapButton", "Map"), button("QuestsButton", "Quests"),
    node("TextBlock", { Name = "ZoneName", Text = "Wilderness" }),
    node("ItemsControl", { Name = "Waypoints" }, { node("StackPanel", {}, { textBlock("Shattered Sanctum region"),
        node("ItemsControl", { Name = "RegionWaypoints" }, { grove, ruins }) }) }),
    button("CloseButton", nil) })
loca.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
canvas.children = { hotbar, mapWidget }
s = assert(Host.snapshot())
check(s.key == "JournalMap" and s.initialKey == "waypoint/grove", "the map opens on the first waypoint it can travel to")
check(entry(s, "waypoint/grove").label == "Emerald Grove" and s.stopTitles[entry(s, "waypoint/grove").stop] == "Shattered Sanctum region",
    "waypoints are grouped under their region")
check(not entry(s, "waypoint/ruins").enabled, "a waypoint that cannot be used now stays readable")
check(entry(s, "zone").label == "Wilderness" and entry(s, "tab/MapButton").selected and entry(s, "tab/QuestsButton").activate,
    "the region is named and the journal's other pages are reachable")
check(Host.perform(s.context, "waypoint/grove", "activate") and clicks[#clicks] == "WaypointEntryButton",
    "Enter travels through the waypoint's own button")
mapModel.props.CurrentPlayer.props.TravelError = "InCombat"
s = assert(Host.snapshot())
check(entry(s, "travelError") and entry(s, "travelError").value == "InCombat", "a refused travel says so")
check(s.back == "button/CloseButton", "Escape closes the map")
local mapController = node("ls.UIWidget", { Name = "JournalMap_c", ContextName = "JournalMap" }, {})
canvas.children = { hotbar, mapController }
local none, reason = Host.snapshot()
check(none == nil and reason == "map opening", "the controller map page is followed (graph-follow-panels.lua), and empty it waits")
canvas.children = {}

-- Quest reward (RewardPanel.xaml) ----------------------------------------------------------
local ring = item("Ring of Protection", { EntityUUID = "ring" })
local amulet = item("Amulet", { EntityUUID = "amu" })
local rewardModel = node("ls.DCReward", { QuestName = "Rescue the Grand Duke", QuestDescription = "Duke Ravengard is safe.",
    ReceiverCharacter = node("ls.Character", { Name = "Tav" }),
    MandatoryItems = slots({ item("Gold", { EntityUUID = "gold", Count = 200 }) }),
    OptionalItems = { node("VMOptional", { Object = ring }), node("VMOptional", { Object = amulet }) },
    -- The chosen ones, as RewardPanel.xaml reads them (CollectionContainsItemBehavior).
    SelectedItems = { amulet },
    ToggleOptionalItemCommand = command("ToggleOptionalItemCommand"), GetRewardsAndClose = command("GetRewardsAndClose") })
local rewardWidget = node("ls.UIWidget", { Name = "RewardPanel", ContextName = "RewardPanel", DataContext = rewardModel },
    { button("CloseButton", "Accept") })
canvas.children = { hotbar, rewardWidget }
s = assert(Host.snapshot())
check(s.title == "Rescue the Grand Duke" and s.initialKey == "choose/amu", "the reward opens on the chosen item")
check(entry(s, "given/gold").label == "Gold, quantity 200" and entry(s, "receiver").label == "For Tav", "what is given and to whom")
check(Host.perform(s.context, "choose/ring", "activate") and last().name == "ToggleOptionalItemCommand" and last().parameter == ring,
    "Enter picks an optional reward as its click does")
check(entry(s, "accept").label == "Accept" and Host.perform(s.context, "accept", "activate") and clicks[#clicks] == "CloseButton",
    "the reward is taken through its own button")

-- Generic panels: split a stack (SplitItem.xaml) over the trade window.
local slider = node("Slider", { Name = "Slider", Value = 3, Minimum = 1, Maximum = 5, SmallChange = 1, LargeChange = 2 })
local split = node("ls.UIWidget", { Name = "SplitItem" }, { textBlock("Potion of Healing"), textBlock("/5"), slider,
    button("ConfirmSplitButton", "Confirm"), button("CancelButton", "Cancel") })
canvas.children = { hotbar, tradeWidget, split }
s = assert(Host.snapshot())
check(s.key == "SplitItem" and s.initialKey == "slider/Slider" and entry(s, "slider/Slider").value == "3",
    "splitting a stack sits above the trade window and starts on the amount")
check(Host.perform(s.context, "slider/Slider", "adjust", 1) and slider.props.Value == 4, "Right raises the amount by the slider's own step")
s = assert(Host.snapshot())
check(entry(s, "slider/Slider").value == "4", "the new amount is read back")
check(Host.perform(s.context, "button/ConfirmSplitButton", "activate") and clicks[#clicks] == "ConfirmSplitButton", "the split is confirmed by its button")
-- Learning from scrolls: rows of a multi-select list.
-- Its tooltip hangs on an element inside the row, as the game's list templates do.
local scroll = node("ListBoxItem", { IsSelected = false }, { textBlock("Magic Missile"), textBlock("1"), textBlock("50"),
    node("Border", { ToolTip = "Three glowing darts." }) })
local learn = node("ls.UIWidget", { Name = "LearnSpells", ContextName = "LearnSpellsContext" }, {
    node("ListBox", { Name = "ScrollList" }, { scroll }), button("TranscribeButton", "Learn"), button("CloseButton", nil) })
canvas.children = { hotbar, learn }
s = assert(Host.snapshot())
check(entry(s, "row/1").label == "Magic Missile, 1, 50" and s.back == "button/CloseButton", "a scroll row says its name, level and cost")
check(Host.perform(s.context, "row/1", "activate") and scroll.props.IsSelected, "Enter selects a scroll as a click does")
s = assert(Host.snapshot())
local scrollTip = Host.tooltip(s.context, "row/1")
check(scrollTip and #scrollTip.lines > 0, "Space finds the tooltip on an element inside the row (2026-11-30: \"No tooltip\")")
check(Host.perform(s.context, "button/TranscribeButton", "activate") and clicks[#clicks] == "TranscribeButton", "Learn runs its button")
canvas.children = {}

-- The in-game mod manager: the installed list with its page tabs lent by Home.
local toggleMod = button("modEnableToggle", nil, { IsChecked = false }, "ls.LSToggleButton")
local home = node("ls.UIWidget", { Name = "ModBrowserHome", ContextName = "ModBrowserHome" }, { button("BrowseTab", "Browse"), button("InstalledTab", "Installed") })
local installed = node("ls.UIWidget", { Name = "ModBrowserInstalled", ContextName = "ModBrowserInstalled" }, {
    node("ListBox", { Name = "ModList" }, { node("ListBoxItem", {}, { textBlock("Trials of Tav"), textBlock("2.1"), toggleMod }) }), button("modEnableAllToggle", "Enable all", {}, "ls.LSToggleButton") })
canvas.children = { home, installed }
s = assert(Host.snapshot())
local modRow
for _, row in ipairs(s.entries) do if row.label == "Trials of Tav, 2.1" then modRow = row end end
check(s.key == "ModBrowserInstalled" and entry(s, "button/BrowseTab") and modRow and modRow.value == false and modRow.stop == "rows",
    "the installed mods page names each mod's switch by its row and keeps Home's tabs")
check(Host.perform(s.context, modRow.key, "activate") and clicks[#clicks] == "modEnableToggle", "a mod is switched by its own toggle")
-- As the game draws it (live 2026-11-29): the switch is a plain LSButton, its state the row's model.
local modModel = node("Noesis::BaseComponent", { Name = "Expansion", EnabledCurrent = true })
local liveRow = node("ListBoxItem", { DataContext = modModel }, { textBlock("Expansion"), textBlock("4"), button("modEnableCheckBox", nil) })
installed.children[1].children = { liveRow }
canvas.children = { home, installed }
s = assert(Host.snapshot())
local expRow
for _, row in ipairs(s.entries) do if row.label == "Expansion, 4" then expRow = row end end
check(expRow and expRow.value == true and expRow.role == "TickBox", "an installed mod says whether it is on, from its model")
check(Host.perform(s.context, expRow.key, "activate") and clicks[#clicks] == "modEnableCheckBox", "Enter presses the row's own switch")
local splash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, { textBlock("Mods policy"), button("AcceptButton", "Accept") })
canvas.children = { splash }
s = assert(Host.snapshot())
check(s.key == "ModBrowserSplashScreen" and entry(s, "button/AcceptButton"), "the policy page is told from Home by its x:Name")
-- The browse page: lines of text between buttons (memory used, filter headings). The graph
-- refuses a stop met twice, so stops must come out as one run each (live, 2026-11-29).
local browse = node("ls.UIWidget", { Name = "ModBrowser", ContextName = "ModBrowserDownload" }, {
    textBlock("Memory used:"), button("installedButton", "Installed"), textBlock("Search filters"),
    button("ClearFilters", "Clear filters"), textBlock("Type"), button("TagButton", "Spells", { IsChecked = false }, "ls.LSToggleButton"),
    node("ListBox", { Name = "ModList" }, { node("ListBoxItem", {}, { textBlock("Some mod") }) }), textBlock("Pick a mod") })
canvas.children = { browse }
s = assert(Host.snapshot())
local seen, runs, prev = {}, true, nil
for _, row in ipairs(s.entries) do
    if row.stop ~= prev then
        if seen[row.stop] then runs = false end
        seen[row.stop], prev = true, row.stop
    end
end
local tag = entry(s, "button/TagButton")
local heading = entry(s, "text/5")
check(runs, "every stop of a generic page is one run, so the graph builds")
check(heading and heading.label == "Type" and heading.stop == "actions" and tag and tag.region == heading.key,
    "a heading joins the buttons after it and starts their region")
check(entry(s, "text/1").stop == "actions" and entry(s, "text/8").stop == "content", "a line before controls joins them, a line after stays the description")
canvas.children = {}

-- The first start (Mods/MainUI/GUI/Pages, Game.pak 2026-12-04): the licence page, the content
-- choice and gamma, as their XAML lays them out. The mod said nothing on them (a tester, 2026-12-04).
loca.hf21c0f1egd4a5g440fgb099gb721c5997f5a = "EULA"
loca.ha1984b50g30d8g4260ga883g62741ba046fc = "Explicit Content"
loca.h9cf496a5gae80g41f4g9e8ag47703135a6a0 = "Gamma Correction"
local header = function(s) return node("Control", {}, { textBlock(s) }) end
local eula = node("ls.UIWidget", { Name = "Eula" }, { header("EULA"),
    node("ScrollViewer", { Name = "ContentScrollViewer" }, { textBlock("End User License Agreement", "Message") }),
    node("StackPanel", { Name = "AcceptPart" }, { textBlock("By accepting, you agree to these terms and conditions.") }),
    button("ToSButton", "Terms of Service"), button("PrivacyButton", "Privacy Policy"), button("AcceptBtn", "Accept") })
canvas.children = { eula }
s = assert(Host.snapshot())
check(s.key == "Eula" and s.title == "EULA" and s.initialKey == "button/AcceptBtn", "the licence page is read and starts on Accept")
check(labels(s) == "EULA|End User License Agreement|By accepting, you agree to these terms and conditions.|Terms of Service|Privacy Policy|Accept",
    "the licence page reads its lines and its three buttons in order")
check(Host.perform(s.context, "button/AcceptBtn", "activate") and clicks[#clicks] == "AcceptBtn", "Accept presses the game's own button")
local explicitModel = node("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "ExplicitContent",
    Text = "Explicit Content", Value = true, Enabled = true })
local explicitToggle = node("ls.LSToggleButton", { Name = "TickBoxButton", DataContext = explicitModel, IsChecked = true })
local sensitive = node("ls.UIWidget", { Name = "SensitiveSettings", ContextName = "FirstTimeSetup", DataContext = node("ls.DCSensitiveSettings", { Options = { explicitModel } }) }, {
    header("Explicit Content"), textBlock("This adventure contains mature and sensitive subject matter."),
    node("ListBox", { Name = "Options" }, { node("ListBoxItem", { DataContext = explicitModel }, { explicitToggle }) }),
    button("NextButton", "Continue", { CommandParameter = "OpenGammaCalibration" }) })
canvas.children = { sensitive }
s = assert(Host.snapshot())
check(s.title == "Explicit Content" and labels(s) == "This adventure contains mature and sensitive subject matter.|Explicit Content|Continue",
    "the content choice reads its explanation, its switch and Continue, the header once as the title")
check(entry(s, "option/ExplicitContent").role == "TickBox" and entry(s, "option/ExplicitContent").value == true, "the switch says it is on")
check(Host.perform(s.context, "option/ExplicitContent", "activate") and clicks[#clicks] == "TickBoxButton", "Enter flips the switch by its own button")
check(Host.perform(s.context, "button/NextButton", "activate") and clicks[#clicks] == "NextButton", "Continue goes on")
local gamma = node("Slider", { Value = 1, Minimum = 0.5, Maximum = 1.5, SmallChange = 0.01, LargeChange = 0.01 })
local gammaPage = node("ls.UIWidget", { Name = "GammaCalibration" }, { header("Gamma Correction"),
    textBlock("Barely visible"), textBlock("Visible"), textBlock("Clearly visible"),
    textBlock("Set the slider so that the symbols' visibility matches their description."), gamma,
    button("CancelButton", "Cancel", { Visibility = "Collapsed" }), button("AcceptButton", "Accept"),
    button("ResetButtonFirstTimeSetup", "Reset Gamma") })
canvas.children = { gammaPage }
s = assert(Host.snapshot())
local gammaRow
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(s.initialKey == "button/AcceptButton" and gammaRow and gammaRow.label == "Gamma correction" and gammaRow.value == "1"
    and not entry(s, "button/CancelButton"), "gamma starts on Accept, names its slider and hides the collapsed Cancel")
check(Host.perform(s.context, gammaRow.key, "adjust", 1) and math.abs(gamma.props.Value - 1.01) < 1e-9, "Right moves gamma by its own step")
s = assert(Host.snapshot())
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(gammaRow.value == "1.01", "every gamma step is heard, not rounded back to 1.0")
gamma.props.Value = 0.5
s = assert(Host.snapshot())
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(gammaRow.value == "0.5", "a round gamma value drops its trailing zero")
-- HDRCalibration.xaml's root has no x:Name, only its ContextName; its second phase names each
-- slider by the line before it.
local paperwhite = node("Slider", { Value = 200, Minimum = 80, Maximum = 400, SmallChange = 10 })
local contrast = node("Slider", { Value = 1, Minimum = 0.5, Maximum = 2, SmallChange = 0.05 })
local hdrPage = node("ls.UIWidget", { ContextName = "HDRCalibration" }, {
    textBlock("Adjust until the logo is barely visible."),
    node("StackPanel", {}, { textBlock("Paper white"), paperwhite, textBlock("200") }),
    node("StackPanel", {}, { textBlock("Contrast"), contrast }),
    button("CancelButton", "Cancel", { Visibility = "Collapsed" }), button("AcceptButton", "Accept") })
canvas.children = { hdrPage }
s = assert(Host.snapshot())
check(s.key == "HDRCalibration" and s.initialKey == "button/AcceptButton", "the HDR page is read by its ContextName and starts on Accept")
local hdrSliders = {}
for _, row in ipairs(s.entries) do if row.role == "Slider" then hdrSliders[#hdrSliders + 1] = row end end
check(#hdrSliders == 2 and hdrSliders[1].label == "Paper white" and hdrSliders[1].value == "200"
    and hdrSliders[2].label == "Contrast" and hdrSliders[2].value == "1", "each HDR slider is named by the line before it")
-- The mod check before a save loads (ModVerification.xaml): a modal over the menus and the load
-- list, the mods read as rows, Escape is Cancel.
local modRow = node("ListBoxItem", {}, { textBlock("Some Mod") })
local verification = node("ls.UIWidget", { Name = "ModVerification", ContextName = "ModVerification" }, {
    textBlock("Mods changed", "Title"), textBlock("This save uses different mods.", "SubTitle"),
    node("ListBox", { Name = "ModList" }, { modRow }),
    button("StartGameButton", "Continue"), button("CancelButton", "Cancel") })
local home = node("ls.UIWidget", { Name = "ModBrowserHome", ContextName = "ModBrowserHome" }, { button("BrowseButton", "Browse") })
canvas.children = { verification, home }
s = assert(Host.snapshot())
check(s.key == "ModVerification" and s.modal, "the mod check is a modal in front of the mod manager")
check(labels(s):find("Some Mod", 1, true) and labels(s):find("This save uses different mods.", 1, true),
    "its explanation and the mods are read")
check(entry(s, "button/StartGameButton").label == "Continue" and s.back == "button/CancelButton",
    "Continue and Cancel are its actions, and Escape is Cancel")
canvas.children = {}

-- @next-panel
print(string.format("%d panel graph checks passed", checks))
