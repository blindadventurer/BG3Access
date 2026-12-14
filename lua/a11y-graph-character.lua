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
-- The character sheet: the creation page's summary column, and the level-up's sheet.
local SHEET_PANELS = { Summary = true, summaryControls = true }
-- The captions over the sections of the sheet and the new level's list (CCLib.xaml
-- summaryPanelContents, CharacterLevelUp.xaml): cantrips, spells, actions, proficiencies and the
-- class features. They head rows and are read as headings.
local SECTION_HEADINGS = { "h7d02199dg44ecg4a1egbcacg9cc1cec197b3", "h2975f9c0gc2aag47d9ga3b3g3dd5171b9bf4",
    "h7ba895aaga020g4cf0g9ec0g6a98f5eaaa3c", "hbdc95889g6f3fg46efg9993g036cf077a0e7", "h4c3d6eacgf0adg4c31gb11ag3d4736a7fac3" }
-- The new level's hit points caption (CharacterLevelUp.xaml, the HP strip).
local HP_GAIN = "h7f2fb117g1f87g4849ga4b8gd864068066b8"
local SUBTABS = { subTabsSpellsList = true, subTabsPassivesList = true, subTabsEquipmentList = true }
local ACTIONS = { MakeRandom = true, PrevRandom = true, NextRandom = true, StartOriginStory = true,
    EditAppearanceButton = true, GameplayProceedButton = true, GameplayToCompanionButton = true,
    ExitCC = true,
    -- Level-up: Accept, Close, the class carousel, Add class (multiclass) and the two
    -- Change buttons of spell replacement (each opens its over-panel of spells).
    finishLevelUpButton = true, CloseLevelUpButton = true, leftBtn = true, rightBtn = true,
    AddClassButton = true, editOutSpellButton = true, editInSpellButton = true,
    -- The class's "Details" pop-out (weapon, armour and skill proficiencies) and its close button.
    ClassDetailsButton = true, OpenClassDetailsButton = true }
