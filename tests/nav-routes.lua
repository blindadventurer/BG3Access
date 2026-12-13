-- The door router (Nav.routesFrom / Nav.routeTo) on the game's own portal data: one search
-- answers every goal, and every named place of the big levels gets a door chain or is one of
-- the few islands the game reaches only by its story (checked 2026-12-12).
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
Ext = { IO = { LoadFile = function() return nil end, SaveFile = function() end },
        Utils = { MonotonicTime = function() return 0 end } }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
_G.PortalData = assert(loadfile(root .. "/lua/a11y-portaldata.lua"))()
local places = assert(loadfile(root .. "/lua/a11y-placedata.lua"))()
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()

-- A small level: A and B joined both ways, C entered from B only.
_G.PortalData.pt.TST = {
    { 10, 0, 0, 100, 0, 0, 1, 2 }, { 100, 0, 2, 10, 0, 2, 2, 1 },
    { 120, 0, 0, 300, 0, 0, 2, 3 } }
nav.myLevel = function() return "TST" end
local routes = nav.routesFrom({ 0, 0, 0 })
check(routes({ 5, 0, 0 }) == nil, "the same island needs no door")
local b = routes({ 110, 0, 0 })
check(b and b.firstIndex == 1 and b.hops == 1, "the next island is through its door")
local c = routes({ 310, 0, 0 }, { uncapped = true })
check(c and c.firstIndex == 1 and c.hops == 2, "two doors: the first is the one to walk to")
check(nav.routeTo({ 310, 0, 0 }, { 0, 0, 0 }, { uncapped = true }).firstIndex == 1, "routeTo answers as routesFrom")
check(nav.routesFrom({ 310, 0, 0 })({ 5, 0, 0 }) == nil, "no door back is no route")
nav.myLevel = function() return "WLD_Main_A" end
local first = nav.regionOf({ 280, 100, 0 }); nav.portalTables()
check(first == nav.regionOf({ 280, 100, 0 }), "a region is asked of the level now, not of the level before")

-- Every place of the big levels, at the point the places list routes to (the host's place
-- centre), asked from the island where most places stand.
_G.PlaceData = places
local host = assert(loadfile(root .. "/lua/a11y-world-host.lua"))().new()
local story = { BGO_Main_A = { WYR_Jungle_SUB = true }, CTY_Main_A = { LOW_DjinniTrap_Lamp_SUB = true },
    SCL_Main_A = { SHA_Temple_SUB_NightsongPrison = true } }
for _, level in ipairs({ "WLD_Main_A", "SCL_Main_A", "BGO_Main_A", "CTY_Main_A" }) do
    nav.myLevel = function() return level end
    local groups = host.placeGroupsOf(level)
    local count, home, from = {}, nil, nil
    for _, g in ipairs(groups) do
        local r = nav.regionOf(g.center)
        if r then count[r] = (count[r] or 0) + 1; if not home or count[r] > count[home] then home = r end end
    end
    for _, g in ipairs(groups) do if nav.regionOf(g.center) == home then from = g.center; break end end
    local routes = nav.routesFrom(from)
    local lost = {}
    for _, g in ipairs(groups) do
        local r = nav.regionOf(g.center)
        if r and r ~= home and not routes(g.center, { uncapped = true }) and not (story[level] or {})[g.id] then
            lost[#lost + 1] = g.id
        end
    end
    check(#lost == 0, level .. ": places with no door chain: " .. table.concat(lost, ", "))
end

-- The level index (found 2026-12-13: the server never wrote the "#level" line the client
-- requires, so every index was discarded since 2026-08-06): what the server writes, the client
-- reads as this level's.
do
    local saved, tick
    local entity = { Uuid = { EntityUuid = "hatch-uuid" }, Transform = { Transform = { Translate = { 1, 2, 3 } } } }
    Ext.IO.SaveFile = function(_, text) saved = text end
    Ext.Entity = { GetAllEntities = function() return { entity } end }
    Ext.Events = { Tick = { Subscribe = function(_, fn) tick = fn; return 1 end, Unsubscribe = function() end } }
    local osi = _G.Osi
    _G.Osi = { GetHostCharacter = function() return "host" end, GetTemplate = function() return "CONT_Wooden_Hatch_A_1" end }
    local server = assert(loadfile(root .. "/lua/a11y-nav-server.lua"))()
    server.levelOf = function() return "TST" end
    check(server.buildIndex(true) and tick, "the server walks the level for its index")
    tick()
    check(saved and saved:match("^#level\tTST\n"), "the index says whose level it is on its first line")
    Ext.IO.LoadFile = function() return saved end
    nav.myLevel = function() return "TST" end
    nav.index, nav.indexMiss = nil, 0
    local index = nav.levelIndex()
    check(index and index["hatch-uuid"] and index["hatch-uuid"].kind == "hatch" and index["hatch-uuid"].x == 1,
        "the client keeps the server's index for this level")
    _G.Osi = osi; Ext.Entity = nil; Ext.Events = nil
end
print("Nav routes: " .. checks .. " checks passed")
