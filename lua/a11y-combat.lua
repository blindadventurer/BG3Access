-- Turn-based combat by keyboard: announcements, aiming and the keys that answer.
-- Design: docs/combat.md (copied from WH40KRTAccess). Game reads and commands are injected
-- (a11y-combat-host.lua), so this module owns no engine objects and runs in offline tests.
--
-- World navigation stays the player's layer in combat. This module hooks into it:
--   review(item)   a creature chosen with period/comma while an action is readied is aimed
--                  at; the game's preview for it is spoken a moment later, after the name.
--   action(id,ctx) the combat keys, and I / Enter / Backspace while aiming.
--   tick()         turn changes, the combat log, a readied action, the pending preview.
--   restAt(point)  the cursor came to rest with an area spell readied: who the area catches
--                  there is said once the game's spell preview has worked it out for the point.
local M = {}

local CREATURES = { enemies = true, allies = true, neutrals = true }
-- A preview is read once the game's own preview task names what is aimed at, one tick after it
-- first does, so the numbers shown for it have been written too: for a target, the task names
-- the creature and the readied action (host.previewMatches); for a planned walk, it is a move
-- whose target is the spot and whose path is worked out (host.walkPreviewMatches).
-- PREVIEW_GIVE_UP: a second without that, the game is not building one (it is a few frames when
-- it does); "no preview" is said, or for a walk nothing, and the task traced. A task that
-- cannot be read counts as not matching: the fixed wait of 0.12 s that stood in for it read
-- numbers that were at times the last target's (2026-12-05).
local PREVIEW_GIVE_UP = 1.0
-- YES_HOLD: how long the game's preview must say yes to an attack the route puts beyond this
-- turn's movement before the yes is believed (attackNow); its flicker on an unreachable spider
-- came every 0.1 to 0.2 s.
local YES_HOLD = 0.5
-- Out of a fight: how long a "too far" answer waits for the I that walks there, and how long that
-- walk is tried while the game lets go of the attack preview our hover left.
local FAR_AGAIN, WALK_TRY, WALK_STEP = 30, 1.5, 0.25
-- Out of a fight, how long after a party member's action its outcome lines are still its own.
local PARTY_ACTION = 5
local POLL = 0.2

