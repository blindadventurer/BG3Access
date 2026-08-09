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
--     branch), and `full`, the same walk escalated until it stops finding anything new.
--     Equal means the text is not there and the fix is elsewhere; different means the text
--     is there and the budget is what is stopping it. That is a different fix each way and
--     it is the question that comes up on every screen.
--   * the record behind the row, flattened, with loca handles resolved.
--   * the ancestry, all of it, so a caption sitting on some ancestor is found not guessed.
--   * the screen's own view model, which is where budgets and counters live.
--
--
-- ## Nothing here truncates silently
--
-- The first version of this file capped the log at 4000 lines and dropped the oldest, clipped
-- strings at 200 characters, stopped the ancestry at 12, and walked the subtree with a fixed
-- node budget. One pass over the character-creation ability tab overran the line cap, and the
-- walk that got there was gone by the time anybody read the file - so the session had to be
-- played twice. That is the failure this comment exists to prevent repeating.
--
-- A cap that throws data away by construction is not a safety measure, it is a second data
-- collection. Where there is a real cost - and there is exactly one, that `Ext.IO` can only
-- rewrite a whole file and never append - the answer is to bound the *write*, not the record:
--
--   * the log rolls into numbered parts. `focus_log.txt` is the part being written; when it
--     grows past PART_LINES it is sealed as `focus_log_001.txt` and a fresh one starts.
--     Every write stays small and no line is ever dropped. Read them in order.
--   * the subtree walk escalates. It starts small and triples until the text stops growing,
--     so the budget fits the element instead of the element being cut to fit the budget. If
--     it ever runs out of escalations the block says BUDGET NOT ENOUGH in full, rather than
--     quietly handing back a short answer that reads exactly like a complete one.
--   * strings go down whole. A description clipped at 200 characters is a description that
--     has to be fetched again.
--   * repetition is deduplicated rather than dropped: standing still writes nothing, and
--     coming back to a row writes it again because by then something may have changed.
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

local W = { ticks = 0, sig = nil, lines = nil, blocks = 0, part = 1 }

local LOG   = "A11y/focus_log.txt"
-- Which part number to open next, so a re-arm after a save load carries on rather than
-- writing over what the last one collected.
local INDEX = "A11y/focus_part.txt"
-- Written about once a second so watch-arm.ps1 can tell "still running" from "the state was
-- wiped by a save load and took this module with it". Its name is the -Beat argument there.
local BEAT  = "A11y/focus_beat.txt"

-- Not a limit on what is kept - only on how much is rewritten per write, which is the one
-- real cost, since Ext.IO has no append. Crossing it seals the part and opens the next.
W.PART_LINES = 4000

W.EVERY = 6             -- ticks between passes, i.e. ~5 Hz, the rate the reader polls at
W.NEAR = { 60, 8 }      -- what a11y-pad's `base` branch actually gets, for the comparison
W.WALK0 = 120           -- where the escalating walk starts
W.WALK_STEPS = 8        -- 120 -> 360 -> ... -> 262440 nodes; past that something is wrong
W.DEPTH = 60            -- focusChain itself guards at 40; no Noesis row is near this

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

local function partName(n)
    return string.format("A11y/focus_log_%03d.txt", n)
end

--- Write the open part. When it has grown past the write budget, seal it under its number and
--- start the next one - the sealed file is never touched again, so nothing is ever rewritten
--- twice and nothing is ever dropped.
local function save()
    soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
    if #W.lines >= W.PART_LINES then
        soft(Ext.IO.SaveFile, partName(W.part), table.concat(W.lines, "\n"))
        W.part = W.part + 1
        soft(Ext.IO.SaveFile, INDEX, tostring(W.part))
        W.lines = { "######## part " .. W.part .. " continues from focus_log_" ..
                    string.format("%03d", W.part - 1) .. ".txt" }
        W.saidAt = nil
        soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
        Ext.Utils.Print("[focus] sealed part " .. (W.part - 1) .. ", continuing")
    end
end

