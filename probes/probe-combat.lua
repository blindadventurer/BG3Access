-- Read-only snapshot of the combat HUD and the controlled character's combat state.
--
-- Nothing is executed, set or pressed: only GetProperty/GetAllProperties reads and component
-- reads. The result goes to Script Extender/A11y/probe-combat.txt.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-combat", "PC")
--     Mods.BG3Access.PC.run()

local P = {}

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end

local function str(v)
    local s = soft(function() return tostring(v) end)
    return s or "?"
end

local out = {}
local function w(depth, line) out[#out + 1] = string.rep("  ", depth) .. line end

local function prop(o, name) return soft(function() return o:GetProperty(name) end) end

local function kids(el)
    local res = {}
    local n = soft(function() return el.VisualChildrenCount end) or 0
    if n > 0 then
        for i = 1, n do
            local c = soft(function() return el:VisualChild(i) end)
            if c then res[#res + 1] = c end
        end
    else
        n = soft(function() return el.ChildrenCount end) or 0
        for i = 1, n do
            local c = soft(function() return el:Child(i) end)
            if c then res[#res + 1] = c end
        end
    end
    return res
end

local function findByName(root, name, limit)
    local queue, head, seen = { root }, 1, 0
    while head <= #queue and seen < (limit or 20000) do
        local el = queue[head]; head = head + 1; seen = seen + 1
        if str(prop(el, "Name")) == name then return el end
        for _, c in ipairs(kids(el)) do queue[#queue + 1] = c end
    end
    return nil
end

local function typeName(o)
    return str(soft(function() return o.Type end) or soft(function() return o:GetProperty("Type") end))
end

local SKIP = { Parent = true, TemplatedParent = true, Owner = true, Resources = true,
               Style = true, Template = true, Triggers = true, InputBindings = true }

--- A view model, to a bounded depth. Collections show their count and first few items.
local function dump(o, depth, maxDepth, seen)
    if o == nil or depth > maxDepth then return end
    local all = soft(function() return o:GetAllProperties() end)
    if type(all) ~= "table" then w(depth, "<no properties: " .. str(o) .. ">") return end
    local names = {}
    for k in pairs(all) do names[#names + 1] = tostring(k) end
    table.sort(names)
    for _, k in ipairs(names) do
        if not SKIP[k] then
            local live = prop(o, k)
            local t = type(live)
            if t == "userdata" then
                local n = soft(function() return #live end)
                if type(n) == "number" then
                    w(depth, k .. " [" .. n .. "]")
                    for i = 1, math.min(n, depth == 0 and 4 or 2) do
                        local item = soft(function() return live[i] end)
                        w(depth + 1, "#" .. i .. " " .. typeName(item))
                        dump(item, depth + 2, maxDepth, seen)
                    end
                else
                    local key = str(live)
                    w(depth, k .. " = <" .. typeName(live) .. ">")
                    if not seen[key] then seen[key] = true; dump(live, depth + 1, maxDepth, seen) end
                end
            else
                local s = str(all[k])
                if #s > 160 then s = s:sub(1, 160) .. "..." end
                w(depth, k .. " = " .. s)
            end
        end
    end
end

local INTEREST = { "HotBar", "CombatantsOverlay", "ActionResources", "TurnModeInfo", "TargetInfo",
                   "CursorText", "CombatLog", "Interrupt", "PartyPanel", "PlayerPortraits",
                   "PassiveRoll", "OverheadInfo", "Reaction", "Spell" }

local function interesting(name)
    for _, s in ipairs(INTEREST) do if name:find(s, 1, true) then return true end end
    return false
end

function P.widgets(maxDepth)
    local root = soft(Ext.UI.GetRoot)
    if root == nil then w(0, "no UI root") return end
    local content = findByName(root, "ContentRoot") or root
    w(0, "== widgets under ContentRoot ==")
    local list = {}
    for _, el in ipairs(kids(content)) do
        local name = str(prop(el, "Name"))
        if name == "" or name == "nil" then name = str(prop(el, "ContextName")) end
        local dc = prop(el, "DataContext")
        list[#list + 1] = { name = name, el = el, dc = dc }
        w(1, name .. " visible=" .. str(prop(el, "IsVisible")) .. " dc=" .. (dc and typeName(dc) or "nil"))
    end
    for _, it in ipairs(list) do
        if interesting(it.name) and it.dc then
            w(0, "")
            w(0, "== DC of " .. it.name .. " (" .. typeName(it.dc) .. ") ==")
            dump(it.dc, 1, maxDepth or 3, {})
        end
    end
end

function P.character()
    w(0, "")
    w(0, "== controlled character ==")
    local me = soft(function()
        for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ClientControl")) do return e end
    end)
    if me == nil then w(1, "none") return end
    w(1, "name=" .. str(soft(function() return Ext.Loca.GetTranslatedString(me.DisplayName.NameKey.Handle.Handle) end)))
    w(1, "hp=" .. str(soft(function() return me.Health.Hp end)) .. "/" .. str(soft(function() return me.Health.MaxHp end)))
    w(1, "combatHandle=" .. str(soft(function() return me.CombatParticipant.CombatHandle end)))
    w(1, "activeTurn=" .. str(soft(function() return me.TurnBased.IsActiveCombatTurn end)) ..
         " requestedEndTurn=" .. str(soft(function() return me.TurnBased.RequestedEndTurn end)))
    local res = soft(function() return me.ActionResources.Resources end)
    if res then
        for id, entries in pairs(res) do
            local name = str(soft(function() return Ext.StaticData.Get(id, "ActionResource").Name end))
            for _, e in ipairs(entries) do
                w(1, "resource " .. name .. " L" .. str(e.Level) .. " " .. str(e.Amount) .. "/" .. str(e.MaxAmount))
            end
        end
    end
    local ch = soft(function() return me.ClientCharacter end)
    local ic = soft(function() return ch.InputController end)
    w(1, "inputController=" .. str(ic))
    if ic then
        w(1, "previewTask=" .. str(soft(function() return ic.PreviewTask.TaskType end)) ..
             " runningTask=" .. str(soft(function() return ic.RunningTask.TaskType end)))
    end
    local ph = soft(Ext.ClientUI.GetPickingHelper, 1)
    w(1, "picking selection=" .. str(soft(function() return ph.Selection.field_0_Entity end)) ..
         " selectable=" .. str(soft(function() return #ph.SelectableObjects end)))
    local spells = soft(function() return me.SpellBook.Spells end)
    w(1, "spellbook count=" .. str(spells and #spells))
    local hb = soft(function() return me.HotbarContainer end)
    w(1, "HotbarContainer=" .. str(hb))
    if hb then
        local cont = soft(function() return hb.Containers end)
        if cont then
            for k, bars in pairs(cont) do
                w(2, "container " .. str(k) .. " bars=" .. str(soft(function() return #bars end)))
                for bi = 1, math.min(soft(function() return #bars end) or 0, 3) do
                    local bar = bars[bi]
                    local el = soft(function() return bar.Elements end) or {}
                    w(3, "bar " .. bi .. " index=" .. str(soft(function() return bar.Index end)) .. " elements=" .. #el)
                    for ei = 1, math.min(#el, 6) do
                        local e = el[ei]
                        w(4, "slot=" .. str(soft(function() return e.Slot end)) .. " spell=" ..
                            str(soft(function() return e.SpellId.OriginatorPrototype end)) .. " item=" .. str(soft(function() return e.Item end)))
                    end
                end
            end
        end
    end
end

local function widgetDc(name)
    local root = soft(Ext.UI.GetRoot)
    local content = root and (findByName(root, "ContentRoot") or root)
    for _, el in ipairs(content and kids(content) or {}) do
        if str(prop(el, "Name")) == name then return prop(el, "DataContext") end
    end
end

local function text(v)
    local s = str(v)
    if s:find("^h%x+g") then
        local t = soft(function() return Ext.Loca.GetTranslatedString(s) end)
        if t and t ~= "" then return t end
    end
    return s
end

local function list(o, name)
    local c = prop(o, name)
    local n = soft(function() return #c end) or 0
    local res = {}
    for i = 1, n do res[i] = soft(function() return c[i] end) end
    return res
end

--- The hotbar the keyboard player sees, slot by slot, and the turn order.
function P.focused()
    local dc = widgetDc("HotBar")
    local player = prop(dc, "CurrentPlayer")
    local ch = prop(player, "SelectedCharacter")
    w(0, "")
    w(0, "== selected character hotbars ==")
    local pcp = prop(ch, "PlayerCharacterProperties")
    for b, bar in ipairs(list(pcp, "KeyboardHotBars")) do
        local slots = list(bar, "SlotList")
        w(1, "bar " .. b .. " type=" .. str(prop(bar, "HotBarType")) .. " slots=" .. #slots)
        for s, slot in ipairs(slots) do
            local c = prop(slot, "Content")
            if c then
                w(2, s .. ": " .. text(prop(c, "Name")) .. " | key=" .. str(prop(slot, "HotKey")) ..
                    " type=" .. str(prop(slot, "SlotType")) .. " canUse=" .. str(prop(slot, "CanUse")) ..
                    " cost=" .. str(prop(c, "MainCost")) .. " targeting=" .. str(prop(c, "TargetingType")) ..
                    " id=" .. str(prop(c, "PrototypeID")) .. " lvl=" .. str(prop(c, "SpellSlotLevel")) ..
                    " upcasts=" .. #list(c, "SpellUpcast"))
                if b == 1 and s == 1 then
                    w(3, "-- first slot, full --")
                    dump(slot, 3, 5, {})
                end
            end
        end
    end
    w(0, "")
    w(0, "== UIData ==")
    dump(prop(player, "UIData"), 1, 2, {})
    w(0, "")
    w(0, "== combatants (turn order bar) ==")
    local cdc = widgetDc("CombatantsOverlay")
    for i, c in ipairs(list(cdc, "Combatants")) do
        local vm = prop(c, "CurrentCombatant")
        w(1, i .. ": order=" .. str(prop(c, "Order")) .. " name=" .. text(prop(vm, "Name")) ..
            " hp=" .. str(prop(vm, "Health")) .. "/" .. str(prop(vm, "MaxHealth")) ..
            " current=" .. str(prop(vm, "IsCurrentTurn")) .. " uuid=" .. str(prop(vm, "EntityUUID")))
        if i == 1 then
            w(2, "-- first combatant, full --")
            dump(c, 2, 3, {})
        end
    end
end

function P.run2()
    out = {}
    local ok, err = pcall(P.focused)
    if not ok then w(0, "focused error: " .. str(err)) end
    Ext.IO.SaveFile("A11y/probe-combat2.txt", table.concat(out, "\n"))
    Ext.Utils.Print("[probe-combat] wrote " .. #out .. " lines (focused)")
    return #out
end

function P.run(maxDepth)
    out = {}
    w(0, "probe-combat " .. str(soft(function() return Ext.Utils.MonotonicTime() end)))
    local ok, err = pcall(P.character)
    if not ok then w(0, "character error: " .. str(err)) end
    ok, err = pcall(P.widgets, maxDepth)
    if not ok then w(0, "widgets error: " .. str(err)) end
    local text = table.concat(out, "\n")
    Ext.IO.SaveFile("A11y/probe-combat.txt", text)
    Ext.Utils.Print("[probe-combat] wrote " .. #out .. " lines")
    return #out
end

return P