function M.new(host)
    local c = { armed = nil, aim = nil, pending = nil, logSeen = nil, logAt = 0, logCursor = nil,
        lastPoll = -math.huge, state = nil, turnKey = nil, plan = nil }
    local function T(key, fallback) return host.translate(key, fallback) end
    local function F(key, fallback, ...) return host.format(key, fallback, ...) end
    local function say(text, interrupt) if text and text ~= "" then host.speak(text, interrupt ~= false) end end
    -- Every part given, an empty one (nil) anywhere included: ipairs stopped at the first, and a
    -- firing spot on level ground ("firing spot route 4.2 m", no height) lost the hit chance
    -- and damage after it (heard 2026-12-07).
    local function join(parts)
        local last = 0
        for k in pairs(parts) do if type(k) == "number" and k > last then last = k end end
        local out = {}
        for i = 1, last do local p = parts[i]; if p and p ~= "" then out[#out + 1] = p end end
        return table.concat(out, ", ")
    end
    local function number(v)
        if type(v) ~= "number" then return tostring(v) end
        return v == math.floor(v) and string.format("%d", v) or string.format("%.1f", v)
    end
    local function metres(v) return F("CombatMetres", "%s m", number(v)) end

    local function healthText(h)
        if not h or not h.hp then return nil end
        if h.hp <= 0 then return T("CombatDown", "down") end
        return F("CombatHealth", "%s of %s health", number(h.hp), number(h.max))
    end
    -- What the character has left this turn, in the order the hotbar shows it.
    local function resources(s)
        local r = s.resources or {}
        local parts = {}
        if (r.action or 0) > 0 then parts[#parts + 1] = r.action > 1 and F("CombatActions", "%s actions", number(r.action)) or T("CombatAction", "action") end
        if (r.bonus or 0) > 0 then parts[#parts + 1] = T("CombatBonusAction", "bonus action") end
        if (r.reaction or 0) > 0 then parts[#parts + 1] = T("CombatReaction", "reaction") end
        if r.movement then parts[#parts + 1] = F("CombatMovementLeft", "%s movement", metres(r.movement)) end
        if #parts == 0 then parts[1] = T("CombatNothingLeft", "nothing left") end
        return join(parts)
    end

    -- Why the game will not do it, in its own words.
    -- The game's prompts for a spell with two steps stand in its Info beside the reasons
    -- (Revivify's scroll, 2026-12-15). They are no reason: each is said once, when its step
    -- begins (followStep), and left out of every answer.
    local PROMPT_TARGET = { "h661a179bg9272g40c0g97begdd9a75375b4e", "Choose target to resurrect." }
    local PROMPT_DESTINATION = { "h23ecb62dgd6eeg4ce4g8a0cg8f970e4a947f", "Choose destination." }
    local function prompts()
        return { [T(PROMPT_TARGET[1], PROMPT_TARGET[2])] = true, [T(PROMPT_DESTINATION[1], PROMPT_DESTINATION[2])] = true }
    end
    local function reasonText(p)
        local reasons, prompt = {}, prompts()
        for _, line in ipairs(p.info or {}) do if not prompt[line] then reasons[#reasons + 1] = line end end
        return #reasons > 0 and table.concat(reasons, ", ") or T("CombatCannotUseHere", "cannot be used here")
    end
    -- A press the game refuses says only why: the hit chance after it belongs to the aim, and
    -- after a refusal it was heard as if the action had been taken after all (2026-12-10,
    -- "Path is interrupted!, 55% to hit" for a Fire Bolt that was never cast).
    local function refusalText(p)
        return p and reasonText(p) or T("CombatNoPreview", "No preview for this target")
    end
    -- The game's preview of the readied action on the aimed creature, short form.
    local function previewText(p, full)
        if not p then return T("CombatNoPreview", "No preview for this target") end
        local parts = {}
        -- The game's own reason when it will not do it ("Out of range", "Not in line of sight")
        -- comes first, so a target that cannot be hit is known at its first word (the user's
        -- rule, 2026-12-05: blocked targets are skipped quickly).
        if p.canExecute == false then parts[#parts + 1] = reasonText(p) end
        if p.hit and p.hit > 0 then parts[#parts + 1] = F("CombatHitChance", "%s%% to hit", number(p.hit)) end
        -- The one word the game's cursor shows under the hit chance (CursorText.xaml), each when
        -- any applies; the reasons only in the full form.
        if p.advantage then parts[#parts + 1] = T("h986f906agb172g4956g9567g5cbd32150349", "Advantage") end
        if p.disadvantage then parts[#parts + 1] = T("had6da506gedf2g4c86g9324g452e287e3c47", "Disadvantage") end
        if full then
            for _, a in ipairs(p.advantages or {}) do parts[#parts + 1] = F("CombatAdvantageFrom", "advantage: %s", a) end
            for _, d in ipairs(p.disadvantages or {}) do parts[#parts + 1] = F("CombatDisadvantageFrom", "disadvantage: %s", d) end
            for _, m in ipairs(p.modifiers or {}) do parts[#parts + 1] = m end
        end
        -- No damage: the game's cursor shows none (a11y-combat-host, h.preview).
        if p.lethal then parts[#parts + 1] = T("CombatCanKill", "can kill") end
        if p.aoo then parts[#parts + 1] = T("CombatProvokes", "provokes attacks of opportunity") end
        if p.canExecute ~= false and full then
            for _, line in ipairs(p.info or {}) do parts[#parts + 1] = line end
        end
        if #parts == 0 then return T("CombatNoPreview", "No preview for this target") end
        return join(parts)
    end
    c.previewText = previewText

    -- Who the readied spell's area catches, from the game's own outline set (host.caught):
    -- allies first and always by name, friendly fire never folded into a number; then the
    -- rest by name while there are few, else how many. empty: say "catches nobody" for an
    -- empty set (a point aimed at), else nothing (a creature's preview already names it).
    local AREA_NAMES = 4
    local function caughtText(list, empty)
        if not list then return nil end
        local allies, others = {}, {}
        for _, who in ipairs(list) do
            if who.side == "self" then allies[#allies + 1] = T("CombatAreaYou", "you")
            elseif who.side == "allies" then allies[#allies + 1] = who.name
            else others[#others + 1] = who.name end
        end
        local parts = {}
        -- A thrown object that bursts (host.caught's list.blast) says so first, with its reach.
        if list.blast then parts[1] = F("CombatAreaBurst", "bursts, %s m", string.format("%.0f", list.blast)) end
        if #allies > 0 then parts[#parts + 1] = F("CombatAreaAllies", "hits allies: %s", table.concat(allies, ", ")) end
        if #others > AREA_NAMES then parts[#parts + 1] = F("CombatAreaCount", "catches %s others", #others)
        elseif #others > 0 then parts[#parts + 1] = F("CombatAreaCatches", "catches %s", table.concat(others, ", ")) end
        if #parts == (list.blast and 1 or 0) and (empty or list.blast) then parts[#parts + 1] = T("CombatAreaNobody", "catches nobody") end
        if #parts == 0 then return nil end
        return join(parts)
    end
    -- The same caught set twice in a row is said once (change-only, as the radar).
    local function caughtKey(list)
        local names = {}
        for _, who in ipairs(list or {}) do names[#names + 1] = who.side .. ":" .. who.name end
        table.sort(names)
        return tostring(list and list.blast or "") .. "#" .. table.concat(names, "|")
    end

    local function clearAim()
        if c.aim then host.aim(nil) end
        if c.areaAim and host.aimArea then host.aimArea(nil) end
        if c.area and host.watchArea then host.watchArea(nil) end
        c.aim, c.pending, c.area, c.areaAim, c.areaSaid = nil, nil, nil, nil, nil
        c.said = nil
    end

    -- Called by the world scanner each time a creature is announced.
    -- A readied action aimed at the ground only (host.groundOnly: Jump), used at a point.
    -- The area watch (below), which the review of a zone needs before it is defined.
    local watchArea
    -- So is the second step of a spell that asks for a place after its target (c.destination).
    function c.aimsAtGround()
        return c.armed ~= nil and (c.destination == true or host.groundOnly ~= nil and host.groundOnly(c.armed.spell) == true)
    end
    -- What a readied action can be aimed at: a creature, a corpse, a breakable object, and any
    -- other object with hit points the game lets be targeted (an oil barrel for Fire Bolt). The
    -- game's own preview then says whether this action takes it.
    local function aimable(item)
        return item ~= nil and item.entity ~= nil
            and (CREATURES[item.kind] or item.kind == "corpses" or item.breakable or item.targetable) and true or false
    end
    function c.review(item)
        if not c.armed or not item then return end
        -- A creature is no target for it: nothing is aimed, and no preview is waited for.
        if c.aimsAtGround() then clearAim(); return end
        -- Moving the scanner off what can be aimed at releases the aim; the hover follows the
        -- pointer again. An object with hit points (a cage's weak bottom, a barrel) is aimed at
        -- like a creature.
        if not aimable(item) then clearAim(); return end
        -- A cone or a square from the caster (a zone: Thunderwave) is aimed at a direction, and
        -- the game's preview of it names no creature, so waiting for one said "No preview" on
        -- every target (2026-12-10). It is aimed at the creature's place instead, and who the
        -- zone catches that way is said once the game has answered (tick, c.area.zone); I uses it
        -- there.
        if item.position and host.areaKind and host.areaKind(c.armed.spell) == "zone" and host.caught then
            local point = { item.position[1], item.position[2], item.position[3] }
            c.aim = { id = item.id, entity = item.entity, name = item.name, point = point }
            c.pending = nil
            if host.aimArea and host.aimArea(point) then c.areaAim = true end
            if watchArea({ point = point, zone = true }) then c.area.zone = true
            else say(T("CombatNoPreview", "No preview for this target"), false) end
            return
        end
        c.aim = { id = item.id, entity = item.entity, name = item.name }
        host.aim(item.entity)
        c.pending = { id = item.id, at = host.time() }
        if c.area and host.watchArea then host.watchArea(nil) end
        c.area, c.areaAim = nil, nil
    end

    -- The game's answer for an area aim, once its spell preview has worked it out (host.watchArea
    -- calls back right after that system's update, when the cast's targeting names the aim; no
    -- guessed wait). c.area.ready holds it until tick says it. A watch the game never answers
    -- (no preview for that point) is given up after PREVIEW_GIVE_UP and only logged: the set
    -- then still belongs to an earlier aim.
    function watchArea(want)
        local a = { at = host.time(), point = want.point, entity = want.entity }
        c.area = a
        if not (host.watchArea and host.watchArea(want, function(list, raw, info)
            if c.area == a then a.ready = { list = list, raw = raw, info = info } end
        end)) then c.area = nil end
        return c.area ~= nil
    end

    -- The cursor came to rest (a11y-world's settle) with an area spell readied: the game is aimed
    -- at the point, and who the area catches there is said once the game has worked it out (tick).
    -- WrathAccess's area preview: the readout comes when the cursor stops, not on every step.
    -- id: the item under the cursor. Resting on the creature aimed at leaves its aim alone: its
    -- preview, and the others its area catches after it, are the answer there (Ice Knife's hit
    -- chance on the goblin was cleared by the point's aim and never said, 2026-12-10).
    function c.restAt(point, id)
        if not c.armed or type(point) ~= "table" then return end
        -- The walk's own jump owns the aim until it is used (c.useAtPoint).
        if c.auto then return end
        -- A ground-only action: the game's own answer for that point (too far, not enough
        -- space), said once its preview is the action there (tick, c.pointAim).
        if c.aimsAtGround() then
            if host.aimArea and host.aimArea(point) then c.areaAim = true end
            c.aim, c.pending = nil, nil
            c.pointAim = { point = { point[1], point[2], point[3] }, at = host.time() }
            return
        end
        if not (host.areaKind and host.areaKind(c.armed.spell)) or not host.caught then return end
        if id ~= nil and c.aim and c.aim.id == id then return end
        if host.aimArea and host.aimArea(point) then c.areaAim = true end
        -- The game's aim is the point now, not a creature chosen before.
        c.aim, c.pending = nil, nil
        watchArea({ point = { point[1], point[2], point[3] } })
    end

    -- Use is the player's click on the aimed target; the game decides costs, range and the rest.
    -- Out of turn a click does nothing, so say why instead.
    local function notMyTurn()
        local s = c.state
        if s and s.inCombat and not s.myTurn then say(T("CombatNotYourTurn", "Not your turn")); return true end
    end
    -- Refusals the game's own click gets past by walking first: a sighted player clicks through
    -- them and the character moves to where the action can be used (2026-12-09: both Jumps
    -- clicked under "Target is too far! | Path is interrupted!" were made, and the player
    -- found a creature said to be blocked attacked after walking). Until a live session settles
    -- whether the game always finds the way, each such click is followed and logged
    -- (watchWalkFirst): how far the character went, the movement it cost, and the log lines
    -- that came.
    local WALK_FIRST = { { "he51fc5efg7d81g41e7g82eag5c5a677a74d8", "Target is too far!" },
        { "h326d4c74g4998g4193g9311g466d3c89250b", "Target is out of sight!" },
        { "h5596cd8ega626g4d6fg9c49ge6e1e293ad48", "Path is interrupted!" } }
    local function walksFirst(p)
        if not p or p.canExecute ~= false or #(p.info or {}) == 0 then return false end
        local known = {}
        for _, pair in ipairs(WALK_FIRST) do known[T(pair[1], pair[2])] = true end
        for _, line in ipairs(p.info) do if not known[line] then return false end end
        return true
    end
    -- What became of a click through such a refusal, traced at WALK_FIRST_LOOKS seconds after it.
    -- It does not always walk: live 2026-12-10 three clicks on a phase spider up in its web under
    -- "Path is interrupted!" alone moved nobody, cost nothing and drew no log line, and the player,
    -- who had heard only "Fire Bolt on Phase Spider", tried twice more. A click that has done none
    -- of these by the first look says the game's reason after all, as a refused one does at once.
    local WALK_FIRST_LOOKS = { 1, 8 }
    local STOOD_STILL = 0.3
    -- said: what a dead click says instead of the game's refusal (one the game accepted).
    local function watchWalkFirst(p, target, said)
        local s = c.state
        local lines = host.logLines and host.logLines() or {}
        c.walkFirst = { at = host.time(), from = host.position and host.position(), target = target,
            spell = c.armed and c.armed.spell, reasons = table.concat(p and p.info or {}, " | "), lastLine = lines[#lines],
            movement = s and s.resources and s.resources.movement, look = 1, refusal = said or refusalText(p),
            action = s and s.resources and s.resources.action, bonus = s and s.resources and s.resources.bonus }
    end
    -- A click the game accepted with its firing spot a walk away is followed the same way: out of
    -- a fight its preview said yes for a web 37.7 m of way off, the click went, and lenar never
    -- moved nor struck while "Main Hand Attack on Web" was said (2026-12-11).
    local function firingWalk()
        local spot = host.firingSpot and host.firingSpot()
        local at = host.position and host.position()
        return spot ~= nil and at ~= nil and math.sqrt((spot[1] - at[1]) ^ 2 + (spot[3] - at[3]) ^ 2) > STOOD_STILL
    end
    local function followWalkFirst(now)
        local w = c.walkFirst
        local due = w and WALK_FIRST_LOOKS[w.look]
        if not due or now - w.at < due or not host.trace then return end
        local at = host.position and host.position()
        local moved = at and w.from and math.sqrt((at[1] - w.from[1]) ^ 2 + (at[3] - w.from[3]) ^ 2)
        local s = c.state
        local left = s and s.resources and s.resources.movement
        -- The log lines since the click, read without taking them from the log's own reader.
        local all, lines = host.logLines and host.logLines() or {}, {}
        local from = 1
        for i = #all, 1, -1 do if all[i] == w.lastLine then from = i + 1; break end end
        for i = from, #all do lines[#lines + 1] = all[i] end
        local dead = w.look == 1 and moved ~= nil and moved < STOOD_STILL and #lines == 0 and left == w.movement
        host.trace(string.format("walk-first %ds: %s on %s, refused as [%s]; moved %s m, movement %s -> %s; log: %s%s",
            due, tostring(w.spell), tostring(w.target), w.reasons, moved and string.format("%.1f", moved) or "?",
            tostring(w.movement), tostring(left), #lines > 0 and table.concat(lines, " / ") or "nothing",
            dead and "; nothing happened, said" or ""))
        -- A cast under way, or one the game has charged for, has happened, whatever the log
        -- shows yet: Magic Missile's line came 2.8 s after its last click, and "Nothing
        -- happened" was said in between (2026-12-15).
        if dead then
            local r = s and s.resources
            local spent = r and ((w.action and r.action and r.action < w.action) or (w.bonus and r.bonus and r.bonus < w.bonus))
            if spent or (host.casting and host.casting()) then
                host.trace("walk-first: the cast is under way or paid for, nothing said")
                c.walkFirst = nil; return
            end
        end
        if dead then say(w.refusal); c.walkFirst = nil; return end
        w.look = w.look + 1
        if not WALK_FIRST_LOOKS[w.look] then c.walkFirst = nil end
    end
    -- An action that takes several targets or spends a pool of hit points on them
    -- (host.targeting), nil for any other.
    local function severalTargets()
        if not c.armed or c.armed.chosen or not host.targeting then return nil end
        local t = host.targeting()
        if t and (t.max > 1 or t.pool) then return t end
    end
    local function aimingText(armed)
        local t = severalTargets()
        if t and t.pool then return F("CombatAimingPool", "Aiming %s, targets: up to %s, hit points: %s", armed.name, t.max, t.pool) end
        if t then return F("CombatAimingTargets", "Aiming %s, targets: %s", armed.name, t.max) end
        return F("CombatAiming", "Aiming %s", armed.name)
    end
    -- A click that only takes one target of several casts nothing yet, so "Magic Missile on
    -- Barton" would be false there: what the game took is said from its own list instead
    -- (followTargets). The click that takes the last one is the cast.
    local function takesOneOfSeveral()
        local t = severalTargets()
        return t ~= nil and t.chosen < t.max - 1
    end
    local TARGET_TAKEN = 2
    -- t: the tick's one reading of host.targeting, shared with followStep.
    local function followTargets(now, t)
        if not (t and (t.max > 1 or t.pool)) then c.multi = nil; return end
        local m = c.multi
        if not m or m.key ~= c.armed.key then c.multi = { key = c.armed.key, chosen = t.chosen }; return end
        -- The one that fills the count is the cast, said as such by the click.
        if t.chosen > m.chosen and t.chosen < t.max then
            local name = t.names[t.chosen]
            -- A target the game gives no name for is said by its count alone, not as
            -- ", target 1 of 3".
            if not name or name == "" then
                say(join({ F("CombatTargetsChosen", "targets chosen: %s of %s", t.chosen, t.max),
                    t.left and F("CombatPoolLeft", "hit points left: %s", t.left) or nil }))
            elseif t.left then say(F("CombatTargetChosenPool", "%s, target %s of %s, hit points left: %s", name, t.chosen, t.max, t.left))
            else say(F("CombatTargetChosen", "%s, target %s of %s", name, t.chosen, t.max)) end
            m.click = nil
        elseif m.click and (t.chosen < m.chosen or host.casting and host.casting()) then
            -- The game cast by itself before the count was reached (a pool of hit points run
            -- out, not seen live yet): its list emptied or its cast left the preparing phases,
            -- and that is no refusal.
            m.click = nil
        elseif m.click and now - m.click > TARGET_TAKEN then
            -- The click went and the game's list did not grow.
            m.click = nil
            say(T("CombatActionRefused", "The game refused the action"))
        end
        m.chosen = t.chosen
    end
    -- A spell with a second step: once the game has its target and asks for a place (the
    -- cast's targeting state 2; Revivify's body, then where it stands up), the aim on the body
    -- is let go and the action is aimed at the ground like a jump: the cursor's rest says the
    -- game's answer for the place, and Enter uses it there. The game's own prompts are said, the
    -- first once its preview shows it, the second when the step begins.
    local PROMPT_WAIT = 1.5
    local function followStep(now, t)
        if not c.armed then c.destination = nil; c.thrown = nil; c.prompt = nil; return end
        -- A thrown item is at its second step from the start and takes a creature as well as
        -- a place (host.targeting, throw): treated as ground only, the scanner said nothing on
        -- any creature and a click on a creature's own place was "Path is interrupted!"
        -- (Caustic Bulb, 2026-12-17). It stays aimed like any action.
        local second = t ~= nil and t.step ~= nil and t.step >= 2 and not t.throw
        -- It keeps the second step's hold on a place the game refuses (Enter, interactCursor).
        c.thrown = t ~= nil and t.throw == true or nil
        if second and not c.destination then
            clearAim()
            c.destination = true
            say(T(PROMPT_DESTINATION[1], PROMPT_DESTINATION[2]), false)
        elseif not second and c.destination then
            c.destination = nil
        end
        local q = c.prompt
        if not q or q.key ~= c.armed.key then q = { key = c.armed.key, at = now }; c.prompt = q end
        if q.done or second then q.done = true; return end
        if now - q.at > PROMPT_WAIT then q.done = true; return end
        local p = host.preview()
        local want = T(PROMPT_TARGET[1], PROMPT_TARGET[2])
        for _, line in ipairs(p and p.info or {}) do
            if line == want then q.done = true; say(want, false); return end
        end
    end
    -- Shift+Enter: cast with the targets taken so far (the game's "cast anyway").
    local function castNow()
        if not c.armed then say(T("CombatNotAiming", "No action readied")); return end
        -- A choice from the bar the game has not readied has no count to read yet: that is
        -- said, not "No targets chosen yet".
        if c.armed.chosen then say(F("CombatChoiceNotReadied", "The game has not readied %s", c.armed.name)); return end
        local t = severalTargets()
        -- An action with one target has nothing to cast early: "No targets chosen yet" said
        -- there was a count to fill (blindadventurer, review of #49, 2026-12-16).
        if not t then
            local one = host.targeting and host.targeting()
            if one and one.max == 1 and not one.pool then say(F("CombatOneTarget", "%s takes only one target", c.armed.name)); return end
        end
        if not t or t.chosen < 1 then say(T("CombatNoTargetsChosen", "No targets chosen yet")); return end
        if notMyTurn() then return end
        local name = c.armed.name
        if host.forceCast and host.forceCast() then say(F("CombatCastNow", "Casting %s, targets: %s", name, t.chosen))
        else say(T("CombatActionRefused", "The game refused the action")) end
    end
    -- The readied action used on the target aimed at (c.aim is item's): I on the scanner's
    -- target and Enter on what the cursor stands on both come here, so both are held to the
    -- game's refusal, to a choice it has not readied, and to the watch on a click that walks
    -- first. The readied action stays readied afterwards, as for a second attack.
    local function useTarget(item)
        -- A click waiting for this target's preview (Enter, c.pending.use) is this one: a
        -- second Enter or an I before the preview came clicked now and again when it came.
        if c.pending then c.pending.use = nil end
        if notMyTurn() then return end
        -- The game's own refusal (the cursor text a sighted player sees) instead of a dead click,
        -- unless it is one the game's click walks past.
        local p = host.preview()
        local walking = walksFirst(p)
        if p and p.canExecute == false and not walking then say(refusalText(p)); return end
        -- A choice the game never showed as readied is clicked only when the game's preview
        -- under the hover is that action on that target; else the click would be an ordinary
        -- interaction. It is used once. A zone aimed at a creature's place (c.review) has that
        -- place as its target, no creature: the preview there is the one asked for.
        if c.armed.chosen then
            -- A preview of something else is the game not having readied the choice, not a refusal:
            -- out of a fight the cage's weak bottom showed its ordinary interaction, and "refused"
            -- was said every time (blindadventurer, review of #31, 2026-12-11). What the game
            -- previewed instead is traced, since why it readied nothing there is not known yet.
            local match, previewed, previewTarget
            if c.aim.point then match = host.pointPreviewMatches and host.pointPreviewMatches(c.aim.point, c.armed.spell, true)
            else match, previewed, previewTarget = host.previewMatches and host.previewMatches(item.entity, c.armed.spell) end
            if match ~= true then
                if host.trace then
                    host.trace(string.format("choice not readied: %s on %s, game previews %s on %s, fighting %s",
                        tostring(c.armed.spell), tostring(item.name), tostring(previewed), tostring(previewTarget), tostring(c.fighting == true)))
                end
                say(F("CombatChoiceNotReadied", "The game has not readied %s", c.armed.name)); return
            end
            c.chosen = nil
        end
        -- The player's own click: the game casts, and charges the action, the cooldown and the
        -- rest, or refuses as it would a sighted player's.
        -- A new click ends the watch on the one before, whose log would otherwise be this one's
        -- (2026-12-10: a refused Fire Bolt on the spider was traced with the cast on the
        -- Ettercap that followed it).
        c.walkFirst = nil
        c.said = nil
        -- A zone aimed at a creature's place is used there, as aimed (c.review). What is said
        -- waits for the click to go: one the host could not make (the game's pointer on its
        -- interface) says why instead (clicked).
        local name = c.armed.name
        local away = not walking and firingWalk()
        local one = takesOneOfSeveral()
        local function clicked(ok, reason)
            if ok and one then
                if c.multi then c.multi.click = host.time() end
                return
            end
            if ok and walking then watchWalkFirst(p, item.name)
            elseif ok and away then watchWalkFirst(p, item.name, T("InteractionNothingHappened", "Nothing happened")) end
            say(ok and F("CombatUsingOn", "%s on %s", name, item.name) or reason or T("CombatActionRefused", "The game refused the action"))
        end
        local ok, reason
        if c.aim.point then ok, reason = host.useAt(c.aim.point, clicked) else ok, reason = host.useOn(item.entity, clicked) end
        if not ok then clicked(false, reason) end
    end
    local function useOnAim(ctx)
        local item = ctx and ctx.item
        -- The second step takes a place, not a creature: the game's own prompt says so.
        if c.destination then say(T(PROMPT_DESTINATION[1], PROMPT_DESTINATION[2])); return end
        if not item or not item.entity or not c.aim or c.aim.id ~= item.id then
            say(T("CombatNoTarget", "No target")); return
        end
        useTarget(item)
    end
    -- I on an enemy with nothing readied attacks it, as a click on an enemy does: hover first,
    -- and once the game has built its preview, click, or say the game's reason it cannot.
    -- A breakable object is attacked the same way, in a fight or out of one, once a press, as
    -- a sighted click on it is: the world's interaction installed the game's attack on a
    -- spider-silk cocoon as a running Spell task that never struck, and "Nothing happened"
    -- was said (2026-12-11).
    local function attack(ctx)
        local item = ctx and ctx.item
        if not item or not item.entity then return false end
        local breakable = item.breakable and true or false
        if not breakable and (not c.fighting or item.kind ~= "enemies") then return false end
        if notMyTurn() then return true end
        -- Out of a fight, the second press on an object the game called too far walks there: our
        -- hover is let go first, since the game keeps no walk while its attack preview stands
        -- ("spell preview owns movement", twice on a web 13.8 m off, 2026-12-11), and the walk
        -- goes once that preview is gone (tick).
        local far = c.farObject
        if not c.fighting and far and far.entity == item.entity and host.time() - far.at <= FAR_AGAIN then
            c.farObject = nil
            host.aim(nil)
            c.walkThere = { point = far.point, ctx = ctx, name = item.name, at = host.time() }
            return true
        end
        c.farObject = nil
        host.hover(item.entity)
        -- The hover on an enemy makes the game ready its default attack; that is not aiming.
        c.hoverUntil = host.time() + 1.5
        c.attackPending = { entity = item.entity, name = item.name, at = host.time(), ctx = ctx, breakable = breakable,
            position = item.position and { item.position[1], item.position[2], item.position[3] } }
        return true
    end
    local function attackNow(pending, ready)
        -- On an object the game may offer no attack under the hover, only its use; a click then
        -- would be that use, not the attack asked for.
        if pending.breakable and ready == false then
            say(F("CombatNoAttackOn", "The game offers no attack on %s", pending.name)); return
        end
        local p = host.preview()
        -- Out of this turn's reach the character walks this turn's part of the game's route
        -- toward the enemy, as a move (c.movePart), keeps the action, and the enemy stays the
        -- goal for the next turns. In reach a refusal has another reason, said as the game
        -- words it.
        local ctx, s = pending.ctx, c.state
        local left = s and s.resources and s.resources.movement
        local route = ctx and ctx.routeTo and pending.position and ctx.routeTo(pending.position, pending.entity)
        -- Out of a fight there is no turn to share out: the game's own answer stands. Too far for
        -- it (a web 13.8 m off: "Ziel ist zu weit entfernt", 2026-12-11) with a route there, the
        -- first press says how far and the second walks the game's route (attack, above); the
        -- turn's plan that was said instead ("this turn 7.9 m") does not exist out of a fight.
        if not c.fighting then
            if p and p.canExecute == false and route and route.reached and route.nodes and #route.nodes > 0 then
                local last = route.nodes[#route.nodes]
                local point = host.firingSpot and host.firingSpot()
                    or ctx.ground and ctx.ground(last) or { last[1], last[2], last[3] }
                c.farObject = { entity = pending.entity, point = point, at = host.time() }
                local why = (refusalText(p):gsub("[%.!%s]+$", ""))
                say(F("CombatWalkThereFirst", "%s. %s away, I again walks there", why, metres(route.cost))); return
            end
            if p and p.canExecute == false then say(refusalText(p)); return end
            left = nil
        end
        -- The game's own preview decides whether the enemy is in reach: its approach route can be
        -- a few centimetres long while the attack needs no step at all (live 2026-11-30: 0 of 9 m
        -- of movement, the enemy 1.6 m off, and the mod said "too far" before the game was asked).
        -- But a yes against the route is believed only when it holds (YES_HOLD): on a phase
        -- spider up in its web, 17.6 m of route, the preview of the main-hand attack went yes and
        -- no every few frames, the second press caught a yes and attacked, and the click did
        -- nothing (2026-12-10). One no after a yes and the route stands.
        local beyond = route and route.reached and left and route.cost > left + 0.05
        if beyond and p and p.canExecute == true and not pending.sawNo then
            local now = host.time()
            pending.yesFrom = pending.yesFrom or now
            if now - pending.yesFrom < YES_HOLD then c.attackPending = pending; return end
        elseif beyond and pending.yesFrom and not pending.sawNo then
            pending.sawNo = true
            if host.trace then
                host.trace(string.format("attack on %s: the game's yes did not hold (route %.1f m, %.1f m left)",
                    tostring(pending.name), route.cost, left))
            end
        end
        local far = beyond and (pending.sawNo or not (p and p.canExecute == true))
        if p and p.canExecute == false and not far then say(refusalText(p)); return end
        if far and left <= 0.5 then
            say(F("CombatMoveTooFar", "Too far, %s, %s left", metres(route.cost), metres(left))); return
        end
        -- The walk toward it is planned by the first press and walked by the second, as a move
        -- beyond reach is (planMove): a press meant for an action the game had just used up
        -- walked Gale 8.5 m toward a spider 38 m away by its route (2026-12-09). The plan is for
        -- this enemy, this turn and this spot; any of them changed, the next press plans again.
        if far then
            local from = ctx and ctx.from
            local key = table.concat({ tostring(pending.entity), tostring(c.turnKey),
                from and string.format("%.1f/%.1f/%.1f", from[1], from[2], from[3]) or "-" }, "|")
            if c.approach ~= key then
                local point, budget = c.partialPoint(route, ctx, left)
                if not point then say(F("CombatMoveTooFar", "Too far, %s, %s left", metres(route.cost), metres(left))); return end
                c.approach = key
                say(F("CombatMovePartialPlan", "Too far, %s. This turn %s of the way, %s still to go",
                    metres(route.cost), metres(budget), metres(math.max(0, route.cost - budget))))
                return
            end
            c.approach = nil
            local ok, text = c.movePart(ctx, route, left, pending.name)
            if ok then c.keepGoal(ctx, pending.position, pending.name, pending.entity) end
            say(text); return
        end
        -- The click on the enemy with nothing readied: the game's default attack, walking into
        -- reach within the movement as it does for a sighted player.
        c.walkFirst = nil
        local away = firingWalk()
        local function clicked(ok, reason)
            if ok and away then watchWalkFirst(p, pending.name, T("InteractionNothingHappened", "Nothing happened")) end
            say(ok and F("CombatAttacking", "Attacking %s", pending.name) or reason or T("CombatActionRefused", "The game refused the action"))
        end
        local ok, reason = host.useOn(pending.entity, clicked)
        if not ok then clicked(false, reason) end
    end

    -- Partial moves (2026-11-28, the player's request): a point beyond this turn's movement is
    -- walked toward along the game's own route, as far as the movement left allows, so a
    -- far goal (the Nautiloid's transponder) or a far enemy is reached over several turns.
    -- The route's length is geometric; the game charges difficult terrain double, so a
    -- margin is kept, and the cut point is put on walkable ground (ctx.ground).
    local MARGIN = 0.3
    local function gap(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end
    -- The point `budget` metres along the route from `from`.
    local function along(nodes, from, budget)
        local last = from
        local walked = 0
        for i = 1, #nodes do
            local p = nodes[i]
            local d = gap(last, p)
            if walked + d >= budget then
                local t = d > 0 and (budget - walked) / d or 0
                return { last[1] + (p[1] - last[1]) * t, last[2] + (p[2] - last[2]) * t, last[3] + (p[3] - last[3]) * t }
            end
            walked = walked + d
            last = p
        end
        return { last[1], last[2], last[3] }
    end
    -- Where this turn's movement ends on the way, or nil when it ends nowhere useful.
    local function partialPoint(route, ctx, left)
        if not left or not route.nodes or not ctx.from or not ctx.ground then return nil end
        for k = 0, 6 do
            local budget = left - MARGIN - k * 0.5
            if budget < 0.5 then return nil end
            -- ctx.ground answers with the game's own route there and its length, which must
            -- still fit in what is left.
            local point, cost = ctx.ground(along(route.nodes, ctx.from, budget))
            if point and (not cost or cost <= left - 0.1) then return point, cost or budget end
        end
    end
    -- A goal beyond this turn is kept, and each of our turns starts by saying how far it is.
    local function keepGoal(ctx, point, name, entity)
        if ctx.routeTo then c.goal = { point = { point[1], point[2], point[3] }, name = name, entity = entity, route = ctx.routeTo } end
    end
    local function goalText(s)
        local g = c.goal
        if not g then return nil end
        local route = g.route(g.point, g.entity)
        if not route or not route.reached then return nil end
        if route.cost < 1.5 then c.goal = nil; return nil end
        local left = s.resources and s.resources.movement
        local text = F("CombatGoalLeft", "to %s: %s", g.name or T("CombatGoal", "the goal"), metres(route.cost))
        if left and left > 0 then
            text = text .. ", " .. F("CombatGoalTurns", "about %s turns", number(math.ceil(route.cost / left)))
        end
        return text
    end
    -- Walks to the end of this turn's movement on the way to a goal; returns what to say.
    local function movePart(ctx, route, left, name)
        local point, budget = partialPoint(route, ctx, left)
        if not point or not ctx.walkTo then
            return false, F("CombatMoveTooFar", "Too far, %s, %s left", metres(route.cost), metres(left or 0))
        end
        if not ctx.walkTo(point) then return false, T("MovementUnavailable", "Movement unavailable") end
        return true, F("CombatMovingToward", "Moving %s toward %s, %s still to go", metres(budget),
            name or T("CombatGoal", "the goal"), metres(math.max(0, route.cost - budget)))
    end
    -- Through fields: the attack, above, is declared before these.
    c.movePart, c.keepGoal, c.partialPoint = movePart, keepGoal, partialPoint

    -- The planned spot (Rogue Trader Access's "desired position"; docs/combat.md, "Targeting"):
    -- where the cursor came to rest in a fight with nothing readied (the pad's stick, W, A, S, D)
    -- or the first Backspace planted a reachable move. While it stands, a target's preview is
    -- the game's answer from there; it goes when the character moves, the turn passes or the
    -- fight ends.
    -- The walk there is checked by the game's own move preview, as a sighted player's cursor
    -- resting on the spot shows it: when the game says it provokes attacks of opportunity, that
    -- follows the route, queued (Rogue Trader Access's plant line; a 4.4 m walk past Andorn drew
    -- one unwarned, 2026-12-05). Nothing is said when it does not.
    local function dropWalk()
        if c.walk == nil then return end
        c.walk = nil
        if host.previewWalk then host.previewWalk(nil) end
    end
    -- A new planned spot is heard as sounds, no words (the user, 2026-12-06): first what the
    -- character could attack from there (the readied spell's school, a drawn sword for melee,
    -- a drawn bow for ranged), then a short tock when no enemy can attack it there next turn.
    -- Each cue is at most 0.35 s; the next follows after REACH_GAP. A spot in a hazard (fire,
    -- acid, a poison cloud) is never safe, whoever can reach it.
    local REACH_GAP = 0.4
    -- Can no enemy attack the character at point on its next turn: by walking into melee (the
    -- game's own route against its full movement), or by its longest damaging reach after
    -- walking, with a clear line from where it stands now (corners it could step round are not
    -- checked: an estimate). A spell book that cannot be read counts as a full bow's reach, since
    -- a spot called safe that is not costs more than one left unsaid. Returns safe and a row per
    -- enemy asked, or nil without the host's readings; with firstThreat the asking stops at the
    -- first enemy that can reach the spot.
    local UNREAD_REACH = 18
    local function weighSpot(point, enemies, firstThreat)
        if not (host.enemyReading and host.lineClear) then return nil end
        local rows, safe = {}, true
        for _, who in ipairs(enemies or (host.enemies and host.enemies()) or {}) do
            local r = host.enemyReading(who, point)
            local row = { name = who.name }
            if r then
                row.move, row.walk, row.reach = r.move, r.walk, r.reach or "unknown"
                row.melee = r.walk ~= nil and r.walk <= r.move + 0.05
                local gap = math.sqrt((point[1] - r.at[1]) ^ 2 + (point[2] - r.at[2]) ^ 2 + (point[3] - r.at[3]) ^ 2)
                if not row.melee and gap <= r.move + (r.reach or UNREAD_REACH) then
                    row.line = host.lineClear(r.at, point)
                    row.ranged = row.line ~= false
                end
                if row.melee or row.ranged then safe = false end
            end
            rows[#rows + 1] = row
            if firstThreat and not safe then break end
        end
        return safe, rows
    end
    local function reachCues(point)
        if not (host.reachFrom and host.reachSound) then return end
        local live = host.enemies and host.enemies()
        local reach = host.reachFrom(point, c.armed, live)
        local safe, enemies = weighSpot(point, live, true)
        local hazard = host.hazardAt and host.hazardAt(point) or nil
        local list = {}
        if reach.spellReach and reach.school then list[1] = reach.school
        elseif reach.melee then list[1] = "melee"
        elseif reach.ranged then list[1] = "ranged" end
        if safe and not hazard then list[#list + 1] = "safe" end
        if host.logReach then
            host.logReach({ point = point, armed = c.armed and c.armed.spell, reach = reach, safe = safe, hazard = hazard,
                enemies = enemies, cues = list })
        end
        c.cues = #list > 0 and { list = list, next = 1, at = host.time() } or nil
    end
    local function playCues(now)
        local q = c.cues
        if not q or now < q.at then return end
        local kind = q.list[q.next]
        if not kind then c.cues = nil; return end
        q.next = q.next + 1
        host.reachSound(kind)
        q.at = now + REACH_GAP
    end
    function c.planSpot(point)
        if type(point) ~= "table" then c.spot = nil; dropWalk(); return end
        c.spot = { point = { point[1], point[2], point[3] }, from = host.position and host.position(), turn = c.turnKey }
        if not c.armed and host.previewWalk then
            host.previewWalk(c.spot.point)
            c.walk = { at = host.time(), point = c.spot.point }
        end
        reachCues(c.spot.point)
    end
    function c.clearSpot() c.spot = nil; dropWalk() end
    local function rise(v)
        if math.abs(v) < 0.5 then return nil end
        return v > 0 and F("CombatHigher", "%s higher", metres(v)) or F("CombatLower", "%s lower", metres(-v))
    end
    -- One answer per aim (docs/combat.md, "Targeting"). The game's own
    -- preview answers for where the character stands, or for its firing spot when it would walk
    -- there first; the fork's checks answer for a planned spot, where the game has no preview.
    -- Either way the answer has one shape, { from = "here" | "firing" | "planned", point, firing,
    -- p }, p in previewText's shape; the sentence is built from it alone; and each spoken answer
    -- is logged whole ([aim]). A reading that names another creature than the aimed one is left
    -- out, never mixed in (heard 2026-12-07: the last creature's firing spot said for the next).
    -- What blocks the flight, in place of the game's "Path is interrupted!" (the user's rule,
    -- 2026-12-05): "blocked by" and the creature or object in the way (the name alone sounded like
    -- a status of the target, heard 2026-12-10 as "Spinnennetz, 35% to hit"); else "blocked", the metres
    -- from where the flight starts to where it is cut off, and how far up or down. No
    -- direction: the target's ping gives it.
    local INTERRUPTED, ROOF = "h5596cd8ega626g4d6fg9c49ge6e1e293ad48", "ha9c46cfbg407fg43b0g994cg054ef0335ad4"
    local function blockText(shot, from)
        if not shot or not shot.interrupted or shot.roof then return nil end
        if #shot.blockers > 0 then return F("CombatBlockedBy", "blocked by %s", table.concat(shot.blockers, ", ")) end
        local at = from or (host.position and host.position())
        if not at or not shot.finish then return nil end
        local d = math.sqrt((shot.finish[1] - at[1]) ^ 2 + (shot.finish[3] - at[3]) ^ 2)
        return join({ F("CombatBlockedAt", "blocked, %s", metres(d)), rise(shot.finish[2] - at[2]) })
    end
    -- p with a blocked flight said: in place of the game's own line for it, else first; the
    -- action then counts as not usable from there.
    local function withBlock(p, shot, from)
        if not (p and shot and (shot.interrupted or shot.roof)) then return p end
        local interrupted, roof = T(INTERRUPTED, "Path is interrupted!"), T(ROOF, "Path blocked by roof!")
        local block = blockText(shot, from) or (shot.roof and roof) or interrupted
        local info, replaced = {}, false
        for _, line in ipairs(p.info or {}) do
            if line == interrupted or line == roof then
                if not replaced then info[#info + 1] = block end
                replaced = true
            else info[#info + 1] = line end
        end
        if not replaced then table.insert(info, 1, block) end
        local copy = {}; for k, v in pairs(p) do copy[k] = v end
        copy.info = info; copy.canExecute = false
        return copy
    end
    -- Who else the readied spell catches around the aimed creature (Ice Knife's blast, a
    -- Fireball on a goblin), after its preview; nothing for a spell without an area.
    -- answer: the game's (c.area.ready), or nil when it never came, and then nothing is said.
    local function areaPart(answer)
        if not (c.armed and c.aim and answer) then return nil end
        local text = caughtText(answer.list, false)
        if host.logArea then host.logArea({ spell = c.armed.spell, target = c.aim.name, raw = answer.raw, caught = answer.list, said = text }) end
        return text
    end
    -- Whether the HUD's tooltip is for the readied action (host.aimReadings): the one part of the
    -- answer the settle rule does not watch.
    local function readingsSettled(r)
        return not r or r.previewSpellFor ~= false
    end
    local function aimAnswer(r)
        r = r or {}
        local p = r.previewSpellFor ~= false and r.preview or nil
        local spell = c.armed and c.armed.spell
        if c.spot and c.aim and spell and host.previewFrom then
            local q = host.previewFrom(c.aim.entity, spell, c.spot.point, p)
            if q then return { from = "planned", point = c.spot.point, p = withBlock(q, q.shot, c.spot.point) } end
        end
        local firing, shot = r.firing, r.shot
        local point = firing and firing.point or (host.position and host.position())
        return { from = firing and "firing" or "here", point = point, firing = firing, p = withBlock(p, shot, point) }
    end
    local function aimSentence(a, areaAnswer)
        if a.from == "planned" then
            -- A cone or a square from the caster turns with where it stands; the game's outline
            -- is from where it stands now, so it is not said for a planned spot.
            local zone = host.areaKind and c.armed and host.areaKind(c.armed.spell) == "zone"
            return join({ T("CombatFromThere", "From there") .. ", " .. previewText(a.p, false),
                not zone and areaPart(areaAnswer) or nil })
        end
        local text = previewText(a.p, false)
        -- The game's numbers are from its firing spot when it would walk the character there
        -- first: the spot is said first, so they are heard as belonging to it (the user's rule,
        -- 2026-12-05).
        if a.firing then
            local how = a.firing.walk and F("RouteLength", "route %s", metres(a.firing.walk)) or metres(a.firing.distance)
            text = join({ F("CombatFiringSpot", "firing spot %s", how), rise(a.firing.rise), text })
        end
        return join({ text, areaPart(areaAnswer) })
    end
    -- Our own check from the point the game's answer is for, beside the game's, for the log: the
    -- two must agree, or one of them is wrong. The game's CanExecute also counts the walk to its
    -- firing spot ("not enough movement"), ours only the cast from there. Our side asks the
    -- extender up to three times, so it is asked once for each creature, action and point.
    local crossAsked = {}
    local function crossCheck(a, r)
        if a.from == "planned" or not (r and r.preview and a.point and c.aim and c.armed) then return nil end
        if type(c.armed.spell) ~= "string" or not host.previewFrom then return nil end
        local key = string.format("%s|%s|%.1f %.1f %.1f", tostring(c.aim.entity), c.armed.spell, a.point[1], a.point[2], a.point[3])
        if crossAsked.key ~= key then crossAsked = { key = key, q = host.previewFrom(c.aim.entity, c.armed.spell, a.point, nil) } end
        local q = crossAsked.q
        if not q then return nil end
        local game = { valid = r.preview.canExecute, hit = r.preview.hit, blocked = r.shot and r.shot.interrupted }
        local ours = { valid = q.canExecute and not (q.shot and q.shot.interrupted), hit = q.hit,
            blocked = q.shot and q.shot.interrupted }
        -- The game shows no hit chance for an action it refuses, so the chances are compared
        -- only where both allow it.
        local differs = {}
        for _, k in ipairs({ "valid", "hit", "blocked" }) do
            local both = k ~= "hit" or (game.valid and ours.valid)
            if both and game[k] ~= nil and ours[k] ~= nil and game[k] ~= ours[k] then differs[#differs + 1] = k end
        end
        return { game = game, ours = ours, differs = differs }
    end
    local function aimText(r, areaAnswer)
        local a = aimAnswer(r)
        local said = aimSentence(a, areaAnswer)
        if host.logAim then
            r = r or {}
            host.logAim({ target = c.aim and c.aim.name, spell = c.armed and c.armed.spell, from = a.from, point = a.point,
                readings = { previewSpellFor = r.previewSpellFor,
                    firing = r.firing and r.firing.point, launch = r.shot and r.shot.launch, waited = r.waited, gaveUp = r.gaveUp },
                check = crossCheck(a, r), said = said })
        end
        return said
    end
    -- nil while waiting; true once the game's task matched (match) on an earlier tick and its
    -- answer has stopped changing (host.answerSettled: a tick after the match alone spoke a
    -- jump's passing "Path is interrupted!", 2026-12-10); false when it never matched within
    -- PREVIEW_GIVE_UP of pending.at. An answer still changing PREVIEW_GIVE_UP after the match is
    -- taken as it stands, and traced.
    local function settled(pending, match, now)
        if match then
            -- Asked on every tick it matches, the match's own included: the host compares frame
            -- with frame.
            local quiet = not host.answerSettled or host.answerSettled()
            if pending.matchedAt and now > pending.matchedAt then
                if quiet then return true end
                if now - pending.matchedAt < PREVIEW_GIVE_UP then return nil end
                if host.trace then host.trace("the game's answer was still changing when it was read") end
                return true
            end
            pending.matchedAt = pending.matchedAt or now
            return nil
        end
        pending.matchedAt = nil
        if now - pending.at < PREVIEW_GIVE_UP then return nil end
        return false
    end
    -- nil while waiting; true once the preview is the target's; false when it never became so.
    local function previewReady(pending, entity, spell, now)
        local match, taskSpell, taskTarget
        if host.previewMatches then match, taskSpell, taskTarget = host.previewMatches(entity, spell) end
        local ready = settled(pending, match, now)
        if ready ~= false then return ready end
        if host.trace then
            host.trace(string.format("no preview for the aim: wanted %s, the game previews %s on %s",
                tostring(spell), tostring(taskSpell), tostring(taskTarget)))
        end
        return false
    end
    -- previewReady, then the aim's readings until the HUD's tooltip is the readied action's
    -- (readingsSettled): nil while waiting; true when settled, or PREVIEW_GIVE_UP after the task
    -- matched, with whatever came (pending.readings, marked gaveUp; aimAnswer leaves the tooltip
    -- out); false when the game's task never matched.
    local function aimReady(pending, entity, spell, now)
        local ready = previewReady(pending, entity, spell, now)
        if not ready then return ready end
        local r = host.aimReadings and host.aimReadings(entity, spell) or nil
        pending.readings = r
        local since = pending.matchedAt or pending.at
        if r then r.waited = now - pending.at end
        if readingsSettled(r) then return true end
        if now - since < PREVIEW_GIVE_UP then return nil end
        r.gaveUp = true
        return true
    end

    -- The game can change its answer after it was said: Magic Missile on a creature 19.3 m off
    -- was "100% to hit" 27 ms after the aim, and "Cannot Find Path" by the time I was pressed,
    -- five seconds on (2026-12-15: the game found no way into range, and every press said only
    -- that). So the answer said is remembered, and one that differs and has held for
    -- VERDICT_HOLD is said in its place, while the aim stands and nothing has been clicked. A
    -- preview that flickers between yes and no never holds that long.
    local VERDICT_HOLD = 0.6
    local function verdict(p)
        if not p then return nil end
        return p.canExecute == false and reasonText(p) or "ok"
    end
    local function rememberAnswer(readings)
        c.said = c.aim and c.armed and { id = c.aim.id, key = c.armed.key, verdict = verdict(readings and readings.preview) } or nil
    end
    local function followAnswer(now)
        local s = c.said
        if not s then return end
        if not c.aim or not c.armed or c.aim.id ~= s.id or c.armed.key ~= s.key then c.said = nil; return end
        if c.pending or c.area then return end
        if host.previewMatches and host.previewMatches(c.aim.entity, c.armed.spell) ~= true then s.changed = nil; return end
        local p = host.preview()
        local v = verdict(p)
        if v == nil or v == s.verdict then s.changed = nil; return end
        if not s.changed or s.changed.verdict ~= v then s.changed = { verdict = v, at = now }; return end
        if now - s.changed.at < VERDICT_HOLD then return end
        s.verdict, s.changed = v, nil
        say(v == "ok" and previewText(p) or refusalText(p), false)
    end

    -- First Backspace plans, the second walks (RTAccess). Returns true when it consumed the key.
    local function planMove(ctx)
        local s = c.state
        if not s or not s.inCombat or not ctx or not ctx.cursor or not ctx.route then return false end
        local key = string.format("%.1f/%.1f/%.1f", ctx.cursor[1], ctx.cursor[2], ctx.cursor[3])
        if c.plan == key then
            c.plan = nil
            -- The second press on a point beyond reach walks this turn's part of the way.
            local part = c.partial; c.partial = nil
            if part then
                if ctx.walkTo and ctx.walkTo(part.point) then
                    say(F("CombatMovingToward", "Moving %s toward %s, %s still to go", metres(part.budget),
                        part.name or T("CombatGoal", "the goal"), metres(part.rest)))
                end
                return true
            end
            return false
        end
        c.partial = nil
        local route = ctx.route()
        if not route or not route.reached then c.plan = nil; say(T("NoPathToCursor", "No path to cursor")); return true end
        local left = s.resources and s.resources.movement
        local text
        if left and route.cost > left + 0.05 then
            local point, budget = partialPoint(route, ctx, left)
            if point then
                c.plan = key
                c.partial = { point = point, budget = budget, rest = math.max(0, route.cost - budget), name = ctx.name }
                keepGoal(ctx, ctx.cursor, ctx.name)
                text = F("CombatMovePartialPlan", "Too far, %s. This turn %s of the way, %s still to go",
                    metres(route.cost), metres(budget), metres(math.max(0, route.cost - budget)))
            else
                text = F("CombatMoveTooFar", "Too far, %s, %s left", metres(route.cost), metres(left))
                c.plan = nil
            end
        else
            -- A move somewhere else in reach gives up a far goal kept from an earlier turn.
            if c.goal and gap(c.goal.point, ctx.cursor) > 2 then c.goal = nil end
            text = F("CombatMovePlan", "Reachable, costs %s", metres(route.cost))
            if left then text = text .. ", " .. F("CombatMoveAfter", "%s left after", metres(math.max(0, left - route.cost))) end
            c.plan = key
            c.planSpot(ctx.cursor)
        end
        say(text)
        return true
    end

    local function status()
        local s = host.state()
        if not s or not s.actor then say(T("CombatNoCharacter", "No character")); return end
        -- Down, its state is the game's own status among the conditions, said once (2026-12-10).
        local hp = s.actor.health and s.actor.health.hp
        local parts = { s.actor.name, hp and hp > 0 and healthText(s.actor.health) or nil }
        if s.inCombat then parts[#parts + 1] = resources(s) end
        for _, condition in ipairs(s.actor.conditions or {}) do parts[#parts + 1] = condition end
        say(join(parts))
    end

    local function order()
        local s = host.state()
        if not s or not s.inCombat then say(T("CombatNotInCombat", "Not in combat")); return end
        local parts = {}
        for _, who in ipairs(host.order() or {}) do
            local bits = { who.name }
            if who.enemy then bits[#bits + 1] = T("CombatEnemy", "enemy") end
            if who.current then bits[#bits + 1] = T("CombatActingNow", "acting now") end
            local h = healthText(who.health); if h then bits[#bits + 1] = h end
            parts[#parts + 1] = table.concat(bits, " ")
        end
        say(#parts > 0 and table.concat(parts, "; ") or T("CombatOrderUnknown", "Turn order unavailable"))
    end

    -- L reads the newest log line, then each press goes one older; Shift+L goes newer.
    local function logStep(dir)
        local lines = host.logLines and host.logLines() or {}
        if #lines == 0 then say(T("CombatLogEmpty", "Combat log is empty")); return end
        if not c.logCursor or c.logCursor > #lines then c.logCursor = #lines + 1 end
        local nextIndex = c.logCursor + (dir < 0 and -1 or 1)
        if nextIndex < 1 then say(F("CombatLogFirst", "First line. %s", lines[1])); c.logCursor = 1; return end
        if nextIndex > #lines then say(F("CombatLogLast", "Newest line. %s", lines[#lines])); c.logCursor = #lines; return end
        c.logCursor = nextIndex
        say(lines[nextIndex])
    end

    -- Who can attack the planned spot on their next turn, else the character's own: the safe
    -- tock's answer by name (Rogue Trader Access's threat key), in turn order, melee first.
    local function threat()
        local s = host.state()
        if not s or not s.inCombat then say(T("CombatNotInCombat", "Not in combat")); return end
        local point = c.spot and c.spot.point or (host.position and host.position())
        local rows
        if point then rows = select(2, weighSpot(point)) end
        if not rows then say(T("CombatThreatUnknown", "Reach unknown")); return end
        local melee, ranged = {}, {}
        for _, row in ipairs(rows or {}) do
            if row.melee then melee[#melee + 1] = row.name elseif row.ranged then ranged[#ranged + 1] = row.name end
        end
        if #melee == 0 and #ranged == 0 then say(T("CombatThreatNone", "No enemy can reach")); return end
        local parts = {}
        if #melee > 0 then parts[#parts + 1] = F("CombatThreatMelee", "Melee: %s", table.concat(melee, ", ")) end
        if #ranged > 0 then parts[#parts + 1] = F("CombatThreatRanged", "Ranged: %s", table.concat(ranged, ", ")) end
        say(table.concat(parts, ". "))
    end

    -- Returns true when the key was handled here (the world then does nothing more).
    function c.action(id, ctx)
        if id == "combatThreat" then threat(); return true end
        if id == "combatStatus" then status(); return true end
        if id == "combatOrder" then order(); return true end
        if id == "combatLog" then logStep(-1); return true end
        if id == "combatLogNewer" then logStep(1); return true end
        if id == "combatHud" then
            if not host.openHud() then say(T("CombatHudUnavailable", "Action bar unavailable")) end
            return true
        end
        if id == "aimDetails" then
            if not c.armed then say(T("CombatNotAiming", "No action readied")); return true end
            local prefix = c.aim and c.aim.name and (c.aim.name .. ", ") or ""
            local t, chosen = severalTargets(), ""
            if t then
                chosen = ", " .. F("CombatTargetsChosen", "targets chosen: %s of %s", t.chosen, t.max)
                if t.left then chosen = chosen .. ", " .. F("CombatPoolLeft", "hit points left: %s", t.left) end
            end
            say(c.armed.name .. ", " .. prefix .. previewText(host.preview(), true) .. chosen)
            return true
        end
        if id == "castNow" then castNow(); return true end
        if c.armed then
            if id == "interactReview" then useOnAim(ctx); return true end
            if id == "interactCursor" then
                if not ctx or not ctx.cursor then return false end
                if notMyTurn() then return true end
                local name = c.armed.name
                local function clicked(ok, reason)
                    say(ok and F("CombatUsingAtCursor", "%s at the cursor", name) or reason or T("CombatActionRefused", "The game refused the action"))
                end
                -- A creature or an object under the cursor is the target itself, as under a
                -- sighted player's pointer: a click on its place alone was a click on the ground
                -- (Fire Bolt at an oil barrel, 2026-12-15). An action aimed at a place (an area,
                -- a jump) keeps the cursor's point.
                -- It is used as I uses the scanner's target (useTarget): a bare click skipped
                -- the game's refusal, the walk-first watch and the check on a choice the game
                -- has not readied, and Main Hand Attack picked from the bar opened a chest as
                -- "Main Hand Attack on Chest" (blindadventurer, review of #49, 2026-12-16).
                -- Those read the game's preview on the target, so one not aimed at yet is
                -- aimed at first and used once that preview has come (tick, c.pending.use).
                local under = ctx.under
                if aimable(under) and not c.aimsAtGround() and not (host.areaKind and host.areaKind(c.armed.spell)) then
                    if c.aim and c.aim.id == under.id and not c.aim.point then useTarget(under); return true end
                    c.review(under)
                    if c.pending then c.pending.use = under end
                    return true
                end
                -- A place the game refuses for the second step is not clicked and called used:
                -- "Scroll of Revivify at the cursor" was said twice over "Target is blocked!"
                -- and "Target can't be a creature." (2026-12-15).
                -- A thrown item is held to the same, but for a refusal the game's click walks
                -- past: out of a fight the character walks into range and throws.
                if c.destination or c.thrown then
                    local p = host.preview()
                    if p and p.canExecute == false and not (c.thrown and walksFirst(p)) then say(refusalText(p)); return true end
                end
                local ok, reason = host.useAt(ctx.cursor, clicked)
                if not ok then clicked(false, reason) end
                return true
            end
            if id == "move" then
                -- The game drops the readied slot a moment after its cancel command; until it
                -- has, the slot is not read as readied anew (tick).
                c.cancelled = { key = c.armed.key, at = host.time() }
                clearAim(); host.cancel(); c.armed = nil; c.chosen = nil
                say(T("CombatActionCancelled", "Action cancelled")); return true
            end
            return false
        end
        if id == "interactReview" then return attack(ctx) end
        if id == "move" then return planMove(ctx) end
        if id ~= "move" then c.plan = nil; c.partial = nil end
        return false
    end

    local PARTY_WAIT = 1
    local function announceTurn(s, now)
        -- Our turn is said from the party's own list, once the game has filled it; a list still
        -- empty after a second (a party member the player does not steer) is not waited for.
        if s.partyPending then
            c.partyWaitFrom = c.partyWaitFrom or now
            if now - c.partyWaitFrom < PARTY_WAIT then return end
        else c.partyWaitFrom = nil end
        local key = s.inCombat and table.concat(s.acting or {}, "|") or nil
        if key == c.turnKey then return end
        c.turnKey = key
        if not key or key == "" then return end
        c.turnSaidAt = host.time()
        -- A downed one is named with the game's word for it (DOWNED: "Downed", "Sterbend").
        local names = {}
        for i, name in ipairs(s.acting) do
            names[i] = s.downed and s.downed[name] and (name .. " " .. T("h371b7c23g65beg45f4g8680gbcd03907e57f", "Downed")) or name
        end
        if s.partyTurn and not s.myTurn then
            -- The selected character is done; the others' portraits are still active.
            say(F("CombatPartyTurn", "Your turn: %s", table.concat(names, ", ")), false)
        elseif s.myTurn and s.actor and #s.acting > 1 then
            -- Party members next in initiative share one turn; any of them can act until Space.
            say(F("CombatYourTurnShared", "Your turn: %s. %s: %s", table.concat(names, ", "), s.actor.name, resources(s)), false)
        elseif s.myTurn and s.actor then
            local goal = c.goal and goalText(s)
            say(join({ F("CombatYourTurn", "Your turn, %s", s.actor.name), resources(s), goal }), false)
        else
            local first = s.acting[1]
            local enemy = s.actingEnemy and (", " .. T("CombatEnemy", "enemy")) or ""
            say(F("CombatTurnOf", "%s's turn", first) .. enemy, false)
        end
    end

    -- The character the player steers (2026-12-05, the player's request). F1-F4, [ and ] or a
    -- portrait click change it and a sighted player sees the portrait light up; here its name
    -- is said. In a fight the game also selects whoever's turn begins, and the turn
    -- announcement already names them, so a change that comes within a moment of a turn being
    -- announced, before or after it, is not said again.
    local SAME_MOMENT = 0.4
    local STALE = 2
    local function watchCharacter(s, now)
        local id = s.actor and s.actor.id
        if id and id ~= c.actorId then
            -- The first character seen, when the game loads, is not news.
            if c.actorId ~= nil then c.actorPending = { name = s.actor.name, at = now } end
            c.actorId = id
        end
        local p = c.actorPending
        if not p then return end
        if now - p.at > STALE or c.turnSaidAt and math.abs(c.turnSaidAt - p.at) <= SAME_MOMENT then
            c.actorPending = nil; return
        end
        -- Out of a fight there is no turn announcement to wait for.
        if s.inCombat and now - p.at < SAME_MOMENT then return end
        c.actorPending = nil
        say(p.name)
    end

    -- Harm out of a fight (live 2026-12-01: a trap shot the whole party with fire for 25 s, no
    -- fight began, and nothing was spoken until all four were dead). A sighted player sees the
    -- health bars drop, the flames and the shooter; here the party's health is watched, a
    -- volley is gathered for a moment and said at once, interrupting, with the source when the
    -- log names it. A walk the mod started is stopped (host.danger).
    local HARM_GATHER = 0.5
    local SOURCE_AGAIN = 10
    local STATUS_AGAIN = 8
    local REMARK_AFTER_ROLL = 3
    local function kindOf(kinds, i)
        local k = kinds and kinds[i]
        return type(k) == "string" and k or ""
    end
    local function mentionsParty(line)
        for _, m in ipairs(c.partyNow or {}) do
            if m.name and m.name ~= "" and line:find(m.name, 1, true) then return true end
        end
        return false
    end
    local function startsWithParty(line)
        for _, m in ipairs(c.partyNow or {}) do
            if m.name and m.name ~= "" and line:sub(1, #m.name) == m.name then return true end
        end
        return false
    end
    -- Health of the party members near the selected one, compared with the last poll.
    local function watchHealth(now)
        local party = host.party and host.party()
        if not party then return end
        c.partyNow = party
        c.hp = c.hp or {}
        local present = {}
        for _, m in ipairs(party) do
            present[m.id] = true
            local hp = m.health and m.health.hp
            local last = c.hp[m.id]
            if type(hp) == "number" and type(last) == "number" and hp < last then
                if not c.harm then
                    c.harm = { since = now, members = {}, order = {} }
                    local p = c.pendingSource
                    if p and now - p.at <= 2 then c.harm.sourceLine = p.line end
                    c.pendingSource = nil
                end
                local entry = c.harm.members[m.id]
                if not entry then
                    entry = { name = m.name, lost = 0 }
                    c.harm.members[m.id] = entry; c.harm.order[#c.harm.order + 1] = m.id
                end
                entry.lost = entry.lost + (last - hp); entry.health = m.health
            end
            if type(hp) == "number" then c.hp[m.id] = hp end
        end
        for id in pairs(c.hp) do if not present[id] then c.hp[id] = nil end end
    end
    local function harmText(h, now)
        local parts = {}
        for _, id in ipairs(h.order) do
            local m = h.members[id]
            parts[#parts + 1] = F("HarmMember", "%s: minus %s, %s", m.name, number(m.lost), healthText(m.health) or "")
        end
        local text = table.concat(parts, "; ")
        -- Where it comes from: the scanner's place for the attacker the log names, said again
        -- only when it changes or after a while.
        local source = h.sourceLine
        if source then
            local where = host.whereIs and host.whereIs(source)
            local said = where or source
            if said ~= c.sourceSaid or now - (c.sourceAt or -math.huge) >= SOURCE_AGAIN then
                c.sourceSaid, c.sourceAt = said, now
                text = text .. ". " .. (where and F("HarmSource", "Source: %s", where) or source)
            end
        end
        return text
    end
    local function flushHarm(now)
        local h = c.harm
        if not h or now - h.since < HARM_GATHER then return end
        c.harm = nil
        local stopped = host.danger and host.danger(now)
        local text = harmText(h, now)
        if stopped then text = T("HarmWalkStopped", "Walk stopped") .. ". " .. text end
        say(text, true)
        for _, line in ipairs(h.statuses or {}) do say(line, false) end
    end
    -- The log out of a fight: checks the party rolls by itself and the remark after one (the
    -- game's warning of a trap is such a remark, shown as text only), a party member spotted
    -- while sneaking, harmful statuses, falling and death. Damage itself is said from health (flushHarm); its first line naming an
    -- attacker (one that does not begin with a party member's name) gives the source.
    local function quietLog(now, fresh, kinds)
        local worldActive = not host.worldActive or host.worldActive()
        c.statusSaid = c.statusSaid or {}
        for i, line in ipairs(fresh) do
            local kind = kindOf(kinds, i)
            -- What the party itself does out of a fight is followed to its end, as in a fight: the
            -- outcome lines after a party member's own action (the damage to a web shot out of a
            -- fight went unsaid, only its destruction was heard, 2026-12-11). Another's action
            -- ends it.
            if kind:find("SpellEntry", 1, true) then
                c.partyAction = startsWithParty(line) and now or nil
            end
            local outcome = kind:find("HitDamaged", 1, true) or kind:find("HitFailed", 1, true)
                or kind:find("HitResisted", 1, true) or kind:find("HitNullDamage", 1, true)
            if outcome and c.partyAction and now - c.partyAction <= PARTY_ACTION and not mentionsParty(line) then
                say(line, false)
            elseif kind:find("RollFinished", 1, true) then
                if worldActive and mentionsParty(line) then
                    c.rollAt = now
                    say(line, false)
                    if host.danger and host.danger(now) then say(T("HarmWalkStopped", "Walk stopped"), false) end
                end
            elseif kind:find("XpGained", 1, true) then
                say(line, false)
            elseif kind:find("StealthSpotted", 1, true) then
                if mentionsParty(line) then say(line, false) end
            elseif kind:find("AutomaticDialog", 1, true) then
                if worldActive and now - (c.rollAt or -math.huge) <= REMARK_AFTER_ROLL then say(line, false) end
            elseif kind:find("HitDamaged", 1, true) then
                if mentionsParty(line) and not startsWithParty(line) then
                    if c.harm then c.harm.sourceLine = c.harm.sourceLine or line
                    else c.pendingSource = { line = line, at = now } end
                end
            elseif kind:find("HealedEntry", 1, true) then
                -- A heal on one of the party, in the game's own words with the amount ("lenar
                -- healed Astarion by 12 hit points"): it went unsaid out of a fight (2026-12-09),
                -- where health is watched for losses only.
                if mentionsParty(line) then say(line, false) end
            elseif kind:find("StatusAdded", 1, true) or kind:find("KilledDefender", 1, true) or kind:find("EntityDied", 1, true) then
                if mentionsParty(line) and now - (c.statusSaid[line] or -math.huge) >= STATUS_AGAIN then
                    c.statusSaid[line] = now
                    if c.harm then c.harm.statuses = c.harm.statuses or {}; table.insert(c.harm.statuses, line)
                    else say(line, false) end
                end
            end
        end
    end

    -- Experience from the game's log (ls.VMXpGainedEntry, "Astarion gains 36 experience"), in a
    -- fight and out of one, wherever the camera is: the number over a character's head is drawn
    -- only while it is on screen, and Trials of Tav's reward after a fight went unsaid
    -- (2026-12-13). The game gives a shared kill one line per party member; the same amount to
    -- several of them in one poll is said once.
    local function isXp(kinds, i) return kindOf(kinds, i):find("XpGained", 1, true) ~= nil end
    local function collapseXp(fresh, kinds)
        -- Per amount, the lines and the different names (the line without its number). A shared
        -- kill gives each member one line; two kills in one poll give a member two, and then the
        -- lines are said as they are, so the count never names more members than got it.
        local groups, count = {}, 0
        for i, line in ipairs(fresh) do
            local amount = isXp(kinds, i) and line:match("(%d+)")
            if amount then
                count = count + 1
                local g = groups[amount] or { lines = 0, names = {}, distinct = 0 }
                groups[amount] = g
                g.lines = g.lines + 1
                local who = line:gsub(amount, "", 1)
                if not g.names[who] then g.names[who] = true; g.distinct = g.distinct + 1 end
            end
        end
        if count < 2 then return fresh, kinds end
        local function shared(amount)
            local g = amount and groups[amount]
            return g and g.lines > 1 and g.distinct == g.lines
        end
        local outLines, outKinds, merged = {}, {}, {}
        for i, line in ipairs(fresh) do
            local amount = isXp(kinds, i) and line:match("(%d+)")
            if shared(amount) then
                if not merged[amount] then
                    merged[amount] = true
                    outLines[#outLines + 1] = F("CombatXpEach", "Experience: %s each for %s party members", amount, groups[amount].lines)
                    outKinds[#outKinds + 1] = kindOf(kinds, i)
                end
            else
                outLines[#outLines + 1] = line
                outKinds[#outKinds + 1] = kindOf(kinds, i)
            end
        end
        return outLines, outKinds
    end
    -- A level waiting to be taken: said once when it comes, for each party member, and once at the
    -- first look after a load; again only after that level was taken. The game's own sign is the
    -- level-up button on the action bar, which shows only out of a fight.
    local LEVEL_EVERY = 1
    local function watchLevels(now)
        if not host.levels or now - (c.levelsAt or -math.huge) < LEVEL_EVERY then return end
        c.levelsAt = now
        local all = host.levels()
        if not all then return end
        c.levelReady = c.levelReady or {}
        for _, m in ipairs(all) do
            if m.ready and not c.levelReady[m.id] then
                say(F("CombatLevelUpReady", "%s can level up", m.name), false)
            end
            c.levelReady[m.id] = m.ready or nil
        end
    end

    -- Outside a fight the log is only followed, so a fight starts with nothing old to read.
    local function readLog(speaking, now)
        local count, fresh, kinds = host.logSince(c.logSeen)
        if not count then return end
        if c.logSeen == nil then c.logSeen = count; return end -- baseline
        -- A lower count is the game trimming a full log, the new baseline; its new lines are
        -- still said (the host leaves out a refill after a load itself).
        if count ~= c.logSeen then c.logSeen = count; c.logCursor = nil end
        -- Lines can arrive after their entry (the host retries entries still without text).
        -- All of them are said, however many: the host leaves out only the game's refill of
        -- the whole log after a load.
        if #fresh == 0 then return end
        fresh, kinds = collapseXp(fresh, kinds)
        if speaking then
            for _, line in ipairs(fresh) do say(line, false) end
        else quietLog(now, fresh, kinds) end
    end

    local CHOSEN_FOR = 60
    -- How long the game may keep showing a cancelled action as readied.
    local CANCEL_SETTLE = 1
    -- The walk's own jump (a11y-world, autoJump): the game's action readied from its bar, aimed
    -- at the point, and used there only when the game's preview for that point says it can be
    -- (the answer the player hears at the cursor); otherwise cancelled. done(true) once the
    -- click went, done(false, why) with the game's reason. Not in a fight: the walk never jumps
    -- there, a turn is the player's.
    local AUTO_READY = 3
    function c.useAtPoint(spell, point, done)
        if (c.state and c.state.inCombat) or type(point) ~= "table" then return false, "in a fight" end
        if not (host.readyAction and host.pointPreviewMatches and host.aimArea) then return false, "no action bar" end
        local ok, why = host.readyAction(spell)
        if not ok then return false, why end
        c.auto = { spell = spell, point = { point[1], point[2], point[3] }, at = host.time(), done = done }
        return true
    end
    local function followAuto(now)
        local u = c.auto
        if not u then return end
        local function finish(ok, why) if c.auto == u then c.auto = nil end; if u.done then u.done(ok, why) end end
        if not u.aimed then
            if c.armed and c.armed.spell == u.spell then
                host.aimArea(u.point); c.areaAim = true; u.aimed = true; u.at = now
            elseif now - u.at > AUTO_READY then finish(false, nil) end
            return
        end
        local ready = settled(u, host.pointPreviewMatches(u.point, u.spell), now)
        if ready == nil then return end
        local p = ready and host.preview() or nil
        if host.trace then
            host.trace(string.format("walk's %s at %.1f/%.1f/%.1f ready=%s canExecute=%s info=%s", u.spell, u.point[1], u.point[2], u.point[3],
                tostring(ready), tostring(p and p.canExecute), table.concat(p and p.info or {}, " | ")))
        end
        if not p or p.canExecute == false then
            clearAim(); host.cancel(); c.armed = nil
            finish(false, p and previewText(p, false) or nil)
            return
        end
        c.auto = nil
        local sent, reason = host.useAt(u.point, function(ok, why) if u.done then u.done(ok, why) end end)
        if not sent and u.done then u.done(false, reason) end
    end
    local tickBody
    function c.tick()
        if host.frame then host.frame(true) end
        local ok, err = pcall(tickBody)
        if host.frame then host.frame(false) end
        if not ok then error(err, 0) end
    end
    function tickBody()
        local now = host.time()
        playCues(now)
        local polled = now - c.lastPoll >= POLL
        if polled then
            c.lastPoll = now
            local s = host.state()
            if s then
                local was = c.fighting
                c.state, c.fighting = s, s.inCombat == true
                if s.inCombat and not was then say(T("CombatBegins", "Combat"), false)
                elseif was and not s.inCombat then
                    c.turnKey = nil; c.plan = nil; c.partial = nil; c.goal = nil
                    say(T("CombatEnds", "Combat over"), false)
                end
                announceTurn(s, now)
                -- What the end-turn button shows: requested (Y, Space), or taken back while the
                -- turn is still ours. Its end is the next turn's announcement, not a cancel. The
                -- button is the selected character's: picking another in a shared turn is no change.
                local who = s.actor and (s.actor.entity or s.actor.name)
                if s.inCombat and s.endTurnRequested ~= nil then
                    if c.endTurn ~= nil and c.endTurnWho == who and s.endTurnRequested ~= c.endTurn then
                        if s.endTurnRequested then say(T("CombatEndTurnRequested", "End turn requested"), false)
                        elseif s.myTurn then say(T("CombatEndTurnCancelled", "End turn cancelled"), false) end
                    end
                    c.endTurn, c.endTurnWho = s.endTurnRequested, who
                elseif not s.inCombat then c.endTurn, c.endTurnWho = nil, nil end
                watchCharacter(s, now)
            end
            watchHealth(now)
            watchLevels(now)
            -- The planned spot goes once the character has moved, the turn has passed or the fight
            -- is over.
            if c.spot then
                local at = host.position and host.position()
                local from = c.spot.from
                if (s and not s.inCombat) or c.turnKey ~= c.spot.turn
                    or (at and from and math.sqrt((at[1] - from[1]) ^ 2 + (at[3] - from[3]) ^ 2) > 0.5) then
                    c.spot = nil; dropWalk()
                end
            end
            if c.fighting then c.harm = nil end
            if s then readLog(s.inCombat, now) end
            if not c.fighting then flushHarm(now) end
            local armed = host.armed()
            -- An action just cancelled still shows as readied for a moment: "Action cancelled"
            -- was followed by "Aiming Healing Word" 17 ms later (heard 2026-12-15).
            if c.cancelled then
                if armed and armed.key == c.cancelled.key and now - c.cancelled.at < CANCEL_SETTLE then armed = nil
                else c.cancelled = nil end
            end
            -- What was chosen in the action bar counts as readied for a minute, until used once
            -- or cancelled, when the game shows nothing readied (live 2026-11-30: the main-hand
            -- attack chosen out of a fight was never seen as readied, and I did an ordinary
            -- interaction). It is clicked only when the game's preview is that action (useOnAim).
            -- Once the game shows that choice readied, the game owns it.
            if armed and c.chosen and armed.spell == c.chosen.spell then c.chosen = nil end
            -- A choice carries the key the game gives the same action once it shows it readied
            -- (host.armed: the spell and its slot level), so the game's own record takes its
            -- place as the same action, unsaid (heard 2026-12-09: every action chosen in the bar
            -- was announced twice, first as the choice, then as the game's).
            if not armed and c.chosen then
                if now - c.chosen.at <= CHOSEN_FOR then
                    armed = { key = c.chosen.key, name = c.chosen.name, spell = c.chosen.spell, chosen = true }
                else c.chosen = nil end
            end
            local before = c.armed
            if armed and not before and c.hoverUntil and now < c.hoverUntil then armed = nil end
            if armed and before and before.key == armed.key then
                c.armed = armed
                -- A choice from the bar is said before the game shows it readied, so without
                -- its count ("Aiming Magic Missile", 2026-12-15); the count follows once the
                -- game's own slot gives it.
                if before.chosen and not armed.chosen and severalTargets() then say(aimingText(armed), false) end
            elseif armed then
                c.armed = armed
                c.plan = nil; c.areaSaid = nil
                -- A readied action previews itself; the walk's hover is given back.
                dropWalk()
                -- The walk's own jump is said by the walk.
                if not (c.auto and c.auto.spell == armed.spell) then say(aimingText(armed)) end
                -- A creature already aimed at keeps the aim for the new action.
                if c.aim then host.aim(c.aim.entity); c.pending = { id = c.aim.id, at = now } end
            elseif not armed and before then
                c.armed = nil
                clearAim()
            end
        end
        followWalkFirst(now)
        followAuto(now)
        -- The game's list of targets is read once a tick for both.
        local targets = c.armed and not c.armed.chosen and host.targeting and host.targeting() or nil
        followTargets(now, targets)
        followStep(now, targets)
        local attackReady = c.attackPending and previewReady(c.attackPending, c.attackPending.entity, nil, now)
        if attackReady ~= nil then
            local pending = c.attackPending; c.attackPending = nil
            attackNow(pending, attackReady)
        end
        local w = c.walkThere
        if w and w.ctx.walkTo then
            if now < (w.next or w.at + WALK_STEP) then
            elseif w.ctx.walkTo(w.point) then
                c.walkThere = nil
                say(F("CombatWalkingTo", "Walking to %s", w.name))
            elseif now - w.at > WALK_TRY then
                c.walkThere = nil
                say(T("MovementUnavailable", "Movement unavailable"))
            else w.next = now + WALK_STEP end
        elseif w then c.walkThere = nil end
        if c.walk and c.walk.at then
            local match, kind, at, path
            if host.walkPreviewMatches then match, kind, at, path = host.walkPreviewMatches(c.walk.point) end
            local ready = settled(c.walk, match, now)
            if ready ~= nil then
                -- Read once; the hover stays on the spot while it is planned.
                c.walk.at = nil
                local p = ready and not c.armed and host.preview() or nil
                if host.trace then
                    host.trace(string.format("walk preview ready=%s task=%s target=%s path=%s/%s aoo=%s", tostring(ready), tostring(kind),
                        at and string.format("%.1f/%.1f/%.1f", at[1], at[2], at[3]) or "-",
                        tostring(path and path.calculated), tostring(path and path.distance), tostring(p and p.aoo)))
                end
                if p and p.aoo then say(T("CombatProvokes", "provokes attacks of opportunity"), false) end
            end
        end
        -- An area aimed at a resting point: said once the game has answered for it (watchArea).
        if c.area and not c.armed then host.watchArea(nil); c.area = nil end
        local a = c.area
        if a and a.point and (a.ready or now - a.at >= PREVIEW_GIVE_UP) then
            c.area = nil
            if not a.ready then host.watchArea(nil) end
            local answer = a.ready
            local key = answer and answer.list and caughtKey(answer.list)
            local text = key and caughtText(answer.list, true)
            -- A zone aimed at a creature is a choice of target, said each time; a resting cursor
            -- says only a change.
            local fresh = text and (a.zone or key ~= c.areaSaid)
            if host.logArea then
                host.logArea({ spell = c.armed.spell, point = a.point, raw = answer and answer.raw, caught = answer and answer.list,
                    game = answer and answer.info, said = fresh and text or nil, waited = now - a.at, gaveUp = answer == nil or nil })
            end
            if fresh then c.areaSaid = key; say(text, false)
            elseif a.zone and not answer then say(T("CombatNoPreview", "No preview for this target"), false) end
        end
        local q = c.pointAim
        if q and not c.armed then c.pointAim = nil
        elseif q then
            local ready = settled(q, host.pointPreviewMatches and host.pointPreviewMatches(q.point, c.armed.spell), now)
            if ready ~= nil then
                c.pointAim = nil
                local p = ready and host.preview() or nil
                if host.trace then
                    host.trace(string.format("point preview %s at %.1f/%.1f/%.1f ready=%s canExecute=%s info=%s", tostring(c.armed.spell),
                        q.point[1], q.point[2], q.point[3], tostring(ready), tostring(p and p.canExecute), table.concat(p and p.info or {}, " | ")))
                end
                if not p then say(T("CombatNoPreview", "No preview for this target"), false)
                elseif p.canExecute == false then say(previewText(p, false), false)
                else
                    -- The game's warning goes with it: a jump that first walks out of a foe's
                    -- reach provokes as a walk does (Astarion, 2026-12-10: the cursor said so,
                    -- "can be used here" alone did not, and the ettercap struck).
                    say(join({ T("CombatCanUseHere", "can be used here"),
                        p.aoo and T("CombatProvokes", "provokes attacks of opportunity") or nil }), false)
                end
            end
        end
        if c.pending and c.armed then
            local ready = aimReady(c.pending, c.aim and c.aim.entity, c.armed.spell, now)
            if ready ~= nil then
                local readings, use = c.pending.readings, c.pending.use
                c.pending = nil
                -- With an area spell, the others it catches are the game's answer for this
                -- creature: the preview waits for it (watchArea), else it is said at once.
                local area = ready and host.areaKind and host.areaKind(c.armed.spell) and c.aim
                -- Enter on what the cursor stands on waited for this preview: the action is
                -- used now, and what is said is the use or the game's refusal. A preview that
                -- never came is no ground for a click: whatever the game shows then is another
                -- target's. A choice the game has not readied says so itself (useTarget).
                if use and c.aim and c.aim.id == use.id and (ready or c.armed.chosen) then useTarget(use)
                elseif area and watchArea({ entity = c.aim.entity }) then c.area.preview = true; c.area.readings = readings
                else
                    say(ready and aimText(readings) or T("CombatNoPreview", "No preview for this target"), false)
                    if ready then rememberAnswer(readings) end
                end
            end
        end
        -- An answer that changes has to hold for VERDICT_HOLD before it is said, so the slower
        -- poll is often enough to read the game's preview for it.
        if polled then followAnswer(now) end
        a = c.area
        if a and a.preview and (a.ready or now - a.at >= PREVIEW_GIVE_UP) then
            c.area = nil
            if not a.ready then host.watchArea(nil) end
            say(aimText(a.readings, a.ready), false)
        end
    end

    -- level: the slot's SpellSlotLevel, as host.armed keys the action the game shows readied.
    function c.chose(spell, name, level)
        if type(spell) ~= "string" or spell == "" then return end
        c.chosen = { spell = spell, name = name or spell, at = host.time(), key = spell .. "/" .. tostring(level or "") }
    end
    -- The pad's A on the game's own target (a11y-world): the game's reason when it will not.
    function c.padConfirm()
        if not c.armed or notMyTurn() then return end
        local p = host.preview()
        c.walkFirst = nil
        if walksFirst(p) then watchWalkFirst(p, c.aim and c.aim.name)
        elseif p and p.canExecute == false then say(refusalText(p)) end
    end
    function c.stop() c.auto = nil; clearAim(); dropWalk(); c.pointAim = nil; c.armed = nil; c.chosen = nil; c.plan = nil; c.spot = nil; c.cues = nil end
    function c.status()
        return { armed = c.armed and c.armed.name, aim = c.aim and c.aim.name, inCombat = c.fighting == true,
            turn = c.turnKey, logSeen = c.logSeen }
    end
    return c
end

return M
