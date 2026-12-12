-- Following the game on the controller twins of the keyboard panels (a11y-graph-panels.lua):
-- the map (JournalMap_c), combining (Combine_c), learning from scrolls (LearnSpells_c), the
-- illithid powers (TadpolePowersTree_c), sorting the bag (Sort_c), the surfaces (ExamineSurfaces_c)
-- and the mod manager's pages. The trees use the names in the game's XAML. On a followed screen
-- the graph must never press, focus, scroll or take a key. Twins of panels another adapter
-- follows (Pickpocket_c) stay that adapter's.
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
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local now, published, queue, spoken = 0, nil, {}, {}
local keyboardMode, driven = false, {}
local loca = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return loca[handle] or handle end } }
Lang = { t = function(key, fallback) return fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and o.props.BoundEvent and name == "Content"),
        "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return keyboardMode end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl", "OpenContextMenu" }) do
    Ext.Graph[name] = function(o) driven[#driven + 1] = { name = name, object = o }; return true end
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log() end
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
local function find(s, label) for _, row in ipairs(s.entries) do if row.label == label then return row end end end
local function quiet() return published == nil and #driven == 0 end
local function prompt(name, tag, event, kind, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node(kind or "ls.LSButton", props)
end
local function item(name, extra)
    local props = { Name = name, EntityUUID = name:lower() }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
-- The pad's own HUD (an x:Name ending in _c) stands for the controller interface being up.
local hotbar = node("ls.UIWidget", { Name = "HotBar_c", ContextName = "HotBar" }, { prompt("unrelated", "Attack") })
local function fresh() spoken, driven = {}, {} end

-- Combine_c: the ingredients and the bag are icons, named by their items; the prompts say
-- their pad buttons; the game's focus is the cursor.
local bottle, herb = item("Empty Bottle"), item("Herb", { Count = 2 })
local function cell(slot) return node("ListBoxItem", { DataContext = slot }, { node("Grid", { Name = "Container" }) }) end
local ingredient = cell(bottle)
local herbCell = cell(node("ls.VMInventorySlot", { Object = herb }))
local emptyCell = cell(node("ls.VMInventorySlot"))
local combine = node("ls.UIWidget", { Name = "Combine_c", ContextName = "Combine", DataContext = node("ls.DCCombine") }, {
    node("Grid", { Name = "bgFade" }, {
        text("Combine", "containerName"),
        node("ListBox", {}, { ingredient }),
        node("ListBox", { Name = "Inventory" }, { herbCell, emptyCell }),
        prompt("btnCombine", "Combine", "UITakeAll"),
        node("ls.AlignableWrapPanel", { Name = "ButtonHolder" }, {
            prompt("btnAddRemove", "Add", "UIAccept"), prompt("Cancel", "Back", "UICancel") }) }) })
combine.props.FocusedElement = herbCell
canvas.children = { hotbar, combine }
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Combine" and snapshot.title == "Combine items", "the controller combining is followed")
check(find(snapshot, "Empty Bottle") and find(snapshot, "Herb, quantity 2") and find(snapshot, "Empty"),
    "icon cells are named by their items, an empty slot as empty")
check(snapshot.focusKey == find(snapshot, "Herb, quantity 2").key, "the cursor is the game's focus")
check(find(snapshot, "Add").value == "A" and find(snapshot, "Back").value == "B" and entry(snapshot, "button/btnCombine").value == "Y",
    "the prompts are listed with their pad buttons")
check(not find(snapshot, "Add").activate and not find(snapshot, "Herb, quantity 2").activate, "nothing is pressed by the graph")
fresh(); Nav.start(); tick()
check(has(last(), "Combine items") and has(last(), "Herb, quantity 2"), "opening says the screen and the cell: " .. last())
combine.props.FocusedElement = emptyCell
tick()
check(has(last(), "Empty") and not has(last(), "Combine items"), "moving says the next cell only: " .. last())
combine.props.FocusedElement = herbCell
herb.props.Count = 1
tick()
check(has(last(), "Herb") and not has(last(), "Combine items"), "a changed cell is a row, not a new screen: " .. last())
check(quiet(), "combining takes no key and drives nothing")
Nav.stop()
-- The keyboard page stays the keyboard's; on the pad it is left alone.
local keyboardCombine = node("ls.UIWidget", { Name = "Combine", ContextName = "Combine" }, { node("ls.LSButton", { Name = "x" }, { text("Combine") }) })
canvas.children = { hotbar, keyboardCombine }
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard combining is not followed")

-- LearnSpells_c: rows are LSNineSliceImage Containers inside an outer Grid also named Container.
local fireball = node("ls.LSNineSliceImage", { Name = "Container", DataContext = node("VMScroll") }, {
    text("1", "Quantity"), text("III", "SpellLevel"), text("Fireball", "Name"), text("150", "Cost") })
local shield = node("ls.LSNineSliceImage", { Name = "Container", DataContext = node("VMScroll") }, {
    text("1", "Quantity"), text("I", "SpellLevel"), text("Shield", "Name"), text("50", "Cost") })
local learn = node("ls.UIWidget", { Name = "LearnSpells_c", ContextName = "LearnSpellsContext" }, {
    node("Grid", { Name = "Container" }, {
        text("Transcribe scrolls", "Title"),
        node("ItemsControl", { Name = "ScrollList" }, { fireball, shield }),
        prompt("CloseWidgetButton", "Close", "UICancel") }) })
learn.props.FocusedElement = shield
canvas.children = { hotbar, learn }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "LearnSpells", "the controller scrolls are followed")
check(find(snapshot, "1, III, Fireball, 150") and snapshot.focusKey == find(snapshot, "1, I, Shield, 50").key,
    "each scroll is one row, and the focus is on it")
check(find(snapshot, "Close").value == "B", "Close is the game's B")

-- TadpolePowersTree_c: the powers are icons, named by their power and its state.
local function power(name, state) return node("ls.VMTadpolePower", { Power = node("VMPower", { DisplayName = name }), State = state }) end
local illithidWisdom = node("Grid", { Name = "Container", DataContext = power("Illithid Wisdom", "Active") }, { node("Ellipse", { Name = "Icon" }) })
local favourable = node("Grid", { Name = "Container", DataContext = power("Favourable Beginnings", "Enabled") }, { node("Ellipse", { Name = "Icon" }) })
local tadpoles = node("ls.UIWidget", { Name = "TadpolePowersTree_c", ContextName = "TadpolePowersTree" }, {
    node("ItemsControl", { Name = "Powers" }, { illithidWisdom, favourable }),
    prompt("CloseButton", "Close", "UICancel") })
tadpoles.props.FocusedElement = favourable
canvas.children = { hotbar, tadpoles }
snapshot = assert(Host.snapshot())
check(snapshot.follow and find(snapshot, "Illithid Wisdom, unlocked")
    and snapshot.focusKey == find(snapshot, "Favourable Beginnings, can be unlocked").key, "a power says its name and state")

-- Sort_c: the d-pad moves the list's selection, not the focus.
local byValue = node("ls.LSListBoxItem", {}, { text("Value") })
local byWeight = node("ls.LSListBoxItem", { IsSelected = true }, { text("Weight") })
local sort = node("ls.UIWidget", { Name = "Sort_c", ContextName = "SortInventoryContext" }, {
    text("Sort by"), node("ls.LSListBox", { Name = "SortOptions" }, { byValue, byWeight }),
    prompt(nil, "Sort", "UIAccept"), prompt(nil, "Cancel", "UICancel") })
local panel = node("ls.UIWidget", { Name = "CharacterPanel_c", ContextName = "Alchemy" })
canvas.children = { hotbar, sort, panel }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "SortInventory" and snapshot.title == "Sort. Sort by",
    "sorting is followed over the bag it opened from")
