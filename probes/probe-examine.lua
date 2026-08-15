-- What the examine sheet holds when the thing examined is an item and not a creature.
--
-- The sheet stopped being read on 13.08.2026, and on purpose: it is a linear sheet whose rows
-- the game focuses one at a time, so the ordinary reader following that focus reads it better
-- than a reader of its own ever did. That is true of a creature. On a mind flayer pod it is
-- not true at all, and the focus log of 15.08 says so in one line - the whole visit produced a
-- single block:
--
--     === Examine_c  [ContentControl ItemTooltip]
--     near :
--     full : (same - the text is not there, the budget is not what is stopping it)
--
-- One block means the focus never moved: d-pad down pressed six times left the cursor exactly
-- where the sheet had parked it. And the control it parked on says nothing - not "nothing at
-- the reader's budget", nothing at any budget. What the player heard, once, was `screenTitle`
-- falling back to the first string on the screen, which here is the hint strip along the
-- bottom: «Scrollen». After that there was nothing left to say and the world scanner had the
-- pass back.
--
-- So the item's substance is somewhere, and the fix is a different fix depending on where.
-- This probe asks exactly that and nothing else:
--
--   * every string the whole screen holds, at a budget grown until it stops finding more. If
--     the weight and the rarity are in here, the sheet is readable and the walk is what is
--     wrong.
--   * what `Pad.examineLines` hands the review cursor today, which is the same question asked
--     of the code that is actually shipped.
--   * the focused element and whether it says anything at all, to confirm the log above on a
--     second object rather than assume it.
--   * `UIData.ExamineItemData` and the record behind the focus. An item tooltip in this engine
--     is drawn from data, not built out of widgets, so if the screen scan comes back empty
--     this is where the sentence has to be built from.
--
-- Nothing here truncates silently, for the reason probe-focus gives at length: the walk
-- escalates until it stops finding text and says BUDGET NOT ENOUGH if it never does, strings
-- go down whole, and the log rolls into numbered parts rather than dropping its oldest lines.
--
-- It only looks. It opens no sheet and moves no cursor.
--
--     powershell -File tools\watch-arm.ps1 -Probe probe-examine -Global EX -Beat examine_beat.txt

local A, Pad = _G.A11y, _G.Pad
if A == nil or Pad == nil then
    Ext.Utils.Print("[examine] the layer is not up - push it first")
    return
end

local W = { ticks = 0, sig = nil, blocks = 0, part = 1 }

-- Stamped into the ARMED line and into every block. A reload that silently kept the module
-- already in memory is otherwise invisible from outside, and it cost a whole reproduction on
-- 15.08.2026: the log looked like the probe had answered a question the running code had
-- never been asked.
W.VERSION = "3 - provenance and tooltipLines"

local LOG   = "A11y/examine_log.txt"
local INDEX = "A11y/examine_part.txt"
local BEAT  = "A11y/examine_beat.txt"

W.PART_LINES  = 4000
W.EVERY       = 6           -- ticks between passes, the rate the reader itself polls at
W.SCAN0       = 400         -- where the escalating screen walk starts
W.SCAN_STEPS  = 7           -- 400 -> 1200 -> ... -> 291600 nodes
W.DEPTH       = 60

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end

local function str(v) return tostring(soft(function() return tostring(v) end)) end

--- Wall-clock seconds, from a base handed in at start: the extender offers a monotonic
--- counter and no calendar, and "412 s after arming" lines up with nothing a player says.
local function now()
    local t = soft(Ext.Utils.MicrosecTime) or 0
    if W.t0 == nil then W.t0 = t end
    return (W.base or 0) + math.floor((t - W.t0) / 1000000)
end

local function partName(n)
    return string.format("A11y/examine_log_%03d.txt", n)
end

