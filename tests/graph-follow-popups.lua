-- Following the game's popups on the pad: the reaction prompt (ReactionDecisionPopup_c), the
-- quick menu (ShortcutsMenu_c, x:Name shortcutsMenu, ContextName GameMenu) and the spell
-- variants fly-out (SelectionFlyOut_c). The trees use the names in the game's XAML. On a
-- followed screen the graph must never press, focus, scroll or take a key.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
ReactionGraph = assert(loadfile(root .. "/lua/a11y-graph-reaction.lua"))()
CombatGraph = assert(loadfile(root .. "/lua/a11y-graph-combat.lua"))()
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
local loca = {}
local now, published, queue, spoken = 0, nil, {}, {}
local driven = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return loca[handle] or handle end } }
Lang = { t = function(key, fallback) return fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true, PartyLine_c = true } }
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
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl", "OpenContextMenu" }) do
    Ext.Graph[name] = function(o) driven[#driven + 1] = { name = name, object = o }; return true end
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
local function quiet() return published == nil and #driven == 0 end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local function fresh() spoken, driven = {}, {} end
-- The controller HUD stays up under every popup; its portraits are buttons.
local partyLine = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine" }, { prompt("Portrait") })

-- ReactionDecisionPopup_c: the game's cursor walks the reactions and the spell being cast.
local shadowheart = node("ls.Character", { Name = "Shadowheart" })
local shieldDc = node("ls.VMInterruptDecision", { Id = "Shield", Enabled = true, Decision = "Ask" })
local rebukeDc = node("ls.VMInterruptDecision", { Id = "Rebuke", Enabled = true, Decision = "Ask" })
local shield = node("ls.LSButton", { Name = "FocusableContent", DataContext = shieldDc },
    { text("Shield", "Name"), text("Cost:", "CostTxt"), text("Free", "CostFreeTxt") })
local rebuke = node("ls.LSButton", { Name = "FocusableContent", DataContext = rebukeDc }, { text("Hellish Rebuke", "Name") })
local person = node("StackPanel", { Name = "InterruptorRoot", DataContext = node("ls.VMInterruptor", { Character = shadowheart }) },
    { node("StackPanel", { Name = "InterruptorList" }, { node("ItemsControl", {}, { shield, rebuke }) }) })
local sourceSpell = node("ls.LSNineSliceImage", { Name = "SourceSpell" }, { text("Fire Bolt", "Name") })
local eventRoot = node("StackPanel", { Name = "EventRoot" }, {
    text("Reaction"), text("Imp casts Fire Bolt at Shadowheart.", "ReactionTypeText"), sourceSpell,
    text("Choose a reaction.", "ReactionCTAText"),
    node("ScrollViewer", {}, { node("StackPanel", {}, { node("ContentPresenter", { Name = "MainPlayer" }, { person }) }) }) })
local selectBtn = prompt("SelectBtn", "Select", "UIAccept")
local confirmBtn = prompt("ConfirmReactionsBtn", "Confirm selection", "UITakeAll", { IsEnabled = false })
local prompts = node("StackPanel", { Name = "ButtonPrompts" }, { selectBtn, confirmBtn,
    prompt("ToggleTooltips", "Tooltips (off)", "UIShowInfo"), prompt("SkipReactionsBtn", "Skip all", "UICancel") })
local reactionRoot = node("Grid", { Name = "Root", Visibility = "Collapsed" }, {
    node("StackPanel", { Name = "WaitingSpinner", Visibility = "Collapsed" }, { text("", "WaitPlayerLabel") }),
    node("Grid", { Name = "ReactionPanel" }, { node("DockPanel", { Name = "SideDock" }, {
        node("ItemsControl", { Name = "EventsList" }, { node("ContentPresenter", {}, { eventRoot }) }) }), prompts }) })
local reactionPad = node("ls.UIWidget", { Name = "ReactionDecisionPopup_c", ContextName = "ReactionDecision" }, { reactionRoot })
canvas.children = { partyLine, reactionPad }
check(Host.snapshot() == nil, "a hidden controller reaction prompt claims nothing")
reactionRoot.props.Visibility = "Visible"
reactionPad.props.FocusedElement = shield
local s = assert(Host.snapshot())
check(s.follow and s.key == "Reaction" and s.modal and s.title == "Choose a reaction.",
    "the pad's reaction prompt is followed over the HUD, titled by the game")
check(s.focusKey == "react/1/1/Shield", "the game's focus is on its first reaction: " .. tostring(s.focusKey))
check(entry(s, "react/1/1/Shield").label == "Shadowheart: Shield" and entry(s, "react/1/1/Shield").value == "Cost:, Free",
    "a reaction names who reacts, with what, and its cost")
check(entry(s, "event/1/spell").label == "Fire Bolt", "the spell being reacted to is a place of its own")
check(entry(s, "button/ConfirmReactionsBtn").value == "Y" and entry(s, "button/ConfirmReactionsBtn").enabled == false
    and entry(s, "button/SkipReactionsBtn").value == "B" and entry(s, "button/SelectBtn").value == "A",
    "the prompts carry the pad's buttons")
check(not entry(s, "react/1/1/Shield").activate and not entry(s, "button/SkipReactionsBtn").activate,
    "nothing on the pad's prompt is the graph's to press")
fresh(); Nav.start(); tick()
check(has(last(), "Choose a reaction.") and has(last(), "Shadowheart: Shield"), "opening says the prompt and the reaction: " .. last())
reactionPad.props.FocusedElement = rebuke; tick()
check(has(last(), "Hellish Rebuke") and not has(last(), "Choose a reaction."), "the game's next reaction is said alone: " .. last())
reactionPad.props.FocusedElement = sourceSpell; tick()
check(has(last(), "Fire Bolt"), "the focus on the source spell names it")
-- A choice is the game's: Decision Use; the confirm prompt comes alive. The prompt is not said again.
reactionPad.props.FocusedElement = shield; tick()
local before = #spoken
shieldDc.props.Decision = "Use"; confirmBtn.props.IsEnabled = true; tick()
check(#spoken == before + 1 and has(last(), "selected") and not has(last(), "Choose a reaction."),
    "choosing says the state only: " .. last())
check(quiet(), "no key taken, nothing pressed")
Nav.stop()
reactionRoot.props.Visibility = "Collapsed"
check(Host.snapshot() == nil, "answered, the prompt is gone")

-- ShortcutsMenu_c: ContextName GameMenu, x:Name shortcutsMenu. Its items are named by Tag only;
-- the game writes the pointed one's caption and description beside the wheel.
loca.hf76cbcb4g83ddg49d3gb01cgd00359f84713 = "Character sheet"
loca.h54a9edbag9cf2g4f2egb188g1431d56c3159 = "Long rest"
loca.h7c93a57bga2c1g42f2gaf44g494414ff2f56 = "Map"
local sheetItem = node("ls.LSRadialListItem", { Name = "ShortCutCharacterSheet", Tag = "CharacterSheet" })
local restItem = node("ls.LSRadialListItem", { Name = "LongRestItem", Tag = "LongRest", IsEnabled = false })
local mapItem = node("ls.LSRadialListItem", { Tag = "Map" })
local menuRadial = node("ls.Radial", { Name = "MenuRadial" }, { node("Canvas", { Name = "PART_ContentHolder" }, { sheetItem, restItem, mapItem }) })
local actionTitle, actionText = text("", "ActionTitle"), text("", "Description")
local quick = node("ls.UIWidget", { Name = "shortcutsMenu", ContextName = "GameMenu" }, { node("Grid", { Name = "BackgroundCover" }, {
    node("Grid", { Name = "RadialResizer" }, { menuRadial }),
    node("StackPanel", { Name = "shortCutInfo" }, { actionTitle, actionText }),
    node("StackPanel", { Name = "ButtonHintContainer" }, { prompt("MenuButton", "Select", "UIAccept", { IsEnabled = false }),
        prompt("QuickSave", "Quicksave", "UIMessageBoxY"), node("ls.LSButton", { Name = "QuickLoad", Tag = "Quickload" }),
        prompt("PingButton", "Ping", "JumpToFromTab", { Visibility = "Collapsed" }), prompt("CancelButton", "Back", "UICancel") }) }) })
canvas.children = { partyLine, quick }
s = assert(Host.snapshot())
check(s.follow and s.key == "QuickMenu" and s.title == "Quick menu", "the quick menu is followed over the HUD")
check(entry(s, "quick/CharacterSheet").label == "Character sheet" and entry(s, "quick/LongRest").enabled == false,
    "each item is named by the game's own caption, and a closed one is unavailable")
check(entry(s, "button/QuickSave").value == "Y" and entry(s, "button/QuickLoad").value == "hold X"
    and entry(s, "button/CancelButton").value == "B" and not entry(s, "button/PingButton"), "the prompts carry their buttons")
fresh(); Nav.start(); tick()
check(has(last(), "Quick menu"), "opening says the quick menu")
menuRadial.props.SelectedItem = mapItem
actionTitle.props.Text, actionText.props.Text = "Map", "Open the map."
tick()
check(last() == "Map, 3 of 3", "the stick on an item says it and its place: " .. last())
s = assert(Host.snapshot())
check(s.focusKey == "quick/Map", "the item under the stick is the cursor")
menuRadial.props.SelectedItem = nil
local before = #spoken
tick()
check(#spoken == before, "the stick at rest leaves the last item standing, unsaid")
now = now + 2000
s = assert(Host.snapshot())
check(s.focusKey ~= "quick/Map", "a moment later it is let go, so the menu opened again does not start on it")
check(quiet(), "the quick menu took no key and drove nothing")
Nav.stop()
-- The d-pad steps the wheel: the reader sets the pointed index as the stick would, and the
-- game keeps it; every other press stays the game's.
s = assert(Host.snapshot())
check(s.padStep == "quick/step", "the quick menu offers the d-pad a step")
local setIndex
local realSet = Ext.Graph.SetControlValue
Ext.Graph.SetControlValue = function(o, name, value)
    if o == menuRadial and name == "SelectedIndex" then setIndex = value; menuRadial.props.SelectedIndex = value; return true end
    return false
end
menuRadial.props.SelectedIndex = -1
check(Host.perform(s.context, "quick/step", "step", 1) and setIndex == 0, "from rest, on goes to the first item")
check(Host.perform(s.context, "quick/step", "step", -1) and setIndex == 2, "back from the first wraps to the last")
check(Host.perform(s.context, "quick/step", "step", 1) and setIndex == 0, "on from the last wraps to the first")
check(not Host.perform(s.context, "quick/CharacterSheet", "activate"), "the game still performs every other press")
check(not Host.perform(s.context, "quick/step", "activate"), "the step is no press")
Ext.Graph.SetControlValue, menuRadial.props.SelectedIndex = realSet, nil

-- SelectionFlyOut_c: the variants of a spell, opened from the radial, which stays up below it.
local function slot(name, extra)
    local props = { CanUse = true, SlotType = "Spell", Content = node("ls.VMCharacterAction", { Name = name, MainCost = "Action",
        CostSummary = {}, SpellUpcast = {} }) }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMHotBarSlot", props)
end
local orb = slot("Chromatic Orb")
local acid, cold = slot("Chromatic Orb: Acid"), slot("Chromatic Orb: Cold", { CanUse = false })
local group = node("ls.VMSlotGroup", { Title = "", ObjectCollection = { acid, cold } })
local acidCell = node("ls.LSListBoxItem", { DataContext = acid })
local options = node("ls.LSListBox", { Name = "OptionsContainer", LocalFocus = acidCell }, { acidCell })
local flyModel = node("ls.DCSelectionFlyOut", { ObjectCollectionList = { group },
    ParentControl = node("ls.LSRadialListItem", { DataContext = orb }) })
local fly = node("ls.UIWidget", { Name = "SelectionFlyOut_c", ContextName = "SelectionFlyOut", DataContext = flyModel },
    { node("Grid", {}, { node("ls.LSSelectionFlyOut", {}, { options }) }) })
local radial = node("ls.UIWidget", { Name = "ActionRadials", ContextName = "HotBar", Tag = orb },
    { node("ls.LSListBox", { Name = "HotBarList", Tag = node("ls.PageView", { ItemsSource = { orb } }) }) })
canvas.children = { partyLine, radial, fly }
s = assert(Host.snapshot())
check(s.follow and s.key == "CombatFlyOut" and s.title == "Chromatic Orb", "the fly-out is followed over the radial, named by its spell")
check(s.focusKey == "variant/1/1" and entry(s, "variant/1/1").label == "Chromatic Orb: Acid, action",
    "the variant the game is on is the cursor")
check(has(entry(s, "variant/1/2").label, "unavailable"), "a variant that cannot be cast says so")
fresh(); Nav.start(); tick()
check(has(last(), "Chromatic Orb") and has(last(), "Acid"), "opening says the spell and the variant: " .. last())
options.props.LocalFocus = node("ls.LSListBoxItem", { DataContext = cold }); tick()
check(has(last(), "Cold") and has(last(), "2 of 2"), "the game's next variant is said with its place: " .. last())
check(quiet(), "the fly-out took no key and drove nothing")
Nav.stop()

print("graph-follow-popups: " .. checks .. " checks passed")
