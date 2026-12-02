-- Keyboard CharacterCreation.xaml: main tabs and the first character choices.
-- Keyboard CharacterLevelUp.xaml is built from the same CCLib_k.xaml parts (gameplayTabs
-- with spell and passive sub-tabs, gameplaySubPanel, the class, subclass, deity, feat and
-- skill panels), so it is read by the same adapter (Game.pak extracted 2026-11-28).
-- UI objects remain local to inspect(); cursor identities use authored names.
local M = {}
local TABS = { originTab = true, raceTab = true, subRaceTab = true, classTab = true,
    subClassTab = true, deityTab = true, backgroundTab = true, abilityTab = true, spellPrepTab = true,
    -- Level-up only: the new level's summary, draconic ancestry, spell replacement and feat.
    levelupTab = true, draconicTab = true, spellReplaceTab = true, featTab = true }
local LISTS = {
    customOrigins = { "SelectableOrigins", true }, presetOrigins = { "SelectableOrigins", false },
    raceListBox = { "SelectableRaces" }, subraceListBox = { "SelectableSubRaces" },
    classList = { "SelectableClasses" }, SubclassesList = { "SelectableSubClasses" },
    SelectableSubClassesListBox = { "SelectableSubClasses" }, deityListBox = { "SelectableDeities" },
    backgroundListBox = { "SelectableBackgrounds" },
    -- Level-up: CCLib_k featsPanel (ls:VMSelectableFeat, disabled while unmet or taken) and
    -- classPanelTemplate's multiclass list.
    featsList = { "SelectableFeats" }, multiclassList = { "SelectableMultiClasses" },
}
local PANELS = { originPanel = true, racePanel = true, subracePanel = true,
    backgroundPanel = true, classPanel = true, subclassPanel = true, deityPanel = true,
    abilityPanel = true, gameplayPanel = true, gameplaySubPanel = true, Summary = true, DetailsSection = true,
    -- Level-up: the character sheet on the right and the feat panel's heading.
    summaryControls = true, featListPanel = true }
local SUBTABS = { subTabsSpellsList = true, subTabsPassivesList = true, subTabsEquipmentList = true }
local ACTIONS = { MakeRandom = true, PrevRandom = true, NextRandom = true, StartOriginStory = true,
    EditAppearanceButton = true, GameplayProceedButton = true, GameplayToCompanionButton = true,
    ExitCC = true,
    -- Level-up: Accept, Close, the class carousel, Add class (multiclass) and the two
    -- Change buttons of spell replacement (each opens its over-panel of spells).
    finishLevelUpButton = true, CloseLevelUpButton = true, leftBtn = true, rightBtn = true,
    AddClassButton = true, editOutSpellButton = true, editInSpellButton = true }
local ACTION_LABELS = { -- authored tooltips for icon-only buttons
    ExitCC = "hb8f17a12gded0g4ed7g8897gfa821f15093c",
    PrevRandom = "heff4d9a7g56e6g4000g84c1g6f9ab6e49467",
    NextRandom = "hfbb465c0g5acbg4bf1g9fbagcaf67a9dc6c6",
    -- "Close" and "Add class" (live 2026-11-28: Закрыть, Добавить класс).
    CloseLevelUpButton = "h6fefa28bg2149g4cacga071gd95b236b2d0b",
    AddClassButton = "hcbc3c9a8g9e80g4139g952bga971015c1f41",
}
-- The class carousel's arrows carry no text or tooltip of their own.
local MOD_LABELS = { leftBtn = { "LevelUpPreviousClass", "Previous class" },
    rightBtn = { "LevelUpNextClass", "Next class" } }
-- Controls that mean the level-up's skill (expertise) or ability editor is on the panel.
local LEVELUP_ABILITY = { editSkillsButton = true, skillsOverPanel = true, AbilityRoot = true }
local SPELL_BUTTONS = { SelectSelectableSpell = false, SelectAvailableSpell = false,
    DeselectAddedSpell = true, DeselectPreparedSpell = true, SelectSpell = false, DeselectSpell = true }