check(snapshot.focusKey == find(snapshot, "Weight").key, "with no focus the selection is the cursor")
check(not find(snapshot, "Weight").selected, "the cursor is not also said as selected")

-- ExamineSurfaces_c: what lies under the cursor, and Close.
local surfaces = node("ls.UIWidget", { Name = "ExamineSurfaces_c" }, {
    node("Border", { Name = "bgFade" }, { text("Fire"), text("Burning: 1d4 fire damage per turn."),
        prompt(nil, "Close", "UICancel") }) })
canvas.children = { hotbar, surfaces }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.title == "Surfaces. Fire. Burning: 1d4 fire damage per turn."
    and find(snapshot, "Close").value == "B", "the surfaces are said with the screen, Close on B: " .. snapshot.title)
fresh(); Nav.start(); tick()
check(has(last(), "Surfaces. Fire. Burning"), "opening says the screen and what lies there: " .. last())
check(quiet(), "the surfaces take no key")
Nav.stop()

-- PinnedTooltips_c: R3 on the action radial pins the slot's tooltip (Back there too), a modal
-- of its own over the radial, so it stays when the stick is let go. The selected list item is
-- the tooltip; each term it explains is a Grid Container the game's d-pad focuses. Deep, as a
-- real card is, with its text under the card's tooltipContent presenter.
local function deep(levels, leaf)
    for _ = 1, levels do leaf = node("Border", {}, { leaf }) end
    return leaf