local ACTION_LABELS = { -- authored tooltips for icon-only buttons
    ExitCC = "hb8f17a12gded0g4ed7g8897gfa821f15093c",
    PrevRandom = "heff4d9a7g56e6g4000g84c1g6f9ab6e49467",
    NextRandom = "hfbb465c0g5acbg4bf1g9fbagcaf67a9dc6c6",
    -- "Close" and "Add class" (live 2026-11-28: Закрыть, Добавить класс).
    CloseLevelUpButton = "h6fefa28bg2149g4cacga071gd95b236b2d0b",
    AddClassButton = "hcbc3c9a8g9e80g4139g952bga971015c1f41",
    -- The caption beside the pop-out button ("Details"), and "Close" on the pop-out itself.
    ClassDetailsButton = "hed33453fg7adfg4057g98c8g7ed6447c7475",
    OpenClassDetailsButton = "h6fefa28bg2149g4cacga071gd95b236b2d0b",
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

-- CharacterCreation_c.xaml with CCLib_c.xaml, the controller twin. It shares the keyboard
-- page's ContextName and view-model, but not its shape: pages are Visibility flips (the
-- model's CharacterCreationStep goes stale here), appearance is a tab, skills are three tabs,
-- and every carousel commits each press to the model. The game moves its own focus and does
-- every press; the graph only says where that focus is.
--
-- The same CCLib_c parts make three more controller pages, read by the same recipe:
--   CharacterLevelUp_c.xaml      ContextName CharacterLevelUp. Its page is the `levelUp` grid;
--                                the tab bar is a sequence (SubListBoxBehavior) of dots with no
--                                words (gameplayTabTemplate), so every tab is named here, a
--                                spell or passive subtab by its selector's Title. Accept is the
--                                held Y of ventureForthButton, Exit the held B of CancelLevelUpButton.
--   CharacterRespec_c.xaml       ContextName CharacterCreation (Withers). A gamePlayPage like
--                                creation's, ending on namingTab: the name and confirmButton.
--   CharacterFullRespec_c.xaml   ContextName CharacterFullRespec. The `fullRespec` grid: the
--                                subclass and spell preparation tabs only.
-- And CharacterChangeAppearance_c.xaml (ContextName CharacterCreation, a hireling's look) is
-- creation's appearance panel alone, read as the guardian page is.
M.CONTROLLER = { CharacterCreation_c = true, CharacterLevelUp_c = true, CharacterRespec_c = true,
    CharacterFullRespec_c = true, CharacterChangeAppearance_c = true }
-- Each twin keys its pages under the keyboard screen it stands for.
local PAD_SCREENS = { CharacterLevelUp_c = "CharacterLevelUp", CharacterRespec_c = "CharacterRespec",
    CharacterFullRespec_c = "CharacterFullRespec" }
local PAD_PAGES = { gamePlayPage = "gameplay", namingPage = "Naming", daisyPage = "Guardian", readyInfoPage = "Finish",
    levelUp = "gameplay", fullRespec = "gameplay" }
-- The keyboard's nine tabs and four of the controller's own, by x:Name; the game names
-- each by its Tag (CCLib_c gameplayTabTemplate2), with these handles. The level-up and
-- respec tabs after them are dots: their names are the game's words for the step, or ours.
local PAD_TABS = { originTab = "origin", raceTab = "race", subRaceTab = "subrace", classTab = "class",
    subClassTab = "subclass", deityTab = "deity", spellPrepTab = "spellprep", backgroundTab = "background",
    abilityTab = "ability", raceSkillsTab = "raceskills", skillsTab = "skills", expertiseTab = "expertise",
    appearanceTab = "appearance",
    levelupTab = "levelup", draconicTab = "draconic", draconicDragonbornTab = "draconicDragonborn",
    spellReplaceTab = "spellreplace", featTab = "feat", featDetailsTab = "featdetails", namingTab = "naming" }
local PAD_TAB_LABELS = {
    origin = "hd0d4922ag7581g43eag9142g44e22c131fa8", race = "hadf27237ge191g4922ga84cg055b984c9b1f",
    subrace = "hf4977710g272bg4334g84aegf749a3b18205", class = "h4d0d00cfg4edeg42c3gaa4agcc3908351b8d",
    subclass = "h1e67bc9cg0f53g4218g8ce8geb6a6636f141", deity = "h5238a9c6gb90fg40bbg9335gfb37d6e91b94",
    spellprep = "h15329947gc691g4323gac0fge3fbcecb92d9", background = "hebf1e383g9a70g42d6gb3e2g3906281a90b8",
    ability = "h6406727cg0668g4fdag9ca1g72c679c0aeab", raceskills = "h5cba8e35g057eg4e08g84f2g186b89ba12cc",
    skills = "h12abe296ga0fbg44feg9451gb10a0bf92acb", expertise = "hb05a8953g3596g4e62g91c4gb1a8f8babd71",
    appearance = "h261cce55g1d1eg4c09g9675ge5c1be13e820",
    -- Draconic Bloodline (gameplayTabTemplate2's draconic trigger), Feat, Name.
    draconic = "h0e1fded7g681ag4e5fgb0a2gc5928ab399a1", draconicDragonborn = "h0e1fded7g681ag4e5fgb0a2gc5928ab399a1",
    feat = "h86926dd9g4332g4ae2g9954g29f5fb4b7b26", featdetails = "h86926dd9g4332g4ae2g9954g29f5fb4b7b26",
    naming = "h86ac5591g3822g45f1ga6d1gd39367a8481d",
}
-- Steps the game has no word for.
local PAD_TAB_MOD_LABELS = { levelup = { "NewLevel", "New level" }, spellreplace = { "SpellReplacement", "Spell replacement" } }
-- The controller tab draws no chosen value beside its name; the model holds it.
local PAD_TAB_CHOICES = { origin = "SelectedOrigin", race = "SelectedRace", subrace = "SelectedSubRace",
    class = "SelectedClass", subclass = "SelectedSubClass", deity = "SelectedDeity", background = "SelectedBackground" }
local PAD_SKILL_GROUPS = { raceskills = "RaceProficientSkills", skills = "ClassProficientSkills", expertise = "ExpertiseSkills" }
-- Carousels named after the tab they sit on, and the collection each one cycles.
local PAD_CAROUSELS = { customCarousel = { "origin" }, originCarousel = { "origin", "SelectableOrigins", false },
    raceCarousel = { "race", "SelectableRaces" }, subraceCarousel = { "subrace", "SelectableSubRaces" },
    classCarousel = { "class", "SelectableClasses" }, subclassCarousel = { "subclass", "SelectableSubClasses" },
    deityCarousel = { "deity", "SelectableDeities" }, backgroundCarousel = { "background", "SelectableBackgrounds" } }
-- The sub-headers above the origin tab's body type and identity carousels (CCLib_c BodyTypeChoice, IdentityChoice).
local PAD_CAROUSEL_LABELS = { bodyTypeCarousel = "hc4f5c05bgc2feg4333ga08fg229b33c42437",
    identityCarousel = "hcc23cfaagbc1eg4bb0gafb9g9f720497b786" }
-- Items declared inline in XAML never enter the visual tree; their count is authored.
-- Lists whose items are what a level gives, not choices (CharacterLevelUp_c animatedLevelUpItems:
-- the hit points, the class's new features): each item is a read-only row with its own text,
-- never the heading above the list (2026-12-03: three items in a row said "You gain the following:").
-- The appearance list (CCLib_c appearanceListBox) is one too: its items are the rows. It builds
-- only the rows near the screen, and a row scrolled away is met through the list's own items,
-- with no list item between: taken as that row's carousel, the whole list was walked for dots
-- and stopped the page (2026-12-11, after a few sliders).
local PAD_FEATURE_LISTS = { animatedLevelUpItems = true, appearanceListBox = true }
local PAD_FIXED_COUNTS = { customCarousel = 2, bodyTypeCarousel = 4, identityCarousel = 3 }
-- A hold prompt's event comes from its unreadable Content; selectButton has no BoundEvent at all.
-- The appearance page's confirmButton is held; respec's, of the same name, is pressed.
local PAD_HOLD = { VentureForthButton = "UIDelete", ventureForthButton = "UIDelete", CancelLevelUpButton = "UICancel",
    CancelButton = "UICancel", ["CharacterChangeAppearance_c/confirmButton"] = "UIDelete" }
local PAD_EVENTS = { selectButton = "UIAccept" }
-- Prompts whose caption is drawn by their own template (nextButtonTemplate, respec's
-- confirmButtonTemplate), in a TextBlock named text, rather than carried in the Tag.
local PAD_WORDED = { nextButton = true, confirmButton = true }
-- Level-up spell replacement: the spell going out and the one coming in, each an icon.
local PAD_REPLACE = { outSpell = "OutSpellReplacement", inSpell = "InSpellReplacement" }

function M.new(host)
    local guardian, abilities, completion
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    -- A context string (ls.VMContextTransString, a feature's NameCTS) keeps its words on Text
    -- with gaps the game fills as it draws them: "Zauberplätze der Stufe [4] freigeschaltet",
    -- drawn "Stufe 1". The binary names the gaps "[%i]" and the values Params, a collection of
    -- ls.VMContextTransStringParam; gap n is the nth, its words on Text (logged in game
    -- 2026-12-12: four parameters, the fourth "1"). A gap it cannot fill stays as it is.
    local function fillGaps(value, words)
        if not words:find("%[%d+%]") then return words end
        local params = read(value, "Params")
        return (words:gsub("%[(%d+)%]", function(n)
            local okItem, param = pcall(function() return params[tonumber(n)] end)
            return okItem and param and text(read(param, "Text")) or nil
        end))
    end
    local function display(value)
        local s = text(value)
        if s then return s end
        if type(value) == "userdata" or type(value) == "table" then
            local ok, str = pcall(read, value, "Str")
            if ok and text(str) then return text(str) end
            -- A translated string object (a feature's NameCTS) keeps its words on Text.
            local okText, words = pcall(read, value, "Text")
            words = okText and text(words)
            if words then return fillGaps(value, words) end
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
        -- A race, subrace or class feature (VMFeatureBoost) is named only by NameCTS; without it
        -- every trait icon in the features boxes (Darkvision, Fey Ancestry) was dropped unsaid.
        -- The game draws NameCTS as the name of a feature boost only (the character sheet's
        -- VMPassiveFeatureBoost); anything else keeps the name it shows, NameCTS last.
        local cts = display(read(model, "NameCTS"))
        if cts and class(model):find("FeatureBoost", 1, true) then return cts end
        return display(read(model, "DisplayName")) or display(read(model, "Name"))
            or display(read(model, "Title")) or display(read(model, "ShortName")) or cts
    end
    local function tooltipLabel(object)
        local dc = read(object, "DataContext")
        -- SpellRefIcon's inner control carries Spell, while other templates
        -- carry the reference. Only use names for a visible tooltip owner.
        return modelName(dc and read(dc, "Spell")) or modelName(dc)
    end
    -- Controller rows. Each is one place the game's focus can land: the authored `base` of a
    -- CCLib_c carousel, list button or toggle, or a spell icon. The game commits every press,
    -- so a row says the value it holds now; staying on it, the navigator says only what changed.
    local function padRowList()
        local rows = { entries = {}, descriptions = {}, bindings = {}, regionTitles = {}, scanned = {}, prompted = {} }
        function rows.add(stop, key, entry, binding)
            local unique, n = key, 1
            while rows.bindings[unique] do n = n + 1; unique = key .. "/" .. n end
            entry.key, entry.stop = unique, stop
            local destination = stop == "description" and rows.descriptions or rows.entries
            destination[#destination + 1], rows.bindings[unique] = entry, binding
            return entry
        end
        return rows
    end
    local function padTexts(object)
        local named, all = {}, {}
        walk(object, function(child)
            if class(child) == "TextBlock" then
                local s = host.renderedText(child)
                if s and not s:match("^[%s%p]+$") then
                    local id = read(child, "Name")
                    if id and not named[id] then named[id] = s end
                    all[#all + 1] = s
                end
                return true
            end
        end, 1024, 32)
        return named, all
    end
    local function padPosition(index, count)
        return host.format and host.format("PositionOf", "%s of %s", index, count) or (index .. " of " .. count)
    end
    local function padCount(list, id, model)
        local spec = PAD_CAROUSELS[id]
        local collection = spec and spec[2] and read(model, spec[2])
        if collection then
            local count = 0
            for i = 1, #collection do
                if spec[3] == nil or read(collection[i], "IsCustom") == spec[3] then count = count + 1 end
            end
            return count
        end
        if PAD_FIXED_COUNTS[id] then return PAD_FIXED_COUNTS[id] end
        local count = tonumber(read(read(list, "ItemsSource"), "Count"))
        if count then return count end
        -- AnimatedIconCarouselTemplate draws one dot per item.
        walk(list, function(o)
            if read(o, "Name") == "dots" then
                count = 0
                walk(o, function(item)
                    if class(item):find("ListBoxItem", 1, true) then count = count + 1; return true end
                end, 1024, 16)
                return true
            end
        end, 2048, 24)
        return count
    end
    local function padPercent(dc)
        local value = tonumber(read(dc, "Value"))
        if not value then return nil end
        local low, high = tonumber(read(dc, "Min")) or 0, tonumber(read(dc, "Max")) or 100
        local percent = high > low and (value - low) * 100 / (high - low) or value
        return host.format("PercentValue", "%s percent", math.floor(percent + 0.5))
    end
    local function padRow(base, ctx)
        local id, dc = read(base, "Name"), read(base, "DataContext")
        for _, reader in ipairs(ctx.readers) do
            local row = reader(base, dc, ctx)
            if row then return row end
        end
        local named, all = padTexts(base)
        -- The row's own carousel is the list whose template holds it. A list item on the way up
        -- means the row is an item of an outer list (the appearance list's "Randomise"): taken
        -- as its carousel, that whole list was walked for its dots and, once scrolled far enough
        -- to hold 2048 elements, stopped the page (heard 2026-12-11: only the first slider read).
        local list = ctx.ancestor(base, function(o)
            local kind = class(o)
            return kind:match("ListBox$") ~= nil or kind:find("ListBoxItem", 1, true) ~= nil
        end)
        if list and class(list):find("ListBoxItem", 1, true) then list = nil end
        if PAD_REPLACE[id] then
            local spell = read(read(read(ctx.model, "ClassProgressionDetails"), PAD_REPLACE[id]), "Spell")
            return { key = "replace/" .. id, label = ctx.heading or id,
                value = modelName(spell) or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") }
        end
        if id == "spellButton" then
            local spell = read(dc, "Spell")
            local identity = read(spell, "Id") or read(spell, "SpellId") or modelName(spell)
            return { key = "selection/spellButton/" .. tostring(identity or "empty"),
                label = modelName(spell) or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty"),
                enabled = read(dc, "NotAvailable") ~= true, selected = read(dc, "Selected") == true,
                group = ctx.ancestor(base, function(o) return class(o):find("ItemsControl", 1, true) ~= nil end),
                model = dc }
        end
        local dcKind = dc and class(dc) or ""
        if dcKind == "ls.VMCharacterCreationPassive" or dcKind == "ls.VMCharacterCreationEquipment" then
            local title = named.text or all[1] or modelName(dc)
            return { key = "selection/" .. dcKind .. "/" .. tostring(read(dc, "Id") or title), label = title,
                selected = read(dc, "Value") == 1 or read(dc, "Selected") == true,
                enabled = read(dc, "Enabled") ~= false,
                group = ctx.ancestor(base, function(o) return class(o):find("ItemsControl", 1, true) ~= nil end),
                model = dc }
        end
        if list and list ~= ctx.panel and not PAD_FEATURE_LISTS[read(list, "Name")] then
            local listId = read(list, "Name")
            local tag, inherited = read(list, "Tag"), read(list, "InheritedTag")
            local identity = listId or (type(tag) == "string" and tag ~= "True" and tag ~= "False" and tag)
                or (type(inherited) == "string" and inherited) or #ctx.rows.entries
            local listModel = read(list, "DataContext")
            -- AppearanceSliderCarousel draws its value as a picture; the record holds it.
            if tostring(read(listModel, "ListItemType")) == "Slider" then
                return { key = "slider/" .. tostring(identity), label = named.title or named.text or ctx.heading,
                    value = padPercent(listModel), role = "Slider", speechRole = false, speechPosition = false,
                    model = listModel }
            end
            local spec = PAD_CAROUSELS[listId]
            local label = named.title or named.text
                or (spec and text(PAD_TAB_LABELS[spec[1]])) or text(PAD_CAROUSEL_LABELS[listId])
            local selected = read(list, "SelectedItem")
            local value = named.cTxt or named.selectionName
            for name, line in pairs(named) do
                if not value and name:match("ValueText$") then value = line end
            end
            -- An item declared in the XAML is shown by its Content; its x:Name ("femaleStrong")
            -- is never drawn. The body type's items show only a number over a silhouette, so the
            -- figure is said as the keyboard says it.
            if selected and class(selected):find("ListBoxItem", 1, true) then
                value = value or display(read(selected, "Content"))
                if listId == "bodyTypeCarousel" and value and _G.GuardianGraph then
                    value = value .. ", " .. _G.GuardianGraph.bodyLook(host, tostring(read(ctx.model, "BodyTypeAndShape")))
                end
            end
            value = value or modelName(selected) or display(read(selected, "Content"))
            -- Else the caption the carousel draws itself: every appearance carousel in CCLib_c draws
            -- its title first, most titles unnamed (the random look's "Random appearance" over
            -- "1/0", the voice's "Voice" over its dots). A carousel whose first line is its value
            -- (the origin tab's, under a sub-header) draws no caption and keeps the section's name;
            -- a line after the first, a counter or a colour, never names it.
            if not label and all[1] and all[1] ~= value then label = all[1] end
            label = label or ctx.heading
            for _, line in ipairs(all) do -- a colour's name beside its swatch (" ~ Ash")
                if line:match("^%s*~") then value = (value or "") .. " " .. line:gsub("^%s*~%s*", "") end
            end
            local index, count = tonumber(read(list, "SelectedIndex")), padCount(list, listId, ctx.model)
            if value and index and index >= 0 and count and count > 1 then
                value = value .. ", " .. padPosition(index + 1, count)
            end
            local reason = read(selected, "IsSelectable") == false and display(read(selected, "DisableReason")) or nil
            return { key = "carousel/" .. tostring(identity), label = label or value, value = label and value or nil,
                enabled = read(selected, "IsSelectable") ~= false, reason = reason, speechPosition = false,
                description = display(read(selected, "Description")) }
        end
        -- A stepper outside any list (the random character), or a read-only row (features).
        local label = named.text or all[1] or modelName(dc)
        if not label then return nil end
        local rest = {}
        for _, line in ipairs(all) do if line ~= label then rest[#rest + 1] = line end end
        local tooltipModel = dc and dc ~= ctx.model and dc or nil
        return { key = "row/" .. label, label = label, value = #rest > 0 and table.concat(rest, ", ") or nil,
            group = tooltipModel and ctx.ancestor(base, function(o) return class(o):find("ItemsControl", 1, true) ~= nil end),
            model = tooltipModel }
    end
    -- A captioned button the pad presses (the prompt bar, or one placed beside content) as an
    -- action, once. True when the object is a button, so a walk does not descend into it.
    local function padPrompt(o, parent, rows, screen)
        if not class(o):find("Button", 1, true) then return false end
        local caption = text(read(o, "Tag"))
        if not caption and PAD_WORDED[read(o, "Name")] then caption = words(o, "text")[1] end
        caption = caption and caption:match("^%s*(.-)%s*$")
        if caption and caption ~= "" and not rows.prompted[tostring(o)] then
            rows.prompted[tostring(o)] = true
            local id = read(o, "Name") or read(parent, "Name") or caption
            local hold = PAD_HOLD[tostring(screen) .. "/" .. id] or PAD_HOLD[id]
            local pad = host.promptValue(o, hold, PAD_EVENTS[id])
            rows.add("actions", "prompt/" .. id, { label = caption, value = pad,
                enabled = read(o, "IsEnabled") ~= false, speechPosition = false }, { passive = true, control = o })
        end
        return caption ~= nil and caption ~= ""
    end
    -- Walk a panel for its focus targets. Loose text between them is description; with
    -- groups, it also names the rows below it (the appearance list's sub-headers). A prompt
    -- met on the way is taken here, so the page's prompt walk need not enter the panel again,
    -- and its caption is not said a second time as description.
    local function padScan(panel, rows, ctx, groups)
        rows.scanned[tostring(panel)] = true
        local parents, region, regions = {}, nil, 0
        ctx.panel, ctx.rows, ctx.heading = panel, rows, ctx.tabLabel
        function ctx.ancestor(object, test)
            local o = parents[tostring(object)]
            while o and o ~= panel do
                if test(o) then return o end
                o = parents[tostring(o)]
            end
        end
        local counted = {}
        walk(panel, function(o, _, parent)
            if parent then parents[tostring(o)] = parent end
            local id, kind = read(o, "Name"), class(o)
            if (id == "base" and not kind:find("Panel", 1, true)) or id == "spellButton" or id == "newRandomAppearance"
                or PAD_REPLACE[id] then
                local row = padRow(o, ctx)
                if row then
                    local group, model = row.group, row.model
                    row.group, row.model = nil, nil
                    -- A row says its place in its own list (below), never in the graph's stop.
                    row.region, row.speechPosition = region, false
                    -- A feature's card hangs on the row itself (ManagedTooltip), as on the keyboard
                    -- twin; without it the reader tried the model's unfilled description and waited
                    -- (2026-12-03, the level-up's features said "No tooltip" with the card open).
                    local entry = rows.add("choices", row.key, row, { passive = true, control = o, hover = o,
                        container = o, model = model, description = row.description,
                        tooltipControl = model and read(o, "ToolTip") and o or nil })
                    row.description = nil
                    if group then
                        local list = counted[tostring(group)] or {}
                        counted[tostring(group)] = list
                        list[#list + 1] = entry
                    end
                end
                return true
            end
            if padPrompt(o, parent, rows, ctx.screen) then return true end
            if kind == "TextBlock" then
                local line = host.renderedText(o)
                if line and not line:match("^[%s%p]+$") then
                    rows.add("description", "text/" .. (#rows.descriptions + 1), { label = line, speechPosition = false },
                        { passive = true, control = o, document = true })
                    if groups then
                        regions = regions + 1
                        region = "group/" .. regions
                        rows.regionTitles[region] = line
                    end
                    ctx.heading = line
                end
                return true
            end
        end, 12000, 64)
        -- A list's rows say their place in that list, not in the whole panel.
        for _, list in pairs(counted) do
            if #list > 1 then
                for i, entry in ipairs(list) do entry.position = { index = i, count = #list } end
            end
        end
    end
    -- The prompt bar and the prompts placed beside content, outside the panels already scanned
    -- (the old pad reader's lesson: stop at the landmarks instead of walking them again) and
    -- outside the tab strip, which holds none.
    local function padPrompts(page, rows, screen)
        walk(page, function(o, _, parent)
            if rows.scanned[tostring(o)] or read(o, "Name") == "gameplayTabs" then return true end
            if class(o):find("Button", 1, true) then padPrompt(o, parent, rows, screen); return true end
        end, 12000, 64)
    end
    local function padTodo(tag, model, dc)
        local validity = read(model, "Validity")
        if tag == "origin" then
            return read(read(model, "SelectedOrigin"), "IsSelectable") == false
                or read(validity, "SameOriginSelectedByMultiplePlayers") == false
        end
        if tag == "spellprep" then return read(read(model, "SpellPrepare"), "IsComplete") == false end
        if tag == "ability" then return (tonumber(read(model, "UnusedAbilityPoints")) or 0) > 0 end
        if tag == "raceskills" then return read(read(validity, "RacialSelectors"), "SkillProficiencySelectors") == false end
        if tag == "skills" then return read(read(validity, "ClassSelectors"), "SkillProficiencySelectors") == false end
        if tag == "expertise" then return read(read(validity, "ClassSelectors"), "SkillExpertiseSelectors") == false end
        return dc ~= nil and read(dc, "IsComplete") == false
    end
    local function padTabValue(tag, model)
        if PAD_TAB_CHOICES[tag] then return modelName(read(model, PAD_TAB_CHOICES[tag])) end
        if tag == "ability" then
            local used, total = read(model, "UsedAbilityPoints"), read(model, "TotalAbilityPoints")
            if used and total then return tostring(used) .. "/" .. tostring(total) end
        end
        local skills = PAD_SKILL_GROUPS[tag] and read(read(model, "AllSkills"), PAD_SKILL_GROUPS[tag])
        local chosen, most = read(skills, "SelectedSkillCount"), read(skills, "MaxSelectedSkillCount")
        if chosen and most then return tostring(chosen) .. "/" .. tostring(most) end
    end
    -- The tab bar: only tabs and subtabs the bumpers reach (a disabled tab collapses to nothing).
    local function padTabs(page, model, rows)
        local tabs, active = {}, nil
        walk(page, function(o)
            local id = read(o, "Name")
            local tag = PAD_TABS[id]
            if not (tag and class(o):find("ListBoxItem", 1, true)) then return end
            if read(o, "IsEnabled") == false then return true end
            local mod = PAD_TAB_MOD_LABELS[tag]
            -- Never the Tag itself, the game's internal name: a tab with no name is left out.
            local label = words(o, "label")[1] or text(PAD_TAB_LABELS[tag])
                or (mod and host.translate(mod[1], mod[2]))
            if not label then return true end
            local tab = { key = "tab/" .. id, id = id, tag = tag, label = label, selected = read(o, "IsSelected") == true,
                todo = padTodo(tag, model), value = padTabValue(tag, model), control = o }
            tabs[#tabs + 1] = tab
            if tab.selected then active = tab end
            -- Subtabs sit inline after their tab and come and go with the class and race.
            walk(o, function(list)
                local listId = read(list, "Name")
                if not SUBTABS[listId] then return end
                walk(list, function(item)
                    if not class(item):find("ListBoxItem", 1, true) then return end
                    if read(item, "IsEnabled") ~= false then
                        local dc = read(item, "DataContext")
                        -- A dot (gameplayTabSpellSelectorTemplate) is named by its selector.
                        local title = words(item, "label")[1] or modelName(dc)
                        local identity = read(dc, "Id")
                        if type(identity) ~= "string" and type(identity) ~= "number" then identity = title or #tabs end
                        local sub = { key = "subtab/" .. id .. "/" .. listId .. "/" .. tostring(identity), label = title,
                            selected = read(item, "IsSelected") == true, todo = padTodo(nil, model, dc), control = item }
                        if sub.label then
                            tabs[#tabs + 1] = sub
                            if sub.selected then active = sub end
                        end
                    end
                    return true
                end, 2500, 32)
                return true
            end, 3000, 40)
            return true
        end, 12000, 64)
        local choice = host.translate("AChoiceIsNeeded", "a choice is needed")
        for i, tab in ipairs(tabs) do
            rows.add("tabs", tab.key, { label = tab.label, value = tab.value, selected = tab.selected,
                reason = tab.todo and choice or nil, position = { index = i, count = #tabs } },
                { passive = true, control = tab.control })
            if tab == active then active.index = i end
        end
        return active, #tabs
    end
    local function padSnapshot(root, model, key, title, rows, extra)
        local snapshot = { key = key, context = "CharacterCreation_c:" .. tostring(root) .. ":" .. key, title = title,
            entries = {}, regionTitles = rows.regionTitles,
            -- No "Choices" when the game's focus moves from the tab bar into a panel.
            stopTitles = { tabs = host.translate("Sections", "Sections"), description = host.translate("Description", "Description"),
                actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }
        for k, v in pairs(extra or {}) do snapshot[k] = v end
        -- Tabs first: until the game's focus is found the cursor waits on the tab bar, where
        -- nothing is said, instead of on a row the game would then land on silently.
        local tabs, others, actions = {}, {}, {}
        for _, entry in ipairs(rows.entries) do
            local destination = entry.stop == "tabs" and tabs or entry.stop == "actions" and actions or others
            destination[#destination + 1] = entry
        end
        for _, group in ipairs({ tabs, others, rows.descriptions, actions }) do
            for _, entry in ipairs(group) do snapshot.entries[#snapshot.entries + 1] = entry end
        end
        if #snapshot.entries == 0 then return nil, "character creation page opening" end
        return snapshot, rows.bindings
    end
    local function padInspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
        local rootName = tostring(read(root, "Name") or "")
        local page, pageName
        -- The appearance page is the appearance panel and its prompts, and nothing else.
        if rootName == "CharacterChangeAppearance_c" then page, pageName = root, "Appearance" end
        if not page then walk(root, function(o)
            local id = read(o, "Name")
            if PAD_PAGES[id] then page, pageName = o, PAD_PAGES[id]; return true end
        end, 12000, 64) end
        if not page then return nil, "character creation page opening" end
        if not guardian then
            if not _G.GuardianGraph then return nil, "guardian adapter unavailable" end
            guardian = _G.GuardianGraph.new(host)
        end
        if not abilities then
            if not _G.AbilitiesGraph then return nil, "abilities adapter unavailable" end
            abilities = _G.AbilitiesGraph.new(host)
        end
        local kit = { scan = padScan, prompts = padPrompts, rows = padRowList, snapshot = padSnapshot,
            words = words, display = display, modelName = modelName }
        if pageName == "Naming" or pageName == "Finish" then
            if not completion then
                if not _G.CharacterCompletionGraph then return nil, "character completion adapter unavailable" end
                completion = _G.CharacterCompletionGraph.new(host)
            end
            return completion.pad(root, model, page, pageName, kit)
        end
        local rows = padRowList()
        local ctx = { model = model, screen = rootName, readers = { abilities.padRow }, texts = padTexts,
            abilityName = function(ability) return text(ABILITY_NAMES[tostring(ability)]) end }
        if pageName == "Guardian" or pageName == "Appearance" then
            local title, panel
            walk(page, function(o)
                local id = read(o, "Name")
                if id == "pageTitle" then title = host.renderedText(o); return true end
                if id == "appearancePanel" then panel = o; return true end
            end, 4000, 40)
            local picker = panel and guardian.pad(panel, rows, ctx, kit)
            padPrompts(page, rows, rootName)
            if pageName == "Appearance" then
                return padSnapshot(root, model, "CharacterChangeAppearance/appearance" .. (picker and "/picker" or ""),
                    picker and picker.title or text(PAD_TAB_LABELS.appearance), rows)
            end
            return padSnapshot(root, model, "Guardian/appearance" .. (picker and "/picker" or ""),
                picker and picker.title or title or host.translate("Guardian", "Guardian"), rows)
        end
        -- The landmarks the game names, found in one walk that stops at each of them.
        local strip, subPanel, subpage = nil, nil, ""
        local panels = {}
        walk(page, function(o)
            local id = read(o, "Name")
            if id == "gameplayPanel" or id == "appearancePanel" then panels[#panels + 1] = o; return true end
            if id == "gameplaySubPanel" then subPanel = o; subpage = tostring(read(o, "Tag") or ""); return true end
            -- The character sheet takes the game's focus only after ToggleSummaryFocus.
            if id == "summaryPanel" then
                if read(o, "IsEnabled") == true then panels[#panels + 1] = o end
                return true
            end
            if id == "gameplayTabs" then strip = o; return true end
        end, 12000, 64)
        local active, count = padTabs(strip or page, model, rows)
        if not active then return nil, "character section opening" end
        ctx.tabLabel = active.label
        local picker
        for _, panel in ipairs(panels) do
            if read(panel, "Name") == "appearancePanel" then picker = guardian.pad(panel, rows, ctx, kit) or picker
            else padScan(panel, rows, ctx) end
        end
        if subPanel then padScan(subPanel, rows, ctx, true) end
        padPrompts(page, rows, rootName)
        -- The moment Accept starts working is shown only by a heading turning white; as on the keyboard.
        if rootName == "CharacterLevelUp_c" and read(model, "IsLevelUpComplete") == true then
            rows.add("actions", "levelup/complete", { label = host.translate("EveryChoiceIsMadeTheLevelUpCanBeFinished",
                "Every choice is made. The level-up can be finished"), speechPosition = false }, { passive = true, control = root })
        end
        -- The tab is the page title: the game's bumpers turn it, and its rows follow.
        local parts = { active.label, padPosition(active.index, count) }
        if active.tag and not PAD_TAB_CHOICES[active.tag] and padTabValue(active.tag, model) then
            parts[#parts + 1] = padTabValue(active.tag, model)
        end
        -- Respec ends on the name, drawn big over the character and holding no focus.
        if active.tag == "naming" then parts[#parts + 1] = display(read(model, "CharacterName")) end
        if active.todo then parts[#parts + 1] = host.translate("AChoiceIsNeeded", "a choice is needed") end
        local tabKey = active.id or active.key
        return padSnapshot(root, model, (PAD_SCREENS[rootName] or "CharacterCreation") .. "/" .. tabKey .. "/" .. subpage
            .. (picker and "/picker" or ""), picker and picker.title or table.concat(parts, ", "), rows)
    end
    local function inspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
        -- A controller twin shares the keyboard page's ContextName; only its x:Name tells it apart.
        if M.CONTROLLER[tostring(read(root, "Name") or "")] then return padInspect(widget) end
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
        local tabs, choices, info, sheet, actions, bindings = {}, {}, {}, {}, {}, {}
        local activeTab, gameplayPage, subpage = "originTab", false, ""
        local selectedChoice, unsupported
        local detailRoots, detailSeen, selectedSubtab = {}, {}, nil
        local abilityPanel, abilityResult, selectionModel
        local selectionControls, selectionNumber, emptyNumber = {}, 0, 0
        -- Spells chosen and spells on offer, each its own list: the game keeps a chosen spell in
        -- the offer too, marked, so one run of both said it twice with nothing to tell them apart.
        local spellLists = {}
        -- Plain lines already read in each stop: the spell selector's caption is drawn in the
        -- tab, the sub-panel and over each list, and was heard four times in a row (2026-12-13).
        local plainSeen = {}
        local function bind(entry, binding, destination)
            if bindings[entry.key] then error("Duplicate character creation identity: " .. entry.key) end
            bindings[entry.key] = binding; destination[#destination + 1] = entry
        end
        local function scanDetails(panel, panelId)
            local index, covered = 0, {}
            -- The character sheet beside every tab (level, abilities, hit points, proficiencies) is
            -- its own stop, after the description of what the tab offers: in one stop, the sheet
            -- came first and said more than the race or class being chosen.
            local stop, destination = "description", info
            if SHEET_PANELS[panelId] then stop, destination = "sheet", sheet end
            local headings = {}
            for _, handle in ipairs(SECTION_HEADINGS) do
                local heading = text(handle)
                if heading then headings[heading] = true end
            end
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
                -- classDetailsButtonTemplate: the "Details" caption beside the pop-out button, which
                -- is an action of its own; the caption alone would be a line that opens nothing.
                if kind == "StackPanel" then
                    for _, child in ipairs(host.children(object)) do
                        if read(child, "Name") == "ClassDetailsButton" then return true end
                    end
                end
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
                            label = heading .. ": " .. table.concat(labels, ", "), stop = stop },
                            { passive = true, control = object, document = true, tooltipLabel = tooltipLabel }, destination)
                        return true
                    end
                end
                local tip = read(object, "ToolTip")
                local line = kind == "TextBlock" and host.renderedText(object) or nil
                if line and (line == "[ForceUpdate]" or line:match("^[%s%p]+$")) then return true end
                local inside = parent and covered[tostring(parent)]
                if inside then covered[tostring(object)] = true end
                if inside and line and not tip then return true end
                local title, value, parts
                if tip then
                    local dc = read(object, "DataContext")
                    parts = detailWords(object)
                    local ability = dc and read(dc, "Ability")
                    local stat = STAT_NAMES[id]
                    if id == "primary" and kind == "Image" then
                        -- The mod's words, whether joined to the ability below or alone.
                        title = host.translate("SheetPrimaryAbility", "primary ability")
                    elseif ability and ABILITY_NAMES[tostring(ability)] and #parts > 0 and class(dc) == "ls.VMSkill" then
                        -- A skill's model (CCLib skillProgressions, ls.VMSkill) names the Ability it
                        -- uses too: the skill the game draws, then that ability, "Athletics,
                        -- Strength" (heard 2026-12-14: a background's Athletics was said as
                        -- "Strength" alone; the player asked for the skill first, then its ability).
                        title = line or tooltipLabel(object) or parts[1]
                        value = text(ABILITY_NAMES[tostring(ability)])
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
                -- The primary ability's icon (CCLib summaryPanelContents, Image "primary") is a mark
                -- on the ability before it, not a line of its own: "Strength, 17, primary ability".
                -- Said in the mod's words, as the character sheet says it (a11y-graph-inventory
                -- SheetPrimaryAbility): the game's Russian tooltip renders "Primary Ability" as
                -- "Основная способность", where its rules texts call the six abilities
                -- "характеристики" (the player's choice, 2026-12-13). Space still opens the
                -- game's tooltip on the ability.
                local last = destination[#destination]
                if title and tip and id == "primary" and kind == "Image" and last and last.stop == stop and last.value then
                    last.value = last.value .. ", " .. title
                    covered[tostring(object)] = true
                    return true
                end
                -- The new level's hit points (CharacterLevelUp.xaml, the HP strip): the caption, the
                -- old and the new maximum, drawn with an arrow between them.
                if tip and title and parts and #parts == 3 and title == parts[1] and title == text(HP_GAIN)
                    and tonumber(parts[2]) and tonumber(parts[3]) then
                    value = host.format("HealthFromTo", "from %s to %s", parts[2], parts[3])
                end
                -- The spell lists' own headers ("Selected", "Available") are said as their zones'
                -- names. A caption said before in this stop, with nothing of its own to add, is not a
                -- new line: the spell selector's "Spells" is drawn in the sub-tab, the sub-panel and
                -- over each list, some with the same tooltip (live 2026-12-13, four in a row).
                -- A dropped copy's tooltip goes to the line kept, when that one has none, so Space still
                -- opens the game's explanation. The headers are known in the spell selector's
                -- sub-panel only: the same word elsewhere is a line of its own.
                local seenKey
                if title and not value then
                    plainSeen[destination] = plainSeen[destination] or {}
                    local zoneHeader = not tip and panelId == "gameplaySubPanel" and next(spellLists)
                        and (title == host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "Selected")
                        or title == host.translate("h76bfc212gcdd9g4c2ag899eg6bbeaf84f1e5", "Available"))
                    local kept = plainSeen[destination][title]
                    if zoneHeader or kept then
                        local binding = kept and bindings[kept]
                        if tip and binding and not binding.tooltipControl then
                            binding.tooltipControl, binding.document = object, false
                        end
                        covered[tostring(object)] = true
                        return true
                    end
                    seenKey = title
                end
                if title then
                    index = index + 1
                    local key = "text/" .. panelId .. "/" .. index
                    -- A section's caption (actions, spells, features) heads the rows after it; said
                    -- as a heading, so it is not taken for something to press (heard 2026-12-13).
                    -- The features list's toggle (DataTemplates_k CharacterPassivesTemplate,
                    -- ToggleFeaturesButton, tooltip "Character features") only hides the list read
                    -- after it: it heads that list too.
                    local role = ((not tip and line and headings[line]) or id == "ToggleFeaturesButton") and "String" or nil
                    bind({ key = key, label = title, value = value, stop = stop, role = role },
                        { passive = true, control = object, document = not tip,
                            tooltipControl = tip and object or nil, tooltipLabel = tooltipLabel }, destination)
                    if seenKey then plainSeen[destination][seenKey] = key end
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
                -- The chosen list holds one slot per pick still to make, with no spell in it
                -- (selectedSpellTemplate draws it empty): say so, as the controller twin does.
                -- An offered spell without one is not loaded yet, and waits a scan.
                local empty = SPELL_BUTTONS[id] == true and not title and dc ~= nil and spell == nil
                if empty then title = host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") end
                if not title then unsupported = "character selection label not ready"; return true end
                local identity = read(dc, "Id") or read(spell, "Id") or read(spell, "SpellId")
                if type(identity) ~= "string" or identity == "" then identity = title end
                -- An empty slot is known by its place among the empty ones: a running number over
                -- the whole page moved whenever a row before it came or went, and focus with it.
                if empty then
                    emptyNumber = emptyNumber + 1
                    identity = "empty/" .. emptyNumber
                end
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
                    selected = enhancement and read(dc, "Value") == 1 or read(dc, "Selected") == true
                        or (SPELL_BUTTONS[id] == true and not empty) },
                    { control = object, mouseClick = enhancement, enabled = enabled, tooltipControl = tooltip,
                        tooltipLabel = tooltipLabel }, choices)
                if not enhancement then
                    local list = SPELL_BUTTONS[id] and "spells/chosen" or "spells/available"
                    spellLists[list] = spellLists[list] or {}
                    local added = choices[#choices]
                    added.region = list
                    table.insert(spellLists[list], added)
                end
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
                description = host.translate("Description", "Description"),
                sheet = host.translate("CharacterSheet", "Character sheet"),
                actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") },
            initialKey = selectedChoice or (choices[1] and choices[1].key) or (tabs[1] and tabs[1].key),
            modal = abilityResult and abilityResult.popup or false,
            back = back }
        -- Each spell list under the game's own header, its rows counted in that list alone.
        if next(spellLists) then
            snapshot.zoneOnEntry = true
            snapshot.regionTitles = {
                ["spells/chosen"] = host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "Selected"),
                ["spells/available"] = host.translate("h76bfc212gcdd9g4c2ag899eg6bbeaf84f1e5", "Available") }
            for _, list in pairs(spellLists) do
                for i, entry in ipairs(list) do entry.position = { index = i, count = #list } end
            end
        end
        for _, group in ipairs({ tabs, choices, info, sheet, actions }) do
            for _, entry in ipairs(group) do
                if entry.stop == "description" or entry.stop == "sheet" then entry.speechPosition = false end
                snapshot.entries[#snapshot.entries + 1] = entry
            end
        end
        return snapshot, bindings
    end
    return { inspect = inspect }
end
return M
