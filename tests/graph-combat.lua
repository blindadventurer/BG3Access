-- The action bar screen (lua/a11y-graph-combat.lua) over a fake HotBar view model shaped like
-- HotBar.xaml and the live dump in docs/combat.md "The game's action bar".
local root = assert(arg[1])
local CombatGraph = assert(loadfile(root .. "/lua/a11y-graph-combat.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local ran = {}
local function cmd(name) return { Execute = function(_, arg) ran[#ran + 1] = { name, arg } end } end
local function slot(name, props)
    props = props or {}
    return { CanUse = props.canUse ~= false, HotKey = props.key, SlotType = props.type or "Spell",
        Content = { Name = name, PrototypeID = props.id or name, MainCost = props.cost, TargetingType = props.target,
            CostSummary = {}, SpellUpcast = {} } }
end
local events = {
    { EventName = "UIEndTurn", Caption = "End turn", Shortcut = "Space" },
    { EventName = "ToggleWeaponSet", Caption = "Switch weapon set", Shortcut = "F" },
    { EventName = "ToggleInventory", Caption = "Character Sheet", Shortcut = "I" },
}
local pcp = {
    KeyboardHotBars = {
        { HotBarType = "CommonHotBar", SlotList = { slot("Jump", { key = "CTRL + Z", cost = "BonusAction" }) } },
        { HotBarType = "ClassHotBar", SlotList = { slot("Sacred Flame", { cost = "Action", target = "Target" }) } },
        { HotBarType = "ItemHotBar", SlotList = { slot("Potion", { type = "Item" }) } },
        { HotBarType = "FixedSideBar", SlotList = {} },
        { HotBarType = "CustomHotBar", SlotList = {} },
    },
    Interrupts = { { Name = "Opportunity Attack", Enabled = true } },
    HasRangedSetActive = false, HotBarUnlocked = false, CanEndTurn = true,
}
local model = {
    CurrentPlayer = {
        SelectedCharacter = { EntityUUID = "tav", PlayerCharacterProperties = pcp,
            Stats = { ClassList = { { ClassDisplayName = "Cleric" } } },
            Equipment = { MeleeMainHand = { Item = { Name = "Mace" } } } },
        UIData = { InputEvents = events, MovementResourceCostPreview = { Value = 9 },
            ActionResourcesCostPreview = { { ActionResource = { Name = "Action point" }, Value = 1, MaxValue = 1 },
                { ActionResource = { Name = "Channel Divinity", Value = 1.0, MaxValue = 2.0 }, Value = 1.0 } } },
    },
    CurrentShownDeck = { HotBarType = "InvalidHotBar" }, IsShowingCustomDeck = false,
    UseSlotCommand = cmd("UseSlotCommand"), EndTurn = cmd("EndTurn"), SetCurrentShownDeckCommand = cmd("SetCurrentShownDeckCommand"),
    SetIsShowingCustomDeckCommand = cmd("SetIsShowingCustomDeckCommand"), SwitchWeaponSetCommand = cmd("SwitchWeaponSetCommand"),
    LockHotBarCommand = cmd("LockHotBarCommand"), FilterActionResourceCommand = cmd("FilterActionResourceCommand"),
    CustomEvent = cmd("CustomEvent"), UseMeleeWeaponCommand = cmd("UseMeleeWeaponCommand"),
}
-- The visible named controls; FleeButton is absent (hidden), EndTurnButton is shown.
local controls = {}
for _, name in ipairs({ "ClassIcon", "HotBarLevelUpButton", "MeleeWeapon", "MeleeToggle", "RangedToggle", "EndTurnButton", "LockHotbarButton",
    "HotbarDeckButton_Common", "HotbarDeckButton_Class", "HotbarDeckButton_Custom", "HotbarDeckButton_Passives" }) do
    local control = { Name = name, IsEnabled = true }
    -- A section tab is a ListBoxItem holding the LSButton whose Click triggers run its command.
    if name:find("^HotbarDeckButton") then control.controls = { { Type = "ls.LSButton", Name = name .. "/button" } } end
    if name == "ClassIcon" or name == "HotBarLevelUpButton" then control.Type = "ls.LSButton" end
    controls[#controls + 1] = control
end
-- The reactions line and the resource buttons (an LSButton per ActionResourcesCostPreview entry).
controls[#controls + 1] = { Name = "ReactionsLineBtn", Type = "ls.LSButton", IsEnabled = true }
controls[#controls + 1] = { Name = "ActionResourcesList", IsEnabled = true, controls = {
    { Type = "ls.LSButton", Name = "resource/button", DataContext = model.CurrentPlayer.UIData.ActionResourcesCostPreview[1] } } }
local widget = { object = { DataContext = model, controls = controls }, name = "HotBar" }
local ui = {
    read = function(o, k) if type(o) == "table" then return o[k] end end,
    text = function(v)
        if type(v) ~= "string" then return nil end
        if v:find("^h%x+g") then return "tr:" .. v:sub(1, 9) end
        return v
    end,
    walk = function(r, visit) for _, c in ipairs(r.controls or {}) do visit(c) end end,
    press = function(control) ran[#ran + 1] = { "click", control.Name }; return true end,
    translate = function(_, fallback) return fallback end,
    format = function(_, fallback, ...) return string.format(fallback, ...) end,
    speak = function() end,
}
local G = CombatGraph.new(ui)
local snapshot, bindings = G.inspect(widget)
check(snapshot, "the screen builds")
local byKey, stops, order = {}, {}, {}
for _, e in ipairs(snapshot.entries) do
    byKey[e.key] = e
    if not stops[e.stop] then stops[e.stop] = true; order[#order + 1] = e.stop end
end
check(table.concat(order, ",") == "character,weapons,actions,resources,reactions,sections,turn",
    "stops follow the bar left to right: " .. table.concat(order, ","))
-- The class icon says the game's own tooltip, the ToggleInventory caption and key, not the
-- portrait's "Double-click to centre the camera" (heard 2026-12-13).
check(byKey["character/sheet"].label == "Character Sheet, I", "the sheet button: " .. byKey["character/sheet"].label)
-- The level-up button is listed while the game shows it, after the sheet, with the game's text.
check(byKey["character/levelup"] and byKey["character/levelup"].label == "tr:he3ccedd0"
    and snapshot.entries[1].key == "character/sheet" and snapshot.entries[2].key == "character/levelup",
    "the level-up button follows the sheet")
check(byKey["character/movement"].label == "9.0 m movement", "movement left: " .. byKey["character/movement"].label)
check(byKey["weapons/MeleeWeapon"].label == "Mace" and byKey["weapons/RangedWeapon"] == nil, "only the shown weapon buttons")
check(byKey["weapons/set"].label == "Switch weapon set, F" and byKey["weapons/set"].value == false,
    "a switch takes the game's caption and shortcut")

-- Actions: a zone per bar with the game's titles; the side bar joins Common.
local jump, flame = byKey["slot/CommonHotBar/Jump"], byKey["slot/ClassHotBar/Sacred Flame"]
-- Space on an action opens the game's card: the LSTooltip on the slot's contentContainer,
-- found by the slot it is bound to (2026-11-30: Rage said "No tooltip" three times).
local jumpSlot = bindings[jump.key].slot
local card = { Name = "contentContainer", DataContext = jumpSlot, ToolTip = {} }
controls[#controls + 1] = card
check(bindings[jump.key].findTooltip and bindings[jump.key].findTooltip() == card, "an action's tooltip is its slot's own card")
table.remove(controls)
check(bindings["character/sheet"].tooltipControl and bindings["weapons/MeleeWeapon"].tooltipControl
    and bindings["sections/ClassHotBar"].tooltipControl, "the bar's buttons carry the control the game hangs their tooltip on")
check(jump.region == "zone/CommonHotBar" and flame.region == "zone/ClassHotBar", "slots carry their bar's zone")
check(snapshot.regionTitles["zone/CommonHotBar"] == "tr:haf48b625" and snapshot.regionTitles["zone/ClassHotBar"] == "Cleric",
    "zone titles are the game's tab names (class tab = class name)")
check(jump.label == "Jump, bonus action, key CTRL + Z", "slot label with the game's key: " .. jump.label)
check(byKey["slot/CustomHotBar/empty"] and byKey["slot/CustomHotBar/empty"].region == "zone/CustomHotBar",
    "the empty Custom bar is still a zone")
check(snapshot.initialKey == "slot/CommonHotBar/Jump", "focus starts on the first action")

-- Buttons run the command their click runs, and Enter reaches them: the keyboard presses only a
-- row marked activate (a11y-graph-nav), which the sections missed (heard 2026-11-30).
local unpressable
for _, row in ipairs(snapshot.entries) do
    if not row.activate and row.role ~= "Text" then unpressable = row.key end
end
check(byKey["sections/ClassHotBar"].activate and byKey["turn/EndTurnButton"].activate and not unpressable,
    "every row with a command answers Enter: " .. tostring(unpressable))
check(G.perform(bindings["turn/EndTurnButton"], "activate") and ran[#ran][1] == "EndTurn", "End turn runs EndTurn")
check(byKey["turn/EndTurnButton"].label == "End turn, Space", "End turn is the game's caption")
check(byKey["turn/FleeButton"] == nil, "a hidden button is not listed")
-- Enter on a section clicks the tab's own button: the game's Click triggers choose the command
-- and its enum parameter (a Lua string to SetCurrentShownDeckCommand was refused, 2026-11-30).
check(G.perform(bindings["sections/ClassHotBar"], "activate") and ran[#ran][1] == "click"
    and ran[#ran][2] == "HotbarDeckButton_Class/button" and not byKey["sections/ClassHotBar"].selected,
    "with every section shown no tab is selected, and Enter clicks the tab's button")
G.perform(bindings["sections/CommonHotBar"], "activate")
check(ran[#ran][2] == "HotbarDeckButton_Common/button", "another tab clicks its own button")
G.perform(bindings["sections/CustomHotBar"], "activate")
check(ran[#ran][2] == "HotbarDeckButton_Custom/button", "the Custom tab clicks its button")
check(byKey["sections/PassivesHotBar"] and not byKey["sections/PassivesHotBar"].selected,
    "Passives is selected by IsShowingPassivesDeck, not by the shown deck")
check(not byKey["options/lock"] and not stops.options, "the bar's lock and rows are not listed: they only serve the mouse and the eye")
check(byKey["reactions/1/Opportunity Attack"].value == true, "reactions with their state")
G.perform(bindings["resources/1/Action point"], "activate")
check(ran[#ran][1] == "click" and ran[#ran][2] == "resource/button",
    "a resource clicks its own button: the game's triggers filter or show all again")
-- The class icon and the reactions line are the game's buttons too (CustomEvent with a Lua
-- string opened nothing, 2026-11-30).
check(G.perform(bindings["character/sheet"], "activate") and ran[#ran][2] == "ClassIcon", "the class icon opens the sheet by its click")
check(G.perform(bindings["character/levelup"], "activate") and ran[#ran][2] == "HotBarLevelUpButton",
    "the level-up button starts the level-up by its click")
check(G.perform(bindings["reactions/1/Opportunity Attack"], "activate") and ran[#ran][2] == "ReactionsLineBtn"
    and byKey["reactions/1/Opportunity Attack"].role == "Button",
    "a reaction row opens the reactions page through the bar's reactions line")
check(byKey["resources/1/Action point"].label == "Action point, 1 of 1 left", "resource left of max, in words")
check(byKey["resources/2/Channel Divinity"].label == "Channel Divinity, 1 of 2 left",
    "the maximum from the resource itself, whole counts without a decimal: " .. byKey["resources/2/Channel Divinity"].label)
-- The filtering resource says so, as the game marks its button: the bar's filter is its Name.
model.CurrentSingleHotbarFilter = "Channel Divinity"
model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = {} }
do
    local filtered = {}
    for _, e in ipairs(G.inspect(widget).entries) do filtered[e.key] = e end
    check(filtered["resources/2/Channel Divinity"].label == "Channel Divinity, 1 of 2 left, filter on"
        and filtered["resources/1/Action point"].label == "Action point, 1 of 1 left",
        "the filtering resource row says filter on, the others do not")
end
model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil

-- The actions list follows the bar's filter (heard 2026-11-30: Class picked, all still listed).
local function slotsOf(s)
    local out = {}
    for _, e in ipairs(s.entries) do if e.stop == "actions" and e.role ~= "Text" then out[#out + 1] = e.key end end
    return table.concat(out, ",")
end
model.CurrentShownDeck = { HotBarType = "ClassHotBar" }
local filtered = assert(G.inspect(widget))
local filteredKeys = {}
for _, e in ipairs(filtered.entries) do filteredKeys[e.key] = e end
check(slotsOf(filtered) == "slot/ClassHotBar/Sacred Flame" and filteredKeys["sections/ClassHotBar"].selected,
    "a section picked lists only its actions: " .. slotsOf(filtered))
pcp.PassivesHotBar = { HotBarType = "PassivesHotBar", SlotList = { slot("Rage Passive", { type = "Passive" }) } }
model.IsShowingPassivesDeck = true
check(slotsOf(assert(G.inspect(widget))) == "slot/PassivesHotBar/Rage Passive", "Passives lists the passives deck only")
model.IsShowingPassivesDeck = false; model.CurrentShownDeck = { HotBarType = "InvalidHotBar" }
model.CurrentSingleHotbarFilter = "Action point"
model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = { slot("Sacred Flame", { cost = "Action" }) } }
local single = assert(G.inspect(widget))
check(slotsOf(single) == "slot/SingleHotBar/Sacred Flame" and single.regionTitles["zone/SingleHotBar"] == "Action point",
    "a resource filter lists the game's filtered bar under the resource's name: " .. slotsOf(single))
model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil
check(slotsOf(assert(G.inspect(widget))):find("slot/CommonHotBar/Jump", 1, true), "no filter: every bar again")

-- A slot readies its action and closes the screen.
CombatGraph.open = true
local chosen
_G.WorldUI = { combat = { chose = function(spell, name) chosen = { spell = spell, name = name } end } }
check(G.perform(bindings[jump.key], "activate") and ran[#ran][1] == "UseSlotCommand" and CombatGraph.open == false,
    "Enter on a slot readies it")
check(chosen and chosen.spell ~= "" and chosen.name, "and the combat layer remembers the choice")
_G.WorldUI = nil
-- The pad's action radial: the graph follows the slot under the stick (ActionRadials.Tag), on
-- the page the stick last moved on (HotBarList.Tag), each slot said as the bar says it.
do
    local rage = slot("Rage", { cost = "BonusAction", target = "Shout" })
    rage.Content.Description = "Enter a rage."
    local bolt = slot("Fire Bolt", { cost = "Action", target = "Target", canUse = false })
    bolt.Content.CostSummary = { { Name = "Action point", Value = 0, MaxValue = 1 } }
    local potion = slot("Potion", { type = "Item" }); potion.Content.Count = 3
    local empty = { CanUse = false, SlotType = "None" }
    local page = { ItemsSource = { rage, bolt, potion, empty } }
    local hotBarList = { Name = "HotBarList", Tag = page, SelectedIndex = 1,
        ItemsSource = { { HotBarType = "ClassHotBar" }, { HotBarType = "CommonHotBar" }, { HotBarType = "ItemHotBar" } } }
    local radialRoot = { Name = "ActionRadials", DataContext = model, Tag = bolt, controls = { hotBarList } }
    check(CombatGraph.CONTROLLER.ActionRadials == true, "the radial is a followed controller screen")
    local radial, radialBindings = G.inspect({ object = radialRoot, name = "HotBar" })
    check(radial and radial.key == "CombatRadial" and #radial.entries == 4, "the radial lists the page's slots")
    check(radial.title and not radial.title:find("Radial menu", 1, true) and radial.title:find("page 2 of 3$"),
        "the title names the page the shoulder buttons turn to, not the wheel: " .. tostring(radial and radial.title))
    check(radial.entries[1].label == "Rage, bonus action, self", "a slot is said as on the bar: " .. radial.entries[1].label)
    check(radial.entries[2].label:find("^unavailable, Fire Bolt, needs Action point, action"), "an unavailable slot says why: " .. radial.entries[2].label)
    check(radial.entries[3].label == "Potion, 3 left" and radial.entries[4].label == "", "items say how many; empty slots stay in place, silent")
    check(radial.focusKey == "radial/2" and radial.noGameFocus, "the focus is the slot under the stick")
    check(radialBindings["radial/1"].description == "Enter a rage.", "the description waits for the tooltip reader")
    check(not G.perform(radialBindings["radial/1"], "activate"), "the game uses the slot, not the graph")
    radialRoot.Tag = nil
    -- The game frees the slot the stick left: reading it again is an error (live 2026-12-03).
    setmetatable(bolt, { __index = function() error("BaseComponent whose lifetime has expired") end })
    for key in pairs(bolt) do bolt[key] = nil end
    radial = G.inspect({ object = radialRoot, name = "HotBar" })
    check(radial.focusKey == "radial/2" and radial.entries[2].label:find("^unavailable, Fire Bolt, needs Action point"),
        "between two slots the last reading stands, without touching the slot the game freed")
    hotBarList.Tag = nil; radialRoot.Tag = rage
    radial = G.inspect({ object = radialRoot, name = "HotBar" })
    check(#radial.entries == 1 and radial.focusKey == "radial/1", "without the page, the slot under the stick alone")
end
-- No game object is kept between reads: the extender ends its lifetime with the tick that
-- fetched it (2026-12-09, every read of the bar failed on a kept control). Every whole read
-- walks for the named controls; the host's refresh rule reads the bar's mark between whole
-- reads, from the live widget it hands in: what the turn spends changes it, a filter has none.
do
    local walks = 0
    local counting = setmetatable({ walk = function(r, visit)
            if r == widget.object then walks = walks + 1 end
            for _, c in ipairs(r.controls or {}) do visit(c) end
        end }, { __index = ui })
    local K = CombatGraph.new(counting)
    local first = K.inspect(widget)
    local second = K.inspect(widget)
    check(walks == 2 and #second.entries == #first.entries, "every read walks for the named controls: " .. walks .. " walks")
    local marked = K.inspect(widget)
    local before = marked.mark(widget)
    check(type(before) == "string" and marked.mark(widget) == before, "the bar has a mark, the same while nothing changes")
    local preview = model.CurrentPlayer.UIData.ActionResourcesCostPreview[1]
    preview.Value = 0
    check(marked.mark(widget) ~= before, "an action point spent changes the mark")
    preview.Value = 1
    -- The mark reads the model of the widget it is handed, not the one it was made from.
    local kept = widget.object.DataContext
    widget.object.DataContext = setmetatable({ CurrentSingleHotbarFilter = "Action point" }, { __index = kept })
    check(marked.mark(widget) == nil, "the mark reads the live widget's model")
    widget.object.DataContext = kept
    model.CurrentSingleHotbarFilter = "Action point"
    model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = { slot("Sacred Flame", { cost = "Action" }) } }
    walks = 0
    local filtered = K.inspect(widget)
    K.inspect(widget)
    check(filtered.mark == nil and marked.mark(widget) == nil and walks == 2,
        "a filtered bar has no mark and walks on every read, as before")
    model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil
end
-- A spell with variants (Knowledge of the Ages): Enter clicks the slot as for any action, but
-- the bar stays open; once the game shows the variants deck the cursor lands on the first
-- variant, Escape is the deck's own close button, and back on the bar the cursor lands on the
-- spell again. Nothing is said of its own: the cursor's move is said as any move is.
do
    local knowledge = slot("Knowledge of the Ages", { id = "Shout_KnowledgeOfTheAges", cost = "Action" })
    knowledge.Content.SpellVariants = { {}, {} }
    local classBar = pcp.KeyboardHotBars[2]
    classBar.SlotList[#classBar.SlotList + 1] = knowledge
    local K = CombatGraph.new(ui)
    CombatGraph.open = true
    local bar, keys = K.inspect(widget)
    local spellKey = "slot/ClassHotBar/Shout_KnowledgeOfTheAges"
    check(bar.landKey == nil and keys[spellKey], "the spell is an action like any")
    check(K.perform(keys[spellKey], "activate", spellKey) and CombatGraph.open == true,
        "Enter on a spell with variants keeps the bar open")
    local deck = K.inspect(widget)
    check(deck.landKey == nil, "nothing to land on before the game shows the variants")
    model.IsShowingAContainerWithVariants = true
    model.SingleHotBar = { HotBarType = "InvalidHotBar", SlotList = {
        slot("Knowledge of the Ages: Charisma", { id = "Shout_KnowledgeOfTheAges_Charisma" }),
        slot("Knowledge of the Ages: Wisdom", { id = "Shout_KnowledgeOfTheAges_Wisdom" }) } }
    local close = { Name = "CloseFilterBtn", Type = "ls.LSButton", IsEnabled = true }
    controls[#controls + 1] = close
    local shown, shownKeys = K.inspect(widget)
    local listed = {}
    for _, e in ipairs(shown.entries) do if e.stop == "actions" then listed[#listed + 1] = e.key end end
    check(#listed == 2 and shown.landKey == "slot/SingleHotBar/Shout_KnowledgeOfTheAges_Charisma",
        "the variants are the actions, and the cursor lands on the first: " .. tostring(shown.landKey))
    check(shown.regionTitles["zone/SingleHotBar"] == nil, "the variants carry no title of their own")
    check(K.inspect(widget).landKey == nil, "it lands once; the player walks on from there")
    -- A variant is an action: Enter readies it and the bar closes for aiming, though the deck is
    -- still open (2026-12-09: the open deck was taken for a spell with variants, and every
    -- variant put the cursor back on the first).
    local variantKey = "slot/SingleHotBar/Shout_KnowledgeOfTheAges_Wisdom"
    check(K.perform(shownKeys[variantKey], "activate", variantKey) and CombatGraph.open == false
        and K.inspect(widget).landKey == nil, "Enter on a variant readies it and closes the bar")
    CombatGraph.open = true
    check(shown.back == "closeVariants" and K.perform(shownKeys.closeVariants, "activate") and ran[#ran][2] == "CloseFilterBtn",
        "Escape presses the deck's own close button")
    table.remove(controls)
    model.IsShowingAContainerWithVariants = nil; model.SingleHotBar = nil
    local back = K.inspect(widget)
    check(back.landKey == spellKey and back.back == "close", "back on the bar, the cursor lands on the spell again")
    table.remove(classBar.SlotList)
end
print("Graph combat: " .. checks .. " action bar layout and command checks passed")