end
local spell = node("ListBoxItem", { IsSelected = true }, { deep(50, node("ContentPresenter", { Name = "tooltipContent" }, {
    node("StackPanel", {}, { text("Fire Bolt"), text("Hurl a mote of fire."), text("1d10 Fire") }) })) })
local older = node("ListBoxItem", { IsSelected = false }, { node("ContentPresenter", { Name = "tooltipContent" }, {
    text("Older pin") }) })
local term = node("ContentPresenter", { Focusable = true }, { text("Fire"), text("Burns things.") })
local radial = node("ls.UIWidget", { Name = "ActionRadials", ContextName = "HotBar" })
local pinned = node("ls.UIWidget", { Name = "PinnedTooltips_c" }, {
    node("ListBox", { Name = "PinnedTooltips" }, { older, spell }),
    node("DockPanel", { Name = "ChildTooltips" }, { node("Grid", { Name = "Container" }, { term }) }),
    prompt("PinBtn", "Pin", "UIAccept"), prompt("RemoveBtn", "Remove", "UICancel") })
canvas.children = { hotbar, radial, pinned }
snapshot = assert(Host.snapshot())
local first, second, third = find(snapshot, "Fire Bolt"), find(snapshot, "Hurl a mote of fire."), find(snapshot, "1d10 Fire")
check(snapshot.follow and snapshot.title == "Pinned tooltip" and first and second and third,
    "the pinned tooltip is followed in the reader's lines")
check(first.stop == "card" and second.stop == "card" and third.stop == "card", "the lines are one run")
check(not find(snapshot, "Older pin"), "a pinned card not chosen is not read")
check(not find(snapshot, "Fire, Burns things.") and not find(snapshot, "Burns things."),
    "the terms it explains are not rows")
check(snapshot.focusKey == first.key and snapshot.padBrowse == "card", "the d-pad walks the lines from the first")
check(find(snapshot, "Remove").value == "B", "its prompts say their buttons")
pinned.props.FocusedElement = term
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == first.key, "the game's d-pad on a term does not move the cursor")
local tipPage = Host.tooltip(snapshot.context, second.key)
local tipText = {}
for _, line in ipairs(tipPage and tipPage.lines or {}) do tipText[#tipText + 1] = line.text end
check(table.concat(tipText, " ") == "Fire Bolt Hurl a mote of fire. 1d10 Fire", "the reader opens the tooltip whole")
fresh(); Nav.start(); tick()
check(has(last(), "Pinned tooltip") and has(last(), "Fire Bolt"), "pinning says the screen and the first line: " .. last())
check(quiet(), "the pinned tooltip takes no key")
Nav.stop()

-- JournalMap_c: the waypoints show only while Y holds them open.
loca.h7b064d66g5d48g4f9dg93c7g020e32c40def = "Map"
local grove = node("ContentControl", { Name = "Container", DataContext = node("ls.VMWaypoint", { Id = "grove", Name = "Emerald Grove" }) },
    { text("Emerald Grove", "txt") })
local ruins = node("ContentControl", { Name = "Container", DataContext = node("ls.VMWaypoint", { Id = "ruins", Name = "Overgrown Ruins" }) },
    { text("Overgrown Ruins", "txt") })
local waypointList = node("Grid", { Name = "WaypointContainer", Visibility = "Collapsed" }, {
    node("ItemsControl", { Name = "Waypoints" }, { node("StackPanel", {}, { text("Wilderness"),
        node("ItemsControl", { Name = "RegionWaypoints" }, { grove, ruins }) }) }) })
local waypointToggle = prompt("WaypointBtn", "Waypoints", "UIDelete", "ls.LSToggleButton", { IsChecked = false })
local mapModel = node("ls.JournalMap", { CurrentPlayer = node("ls.Player", { TravelError = "None" }) })
local map = node("ls.UIWidget", { Name = "JournalMap_c", ContextName = "JournalMap", DataContext = mapModel }, {
    node("Grid", { Name = "Content" }, {
        node("ls.LSWorldMap", { Name = "WorldMap" }),
        node("StackPanel", { Name = "LocationContainer" }, { text("Druid Grove", "SubRegionName") }),
        waypointList,
        node("ls.AlignableWrapPanel", {}, { waypointToggle, prompt("CloseBtn", "Close", "UICancel") }) }) })
canvas.children = { hotbar, map }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "JournalMap" and entry(snapshot, "zone").label == "Druid Grove",
    "the controller map is followed and names the region")