-- DataTemplates.xaml's AbilityDisplayName and StatsDisplayName(Wrap).
local ABILITY_NAMES = {
    Strength = "hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f", Dexterity = "hc30ef867gedecg4c22ga387g648ea8224248",
    Constitution = "hcd19f46ag85bcg41f2gb8fbg1dc69843d250", Intelligence = "h33d41553g12cag401eg8c71g640d3d654054",
    Wisdom = "hfb735304g4b35g49e2gbabeg05b183cb6de1", Charisma = "habf9df38g5018g44c4gbb6fga77177a64218",
}
local STAT_NAMES = { statInitiative = "h8c8cc7e3gdaf7g46d2g9d3bg04a31d8f0599",
    statHealth = "hc410bc67g130dg4ccdgbb36g42bb0a72c08e", statMovement = "hb827daf0gcc2eg4d22g99b8g23e9219cfca1" }

function M.new(host)
    local guardian, abilities, completion
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local function display(value)
        local s = text(value)
        if s then return s end
        if type(value) == "userdata" or type(value) == "table" then
            local ok, str = pcall(read, value, "Str")
            if ok then return text(str) end
        end
    end
    local function words(object, wanted)
        local out = {}
        walk(object, function(child)
            if child ~= object and (class(child):find("ListBox", 1, true)
                or class(child):find("Button", 1, true)) then return true end
            if class(child) == "TextBlock" and (not wanted or read(child, "Name") == wanted) then
                local s = host.renderedText(child)
                if s and s ~= "[ForceUpdate]" then out[#out + 1] = s end
            end
        end, 1024, 32)
        return out
    end
    local function caption(object)
        return words(object)[1] or display(read(object, "Content"))
    end
    local function modelName(model)
        if not model then return nil end
        return display(read(model, "DisplayName")) or display(read(model, "Name"))
            or display(read(model, "Title")) or display(read(model, "ShortName"))
    end
    local function tooltipLabel(object)
        local dc = read(object, "DataContext")
        -- SpellRefIcon's inner control carries Spell, while other templates
        -- carry the reference. Only use names for a visible tooltip owner.
        return modelName(dc and read(dc, "Spell")) or modelName(dc)
    end
    local function inspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
        -- CharacterCreation_c shares the keyboard twin's ContextName; only its x:Name tells it apart.
        if tostring(read(root, "Name") or ""):match("_c$") then return nil, "character creation controller template" end
        -- CharacterLevelUp_c shares the ContextName; the keyboard page has x:Name CharacterLevelUp.
        local levelUp = widget.name == "CharacterLevelUp" and read(root, "Name") == "CharacterLevelUp"
        if widget.name ~= "CharacterCreation" and not levelUp then return nil, "character creation controller template" end
        local step = levelUp and "LevelUp" or tostring(read(model, "CharacterCreationStep") or "")
        -- Appearance and Naming are UI-local flowPage selections; the model's
        -- CharacterCreationStep may still say Origin on both pages.
        local visibleStage
        if not levelUp then walk(root, function(o)
            local id = read(o, "Name")
            if id == "NamingContent" then visibleStage = "Naming"; return true end
            if id == "appearancePanel" and visibleStage ~= "Naming" then visibleStage = "Appearance"; return true end
            if id == "gameplayPanel" or id == "gameplaySubPanel" then return true end
        end, 12000, 64) end
        if step == "Companion" or visibleStage == "Appearance" then
            if not guardian then
                if not _G.GuardianGraph then return nil, "guardian adapter unavailable" end
                guardian = _G.GuardianGraph.new(host)
            end
            return guardian.inspect(widget)
        end
        if visibleStage == "Naming" or step == "Naming" or step == "Finish" then
            if not completion then
                if not _G.CharacterCompletionGraph then return nil, "character completion adapter unavailable" end
                completion = _G.CharacterCompletionGraph.new(host)
            end
            return completion.inspect(widget, step == "Finish" and "Finish" or "Naming")
        end
        local tabs, choices, info, actions, bindings = {}, {}, {}, {}, {}
        local activeTab, gameplayPage, subpage = "originTab", false, ""
        local selectedChoice, unsupported
        local detailRoots, detailSeen, selectedSubtab = {}, {}, nil
        local abilityPanel, abilityResult, selectionModel
        local selectionControls, selectionNumber = {}, 0
        local function bind(entry, binding, destination)
            if bindings[entry.key] then error("Duplicate character creation identity: " .. entry.key) end
            bindings[entry.key] = binding; destination[#destination + 1] = entry
        end
        local function scanDetails(panel, panelId)
            local index, covered = 0, {}
            local function detailWords(root)
                local result = {}
                walk(root, function(child)
                    if child ~= root and read(child, "ToolTip") then return true end
                    if class(child) == "TextBlock" then
                        local s = host.renderedText(child)
                        if s and not s:match("^[%s%p]+$") then result[#result + 1] = s end
                        return true
                    end
                end, 2048, 32)
                return result
            end
            walk(panel, function(object, _, parent)
                if abilityResult and abilityResult.covered[tostring(object)] then return true end
                if selectionControls[tostring(object)] then return true end
                if detailSeen[tostring(object)] then return true end
                detailSeen[tostring(object)] = true
                local kind, id = class(object), read(object, "Name")
                if LISTS[id] or id == "gameplayTabs" or SUBTABS[id] or ACTIONS[id] then return true end
                if id == "separator" then return true end
                -- boostList is one visible proficiency list, with a label on
                -- its first item. Keep all its tooltip links in one document.
                if id == "itemsControl" and kind == "ItemsControl" then
                    local labels, hasLabel = {}, false
                    walk(object, function(child)
                        if read(child, "Name") == "label" and class(child) == "Control" then hasLabel = true end
                        if class(child) == "TextBlock" then
                            local s = host.renderedText(child)
                            if s and not s:match("^[%s%p]+$") then labels[#labels + 1] = s end
                            return true
                        end
                    end, 2048, 32)
                    if hasLabel and #labels > 1 then
                        index = index + 1
                        local heading = table.remove(labels, 1):gsub("%s*%-%s*$", ""):gsub("%s+$", "")
                        bind({ key = "text/" .. panelId .. "/" .. index,
                            label = heading .. ": " .. table.concat(labels, ", "), stop = "description" },
                            { passive = true, control = object, document = true, tooltipLabel = tooltipLabel }, info)
                        return true
                    end
                end
                local tip = read(object, "ToolTip")
                local line = kind == "TextBlock" and host.renderedText(object) or nil
                if line and (line == "[ForceUpdate]" or line:match("^[%s%p]+$")) then return true end
                local inside = parent and covered[tostring(parent)]
                if inside then covered[tostring(object)] = true end
                if inside and line and not tip then return true end
                local title, value
                if tip then
                    local dc = read(object, "DataContext")
                    local parts = detailWords(object)
                    local ability = dc and read(dc, "Ability")
                    local stat = STAT_NAMES[id]
                    if id == "primary" and kind == "Image" then
                        title = text("h6836c376g7c23g42fbgb5ceg5b1cbf054975")
                    elseif ability and ABILITY_NAMES[tostring(ability)] and #parts > 0 then
                        title = text(ABILITY_NAMES[tostring(ability)]) or parts[1]
                        value = words(object, "value")[1]
                    elseif stat then
                        title = text(stat) or tooltipLabel(object)
                        value = parts[1] -- includes the game's sign and distance units
                    else
                        title = line or tooltipLabel(object) or parts[1]
                        if title == parts[1] and #parts > 1 then value = table.concat(parts, ", ", 2) end
                    end
                else title = line end
                if tip and not title then
                    -- Icon-only explanations with static text still have an
                    -- authored label. Never announce internal Name/Tag values.
                    if type(tip) == "string" then title = text(tip)
                    else title = text(read(tip, "Content")) end
                end
                if title then
                    index = index + 1
                    local key = "text/" .. panelId .. "/" .. index
                    bind({ key = key, label = title, value = value, stop = "description" },
                        { passive = true, control = object, document = not tip,
                            tooltipControl = tip and object or nil, tooltipLabel = tooltipLabel }, info)
                    if tip then covered[tostring(object)] = true end
                    -- Keep inline links in the document. Nested icon owners
                    -- are collected separately instead of flattened into text.
                    if line then return true end
                end
            end, 6000, 48)
        end
        local function scanSubtabs(tab, tabId)
            walk(tab, function(list)
                local id = read(list, "Name")
                if not SUBTABS[id] then return end
                local index = 0
                walk(list, function(item)
                    if not class(item):find("ListBoxItem", 1, true) then return end
                    index = index + 1
                    local title, value = words(item, "label")[1], words(item, "selection")[1]
                    if not title then return true end
                    local dc = read(item, "DataContext")
                    local identity = dc and read(dc, "Id")
                    if type(identity) ~= "string" and type(identity) ~= "number" then identity = title end
                    local key = "subtab/" .. tabId .. "/" .. id .. "/" .. tostring(identity)
                    local selected = read(item, "IsSelected") == true
                    bind({ key = key, label = title, value = value, selected = selected,
                        enabled = read(item, "IsEnabled") ~= false, activate = true, stop = "tabs" },
                        { control = item, selection = true }, tabs)
                    if selected then selectedSubtab = key end
                    return true
                end, 2500, 32)
                return true
            end, 3000, 40)
        end
        local function scanChoices(list, id)
            local spec, realized = LISTS[id], {}
            walk(list, function(object)
                if class(object):find("ListBoxItem", 1, true) then
                    realized[tostring(read(object, "DataContext"))] = object
                    return true
                end
            end, 2500, 40)
            local collection = read(model, spec[1])
            if not collection then unsupported = "character choices not ready: " .. id; return end
            if #collection > 256 then error("Character choices collection limit exceeded") end
            for i = 1, #collection do
                local dc = collection[i]
                if spec[2] == nil or read(dc, "IsCustom") == spec[2] then
                    local control = realized[tostring(dc)]
                    local rawName = read(dc, "Name")
                    local name = control and words(control, "label")[1] or nil
                    name = name or display(rawName) or (control and words(control)[1])
                    if not name then unsupported = "character choice label not ready: " .. id; return end
                    local identity = read(dc, "Id") or read(dc, "UUID")
                    if type(identity) ~= "string" and type(identity) ~= "number" then
                        identity = (type(rawName) == "string" and rawName) or name
                    end
                    local key = "choice/" .. id .. "/" .. tostring(identity)
                    local selected = control and read(control, "IsSelected") == true
                    local enabled = read(dc, "Enabled") ~= false and read(dc, "IsSelectable") ~= false
                        and (not control or read(control, "IsEnabled") ~= false)
                    local reason = display(read(dc, "DisableReason"))
                    local hover
                    if control then
                        walk(control, function(child)
                            if read(child, "Name") == "base" then hover = child; return true end
                        end, 512, 24)
                    end
                    bind({ key = key, label = name, stop = "choices", selected = selected,
                        enabled = enabled, reason = not enabled and reason or nil, activate = true, ready = control ~= nil },
                        { control = control, container = control, list = list, model = dc,
                            selection = true, hover = hover, tooltipControl = hover or control,
                            tooltipLabel = tooltipLabel, description = not enabled and reason or nil }, choices)
                    if selected then selectedChoice = key end
                end
            end
        end
        local levelPanel, levelAbility
        walk(root, function(object)
            local kind, id = class(object), read(object, "Name")
            if id == "abilityPanel" then abilityPanel = object end
            if id == "gamePlayPage" then gameplayPage = true end
            -- The level-up has no gamePlayPage: its visible levelUp grid is the page, and the
            -- skill or ability editor lives in gameplayPanel rather than an abilityPanel.
            if levelUp then
                if id == "levelUp" then gameplayPage = true end
                if id == "gameplayPanel" then levelPanel = object end
                if LEVELUP_ABILITY[id] then levelAbility = true end
                -- The intro banner ("Level!") fades out over the choices; it holds nothing to
                -- use, and its words are said by the screen title already.
                if id == "LevelUpIntroPanel" then return true end
            end
            if id == "gameplaySubPanel" then
                subpage = tostring(read(object, "Tag") or "")
                selectionModel = read(object, "DataContext")
            end
            if id == "appearancePage" or id == "namingPage" or id == "readyInfoPage" then return true end
            if kind:find("TextBox", 1, true) and (read(object, "IsKeyboardFocused") == true
                or read(object, "IsFocused") == true) then unsupported = "character creation text editing"; return true end
            if TABS[id] and kind:find("ListBoxItem", 1, true) then
                local title, value = words(object, "label")[1], words(object, "selection")[1]
                if not title then unsupported = "character tab label not ready"; return true end
                local selected = read(object, "IsSelected") == true
                if selected then activeTab = id end
                bind({ key = "tab/" .. id, label = title, value = value, selected = selected,
                    enabled = read(object, "IsEnabled") ~= false, activate = true, stop = "tabs" },
                    { control = object, selection = true }, tabs)
                scanSubtabs(object, id)
                return true
            end
            if LISTS[id] and kind:match("ListBox$") then scanChoices(object, id); return true end
            if PANELS[id] or id == "MissingRequirementsError" or id == "InvalidAppearanceError" then
                detailRoots[#detailRoots + 1] = { object, id }
            end
            local dc = read(object, "DataContext")
            local dcKind = dc and class(dc) or ""
            local enhancement = kind == "ContentControl" and
                (dcKind == "ls.VMCharacterCreationPassive" or dcKind == "ls.VMCharacterCreationEquipment")
            if (SPELL_BUTTONS[id] ~= nil and kind:find("Button", 1, true)) or enhancement then
                selectionNumber = selectionNumber + 1
                local spell = not enhancement and read(dc, "Spell")
                local title = enhancement and words(object, "text")[1] or modelName(spell)
                title = title or modelName(dc)
                if not title then unsupported = "character selection label not ready"; return true end
                local identity = read(dc, "Id") or read(spell, "Id") or read(spell, "SpellId")
                if type(identity) ~= "string" or identity == "" then identity = title end
                local key = "selection/" .. (enhancement and dcKind or id) .. "/" .. identity
                if bindings[key] then key = key .. "/" .. selectionNumber end
                local enabled = read(object, "IsEnabled") ~= false and read(dc, "Enabled") ~= false
                    and read(dc, "NotAvailable") ~= true
                local tooltip = object
                if enhancement then
                    walk(object, function(child)
                        if read(child, "Name") == "text" and read(child, "ToolTip") then tooltip = child; return true end
                    end, 512, 24)
                else
                    walk(object, function(child)
                        if read(child, "ToolTip") then tooltip = child; return true end
                    end, 512, 24)
                end
                bind({ key = key, label = title, stop = "choices", activate = true, enabled = enabled,
                    selected = enhancement and read(dc, "Value") == 1 or read(dc, "Selected") == true or SPELL_BUTTONS[id] == true },
                    { control = object, mouseClick = enhancement, enabled = enabled, tooltipControl = tooltip,
                        tooltipLabel = tooltipLabel }, choices)
                selectionControls[tostring(object)] = true
                return true
            end
            if ACTIONS[id] and kind:find("Button", 1, true) then
                local title = caption(object) or text(ACTION_LABELS[id])
                    or (MOD_LABELS[id] and host.translate(MOD_LABELS[id][1], MOD_LABELS[id][2]))
                if not title then unsupported = "character action label not ready: " .. id; return true end
                bind({ key = "button/" .. id, label = title, enabled = read(object, "IsEnabled") ~= false,
                    activate = true, stop = "actions" }, { control = object }, actions)
                return true
            end
            if kind:find("Button", 1, true) then return true end
        end, 12000, 64)
        if unsupported then return nil, unsupported end
        if not gameplayPage then return nil, "character gameplay page not visible" end
        if levelUp and levelAbility and levelPanel and not abilityPanel then abilityPanel = levelPanel end
        if abilityPanel then
            if not abilities then
                if not _G.AbilitiesGraph then return nil, "abilities adapter unavailable" end
                abilities = _G.AbilitiesGraph.new(host)
            end
            abilityResult, unsupported = abilities.inspect(abilityPanel)
            if not abilityResult then return nil, unsupported end
            if levelUp and not abilityResult.popup then
                -- The level-up summary also holds spell and passive choices: keep them.
                for _, e in ipairs(abilityResult.choices) do choices[#choices + 1] = e end
            else
                choices = abilityResult.choices
            end
            if abilityResult.popup then tabs, info, actions, bindings = {}, {}, {}, {} end
            for _, e in ipairs(abilityResult.info) do info[#info + 1] = e end
            for _, e in ipairs(abilityResult.actions) do actions[#actions + 1] = e end
            for key, binding in pairs(abilityResult.bindings) do bindings[key] = binding end
        end
        -- Prefer the most specific authored panels, then pick up summary and
        -- subpage content. Each visible object contributes only once.
        if not (abilityResult and abilityResult.popup) then
            for i = #detailRoots, 1, -1 do scanDetails(detailRoots[i][1], detailRoots[i][2]) end
        end
        -- The moment Accept starts working is shown only by a heading turning white; say it.
        -- While choices are missing the game's own MissingRequirementsError is in the details.
        if levelUp and read(model, "IsLevelUpComplete") == true and not (abilityResult and abilityResult.popup) then
            bind({ key = "levelup/complete", stop = "actions",
                label = host.translate("EveryChoiceIsMadeTheLevelUpCanBeFinished", "Every choice is made. The level-up can be finished") },
                { passive = true, control = root }, actions)
        end
        -- The level-up's summary and feature pages are read-only by design.
        if #choices == 0 and not abilityResult and not levelUp then
            bind({ key = "pending-section", label = host.translate("SelectionEditingInThisSectionIsNotSupportedYet", "Selection editing in this section is not supported yet"),
                stop = "description" }, { passive = true, control = root }, info)
        end
        local page = (selectedSubtab or activeTab) .. "/" .. subpage
        if abilityResult and abilityResult.popup then page = page .. "/skills" end
        local screen = levelUp and "CharacterLevelUp" or "CharacterCreation"
        local screenTitle = levelUp and host.translate("LevelUp", "Level up")
            or host.translate("h380aaa99gcf8bg4506gb7a7g547004b51261", "Character creation")
        local back = abilityResult and abilityResult.back
            or (bindings["button/ExitCC"] and "button/ExitCC" or nil)
            or (bindings["button/CloseLevelUpButton"] and "button/CloseLevelUpButton" or nil)
        local snapshot = { key = screen .. "/" .. page,
            context = screen .. ":" .. tostring(root) .. ":" .. tostring(model) .. ":" .. page .. ":" .. tostring(selectionModel),
            title = abilityResult and abilityResult.popup and abilityResult.title or screenTitle, entries = {},
            stopTitles = { tabs = host.translate("Sections", "Sections"), choices = host.translate("Choices", "Choices"),
                description = host.translate("Description", "Description"), actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") },
            initialKey = selectedChoice or (choices[1] and choices[1].key) or (tabs[1] and tabs[1].key),
            modal = abilityResult and abilityResult.popup or false,
            back = back }
        for _, group in ipairs({ tabs, choices, info, actions }) do
            for _, entry in ipairs(group) do
                if entry.stop == "description" then entry.speechPosition = false end
                snapshot.entries[#snapshot.entries + 1] = entry
            end
        end
        return snapshot, bindings
    end
    return { inspect = inspect }
end
return M
