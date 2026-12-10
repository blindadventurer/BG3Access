local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
LootGraph = assert(loadfile(root .. "/lua/a11y-graph-loot.lua"))()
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
local now, published, queue, spoken = 0, nil, {}, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return handle end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true } }
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name) return o.props[name] ~= nil, o.props[name] end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.Activate() error("loot must not click controls") end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; nav.tick() end
local function key(nav, value)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value }
    tick(nav)
end

local executed = {}
local function command(name, refuse)
    local cmd = node("ls.DelegateCommand")
    function cmd:CanExecute(parameter) return not refuse end
    function cmd:Execute(parameter) executed[#executed + 1] = { name = name, parameter = parameter } end
    return node("ls.VMCommand", { ActionCommand = cmd })
end
local function item(name, extra)
    local props = { Name = name, Count = 1 }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
local potion = item("Potion of Healing", { Count = 3, EntityUUID = "p-1", Gold = 50,
    Description = "Drink to heal.", Stats = node("Stats", { Weight = node("W", { Value = 0.5 }) }) })
local dagger = item("Dagger", { EntityUUID = "d-1", IsStolen = true })
local slots = { node("ls.VMInventorySlot", { Index = 0, Object = potion }),
    node("ls.VMInventorySlot", { Index = 1 }),
    node("ls.VMInventorySlot", { Index = 2, Object = dagger }) }
local body = node("ls.Character", { Name = "Dead Imp", LootInventory = node("Inv", { Slots = slots }) })
local bag = node("ls.Item", { Name = "Pouch", LootInventory = node("Inv", { Slots = {} }) })
local opened = { body }
local model = node("gui::DCContainerInventory", {
    CurrentPlayer = node("Player", { ContainerInventoryList = opened }),
    TakeItemCommand = command("take"), TakeAllAndCloseCommand = command("all") })
local widget = node("ls.UIWidget", { Name = "ContainerWidget", ContextName = "ContainerInventory", DataContext = model })
local hotbar = node("ls.UIWidget", { Name = "HotBar" }, { node("ls.LSButton", { Name = "slot" }) })
canvas.children = { hotbar, widget }

local snapshot = assert(Host.snapshot())
check(snapshot.key == "Loot" and snapshot.title == "Dead Imp", "loot window recognized over the HUD, titled by its container")
check(entry(snapshot, "item/1/p-1").label == "Potion of Healing, quantity 3", "stack count spoken")
check(entry(snapshot, "item/1/d-1").label == "Dagger, stolen", "stolen item marked")
check(#snapshot.entries == 3, "empty slots are skipped")
check(snapshot.initialKey == "item/1/p-1", "focus starts on the first item")
check(entry(snapshot, "takeAll").stop == "actions", "Take all is its own group")
local page = Host.tooltip(snapshot.context, "item/1/p-1")
local lines = {}
for _, line in ipairs(page and page.lines or {}) do lines[#lines + 1] = line.text end
local described = table.concat(lines, " ")
check(described:find("Drink to heal.", 1, true) and described:find("50", 1, true) and described:find("0.5", 1, true),
    "Space reads description, value and weight")

check(Host.perform(snapshot.context, "item/1/d-1", "focus"), "focusing an item needs no control")
check(#executed == 0, "browsing takes nothing")
check(Host.perform(snapshot.context, "item/1/d-1", "activate"), "Enter takes the item")
check(executed[1].name == "take" and executed[1].parameter == dagger, "TakeItemCommand receives the item view model")
check(Host.perform(snapshot.context, "takeAll", "activate") and executed[2].name == "all"
    and executed[2].parameter == nil, "Take all runs TakeAllAndCloseCommand")
model.props.TakeItemCommand = command("take", true)
snapshot = assert(Host.snapshot())
check(not Host.perform(snapshot.context, "item/1/p-1", "activate") and #executed == 2, "a refused command is not executed")
model.props.TakeItemCommand = command("take")
snapshot = assert(Host.snapshot())
local stale = snapshot.context
slots[1].props.Object = nil
check(not Host.perform(stale, "item/1/p-1", "activate"), "a stale view is rejected after an item leaves")

opened[2] = bag
snapshot = assert(Host.snapshot())
check(snapshot.title == "Loot" and snapshot.stopTitles["container/2"] == "Pouch", "several containers get their own groups")
check(entry(snapshot, "empty/2").label == "Empty", "an empty container says so")

opened[2] = nil
slots[1].props.Object = potion
local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(spoken[#spoken]:find("Dead Imp", 1, true) and spoken[#spoken]:find("Potion of Healing", 1, true),
    "opening announces container and first item")
local keys = {}
for _, k in ipairs(published.keys) do keys[k] = true end
check(not keys.ESCAPE, "Escape stays with the game, which closes the window")
key(nav, "DOWN")
check(spoken[#spoken]:find("Dagger", 1, true), "Down moves to the next item")
key(nav, "RETURN")
check(executed[#executed].parameter == dagger, "Enter on the focused item takes it")
slots[3].props.Object = nil
tick(nav)
check(not spoken[#spoken]:find("Dagger", 1, true), "focus moves off a taken item")
-- One refresh rule for both devices (a11y-graph-host H.snapshot). With no key for a while, a scan
-- whose mark (the item in each slot) is unchanged keeps the last read; a change the mark does not
-- cover waits for the reread a second after the last whole read; an item leaving, or a key, reads
-- the window whole at once.
for _ = 1, 12 do tick(nav) end
now = now + 1000
local whole = assert(Host.snapshot())
now = now + 100
check(Host.snapshot() == whole, "an unchanged window keeps its last read")
potion.props.Count = 4
now = now + 100
check(Host.snapshot() == whole, "a count changed in place waits for the reread")
now = now + 900
local reread = assert(Host.snapshot())
check(reread ~= whole and entry(reread, "item/1/p-1").label == "Potion of Healing, quantity 4", "and is heard within a second")
key(nav, "UP")
check(Host.snapshot() ~= reread, "a key reads the window whole")
for _ = 1, 5 do tick(nav) end
local settled = assert(Host.snapshot())
now = now + 100
check(Host.snapshot() == settled, "and once the key has settled the read is kept again")
slots[1].props.Object = nil
now = now + 100
check(not entry(assert(Host.snapshot()), "item/1/p-1"), "an item taken by the game changes the mark and is read at once")
slots[1].props.Object = potion; potion.props.Count = 3

opened[1] = nil
check(not Host.snapshot(), "a closed loot list releases input")
-- The keyboard pickpocket page (Pickpocket.xaml): the victim's items, each taken with its slot as
-- a double click does, the difficulty, Steal and Close.
local ring = item("Ring", { EntityUUID = "r-1" })
local ringSlot = node("ls.VMInventorySlot", { Index = 0, Object = ring })
local pickModel = node("ls.DCPickpocket", { DifficultyCheck = 15, TakeItemCommand = command("steal"),
    Container = node("ls.Character", { Name = "Mattis", Inventory = node("Inv", { Slots = { ringSlot } }) }) })
local steal = node("ls.LSButton", { Name = "StealBtn", IsEnabled = true }, { node("TextBlock", { Text = "Steal" }) })
local close = node("ls.LSButton", { Name = "CloseBtn" })
local pickPage = node("ls.UIWidget", { Name = "Pickpocket", ContextName = "Pickpocket", DataContext = pickModel },
    { node("ListBox", { Name = "inventoryListBox" }), steal, close })
canvas.children = { hotbar, pickPage }
snapshot = assert(Host.snapshot())
check(snapshot.key == "Pickpocket" and snapshot.title == "Mattis" and entry(snapshot, "item/r-1").label == "Ring",
    "the keyboard pickpocket page is the container reader's, titled by the victim")
check(entry(snapshot, "difficulty").label == "Difficulty: 15" and snapshot.back == "button/CloseBtn",
    "it says the difficulty, and Escape closes it")
local before = #executed
check(Host.perform(snapshot.context, "item/r-1", "activate") and executed[before + 1].name == "steal"
    and executed[before + 1].parameter == ringSlot, "Enter takes the item, the slot passed as a double click passes it")
print("graph-loot: " .. checks .. " checks passed")
