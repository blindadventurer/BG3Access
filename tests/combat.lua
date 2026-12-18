local root = assert(arg[1])
local function module(name) return assert(loadfile(root .. "/lua/" .. name .. ".lua"))() end
local Combat, Keys, Core, Audio = module("a11y-combat"), module("a11y-world-keys"), module("a11y-world"), module("a11y-world-audio")
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- A fake game: the state, the readied action and the preview are plain tables.
local function fixture(extra)
    local f = { clock = 0, spoken = {}, queued = {}, aimed = {}, used = {}, cancelled = 0, hud = 0,
        lines = {}, kinds = {}, logCount = 0, walks = {} }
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
        armed = function() return f.armed end,
        preview = function() return f.preview end,
        -- The game's preview task names whatever is aimed at, unless a test says otherwise.
        previewMatches = function(entity, spell) if f.taskMatch == nil then return true, spell, entity end; return f.taskMatch end,
        walkPreviewMatches = function(point) if f.walkMatch == nil then return true, "MoveTo", point end; return f.walkMatch end,
        aim = function(entity) f.aimed[#f.aimed + 1] = entity or false end,
        hover = function(entity) f.hovered = entity end,
        -- The click goes at once, unless a test holds it (f.clicks keeps the outcome's callback).
        useOn = function(entity, clicked)
            f.used[#f.used + 1] = entity
            if f.clicks then f.clicks[#f.clicks + 1] = clicked elseif clicked then clicked(true) end
            return true
        end,
        useAt = function(point, clicked)
            f.used[#f.used + 1] = point
            if f.clicks then f.clicks[#f.clicks + 1] = clicked elseif clicked then clicked(true) end
            return true
        end,
        previewWalk = function(point) f.walks[#f.walks + 1] = point or false end,
        cancel = function() f.cancelled = f.cancelled + 1; f.armed = nil; return true end,
        logSince = function(seen)
            local fresh, kinds = {}, {}
            if seen then for i = seen + 1, #f.lines do fresh[#fresh + 1] = f.lines[i]; kinds[#kinds + 1] = f.kinds[i] or "" end end
            return #f.lines, fresh, kinds
        end,
        party = function() return f.party end,
        danger = function() f.dangers = (f.dangers or 0) + 1; return f.walking == true end,
        whereIs = function(line) if line:find("^Statue") then return "Statue, northwest, 6.0 m" end end,
        worldActive = function() return true end,
        logLines = function() return f.lines end,
        openHud = function() f.hud = f.hud + 1; return true end,
        position = function() return f.position end,
        -- The aim's readings, all the aimed creature's unless a test says otherwise.
        aimReadings = function()
            return { preview = f.preview, previewSpellFor = f.previewSpellFor, firing = f.firing, shot = f.shot }
        end,
        logAim = function(row) f.aimLog = row end,
        previewFrom = function(target, spell, point, base)
            f.askedFrom = { target = target, spell = spell, point = point }
            return f.fromThere
        end,
    }
    for k, v in pairs(extra or {}) do host[k] = v end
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
-- One of them downed is named with the game's word, so it does not sound as if it could act.
f.state.acting = { "Tav", "Gale" }; f.state.downed = { Gale = true }; f.tick()
check(f.queued[3] == "Your turn: Tav, Gale Downed. Tav: action, bonus action, reaction, 9 m movement",
    "a downed one in the turn is marked: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.downed = nil
f.state.partyTurn = true; f.state.myTurn = false; f.state.acting = { "Shadowheart" }; f.tick()
check(f.queued[3] == "Your turn: Shadowheart", "after the selected one ends its turn, who is left: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.partyTurn = nil
f.state.acting = { "Imp" }; f.state.myTurn = false; f.state.actingEnemy = true
f.tick()
check(f.queued[3] == "Imp's turn, enemy", "another combatant's turn: " .. tostring(f.queued[3]))
-- One of ours acts before the HUD lists the party in turn (2026-12-04): nothing until it does,
-- then our turn, said once, as ours.
do
    local p = fixture(); p.tick()
    p.state.inCombat = true; p.state.acting = { "Imp" }; p.state.actingEnemy = true; p.tick()
    local said = #p.queued
    p.state.acting = { "Lae'zel" }; p.state.actingEnemy = nil; p.state.partyPending = true; p.tick()
    check(#p.queued == said, "one of ours acting before the party's list fills is not said yet: " .. tostring(p.queued[#p.queued]))
    p.state.partyPending = nil; p.state.myTurn = true; p.state.actor.name = "Lae'zel"; p.tick()
    check(#p.queued == said + 1 and p.queued[#p.queued]:find("^Your turn, Lae'zel"), "then it is said as our turn: " .. tostring(p.queued[#p.queued]))
    -- A list that never fills is waited for a second, no longer.
    p.state.acting = { "Imp" }; p.state.myTurn = false; p.state.actingEnemy = true; p.tick()
    said = #p.queued
    p.state.acting = { "Minthara" }; p.state.actingEnemy = nil; p.state.partyPending = true; p.tick()
    p.clock = p.clock + 1.5; p.tick()
    check(#p.queued == said + 1 and p.queued[#p.queued]:find("Minthara", 1, true), "a party turn the list never shows is said after a second: " .. tostring(p.queued[#p.queued]))
end

-- The combat log: the first read is a baseline; new lines queue in order.
f.tick()
check(#f.queued == 3, "lines already in the log when it is first read are not spoken")
f.lines[#f.lines + 1] = "Imp hits Tav for 4"
f.lines[#f.lines + 1] = "Tav is bleeding"
f.tick()
check(f.queued[4] == "Imp hits Tav for 4" and f.queued[5] == "Tav is bleeding", "new log lines queue in order")
-- However many lines come at once, all are said (2026-12-06: an Ice Knife's eight-plus lines,
-- a death among them, were all lost to a cap). The refill after a load is the host's to leave out.
for i = 1, 20 do f.lines[#f.lines + 1] = "refill " .. i end
f.tick()
check(#f.queued == 25 and f.queued[6] == "refill 1" and f.queued[25] == "refill 20", "a burst of twenty lines is read in full: " .. #f.queued)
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
check(f.last() == "85% to hit", "the preview follows the name: " .. f.last())
check(f.combat.action("aimDetails") and f.last() == "Main Hand Attack, Imp, 85% to hit, advantage: Hidden",
    "O gives the breakdown: " .. f.last())
-- The preview is read once the game's preview task names the aimed target and the readied
-- action, a tick after it first does; an old target's numbers are never read (2026-12-05:
-- Command on Mari with the ranged attack's damage). A second without it says so.
do
    local game = {}
    local g = fixture({ previewMatches = function() return game.match, "Projectile_Fireball", "Mari" end })
    g.armed = { key = "Target_Command/1", name = "Command", spell = "Target_Command" }
    g.tick()
    game.match = false
    g.combat.review(imp); g.tick(0.5)
    check(g.last() == "Aiming Command", "an old target's preview is not read: " .. g.last())
    game.match = true; g.tick(0.02)
    check(g.last() == "Aiming Command", "the match is given a tick for the numbers to follow: " .. g.last())
    g.tick(0.02)
    check(g.last() == "85% to hit", "then the preview is read: " .. g.last())
    game.match = false
    g.combat.review(imp); g.tick(0.5); g.tick(0.6)
    check(g.last() == "No preview for this target", "a preview that never comes is said as none: " .. g.last())
end
-- After the match, the answer is read only once a frame has changed none of it
-- (host.answerSettled): a jump's passing "Path is interrupted!" was said a tick after the match
-- (2026-12-10). One still changing a second after the match is read as it stands, and traced.
do
    local game = { quiet = false }
    local traced
    local g = fixture({ answerSettled = function() return game.quiet end, trace = function(line) traced = line end })
    g.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    g.tick()
    g.combat.review(imp); g.tick(0.02); g.tick(0.02); g.tick(0.02)
    check(g.last() == "Aiming Fire Bolt", "a changing answer is waited for: " .. g.last())
    game.quiet = true; g.tick(0.02)
    check(g.last() == "85% to hit", "a settled answer is read: " .. g.last())
    game.quiet = false
    g.combat.review(imp); g.tick(0.02); g.tick(0.5)
    check(g.last() == "85% to hit" and not traced, "still waiting within the second")
    g.tick(0.6)
    check(traced and traced:find("still changing"), "an answer that never settles is traced: " .. tostring(traced))
end
-- Where the game would have the character stand first is said after the preview.
f.firing = { distance = 12, rise = 2 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot 12 m, 2 m higher, 85% to hit", "the game's firing spot first: " .. f.last())
f.firing = { distance = 12, walk = 14.5, rise = 2 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot route 14.5 m, 2 m higher, 85% to hit", "by the game's walking route when it has one: " .. f.last())
f.firing = nil
-- A tooltip still for the action readied before is waited for; its damage is never said for this one.
f.previewSpellFor = false
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
local spokenBefore = #f.spoken
f.tick(0.25)
check(#f.spoken == spokenBefore, "nothing is said while the tooltip is the last action's")
f.previewSpellFor = true; f.tick(0.02)
check(f.last() == "85% to hit", "once it is this action's it is said: " .. f.last())
f.previewSpellFor = nil
-- A planned spot (the pad's stick at rest, the first Backspace): the game's answer from there,
-- said as such; it goes once the character moves.
f.position = { 0, 0, 0 }
f.armed.spell = "Projectile_MainHandAttack"
f.combat.planSpot({ 5, 0, 5 })
f.fromThere = { canExecute = false, info = { "Target is out of sight!" }, hit = 30, base = 55, disadvantage = true, min = 2, max = 7 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, Target is out of sight!, 30% to hit, Disadvantage",
    "the preview answers from the planned spot: " .. f.last())
check(f.askedFrom.target == "IMP" and f.askedFrom.spell == "Projectile_MainHandAttack" and f.askedFrom.point[1] == 5,
    "asked for the aimed creature, the readied spell and the planned spot")
-- A free target check with a blocked flight from there: what blocks it, from the planned spot.
f.fromThere = { canExecute = true, info = {}, hit = 45, base = 45, min = 2, max = 7,
    shot = { interrupted = true, blockers = {}, finish = { 5, 3, 15 } } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, blocked, 10 m, 3 m higher, 45% to hit",
    "a blocked flight from the planned spot is said from there: " .. f.last())
f.fromThere.shot = { interrupted = true, blockers = { "Andorn" }, finish = { 5, 1, 7 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, blocked by Andorn, 45% to hit", "and a creature in the way by name: " .. f.last())
f.position = { 2, 0, 0 }; f.tick(0.3)
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "85% to hit", "once the character has moved the planned spot is gone: " .. f.last())
-- What blocks the shot replaces the game's "Path is interrupted!": a thing in the way by name,
-- else the metres to the cut-off point and how far up.
f.position = { 0, 0, 0 }
f.preview = { canExecute = false, info = { "Path is interrupted!" }, hit = 30, min = 2, max = 7 }
f.shot = { interrupted = true, blockers = { "Crate" }, finish = { 3, 2, 0 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked by Crate, 30% to hit", "the thing in the way, in place of the game's line: " .. f.last())
f.shot = { interrupted = true, blockers = {}, finish = { 3, 2, 0 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked, 3 m, 2 m higher, 30% to hit", "a wall or ledge by distance and height: " .. f.last())
f.shot = { interrupted = false, blockers = {}, finish = { 3, 2, 0 } }
f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {} }
f.fromThere, f.position, f.armed.spell, f.shot = nil, nil, nil, nil
do
    local turn = { acting = f.state.acting, myTurn = f.state.myTurn, actingEnemy = f.state.actingEnemy }
    f.position = { 0, 0, 0 }; f.combat.planSpot({ 5, 0, 5 })
    f.state.acting = { "Imp" }; f.state.myTurn = false; f.state.actingEnemy = true; f.tick(0.3)
    f.state.acting = { "Tav", "Gale" }; f.state.myTurn = true; f.state.actingEnemy = nil; f.tick(0.3)
    f.combat.review(imp); f.tick(0.2); f.tick(0.02)
    check(f.last() == "85% to hit", "a spot planned in one turn is gone in the next, though the character stood still: " .. f.last())
    f.state.acting, f.state.myTurn, f.state.actingEnemy = turn.acting, turn.myTurn, turn.actingEnemy; f.tick(0.3)
    f.position = { 2, 0, 0 }
end
f.preview = { canExecute = false, info = { "Out of range" }, hit = 0, min = 0, max = 0 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "Out of range", "a refused preview gives the game's reason: " .. f.last())
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Not your turn",
    "a turn that is not ours refuses use: " .. f.last())
f.state.myTurn = true; f.state.actingEnemy = false; f.state.acting = { "Tav" }
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Out of range",
    "I with a refused preview says the game's reason and does not click: " .. f.last())
-- The pad's A on the game's own target says the game's reason; a target it takes says nothing.
local before = #f.spoken
f.combat.padConfirm()
check(#f.spoken == before + 1 and f.last() == "Out of range", "the pad's A on a refused target gives the game's reason: " .. f.last())
-- A click the game accepted with its firing spot a walk away is followed by the same look: one
-- that moved nobody and drew no log line says nothing happened (a web 37.7 m of way off,
-- 2026-12-11: "Main Hand Attack on Web", and lenar stood still); one that walked says nothing more.
do
    local traced, spot = {}, { 0, 0, 30 }
    local a = fixture({ trace = function(line) traced[#traced + 1] = line end, firingSpot = function() return spot end })
    a.tick(1)
    a.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack", spell = "Target_MainHandAttack" }; a.tick()
    local web = { id = "web", entity = "WEB", name = "Web", kind = "objects", breakable = true, position = { 0, 0, 38 } }
    a.combat.review(web); a.tick(0.2); a.tick(0.02)
    a.preview = { canExecute = true, hit = 100, info = {} }
    a.position = { 0, 0, 0 }; a.lines = { "earlier" }
    a.combat.action("interactReview", { item = web })
    check(a.used[#a.used] == "WEB" and a.last() == "Main Hand Attack on Web", "the accepted click is said: " .. a.last())
    a.tick(1.1)
    check(a.last() == "Nothing happened" and traced[#traced]:find("nothing happened, said", 1, true),
        "a click that moved nobody and drew no log line says nothing happened: " .. a.last())
    a.combat.action("interactReview", { item = web })
    local said = #a.spoken
    a.position = { 0, 0, 3 }
    a.tick(1.1)
    check(#a.spoken == said, "a click that walked says nothing more")
    spot = { 0, 0, 3.1 }
    a.combat.action("interactReview", { item = web })
    said = #a.spoken
    a.tick(1.1)
    check(#a.spoken == said, "a click from where the character stands is not followed")
end
-- A refusal the game's own click walks past (too far, out of sight, path interrupted) is
-- clicked through; the click is followed and logged, since the game decides where to walk.
-- Mixed with a real refusal it stays refused.
do
    local traced = {}
    local w = fixture({ trace = function(line) traced[#traced + 1] = line end })
    w.tick(1)
    w.state.inCombat = true; w.state.acting = { "Tav" }; w.state.myTurn = true; w.tick()
    w.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; w.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 12 } }
    w.combat.review(spider); w.tick(0.2); w.tick(0.02)
    w.preview = { canExecute = false, info = { "Target is too far!", "Path is interrupted!" } }
    w.position = { 0, 0, 0 }; w.lines = { "earlier" }
    w.combat.action("interactReview", { item = spider })
    check(w.used[1] == "SPIDER" and w.last() == "Fire Bolt on Spider", "a target the game walks to is clicked: " .. w.last())
    w.position = { 0, 0, 4 }; w.state.resources.movement = 5; w.lines = { "earlier", "Tav casts Fire Bolt" }
    w.tick(1.1)
    check(#traced == 1 and traced[1]:find("walk-first 1s: Projectile_FireBolt on Spider", 1, true)
        and traced[1]:find("moved 4.0 m, movement 9 -> 5; log: Tav casts Fire Bolt", 1, true),
        "and what came of it is logged: " .. tostring(traced[1]))
    w.tick(7)
    check(#traced == 2 and traced[2]:find("walk-first 8s", 1, true), "once more later: " .. tostring(traced[2]))
    w.preview = { canExecute = false, info = { "Must have advantage on the target.", "Path is interrupted!" } }
    w.combat.action("interactReview", { item = spider })
    check(#w.used == 1 and w.last() == "Must have advantage on the target., Path is interrupted!",
        "a real refusal beside it is said and not clicked: " .. w.last())
    local said = #w.spoken
    w.preview = { canExecute = false, info = { "Target is out of sight!" } }
    w.combat.padConfirm()
    check(#w.spoken == said, "the pad's A through such a refusal is the game's to carry out, unsaid")
    -- A click through it that moved nobody, cost nothing and drew no log line by the first
    -- look did nothing: the game's reason is said after all, once.
    w.tick(1.1)
    check(#w.spoken == said + 1 and w.last() == "Target is out of sight!"
        and traced[#traced]:find("nothing happened, said", 1, true),
        "a click the game did not carry out says its reason: " .. w.last())
    w.tick(7)
    check(#w.spoken == said + 1 and not traced[#traced]:find("walk-first 8s", 1, true),
        "and is not followed further")
    -- A new click ends the watch on the one before.
    w.combat.padConfirm()
    w.preview = { canExecute = true, hit = 85, info = {} }
    w.combat.padConfirm()
    local looks = #traced
    w.tick(1.1)
    check(#traced == looks and #w.spoken == said + 1, "a later click is not traced as the earlier one's result")
end
local refused = f.preview -- restored for the attack checks below
f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {} }
check(f.combat.action("interactReview", { item = imp }) and f.used[1] == "IMP",
    "I uses the readied action on the aimed creature")
before = #f.spoken
f.combat.padConfirm()
check(#f.spoken == before, "the pad's A on a target the game takes adds nothing")
check(f.last() == "Main Hand Attack on Imp", "use is confirmed: " .. f.last())
check(f.aimed[#f.aimed] == "IMP" and f.combat.status().aim == "Imp", "the aim stays for another attack")
local imp2 = { id = "imp2", entity = "IMP2", name = "Imp 2", kind = "enemies" }
check(f.combat.action("interactReview", { item = imp2 }) and f.last() == "No target", "I on a creature not aimed at asks for one")
check(f.combat.action("interactCursor", { cursor = { 1, 2, 3 } }) and f.used[2][3] == 3,
    "Enter uses the readied action at the cursor")
f.combat.review({ id = "door", entity = "DOOR", name = "Door", kind = "doors" })
check(f.aimed[#f.aimed] == false, "an object without hit points is not aimed at")
-- An object with hit points the game lets be targeted is aimed at like a creature, by I from the
-- scanner and by Enter with the cursor on it (Fire Bolt at an oil barrel, 2026-12-15).
do
    local barrel = { id = "barrel", entity = "BARREL", name = "Oil Barrel", kind = "items", targetable = true, position = { 4, 0, 4 } }
    f.combat.review(barrel)
    check(f.aimed[#f.aimed] == "BARREL" and f.combat.status().aim == "Oil Barrel", "a targetable object is aimed at")
    local n = #f.used
    check(f.combat.action("interactReview", { item = barrel }) and f.used[n + 1] == "BARREL"
        and f.last() == "Main Hand Attack on Oil Barrel", "I uses the readied action on it: " .. f.last())
    check(f.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = barrel }) and f.used[n + 2] == "BARREL"
        and f.last() == "Main Hand Attack on Oil Barrel", "Enter with the cursor on it uses the action on it, not the ground: " .. f.last())
    local rug = { id = "rug", entity = "RUG", name = "Rug", kind = "items", position = { 4, 0, 4 } }
    check(f.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = rug }) and type(f.used[n + 3]) == "table"
        and f.last() == "Main Hand Attack at the cursor", "Enter on an item that cannot be targeted stays a click on the place: " .. f.last())
    f.combat.review({ id = "door", entity = "DOOR", name = "Door", kind = "doors" })
end
check(f.combat.action("move", {}) and f.cancelled == 1 and f.last() == "Action cancelled", "Backspace cancels the readied action")
f.tick()
check(not f.combat.status().armed, "after cancel nothing is readied")
-- The game's cursor shows one word under the hit chance; the short preview says it too.
local short = f.combat.previewText({ canExecute = true, hit = 30, min = 2, max = 7, info = {}, disadvantage = true })
check(short == "30% to hit, Disadvantage", "disadvantage is said as the cursor shows it: " .. short)
short = f.combat.previewText({ canExecute = true, hit = 91, min = 2, max = 7, info = {}, advantage = true, disadvantage = true })
check(short == "91% to hit, Advantage, Disadvantage", "both, when both apply: " .. short)
short = f.combat.previewText({ canExecute = false, hit = 20, min = 2, max = 7, info = { "Path is interrupted!" } })
check(short == "Path is interrupted!, 20% to hit", "the game's refusal comes first: " .. short)

-- I on an enemy with nothing readied attacks it; on anyone else the world interacts.
f.preview = refused
local usedBefore = #f.used
check(f.combat.action("interactReview", { item = imp2 }) and f.hovered == "IMP2" and #f.used == usedBefore,
    "I on an enemy with nothing readied hovers it first")
f.tick(0.2); f.tick(0.02)
check(#f.used == usedBefore and f.last() == "Out of range", "the game's reason instead of a dead click: " .. f.last())
f.preview = { canExecute = true, hit = 70, min = 1, max = 8, info = {} }
f.combat.action("interactReview", { item = imp2 }); f.tick(0.2); f.tick(0.02)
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

-- Beyond this turn: walk as far as the movement goes along the game's route, keep the goal.
local walked = {}
local far = { cursor = { 0, 0, 12 }, from = { 0, 0, 0 }, name = "Transponder",
    route = function() return { reached = true, cost = 12, nodes = { { 0, 0, 6 }, { 0, 0, 12 } } } end,
    routeTo = function(point, entity) return { reached = true, cost = entity and 15 or 3.3,
        nodes = { { 0, 0, 15 } } } end,
    ground = function(p) return p end,
    walkTo = function(p) walked[#walked + 1] = p; return true end }
check(f.combat.action("move", far) and f.last() == "Too far, 12 m. This turn 8.7 m of the way, 3.3 m still to go",
    "first Backspace beyond reach plans this turn's part: " .. f.last())
check(f.combat.action("move", far) and #walked == 1 and math.abs(walked[1][3] - 8.7) < 0.01
    and f.last() == "Moving 8.7 m toward Transponder, 3.3 m still to go",
    "the second walks as far as the movement goes, along the route: " .. f.last())
far.ground = function(p) return p[3] < 8 and p or nil end
f.combat.action("move", far)
check(f.last():find("This turn 7.7 m", 1, true), "the cut steps back to walkable ground: " .. f.last())
far.ground = function(p) return p, p[3] + 0.5 end
f.combat.action("next"); f.combat.action("move", far)
check(f.last():find("This turn 8.7 m", 1, true), "the game's own route cost is said: " .. f.last())
f.combat.action("move", far)
check(math.abs(walked[#walked][3] - 8.2) < 0.01, "and decides how far the cut goes, inside what is left")
f.combat.action("combatStatus")
f.state.acting = { "Imp" }; f.state.myTurn = false; f.tick()
f.state.acting = { "Tav" }; f.state.myTurn = true; f.tick()
check(f.queued[#f.queued] == "Your turn, Tav, action, bonus action, reaction, 9 m movement, to Transponder: 3.3 m, about 1 turns",
    "the next turn says how far the kept goal is: " .. tostring(f.queued[#f.queued]))
-- Every use is the player's own click (host.useOn): the game casts and charges for it. Beyond
-- this turn's reach, I walks this turn's part of the route toward the enemy, as a move, and
-- keeps the enemy as the goal; nothing is clicked.
local g = fixture()
g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true; g.tick()
local imp3 = { id = "imp3", entity = "IMP3", name = "Imp 3", kind = "enemies", position = { 0, 0, 15 } }
local approach = {}
g.preview = { canExecute = false, info = { "Out of range" } }
local toImp3 = { item = imp3, from = { 0, 0, 0 }, routeTo = far.routeTo, ground = function(p) return p end,
    walkTo = function(p) approach[#approach + 1] = p; return true end }
g.combat.action("interactReview", toImp3)
g.tick(0.2); g.tick(0.02)
check(#g.used == 0 and #approach == 0 and g.last() == "Too far, 15 m. This turn 8.7 m of the way, 6.3 m still to go",
    "the first I on an enemy beyond reach plans the walk toward it and walks nothing: " .. g.last())
g.combat.action("interactReview", toImp3)
g.tick(0.2); g.tick(0.02)
check(#g.used == 0 and #approach == 1 and math.abs(approach[1][3] - 8.7) < 0.01
    and g.last() == "Moving 8.7 m toward Imp 3, 6.3 m still to go",
    "the second walks this turn's part toward it and uses nothing: " .. g.last())
-- No movement left and the enemy beside: the game's preview says it can attack, so it does,
-- even though the approach route is a few centimetres long (live 2026-11-30).
do
    local h = fixture()
    h.state.inCombat = true; h.state.acting = { "Tav" }; h.state.myTurn = true
    h.state.resources.movement = 0; h.tick()
    local near = { id = "imp4", entity = "IMP4", name = "Imp 4", kind = "enemies", position = { 0, 0, 1.6 } }
    h.preview = { canExecute = true, info = {} }
    local function routeTo() return { reached = true, cost = 0.4, nodes = { { 0, 0, 0.4 } } } end
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02)
    check(#h.used == 0, "a yes against the route is not taken at once")
    h.tick(0.3); h.tick(0.3)
    check(#h.used == 1 and h.used[1] == "IMP4" and h.last() == "Attacking Imp 4",
        "with no movement left the game's preview, held, not the route length, decides an attack: " .. h.last())
    h.preview = { canExecute = false, info = { "Out of range" } }
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02)
    check(#h.used == 1 and h.last():find("Too far", 1, true), "out of reach with no movement it says too far: " .. h.last())
    -- The attack is said once its click has gone; a click the host could not make (the game's
    -- pointer on its interface) says why instead (2026-12-10: "Attacking", then no click).
    h.preview = { canExecute = true, info = {} }
    h.clicks = {}
    local said = #h.spoken
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02); h.tick(0.3); h.tick(0.3)
    check(#h.used == 2 and #h.clicks == 1 and #h.spoken == said, "the attack is not said before its click has gone")
    h.clicks[1](false, "The game's pointer lies on its interface, with no free spot to rest it")
    check(h.last() == "The game's pointer lies on its interface, with no free spot to rest it" and #h.spoken == said + 1,
        "a click not made says why, and no attack: " .. h.last())
    h.clicks = nil
end
-- I on a breakable object with nothing readied attacks it as a sighted click does, out of a fight
-- too, once a press (a spider-silk cocoon, 2026-12-11: the world's interaction readied the attack
-- and never struck). An object the game offers no attack on is not clicked; any other object is
-- the world's interaction.
do
    local b = fixture()
    b.tick()
    local cocoon = { id = "cocoon", entity = "COCOON", name = "Cocoon", kind = "objects", breakable = true, position = { 0, 0, 2.9 } }
    b.preview = { canExecute = true, info = {} }
    check(b.combat.action("interactReview", { item = cocoon, from = { 0, 0, 0 } }) == true and b.hovered == "COCOON",
        "I on a breakable object out of a fight is the combat layer's attack, hovered first")
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 1 and b.used[1] == "COCOON" and b.last() == "Attacking Cocoon",
        "then the game's click attacks it: " .. b.last())
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 1, "one press is one attack")
    b.taskMatch = false
    b.combat.action("interactReview", { item = cocoon, from = { 0, 0, 0 } })
    for _ = 1, 12 do b.tick(0.25) end
    check(#b.used == 1 and b.last() == "The game offers no attack on Cocoon",
        "an object the game offers no attack on is not clicked: " .. b.last())
    b.taskMatch = nil
    -- Out of a fight an object the game calls too far is no turn plan: the first press says the
    -- game's reason and how far, the second lets go of the hover and walks the game's route
    -- (a web 13.8 m off, 2026-12-11: "this turn 7.9 m", then the walk refused twice).
    local web = { id = "web", entity = "WEB", name = "Web", kind = "objects", breakable = true, position = { 0, 0, 14 } }
    local walked = {}
    local wctx = { item = web, from = { 0, 0, 0 },
        routeTo = function() return { reached = true, cost = 14.3, nodes = { { 0, 0, 7 }, { 0, 0, 13 } } } end,
        walkTo = function(point) walked[#walked + 1] = point; return #walked >= 2 end }
    b.preview = { canExecute = false, info = { "Target is too far away!" } }
    local usedBeforeWeb = #b.used
    b.combat.action("interactReview", wctx)
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == usedBeforeWeb and b.last() == "Target is too far away. 14.3 m away, I again walks there",
        "out of a fight, too far says the game's reason and the distance: " .. b.last())
    b.aimed = {}
    b.combat.action("interactReview", wctx)
    check(b.aimed[#b.aimed] == false, "the second press lets go of the hover first")
    for _ = 1, 6 do b.tick(0.25) end
    check(#walked == 2 and walked[2][3] == 13 and b.last() == "Walking to Web" and #b.used == usedBeforeWeb,
        "then walks the game's route, tried again while the preview holds, and attacks nothing: " .. b.last())
    b.preview = { canExecute = true, info = {} }
    local crate = { id = "crate", entity = "CRATE", name = "Crate", kind = "objects", position = { 0, 0, 2 } }
    check(b.combat.action("interactReview", { item = crate, from = { 0, 0, 0 } }) == false,
        "an object that cannot be broken stays the world's interaction")
    local barrel = { id = "barrel", entity = "BARREL", name = "Barrel", kind = "objects", targetable = true, position = { 0, 0, 2 } }
    check(b.combat.action("interactReview", { item = barrel, from = { 0, 0, 0 } }) == false,
        "with nothing readied a barrel that can be targeted stays the world's interaction too")
end
-- A preview that flickers between yes and no on an enemy the route puts beyond reach (a phase
-- spider up in its web, 2026-12-10) is not an attack: one no after the yes, and the route stands.
do
    local k = fixture()
    k.state.inCombat = true; k.state.acting = { "Tav" }; k.state.myTurn = true; k.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 15 } }
    local walkedTo = {}
    local toSpider = { item = spider, from = { 0, 0, 0 }, routeTo = far.routeTo, ground = function(p) return p end,
        walkTo = function(p) walkedTo[#walkedTo + 1] = p; return true end }
    k.preview = { canExecute = true, info = { "?" } }
    k.combat.action("interactReview", toSpider)
    k.tick(0.2); k.tick(0.02)
    k.preview = { canExecute = false, info = {} }
    k.tick(0.1)
    check(#k.used == 0 and #walkedTo == 0 and k.last():find("This turn 8.7 m", 1, true),
        "a flickering yes beyond reach plans the walk, it does not attack: " .. tostring(k.last()))
end
g.preview = { canExecute = true, info = {} }
g.armed = { key = "Projectile_Shortbow/0", name = "Shortbow", spell = "Projectile_Shortbow" }
g.tick(2); g.combat.review(imp3)
g.combat.action("interactReview", { item = imp3 })
check(g.used[#g.used] == "IMP3" and g.last() == "Shortbow on Imp 3",
    "a readied action is used by the player's click on the aimed creature: " .. g.last())
-- What the game refuses is said, and nothing is clicked (Piercing Shot on cooldown, 2026-12-08).
g.preview = { canExecute = false, info = { "On cooldown" } }
local usedBefore = #g.used
g.combat.action("interactReview", { item = imp3 })
check(#g.used == usedBefore and g.last():find("On cooldown", 1, true), "the game's refusal is said, not clicked: " .. g.last())
g.preview = { canExecute = true, info = {} }
-- An action chosen in the action bar that the game never shows readied (the main-hand attack
-- out of a fight, live 2026-11-30) is clicked only when the game's preview under the hover is
-- that action on that creature, and only once.
do
    local k = fixture()
    k.tick(1)
    k.combat.chose("Target_MainHandAttack", "Main Hand Attack"); k.tick(0.25)
    check(k.last() == "Aiming Main Hand Attack", "a chosen action is announced as readied: " .. k.last())
    local boar = { id = "boar", entity = "BOAR", name = "Boar", kind = "neutrals", position = { 0, 0, 2 } }
    k.combat.review(boar)
    k.taskMatch = false
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 0 and k.last() == "The game has not readied Main Hand Attack",
        "a chosen action the game does not preview on the creature is not clicked, and said not readied: " .. k.last())
    k.taskMatch = nil
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 1 and k.used[1] == "BOAR", "I clicks the chosen action on the aimed creature when the game previews it")
    k.tick(0.25)
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 1, "a chosen action is used once")
    k.combat.chose("Zone_Cleave", "Cleave"); k.tick(0.25)
    k.combat.action("move", {})
    check(k.last() == "Action cancelled", "Backspace cancels a chosen action")
    k.tick(0.25)
    k.combat.review(boar); k.combat.action("interactReview", { item = boar })
    check(#k.used == 1, "and it is not used afterwards")
    k.combat.chose("Zone_Cleave", "Cleave"); k.clock = k.clock + 61; k.tick(0.25)
    check(not k.combat.status().armed, "a choice older than a minute is forgotten")
end
-- An action chosen in the bar and then shown readied by the game is one action, said once
-- (heard 2026-12-09: "Aiming Hold Person" twice for every choice); the game's record takes over.
do
    local k = fixture()
    k.tick(1)
    k.combat.chose("Target_HoldPerson", "Hold Person", 2); k.tick(0.25)
    local said = #k.spoken
    k.armed = { key = "Target_HoldPerson/2", name = "Hold Person", spell = "Target_HoldPerson" }; k.tick(0.25)
    check(#k.spoken == said and k.last() == "Aiming Hold Person", "the game's readied action is the choice, not said again: " .. k.last())
    check(k.combat.status().armed == "Hold Person", "and stays readied as the game's")
    k.armed = { key = "Target_HoldPerson/3", name = "Hold Person", spell = "Target_HoldPerson" }; k.tick(0.25)
    check(#k.spoken == said + 1, "another level of it is another action")
end
-- An action aimed at the ground only (Jump: it cannot target a character or an item) takes no
-- creature as its target, and where the cursor rests gets the game's own answer for that point.
do
    local traced = {}
    local j
    j = fixture({ groundOnly = function(spell) return spell == "Projectile_Jump" end,
        aimArea = function() return true end, trace = function(line) traced[#traced + 1] = line end,
        pointPreviewMatches = function() return j and j.pointMatch end })
    j.tick(1)
    j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
    check(j.combat.aimsAtGround(), "Jump is aimed at the ground")
    local aimedBefore = #j.aimed
    j.combat.review({ id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 5 } })
    j.tick(0.2); j.tick(2)
    check(j.combat.status().aim == nil and not j.last():find("No preview", 1, true),
        "a creature is not aimed at with it, and no preview is waited for: " .. j.last())
    j.pointMatch = true
    j.preview = { canExecute = false, info = { "Not enough space" } }
    j.combat.restAt({ 4, 0, 4 }); j.tick(0.05); j.tick(0.05)
    check(j.last() == "Not enough space", "a refused point says the game's reason: " .. j.last())
    j.preview = { canExecute = true, info = {} }
    j.combat.restAt({ 5, 0, 5 }); j.tick(0.05); j.tick(0.05)
    check(j.last() == "can be used here" and #traced == 2, "a point it takes says so: " .. j.last())
    j.preview = { canExecute = true, aoo = true, info = {} }
    j.combat.restAt({ 6, 0, 6 }); j.tick(0.05); j.tick(0.05)
    check(j.last() == "can be used here, provokes attacks of opportunity",
        "and the game's warning when the way there provokes: " .. j.last())
end
-- The walk's own jump (c.useAtPoint, a11y-world autoJump): readied from the bar, aimed at the
-- landing, used there once the game's preview for that point allows it, unsaid as an aim; a
-- point the game refuses is cancelled and its reason handed back. Not in a fight.
do
    local readied, j = {}, nil
    j = fixture({ groundOnly = function(spell) return spell == "Projectile_Jump" end,
        aimArea = function(point) j.aimedAt = point; return true end,
        readyAction = function(spell) readied[#readied + 1] = spell; j.armed = { key = spell .. "/0", name = "Jump", spell = spell }; return true end,
        pointPreviewMatches = function(point) return j.aimedAt ~= nil and point[3] == j.aimedAt[3] end })
    j.tick(1)
    local results = {}
    local said = #j.spoken
    check(j.combat.useAtPoint("Projectile_Jump", { 0, 0, 17 }, function(ok, why) results[#results + 1] = { ok, why } end),
        "the walk's jump starts")
    for _ = 1, 10 do j.tick(0.1) end
    check(readied[1] == "Projectile_Jump" and j.used[#j.used] and j.used[#j.used][3] == 17 and results[1] and results[1][1] == true,
        "it is readied, aimed at the landing and used there")
    for i = said + 1, #j.spoken do check(not j.spoken[i]:find("Aiming", 1, true), "its aim is not said: " .. j.spoken[i]) end
    j.armed = nil; j.tick(0.3); j.aimedAt = nil
    j.preview = { canExecute = false, info = { "Target is too far!" } }
    local used = #j.used
    j.combat.useAtPoint("Projectile_Jump", { 0, 0, 30 }, function(ok, why) results[#results + 1] = { ok, why } end)
    for _ = 1, 10 do j.tick(0.1) end
    check(#j.used == used and results[2] and results[2][1] == false and results[2][2] == "Target is too far!" and j.cancelled > 0,
        "a landing the game refuses is not jumped to, and its reason comes back")
    j.state.inCombat = true; j.tick(0.3)
    check(not j.combat.useAtPoint("Projectile_Jump", { 0, 0, 17 }, function() end), "and never in a fight")
end
-- A breakable object is aimed at and struck like a creature (a cage's weak bottom, 2026-11-30).
local bottom = { id = "bottom", entity = "BOTTOM", name = "Weak bottom", kind = "objects", breakable = true, position = { 0, 0, 1 } }
g.tick(2); g.combat.review(bottom)
g.combat.action("interactReview", { item = bottom })
check(g.used[#g.used] == "BOTTOM" and g.last() == "Shortbow on Weak bottom", "a readied attack strikes a breakable object: " .. g.last())
local lever = { id = "lever", entity = "LEVER", name = "Lever", kind = "objects", position = { 0, 0, 1 } }
g.combat.review(lever)
g.combat.action("interactReview", { item = lever })
check(g.used[#g.used] == "BOTTOM" and g.last() == "No target", "an object that cannot be broken is not aimed at: " .. g.last())

-- Answer keys.
f.order = { { name = "Tav", current = false, health = { hp = 20, max = 30 } },
    { name = "Imp", enemy = true, current = true, health = { hp = 7, max = 13 } } }
f.combat.action("combatStatus")
check(f.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement", "R: " .. f.last())
-- R ends with the character's effects, as the icons under its portrait show them.
f.state.actor.conditions = { "Bless", "Poisoned" }
f.combat.action("combatStatus")
check(f.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement, Bless, Poisoned", "R with effects: " .. f.last())
f.state.actor.conditions = nil
f.combat.action("combatOrder")
check(f.last() == "Tav 20 of 30 health; Imp enemy acting now 7 of 13 health", "Shift+R: " .. f.last())
check(f.combat.action("combatHud") and f.hud == 1, "Tab opens the action bar")
f.state.inCombat = false; f.tick()
check(f.queued[#f.queued] == "Combat over", "the end of a fight is announced")

-- A planned walk is shown to the game as a resting cursor would be; when the game's move
-- preview says it provokes attacks of opportunity, that follows the route, queued.
do
    local p = fixture(); p.tick()
    p.state.inCombat = true; p.state.myTurn = true; p.state.acting = { "Tav" }; p.tick()
    local walks = p.walks
    p.preview = { task = true, aoo = true, info = {} }
    local ctx = { cursor = { 3, 0, 4 }, route = function() return { reached = true, cost = 5 } end }
    check(p.combat.action("move", ctx) and p.last() == "Reachable, costs 5 m, 4 m left after", "the plan is said first: " .. p.last())
    check(walks[1] and walks[1][1] == 3, "the planned spot is shown to the game")
    local said = #p.queued
    p.tick(0.05)
    check(#p.queued == said, "the warning waits for the game's preview")
    p.tick(0.1)
    check(p.queued[#p.queued] == "provokes attacks of opportunity", "the game's warning follows, queued: " .. tostring(p.queued[#p.queued]))
    p.tick(0.3)
    check(#p.queued == said + 1, "and is said once")
    p.combat.clearSpot()
    check(walks[#walks] == false, "giving the spot up gives the hover back")
    -- No warning from the game, nothing said.
    p.preview = { task = true, aoo = false, info = {} }
    p.combat.planSpot({ 6, 0, 1 }); p.tick(0.2)
    check(#p.queued == said + 1, "a walk the game does not warn about adds nothing")
    -- With an action readied the walk is not previewed; readying one gives the hover back.
    p.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }; p.tick(0.3)
    check(walks[#walks] == false, "readying an action gives the walk's hover back")
    local count = #walks
    p.combat.planSpot({ 7, 0, 1 })
    check(#walks == count, "with an action readied the spot is not previewed as a walk")
    -- The warning is read when the game's move preview is for the spot and its path worked out,
    -- a tick after, not after a fixed wait; a preview that never comes says nothing.
    p.armed = nil; p.tick(0.3)
    p.preview = { task = true, aoo = true, info = {} }
    p.walkMatch = false
    said = #p.queued
    p.combat.planSpot({ 8, 0, 1 }); p.tick(0.5)
    check(#p.queued == said, "the warning waits for the game's move preview of the spot, however long")
    p.walkMatch = true; p.tick(0.02)
    check(#p.queued == said, "and is given a tick once it is there")
    p.tick(0.02)
    check(p.queued[#p.queued] == "provokes attacks of opportunity", "then read: " .. tostring(p.queued[#p.queued]))
    p.walkMatch = false; said = #p.queued
    p.combat.planSpot({ 9, 0, 1 }); p.tick(0.5); p.tick(0.6); p.tick(0.5)
    check(#p.queued == said, "a move preview that never comes says nothing")
end

-- A new planned spot is heard as sounds: what can be attacked from there first, then the
-- safe tock.
do
    local sounds, logged = {}, nil
    local r
    r = fixture({
        reachFrom = function() return r.reach end,
        -- Safe: no enemy; not safe: one that walks into melee.
        enemies = function() return r.safe and {} or { { name = "Imp" } } end,
        enemyReading = function() return { at = { 0, 0, 0 }, move = 9, walk = 2 } end,
        lineClear = function() return true end,
        reachSound = function(kind) sounds[#sounds + 1] = kind; return true end,
        logReach = function(row) logged = row end,
        hazardAt = function() return r.hazard end,
    })
    r.reach, r.safe = { melee = true, ranged = true }, true
    r.state.inCombat = true
    r.combat.planSpot({ 3, 0, 3 }); r.tick(0.05)
    check(sounds[1] == "melee" and #sounds == 1, "melee in reach: the sword first, alone: " .. table.concat(sounds, ","))
    r.tick(0.2); check(#sounds == 1, "the next waits until the first has played")
    r.tick(0.3); check(sounds[2] == "safe", "then the safe tock")
    r.tick(0.5); r.tick(0.5); check(#sounds == 2 and r.combat.cues == nil, "then nothing more")
    check(logged and logged.safe == true and logged.cues[1] == "melee", "each spot's answer is logged")
    sounds = {}
    r.reach, r.safe = { ranged = true }, false
    r.combat.planSpot({ 9, 0, 3 }); r.tick(0.05); r.tick(1); r.tick(1)
    check(#sounds == 1 and sounds[1] == "ranged", "only a bow in reach, not safe: the bow alone")
    sounds = {}
    r.reach, r.safe = { spell = "Projectile_FireBolt", school = "Evocation", spellReach = true }, false
    r.combat.planSpot({ 9, 0, 4 }); r.tick(0.05); r.tick(1)
    check(#sounds == 1 and sounds[1] == "Evocation", "a readied spell in reach: its school's cue")
    sounds = {}
    r.reach, r.safe = {}, false
    r.combat.planSpot({ 9, 0, 5 }); r.tick(0.05); r.tick(1)
    check(#sounds == 0, "nothing in reach and not safe: silence")
    sounds = {}
    r.reach, r.safe, r.hazard = { melee = true }, true, "Fire"
    r.combat.planSpot({ 9, 0, 6 }); r.tick(0.05); r.tick(1); r.tick(1)
    check(#sounds == 1 and sounds[1] == "melee" and logged.hazard == "Fire", "a spot in fire is never safe: " .. table.concat(sounds, ","))
end

-- Who an area catches, from the game's own outline set: where the cursor rests with an area
-- spell readied (WrathAccess's readout on the stop), and after an aimed creature's preview
-- (Ice Knife's blast). Said when the game has answered for the aim (watchArea), not after a
-- wait. Allies first by name; the same set twice in a row is said once.
do
    local a
    local areas = { Projectile_Fireball = "area", Projectile_IceKnife = "area" }
    a = fixture({
        areaKind = function(spell) return areas[spell] end,
        caught = function() return a.caught, a.caught and #a.caught end,
        aimArea = function(point) a.areaAims[#a.areaAims + 1] = point or false; return true end,
        watchArea = function(want, done) a.watch = want and { want = want, done = done } or nil; return true end,
        logArea = function(row) a.areaLog = row end,
        pointPreviewMatches = function(point, spell, zone) a.pointAsked = { point = point, zone = zone }; return a.pointMatch end,
    })
    -- The game's preview has worked out the aim: the host calls back with its set.
    function a.answer(list) local w = a.watch; a.watch = nil; w.done(list, #list, { off = 0.2 }) end
    a.areaAims = {}
    a.armed = { key = "Projectile_Fireball/3", name = "Fireball", spell = "Projectile_Fireball" }; a.tick()
    local said = #a.spoken
    a.combat.restAt({ 5, 0, 5 })
    check(a.areaAims[1] and a.areaAims[1][3] == 5, "resting with an area spell aims the game at the point")
    check(a.watch and a.watch.want.point[3] == 5, "and waits for the game's answer for that point")
    a.tick(0.5); check(#a.spoken == said, "nothing until the game has answered, however long")
    a.answer({ { name = "Goblin", side = "enemies" }, { name = "Lae'zel", side = "allies" }, { name = "Tav", side = "self" } })
    a.tick(0.02)
    check(a.last() == "hits allies: Lae'zel, you, catches Goblin" and a.queued[#a.queued] == a.last(),
        "allies first by name, then the rest, queued: " .. a.last())
    check(a.areaLog and #a.areaLog.caught == 3 and a.areaLog.game.off == 0.2, "each answer is logged with the game's aim")
    said = #a.spoken
    a.combat.restAt({ 5, 0, 6 })
    a.answer({ { name = "Goblin", side = "enemies" }, { name = "Lae'zel", side = "allies" }, { name = "Tav", side = "self" } })
    a.tick(0.02)
    check(#a.spoken == said, "the same set at the next rest is not said again")
    a.combat.restAt({ 9, 0, 9 }); a.answer({}); a.tick(0.02)
    check(a.last() == "catches nobody", "an empty area says so: " .. a.last())
    local many = {}
    for i = 1, 6 do many[i] = { name = "Goblin " .. i, side = "enemies" } end
    a.combat.restAt({ 9, 0, 10 }); a.answer(many); a.tick(0.02)
    check(a.last() == "catches 6 others", "many are counted: " .. a.last())
    -- No answer from the game (no preview there): nothing is said, the old set is not read.
    said = #a.spoken
    a.combat.restAt({ 9, 0, 12 }); a.tick(0.5); a.tick(0.6)
    check(#a.spoken == said and a.watch == nil and a.areaLog.gaveUp, "a point the game never answers for is only logged")
    -- A spell without an area: resting aims nothing and says nothing.
    a.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; a.tick()
    local aims = #a.areaAims; said = #a.spoken
    a.combat.restAt({ 2, 0, 2 }); a.tick(0.15)
    check(#a.areaAims == aims and #a.spoken == said and a.watch == nil, "a single-target spell does not aim at the resting point")
    -- Ice Knife on a goblin: the preview waits for the game's answer for the goblin, then the
    -- blast's others follow it.
    a.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }; a.tick()
    said = #a.spoken
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.tick(0.05); a.tick(0.1)
    check(a.watch and a.watch.want.entity == "GOB" and #a.spoken == said, "the preview waits for the game's answer for the creature")
    a.answer({ { name = "Goblin archer", side = "enemies" }, { name = "Lae'zel", side = "allies" } }); a.tick(0.02)
    check(a.last() == "85% to hit, hits allies: Lae'zel, catches Goblin archer",
        "the blast's others after the preview: " .. a.last())
    -- The cursor coming to rest on the goblin aimed at keeps its preview, the area's others
    -- after it: the point's aim cleared it (2026-12-10).
    local aimsBefore = #a.areaAims
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.combat.restAt({ 1, 0, 1 }, "gob"); a.tick(0.05); a.tick(0.1)
    check(#a.areaAims == aimsBefore and a.watch and a.watch.want.entity == "GOB",
        "resting on the creature aimed at leaves its aim alone")
    a.answer({ { name = "Goblin archer", side = "enemies" } }); a.tick(0.02)
    check(a.last() == "85% to hit, catches Goblin archer", "and its preview is said: " .. a.last())
    -- No answer: the preview alone, after the give-up.
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.tick(0.05); a.tick(0.1); a.tick(0.6); a.tick(0.5)
    check(a.last() == "85% to hit", "without the game's answer the preview is said alone: " .. a.last())
    -- A zone (Thunderwave) on a goblin: the game's preview of a zone names no creature, so it is
    -- aimed at the goblin's place, the answer for that direction is said each time, a silence
    -- says "No preview", and I uses it at that place (2026-12-10: "No preview" on every target).
    areas.Zone_Thunderwave = "zone"
    a.armed = { key = "Zone_Thunderwave/1", name = "Thunderwave", spell = "Zone_Thunderwave" }; a.tick()
    local zoneGob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 3, 0, 4 } }
    a.combat.review(zoneGob)
    check(a.areaAims[#a.areaAims] and a.areaAims[#a.areaAims][3] == 4, "a zone is aimed at the creature's place")
    check(a.watch and a.watch.want.zone and a.watch.want.point[1] == 3, "and waits for the game's answer that way")
    a.answer({ { name = "Goblin", side = "enemies" } }); a.tick(0.02)
    check(a.last() == "catches Goblin", "who the zone catches is said: " .. a.last())
    said = #a.spoken
    a.combat.review(zoneGob); a.answer({ { name = "Goblin", side = "enemies" } }); a.tick(0.02)
    check(#a.spoken == said + 1, "the same set on a chosen creature is said again")
    a.combat.review(zoneGob); a.tick(0.5); a.tick(0.6)
    check(a.last() == "No preview for this target", "no answer for a zone says so: " .. a.last())
    a.combat.review(zoneGob); a.answer({}); a.tick(0.02)
    local usedBeforeZone = #a.used
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeZone + 1 and type(a.used[#a.used]) == "table" and a.used[#a.used][3] == 4,
        "I uses the zone at the creature's place")
    -- Cancelling the spell gives the point aim back and stops waiting.
    a.combat.restAt({ 4, 0, 4 })
    a.armed = nil; a.tick()
    check(a.areaAims[#a.areaAims] == false and a.watch == nil, "unreadying gives the point back to the game")
    -- Chosen in the bar, not readied: I asks for the game's preview at the creature's place, as
    -- aimed, not on the creature, which a zone's preview never names (2026-12-10: "The game
    -- refused the action" on every target).
    a.combat.chose("Zone_Thunderwave", "Thunderwave", 1); a.tick()
    a.combat.review(zoneGob); a.answer({}); a.tick(0.02)
    a.taskMatch, a.pointMatch = false, false
    local usedBeforeChosen = #a.used
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeChosen and a.last() == "The game has not readied Thunderwave",
        "a chosen zone the game does not preview there is not clicked: " .. a.last())
    a.pointMatch = true
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeChosen + 1 and a.pointAsked.zone == true and a.pointAsked.point[3] == 4,
        "a chosen zone is clicked once the game previews it at the creature's place")
    a.taskMatch = nil
end

-- The threat key: who can attack the planned spot next turn, else the character's own, by name.
do
    local asked
    local t
    -- Each enemy's readings by name: { at, move, walk, reach }, and whether its line is clear.
    t = fixture({
        enemies = function() local out = {}; for _, row in ipairs(t.rows) do out[#out + 1] = { name = row.name } end; return out end,
        enemyReading = function(who, point)
            asked = point
            for _, row in ipairs(t.rows) do if row.name == who.name then return row.reading end end
        end,
        lineClear = function(from) for _, row in ipairs(t.rows) do if row.reading and row.reading.at == from then return row.line end end end })
    local function melee() return { at = { 0, 0, 0 }, move = 9, walk = 6 } end
    local function bow() return { at = { 20, 0, 0 }, move = 9, walk = 30, reach = 18 } end
    t.position = { 1, 0, 1 }
    t.combat.action("combatThreat", {})
    check(t.last() == "Not in combat", "out of a fight: " .. t.last())
    t.state.inCombat = true
    t.rows = { { name = "Andorn", reading = melee() }, { name = "Mari", reading = bow(), line = true },
        { name = "Haseid", reading = melee() }, { name = "Barton", reading = { at = { 80, 0, 0 }, move = 9, reach = 1.5 } } }
    t.combat.action("combatThreat", {})
    check(asked[1] == 1 and t.last() == "Melee: Andorn, Haseid. Ranged: Mari", "no planned spot, the character's own: " .. t.last())
    t.combat.planSpot({ 6, 0, 2 })
    t.rows = { { name = "Barton" } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "an enemy whose place cannot be read reaches nothing: " .. t.last())
    t.rows = { { name = "Barton", reading = { at = { 80, 0, 0 }, move = 9, reach = 1.5 } } }
    t.combat.action("combatThreat", {})
    check(asked[1] == 6 and t.last() == "No enemy can reach", "from the planned spot: " .. t.last())
    -- The rule: a walk longer than its movement is no melee; a reach after walking needs a clear
    -- line; a spell book that cannot be read counts as a bow's reach.
    t.rows = { { name = "Lae'zel", reading = { at = { 20, 0, 0 }, move = 9, walk = 15, reach = 1.5 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "a walk past its movement, a sword's reach: " .. t.last())
    t.rows[1].reading.walk = 8.9
    t.combat.action("combatThreat", {})
    check(t.last() == "Melee: Lae'zel", "a walk within its movement: " .. t.last())
    t.rows = { { name = "Mari", reading = bow(), line = false } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "a bow behind a wall: " .. t.last())
    t.rows = { { name = "Mari", reading = { at = { 20, 0, 0 }, move = 9, walk = 30 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "Ranged: Mari", "an unread spell book counts as a bow: " .. t.last())
    t.rows = { { name = "Mari", reading = { at = { 40, 0, 0 }, move = 9, walk = 50, reach = 18 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "out of walk and reach: " .. t.last())
end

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
-- The turn order overlay names itself by its ContextName, Combatants (CombatantsOverlay.xaml).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function widget(name, context, data)
        return { Type = "ls::UIWidget", GetProperty = function(_, key)
            return ({ Name = name, ContextName = context, DataContext = data })[key] end }
    end
    local fight = { CombatState = { Participants = {} } }
    local function fighter(uuid, roll, team)
        local e = { Uuid = { EntityUuid = uuid }, TurnBased = { CombatTeam = team or "1" },
            CombatParticipant = { CombatHandle = fight, Flags = "CanFight", InitiativeRoll = roll } }
        fight.CombatState.Participants[#fight.CombatState.Participants + 1] = e
        return e
    end
    local entities = { early = fighter("early", 20), late = fighter("late", 5), wyll = fighter("wyll", 4, "2"),
        goblin = fighter("goblin", 3, "3"), bandit = fighter("bandit", 2, "4"), tiefling = fighter("tiefling", 1, "5") }
    local hotbar = vm({ CurrentPlayer = vm({ SelectedCharacter = vm({ EntityUUID = "early" }) }) })
    local overlay = vm({ Combatants = {
        vm({ Order = 1, CurrentCombatant = vm({ EntityUUID = "late" }) }),
        vm({ Order = 2, CurrentCombatant = vm({ EntityUUID = "early" }) }),
        vm({ Order = 3, CurrentCombatant = vm({ EntityUUID = "wyll", PlayerRelation = "Ally" }) }),
        vm({ Order = 4, CurrentCombatant = vm({ EntityUUID = "goblin", PlayerRelation = "Enemy" }) }) } })
    local children = { widget("HotBar", "HotBar", hotbar), widget("CombatantsOverlay", "Combatants", overlay) }
    local root = { Type = "Canvas", VisualChildrenCount = #children, VisualChild = function(_, i) return children[i] end }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(uuid) return entities[uuid] end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end }
    -- The world's last scan: the server called the tiefling an ally.
    _G.WorldUI = { host = { visible = { tiefling = "allies" } } }
    local order = module("a11y-combat-host").new().order()
    _G.Ext, _G.Nav, _G.WorldUI = saved.Ext, saved.Nav, nil
    check(#order == 6 and order[1].name == "late" and order[1].order == 1,
        "the turn order comes from the overlay found by its ContextName, not from initiative")
    local enemy = {}
    for _, who in ipairs(order) do enemy[who.name] = who.enemy end
    check(enemy.wyll == false and enemy.goblin == true,
        "the side is the game's portrait tint, not the combat team: an ally in a team of its own is no enemy")
    check(enemy.tiefling == false, "with no tint the server's relation from the last scan decides before the team")
    check(enemy.bandit == true and enemy.late == false, "with neither, the combat team decides")
end

-- The readings an aim's answer is built from (h.aimReadings): the tooltip says whether it is the
-- readied action's; firing spot and flight are taken as the settled answer leaves them.
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local imp, mari = { Uuid = { EntityUuid = "imp" } }, { Uuid = { EntityUuid = "mari" } }
    local entry = { PathInterrupted = false, BlockedByRoof = false, ReachesTarget = true, EndPosition = { 10, 0, 0 },
        LaunchPosition = { 0, 1, 0 }, AimPosition = { 10, 1, 0 }, Target = imp, Blockers = {} }
    local targeting = { Target = { Target = imp }, CastStartPosition = { 0, 0, 0 } }
    local cast = { ClientSpellCastTargeting = targeting, ClientSpellPreviewTargeting = { CurrentIndex = 0 },
        ClientSpellPreviewProjectilePath = { Entries = { entry } } }
    local me = { Uuid = { EntityUuid = "tav" }, SpellCastIsCasting = { Cast = cast } }
    local task = { TaskTarget = vm({ EntityUUID = "imp" }), RootCastSpell = vm({ PrototypeID = "Projectile_FireBolt" }) }
    local uiProps = { ActiveTask = vm(task) }
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "tav" }), UIData = vm(uiProps) })
    local hotbar = { Type = "ls::UIWidget", GetProperty = function(_, key)
        return ({ Name = "HotBar", ContextName = "HotBar", DataContext = vm({ CurrentPlayer = player }) })[key] end }
    local root = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return hotbar end }
    local entities = { tav = me, imp = imp, mari = mari }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local routes = 0
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(u) return entities[u] end },
        Stats = { Get = function() return nil end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end,
        positionOf = function(e) return e == me and { 0, 0, 0 } or { 10, 0, 0 } end }
    _G.WorldUI = { host = { path = function() routes = routes + 1; return { reached = true, cost = 7 } end } }
    local h = module("a11y-combat-host").new()
    local r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == true and r.shot and r.shot.reaches == true and r.firing == nil,
        "the tooltip is the readied action's, the flight is read, and no firing spot where the character stands")
    task.RootCastSpell = vm({ PrototypeID = "Target_MainHandAttack" })
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == false, "a tooltip still for the last action says so")
    -- An item's slot (a scroll) names no spell, and its task's root spell is not the cast's:
    -- the answer is taken all the same (Scroll of Revivify, 2026-12-15).
    uiProps.ActiveSlot = vm({ Content = vm({ Name = "Scroll of Revivify" }) })
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == nil, "an item's slot does not throw the answer away")
    uiProps.ActiveSlot = nil
    targeting.CastStartPosition = { 6, 2, 0 }
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.firing and r.firing.walk == 7 and r.firing.rise == 2, "a firing spot 6 m off, walked 7 m")
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(routes == 1, "the walk there is asked once")
    -- The game's preview task: a readied action is previewed as a Spell task; the default
    -- attack's hover preview counts only while nothing is readied (h.previewMatches).
    local preview = { TaskType = "DefaultTargetAction", Target = { Target = imp } }
    me.ClientCharacter = { InputController = { PreviewTask = preview } }
    check(h.previewMatches(imp, "Projectile_FireBolt") == false, "the hover's default attack is no preview of a readied spell")
    check(h.previewMatches(imp, nil) == true, "with nothing readied it is the preview")
    preview.TaskType, preview.Spell = "Spell", { Prototype = "Projectile_FireBolt" }
    check(h.previewMatches(imp, "Projectile_FireBolt") == true, "the readied spell's own task is")
    check(h.previewMatches(mari, "Projectile_FireBolt") == false, "but not for another creature")
    -- A cast with no phase to read is not one under way; a preparing phase is a readied action.
    check(h.casting() == false, "a cast without a phase is not under way")
    cast.ClientSpellCastState = { CastPhase = "PrepareUpdate" }
    check(h.casting() == false, "a preparing phase is an action still readied")
    cast.ClientSpellCastState.CastPhase = "MovementUpdate"
    check(h.casting() == true, "a later phase is a cast under way")
    cast.ClientSpellCastState = nil
    -- An item thrown from its own slot: the game's Throw at its second step, the item already
    -- taken as what is thrown (Caustic Bulb, 2026-12-17).
    uiProps.ActiveSlot = vm({ Content = vm({ Name = "Caustic Bulb" }) })
    targeting.SpellTargetingState = 2
    targeting.Targets = { { TargetingType = "Throw", Target2 = { Target = mari } } }
    local thrown = h.targeting()
    check(thrown and thrown.throw == true and thrown.step == 2 and thrown.max == 1 and thrown.chosen == 1,
        "a thrown item's targeting is marked a throw")
    targeting.Targets = { { TargetingType = "Target", Target = imp } }
    check(h.targeting().throw == nil, "another action's target is not")
    uiProps.ActiveSlot = nil; targeting.SpellTargetingState = nil; targeting.Targets = nil
    -- A spell readied at a higher level is previewed under that level's own id (2026-12-09: Cure
    -- Wounds at level 2 had no preview); the stats name the spell it is cast from.
    _G.Ext.Stats.Get = function(id) if id == "Target_CureWounds_2" then return { RootSpellID = "Target_CureWounds" } end end
    preview.Spell = { Prototype = "Target_CureWounds_2" }
    check(h.previewMatches(imp, "Target_CureWounds") == true, "a higher level of the readied spell is its preview")
    check(h.previewMatches(imp, "Projectile_FireBolt") == false, "and no other spell's")
    _G.Ext.Stats.Get = function() return nil end
    -- A zone aimed at a creature's place: the game pulls its target in along the line from the
    -- caster, and that counts as the preview there (h.pointPreviewMatches, zone).
    preview.Spell, preview.Target = { Prototype = "Zone_Thunderwave" }, { Position = { 4, 0, 0.3 } }
    check(h.pointPreviewMatches({ 10, 0, 0 }, "Zone_Thunderwave", true) == true, "a zone's target pulled in along the line matches")
    check(h.pointPreviewMatches({ 10, 0, 0 }, "Zone_Thunderwave") == false, "but not for a point aimed at")
    check(h.pointPreviewMatches({ 0, 0, 10 }, "Zone_Thunderwave", true) == false, "nor another way from the caster")
    preview.Target = { Target = imp }
    preview.Spell = { Prototype = "Projectile_FireBolt" }
    -- The preview says what the cursor shows: the hit chance only while the game shows it, no
    -- damage (the game shows none, and its field keeps the last damaging action's numbers), and
    -- "cannot be healed" with its cause.
    task.CanExecute, task.LethalOutcome, task.Info = true, true, {}
    uiProps.HitChanceDesc = vm({ ShowDescription = true, TotalHitChance = 65, BaseHitChance = 70, Advantages = {}, Disadvantages = {} })
    uiProps.DamagePreviewWithResistances = vm({ Min = 4, Max = 7 })
    local p = h.preview()
    check(p.hit == 65 and p.lethal == true and p.min == nil and p.max == nil, "a shown hit chance is read, the damage never")
    uiProps.HitChanceDesc = vm({ ShowDescription = false, TotalHitChance = 100 })
    p = h.preview()
    check(p.hit == nil, "a hit chance the cursor does not show (a heal's 100%) is not said")
    task.TargetCanBeHealed, task.TargetHealBlockCause = false, "Undead"
    p = h.preview()
    check(#p.info == 2 and p.info[1] == "Target cannot be healed" and p.info[2] == "Undead",
        "a target that cannot be healed says so, with the game's cause: " .. table.concat(p.info, " | "))
    _G.Ext, _G.Nav, _G.WorldUI = saved.Ext, saved.Nav, nil
end

-- The controller HUD has no HotBar: the player comes from the Minimap (or ActionResources_c).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function widget(name, context, data)
        return { Type = "ls::UIWidget", GetProperty = function(_, key)
            return ({ Name = name, ContextName = context, DataContext = data })[key] end }
    end
    local fight = { CombatState = { Participants = {} } }
    local me = { Uuid = { EntityUuid = "tav" }, TurnBased = { CombatTeam = "1", IsActiveCombatTurn = true },
        CombatParticipant = { CombatHandle = fight, Flags = "CanFight", InitiativeRoll = 10 } }
    fight.CombatState.Participants[1] = me
    local pcp = { EndTurnRequested = true }
    local slotContent = vm({ Name = "Fire Bolt", PrototypeID = "Projectile_FireBolt", SpellSlotLevel = 0 })
    local uiData = { ActiveSlot = vm({ SlotIndex = 3, Content = slotContent }), CurrentPartyCharactersInTurn = {} }
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "tav", Name = "Tav", PlayerCharacterProperties = vm(pcp),
            StatusEffects = { vm({ Name = "Bless" }), vm({ Name = "" }), vm({ Name = "Poisoned" }) } }),
        UIData = vm(uiData) })
    local children = { widget("Minimap", nil, vm({ CurrentPlayer = player })) }
    local root = { Type = "Canvas", VisualChildrenCount = #children, VisualChild = function(_, i) return children[i] end }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local subscribed, keyboardMode, postUpdate, hovers = 0, false, nil, {}
    local picking = { Activated = true }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(uuid) return uuid == "tav" and me or nil end,
        OnSystemPostUpdate = function(_, fn) subscribed = subscribed + 1; postUpdate = fn; return 1 end, Unsubscribe = function() end },
        ClientUI = { GetPickingHelper = function() return picking end },
        Navigation = { WriteHover = function(p, e) hovers[#hovers + 1] = { p = p, e = e }; return true, "hover written" end,
            CanOwnInput = function() return keyboardMode end },
        Utils = { PrintError = function(line) error(line) end },
        -- The graph's own flag stays on the pad until an arrow, Enter, Tab or Space: the world's
        -- device (Ext.Navigation.CanOwnInput) is the one that counts.
        Graph = { IsKeyboardMode = function() return false end, CanOwnPad = function() return true end },
        Input = { InjectRawInput = function() error("no click on the pad") end }, StaticData = { GetAll = function() return {} end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end, positionOf = function() return { 1, 2, 3 } end }
    local h = module("a11y-combat-host").new()
    local state = h.state()
    check(state and state.inCombat and state.actor.name == "Tav", "the fight is read from the Minimap's player on the controller HUD")
    check(state.endTurnRequested == true, "the end-turn request is read from the character")
    check(table.concat(state.actor.conditions, ",") == "Bless,Poisoned",
        "the effects are the portrait's, by name, an unnamed one left out: " .. table.concat(state.actor.conditions, ","))
    local armed = h.armed()
    check(armed and armed.name == "Fire Bolt", "the readied action is read without a HotBar")
    h.aim(me)
    check(subscribed == 0, "on the pad the layer never installs its aim override over the game's own hover")
    local ok, reason = h.useOn(me)
    check(not ok and reason == "On the pad, A uses the readied action", "on the pad the layer's click is refused, saying why")
    keyboardMode = true
    h.aim(me); check(subscribed == 1, "the keyboard still installs its aim override, though the graph still counts the pad")
    postUpdate()
    check(#hovers == 1 and hovers[1].e == me and hovers[1].p[3] == 3,
        "each frame the fork builds the hover for the aimed entity, at its position (one rule with ActAt)")
    h.aimPoint({ 4, 5, 6 }); postUpdate()
    check(hovers[2].e == nil and hovers[2].p[1] == 4, "a point is aimed with no entity")
    -- On the pad, a d-pad target said (h.aim) leaves the flick cell's point aimed.
    keyboardMode = false
    h.aim(me); postUpdate()
    check(hovers[3] and hovers[3].e == nil and hovers[3].p[1] == 4, "on the pad an entity aim leaves the stepped point in place")
    keyboardMode = true
    -- A click is the game's own Action1 event, pressed and a frame later released, on what the
    -- hover names; no raw click is injected (it dies while the keyboard and mouse belong to no
    -- player, after the pad), so the game casts and charges for it itself.
    local nextTicks, injected = {}, {}
    Ext.OnNextTick = function(fn) nextTicks[#nextTicks + 1] = fn end
    local function frame() local run = nextTicks; nextTicks = {}; for _, fn in ipairs(run) do fn() end end
    local fired = {}
    Ext.Input = { InjectRawInput = function(input) injected[#injected + 1] = input; return true end,
        FireInputEvent = function(name, pressed) fired[#fired + 1] = name .. (pressed and "+" or "-"); return true, "id=1" end }
    Ext.Utils.Print, Ext.Utils.MonotonicTime = function() end, function() return 1000 end
    Ext.IO = { SaveFile = function() end }
    check(h.useOn(me), "the keyboard clicks")
    frame(); frame(); frame()
    check(table.concat(fired, " ") == "Action1+ Action1-" and #injected == 0,
        "Action1 is fired, pressed then released, nothing injected: " .. table.concat(fired, " "))
    -- The game's pointer on its interface with no free spot to rest it: no click, and the caller
    -- is told why instead of the click going (fireOn's settled).
    fired = {}
    local rests, outcome = 0, nil
    Ext.Graph.MouseOver = function() return { OverUI = true, Element = {}, Width = 1000, Height = 800 } end
    Ext.Input.RestCursor = function() rests = rests + 1; return true, true, "rested" end
    check(h.useOn(me, function(ok, why) outcome = { ok = ok, why = why } end), "a click with the pointer covered is under way")
    for _ = 1, 20 do frame() end
    check(rests == 6 and #fired == 0 and outcome and outcome.ok == false
        and outcome.why == "The game's pointer lies on its interface, with no free spot to rest it",
        "every spot tried, nothing clicked, and the caller told why: " .. rests .. " " .. tostring(outcome and outcome.why))
    Ext.Graph.MouseOver, Ext.Input.RestCursor = nil, nil
    outcome = nil
    check(h.useOn(me, function(ok) outcome = ok end), "the keyboard clicks again")
    frame(); frame(); frame()
    check(outcome == true and table.concat(fired, " ") == "Action1+ Action1-", "and the caller is told the click went")
    fired = {}
    -- The menu: the game's ContextMenu event, the same way.
    fired = {}
    check(h.contextMenu(me), "the keyboard asks for the menu")
    frame(); frame(); frame()
    check(table.concat(fired, " ") == "ContextMenu+ ContextMenu-" and #injected == 0,
        "ContextMenu is fired, pressed then released, nothing injected: " .. table.concat(fired, " "))
    -- A move in a fight: the readied action is cancelled first, then Action1 on the point.
    fired = {}
    local cancelled = 0
    uiData.ActiveSlot = vm({ SlotIndex = 3, Content = slotContent })
    children[2] = widget("HotBar", nil, vm({ ActionCancelCommand = { CanExecute = function() return true end,
        Execute = function() cancelled = cancelled + 1; uiData.ActiveSlot = nil end } }))
    root.VisualChildrenCount = #children
    check(h.moveTo({ 7, 0, 8 }), "the keyboard moves")
    frame(); frame(); frame()
    check(cancelled == 1 and table.concat(fired, " ") == "Action1+ Action1-",
        "the readied action is cancelled and the point clicked: " .. cancelled .. " " .. table.concat(fired, " "))
    postUpdate()
    check(hovers[#hovers].e == nil and hovers[#hovers].p[1] == 7, "the hover names the point walked to")
    -- On the pad a move is the pad's own A on the point.
    keyboardMode = false
    local taps = {}
    Ext.Graph.TapPad = function(button) taps[#taps + 1] = button; return true end
    local savedKeys = _G.WorldKeys; _G.WorldKeys = { padButtons = { A = 0, X = 2 } }
    fired = {}
    check(h.moveTo({ 9, 0, 9 }), "the pad moves")
    frame(); frame(); frame()
    check(#taps == 1 and taps[1] == 0 and #fired == 0, "on the pad the move is A, no event fired")
    _G.WorldKeys = savedKeys
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end
-- The combat log is followed by its entries, not their places: the game inserts a late damage
-- line and the death above a remark it already showed (live 2026-12-04).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function entry(line) return vm({ CtxTransText = vm({ Text = line }), Entries = {} }) end
    local groups = { entry("Andorn used Main Hand Attack."), entry("Astarion was hit, 5 bludgeoning."),
        entry("Astarion: Ugh.") }
    local minimap = { Type = "ls::UIWidget", GetProperty = function(_, key)
        return ({ Name = "Minimap", DataContext = vm({ Data = vm({ CombatLog = vm({ EntryGroups = groups }) }) }) })[key] end }
    local root = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return minimap end }
    local saved = { Ext = _G.Ext }
    local loca = { hef4a8757g53eag4970gbb6cga7b2da0c21fe = "[1] was spotted by [2] in a clearly lit area.",
        h9b3fc3a8gde15g4893gadd4gbd074ae2bd0f = "[1] was spotted by [2] in a lightly obscured area due to [3]." }
    _G.Ext = { UI = { GetRoot = function() return root end }, Utils = { MonotonicTime = function() return 1000 end },
        IO = { SaveFile = function() end }, Loca = { GetTranslatedString = function(h) return loca[h] or "" end } }
    local h = module("a11y-combat-host").new()
    local seen = h.logSince(nil)
    check(seen == 3, "the log's baseline is its length")
    table.insert(groups, 3, entry("Astarion was hit, 6 piercing."))
    table.insert(groups, 4, entry("Astarion downed by Andorn."))
    local count, fresh = h.logSince(seen)
    check(count == 5 and #fresh == 2 and fresh[1] == "Astarion was hit, 6 piercing." and fresh[2] == "Astarion downed by Andorn.",
        "lines inserted above one already said are read, in order, and the old last line is not said again: "
        .. table.concat(fresh, " / "))
    groups[#groups + 1] = entry("Lae'zel used Charge.")
    count, fresh = h.logSince(count)
    check(count == 6 and #fresh == 1 and fresh[1] == "Lae'zel used Charge.", "a line added at the end is read once")
    for i = 1, 20 do groups[#groups + 1] = entry("Line " .. i) end
    count, fresh = h.logSince(count)
    check(count == 26 and #fresh == 20 and fresh[20] == "Line 20", "twenty lines at once are all read: " .. #fresh)
    -- A load refills the log with new objects only: taken as read, nothing said.
    for i = 1, #groups do groups[i] = entry("Old " .. i) end
    count, fresh = h.logSince(count)
    check(count == 26 and #fresh == 0, "the log refilled after a load is not read out: " .. #fresh)
    groups[#groups + 1] = entry("Mari used Ranged Attack.")
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Mari used Ranged Attack.", "a line after the refill is read")
    -- A full log the game trims from the front by more than it adds between two polls: fewer
    -- entries than seen is no refill, and the new line is read.
    for _ = 1, 3 do table.remove(groups, 1) end
    groups[#groups + 1] = entry("Haseid downed by Lae'zel.")
    count, fresh = h.logSince(count)
    check(count == 25 and #fresh == 1 and fresh[1] == "Haseid downed by Lae'zel.",
        "a line that comes as the game trims more than it adds is read: " .. table.concat(fresh, " / "))
    -- A load that shows the log empty before refilling it: the refill is not read out either.
    local kept = groups
    groups = {}
    count, fresh = h.logSince(count)
    groups = kept
    for i = 1, #groups do groups[i] = entry("Loaded " .. i) end
    count, fresh = h.logSince(count)
    check(#fresh == 0, "a refill after the log stood empty is not read out: " .. #fresh)
    -- The game builds a spotted line from the entry itself; its group has no text (live 2026-12-06).
    local function spotted(props)
        props.SpottedParam, props.SpotterParam = vm({ Text = "Astarion" }), vm({ Text = "Dead Warrior" })
        local e = vm(props); e.Type = "ls.VMStealthSpottedEntry"
        return vm({ CtxTransText = vm({ Text = "" }), Entries = { e } })
    end
    groups[#groups + 1] = spotted({})
    groups[#groups + 1] = spotted({ StatusParam = vm({ Text = "Darkness" }) })
    count, fresh = h.logSince(count)
    check(#fresh == 2 and fresh[1] == "Astarion was spotted by Dead Warrior in a clearly lit area."
        and fresh[2] == "Astarion was spotted by Dead Warrior in a lightly obscured area due to Darkness.",
        "a spotted entry is read from its own template: " .. table.concat(fresh, " / "))
    -- An empty first parameter leaves no separator at the start (". Kampfrunde 2", live 2026-12-06).
    groups[#groups + 1] = vm({ CtxTransText = vm({ Text = "[1]. Round [2]", Params = { vm({ Text = "" }), vm({ Text = "2" }) } }), Entries = {} })
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Round 2", "a round line starts with its words: " .. tostring(fresh[1]))
    -- A log as it was is not read again; a line slipped in under the same count, first and last
    -- entry is still found by the read every five seconds, and logged (2026-12-07).
    local reads, clock = 0, 1000
    local entryGroups = groups
    _G.Ext.Utils.MonotonicTime = function() return clock end
    local warned = {}
    _G.Ext.Utils.PrintWarning = function(text) warned[#warned + 1] = text end
    local plain = setmetatable({}, { __index = function(_, i) reads = reads + 1; return entryGroups[i] end,
        __len = function() return #entryGroups end })
    groups = plain
    count, fresh = h.logSince(count)
    local before = reads
    count, fresh = h.logSince(count)
    check(#fresh == 0 and reads - before <= 2, "an unchanged log is not copied: " .. (reads - before) .. " reads")
    entryGroups[#entryGroups - 1] = entry("Slipped in.")
    count, fresh = h.logSince(count)
    check(#fresh == 0, "a line under an unchanged count, first and last waits for the check")
    clock = clock + 6000
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Slipped in." and #warned == 1, "the check reads it and logs the miss: " .. #fresh .. ", " .. #warned)
    _G.Ext = saved.Ext
end
-- A lower count from the host is the game trimming a full log: the new baseline, and the line
-- the host found new is still said.
do
    local t
    t = fixture({ logSince = function() return t.count, t.fresh or {}, {} end })
    t.state.inCombat = true
    t.count = 30; t.tick(0.3)
    local function said(line) local n = 0; for _, q in ipairs(t.queued) do if q == line then n = n + 1 end end; return n end
    t.count, t.fresh = 28, { "Haseid downed by Lae'zel." }; t.tick(0.3)
    check(said("Haseid downed by Lae'zel.") == 1 and t.combat.status().logSeen == 28,
        "a line under a lower count is said, and the count is the new baseline: " .. t.last())
    t.fresh = {}; t.tick(0.3)
    check(said("Haseid downed by Lae'zel.") == 1 and t.combat.status().logSeen == 28, "and said once")
end
-- End turn requested and taken back, as the button shows it; the turn ending is not a cancel.
do
    local g = fixture()
    g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true; g.state.endTurnRequested = false
    g.tick(); g.tick()
    local n = #g.queued
    g.state.endTurnRequested = true; g.tick()
    check(g.queued[n + 1] == "End turn requested", "an end-turn request is announced: " .. tostring(g.queued[n + 1]))
    g.state.endTurnRequested = false; g.tick()
    check(g.queued[n + 2] == "End turn cancelled", "taking it back is announced: " .. tostring(g.queued[n + 2]))
    g.state.endTurnRequested = true; g.tick()
    g.state.endTurnRequested = false; g.state.myTurn = false; g.state.acting = { "Imp" }; g.state.actingEnemy = true; g.tick()
    check(g.queued[#g.queued] == "Imp's turn, enemy", "the turn passing is not called a cancel: " .. tostring(g.queued[#g.queued]))
end
-- In a shared turn the button is the selected character's: picking another whose request differs
-- is no cancel.
do
    local g = fixture()
    g.state.inCombat = true; g.state.acting = { "Tav", "Lae'zel" }; g.state.myTurn = true
    g.state.actor = { name = "Lae'zel", health = { hp = 10, max = 10 } }; g.state.endTurnRequested = false
    g.tick(); g.tick()
    g.state.endTurnRequested = true; g.tick()
    local n = #g.queued
    g.state.actor = { name = "Tav", health = { hp = 10, max = 10 } }; g.state.endTurnRequested = false; g.tick()
    local said = table.concat(g.queued, " | ", n + 1)
    check(not said:find("cancelled", 1, true), "switching characters is not called a cancel: " .. said)
end
-- Who may level up: the party's own view (PartyView.Characters), so a companion waiting in camp
-- is not named however near; without the view, the members within 40 m.
do
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local function member(id, x, level, available)
        return { Uuid = { EntityUuid = id }, PartyMember = {}, Position = { x, 0, 0 }, Health = { Hp = 10, MaxHp = 10 },
            EocLevel = level and { Level = level } or nil, AvailableLevel = available and { Level = available } or nil }
    end
    local tav, gale, karlach, far = member("tav", 0, 2, 3), member("gale", 5, 2, 2), member("karlach", 8, 2, 3), member("wyll", 60, 2, 3)
    local loose = member("loose", 3)
    local view = { Characters = { tav, gale } }
    tav.PartyMember.Party = { PartyView = view }
    local all = { tav, gale, karlach, far, loose }
    _G.Ext = { Entity = { GetAllEntitiesWithComponent = function() return all end },
        Utils = { MonotonicTime = function() return 0 end }, Loca = { GetTranslatedString = function() return "" end } }
    _G.Nav = { me = function() return tav end, nameOf = function(e) return e.Uuid.EntityUuid end,
        positionOf = function(e) return e.Position end }
    local h = module("a11y-combat-host").new()
    local function names(list)
        local out = {}
        for _, m in ipairs(list or {}) do out[#out + 1] = m.id .. (m.ready and "+" or "") end
        return table.concat(out, " ")
    end
    check(names(h.levels()) == "tav+ gale", "the party's view is who may level up, not a camp companion near by: " .. names(h.levels()))
    check(names(h.party()) == "tav gale", "and whose harm out of a fight is said: " .. names(h.party()))
    tav.PartyMember.Party = nil
    check(names(h.levels()) == "tav+ gale karlach+", "without the view, the members within 40 m with a level: " .. names(h.levels()))
    check(names(h.party()) == "tav gale karlach loose", "and within 40 m for harm: " .. names(h.party()))
    _G.Nav.me = function() return nil end
    check(h.levels() == nil and h.party() == nil, "no selected character, no list")
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end

for _, name in ipairs({ "a11y-combat-host", "a11y-graph-combat" }) do
    check(loadfile(root .. "/lua/" .. name .. ".lua") ~= nil, "parse " .. name)
end
-- Harm out of a fight (live 2026-12-01, a fire trap): the party's health drops are gathered
-- for a moment and said at once, interrupting, with the shooter's place; a walk stops; the
-- check and the remark after it are said; a status is said once.
do
    local g = fixture()
    g.party = { { id = "tav", name = "Tav", health = { hp = 12, max = 12 } }, { id = "gale", name = "Gale", health = { hp = 10, max = 10 } } }
    g.lines = { "old" }; g.kinds = { "" }
    g.tick()
    check(#g.spoken == 0, "nothing is said before anything happens: " .. tostring(g.spoken[1]))
    g.lines[2] = "Tav succeeds a check (Perception)"; g.kinds[2] = "ls.VMRollFinishedEntry"
    g.tick()
    g.lines[3] = "Tav: Glowing eyes bode no good."; g.kinds[3] = "ls.VMAutomaticDialogEntry"
    g.lines[4] = "Shadowheart: idle chatter"; g.kinds[4] = "ls.VMAutomaticDialogEntry"
    g.tick()
    check(g.spoken[1] == "Tav succeeds a check (Perception)" and g.spoken[2] == "Tav: Glowing eyes bode no good.",
        "a check and the remark after it are said: " .. tostring(g.spoken[1]) .. " / " .. tostring(g.spoken[2]))
    g.walking = true
    g.clock = g.clock + 5
    g.lines[5] = "Statue shoots Tav for 7 fire damage"; g.kinds[5] = "ls.VMHitDamagedEntry"
    g.lines[6] = "Tav gets status Burning"; g.kinds[6] = "ls.VMStatusAddedEntry"
    g.party[1].health = { hp = 5, max = 12 }; g.party[2].health = { hp = 7, max = 10 }
    local before = #g.spoken
    g.tick()
    check(#g.spoken == before, "a volley is gathered before it is said")
    g.tick(); g.tick()
    local said = g.spoken[before + 1] or ""
    check(said == "Walk stopped. Tav: minus 7, 5 of 12 health; Gale: minus 3, 7 of 10 health. Source: Statue, northwest, 6.0 m",
        "the volley names who lost what, the walk stop and the source: " .. said)
    check(g.spoken[before + 2] == "Tav gets status Burning", "the status follows: " .. tostring(g.spoken[before + 2]))
    g.walking = false
    g.lines[7] = "Tav gets status Burning"; g.kinds[7] = "ls.VMStatusAddedEntry"
    g.party[1].health = { hp = 2, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Tav: minus 3, 2 of 12 health" and #g.spoken == before + 1,
        "the same status and the same source are not repeated at once: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    g.lines[8] = "Tav was spotted by Goblin in a clearly lit area."; g.kinds[8] = "ls.VMStealthSpottedEntry"
    g.tick()
    check(g.spoken[#g.spoken] == "Tav was spotted by Goblin in a clearly lit area.", "being spotted while sneaking is said: " .. tostring(g.spoken[#g.spoken]))
    -- A heal on the party, with its amount, in the game's words (2026-12-09: unsaid out of a fight).
    g.lines[9] = "Gale healed Tav by 12 hit points."; g.kinds[9] = "ls.VMHealedEntry"
    g.lines[10] = "Goblin healed Goblin by 3 hit points."; g.kinds[10] = "ls.VMHealedEntry"
    g.party[1].health = { hp = 12, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Gale healed Tav by 12 hit points." and #g.spoken == before + 1,
        "a heal on the party is said, one elsewhere is not: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    -- The outcome of the party's own action is said out of a fight (2026-12-11: a web shot,
    -- its damage unsaid); another's action and its outcome are not.
    g.lines[11] = "Tav used Ranged Attack on Web."; g.kinds[11] = "ls.VMSpellEntry"
    g.lines[12] = "Web was hit and takes 3 piercing damage."; g.kinds[12] = "ls.VMHitDamagedEntry"
    g.lines[13] = "Goblin used Ranged Attack on Rat."; g.kinds[13] = "ls.VMSpellEntry"
    g.lines[14] = "Rat was hit and takes 2 piercing damage."; g.kinds[14] = "ls.VMHitDamagedEntry"
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Web was hit and takes 3 piercing damage." and #g.spoken == before + 1,
        "the damage the party deals is said, another's is not: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    g.state.inCombat = true; g.party[1].health = { hp = 1, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    for i = before + 1, #g.spoken do check(not g.spoken[i]:find("minus"), "in a fight the log speaks, not the health watch: " .. g.spoken[i]) end
end

-- The steered character (2026-12-05): its name is said when it changes (F1-F4, [ and ], a
-- portrait click), not when the game loads, and in a fight not again when the turn
-- announcement names it, whether the game selects the character before or after the turn.
do
    local g = fixture()
    local function said(name) local n = 0; for _, t in ipairs(g.spoken) do if t == name then n = n + 1 end end; return n end
    g.state.actor = { id = "tav", name = "Tav" }
    g.tick()
    check(#g.spoken == 0, "the character seen first is not announced: " .. tostring(g.spoken[1]))
    g.state.actor = { id = "gale", name = "Gale" }; g.tick()
    check(g.last() == "Gale" and #g.spoken == 1, "a switch out of a fight says who is steered now: " .. g.last())
    g.tick()
    check(#g.spoken == 1, "the same character is not said again")
    g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true
    g.state.actor = { id = "tav", name = "Tav" }
    for _ = 1, 4 do g.tick() end
    check(said("Tav") == 0 and g.last():find("^Your turn, Tav"), "a turn that selects the character names it once: " .. g.last())
    g.state.actor = { id = "sh", name = "Shadowheart" }; g.tick()
    g.state.acting = { "Shadowheart" }
    for _ = 1, 4 do g.tick() end
    check(said("Shadowheart") == 0 and g.last():find("^Your turn, Shadowheart"),
        "a selection a moment before its turn is announced is not said twice: " .. g.last())
    g.state.acting = { "Shadowheart", "Gale" }
    for _ = 1, 4 do g.tick() end
    local before = #g.spoken
    g.state.actor = { id = "gale", name = "Gale" }; g.tick()
    check(#g.spoken == before, "in a fight the name waits a moment for a turn announcement")
    g.tick(); g.tick()
    check(g.last() == "Gale" and #g.spoken == before + 1, "a switch within a shared turn says who is steered: " .. g.last())
end

-- Experience from the log, out of a fight and in one (2026-12-13: Trials of Tav's reward after a
-- fight went unsaid), the same amount to several party members said once; a level waiting to be
-- taken is said once per character, again only after it was taken.
do
    local levels = { { id = "tav", name = "Tav", ready = false }, { id = "gale", name = "Gale", ready = false } }
    local g = fixture({ levels = function() return levels end })
    g.party = { { id = "tav", name = "Tav", health = { hp = 12, max = 12 } } }
    g.lines = { "old" }; g.kinds = { "" }
    g.tick()
    check(#g.spoken == 0, "nothing is said at the start: " .. tostring(g.spoken[1]))
    g.lines[2] = "Tav gains 110 experience."; g.kinds[2] = "ls.VMXpGainedEntry"
    g.tick()
    check(g.last() == "Tav gains 110 experience.", "experience out of a fight is said: " .. g.last())
    g.state.inCombat = true; g.tick()
    local before = #g.spoken
    g.lines[3] = "Rat dies."; g.kinds[3] = "ls.VMEntityDiedEntry"
    g.lines[4] = "Tav gains 36 experience."; g.kinds[4] = "ls.VMXpGainedEntry"
    g.lines[5] = "Gale gains 36 experience."; g.kinds[5] = "ls.VMXpGainedEntry"
    g.lines[6] = "Gale gains 5 experience."; g.kinds[6] = "ls.VMXpGainedEntry"
    g.tick()
    check(g.spoken[before + 1] == "Rat dies." and g.spoken[before + 2] == "Experience: 36 each for 2 party members"
        and g.spoken[before + 3] == "Gale gains 5 experience." and #g.spoken == before + 3,
        "a shared amount is said once, another as the game says it: " .. table.concat(g.spoken, " | ", before + 1))
    -- Two kills in one poll: a member has two lines of the same amount, so no count is made up.
    before = #g.spoken
    for i, who in ipairs({ "Tav", "Gale", "Tav", "Gale" }) do
        g.lines[6 + i] = who .. " gains 36 experience."; g.kinds[6 + i] = "ls.VMXpGainedEntry"
    end
    g.tick()
    check(#g.spoken == before + 4 and g.spoken[before + 1] == "Tav gains 36 experience.",
        "lines naming a member twice are said as the game says them: " .. table.concat(g.spoken, " | ", before + 1))
    levels[2].ready = true
    g.tick(5)
    check(g.last() == "Gale can level up", "a level ready is said: " .. g.last())
    before = #g.spoken
    g.tick(5); g.tick(5)
    check(#g.spoken == before, "a level ready is said once")
    levels[2].ready = false; g.tick(5)
    levels[2].ready = true; g.tick(5)
    check(g.last() == "Gale can level up" and #g.spoken == before + 1, "the next level is said again: " .. g.last())
end

-- Several targets (Magic Missile's three darts) and a pool of hit points (Sleep's 24), from the
-- game's own list of the targets taken (host.targeting; seen live 2026-12-15). Each one taken is
-- said with its place in the count, the click that takes the last is the cast, and Shift+Enter
-- casts with fewer.
do
    local tg, forced = nil, 0
    local m = fixture({ targeting = function() return tg end, forceCast = function() forced = forced + 1; return true end })
    m.tick()
    tg = { max = 3, chosen = 0, names = {} }
    m.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    m.tick()
    check(m.last() == "Aiming Magic Missile, targets: 3", "readying says how many targets: " .. m.last())
    local barton = { id = "barton", entity = "BARTON", name = "Barton", kind = "enemies", position = { 1, 0, 1 } }
    local haseid = { id = "haseid", entity = "HASEID", name = "Haseid", kind = "enemies", position = { 2, 0, 1 } }
    m.combat.review(barton); m.tick(); m.tick()
    check(m.combat.action("castNow") and m.last() == "No targets chosen yet" and forced == 0,
        "Shift+Enter with no target taken casts nothing: " .. m.last())
    local said = #m.spoken
    check(m.combat.action("interactReview", { item = barton }) and m.used[#m.used] == "BARTON" and #m.spoken == said,
        "a click that takes one target of several is not called a cast")
    tg = { max = 3, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 3", "the target the game took is said with the count: " .. m.last())
    check(m.combat.action("aimDetails") and m.last():find("targets chosen: 1 of 3", 1, true), "O says the count: " .. m.last())
    -- A click the game's list does not grow after was refused.
    m.combat.review(haseid); m.tick(); m.tick()
    m.combat.action("interactReview", { item = haseid })
    said = #m.spoken
    for _ = 1, 10 do m.tick() end
    check(m.last() == "The game refused the action" and #m.spoken == said + 1, "a target not taken is said once: " .. m.last())
    m.combat.action("interactReview", { item = haseid })
    tg = { max = 3, chosen = 2, names = { "Barton", "Haseid" }, canForce = true }
    m.tick()
    check(m.last() == "Haseid, target 2 of 3", "the second: " .. m.last())
    for _ = 1, 10 do m.tick() end
    check(m.last() == "Haseid, target 2 of 3", "a target taken is not called refused later: " .. m.last())
    -- The last one is the cast.
    m.combat.action("interactReview", { item = haseid })
    check(m.last() == "Magic Missile on Haseid", "the click that takes the last target is the cast: " .. m.last())
    tg = { max = 3, chosen = 3, names = { "Barton", "Haseid", "Haseid" }, canForce = true }
    m.tick()
    check(m.last() == "Magic Missile on Haseid", "the target that fills the count is not said again: " .. m.last())
    -- Enter on the creature under the cursor takes a target the same way.
    tg = { max = 3, chosen = 0, names = {} }
    m.tick()
    said = #m.spoken
    m.combat.action("interactCursor", { cursor = { 1, 0, 1 }, under = barton })
    check(#m.spoken == said, "Enter that takes one target of several is not called a cast")
    tg = { max = 3, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 3", "and the game's list says it: " .. m.last())
    check(m.combat.action("castNow") and forced == 1 and m.last() == "Casting Magic Missile, targets: 1",
        "Shift+Enter casts with the targets taken: " .. m.last())
    -- Sleep: the pool, and what is left of it after each target.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    tg = { max = 6, pool = 24, left = 24, chosen = 0, names = {} }
    m.armed = { key = "Target_Sleep/1", name = "Sleep", spell = "Target_Sleep" }
    m.tick()
    check(m.last() == "Aiming Sleep, targets: up to 6, hit points: 24", "readying a pool spell says the pool: " .. m.last())
    m.combat.review(barton); m.tick(); m.tick()
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 22, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 6, hit points left: 22", "a pool target says what is left: " .. m.last())
    check(m.combat.action("aimDetails") and m.last():find("targets chosen: 1 of 6, hit points left: 22", 1, true),
        "O says the pool left: " .. m.last())
    -- A target the game names nothing for is said by the count alone.
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 20, chosen = 2, names = { "Barton", "" }, canForce = true }
    m.tick()
    check(m.last() == "targets chosen: 2 of 6, hit points left: 20", "a target without a name is said by its count: " .. m.last())
    -- The game casting by itself before the count is reached empties its list: no refusal.
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 24, chosen = 0, names = {} }
    said = #m.spoken
    for _ = 1, 10 do m.tick() end
    check(#m.spoken == said, "a list emptied after a click is not called a refusal: " .. m.last())
    -- An action with one target says nothing new.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    tg = { max = 1, chosen = 0, names = {} }
    m.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    m.tick()
    check(m.last() == "Aiming Fire Bolt", "one target is aimed as before: " .. m.last())
    check(m.combat.action("castNow") and forced == 1 and m.last() == "Fire Bolt takes only one target",
        "Shift+Enter with a one-target action casts nothing and says why: " .. m.last())
    -- A choice from the bar the game has not readied has no count to read: that is said.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    m.combat.chose("Projectile_MagicMissile", "Magic Missile"); m.tick()
    check(m.combat.action("castNow") and forced == 1 and m.last() == "The game has not readied Magic Missile",
        "Shift+Enter on a choice the game has not readied says so: " .. m.last())
end

-- An item thrown from its own slot is at the cast's second step from the start, but takes a
-- creature as well as a place: it is aimed at creatures like any action, with no prompt for a
-- destination (Caustic Bulb, 2026-12-17).
do
    local tg = { max = 1, chosen = 1, names = { "Caustic Bulb" }, step = 2, throw = true }
    local b = fixture({ targeting = function() return tg end })
    b.tick()
    b.armed = { key = "Caustic Bulb/", name = "Caustic Bulb", spell = "Throw_Throw" }
    b.tick(); b.tick()
    check(b.last() == "Aiming Caustic Bulb", "a thrown item is not asked for a destination: " .. b.last())
    local bird = { id = "bird", entity = "BIRD", name = "Exhausted Bird", kind = "neutrals", position = { 2, 0, 2 } }
    b.preview = { canExecute = true, hit = 65, info = {} }
    b.combat.review(bird); b.tick(); b.tick()
    check(b.aimed[#b.aimed] == "BIRD" and b.last():find("65%% to hit"), "a creature is aimed at with a thrown item readied: " .. b.last())
    check(b.combat.action("interactReview", { item = bird }) and b.used[#b.used] == "BIRD" and b.last() == "Caustic Bulb on Exhausted Bird",
        "and I throws it at the creature: " .. b.last())
    -- At a place the game refuses, Enter says why and throws nothing; at one it takes, it throws.
    local used = #b.used
    b.preview = { canExecute = false, info = { "Too heavy to Throw." } }
    b.combat.action("interactCursor", { cursor = { 9, 0, 9 } })
    check(#b.used == used and b.last() == "Too heavy to Throw.", "a thrown item is not thrown at a place the game refuses: " .. b.last())
    -- A refusal the game's click walks past (too far, out of a fight) is no ground to hold it.
    b.preview = { canExecute = false, info = { "Target is too far!" } }
    b.combat.action("interactCursor", { cursor = { 9, 0, 9 } })
    check(#b.used == used + 1 and b.last() == "Caustic Bulb at the cursor", "one the click walks past is thrown: " .. b.last())
    b.preview = { canExecute = true, info = {} }
    b.combat.action("interactCursor", { cursor = { 3, 0, 3 } })
    check(#b.used == used + 2 and b.last() == "Caustic Bulb at the cursor", "and it is thrown at a place the game takes: " .. b.last())
end

-- Enter on what the cursor stands on is held to what I is (review of #49, 2026-12-16): the
-- target is aimed at first, and the click waits for the game's preview on it.
do
    -- A choice from the bar the game has not readied is not clicked: the click would be the
    -- ordinary interaction (Main Hand Attack opened a chest as "Main Hand Attack on Chest").
    local k = fixture()
    k.tick(1)
    k.combat.chose("Target_MainHandAttack", "Main Hand Attack"); k.tick(0.25)
    local chest = { id = "chest", entity = "CHEST", name = "Chest", kind = "containers", targetable = true, position = { 2, 0, 2 } }
    k.taskMatch = false
    check(k.combat.action("interactCursor", { cursor = { 2, 0, 2 }, under = chest }) and #k.used == 0
        and k.aimed[#k.aimed] == "CHEST", "Enter on an object aims at it first")
    for _ = 1, 6 do k.tick(0.25) end
    check(#k.used == 0 and k.last() == "The game has not readied Main Hand Attack",
        "Enter with a choice the game has not readied clicks nothing: " .. k.last())
    -- The game's refusal is said, and nothing is clicked.
    local e = fixture()
    e.tick()
    e.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; e.tick()
    local barrel = { id = "barrel", entity = "BARREL", name = "Oil Barrel", kind = "items", targetable = true, position = { 4, 0, 4 } }
    e.preview = { canExecute = false, info = { "Target is blocked!" } }
    e.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = barrel })
    for _ = 1, 3 do e.tick() end
    check(#e.used == 0 and e.last() == "Target is blocked!", "Enter on a target the game refuses says why: " .. e.last())
    -- One the game takes is clicked once its preview has come, and said as used.
    e.preview = { canExecute = true, hit = 90, info = {} }
    local crate = { id = "crate", entity = "CRATE", name = "Crate", kind = "items", targetable = true, position = { 5, 0, 4 } }
    local said = #e.spoken
    e.combat.action("interactCursor", { cursor = { 5, 0, 4 }, under = crate })
    check(#e.used == 0, "the click waits for the game's preview on the target")
    for _ = 1, 3 do e.tick() end
    check(#e.used == 1 and e.used[1] == "CRATE" and e.last() == "Fire Bolt on Crate" and #e.spoken == said + 1,
        "then the action is used on it, said once: " .. e.last())
    -- A second Enter, or an I, before the preview has come uses it once, not again when it comes.
    local vase = { id = "vase", entity = "VASE", name = "Vase", kind = "items", targetable = true, position = { 6, 0, 4 } }
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    for _ = 1, 4 do e.tick() end
    check(#e.used == 2 and e.used[2] == "VASE", "Enter pressed twice on a target clicks it once: " .. #e.used)
    e.combat.action("interactCursor", { cursor = { 5, 0, 4 }, under = crate })
    e.combat.action("interactReview", { item = crate })
    for _ = 1, 4 do e.tick() end
    check(#e.used == 3 and e.used[3] == "CRATE", "Enter and then I on it clicks it once: " .. #e.used)
    -- A preview that never comes for the target is said, and nothing is clicked.
    e.taskMatch = false
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    for _ = 1, 8 do e.tick() end
    check(#e.used == 3 and e.last() == "No preview for this target", "Enter with no preview for the target clicks nothing: " .. e.last())
end

-- The game's answer can change after it was said (Magic Missile 19.3 m off: "100% to hit", then
-- "Cannot Find Path" once the game had looked for a way into range, 2026-12-15). The new answer
-- is said once it has held; one that flickers is not.
do
    local v = fixture()
    v.tick()
    v.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    v.tick()
    v.preview = { canExecute = true, hit = 100, info = {} }
    local far = { id = "far", entity = "FAR", name = "Haseid", kind = "enemies", position = { 0, 0, 19 } }
    v.combat.review(far); v.tick(); v.tick()
    check(v.last() == "100% to hit", "the first answer: " .. v.last())
    local said = #v.spoken
    v.preview = { canExecute = false, hit = 100, info = { "Cannot Find Path" } }
    v.tick()
    check(#v.spoken == said, "a changed answer waits until it has held")
    for _ = 1, 4 do v.tick() end
    check(v.last() == "Cannot Find Path" and #v.spoken == said + 1, "the game's later refusal is said once: " .. v.last())
    for _ = 1, 8 do v.tick() end
    check(#v.spoken == said + 1, "and not again")
    v.preview = { canExecute = true, hit = 100, info = {} }
    for _ = 1, 5 do v.tick() end
    check(v.last() == "100% to hit" and #v.spoken == said + 2, "an answer turned good again is said too: " .. v.last())
    -- Flickering every poll never holds.
    for i = 1, 12 do
        v.preview = i % 2 == 0 and { canExecute = true, hit = 100, info = {} } or { canExecute = false, hit = 100, info = { "Cannot Find Path" } }
        v.tick()
    end
    v.preview = { canExecute = true, hit = 100, info = {} }
    for _ = 1, 5 do v.tick() end
    check(#v.spoken == said + 2, "a flickering answer is not said")
end

-- The game keeps showing a cancelled action as readied for a moment; it is not said as aimed
-- anew ("Action cancelled", then "Aiming Healing Word" 17 ms later, 2026-12-15).
do
    local held
    local k = fixture({ cancel = function() held = true; return true end })
    k.tick()
    k.armed = { key = "Target_HealingWord/1", name = "Healing Word", spell = "Target_HealingWord" }
    k.tick()
    check(k.last() == "Aiming Healing Word", "readied: " .. k.last())
    check(k.combat.action("move", {}) and held and k.last() == "Action cancelled", "cancelled: " .. k.last())
    local said = #k.spoken
    k.tick(0.05); k.tick(0.25)
    check(#k.spoken == said, "the slot the game has not dropped yet is not aimed again: " .. k.last())
    k.armed = nil; k.tick()
    k.armed = { key = "Target_HealingWord/1", name = "Healing Word", spell = "Target_HealingWord" }
    k.clock = k.clock + 2; k.tick()
    check(k.last() == "Aiming Healing Word" and #k.spoken == said + 1, "readied again later, it is said: " .. k.last())
end

-- A cast under way has happened, whatever the log shows yet: Magic Missile's line came 2.8 s
-- after its last click, and "Nothing happened" was said in between (2026-12-15).
do
    local traced, spot, casting = {}, { 0, 0, 30 }, true
    local a = fixture({ trace = function(line) traced[#traced + 1] = line end, firingSpot = function() return spot end,
        casting = function() return casting end })
    a.tick(1)
    a.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; a.tick()
    local imp = { id = "imp", entity = "IMP", name = "Imp", kind = "enemies", position = { 0, 0, 38 } }
    a.combat.review(imp); a.tick(0.2); a.tick(0.02)
    a.preview = { canExecute = true, hit = 100, info = {} }
    a.position = { 0, 0, 0 }; a.lines = { "earlier" }
    a.combat.action("interactReview", { item = imp })
    a.tick(1.1)
    check(a.last() == "Fire Bolt on Imp", "a cast under way is not called nothing: " .. a.last())
end
-- A choice from the bar is said before the game shows it readied, so without its count; the
-- count follows once the game's own slot gives it ("Aiming Magic Missile", 2026-12-15).
do
    local tg
    local k = fixture({ targeting = function() return tg end })
    k.tick(1)
    k.combat.chose("Projectile_MagicMissile", "Magic Missile", 1); k.tick(0.25)
    check(k.last() == "Aiming Magic Missile", "the choice is said at once: " .. k.last())
    tg = { max = 3, chosen = 0, names = {} }
    k.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    k.tick(0.25)
    check(k.last() == "Aiming Magic Missile, targets: 3", "the count follows with the game's own slot: " .. k.last())
    local said = #k.spoken
    k.tick(0.25); k.tick(0.25)
    check(#k.spoken == said, "once")
end

-- A spell with a second step (Revivify's scroll, live 2026-12-15): the game's prompts are said
-- once each and kept out of the answers; once the body is taken the action is aimed at the
-- ground, the cursor's rest says the game's answer for the place, and a refused place is not
-- clicked.
do
    local tg
    local r = fixture({ targeting = function() return tg end, aimArea = function() return true end,
        pointPreviewMatches = function() return true end })
    r.tick(1)
    tg = { max = 1, chosen = 0, names = {}, step = 1 }
    r.preview = { canExecute = false, info = { "Invalid Target!", "Choose target to resurrect." } }
    r.armed = { key = "Scroll of Revivify/", name = "Scroll of Revivify", spell = "Teleportation_Revivify_Scroll" }
    r.tick()
    check(r.spoken[#r.spoken - 1] == "Aiming Scroll of Revivify" and r.last() == "Choose target to resurrect.",
        "the game's first prompt follows the aim: " .. r.last())
    local foe = { id = "foe", entity = "FOE", name = "Haseid", kind = "enemies", position = { 1, 0, 1 } }
    r.preview = { canExecute = false, info = { "Target must be Dead.", "Choose target to resurrect." } }
    r.combat.review(foe); r.tick(); r.tick()
    check(r.last() == "Target must be Dead.", "the prompt is left out of an answer: " .. r.last())
    local body = { id = "body", entity = "BODY", name = "Shaladoor", kind = "corpses", position = { 2, 0, 2 } }
    r.preview = { canExecute = true, info = { "Choose target to resurrect." } }
    r.combat.review(body); r.tick(); r.tick()
    check(not r.combat.aimsAtGround(), "the first step takes a creature")
    r.combat.action("interactReview", { item = body })
    check(r.used[#r.used] == "BODY", "I takes the body")
    tg = { max = 1, chosen = 1, names = { "Shaladoor" }, step = 2 }
    r.preview = { canExecute = false, info = { "Target is blocked!", "Choose destination." } }
    r.tick()
    check(r.last() == "Choose destination." and r.combat.aimsAtGround() and r.combat.status().aim == nil,
        "the second step is said with the game's prompt, and aims at the ground: " .. r.last())
    local used = #r.used
    r.combat.restAt({ 2, 0, 2 }); r.tick(0.05); r.tick(0.05)
    check(r.last() == "Target is blocked!", "a place the game refuses says its reason alone: " .. r.last())
    check(r.combat.action("interactCursor", { cursor = { 2, 0, 2 } }) and #r.used == used and r.last() == "Target is blocked!",
        "and Enter there clicks nothing: " .. r.last())
    check(r.combat.action("interactReview", { item = body }) and #r.used == used and r.last() == "Choose destination.",
        "I in the second step says what the game asks for: " .. r.last())
    r.preview = { canExecute = true, info = { "Choose destination." } }
    r.combat.restAt({ 3, 0, 2 }); r.tick(0.05); r.tick(0.05)
    check(r.last() == "can be used here", "a free place: " .. r.last())
    check(r.combat.action("interactCursor", { cursor = { 3, 0, 2 } }) and #r.used == used + 1
        and r.last() == "Scroll of Revivify at the cursor", "Enter uses it there: " .. r.last())
    r.armed = nil; tg = nil; r.clock = r.clock + 2; r.tick()
    check(not r.combat.aimsAtGround(), "the step ends with the action")
end

print("Combat: " .. checks .. " announcement, aiming, movement, answer and binding checks passed")
