-- Everything about the element under the cursor, written down as the player moves.
--
-- The instrument for a question that cannot be asked at the console: the screens worth
-- investigating are the ones a player has to be *inside* to reach, and reaching them costs
-- the position. Character creation is the case that forced this - you cannot hold the cursor
-- on an ability row and type `LV.focus()` in another window, because leaving the game loses
-- the row. Every earlier probe here assumed somebody could type at the moment that mattered.
-- This one assumes nobody can.
--
-- So: arm it once, play, come back. Every time the cursor moves - or the thing under it
-- changes without moving, which is what a carousel does - a block goes into the log with
-- everything anybody has wanted to know about an element so far:
--
--   * what the layer SAID, beside what was actually there, which is the whole diagnosis in
--     two lines. `Pad.lastSaid` is the sentence that went to the screen reader.
--   * `near`, the walk at the budget the reader really uses (60/8, `a11y-pad`'s `base`
--     branch), and `deep`, the same walk with the brakes off. Equal means the text is not
--     there and the fix is elsewhere; different means the text is there and the budget is
--     what is stopping it. That is a different fix each way and it is the question that
--     comes up on every screen.
--   * the record behind the row, flattened, because half these screens are template-bound
--     and the caption is as likely to be in the data as in the tree.
--   * the ancestry, so a caption that sits on some ancestor can be found without guessing.
--   * the screen's own view model, scalars only, which is where budgets and counters live.
--
-- The log is read back off disk on every start and appended to, for the reason probe-appear
-- gives: loading a save wipes the client Lua state and every dev module with it, and this is
-- exactly the probe that must survive the player getting on with playing.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-focus", "FQ")
--     Mods.BG3Access.FQ.start(1754300000)   -- epoch seconds, so lines carry wall-clock time
--     Mods.BG3Access.FQ.stop()
--
-- But the way to run it is tools/watch-arm.ps1, which does all three from outside and puts
-- them back after a save load:
--
--     powershell -File tools\watch-arm.ps1 -Probe probe-focus -Global FQ -Beat focus_beat.txt
--
-- That takes no window focus - console-send writes into the game console's input buffer - so
-- arming it does not cost the player their place either. Hence the heartbeat below.

local A, Pad = _G.A11y, _G.Pad
if A == nil or Pad == nil then
    Ext.Utils.Print("[focus] the layer is not up - push it first")
    return
end

local W = { ticks = 0, sig = nil, lines = nil, blocks = 0 }

local LOG  = "A11y/focus_log.txt"
-- Written about once a second so watch-arm.ps1 can tell "still running" from "the state was
-- wiped by a save load and took this module with it". Its name is the -Beat argument there.
local BEAT = "A11y/focus_beat.txt"

-- The log is rewritten whole, so this is what keeps that write small - but 4000 was far too
-- small: one pass over the ability tab filled it and pushed the walk in that got there off
-- the front. A block is ~25 lines, so this holds roughly 800 of them, a whole session.
W.LINE_CAP = 20000
W.EVERY = 6             -- ticks between passes, i.e. ~5 Hz, the rate the reader polls at
W.CHAIN_MAX = 12
W.DEEP = { 400, 14 }    -- "everything there"
W.NEAR = { 60, 8 }      -- what a11y-pad's `base` branch actually gets

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end

local function str(v) return tostring(soft(function() return tostring(v) end)) end

--- Wall-clock seconds, taken from a base handed in at start. The extender offers a monotonic
--- microsecond counter and no calendar, and "412 s after arming" cannot be lined up with
--- anything a player says afterwards.
local function now()
    local t = soft(Ext.Utils.MicrosecTime) or 0
    if W.t0 == nil then W.t0 = t end
    return (W.base or 0) + math.floor((t - W.t0) / 1000000)
end

local function save()
    -- Trimming moves every line down, and `W.saidAt` is an index into this same table waiting
    -- to be filled in on the next pass. Left uncorrected it would rewrite whatever line had
    -- slid into that slot - a `rec.` line in the middle of an unrelated block.
    local over = #W.lines - W.LINE_CAP
    if over > 0 then
        for _ = 1, over do table.remove(W.lines, 1) end
        if W.saidAt ~= nil then
            W.saidAt = W.saidAt - over
            if W.saidAt < 1 then W.saidAt = nil end
        end
    end
    soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
end