check(not entry(snapshot, "waypoints/none") and entry(snapshot, "button/WaypointBtn").value == "Y",
    "a shut list is not no waypoints, and Y opens it")
fresh(); Nav.start(); tick()
check(has(last(), "Map"), "opening says the map: " .. last())
waypointList.props.Visibility, waypointToggle.props.IsChecked = "Visible", true
map.props.FocusedElement = grove
tick()
check(has(last(), "Emerald Grove") and not has(last(), "Map."), "opening the list says the waypoint, not the map again: " .. last())
map.props.FocusedElement = ruins
tick()
check(has(last(), "Overgrown Ruins"), "moving says the next waypoint")
check(quiet(), "the map takes no key and drives nothing")
Nav.stop()

-- The mod manager: the installed list with Home's controller page beside it. The focus sits on
-- the row's contentHolder, and the switch is a checkbox drawing an icon.
local function mod(name, on)
    local holder = node("ContentControl", { Name = "contentHolder" }, { text(name) })
    return node("ListBoxItem", { DataContext = node("ls.VMModPreview", { Name = name, EnabledCurrent = on }) }, {
        node("Grid", { Name = "modPreviewPanel" }, { holder,
            node("ls.LSCheckBox", { Name = "modEnableCheckBox", IsChecked = on }) }) }), holder
end
local access, accessHolder = mod("BG3Access", true)
local camera, cameraHolder = mod("Camera Unlock", false)
local home = node("ls.UIWidget", { Name = "ModBrowserHome_c", ContextName = "ModBrowserHome" }, {
    prompt("BrowseTab", "Browse", "UITabPrev"), prompt("InstalledTab", "Installed", "UITabNext") })
local installed = node("ls.UIWidget", { Name = "ModBrowserInstalled_c", ContextName = "ModBrowserInstalled" }, {
    node("ListBox", { Name = "ModList" }, { access, camera }), prompt("toggleButton", "Enable", "UIAccept") })
installed.props.FocusedElement = cameraHolder
canvas.children = { hotbar, home, installed }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "ModBrowserInstalled", "the controller installed list is followed")
local cameraRow = find(snapshot, "Camera Unlock")
check(cameraRow and cameraRow.value == false and find(snapshot, "BG3Access").value == true, "each mod says whether it is on")
check(snapshot.focusKey == cameraRow.key, "the focus inside a row finds the row")
check(find(snapshot, "Installed") and find(snapshot, "Enable").value == "A", "Home's tabs are lent, the prompts say their buttons")
installed.props.FocusedElement = accessHolder
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == find(snapshot, "BG3Access").key, "moving the focus moves the row")

-- The policy page keeps the keyboard's x:Name; ModioPrivacyBtn tells the controller one.
local privacy = node("ls.LSCheckBox", { Name = "LarianModPrivacyCheckbox", IsChecked = false }, { text("I accept the privacy policy") })
local splash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, {
    text("Mods", "Title"),
    node("DockPanel", { Name = "Body" }, { node("ls.LSButton", { Name = "ModioPrivacyBtn" }, { text("mod.io privacy policy") }), privacy }),
    prompt("ChangePrivacyCheckboxButton", "Change", "UIAccept"), prompt("CloseButton", "Close", "UICancel") })
splash.props.FocusedElement = privacy
canvas.children = { hotbar, splash }
snapshot = assert(Host.snapshot())
local privacyRow = find(snapshot, "I accept the privacy policy")
check(snapshot.follow and privacyRow and privacyRow.value == false and snapshot.focusKey == privacyRow.key,
    "the controller policy page is followed on its check box")