local function put(line)
    W.lines[#W.lines + 1] = tostring(line)
end

--- Write the open part, sealing it under its number once it has grown past the write budget.
--- Bounds the write, which is the one real cost - `Ext.IO` cannot append - and never the
--- record.
local function save()
    soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
    if #W.lines >= W.PART_LINES then
        soft(Ext.IO.SaveFile, partName(W.part), table.concat(W.lines, "\n"))
        W.part = W.part + 1
        soft(Ext.IO.SaveFile, INDEX, tostring(W.part))
        W.lines = { "######## part " .. W.part .. " continues from examine_log_" ..
                    string.format("%03d", W.part - 1) .. ".txt" }
        soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
        Ext.Utils.Print("[examine] sealed part " .. (W.part - 1) .. ", continuing")
    end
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

--- Every string the screen holds, with the budget grown to fit rather than the answer cut to
--- fit the budget. Triples until two successive walks agree, which is the only honest test
--- there is: `visibleScan` reports what it found, never whether it stopped early.
local function fullScreen(node)
    local budget, prev = W.SCAN0, nil
    for _ = 1, W.SCAN_STEPS do
        local info = soft(Pad.visibleScan, node, budget, 400)
        local texts = (type(info) == "table" and info.texts) or {}
        local joined = table.concat(texts, "\n")
        if prev ~= nil and joined == prev then return texts, budget, false end
        prev = joined
        budget = budget * 3
    end
    local out = {}
    for line in (prev or ""):gmatch("[^\n]+") do out[#out + 1] = line end
    return out, budget, true
end

--- Every scalar a record carries, sorted, objects followed down and loca handles resolved.
--- Depth is bounded because a view model holds cycles, and where it stops it says so.
local MAX_REC_DEPTH = 5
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

--- The examine screen in front of the player, or nil.
local function examineWidget()
    for _, w in ipairs(soft(Pad.findWidgets) or {}) do
        if w.visible ~= false and w.node ~= nil and Pad.EXAMINE_WIDGETS[str(w.name)] then
            return w
        end
    end
    return nil
end

--- Which item the sheet is showing, so a second object writes a second block and standing
--- still writes none. The uuid rather than the name: two pods are two visits.
local function targetKey(w)
    local vm = soft(Pad.dataOf, w.node)
    if type(vm) ~= "table" then return "" end
    local ok = soft(function()
        return tostring(vm.CurrentPlayer.UIData.ExamineTarget.EntityUUID)
    end)
    return ok or ""
end

local function block(w, focused)
    put("")
    put("=== " .. now() .. "s  " .. str(w.name) .. "  target " .. targetKey(w) ..
        "   [probe v" .. W.VERSION .. "]")
    put("said : " .. str(Pad.lastSaid))

    -- 1. Is it on the screen at all?
    local texts, budget, saturated = fullScreen(w.node)
    put("")
    put("--- every string on the screen (" .. #texts .. ", settled at " .. budget ..
        " nodes) ---")
    for i, s in ipairs(texts) do put(string.format("  [%2d] %s", i, s)) end
    if saturated then
        put("!!!! : BUDGET NOT ENOUGH - the walk was still finding new text at " .. budget ..
            " nodes. Raise W.SCAN_STEPS; this block is INCOMPLETE.")
    end

    -- 1b. And where each of them comes from.
    --
    -- The chest sheet reads «ContentControl: Stich» and then «Stich», one after the other, so
    -- one node is handing over a ToString that was never split and another is handing over the
    -- clean text. Which node does which is the whole of that fix, and a list of bare strings
    -- cannot say. So the same walk again, carrying the class and the Name of whatever the
    -- string was taken from, and saying for each whether it came from `Text` or from the
    -- label half of `splitToString`.
    put("")
    put("--- where each string comes from ---")
    local n, seen = 0, {}
    local function rec(o, depth)
        if o == nil or depth > 40 or n >= 2400 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        local p = A.props(o)
        if p.IsVisible == false then return end
        n = n + 1
        local raw = str(soft(A.realType, o))
        local cls, label = A.splitToString(raw)
        if A.NO_TEXT[cls] then
            put(string.format("  d%-2d %-28s %-22s  <NO_TEXT - walk stops here>",
                              depth, cls, str(p.Name)))
            return
        end
        if type(p.Text) == "string" and p.Text ~= "" then
            put(string.format("  d%-2d %-28s %-22s  Text  = %s",
                              depth, cls, str(p.Name), p.Text))
        end
        if type(label) == "string" and label ~= "" then
            put(string.format("  d%-2d %-28s %-22s  label = %s   (raw ToString: %s)",
                              depth, cls, str(p.Name), label, raw))
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    soft(rec, w.node, 0)
    put("  (" .. n .. " nodes walked)")

    -- 2. What the shipped code hands the review cursor.
    local lines = soft(Pad.examineLines, w.node)
    put("")
    if type(lines) == "table" then
        put("--- Pad.examineLines (" .. #lines .. ") ---")
        for i, s in ipairs(lines) do put(string.format("  [%2d] %s", i, s)) end
    else
        put("--- Pad.examineLines: nothing (" .. type(lines) .. ") ---")
    end

    -- 2b. The same screen read the way a pinned tooltip is read.
    --
    -- This is the suspicion the block above is here to test. `tooltipLines` says in its own
    -- header that a tooltip hangs its body *inside* an `ls.LSNineSliceImage`, that the class
    -- is in `A.NO_TEXT` because everywhere else in the game it is a thirty-Image frame, and
    -- that a walk from the root therefore comes back with the button hints and none of the
    -- content. Four strings on an item sheet, all of them the hint strip, is that sentence
    -- word for word. So the walk that does not turn back at the frame - anchored on the
    -- `tooltipContent` presenters - is asked the same question here.
    local rows = {}
    local tip = soft(Pad.tooltipLines, w.node, rows)
    put("")
    if type(tip) == "table" then
        put("--- Pad.tooltipLines on the sheet (" .. #tip .. " sections, " .. #rows ..
            " rows) ---")
        for i, s in ipairs(tip) do put(string.format("  said[%2d] %s", i, s)) end
        for i, s in ipairs(rows) do put(string.format("  walk[%2d] %s", i, s)) end
    else
        put("--- Pad.tooltipLines: nothing (" .. type(tip) .. ") ---")
    end

    -- And whether the parts that walk names are there at all, so "the walk found nothing" is
    -- told apart from "there was nothing to find".
    local want = { "tooltipContent", "TTFrame", "ItemTooltip", "Panel", "ControllerHints" }
    local found = soft(Pad.namedNodes, w.node, want, 14, 8000, true)
    local marks = {}
    for _, n in ipairs(want) do
        marks[#marks + 1] = n .. "=" .. tostring(type(found) == "table" and found[n] ~= nil)
    end
    put("  named: " .. table.concat(marks, "  "))

    -- 3. The focused element, and whether it says anything at any budget.
    put("")
    if focused == nil then
        put("--- focus: the sheet holds none ---")
    else
        local p = A.props(focused)
        local cls, label = A.splitToString(A.realType(focused))
        put("--- focus: " .. cls .. " " .. str(p.Name) .. " ---")
        local near = soft(A.collectText, focused, 60, 8)
        local far  = soft(A.collectText, focused, 20000, W.DEPTH)
        put("  near : " .. table.concat(type(near) == "table" and near or {}, " | "))
        put("  far  : " .. table.concat(type(far) == "table" and far or {}, " | "))
        if type(label) == "string" and label ~= "" then put("  label: " .. label) end
        local rec = soft(Pad.dataBehind, focused)
        if type(rec) == "table" then
            put("  --- the record behind the focus ---")
            local seen = {}
            local keys = {}
            for k in pairs(rec) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            for _, k in ipairs(keys) do
                local v, t = rec[k], type(rec[k])
                if t == "boolean" or t == "number" or t == "string" then
                    put("    rec." .. k .. " = " .. str(v))
                elseif t == "userdata" then
                    for _, line in ipairs(scalars(v, k, {}, 0, seen)) do put("    rec." .. line) end
                end
            end
        end
    end

    -- 4. Where an item tooltip is drawn from, if it is drawn from data.
    local vm = soft(Pad.dataOf, w.node)
    if type(vm) == "table" then
        put("")
        put("--- UIData.Examine* on the screen's view model ---")
        local seen = {}
        for _, key in ipairs({ "ExamineItemData", "ExamineTarget", "ExamineWisdomTier",
                               "CurrentTooltipData", "ActiveState" }) do
            local v = soft(function() return vm.CurrentPlayer.UIData[key] end)
            local t = type(v)
            if t == "boolean" or t == "number" or t == "string" then
                put("  " .. key .. " = " .. str(v))
            elseif t == "userdata" then
                for _, line in ipairs(scalars(v, key, {}, 0, seen)) do put("  " .. line) end
            else
                put("  " .. key .. ": absent (" .. t .. ")")
            end
        end
    end
    return true
end

function W.tick()
    W.ticks = W.ticks + 1
    -- The heartbeat leads the early return: a sheet nobody has opened produces no blocks, and
    -- a watcher reading "no blocks" as "the probe died" would re-arm all session.
    if W.ticks % 30 == 0 then soft(Ext.IO.SaveFile, BEAT, tostring(now())) end
    if W.ticks % W.EVERY ~= 0 then return end

    local w = examineWidget()
    if w == nil then W.sig = nil return end

    local focused = soft(Pad.focusChain, w.node)
    -- Keyed on the item and on where the cursor sits, so opening a second sheet writes a
    -- second block and a d-pad press that actually moves the focus writes another. Standing
    -- still writes nothing at all - which, on the screen this was built for, is the finding.
    local sig = str(w.name) .. "|" .. targetKey(w) .. "|" .. str(focused)
    if sig == W.sig then return end
    W.sig = sig

    if soft(block, w, focused) then
        W.blocks = W.blocks + 1
        save()
    end
end

function W.start(base)
    W.stop()
    W.base = tonumber(base) or 0
    W.t0, W.sig = nil, nil
    W.part = loadPart()
    W.lines = loadLines()
    W.ticks, W.blocks = 0, 0
    put("")
    put("######## ARMED at part " .. W.part .. " (" .. #W.lines ..
        " lines carried over) - probe v" .. W.VERSION)
    save()
    W.id = Ext.Events.Tick:Subscribe(W.tick)
    _G.A11Y_EXAMINE = W.id
    Ext.Utils.Print("[examine] watching, part " .. W.part .. ", log has " .. #W.lines .. " lines")
    return true
end

function W.stop()
    local id = W.id or _G.A11Y_EXAMINE
    if id ~= nil then soft(function() Ext.Events.Tick:Unsubscribe(id) end) end
    W.id, _G.A11Y_EXAMINE = nil, nil
    return true
end

--- How much has been caught, for a caller outside that cannot read the file cheaply.
function W.status()
    Ext.Utils.Print("[examine] armed=" .. tostring(W.id ~= nil) .. " blocks=" ..
                    tostring(W.blocks) .. " part=" .. tostring(W.part) .. " lines=" ..
                    tostring(W.lines and #W.lines or 0))
    return W.blocks
end

Ext.Utils.Print("[examine] ready: EX.start(epoch) / EX.status() / EX.stop()")
return W
