-- Everything about a text field, measured: what it holds, what it will tell us, and what
-- it shouts when somebody types into it.
--
-- The naming page of character creation is silent, and so is every other place the game asks
-- to be typed into. Reading one is not the same problem as reading a row: a row is a value
-- that changes when the cursor moves, a field is a value that changes *under a still cursor*,
-- one character at a time, and the player needs to hear each one as it lands. Nothing in the
-- layer does that yet, and three questions have to be settled before anything can:
--
--   1. **What does an LSTextBox actually expose?** `Text`, `MaxLength`, `Mask` and `IsEnabled`
--      are certain - Larian's own XAML binds them - but a caret is the difference between
--      "read me the name" and "let me fix the third letter", and `CaretIndex`,
--      `SelectionStart` and `SelectionLength` are CLR properties in WPF rather than
--      dependency properties. Whether this binding hands them over is not guessable. So the
--      probe writes `TypeInfo()` out whole: every property with its type and whether it is
--      read-only, every dependency property, every routed event. That list is the answer to
--      this question and to the next one at the same time.
--
--   2. **Do Noesis element events fire?** `NoesisUIElement:Subscribe(name, fn)` is in the IDE
--      helpers and KnowEasier's Noesis debugger uses it, and the layer has never once called
--      it - `docs/known-issues.md` calls it the untried lever. `TextInput` carries
--      `NoesisTextCompositionEventArgs.Ch`, a codepoint: the typed character itself, after
--      the keyboard layout has had its say, which is the one form of this that works on a
--      German keyboard. If it fires, the echo is exact and costs nothing per frame. If it
--      does not, the echo has to be a poll and a diff. Both are implemented here and logged
--      side by side, with timestamps, so the answer is a comparison rather than an opinion.
--
--   3. **Does a node handle survive to the next tick?** `a11y-pad.lua` says it does not
--      (§9 rule 1) and every reader in the layer is built on that. If it is true, a
--      subscription made on a handle this frame may be pointing at nothing the next, and
--      question 2 answers itself in the worst way. So the probe keeps its handle deliberately
--      and reads through it every tick beside a freshly-found one, and says which frame the
--      old one stopped answering on. That is a rule the whole layer rests on and it has never
--      been measured; whichever way it falls, the number is worth having.
--
-- It also writes down what the naming page is *made of* - the header, the box, the error, and
-- every button in the hint strip with the input event it is bound to - because that is the
-- screen the reader has to speak and none of it is in the layer yet.
--
--     powershell -File tools\watch-arm.ps1 -Probe probe-input -Global IN -Beat input_beat.txt
--
-- or by hand:
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-input", "IN")
--     Mods.BG3Access.IN.start(1786400000)   -- epoch seconds, for wall-clock log lines
--     Mods.BG3Access.IN.stop()
--
-- **What to do while it is armed.** Go into character creation, reach the naming page, and
-- then, slowly and with a pause between each: press A to enter the box; type three or four
-- letters; press Backspace once; press Left twice; type one more letter; press Home, then
-- End; press Escape or B to leave the box. Pauses matter more than speed - every step writes
-- a block, and the gaps are what make the log readable afterwards. Then, if there is time,
-- do the same in the save-name dialog (Escape, Save, name a save) and in the mod browser's
-- search box, which are the other two shapes of the same control.
--
-- ## Nothing here truncates silently
--
-- Same rule as probe-focus, for the same reason: the log rolls into numbered parts, strings
-- go down whole, and where a walk stops it says so in the block rather than handing back a
-- short answer that reads exactly like a complete one.

local A, Pad = _G.A11y, _G.Pad
if A == nil or Pad == nil then
    Ext.Utils.Print("[input] the layer is not up - push it first")
    return
end

local W = { ticks = 0, lines = nil, part = 1, blocks = 0, fields = {}, seenTypes = {},
            subs = {}, pending = {}, model = nil, held = nil }

local LOG   = "A11y/input_log.txt"
local INDEX = "A11y/input_part.txt"
local BEAT  = "A11y/input_beat.txt"

W.PART_LINES = 4000

-- How often the tree is searched for fields. Two a second: a field appears when a page does,
-- and a page does not appear between two frames.
W.SCAN_EVERY = 30
-- How often a known field is read while it holds the focus. Every other frame - typing is the
-- one thing in this game that happens faster than the reader's 5 Hz, and the whole question
-- here is how much of it a poll can see.
W.POLL_EVERY = 2
-- The walk that looks for fields. Generous, and it reports when it runs out rather than
-- coming back quiet: a field that is one node past the budget looks exactly like no field.
W.SCAN_NODES = 4000
W.SCAN_DEPTH = 30