privacy.props.IsChecked = true
snapshot = assert(Host.snapshot())
check(find(snapshot, "I accept the privacy policy").value == true, "ticking it is heard as its state")
local keyboardSplash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, {
    text("Mods", "Title"), node("ls.LSButton", { Name = "AcceptButton" }, { text("Accept") }) })
canvas.children = { hotbar, keyboardSplash }
none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard policy page is not followed")

-- A twin another adapter follows keeps its reader: Pickpocket_c is the loot adapter's grid,
-- not the keyboard panel's generic reading of the same ContextName.
local purse = item("Purse")
local purseCell = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = purse }) })
local pickpocket = node("ls.UIWidget", { Name = "Pickpocket_c", ContextName = "Pickpocket",
    DataContext = node("ls.DCPickpocket", { Container = node("ls.Character", { Name = "Mattis" }) }) }, {
    node("ListBox", { Name = "ContainerListBox" }, { purseCell }) })
pickpocket.props.FocusedElement = purseCell
canvas.children = { hotbar, pickpocket }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Loot" and snapshot.focusKey == "item/container/purse",
    "pickpocketing on the pad stays with the loot adapter")
-- The pad's party line (PlayerPortraitsActive_c.xaml): LT opens it, the d-pad walks the portraits
-- (CharacterCore, DataContext the character), A takes one. Its resting twin is the HUD.
Pad.HUD_WIDGETS.PartyLine_c = true
local function member(name, hp, max, extra)
    local props = { Name = name, Stats = node("ls.Stats", { IsAlive = true, Health = node("ls.Health", { Value = hp, Max = max }),
        Level = node("ls.Level", { LevelUpAvailable = false }) }), PlayerCharacterProperties = node("ls.PCP", {}) }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.Character", props)
end
-- The origin companions' Name is a ResStr_ reference (2026-12-04); the entity names them.
local gale = member("ResStr_2395164499", 14, 14, { EntityUUID = "gale-uuid" })
local savedNav = _G.Nav
_G.Nav = { nameOf = function(entity) return entity and entity.name end }
Ext.Entity = { Get = function(uuid) return uuid == "gale-uuid" and { name = "Gale" } or nil end }
-- Down, the game's own status names her state; no 0 and no word of ours beside it (2026-12-10).
local lae = member("Lae'zel", 0, 15, { DownedInfo = node("ls.Downed", { Active = true }),
    StatusEffects = { node("ls.VMStatus", { Name = "Downed" }) } })
local cat = member("Summoned Cat", 2, 2, { CharacterType = "Summon" })
-- Its effects come after its health, as the portrait shows their icons (StatusEffects).
local wyll = member("Wyll", 9, 12, { ConcentrationSpell = node("ls.Spell", { Name = "Hex" }),
    StatusEffects = { node("ls.VMStatus", { Name = "Bless" }), node("ls.VMStatus", { Name = "Poisoned" }) } })
local function core(who) return node("ls.LSEntityObject", { Name = "CharacterCore", DataContext = who }) end
local galeCore, laeCore, catCore, wyllCore = core(gale), core(lae), core(cat), core(wyll)
local lineModel = node("ls.DCPartyLine", { CurrentPlayer = node("ls.Player", { SelectedCharacter = gale }),
    Data = node("ls.Data", { Players = { node("ls.Owner", { PartyGroups = {
        node("ls.VMCharacterGroup", { Characters = { gale, lae } }), node("ls.VMCharacterGroup", { Characters = { wyll } }) } }) } }) })
local resting = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine", DataContext = lineModel },
    { node("ls.LSEntityObject", { Name = "CharacterCore", DataContext = gale }) })
local activeLine = node("ls.UIWidget", { Name = "PartyLineActive_c", ContextName = "PartyLine", DataContext = lineModel }, {
    node("ScrollViewer", { Name = "PartyLineHolder" }, { galeCore, laeCore, catCore, wyllCore }),
    node("ls.LSWrapPanel", { Name = "ButtonHintsLeft" }, { prompt("ButtonSelect", "Select", "UIAccept"),
        prompt("GroupingButton", "Group", "GroupingSelect"),
        prompt("ButtonListen", "Listen", "UIAccept", nil, { Visibility = "Collapsed" }),
        prompt("ButtonCancel", "Back", "UICancel") }) })
