-- CharacterCreation.xaml abilityPanel and CCLib_k.xaml overpanelSkillsTemplate.
-- Only actual controls are activated; point costs and selection rules stay in the game.
local M = {}
local GROUPS = {
    { "Race", "h2b695f65g9317g4a75g9ae2g7f45350c3bfc" },
    { "Class", "h4f84523ag0b42g41f8gafcfgb25f74fd1b74" },
    { "Expertise", "h601ff4c6g67b8g4f32gaaf7g8b29d6daa426" },
}
function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local function words(root)
        local result = {}
        if not root then return result end
        walk(root, function(o)
            if class(o) == "TextBlock" then
                local s = host.renderedText(o)
                if s then result[#result + 1] = s end
                return true
            end
        end, 3000, 40)
        return result
    end
    local function named(root)
        local result = {}
        walk(root, function(o)
            local id = read(o, "Name")
            if id and id ~= "" then result[id] = o end
        end, 6000, 48)
        return result
    end
    local function identity(dc, property)
        local value = read(dc, property)
        if type(value) == "string" or type(value) == "number" then return tostring(value) end
    end
    -- Live 2026-11-27 (game 4.76.31.656): template roots such as the AbilityRoot and
    -- checkBox Grids read no DataContext of their own; their children carry the
    -- inherited view model. Take the first one that holds the wanted property.
    local function contextWith(o, property)
        local dc = read(o, "DataContext")
        if identity(dc, property) then return dc end
        local found
        walk(o, function(child)
            if found then return true end
            local candidate = read(child, "DataContext")
            if identity(candidate, property) then found = candidate; return true end
        end, 400, 8)
        return found
    end
    local function inspect(panel)
        local refs = named(panel)
        local result = { choices = {}, info = {}, actions = {}, bindings = {}, covered = {} }
        local unsupported
        local function add(group, key, label, binding, fields)
            if not label then unsupported = "ability or skill label not ready: " .. key; return end
            if result.bindings[key] then error("Duplicate ability identity: " .. key) end
            local entry = fields or {}
            entry.key, entry.label = key, label
            entry.stop = group == "info" and "description" or group
            entry.speechPosition = false
            if entry.enabled == nil then entry.enabled = read(binding.control, "IsEnabled") ~= false end
            result[group][#result[group] + 1], result.bindings[key] = entry, binding
            if binding.control then result.covered[tostring(binding.control)] = true end
        end
        local popup = refs.skillsOverPanel
        if popup then
            result.popup = true
            result.title = words(refs.skillsTitle)[1]
            local names, bonuses, sources = {}, {}, {}
            if refs.skillInfo then
                walk(refs.skillInfo, function(o)
                    local id, dc = read(o, "Name"), read(o, "DataContext")
                    local skill = identity(dc, "Skill")
                    if skill and id == "text" then
                        names[skill] = { label = words(o)[1], control = o }; return true
                    elseif skill and id == "source" then
                        sources[skill] = text(read(read(o, "ToolTip"), "Content"))
                    end
                end, 3000, 40)
            end
            if refs.rollBonuses then
                walk(refs.rollBonuses, function(o)
                    if class(o) == "TextBlock" then
                        local skill = identity(read(o, "DataContext"), "Skill")
                        if skill then bonuses[skill] = host.renderedText(o) end
                    end
                end, 2000, 32)
            end
            for _, spec in ipairs(GROUPS) do
                local group, label = spec[1], text(spec[2]) or host.translate(spec[2], spec[1])
                local counter = refs[group .. "SkillsTitle"]
                if counter then
                    add("choices", "skills/" .. group .. "/count", label,
                        { passive = true, control = counter, tooltipControl = refs["selectable" .. group .. "Skills"] },
                        { value = words(counter)[1] })
                end
                local list = refs["selectable" .. group .. "Checkboxes"]
                if list then
                    walk(list, function(o)
                        if read(o, "Name") ~= "checkBox" then return end
                        local dc = contextWith(o, "Skill")
                        local skill = identity(dc, "Skill")
                        local name = skill and names[skill]
                        if not skill or not name then
                            unsupported = "skill rows not ready: " .. group .. "/" .. tostring(skill) .. (skill and " has no label" or " has no view model")
                            return true
                        end
                        local enabled = read(dc, "Enabled") == true and read(o, "IsEnabled") ~= false
                        add("choices", "skills/" .. group .. "/" .. skill, name.label,
                            { control = o, mouseClick = true, enabled = enabled, tooltipControl = name.control },
                            { value = bonuses[skill], selected = read(dc, "Selected") == true,
                                enabled = enabled, activate = true })
                        return true
                    end, 3000, 40)
                end
            end
            -- All visible skills remain readable, including proficiencies granted
            -- by race/background/class whose checkbox is hidden and cannot change.
            if refs.skillInfo then
                walk(refs.skillInfo, function(o)
                    if read(o, "Name") ~= "text" then return end
                    local skill = identity(read(o, "DataContext"), "Skill")
                    local name = skill and names[skill]
                    if name then
                        local parts = {}
                        if bonuses[skill] then parts[#parts + 1] = bonuses[skill] end
                        if sources[skill] then parts[#parts + 1] = sources[skill] end
                        add("info", "skills/info/" .. skill, name.label,
                            { passive = true, control = o, tooltipControl = o }, { value = table.concat(parts, ", ") })
                    end
                    return true
                end, 3000, 40)
            end
            if refs.proficiencyDescription then
                add("info", "skills/description", words(refs.proficiencyDescription)[1],
                    { passive = true, control = refs.proficiencyDescription, document = true })
            end
            walk(popup, function(o)
                if class(o):find("Button", 1, true) then
                    if result.back then unsupported = "unexpected skills popup button"; return true end
                    result.back = "skills/confirm"
                    add("actions", result.back, words(o)[1], { control = o }, { activate = true })
                    return true
                end
            end, 6000, 48)
            if not result.back then unsupported = "skills confirmation not ready" end
        else
            local abilityNames, abilityTips = {}, {}
            walk(panel, function(o)
                if read(o, "Name") ~= "AbilityRoot" then return end
                local row = named(o)
                local ability = identity(contextWith(o, "Ability"), "Ability")
                if not ability or not row.ReduceAbility or not row.AddAbility then
                    unsupported = "ability row not ready"; return true
                end
                local label = words(row.AbilityName)[1]
                abilityNames[ability], abilityTips[ability] = label, row.AbilityName
                add("choices", "ability/" .. ability, label,
                    { control = o, adjustButtons = { row.ReduceAbility, row.AddAbility }, tooltipControl = row.AbilityName },
                    { adjust = true, value = words(row.value)[1] })
                return true
            end, 6000, 48)
            if refs.AssignAbilityPointsValue then
                add("choices", "ability/points", words(refs.AssignAbilityPointsTitle)[1],
                    { passive = true, control = refs.AssignAbilityPointsValue },
                    { value = words(refs.AssignAbilityPointsValue)[1] })
                result.covered[tostring(refs.AssignAbilityPointsTitle)] = true
            end
            if refs.abilityBonusSelector then
                result.covered[tostring(refs.abilityBonusSelector)] = true
                walk(refs.abilityBonusSelector, function(o)
                    if read(o, "Name") ~= "BonusColumn" then return end
                    local column = named(o)
                    local bonus = words(column.AbilityBonusTitle)[1]
                    if not bonus then unsupported = "ability bonus not ready"; return true end
                    walk(o, function(button)
                        if read(button, "Name") ~= "button" or not class(button):find("Button", 1, true) then return end
                        local dc = read(button, "DataContext")
                        local ability = identity(dc, "Ability")
                        local label = ability and abilityNames[ability]
                        add("choices", "bonus/" .. bonus .. "/" .. tostring(ability), label and (label .. " " .. bonus),
                            { control = button, tooltipControl = ability and abilityTips[ability] },
                            { selected = tonumber(read(dc, "Improvement") or 0) > 0, activate = true })
                        return true
                    end, 1500, 32)
                    return true
                end, 3000, 40)
            end
            for _, id in ipairs({ "Reset", "Recommend", "editSkillsButton" }) do
                local control = refs[id]
                if control then
                    add("actions", "ability/" .. id, words(control)[1],
                        { control = control, tooltipControl = control }, { activate = true })
                end
            end
        end
        if unsupported then return nil, unsupported end
        return result
    end
    -- CharacterCreation_c: one row where the game's focus lands, or nil for another kind.
    -- The ability tab's rows are carousels (CharacterCreation_c.xaml abilityBonuses and
    -- CCLib_c changeAbilityTemplate); the three skill tabs list selectableSkillTemplate rows.
    local function texts(base)
        local named, all = {}, {}
        walk(base, function(o)
            if class(o) == "TextBlock" then
                local s = host.renderedText(o)
                if s then
                    local id = read(o, "Name")
                    if id and not named[id] then named[id] = s end
                    all[#all + 1] = s
                end
                return true
            end
        end, 1024, 32)
        return named, all
    end
    local function list(base, ctx)
        return ctx.ancestor(base, function(o) return class(o):find("ItemsControl", 1, true) ~= nil end)
    end
    local function padRow(base, dc, ctx)
        local kind = dc and class(dc) or ""
        local named, all = texts(base)
        if kind == "ls.VMAbility" then
            local ability = identity(dc, "Ability")
            local score = named.value or identity(dc, "Value")
            -- The total is not on the row; a change says the score and what is left to spend.
            local used, total = tonumber(read(ctx.model, "UsedAbilityPoints")), tonumber(read(ctx.model, "TotalAbilityPoints"))
            if score and used and total then
                score = score .. ", " .. host.translate("AbilityPointsAvailable", "Ability points available, ") .. (total - used)
            end
            return { key = "ability/" .. tostring(ability), label = (ability and ctx.abilityName(ability)) or all[1],
                value = score, group = list(base, ctx), model = dc }
        end
        if dc and dc ~= ctx.model and read(dc, "BonusAbilities") then
            -- "+2 Bonus" and the ability it currently goes to.
            local value
            for _, line in ipairs(all) do if line ~= named.bonus then value = line end end
            return { key = "bonus/" .. tostring(named.bonus), label = named.bonus or all[1], value = value,
                speechPosition = false, model = dc }
        end
        if named.useRecommendedText then
            return { key = "ability/Recommend", label = named.useRecommendedText,
                enabled = read(base, "IsEnabled") ~= false, speechPosition = false }
        end
        if kind == "ls.VMCharacterCreationSkill" then
            local skill = identity(dc, "Skill")
            local selected = read(dc, "Selected") == true
            -- Proficiencies granted by race, class or background stay listed, dimmed.
            local granted = selected and read(dc, "Enabled") == false
            local label
            for _, line in ipairs(all) do if line ~= named.skillRollBonus then label = label or line end end
            return { key = "skills/" .. tostring(skill or label), label = label, value = named.skillRollBonus,
                selected = selected, enabled = granted or read(dc, "Enabled") ~= false,
                reason = granted and host.translate("SkillGranted", "granted") or nil,
                group = list(base, ctx), model = dc }
        end
    end
    return { inspect = inspect, padRow = padRow }
end
return M
