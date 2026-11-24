-- Every game input event and what it is bound to, read from the live input scheme.
--
-- Read-only. Writes Script Extender/A11y/probe-keys.tsv: one row per binding,
--   event <TAB> category <TAB> description <TAB> device <TAB> input <TAB> modifiers
-- The default layout is only knowable at runtime: Engine.pak's inputconfig.json holds editor
-- and camera keys, and the game's own defaults are not in any pak.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-keys", "PK")
--     Mods.BG3Access.PK.run()

local P = {}

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end
local function str(v) return soft(function() return tostring(v) end) or "" end

function P.run()
    local im = Ext.ClientInput.GetInputManager()
    local names = {}
    for id, d in pairs(im.InputDefinitions) do
        local desc = soft(function() return Ext.Loca.GetTranslatedString(d.EventDesc.Handle.Handle) end) or ""
        names[tonumber(str(id)) or str(id)] = { name = str(d.EventName), cat = str(d.CategoryName), desc = desc }
    end
    local rows = { "event\tcategory\tdescription\tdevice\tinput\tmodifiers" }
    local count = 0
    for id, list in pairs(im.InputScheme.InputBindings[1]) do
        local def = names[tonumber(str(id)) or str(id)] or { name = "#" .. str(id), cat = "", desc = "" }
        for _, b in ipairs(list) do
            count = count + 1
            rows[#rows + 1] = table.concat({ def.name, def.cat, (def.desc:gsub("[\t\r\n]", " ")),
                str(soft(function() return b.DeviceId end)), str(soft(function() return b.InputId end)),
                str(soft(function() return b.Modifiers end)) }, "\t")
        end
    end
    table.sort(rows, function(a, b)
        if a:sub(1, 6) == "event\t" then return true end
        if b:sub(1, 6) == "event\t" then return false end
        return a < b
    end)
    Ext.IO.SaveFile("A11y/probe-keys.tsv", table.concat(rows, "\n"))
    Ext.Utils.Print("[probe-keys] " .. count .. " bindings")
    return count
end

-- Keyed by physical input instead: RawToBinding[raw] lists every event bound to that key,
-- with its modifiers. Writes A11y/probe-keys-raw.tsv: key <TAB> modifiers <TAB> event <TAB> description
function P.raw()
    local im = Ext.ClientInput.GetInputManager()
    local names = {}
    for id, d in pairs(im.InputDefinitions) do
        local desc = soft(function() return Ext.Loca.GetTranslatedString(d.EventDesc.Handle.Handle) end) or ""
        names[tonumber(str(id)) or str(id)] = { name = str(d.EventName), desc = desc }
    end
    local rows, count = { "key\tmodifiers\tevent\tdescription\tplayer" }, 0
    local raw = im.InputScheme.RawToBinding
    for i = 1, (soft(function() return #raw end) or 0) do
        local entry = soft(function() return raw[i] end)
        local list = entry and soft(function() return entry.Bindings end)
        for _, b in ipairs(list or {}) do
            local ev = soft(function() return b.InputIndex end)
            local def = names[ev] or { name = "#" .. str(ev), desc = "" }
            local key = str(soft(function() return b.Binding.InputId end))
            if key == "" or key == "nil" then key = "#" .. (i - 1) end
            count = count + 1
            rows[#rows + 1] = table.concat({ key, str(soft(function() return b.Binding.Modifiers end)),
                def.name, (def.desc:gsub("[\t\r\n]", " ")),
                str(soft(function() return b.Binding.InputPlayerIndex end)) }, "\t")
        end
    end
    Ext.IO.SaveFile("A11y/probe-keys-raw.tsv", table.concat(rows, "\n"))
    Ext.Utils.Print("[probe-keys] raw " .. count .. " bindings over " .. str(soft(function() return #raw end)) .. " inputs")
    return count
end

return P