canvas.children = { hotbar, resting }
none, reason = Host.snapshot()
check(none == nil, "the resting party line on the HUD is never read: " .. tostring(reason))
canvas.children = { hotbar, resting, activeLine }
none, reason = Host.snapshot()
check(none == nil, "an open party line with no portrait under the cursor is not claimed: " .. tostring(reason))
activeLine.props.FocusedElement = galeCore
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "PartyLine" and snapshot.title == "Party", "the open party line is followed")
check(snapshot.focusKey == find(snapshot, "Gale, 14 of 14 health").key and find(snapshot, "Gale, 14 of 14 health").selected,
    "the cursor is the portrait the game focuses, and the one in control is selected")
check(find(snapshot, "Lae'zel, Downed") and find(snapshot, "Summoned Cat, 2 of 2 health, summon")
    and find(snapshot, "Wyll, 9 of 12 health, Bless, Poisoned, concentration, Hex"), "each portrait says its state")
check(find(snapshot, "Summoned Cat, 2 of 2 health, summon").stop == find(snapshot, "Lae'zel, Downed").stop
    and find(snapshot, "Wyll, 9 of 12 health, Bless, Poisoned, concentration, Hex").stop ~= find(snapshot, "Gale, 14 of 14 health").stop,
    "a summon goes with the group before it; another linked group is a stop of its own")
check(find(snapshot, "Select").value == "A" and find(snapshot, "Back").value == "B" and find(snapshot, "Group")
    and not find(snapshot, "Listen"), "the prompts the game shows are listed with their buttons, hidden ones are not")