-- The events worth asking for, in the order they matter. Only ever used as a filter against
-- what the control says it has; where the control says nothing, this list is subscribed
-- blind and the block says so.
local WANTED = {
    "TextInput", "PreviewTextInput", "TextChanged", "SelectionChanged",
    "KeyDown", "PreviewKeyDown", "KeyUp",
    "GotFocus", "LostFocus", "GotKeyboardFocus", "LostKeyboardFocus",
    "Loaded", "Unloaded",
}

-- Property names read off a field every poll. Asked for by name only after the property dump
-- has proved they exist - a guessed `GetProperty` throws and costs 150x (§E5) - so this is a
-- candidate list, filtered per control on first sight.
local WATCH_PROPS = {
    "Text", "CaretIndex", "SelectionStart", "SelectionLength", "SelectedText",
    "IsFocused", "IsKeyboardFocused", "IsEnabled", "IsReadOnly",
}

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end

local function str(v) return tostring(soft(function() return tostring(v) end)) end

local function now()
    local t = soft(Ext.Utils.MicrosecTime) or 0
    if W.t0 == nil then W.t0 = t end
    return (W.base or 0) + math.floor((t - W.t0) / 1000000)
end

--- Milliseconds since arming, for lining an event up against the poll that saw the same
--- change. Seconds are too coarse for that comparison and it is the point of the exercise.
local function ms()
    local t = soft(Ext.Utils.MicrosecTime) or 0
    if W.t0 == nil then W.t0 = t end
    return math.floor((t - W.t0) / 1000)
end

local function partName(n)
    return string.format("A11y/input_log_%03d.txt", n)
end

local function save()
    soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
    if #W.lines >= W.PART_LINES then
        soft(Ext.IO.SaveFile, partName(W.part), table.concat(W.lines, "\n"))
        W.part = W.part + 1
        soft(Ext.IO.SaveFile, INDEX, tostring(W.part))
        W.lines = { "######## part " .. W.part .. " continues from input_log_" ..
                    string.format("%03d", W.part - 1) .. ".txt" }
        soft(Ext.IO.SaveFile, LOG, table.concat(W.lines, "\n"))
        Ext.Utils.Print("[input] sealed part " .. (W.part - 1) .. ", continuing")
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

--- A string as a log line: whole, with the invisible parts made visible.
---
--- A field's content is exactly where the difference between "" and nil and " " decides what
--- the reader should say, and all three print as nothing at all.
local function q(v)
    if v == nil then return "<nil>" end
    if type(v) ~= "string" then return str(v) end
    return "\"" .. v .. "\" (" .. #v .. " bytes)"
end

local function classOf(o)
    return (select(1, A.splitToString(A.realType(o))))
end

local function isField(cls)
    return cls:find("TextBox", 1, true) ~= nil or cls:find("PasswordBox", 1, true) ~= nil
end

-- What the control says about itself ------------------------------------------------
--
-- Written once per class, not once per control: two save dialogs are the same LSTextBox and
-- the type dump is several hundred lines.

