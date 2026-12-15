-- What does the game expose while a spell takes several targets, spends a hit-point pool
-- (Sleep) or asks for a second step (Revivify: the corpse, then the place)?
--
-- A watcher: once started it needs no further console lines. The player readies the spell and
-- picks targets as usual; every change of the game's targeting state is appended to
-- Script Extender/A11y/probe-multi.txt, with the interface texts that appeared with it.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-multi", "PM")
--     Mods.BG3Access.PM.start()
--     Mods.BG3Access.PM.stop()
--     Mods.BG3Access.PM.inputs()      -- what Ext.Input offers, once

local P = {}
local FILE = "A11y/probe-multi.txt"
local EVERY = 0.2

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end
local function str(v) return soft(function() return tostring(v) end) or "?" end
local function prop(o, n) if not o then return nil end return soft(function() return o:GetProperty(n) end) end
local function list(o, n)
    local c, res = prop(o, n), {}
    for i = 1, (soft(function() return #c end) or 0) do res[i] = soft(function() return c[i] end) end
    return res
end
local function text(v)
    local s = str(v)
    if s:find("^h%x+g") then
        local t = soft(function() return Ext.Loca.GetTranslatedString(s) end)
        if t and t ~= "" then return t end
    end
    return s
end
local function out(line)
    Ext.Utils.Print("[probe-multi] " .. line)
    local old = soft(Ext.IO.LoadFile, FILE) or ""
    Ext.IO.SaveFile(FILE, old .. line .. "\n")
end
local function dump(v, limit)
    if v == nil then return "nil" end
    local s = soft(function() return Ext.DumpExport(v) end) or str(v)
    s = s:gsub("%s+", " ")
    limit = limit or 1200
    if #s > limit then s = s:sub(1, limit) .. " ...(" .. #s .. ")" end
    return s
end
local function kids(el)
    local res = {}
    for i = 1, (soft(function() return el.VisualChildrenCount end) or 0) do
        res[#res + 1] = soft(function() return el:VisualChild(i) end)
    end
    return res
end
local function hotbarDc()
    local queue, head = { soft(Ext.UI.GetRoot) }, 1
    while head <= #queue and head < 400 do
        local el = queue[head]; head = head + 1
        if el then
            if str(prop(el, "Name")) == "HotBar" then return prop(el, "DataContext") end
            for _, c in ipairs(kids(el)) do queue[#queue + 1] = c end
        end
    end
end
local function props(o, limit)
    local all = soft(function() return o:GetAllProperties() end)
    if type(all) ~= "table" then return "?" end
    local parts = {}
    for k, v in pairs(all) do parts[#parts + 1] = str(k) .. "=" .. str(v):sub(1, 60) end
    table.sort(parts)
    local s = table.concat(parts, "; ")
    limit = limit or 3000
    return #s > limit and s:sub(1, limit) .. " ..." or s
end
local function nameOf(e)
    return soft(function() return Ext.Loca.GetTranslatedString(e.DisplayName.NameKey.Handle.Handle) end)
        or soft(function() return _G.Nav.nameOf(e) end) or str(e)
end
-- The selected character, as the combat host finds it (the first ClientControl entity was
-- another party member, and no cast was ever seen, 2026-12-15).
local function me()
    local uuid = prop(prop(prop(hotbarDc(), "CurrentPlayer"), "SelectedCharacter"), "EntityUUID")
    return uuid and soft(Ext.Entity.Get, tostring(uuid))
end
-- A view model's properties, and one level into those that are view models themselves.
local function deep(o)
    local all = soft(function() return o:GetAllProperties() end)
    if type(all) ~= "table" then
        -- A collection of view models.
        local n = soft(function() return #o end)
        if not n or n == 0 or type(o) == "string" then return str(o) end
        local items = {}
        for i = 1, math.min(n, 8) do items[#items + 1] = "{" .. props(soft(function() return o[i] end), 600) .. "}" end
        return "[" .. n .. ": " .. table.concat(items, ", ") .. "]"
    end
    local parts = {}
    for k in pairs(all) do
        local v = prop(o, k)
        local inner = soft(function() return v:GetAllProperties() end)
        if type(inner) == "table" then
            local sub = {}
            for k2 in pairs(inner) do sub[#sub + 1] = str(k2) .. "=" .. text(prop(v, k2)):sub(1, 60) end
            table.sort(sub)
            parts[#parts + 1] = str(k) .. "={" .. table.concat(sub, "; ") .. "}"
        else
            local n = soft(function() return #v end)
            local items = {}
            if type(v) ~= "string" and n and n > 0 then
                for i = 1, math.min(n, 8) do
                    local item = soft(function() return v[i] end)
                    local ip = soft(function() return item:GetAllProperties() end)
                    local sub = {}
                    if type(ip) == "table" then for k2 in pairs(ip) do sub[#sub + 1] = str(k2) .. "=" .. text(prop(item, k2)):sub(1, 60) end end
                    table.sort(sub)
                    items[#items + 1] = "{" .. table.concat(sub, "; ") .. "}"
                end
                parts[#parts + 1] = str(k) .. "=[" .. n .. ": " .. table.concat(items, ", ") .. "]"
            else parts[#parts + 1] = str(k) .. "=" .. text(v):sub(1, 60) end
        end
    end
    table.sort(parts)
    return table.concat(parts, "; ")
end

-- Every text on the interface, to find where the game shows "2/3" or the hit points left.
local function texts()
    local found, queue, head = {}, { soft(Ext.UI.GetRoot) }, 1
    while head <= #queue and head < 9000 do
        local el = queue[head]; head = head + 1
        if el then
            local t = prop(el, "Text")
            if type(t) == "string" and t ~= "" and #t < 120 then
                local parent = soft(function() return el.VisualParent end)
                found[t .. " <" .. str(prop(el, "Name")) .. " in " .. str(prop(parent, "Name")) .. ">"] = true
            end
            for _, c in ipairs(kids(el)) do queue[#queue + 1] = c end
        end
    end
    return found, head
end

local STATS = { "AmountOfTargets", "MaximumTotalTargetHP", "MaximumTargetHP", "SpellType", "TargetRadius", "AreaRadius",
    "SpellFlags", "TargetConditions", "ThrowableTargetConditions", "ProjectileCount", "TeleportSelf", "TeleportSurface",
    "Requirements", "SpellProperties" }
local function stats(id)
    local s = soft(function() return Ext.Stats.Get(id) end)
    if not s then return "no stats for " .. str(id) end
    local parts = {}
    for _, n in ipairs(STATS) do
        local v = soft(function() return s[n] end)
        if v ~= nil then parts[#parts + 1] = n .. "=" .. dump(v, 200) end
    end
    return table.concat(parts, "; ")
end

local function castState()
    local e = me()
    local cast = e and soft(function() return e.SpellCastIsCasting.Cast end)
    if not cast then return "no cast", nil end
    local t = soft(function() return cast.ClientSpellCastTargeting end)
    local s = soft(function() return cast.ClientSpellCastState end)
    local parts = {}
    if t then
        local targets = soft(function() return t.Targets end)
        local n = soft(function() return #targets end) or -1
        local names = {}
        for i = 1, math.max(n, 0) do
            local target = targets[i]
            local entity = soft(function() return target.Target end)
            names[#names + 1] = (entity and nameOf(entity) or "-") .. " " .. dump(target, 300)
        end
        parts[#parts + 1] = "targeting: state=" .. str(soft(function() return t.SpellTargetingState end)) ..
            " index=" .. str(soft(function() return t.CurrentTargetIndex end)) .. " targets=" .. n ..
            " [" .. table.concat(names, " | ") .. "]"
        local hover = soft(function() return t.Target.Target end)
        parts[#parts + 1] = "hover target=" .. (hover and nameOf(hover) or "-") .. " " .. dump(soft(function() return t.Target end), 300)
    else parts[#parts + 1] = "targeting: none" end
    if s then
        parts[#parts + 1] = "cast state: phase=" .. str(soft(function() return s.CastPhase end)) ..
            " targets=" .. str(soft(function() return #s.Targets end)) .. " spell=" .. dump(soft(function() return s.Spell end), 200)
    end
    parts[#parts + 1] = "path entries=" .. str(soft(function() return #cast.ClientSpellPreviewProjectilePath.Entries end)) ..
        " preview index=" .. str(soft(function() return cast.ClientSpellPreviewTargeting.CurrentIndex end)) ..
        " highlights=" .. dump(soft(function() return cast.ClientSpellPreviewHighlights end), 300)
    return table.concat(parts, "\n  "), cast
end

local function uiState()
    local dc = hotbarDc()
    local ui = prop(prop(dc, "CurrentPlayer"), "UIData")
    local slot = prop(ui, "ActiveSlot")
    local content = prop(slot, "Content")
    local task = prop(ui, "ActiveTask")
    local info = {}
    for _, t in ipairs(list(task, "Info")) do info[#info + 1] = str(prop(t, "Text")) .. " => " .. text(prop(t, "Text")) .. " / " .. text(prop(t, "Value")) end
    local id = content and str(prop(content, "PrototypeID")) or nil
    return {
        id = id, ui = ui, task = task, content = content, dc = dc,
        line = "slot=" .. (content and text(prop(content, "Name")) or "nil") .. " id=" .. str(id) ..
            " maxTargets=" .. str(prop(content, "MaxTargets")) .. " targeting=" .. str(prop(content, "TargetingType")) ..
            " activeState=" .. str(prop(ui, "ActiveState")) ..
            "\n  task: preview=" .. str(prop(task, "PreviewType")) .. " canExecute=" .. str(prop(task, "CanExecute")) ..
            " canForceCast=" .. str(prop(task, "CanForceCast")) .. " desc=" .. text(prop(task, "PreviewDescription")) ..
            "\n  info: " .. table.concat(info, " ; ") ..
            "\n  target values: " .. deep(prop(task, "TargetValues")) ..
            "\n  hp target values: " .. deep(prop(task, "HPTargetValues")) ..
            "\n  cast info: " .. #list(ui, "CastInfo") .. " " .. deep(prop(ui, "CastInfo")) ..
            "\n  force cast: can=" .. str(soft(function() return prop(dc, "ForceCastCommand"):CanExecute(nil) end)),
    }
end

local last, lastId, seen, acc, n, beat = nil, nil, {}, 0, 0, 0
function P.tick(e)
    acc = acc + (soft(function() return e.Time.DeltaTime end) or 0.016)
    if acc < EVERY then return end
    acc = 0
    -- The heartbeat tools/watch-arm.ps1 looks at, to start the probe again after a save loads.
    beat = beat + 1
    if beat % 5 == 0 then soft(Ext.IO.SaveFile, "A11y/multi_beat.txt", tostring(beat)) end
    local u = uiState()
    local c, cast = castState()
    local sig = u.line .. "\n  " .. c
    if sig == last then return end
    last = sig
    n = n + 1
    out(string.format("== %d at %.1f", n, soft(Ext.Utils.MonotonicTime) and Ext.Utils.MonotonicTime() / 1000 or 0))
    out("  " .. sig)
    if u.id ~= lastId then
        lastId = u.id
        if u.id then
            out("  stats: " .. stats(u.id))
            out("  content props: " .. props(u.content))
            out("  task props: " .. props(u.task))
            out("  uidata props: " .. props(u.ui))
            out("  hotbar dc props: " .. props(u.dc, 4000))
            if cast then out("  cast components: " .. dump(soft(function() return cast:GetAllComponentNames() end), 3000)) end
        end
    end
    -- Only with an action readied or a cast standing: the walk is long.
    if u.id or cast then
        local now, walked = texts()
        local fresh = {}
        for t in pairs(now) do if not seen[t] then fresh[#fresh + 1] = t end end
        table.sort(fresh)
        if #fresh > 0 and #fresh <= 80 then out("  new texts (" .. walked .. " nodes): " .. table.concat(fresh, " || ")) end
        seen = now
    end
end

function P.inputs()
    local names = {}
    for k, v in pairs(Ext.Input or {}) do names[#names + 1] = str(k) .. ":" .. type(v) end
    table.sort(names)
    out("Ext.Input: " .. table.concat(names, ", "))
end

function P.stop()
    if P.id then Ext.Events.Tick:Unsubscribe(P.id); P.id = nil end
end
function P.start()
    P.stop()
    last, lastId, seen = nil, nil, {}
    out("---- probe-multi started")
    P.id = Ext.Events.Tick:Subscribe(P.tick)
end

return P