fresh(); Nav.start(); tick()
check(has(last(), "Party") and has(last(), "Gale, 14 of 14 health"), "opening says the line and the portrait: " .. last())
activeLine.props.FocusedElement = laeCore; tick()
check(has(last(), "Lae'zel, Downed") and not has(last(), "Party."), "moving says the next portrait only: " .. last())
-- A d-pad press the game answers without moving (the line's end; the game still clicks) says the
-- portrait again, on the frame after the press; one that moves is said once.
local padSerial = 0
function Host.padNavPress() return padSerial, "DPadLeft" end
tick()
local count = #spoken
padSerial = padSerial + 1; tick()
check(#spoken == count, "not on the press's own frame")
tick()
check(#spoken == count + 1 and has(last(), "Lae'zel, Downed"), "a press that leaves the focus says it again: " .. last())
padSerial = padSerial + 1; tick(); activeLine.props.FocusedElement = galeCore; tick(); tick()
check(#spoken == count + 2 and has(last(), "Gale"), "a press the game answers a frame late is said once: " .. last())
activeLine.props.FocusedElement = laeCore; tick()
Host.padNavPress = nil
activeLine.props.FocusedElement = wyllCore; tick()
check(has(last(), "linked group 2") and has(last(), "Wyll"), "entering another linked group names it: " .. last())
check(quiet(), "the party line takes no key and drives nothing")
Nav.stop()
canvas.children = { hotbar, resting }
none = Host.snapshot()
check(none == nil, "closed, the party line leaves nothing to read")
Pad.HUD_WIDGETS.PartyLine_c = nil
_G.Nav, Ext.Entity = savedNav, nil

-- The first start on the pad (Mods/MainUI/GUI/Pages, Game.pak): no HUD is up yet. Eula_c keeps
-- the keyboard page's x:Name and alone names CurrentUser; its buttons are prompts.
loca.hf21c0f1egd4a5g440fgb099gb721c5997f5a = "EULA"
loca.h9cf496a5gae80g41f4g9e8ag47703135a6a0 = "Gamma correction"
local eulaPad = node("ls.UIWidget", { Name = "Eula" }, {
    text("EULA", "Title"),
    node("Grid", {}, {
        node("ls.LSScrollViewer", { Name = "ContentScrollViewer" }, { text("End User License Agreement", "Message") }),
        text("By accepting, you agree to these terms and conditions."),
        node("TextBlock", { Name = "CurrentUser", Text = "Player", Visibility = "Collapsed" }) }),
    node("StackPanel", { Name = "AcceptPart" }, {
        prompt("AcceptBtn", "Accept", "UIAccept", nil, { CommandParameter = "OpenSensitiveSettings" }),
        prompt(nil, "Scroll", "UIScroll") }),
    node("StackPanel", {}, { prompt("ToSButton", "Terms of Service", "UIMessageBoxX"),
        prompt("PrivacyButton", "Privacy Policy", "UIMessageBoxY") }) })
canvas.children = { eulaPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Eula" and has(snapshot.title, "EULA")
    and has(snapshot.title, "By accepting, you agree"), "the pad licence is followed, its lines in its title: " .. tostring(snapshot.title))
check(find(snapshot, "Accept") and find(snapshot, "Terms of Service") and find(snapshot, "Privacy Policy")
    and find(snapshot, "Scroll") and not find(snapshot, "Player"), "its four prompts are listed, the hidden profile name is not")
fresh(); Nav.start(); tick()
check(last() == "EULA. End User License Agreement. By accepting, you agree to these terms and conditions.",
    "opening says the title and the lines, once each: " .. last())
check(quiet(), "the pad licence takes no key and presses nothing")
Nav.stop()
-- The keyboard page names a Title too (seen live 2026-12-12) but no CurrentUser: it stays the keyboard's.
canvas.children = { node("ls.UIWidget", { Name = "Eula" }, { text("EULA", "Title"), node("ls.LSButton", { Name = "AcceptBtn" }, { text("Accept") }) }) }
snapshot = assert(Host.snapshot())
check(snapshot.key == "Eula" and not snapshot.follow, "the keyboard licence is not followed")

-- GammaCalibration_c: the game puts its focus on GammaSlider; the stick moves it by 0.01.
local gammaSlider = node("ls.LSSlider", { Name = "GammaSlider", Value = 1, Minimum = 0.5, Maximum = 1.5, SmallChange = 0.01 })
local gammaPad = node("ls.UIWidget", { Name = "GammaCalibration_c" }, { node("Grid", {}, {
    text("Gamma correction"),
    node("StackPanel", {}, { node("Grid", {}, { text("Barely visible"), text("Visible"), text("Clearly visible") }),
        text("Set the slider so that the symbols' visibility matches their description."), gammaSlider }),
    node("StackPanel", { Name = "PADPrompts" }, { prompt("AcceptButton", "Accept", "UIAccept"),
        prompt(nil, "Reset", "UICreate"), prompt("CancelButton", "Cancel", "UICancel", nil, { Visibility = "Collapsed" }) }) }) })
gammaPad.props.FocusedElement = gammaSlider
canvas.children = { gammaPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "GammaCalibration" and snapshot.focusKey == "slider/GammaSlider",
    "the pad gamma page is followed, on its slider")
check(entry(snapshot, "slider/GammaSlider").label == "Gamma correction" and entry(snapshot, "slider/GammaSlider").value == "1",
    "the slider is named by the page and says its value alone, no count of 1.5")
fresh(); Nav.start(); tick()
check(has(last(), "Gamma correction, 1") and not has(last(), " of 1.5"), "opening says the slider: " .. last())
gammaSlider.props.Value = 1.01; tick()
check(last() == "1.01", "each step of the stick is heard: " .. last())
check(quiet(), "the pad gamma page takes no key and moves nothing")
Nav.stop()

-- HDRCalibration_c (with an HDR display): the focused slider, named by the line before it.
local brightness = node("ls.LSSlider", { Name = "BrightnessSlider", Value = 3, Minimum = 0, Maximum = 10, SmallChange = 0.1 })
local hdrPad = node("ls.UIWidget", { Name = "HDRCalibration_c", ContextName = "HDRCalibration" }, {
    node("Grid", { Name = "GridRoot" }, { text("Adjust until the logo is barely visible."), brightness }),
    node("StackPanel", { Name = "ControllerHints" }, { prompt("NextPhase", "Next", "UIAccept") }) })
hdrPad.props.FocusedElement = brightness
canvas.children = { hdrPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "HDRCalibration" and snapshot.focusKey == "slider/BrightnessSlider"
    and entry(snapshot, "slider/BrightnessSlider").label == "Adjust until the logo is barely visible."
    and entry(snapshot, "slider/BrightnessSlider").value == "3", "the pad HDR page follows its focused slider")
canvas.children = {}
print("graph-follow-panels: " .. checks .. " checks passed")
