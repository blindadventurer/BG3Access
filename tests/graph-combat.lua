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
            ActionResourcesCostPreview = { { ActionResource = { Name = "Action point" }, Value = 1, MaxValue = 1 } } },
    },
    CurrentShownDeck = { HotBarType = "ClassHotBar" }, IsShowingCustomDeck = false,
    UseSlotCommand = cmd("UseSlotCommand"), EndTurn = cmd("EndTurn"), SetCurrentShownDeckCommand = cmd("SetCurrentShownDeckCommand"),
    SetIsShowingCustomDeckCommand = cmd("SetIsShowingCustomDeckCommand"), SwitchWeaponSetCommand = cmd("SwitchWeaponSetCommand"),
    LockHotBarCommand = cmd("LockHotBarCommand"), FilterActionResourceCommand = cmd("FilterActionResourceCommand"),
    CustomEvent = cmd("CustomEvent"), UseMeleeWeaponCommand = cmd("UseMeleeWeaponCommand"),
}
-- The visible named controls; FleeButton is absent (hidden), EndTurnButton is shown.
local controls = {}
for _, name in ipairs({ "ClassIcon", "MeleeWeapon", "MeleeToggle", "RangedToggle", "EndTurnButton", "LockHotbarButton",
    "HotbarDeckButton_Common", "HotbarDeckButton_Class", "HotbarDeckButton_Custom" }) do
    controls[#controls + 1] = { Name = name, IsEnabled = true }
end
local widget = { object = { DataContext = model, controls = controls }, name = "HotBar" }
local ui = {
    read = function(o, k) if type(o) == "table" then return o[k] end end,
    text = function(v)
        if type(v) ~= "string" then return nil end
        if v:find("^h%x+g") then return "tr:" .. v:sub(1, 9) end
        return v
    end,
    walk = function(r, visit) for _, c in ipairs(r.controls) do visit(c) end end,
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
check(table.concat(order, ",") == "character,weapons,actions,resources,reactions,sections,turn,options",
    "stops follow the bar left to right: " .. table.concat(order, ","))
check(byKey["character/movement"].label == "9.0 m movement", "movement left: " .. byKey["character/movement"].label)
check(byKey["weapons/MeleeWeapon"].label == "Mace" and byKey["weapons/RangedWeapon"] == nil, "only the shown weapon buttons")
check(byKey["weapons/set"].label == "Switch weapon set, F" and byKey["weapons/set"].value == false,
    "a switch takes the game's caption and shortcut")

-- Actions: a zone per bar with the game's titles; the side bar joins Common.
local jump, flame = byKey["slot/CommonHotBar/Jump"], byKey["slot/ClassHotBar/Sacred Flame"]
check(jump.region == "zone/CommonHotBar" and flame.region == "zone/ClassHotBar", "slots carry their bar's zone")
check(snapshot.regionTitles["zone/CommonHotBar"] == "tr:haf48b625" and snapshot.regionTitles["zone/ClassHotBar"] == "Cleric",
    "zone titles are the game's tab names (class tab = class name)")
check(jump.label == "Jump, bonus action, key CTRL + Z", "slot label with the game's key: " .. jump.label)
check(byKey["slot/CustomHotBar/empty"] and byKey["slot/CustomHotBar/empty"].region == "zone/CustomHotBar",
    "the empty Custom bar is still a zone")
check(snapshot.initialKey == "slot/CommonHotBar/Jump", "focus starts on the first action")

-- Buttons run the command their click runs.
check(G.perform(bindings["turn/EndTurnButton"], "activate") and ran[#ran][1] == "EndTurn", "End turn runs EndTurn")
check(byKey["turn/EndTurnButton"].label == "End turn, Space", "End turn is the game's caption")
check(byKey["turn/FleeButton"] == nil, "a hidden button is not listed")
G.perform(bindings["sections/ClassHotBar"], "activate")
check(ran[#ran][1] == "SetCurrentShownDeckCommand" and ran[#ran][2] == "InvalidHotBar" and byKey["sections/ClassHotBar"].selected,
    "the shown tab is selected; clicking it again shows every section")
G.perform(bindings["sections/CommonHotBar"], "activate")
check(ran[#ran][2] == "CommonHotBar", "another tab shows its section")
G.perform(bindings["sections/CustomHotBar"], "activate")
check(ran[#ran][1] == "SetIsShowingCustomDeckCommand" and ran[#ran][2] == true, "the Custom tab toggles the custom deck")
check(byKey["options/lock"].value == true and byKey["options/lock"].role == "TickBox", "the bar lock is a checkbox, locked")
check(byKey["reactions/1/Opportunity Attack"].value == true, "reactions with their state")
G.perform(bindings["resources/1/Action point"], "activate")
check(ran[#ran][1] == "FilterActionResourceCommand", "a resource filters the bar")
check(byKey["resources/1/Action point"].label == "Action point, 1/1", "resource left of max")

-- A slot readies its action and closes the screen.
CombatGraph.open = true
check(G.perform(bindings[jump.key], "activate") and ran[#ran][1] == "UseSlotCommand" and CombatGraph.open == false,
    "Enter on a slot readies it")
print("Graph combat: " .. checks .. " action bar layout and command checks passed")