local function put(line)
    W.lines[#W.lines + 1] = tostring(line)
end

local function loadLines()
    local s = soft(Ext.IO.LoadFile, LOG)
    local out = {}
    if type(s) == "string" then
        for line in s:gmatch("[^\r\n]+") do out[#out + 1] = line end
    end
    return out
end

local function loadPart()
    local s = soft(Ext.IO.LoadFile, INDEX)
    return tonumber(s and s:match("%d+")) or 1
end

local function textOf(o, nodes, depth)
    local t = soft(A.collectText, o, nodes, depth or W.DEPTH)
    if type(t) ~= "table" or #t == 0 then return "" end
    return table.concat(t, " | ")
end

--- Everything the subtree says, with the budget grown to fit rather than the answer cut to
--- fit the budget.
---
--- Triples until two successive walks agree, which is the only honest test available:
--- `collectText` reports what it found and not whether it stopped early, so "did I get all of
--- it" can only be answered by asking for more and seeing whether more arrives. Returns the
--- text, the budget that settled it, and whether it never settled - and that last one is
--- reported in the block, because a short answer that came from a wall reads exactly like a
--- short answer that came from a small subtree.
local function fullText(o)
    local budget, prev = W.WALK0, nil
    for _ = 1, W.WALK_STEPS do
        local t = textOf(o, budget)
        if prev ~= nil and t == prev then return t, budget, false end
        prev = t
        budget = budget * 3
    end
    return prev or "", budget, true
end

--- Every scalar the record carries, sorted, objects followed down.
---
--- Depth is bounded because a view model holds cycles (`Next`/`Prev` on a carousel point at
--- each other) and an unbounded walk would not return. Where it stops it says so, so a field
--- that matters and is not here can be asked for on purpose rather than assumed absent.
local MAX_REC_DEPTH = 4
local function scalars(o, prefix, out, depth, seen)
    out, depth, seen = out or {}, depth or 0, seen or {}
    local id = tostring(o)
    if seen[id] then
        out[#out + 1] = prefix .. " = <already written above>"
        return out
    end
    seen[id] = true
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
            -- Whole, never clipped. A description cut at 200 characters is one to fetch again.
            local loc = soft(function() return Pad.loca(v) end)
            if type(loc) == "string" and loc ~= v and loc ~= "" then
                out[#out + 1] = key .. " = " .. v .. "  -> " .. loc
            else
                out[#out + 1] = key .. " = " .. v
            end
        elseif t == "userdata" then
            if depth < MAX_REC_DEPTH then
                scalars(v, key, out, depth + 1, seen)
            else
                out[#out + 1] = key .. " = <deeper than " .. MAX_REC_DEPTH ..
                                "; raise MAX_REC_DEPTH to follow it>"
            end
        end
    end
    return out
end

--- What the cursor is on, and what the layer made of it.
local function block(a, focused, full, budget, saturated)
    local p = A.props(focused)
    local cls, label = A.splitToString(A.realType(focused))
    local near = textOf(focused, W.NEAR[1], W.NEAR[2])

    put("")
    put("=== " .. now() .. "s  " .. str(a.name) .. "  [" .. cls .. " " .. str(p.Name) .. "]")
    -- A placeholder, filled in by the flush in W.tick once the layer has had a pass to speak.
    -- Read at this instant it is the *previous* element's sentence: this probe notices the
    -- focus change on the same tick the reader does, and there is no ordering between two
    -- Tick subscribers. The first capture had every block reporting the line before it, which
    -- is worse than useless when the whole point is to judge what was said about this row.
    W.saidAt = #W.lines + 1
    put("said : ...")
    put("near : " .. near)
    if full ~= near then
        put("FULL : " .. full .. "   (needed " .. budget .. " nodes; the reader gets " ..
            W.NEAR[1] .. "/" .. W.NEAR[2] .. ")")
    else
        put("full : (same - the text is not there, the budget is not what is stopping it)")
    end
    if saturated then
        put("!!!! : BUDGET NOT ENOUGH - the walk was still finding new text at " .. budget ..
            " nodes. Raise W.WALK_STEPS; this block is INCOMPLETE.")
    end
    if type(p.Text) == "string" and p.Text ~= "" then put("text : " .. p.Text) end
    if type(label) == "string" and label ~= "" then put("label: " .. label) end

    -- The record behind the row. `dataBehind` is the one that works on a generated row, whose
    -- context is inherited and so appears in neither its properties nor its children.
    local rec = soft(Pad.dataBehind, focused)
    if type(rec) == "table" then
        -- One `seen` for the whole record, not one per key. A view model shares sub-objects
        -- between its keys, so a fresh table per key re-expanded the same graph over and over:
        -- the carousel rows came out at 2436 lines each and sealed three log parts in four
        -- seconds. Shared, every distinct object is written once and the rest point at it.
        local seen = {}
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
                    put("  rec." .. k .. " = " .. v)
                end
            elseif t == "userdata" then
                for _, line in ipairs(scalars(v, k, {}, 0, seen)) do put("  rec." .. line) end
            end
        end
    end

    -- The ancestry, nearest first, all of it. A caption that lives on an ancestor is found
    -- here rather than guessed at, and the depth it sits at is the number a budget has to
    -- clear. `focusChain` already guards its own descent at 40, so this cannot run away.
    local chain = Pad.focusPath
    if type(chain) == "table" then
        for i = #chain, 1, -1 do
            local o = chain[i]
            local ap = A.props(o)
            local acls = A.splitToString(A.realType(o))
            local own = textOf(o, 40, 4)
            put("  up" .. (#chain - i) .. " : " .. acls .. " " .. str(ap.Name) ..
                ((own ~= "") and ("  <" .. own .. ">") or ""))
        end
    end
    return true
end

--- The screen's own view model, written once per screen rather than once per element.
---
--- It does not change while the player moves inside a screen, and it is the longest thing
--- written: repeating it per row would bury the rows in it.
local function screenBlock(a)
    local rec = soft(Pad.dataOf, a.node)
    if type(rec) ~= "table" then return end
    put("")
    put("--- screen " .. str(a.name) .. " view model ---")
    -- Shared for the whole dump, for the reason the record dump above shares its own.
    local seen = {}
    local keys = {}
    for k in pairs(rec) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = rec[k]
        local t = type(v)
        if t == "boolean" or t == "number" then
            put("  vm." .. k .. " = " .. str(v))
        elseif t == "string" then
            local loc = soft(function() return Pad.loca(v) end)
            if type(loc) == "string" and loc ~= v and loc ~= "" then
                put("  vm." .. k .. " = " .. v .. "  -> " .. loc)
            else
                put("  vm." .. k .. " = " .. v)
            end
        elseif t == "userdata" then
            for _, line in ipairs(scalars(v, k, {}, 0, seen)) do put("  vm." .. line) end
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
    --
    -- This is also the deduplication: standing still repeats the signature and writes nothing.
    local p = A.props(focused)
    local full, budget, saturated = fullText(focused)
    local sig = str(a.name) .. "|" .. str(p.Name) .. "|" .. full

    if sig == W.sig then return end
    W.sig = sig

    if W.screen ~= str(a.name) then
        W.screen = str(a.name)
        soft(screenBlock, a)
    end

    if soft(block, a, focused, full, budget, saturated) then
        W.blocks = W.blocks + 1
        save()
    end
end

function W.start(base)
    W.stop()
    W.base = tonumber(base) or 0
    -- saidAt indexes the previous run's line table and means nothing against the reloaded one.
    W.t0, W.sig, W.screen, W.saidAt = nil, nil, nil, nil
    W.part = loadPart()
    W.lines = loadLines()
    W.ticks, W.blocks = 0, 0
    put("")
    put("######## ARMED at part " .. W.part .. " (" .. #W.lines .. " lines carried over)")
    save()
    W.id = Ext.Events.Tick:Subscribe(W.tick)
    _G.A11Y_FOCUS = W.id
    Ext.Utils.Print("[focus] watching, part " .. W.part .. ", log has " .. #W.lines .. " lines")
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
                    tostring(W.blocks) .. " part=" .. tostring(W.part) .. " lines=" ..
                    tostring(W.lines and #W.lines or 0) .. " screen=" .. str(W.screen))
    return W.blocks
end

Ext.Utils.Print("[focus] ready: FQ.start(epoch) / FQ.status() / FQ.stop()")
return W
