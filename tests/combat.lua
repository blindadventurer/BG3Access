local root = assert(arg[1])
local function module(name) return assert(loadfile(root .. "/lua/" .. name .. ".lua"))() end
local Combat, Keys, Core, Audio = module("a11y-combat"), module("a11y-world-keys"), module("a11y-world"), module("a11y-world-audio")
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- A fake game: the state, the readied action and the preview are plain tables.
local function fixture()
    local f = { clock = 0, spoken = {}, queued = {}, aimed = {}, used = {}, cancelled = 0, hud = 0,
        lines = {}, logCount = 0 }
    f.state = { inCombat = false, acting = {}, actor = { name = "Tav", health = { hp = 20, max = 30 } },
        resources = { action = 1, bonus = 1, reaction = 1, movement = 9 } }
    f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {},
        advantages = { "Hidden" }, disadvantages = {}, modifiers = {} }
    local host = {
        time = function() return f.clock end,
        translate = function(_, fallback) return fallback end,
        format = function(_, fallback, ...) return string.format(fallback, ...) end,
        speak = function(text, interrupt)
            f.spoken[#f.spoken + 1] = text
            if not interrupt then f.queued[#f.queued + 1] = text end
        end,
        state = function() return f.state end,
        order = function() return f.order or {} end,
        nearestEnemy = function() return { name = "Imp", distance = 4 } end,
        armed = function() return f.armed end,
        preview = function() return f.preview end,
        aim = function(entity) f.aimed[#f.aimed + 1] = entity or false end,
        hover = function(entity) f.hovered = entity end,
        useOn = function(entity) f.used[#f.used + 1] = entity; return true end,
        useAt = function(point) f.used[#f.used + 1] = point; return true end,
        cancel = function() f.cancelled = f.cancelled + 1; f.armed = nil; return true end,
        logSince = function(seen)
            local fresh = {}
            if seen then for i = seen + 1, #f.lines do fresh[#fresh + 1] = f.lines[i] end end
            return #f.lines, fresh
        end,
        logLines = function() return f.lines end,
        openHud = function() f.hud = f.hud + 1; return true end,
    }
    f.combat = Combat.new(host)
    function f.tick(dt) f.clock = f.clock + (dt or 0.25); f.combat.tick() end
    function f.last() return f.spoken[#f.spoken] or "" end
    return f
end

-- Fight start, then the player's turn with what is left, queued (not interrupting).
local f = fixture()
f.lines = { "old 1", "old 2" }
f.tick()
f.state.inCombat = true; f.state.acting = { "Tav" }; f.state.myTurn = true
f.tick()
check(f.queued[1] == "Combat", "a fight starting is announced: " .. tostring(f.queued[1]))
check(f.queued[2] == "Your turn, Tav, action, bonus action, reaction, 9 m movement",
    "the player's turn names what is left: " .. tostring(f.queued[2]))
f.tick()
check(#f.queued == 2, "the same turn is not announced again")
f.state.acting = { "Tav", "Shadowheart" }; f.tick()
check(f.queued[3] == "Your turn: Tav, Shadowheart. Tav: action, bonus action, reaction, 9 m movement",
    "a shared party turn names everyone in it: " .. tostring(f.queued[3]))
table.remove(f.queued, 3)
f.state.partyTurn = true; f.state.myTurn = false; f.state.acting = { "Shadowheart" }; f.tick()
check(f.queued[3] == "Your turn: Shadowheart", "after the selected one ends its turn, who is left: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.partyTurn = nil
f.state.acting = { "Imp" }; f.state.myTurn = false; f.state.actingEnemy = true
f.tick()
check(f.queued[3] == "Imp's turn, enemy", "another combatant's turn: " .. tostring(f.queued[3]))

-- The combat log: the first read is a baseline; new lines queue in order.
f.tick()
check(#f.queued == 3, "lines already in the log when it is first read are not spoken")
f.lines[#f.lines + 1] = "Imp hits Tav for 4"
f.lines[#f.lines + 1] = "Tav is bleeding"
f.tick()
check(f.queued[4] == "Imp hits Tav for 4" and f.queued[5] == "Tav is bleeding", "new log lines queue in order")
for i = 1, 20 do f.lines[#f.lines + 1] = "refill " .. i end
f.tick()
check(#f.queued == 5, "a refill burst after loading is not read out")
check(f.combat.action("combatLog") and f.last() == "refill 20", "L reads the newest line")
f.combat.action("combatLog")
check(f.last() == "refill 19", "L again goes one older")
f.combat.action("combatLogNewer"); f.combat.action("combatLogNewer")
check(f.last():find("^Newest line"), "Shift+L stops at the newest line: " .. f.last())

-- Readying an action, aiming through the scanner, the delayed preview, details, use.
f.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }
f.tick()
check(f.last() == "Aiming Main Hand Attack", "readying announces what is aimed: " .. f.last())
local imp = { id = "imp", entity = "IMP", name = "Imp", kind = "enemies", position = { 1, 0, 1 } }
f.combat.review(imp)
check(f.aimed[#f.aimed] == "IMP", "a reviewed creature is aimed at")
f.tick(0.05)
check(f.last():find("^Aiming"), "the preview waits for the game to rebuild it")
f.tick(0.1)
check(f.last() == "85% to hit, 2 to 7 damage", "the preview follows the name: " .. f.last())
check(f.combat.action("aimDetails") and f.last() == "Main Hand Attack, Imp, 85% to hit, advantage: Hidden, 2 to 7 damage",
    "O gives the breakdown: " .. f.last())
f.preview = { canExecute = false, info = { "Out of range" }, hit = 0, min = 0, max = 0 }
f.combat.review(imp); f.tick(0.2)
check(f.last() == "Out of range", "a refused preview gives the game's reason: " .. f.last())
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Not your turn",
    "a turn that is not ours refuses use: " .. f.last())
f.state.myTurn = true; f.state.actingEnemy = false; f.state.acting = { "Tav" }
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Out of range",
    "I with a refused preview says the game's reason and does not click: " .. f.last())
local refused = f.preview -- restored for the attack checks below
f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {} }
check(f.combat.action("interactReview", { item = imp }) and f.used[1] == "IMP",
    "I uses the readied action on the aimed creature")
check(f.last() == "Main Hand Attack on Imp", "use is confirmed: " .. f.last())
check(f.aimed[#f.aimed] == "IMP" and f.combat.status().aim == "Imp", "the aim stays for another attack")
local imp2 = { id = "imp2", entity = "IMP2", name = "Imp 2", kind = "enemies" }
check(f.combat.action("interactReview", { item = imp2 }) and f.last() == "No target", "I on a creature not aimed at asks for one")
check(f.combat.action("interactCursor", { cursor = { 1, 2, 3 } }) and f.used[2][3] == 3,
    "Enter uses the readied action at the cursor")
f.combat.review({ id = "door", entity = "DOOR", name = "Door", kind = "doors" })
check(f.aimed[#f.aimed] == false, "objects are not aimed at")
check(f.combat.action("move", {}) and f.cancelled == 1 and f.last() == "Action cancelled", "Backspace cancels the readied action")
f.tick()
check(not f.combat.status().armed, "after cancel nothing is readied")

-- I on an enemy with nothing readied attacks it; on anyone else the world interacts.
f.preview = refused
local usedBefore = #f.used
check(f.combat.action("interactReview", { item = imp2 }) and f.hovered == "IMP2" and #f.used == usedBefore,
    "I on an enemy with nothing readied hovers it first")
f.tick(0.2)
check(#f.used == usedBefore and f.last() == "Out of range", "the game's reason instead of a dead click: " .. f.last())
f.preview = { canExecute = true, hit = 70, min = 1, max = 8, info = {} }
f.combat.action("interactReview", { item = imp2 }); f.tick(0.2)
check(f.used[#f.used] == "IMP2" and f.last() == "Attacking Imp 2", "then it clicks: " .. f.last())
f.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }; f.tick(0.25)
check(f.last() == "Attacking Imp 2" and not f.combat.status().armed, "the game readying its attack under that hover is not aiming")
f.armed = nil; f.clock = f.clock + 2; f.tick()
check(f.combat.action("interactReview", { item = { id = "ally", entity = "ALLY", name = "Lae'zel", kind = "allies" } }) == false,
    "I on an ally with nothing readied is the world's interaction")

-- Two-press movement in combat.
local planned = 0
local ctx = { cursor = { 3, 0, 4 }, route = function() planned = planned + 1; return { reached = true, cost = 5 } end }
check(f.combat.action("move", ctx) and f.last() == "Reachable, costs 5 m, 4 m left after",
    "first Backspace plans: " .. f.last())
check(f.combat.action("move", ctx) == false, "second Backspace on the same spot lets the world walk")
ctx.route = function() return { reached = true, cost = 12 } end
check(f.combat.action("move", ctx) and f.last() == "Too far, 12 m, 9 m left", "too far is said and not walked: " .. f.last())

-- Answer keys.
f.order = { { name = "Tav", current = false, health = { hp = 20, max = 30 } },
    { name = "Imp", enemy = true, current = true, health = { hp = 7, max = 13 } } }
f.combat.action("combatStatus")
check(f.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement", "R: " .. f.last())
f.combat.action("combatOrder")
check(f.last() == "Tav 20 of 30 health; Imp enemy acting now 7 of 13 health", "Shift+R: " .. f.last())
f.combat.action("combatSummary")
check(f.last() == "enemies: 1, your side: 1, nearest Imp, 4 m", "U: " .. f.last())
check(f.combat.action("combatHud") and f.hud == 1, "Tab opens the action bar")
f.state.inCombat = false; f.tick()
check(f.queued[#f.queued] == "Combat over", "the end of a fight is announced")

-- The bindings build without conflicts and the world hands combat keys over.
local list, map = Keys.build()
check(list and map[Keys.chord("TAB")].id == "combatHud" and map[Keys.chord("L", 1)].id == "combatLogNewer",
    "combat keys are bound")
local handled = {}
local fake = { action = function(id) handled[#handled + 1] = id; return id == "combatStatus" end, review = function() end }
local held, queue = {}, {}
local actor = { context = "A/p", position = { 0, 0, 0 }, entity = "p", name = "P" }
local context
local host = { time = function() return 0 end, context = function() return actor end, translate = function(_, fb) return fb end,
    format = function(_, fb, ...) return string.format(fb, ...) end, speak = function() end,
    loadConfig = function() return {} end, saveConfig = function() end,
    publish = function(c) context = c end, release = function() queue = {} end,
    poll = function() local e = table.remove(queue, 1); if e then return table.unpack(e) end end,
    held = function() return held end, scan = function() return {} end, surface = function(p) return p end,
    heights = function() return {} end, trace = function(a, b) return b end, path = function() return { reached = true, cost = 1 } end,
    resolve = function() end, act = function() return true end, inspect = function() return true end,
    place = function() return "Place" end, description = function() return "" end,
    cue = function() return true end, loop = function() return true end, audioActive = function() end, stopAudio = function() end, tone = function() end }
local nav = Core.new(host, Keys, Audio, fake)
nav.tick()
queue[#queue + 1] = { context, Keys.chord("R"), false }; nav.tick()
check(handled[#handled] == "combatStatus", "the world passes R to combat")
for _, name in ipairs({ "a11y-combat-host", "a11y-graph-combat" }) do
    check(loadfile(root .. "/lua/" .. name .. ".lua") ~= nil, "parse " .. name)
end
print("Combat: " .. checks .. " announcement, aiming, movement, answer and binding checks passed")
