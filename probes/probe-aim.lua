-- Does the game's targeting preview fill in without a mouse?
--
-- Readies an action through the hotbar's own command, steps the game's target cycle, reads
-- the preview the HUD would draw, and cancels. Nothing is used: no target command is run.
-- Output is appended to Script Extender/A11y/probe-aim.txt.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-aim", "PA")
--     Mods.BG3Access.PA.arm("Target_Claws_IntellectDevourer")
--     Mods.BG3Access.PA.state("armed")
--     Mods.BG3Access.PA.cycle(1)   -- -1 for previous
--     Mods.BG3Access.PA.cancel()

local P = {}
local log = {}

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
    log[#log + 1] = line
    Ext.Utils.Print("[probe-aim] " .. line)
    local old = soft(Ext.IO.LoadFile, "A11y/probe-aim.txt") or ""
    Ext.IO.SaveFile("A11y/probe-aim.txt", old .. line .. "\n")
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

local function run(dc, name, param)
    local cmd = prop(dc, name)
    if not cmd then out(name .. ": missing") return false end
    local can = soft(function() return cmd:CanExecute(param) end)
    local ok, err = pcall(function() cmd:Execute(param) end)
    out(name .. ": canExecute=" .. str(can) .. " executed=" .. str(ok) .. (ok and "" or (" err=" .. str(err))))
    return ok
end

function P.arm(id)
    local dc = hotbarDc()
    local ch = prop(prop(dc, "CurrentPlayer"), "SelectedCharacter")
    for _, bar in ipairs(list(prop(ch, "PlayerCharacterProperties"), "KeyboardHotBars")) do
        for _, slot in ipairs(list(bar, "SlotList")) do
            local c = prop(slot, "Content")
            if c and str(prop(c, "PrototypeID")) == id then
                out("arm " .. id .. " (" .. text(prop(c, "Name")) .. ") canUse=" .. str(prop(slot, "CanUse")))
                return run(dc, "UseSlotCommand", slot)
            end
        end
    end
    out("arm: slot " .. id .. " not found")
    return false
end

function P.state(label)
    local dc = hotbarDc()
    local player = prop(dc, "CurrentPlayer")
    local ui = prop(player, "UIData")
    local task = prop(ui, "ActiveTask")
    local hit = prop(ui, "HitChanceDesc")
    local dmg = prop(ui, "DamagePreviewWithResistances")
    local slot = prop(ui, "ActiveSlot")
    local parts = { "-- " .. tostring(label) }
    parts[#parts + 1] = "activeSlot=" .. (slot and text(prop(prop(slot, "Content"), "Name")) or "nil") ..
        " activeState=" .. str(prop(ui, "ActiveState")) ..
        " canTarget=" .. str(prop(ui, "CanTarget")) .. " canCycle=" .. str(prop(ui, "CanCycleTargets"))
    parts[#parts + 1] = "task preview=" .. str(prop(task, "PreviewType")) .. " canExecute=" .. str(prop(task, "CanExecute")) ..
        " canForceCast=" .. str(prop(task, "CanForceCast")) .. " lethal=" .. str(prop(task, "LethalOutcome")) ..
        " aoo=" .. str(prop(task, "AoOWarning")) .. " desc=" .. text(prop(task, "PreviewDescription"))
    local info = {}
    for _, t in ipairs(list(task, "Info")) do info[#info + 1] = text(prop(t, "Text")) .. "/" .. text(prop(t, "Value")) end
    parts[#parts + 1] = "task info=" .. table.concat(info, "; ")
    parts[#parts + 1] = "hit total=" .. str(prop(hit, "TotalHitChance")) .. " base=" .. str(prop(hit, "BaseHitChance")) ..
        " show=" .. str(prop(hit, "ShowDescription")) .. " melee=" .. str(prop(hit, "IsMelee")) ..
        " adv=" .. #list(hit, "Advantages") .. " dis=" .. #list(hit, "Disadvantages") .. " mods=" .. #list(hit, "Modifiers")
    parts[#parts + 1] = "damage " .. str(prop(dmg, "Min")) .. "-" .. str(prop(dmg, "Max")) ..
        " observable=" .. #list(ui, "ObservableDamagesPreview")
    local ph = soft(Ext.ClientUI.GetPickingHelper, 1)
    local sel = soft(function() return ph.Selection.field_0_Entity end)
    local name = sel and soft(function() return Ext.Loca.GetTranslatedString(sel.DisplayName.NameKey.Handle.Handle) end)
    parts[#parts + 1] = "picking selection=" .. str(sel) .. " (" .. str(name) .. ") selectable=" ..
        str(soft(function() return #ph.SelectableObjects end))
    local me = soft(function()
        for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ClientControl")) do return e end
    end)
    local ic = soft(function() return me.ClientCharacter.InputController end)
    parts[#parts + 1] = "controller preview=" .. str(soft(function() return ic.PreviewTask.TaskType end)) ..
        " running=" .. str(soft(function() return ic.RunningTask.TaskType end))
    for _, p in ipairs(parts) do out(p) end
end

function P.cycle(dir)
    run(hotbarDc(), (dir or 1) < 0 and "CyclePrevObjectCommand" or "CycleNextObjectCommand", nil)
end

function P.cancel()
    run(hotbarDc(), "ActionCancelCommand", nil)
end

-- Persistent hover override. After every update of the game's PickingHelper system (which
-- rebuilds the hover from the physical pointer), write the target in as if the pointer were
-- on it, the way ActAt does for one call. If the preview then follows the target, the
-- native aim API only has to do this same write.
--
--     Mods.BG3Access.PA.find("Imp")          -- lists characters whose name contains "Imp"
--     Mods.BG3Access.PA.aim("Imp")           -- hover the first match, "pre" for a pre-update hook
--     Mods.BG3Access.PA.state("aimed")
--     Mods.BG3Access.PA.aim(nil)             -- stop
local aimSub, aimPhase, aimTarget, aimFrames, aimError

local function characters()
    return soft(Ext.Entity.GetAllEntitiesWithComponent, "ClientCharacter") or {}
end
local function nameOf(e)
    return soft(function() return Ext.Loca.GetTranslatedString(e.DisplayName.NameKey.Handle.Handle) end) or "?"
end
local function position(e)
    return soft(function() local t = e.Transform.Transform.Translate; return { t[1], t[2], t[3] } end)
end

function P.find(part)
    for _, e in ipairs(characters()) do
        local n = nameOf(e)
        if not part or n:lower():find(part:lower(), 1, true) then
            local p = position(e) or { 0, 0, 0 }
            out(string.format("find %s %s at %.1f,%.1f,%.1f dead=%s", n, str(e), p[1], p[2], p[3],
                str(soft(function() return e.Death ~= nil end))))
        end
    end
end

local function write()
    local ph = Ext.ClientUI.GetPickingHelper(1)
    if not ph or not ph.Activated or not aimTarget then return end
    local p = position(aimTarget); if not p then return end
    local inner = ph.Inner
    inner.Position = p; inner.WorldPosition = p; inner.PlaceablePosition = p; inner.SceneryPosition = p
    inner.Normal = { 0, 1, 0 }; inner.WorldNormal = { 0, 1, 0 }
    inner.PlaceableNormal = { 0, 1, 0 }; inner.SceneryNormal = { 0, 1, 0 }
    inner.PlaceableObject = aimTarget; inner.PlaceableEntity = aimTarget
    inner.field_154_Flags = inner.field_154_Flags | 1
    for i = 1, 2 do
        local h = inner.Inner[i]
        h.Character = aimTarget; h.Tooltip = aimTarget; h.GameObject = aimTarget
        h.CharacterPosition = p; h.TooltipPosition = p
        h.Item = nil; h.DeadCharacter = nil; h.Flags = 0
    end
    ph.TargetOverride = p
    aimFrames = aimFrames + 1
end

function P.aim(part, phase)
    if aimSub then soft(Ext.Entity.Unsubscribe, aimSub); aimSub = nil end
    if not part then
        out("aim off after " .. str(aimFrames) .. " frames" .. (aimError and (" error=" .. aimError) or ""))
        aimTarget = nil
        return
    end
    aimTarget = nil
    for _, e in ipairs(characters()) do
        if nameOf(e):lower():find(part:lower(), 1, true) and not soft(function() return e.Death end) then
            aimTarget = e; break
        end
    end
    if not aimTarget then out("aim: no character matching " .. part) return end
    aimPhase, aimFrames, aimError = phase or "post", 0, nil
    local hook = aimPhase == "pre" and Ext.Entity.OnSystemUpdate or Ext.Entity.OnSystemPostUpdate
    aimSub = hook("PickingHelper", function()
        local ok, err = pcall(write)
        if not ok and not aimError then aimError = str(err); Ext.Utils.Print("[probe-aim] write failed: " .. aimError) end
    end)
    out("aim " .. aimPhase .. " on " .. nameOf(aimTarget) .. " sub=" .. str(aimSub))
end

-- Inner hover as the game left it, to compare with the override.
function P.hover(label)
    local ph = soft(Ext.ClientUI.GetPickingHelper, 1)
    local h = soft(function() return ph.Inner.Inner[1] end)
    local p = soft(function() return ph.Inner.Position end)
    out(string.format("hover %s char=%s tooltip=%s pos=%s override=%s frames=%s err=%s", tostring(label),
        str(soft(function() return h.Character end)), str(soft(function() return h.Tooltip end)),
        p and string.format("%.1f,%.1f,%.1f", p[1], p[2], p[3]) or "?",
        str(soft(function() return ph.TargetOverride end)), str(aimFrames), str(aimError)))
end

return P