local function dumpType(o, cls)
    if W.seenTypes[cls] then return end
    W.seenTypes[cls] = true

    put("")
    put("~~~~ type " .. cls .. " ~~~~")

    local ti = soft(function() return o:TypeInfo() end)
    if ti == nil then
        put("  TypeInfo() answered nothing. Every property below is guessed, and the")
        put("  candidate list is the only thing keeping GetProperty off its throwing path.")
        return
    end

    -- The inheritance chain, because "does a TextBox have this" is often really "does a
    -- Control have this", and the answer decides whether one reader serves every field.
    local base, guard = soft(function() return ti.Base end), 0
    local chain = {}
    while base ~= nil and guard < 20 do
        guard = guard + 1
        chain[#chain + 1] = str(soft(function() return base.Name end))
        base = soft(function() return base.Base end)
    end
    if #chain > 0 then put("  base : " .. table.concat(chain, " <- ")) end

    local function dumpList(label, list)
        if type(list) ~= "table" then
            put("  " .. label .. ": <not a list>")
            return
        end
        local names = {}
        for _, item in pairs(list) do
            local n = str(soft(function() return item.Name end))
            local ct = soft(function() return tostring(item.ContentType.Name) end)
            local ro = soft(function() return item.IsReadOnly end)
            local line = n
            if ct ~= nil then line = line .. " : " .. ct end
            if ro == true then line = line .. "  (read-only)" end
            names[#names + 1] = line
        end
        table.sort(names)
        put("  " .. label .. " (" .. #names .. "):")
        for _, n in ipairs(names) do put("    " .. n) end
    end

    dumpList("properties", soft(function() return ti.Properties end))
    dumpList("dependency properties", soft(function() return ti.DependencyProperties end))

    local routed = soft(function() return ti.RoutedEvents end)
    if type(routed) ~= "table" then
        put("  routed events: <not a list> - WANTED will be subscribed blind")
    else
        local names = {}
        for _, ev in pairs(routed) do names[#names + 1] = str(soft(function() return ev.Name end)) end
        table.sort(names)
        put("  routed events (" .. #names .. "):")
        for _, n in ipairs(names) do put("    " .. n) end
    end
end

--- Which of the routed events this control actually declares, as a set.
local function routedSet(o)
    local ti = soft(function() return o:TypeInfo() end)
    local routed = ti ~= nil and soft(function() return ti.RoutedEvents end) or nil
    if type(routed) ~= "table" then return nil end
    local set = {}
    for _, ev in pairs(routed) do
        local n = soft(function() return tostring(ev.Name) end)
        if n ~= nil then set[n] = true end
    end
    return set
end

-- What an event brought with it -----------------------------------------------------
--
-- The argument type differs per event and none of them are documented here, so nothing is
-- asked for by name that `GetAllProperties` has not already handed over - except the four
-- that the IDE helpers name outright, which are the four that carry the answer.

local ARG_FIELDS = { "Ch", "Key", "Handled", "Text" }

local function argLine(ev)
    if ev == nil then return "<no args>" end
    local parts = {}
    local all = soft(function() return ev:GetAllProperties() end)
    if type(all) == "table" then
        local keys = {}
        for k in pairs(all) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local v = all[k]
            local t = type(v)
            if t == "boolean" or t == "number" or t == "string" then
                parts[#parts + 1] = k .. "=" .. q(v)
            else
                parts[#parts + 1] = k .. "=<" .. t .. ">"
            end
        end
    end
    for _, k in ipairs(ARG_FIELDS) do
        local v = soft(function() return ev[k] end)
        if v ~= nil then
            parts[#parts + 1] = "." .. k .. "=" .. q(v)
            -- A codepoint is the whole reason TextInput is worth having. Written as the
            -- character too, because "Ch=228" and "Ch=ä" are the same fact and only one of
            -- them can be checked against what the tester pressed.
            if k == "Ch" and type(v) == "number" and v > 31 then
                local chr = soft(function() return utf8.char(v) end)
                if chr ~= nil then parts[#parts + 1] = ".Ch as text=" .. q(chr) end
            end
        end
    end
    if #parts == 0 then return "<nothing readable>" end
    return table.concat(parts, "  ")
end

--- Queued rather than written: an event handler runs inside the engine's dispatch and the
--- log write is an `Ext.IO` call. The tick empties this.
local function note(line)
    W.pending[#W.pending + 1] = line
end

-- Finding the fields ----------------------------------------------------------------

--- Every text field on screen, visible or not, with the path that reaches it.
---
--- Not stopped at the first one: the sign-up form has five and the naming page has one, and
--- "which of them is the focused one" is a question this log has to be able to answer later.
local function scanFields()
    local found, budget, hit = {}, { n = W.SCAN_NODES }, false
    local ws = soft(Pad.findWidgets) or {}
    for _, w in ipairs(ws) do
        if w.visible ~= false and w.node ~= nil then
            local trail = {}
            local function rec(o, depth)
                if o == nil or depth > W.SCAN_DEPTH then return end
                if budget.n <= 0 then hit = true return end
                budget.n = budget.n - 1
                local cls = classOf(o)
                local p = A.props(o)
                trail[#trail + 1] = cls .. (p.Name ~= nil and ("#" .. str(p.Name)) or "")
                if isField(cls) then
                    found[#found + 1] = { node = o, cls = cls, name = str(p.Name),
                                          widget = str(w.name), props = p,
                                          path = table.concat(trail, " > "), depth = depth }
                end
                local ch, cn = A.kids(o)
                for i = 1, cn do rec(ch[i], depth + 1) end
                trail[#trail] = nil
            end
            rec(w.node, 0)
        end
    end
    return found, hit
end

--- The key a field is remembered under. Its own name is not enough - `characterName` is on
--- the naming page and on the appearance list's rename row and they are different controls -
--- and the node identity is not usable, because the same element stringifies differently
--- through the visual and the logical tree (§E5 rule 4).
local function fieldKey(f)
    return f.widget .. "/" .. f.name .. "/" .. f.cls
end

-- Subscribing -----------------------------------------------------------------------

local function subscribe(f, rec)
    local declared = routedSet(f.node)
    local ok, missing, failed = {}, {}, {}
    for _, name in ipairs(WANTED) do
        if declared ~= nil and not declared[name] then
            missing[#missing + 1] = name
        else
            local handle = soft(function()
                return f.node:Subscribe(name, function(ev)
                    -- Read here and not later: the argument does not outlive the call, and a
                    -- deferred read of it is a read of nothing.
                    note(string.format("  ! %8dms  %-20s %s", ms(), name, argLine(ev)))
                end)
            end)
            if handle == nil then
                failed[#failed + 1] = name
            else
                ok[#ok + 1] = name
                rec.handles[#rec.handles + 1] = { name = name, handle = handle }
            end
        end
    end
    put("  subscribed  : " .. (#ok > 0 and table.concat(ok, ", ") or "NOTHING"))
    if #missing > 0 then
        put("  not declared: " .. table.concat(missing, ", "))
    end
    if #failed > 0 then
        put("  REFUSED     : " .. table.concat(failed, ", ") ..
            "   (Subscribe answered nil - the name is wrong or the lever is not there)")
    end
    if declared == nil then
        put("  (the control declared no routed events, so every name above was tried blind)")
    end
end

local function unsubscribeAll()
    for _, rec in pairs(W.fields) do
        for _, h in ipairs(rec.handles or {}) do
            soft(function() rec.node:Unsubscribe(h.handle) end)
        end
        rec.handles = {}
    end
end

-- Which of the watched properties this control will actually answer for, decided once from
-- the property dump so that no poll ever takes the throwing path.
local function readable(f)
    local names = {}
    local all = f.props
    for _, k in ipairs(WATCH_PROPS) do
        if all[k] ~= nil then names[#names + 1] = k end
    end
    -- `GetAllProperties` skips a property whose type the binding cannot fetch, and that is
    -- not the same as the property being absent. The ones that decide whether editing is
    -- possible at all are worth one guarded ask each, once, with the result written down.
    local extra = {}
    for _, k in ipairs(WATCH_PROPS) do
        if all[k] == nil then
            local v = soft(function() return f.node:GetProperty(k) end)
            if v ~= nil then
                names[#names + 1] = k
                extra[#extra + 1] = k .. " = " .. q(v)
            end
        end
    end
    return names, extra
end

local function snapshot(node, names)
    local out = {}
    local all = soft(function() return node:GetAllProperties() end)
    if type(all) ~= "table" then all = {} end
    for _, k in ipairs(names) do
        local v = all[k]
        if v == nil then v = soft(function() return node:GetProperty(k) end) end
        out[k] = v
    end
    return out
end

local function snapLine(snap, names)
    local parts = {}
    for _, k in ipairs(names) do
        parts[#parts + 1] = k .. "=" .. q(snap[k])
    end
    return table.concat(parts, "  ")
end

-- The census block ------------------------------------------------------------------

local function census(f)
    put("")
    put("==== " .. now() .. "s  FIELD  " .. f.widget .. " / " .. f.name .. "  [" .. f.cls .. "]")
    put("  path : " .. f.path)

    local keys = {}
    for k in pairs(f.props) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = f.props[k]
        local t = type(v)
        if t == "boolean" or t == "number" then
            put("  p." .. k .. " = " .. str(v))
        elseif t == "string" then
            local loc = soft(function() return Pad.loca(v) end)
            if type(loc) == "string" and loc ~= v and loc ~= "" then
                put("  p." .. k .. " = " .. q(v) .. "  -> " .. loc)
            else
                put("  p." .. k .. " = " .. q(v))
            end
        else
            put("  p." .. k .. " = <" .. t .. ">")
        end
    end

    dumpType(f.node, f.cls)
end

-- What the page around the field is made of ------------------------------------------
--
-- Read once per widget rather than per field: it is the screen, not the control. Every
-- visible button that the game has bound an input event to, with the words beside it - which
-- is the whole of "what can I do here", in the game's own language, with nothing hardcoded.

local function pageBlock(w)
    put("")
    put("---- " .. now() .. "s  page " .. str(w.name) .. " ----")

    local seen, budget = {}, { n = 3000 }
    local function rec(o, depth)
        if o == nil or depth > 24 or budget.n <= 0 then return end
        budget.n = budget.n - 1
        local p = A.props(o)
        if p.IsVisible == false then return end
        if p.BoundEvent ~= nil then
            local text = soft(A.collectText, o, 40, 6)
            local caption = (type(text) == "table" and text[1]) or nil
            local key = str(p.BoundEvent) .. "|" .. str(caption)
            if not seen[key] then
                seen[key] = true
                put("  bound " .. str(p.BoundEvent) ..
                    "  enabled=" .. str(p.IsEnabled) ..
                    "  name=" .. str(p.Name) ..
                    "  says=" .. q(caption))
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(w.node, 0)
    if budget.n <= 0 then
        put("  !!!! the button walk ran out at 3000 nodes; this list is INCOMPLETE")
    end

    -- The screen's own model. On character creation this is where the step lives, and the
    -- step is the only language-free way to know the naming page is up at all: the widget
    -- does not change name when the page under it does.
    local vm = soft(Pad.dataOf, w.node)
    if type(vm) == "table" then
        for _, k in ipairs({ "CharacterCreationStep", "CharacterName", "CanEditName",
                             "IsCharacterCompleteExceptName", "SavegameNameInput",
                             "SaveNameMaxSize", "InputTextProperty", "SearchText" }) do
            if vm[k] ~= nil then put("  vm." .. k .. " = " .. q(vm[k])) end
        end
        local val = vm.Validity
        if type(val) == "userdata" then
            local vp = soft(function() return val:GetAllProperties() end)
            if type(vp) == "table" and vp.Name ~= nil then
                put("  vm.Validity.Name = " .. q(vp.Name))
            end
        end
    end
end

-- The tick ---------------------------------------------------------------------------

local function flushPending()
    if #W.pending == 0 then return false end
    for i = 1, #W.pending do put(W.pending[i]) end
    W.pending = {}
    return true
end

--- Read the field again through the handle taken when it was first seen, and say when that
--- stops working. This is the whole of the handle-lifetime measurement, and it is the reason
--- the handle is kept at all - everything else in this file re-finds its node.
local function checkHeld(rec)
    if rec.heldDead then return end
    local v = soft(function() return rec.node:GetProperty("Text") end)
    if v == nil then
        local also = soft(function() return rec.node:GetAllProperties() end)
        if type(also) ~= "table" or next(also) == nil then
            rec.heldDead = true
            put(string.format("  HANDLE went stale after %d ticks (%dms) - §9 rule 1 holds " ..
                              "for this control", W.ticks - rec.bornTick, ms() - rec.bornMs))
        end
    end
end

function W.tick()
    W.ticks = W.ticks + 1
    if W.ticks % 30 == 0 then soft(Ext.IO.SaveFile, BEAT, tostring(now())) end

    local dirty = flushPending()

    local doScan = (W.ticks % W.SCAN_EVERY == 0)
    local doPoll = (W.ticks % W.POLL_EVERY == 0)

    if doScan then
        local found, hit = scanFields()
        if hit and not W.saidBudget then
            W.saidBudget = true
            put("!!!! the field scan ran out at " .. W.SCAN_NODES ..
                " nodes; fields past that point are INVISIBLE to this probe. Raise SCAN_NODES.")
            dirty = true
        end

        -- A page the probe has not written down yet. Keyed by the widget rather than the
        -- field, because the page is what the reader has to speak and the field is one line
        -- of it.
        local pages = {}
        for _, f in ipairs(found) do pages[f.widget] = true end
        for _, w in ipairs(soft(Pad.findWidgets) or {}) do
            if w.visible ~= false and pages[str(w.name)] and W.pages ~= nil
               and not W.pages[str(w.name)] then
                W.pages[str(w.name)] = true
                soft(pageBlock, w)
                dirty = true
            end
        end

        local live = {}
        for _, f in ipairs(found) do
            local key = fieldKey(f)
            live[key] = true
            local rec = W.fields[key]
            if rec == nil then
                census(f)
                local names, extra = readable(f)
                if #extra > 0 then
                    put("  properties GetAllProperties left out but GetProperty answered:")
                    for _, e in ipairs(extra) do put("    " .. e) end
                end
                put("  polling     : " .. (#names > 0 and table.concat(names, ", ") or "NOTHING"))
                rec = { node = f.node, key = key, names = names, handles = {},
                        bornTick = W.ticks, bornMs = ms(), snap = nil }
                subscribe(f, rec)
                rec.snap = snapshot(f.node, names)
                put("  start       : " .. snapLine(rec.snap, names))
                W.fields[key] = rec
                W.blocks = W.blocks + 1
                dirty = true
            else
                -- Re-found. The fresh handle is what the poll uses from here on; the first
                -- one is kept only to answer question 3.
                rec.fresh = f.node
            end
        end

        for key, rec in pairs(W.fields) do
            if not live[key] then
                put("")
                put("==== " .. now() .. "s  GONE  " .. key)
                for _, h in ipairs(rec.handles or {}) do
                    soft(function() rec.node:Unsubscribe(h.handle) end)
                end
                W.fields[key] = nil
                dirty = true
            end
        end
    end

    if doPoll then
        for key, rec in pairs(W.fields) do
            local node = rec.fresh or rec.node
            local snap = snapshot(node, rec.names)
            local changed = nil
            for _, k in ipairs(rec.names) do
                if snap[k] ~= (rec.snap or {})[k] then
                    changed = changed or {}
                    changed[#changed + 1] = k .. ": " .. q((rec.snap or {})[k]) ..
                                            " -> " .. q(snap[k])
                end
            end
            if changed ~= nil then
                put(string.format("  . %8dms  poll %s", ms(), key))
                for _, c in ipairs(changed) do put("      " .. c) end
                rec.snap = snap
                dirty = true
            end
            checkHeld(rec)
        end
    end

    if dirty then save() end
end

function W.start(base)
    W.stop()
    W.base = tonumber(base) or 0
    W.t0 = nil
    W.part = loadPart()
    W.lines = loadLines()
    W.ticks, W.blocks = 0, 0
    W.fields, W.seenTypes, W.pending, W.pages = {}, {}, {}, {}
    W.saidBudget = nil
    put("")
    put("######## ARMED at part " .. W.part .. " (" .. #W.lines .. " lines carried over)")
    put("######## lines starting '  !' are element events; '  .' are polls; ms is since arming")
    save()
    W.id = Ext.Events.Tick:Subscribe(W.tick)
    _G.A11Y_INPUT = W.id
    Ext.Utils.Print("[input] watching, part " .. W.part .. ", log has " .. #W.lines .. " lines")
    return true
end

function W.stop()
    unsubscribeAll()
    local id = W.id or _G.A11Y_INPUT
    if id ~= nil then soft(function() Ext.Events.Tick:Unsubscribe(id) end) end
    W.id, _G.A11Y_INPUT = nil, nil
    return true
end

function W.status()
    local n = 0
    for _ in pairs(W.fields) do n = n + 1 end
    Ext.Utils.Print("[input] armed=" .. tostring(W.id ~= nil) .. " fields=" .. n ..
                    " blocks=" .. tostring(W.blocks) .. " part=" .. tostring(W.part) ..
                    " lines=" .. tostring(W.lines and #W.lines or 0))
    return W.blocks
end

--- Everything about whatever holds the focus right now, on demand.
---
--- For the case the scan cannot cover: a field that only exists while a modal is up, asked
--- about from the console at the moment it is on screen.
function W.here()
    local ws = soft(Pad.findWidgets) or {}
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false then
            local f = soft(Pad.widgetFocus, w.node)
            if f ~= nil then
                local cls = classOf(f)
                local p = A.props(f)
                put("")
                put("==== " .. now() .. "s  FOCUS IS  " .. str(w.name) .. " / " ..
                    str(p.Name) .. "  [" .. cls .. "]")
                census({ node = f, cls = cls, name = str(p.Name), widget = str(w.name),
                         props = p, path = "<asked for by hand>" })
                soft(pageBlock, w)
                save()
                Ext.Utils.Print("[input] wrote the focused element: " .. cls .. " " .. str(p.Name))
                return true
            end
        end
    end
    Ext.Utils.Print("[input] nothing holds the focus")
    return false
end

Ext.Utils.Print("[input] ready: IN.start(epoch) / IN.here() / IN.status() / IN.stop()")
return W
