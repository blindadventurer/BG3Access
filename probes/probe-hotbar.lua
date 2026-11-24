-- Read-only map of the HotBar widget (the action bar): its visible visual tree with each
-- control's type, name, text, tooltip, toggle state and the DCHotBar command it is bound to
-- (matched by command object identity), plus the bars' view models.
-- Nothing is executed or set. Output: Script Extender/A11y/probe-hotbar.txt.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-hotbar", "PH")
--     Mods.BG3Access.PH.run()

local P = {}

local function soft(fn, ...) local ok, r = pcall(fn, ...); if ok then return r end end
local function str(v) return soft(function() return tostring(v) end) or "?" end
local function prop(o, name) if o == nil then return nil end return soft(function() return o:GetProperty(name) end) end
local function typeName(o) return str(soft(function() return o.Type end)) end

local out = {}
local function w(depth, line) out[#out + 1] = string.rep("  ", depth) .. line end

local function loca(s)
    s = str(s)
    if s:find("^h%x+g%x+g") then return str(soft(function() return Ext.Loca.GetTranslatedString(s) end)) end
    return s
end

local function kids(el)
    local res = {}
    local n = soft(function() return el.VisualChildrenCount end) or 0
    for i = 1, n do
        local c = soft(function() return el:VisualChild(i) end)
        if c then res[#res + 1] = c end
    end
    return res
end

-- Command object -> DCHotBar property name.
local function commandNames(dc)
    local names = {}
    local all = soft(function() return dc:GetAllProperties() end) or {}
    for k in pairs(all) do
        local v = prop(dc, k)
        if v ~= nil and str(v):find("Command") then names[str(v)] = tostring(k) end
    end
    return names
end

local TEXT_PROPS = { "Text", "Content", "ToolTip", "Header", "Tag" }
local STATE_PROPS = { "IsChecked", "IsSelected", "IsEnabled", "SelectedIndex" }

local function describe(el, commands)
    local parts = { typeName(el) }
    local name = str(prop(el, "Name"))
    if name ~= "" and name ~= "nil" then parts[#parts + 1] = "name=" .. name end
    for _, p in ipairs(TEXT_PROPS) do
        local v = prop(el, p)
        if v ~= nil and type(v) ~= "userdata" then
            local s = loca(v)
            if s ~= "" and s ~= "nil" then parts[#parts + 1] = p .. "=" .. s:sub(1, 120) end
        elseif v ~= nil then
            parts[#parts + 1] = p .. "=<" .. typeName(v) .. ">"
        end
    end
    for _, p in ipairs(STATE_PROPS) do
        local v = prop(el, p)
        if v ~= nil then parts[#parts + 1] = p .. "=" .. str(v) end
    end
    local cmd = prop(el, "Command")
    if cmd ~= nil then
        parts[#parts + 1] = "Command=" .. (commands[str(cmd)] or ("<" .. typeName(cmd) .. ">"))
        local arg = prop(el, "CommandParameter")
        if arg ~= nil then parts[#parts + 1] = "Arg=" .. (type(arg) == "userdata" and "<" .. typeName(arg) .. ">" or loca(arg)) end
    end
    local dc = prop(el, "DataContext")
    return table.concat(parts, " "), dc
end

-- Visible subtree; repeated slot templates (same DataContext type under one parent) collapse
-- after the first two.
local function walk(el, depth, commands, parentDc, budget)
    if budget.n <= 0 then return end
    if prop(el, "IsVisible") == false then return end
    budget.n = budget.n - 1
    local line, dc = describe(el, commands)
    local dcType = dc and typeName(dc) or ""
    if dc and str(dc) ~= str(parentDc) then line = line .. " DC=" .. dcType end
    w(depth, line)
    local seenTypes = {}
    for _, c in ipairs(kids(el)) do
        local cdc = prop(c, "DataContext")
        local key = cdc and str(cdc) ~= str(dc) and typeName(cdc) or nil
        if key and key:find("Slot") then
            seenTypes[key] = (seenTypes[key] or 0) + 1
            if seenTypes[key] <= 2 then walk(c, depth + 1, commands, dc, budget) end
        else
            walk(c, depth + 1, commands, dc, budget)
        end
    end
    for k, n in pairs(seenTypes) do if n > 2 then w(depth + 1, "... " .. (n - 2) .. " more " .. k) end end
end

local function findWidget(name)
    local root = soft(Ext.UI.GetRoot)
    local queue, head = { root }, 1
    while head <= #queue and head < 4096 do
        local el = queue[head]; head = head + 1
        if typeName(el) == "ls.UIWidget" or str(el):find("UIWidget") then
            if str(prop(el, "ContextName")) == name or str(prop(el, "Name")) == name then return el end
        end
        for _, c in ipairs(kids(el)) do queue[#queue + 1] = c end
    end
end

-- Scalars of a view model (no recursion).
local function scalars(depth, o)
    local all = soft(function() return o:GetAllProperties() end) or {}
    local names = {}
    for k in pairs(all) do names[#names + 1] = tostring(k) end
    table.sort(names)
    for _, k in ipairs(names) do
        local v = prop(o, k)
        local s = str(v)
        if not s:find("Command") then
            if type(v) == "userdata" then
                local n = soft(function() return #v end)
                s = n and ("[" .. n .. "] " .. typeName(v)) or ("<" .. typeName(v) .. ">")
            else
                s = loca(v)
            end
            w(depth, k .. " = " .. s:sub(1, 120))
        end
    end
end

function P.run(budget)
    out = {}
    local widget = findWidget("HotBar")
    if not widget then print("[probe-hotbar] no HotBar widget"); return end
    local dc = prop(widget, "DataContext")
    local commands = commandNames(dc)
    w(0, "== visual tree (visible only) ==")
    walk(widget, 0, commands, nil, { n = budget or 3000 })
    w(0, "")
    w(0, "== DCHotBar.Data ==")
    scalars(1, prop(dc, "Data"))
    local pcp = soft(function() return dc.CurrentPlayer.SelectedCharacter.PlayerCharacterProperties end)
    for _, bar in ipairs({ "CustomHotBar", "ClassHotBar", "CommonHotBar", "PassivesHotBar", "FixedSideBar" }) do
        w(0, "")
        w(0, "== " .. bar .. " ==")
        scalars(1, prop(pcp, bar))
    end
    w(0, "")
    w(0, "== first Content of ClassHotBar ==")
    local first = soft(function() return pcp.ClassHotBar.SlotList[1].Content end)
    if first then scalars(1, first) end
    Ext.IO.SaveFile("A11y/probe-hotbar.txt", table.concat(out, "\n"))
    print("[probe-hotbar] " .. #out .. " lines")
end

-- Every named control with a tooltip or text, with the tooltip's own fields.
function P.tips()
    out = {}
    local widget = findWidget("HotBar")
    local function visit(el, depth, path)
        if prop(el, "IsVisible") == false or depth > 40 then return end
        local name = str(prop(el, "Name"))
        if name ~= "" and name ~= "nil" then path = name end
        local tip = prop(el, "ToolTip")
        if type(tip) == "userdata" then
            w(0, path .. " (" .. typeName(el) .. ") tooltip " .. typeName(tip))
            local tdc = prop(tip, "DataContext") or prop(tip, "Content")
            if tdc and typeName(tdc) == "TextBlock" then
                local inl = prop(tdc, "Inlines")
                for i = 1, (soft(function() return #inl end) or 0) do
                    w(1, "inline " .. i .. " = " .. loca(prop(soft(function() return inl[i] end), "Text")))
                end
            elseif tdc then w(1, "tooltip content " .. typeName(tdc)) end
            local c = prop(tip, "Content")
            if c and type(c) ~= "userdata" then w(1, "Content = " .. loca(c)) end
        end
        if typeName(el) == "TextBlock" then
            local t = prop(el, "Text")
            if t ~= nil and str(t) ~= "" then w(0, path .. " text = " .. loca(t)) end
        end
        if typeName(el):find("Slot") then return end
        local isSlot = false
        for _, c in ipairs(kids(el)) do
            if typeName(prop(c, "DataContext")) == "ls.VMHotBarSlot" then
                if isSlot then goto continue end
                isSlot = true
            end
            visit(c, depth + 1, path)
            ::continue::
        end
    end
    visit(widget, 0, "HotBar")
    Ext.IO.SaveFile("A11y/probe-hotbar-tips.txt", table.concat(out, "\n"))
    print("[probe-hotbar] tips " .. #out .. " lines")
end

return P