local function put(line)
    W.lines[#W.lines + 1] = tostring(line)
end

local function loadLog()
    local s = soft(Ext.IO.LoadFile, LOG)
    local out = {}
    if type(s) == "string" then
        for line in s:gmatch("[^\r\n]+") do out[#out + 1] = line end
    end
    return out
end

--- One line per scalar the object carries, sorted, objects followed one level down.
---
--- One level and not more on purpose: `DummyCharacter.Stats.Abilities` is a collection of six
--- records each holding a dozen numbers, and unfolded whole it buries the four keys anybody
--- came for. What is wanted here is the shape - which names exist and what type they are -
--- and the shape is visible at one level.
local function scalars(o, prefix, out, depth)
    out = out or {}
    depth = depth or 0
    local p = soft(function() return o:GetAllProperties() end)
    if type(p) ~= "table" then return out end
    local names = {}
    for k in pairs(p) do names[#names + 1] = tostring(k) end
    table.sort(names)
    for _, k in ipairs(names) do
        local v = p[k]
        local t = type(v)
        local key = (prefix ~= "" and (prefix .. "." .. k)) or k
        if t == "boolean" or t == "number" then
            out[#out + 1] = key .. " = " .. str(v)
        elseif t == "string" then
            local s = (#v > 200) and (v:sub(1, 200) .. "...") or v
            -- A handle is unreadable and its text is the point, so both go down.
            local loc = soft(function() return Pad.loca(v) end)
            if type(loc) == "string" and loc ~= v and loc ~= "" then
                out[#out + 1] = key .. " = " .. s .. "  -> " .. loc
            else
                out[#out + 1] = key .. " = " .. s
            end
        elseif t == "userdata" and depth < 1 then
            scalars(v, key, out, depth + 1)
        end
    end
    return out
end

local function textOf(o, budget)
    local t = soft(A.collectText, o, budget[1], budget[2])
    if type(t) ~= "table" or #t == 0 then return "" end
    return table.concat(t, " | ")
end

--- What the cursor is on, and what the layer made of it.
local function block(a, focused)
    local p = A.props(focused)
    local cls, label = A.splitToString(A.realType(focused))

    local near = textOf(focused, W.NEAR)
    local deep = textOf(focused, W.DEEP)

    put("")
    put("=== " .. now() .. "s  " .. str(a.name) .. "  [" .. cls .. " " .. str(p.Name) .. "]")
    -- A placeholder, filled in by the flush below once the layer has had a pass to speak.
    -- Read at this instant it is the *previous* element's sentence: this probe notices the
    -- focus change on the same tick the reader does, and there is no ordering between two
    -- Tick subscribers. The first capture had every block reporting the line before it, which
    -- is worse than useless when the whole point is to judge what was said about this row.
    W.saidAt = #W.lines + 1
    put("said : ...")
    put("near : " .. near)
    if deep ~= near then
        put("DEEP : " .. deep)
    else
        put("deep : (same - the text is not there, the budget is not what is stopping it)")
    end
    if type(p.Text) == "string" and p.Text ~= "" then put("text : " .. p.Text) end
    if type(label) == "string" and label ~= "" then put("label: " .. label) end

    -- The record behind the row. `dataBehind` is the one that works on a generated row, whose
    -- context is inherited and so appears in neither its properties nor its children.
    local rec = soft(Pad.dataBehind, focused)
    if type(rec) == "table" then
        local keys = {}
        for k in pairs(rec) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local v = rec[k]
            local t = type(v)
            if t == "boolean" or t == "number" then
                put("  rec." .. k .. " = " .. str(v))
            elseif t == "string" then
                local loc = soft(function() return Pad.loca(v) end)
                if type(loc) == "string" and loc ~= v and loc ~= "" then
                    put("  rec." .. k .. " = " .. v .. "  -> " .. loc)
                else
                    put("  rec." .. k .. " = " .. ((#v > 200) and (v:sub(1, 200) .. "...") or v))
                end
            elseif t == "userdata" then
                for _, line in ipairs(scalars(v, k, {}, 0)) do put("  rec." .. line) end
            end
        end
    end

    -- The ancestry, nearest first. A caption that lives on an ancestor is found here rather
    -- than guessed at, and the depth it sits at is the number the budget has to clear.
    local chain = Pad.focusPath
    if type(chain) == "table" and #chain > 0 then
        local from = math.max(1, #chain - W.CHAIN_MAX)
        for i = #chain, from, -1 do
            local o = chain[i]
            local ap = A.props(o)
            local acls = A.splitToString(A.realType(o))
            local own = textOf(o, { 40, 4 })
            put("  up" .. (#chain - i) .. " : " .. acls .. " " .. str(ap.Name) ..
                ((own ~= "") and ("  <" .. own .. ">") or ""))
        end
    end
    return true
end

--- The screen's own view model, written once per screen rather than once per element.
---
--- It does not change while the player moves inside a screen, and it is the longest part of
--- the block: repeating it for every row would push the rows themselves out of the log.
local function screenBlock(a)
    local rec = soft(Pad.dataOf, a.node)
    if type(rec) ~= "table" then return end
    put("")
    put("--- screen " .. str(a.name) .. " view model ---")
    local keys = {}
    for k in pairs(rec) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = rec[k]
        local t = type(v)
        if t == "boolean" or t == "number" or t == "string" then
            put("  vm." .. k .. " = " .. str(v))
        elseif t == "userdata" then
            for _, line in ipairs(scalars(v, k, {}, 0)) do put("  vm." .. line) end
        end
    end
end

function W.tick()
    W.ticks = W.ticks + 1
    -- The heartbeat leads the early return, not the work: a player standing still on one row
    -- produces no blocks at all, and a watcher that read "no blocks" as "probe died" would
    -- re-arm every thirty seconds for the whole session.
    if W.ticks % 30 == 0 then soft(Ext.IO.SaveFile, BEAT, tostring(now())) end
    if W.ticks % W.EVERY ~= 0 then return end

    -- One pass later, the reader has spoken about the block written last time. Fill its
    -- placeholder in now, while the sentence still belongs to that element.
    if W.saidAt ~= nil and W.lines[W.saidAt] == "said : ..." then
        W.lines[W.saidAt] = "said : " .. str(Pad.lastSaid)
        W.saidAt = nil
        save()
    end

    -- `Pad.active` is what the layer uses to decide which screen is in front of the player,
    -- and it is the wrong tool here: it scans up to 4000 nodes for the screen's text, and
    -- running that five times a second beside the layer's own pass would be felt in the game
    -- by the person this log is being collected for. What is needed is only the screen with
    -- the cursor in it, and two cheap calls answer that - `findWidgets` stops at 60 nodes,
    -- and `focusChain` follows IsKeyboardFocusWithin down direct children only.
    local a, focused = nil, nil
    for _, w in ipairs(soft(Pad.findWidgets) or {}) do
        if w.visible ~= false and w.node ~= nil then
            local leaf = soft(Pad.focusChain, w.node)
            if leaf ~= nil then a, focused = w, leaf break end
        end
    end
    if focused == nil then return end

    -- The signature carries the text as well as the element, because the case this probe was
    -- built for changes the value without moving the cursor: pressing right on a carousel
    -- leaves the focus exactly where it was and swaps what it holds. Keying on the node alone
    -- would log the row once and then go quiet for the whole interesting part.
    local p = A.props(focused)
    local deep = textOf(focused, W.DEEP)
    local sig = str(a.name) .. "|" .. str(p.Name) .. "|" .. deep

    if sig == W.sig then return end
    W.sig = sig

    if W.screen ~= str(a.name) then
        W.screen = str(a.name)
        soft(screenBlock, a)
    end

    local ok = soft(block, a, focused)
    if ok then
        W.blocks = W.blocks + 1
        save()
    end
end

function W.start(base)
    W.stop()
    W.base = tonumber(base) or 0
    -- saidAt indexes the previous run's line table and means nothing against the reloaded one.
    W.t0, W.sig, W.screen, W.saidAt = nil, nil, nil, nil
    W.lines = loadLog()
    W.ticks, W.blocks = 0, 0
    put("")
    put("######## ARMED (" .. #W.lines .. " lines carried over)")
    save()
    W.id = Ext.Events.Tick:Subscribe(W.tick)
    _G.A11Y_FOCUS = W.id
    Ext.Utils.Print("[focus] watching, log has " .. #W.lines .. " lines")
    return true
end

function W.stop()
    local id = W.id or _G.A11Y_FOCUS
    if id ~= nil then soft(function() Ext.Events.Tick:Unsubscribe(id) end) end
    W.id, _G.A11Y_FOCUS = nil, nil
    return true
end

--- How much has been caught, for a caller outside that cannot read the file cheaply.
function W.status()
    Ext.Utils.Print("[focus] armed=" .. tostring(W.id ~= nil) .. " blocks=" ..
                    tostring(W.blocks) .. " lines=" .. tostring(W.lines and #W.lines or 0) ..
                    " screen=" .. str(W.screen))
    return W.blocks
end

Ext.Utils.Print("[focus] ready: FQ.start(epoch) / FQ.status() / FQ.stop()")
return W
