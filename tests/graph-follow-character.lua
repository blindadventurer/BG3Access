-- Following the game's own focus on CharacterCreation_c (CharacterCreation_c.xaml, CCLib_c.xaml).
-- The game moves the focus and commits every carousel press; the graph must never press, focus,
-- scroll or set anything, and says where the game's focus is and what each press changed.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
CharacterGraph = assert(loadfile(root .. "/lua/a11y-graph-character.lua"))()
GuardianGraph = assert(loadfile(root .. "/lua/a11y-graph-guardian.lua"))()
AbilitiesGraph = assert(loadfile(root .. "/lua/a11y-graph-abilities.lua"))()
CharacterCompletionGraph = assert(loadfile(root .. "/lua/a11y-graph-character-completion.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local now, published, spoken = 0, nil, {}
local driven = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return "tr:" .. handle end } }
Pad = { HUD_WIDGETS = {}, PROMPT_BUTTON = { UIAccept = "A", UICancel = "B", UIDelete = "Y" } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return false end
function Ext.Graph.CanOwnInput() return false end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl", "SelectTab" }) do
    Ext.Graph[name] = function() driven[#driven + 1] = name; return true end
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log(s) error(s) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() end
function Host.release() published = nil end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
local function last() return spoken[#spoken] or "" end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local function show(object, on) object.props.Visibility = on and "Visible" or "Collapsed" end

-- The view-model both twins share (ls:DCCharacterCreation).
local elf = node("ls.VMRace", { Name = "Elf", Id = "elf" })
local dwarf = node("ls.VMRace", { Name = "Dwarf", Id = "dwarf" })
local human = node("ls.VMRace", { Name = "Human", Id = "human" })
local custom = node("ls.VMOrigin", { Name = "Custom", IsCustom = true, IsSelectable = true })
local astarion = node("ls.VMOrigin", { Name = "Astarion", IsCustom = false, IsSelectable = true })
local karlach = node("ls.VMOrigin", { Name = "Karlach", IsCustom = false, IsSelectable = false,
    DisableReason = "Chosen by another player" })
local raceSkills = node("ls.VMSkillGroup", { SelectedSkillCount = 0, MaxSelectedSkillCount = 2 })
local model = node("ls.DCCharacterCreation", {
    CharacterCreationStep = "Origin", -- stale on the controller: never used for routing
    SelectableRaces = { elf, dwarf, human }, SelectedRace = elf,
    SelectableOrigins = { custom, astarion, karlach }, SelectedOrigin = astarion,
    UsedAbilityPoints = 25, TotalAbilityPoints = 27, UnusedAbilityPoints = 2,
    AllSkills = node("ls.VMSkills", { ClassProficientSkills = raceSkills }),
    Validity = node("ls.VMValidity", { Name = true, ClassSelectors = node("ls.VMSelectors", { SkillProficiencySelectors = false }) }),
    CanEditName = true,
})

-- A carousel as CCLib_c's AnimatedIconCarouselTemplate draws it: dots, then the focusable base.
local function carousel(name, items, selected, label)
    local dots = {}
    for i = 1, #items do dots[i] = node("ListBoxItem", { DataContext = items[i] }) end
    local valueText = text(label, "cTxt")
    local base = node("ContentControl", { Name = "base", DataContext = model }, { node("Grid", {}, {
        node("ls.LSButton", { Name = "leftBtn", BoundEvent = "UILeft" }),
        node("ls.LSButton", { Name = "rightBtn", BoundEvent = "UIRight" }),
        node("Control", { Name = "buttonText" }, { valueText }) }) })
    local list = node("ListBox", { Name = name, SelectedItem = items[selected], SelectedIndex = selected - 1, DataContext = model },
        { node("StackPanel", {}, { node("ListBox", { Name = "dots" }, dots), base }) })
    return list, base, valueText
end
local function feature(title, kind)
    return node("ContentControl", { Name = "base", DataContext = node("ls.VMCharacterCreationSpell", { Name = title }) },
        { node("StackPanel", {}, { text(title, "text"), text(kind, "featureType") }) })
end

-- Race tab: the carousel, then "Features gained" and its focusable rows.
local raceCarousel, raceBase, raceText = carousel("raceCarousel", { elf, dwarf, human }, 1, "Elf")
local darkvision, trance = feature("Darkvision", "Racial feature"), feature("Fey Ancestry", "Racial feature")
local racePanel = node("DockPanel", {}, { raceCarousel, text("Features gained"),
    node("ItemsControl", {}, { node("ContentPresenter", {}, { darkvision }), node("ContentPresenter", {}, { trance }) }) })

-- Origin tab: Custom/Origin, then the origin carousel with a locked entry.
local customCarousel, customBase = carousel("customCarousel", {}, 1, "Origin")
customCarousel.props.SelectedIndex = 1
local presets = { astarion, karlach }
local originCarousel, originBase, originText = carousel("originCarousel", presets, 1, "Astarion")
local originPanel = node("DockPanel", {}, { customCarousel, node("Control", { Name = "originControls" }, { originCarousel }),
    node("ContentControl", { Name = "PlayIntroduction" }, { prompt(nil, "Play Introduction", "UIAccept") }) })

-- Ability tab: a bonus carousel, the six score rows, "Use Recommended".
local bonusModel = node("ls.VMAbilityBonusSelection", { BonusAbilities = { "Strength", "Dexterity" }, SelectedIndex = 0 })
local bonusBase = node("ContentControl", { Name = "base", DataContext = bonusModel }, {
    text("+2 Bonus", "bonus"), node("ListBox", { Name = "abilityBonuses" }, {
        node("ls.LSButton", { Name = "leftBtn" }), node("Control", {}, { text("Strength") }), node("ls.LSButton", { Name = "rightBtn" }) }) })
local strength = node("ls.VMAbility", { Ability = "Strength", Value = 10, CanIncrease = true })
local dexterity = node("ls.VMAbility", { Ability = "Dexterity", Value = 14 })
local strengthValue = text("10", "value")
local strengthBase = node("ContentControl", { Name = "base", DataContext = strength }, {
    node("Control", {}, { text("Strength") }), node("ls.LSButton", { Name = "leftBtn" }), strengthValue, node("ls.LSButton", { Name = "rightBtn" }) })
local dexterityBase = node("ContentControl", { Name = "base", DataContext = dexterity }, {
    node("Control", {}, { text("Dexterity") }), text("14", "value") })
local recommendBase = node("ContentControl", { Name = "base", DataContext = model }, { text("Use Recommended", "useRecommendedText") })
local abilityPanel = node("DockPanel", {}, {
    node("ItemsControl", {}, { node("ContentPresenter", { DataContext = bonusModel }, { bonusBase }) }),
    text("Ability Points Assigned:", "AssignAbilityPointsTitle"), text("25/27", "AssignAbilityPointsValue"),
    node("ItemsControl", { Name = "abilities" }, { node("ContentPresenter", {}, { strengthBase }), node("ContentPresenter", {}, { dexterityBase }) }),
    recommendBase })

-- Skills tab: selectableSkillTemplate rows; Insight is granted by the background.
local athletics = node("ls.VMCharacterCreationSkill", { Skill = "Athletics", Selected = false, Enabled = true })
local insight = node("ls.VMCharacterCreationSkill", { Skill = "Insight", Selected = true, Enabled = false })
local function skillRow(dc, name, bonus)
    return node("ContentControl", { Name = "base", DataContext = dc }, {
        node("Control", { Name = "skillName" }, { text(name) }), text(bonus, "skillRollBonus"),
        node("ls.LSButton", { Name = "toggleSkill", BoundEvent = "UIAccept", Visibility = "Collapsed" }) })
end
local athleticsBase, insightBase = skillRow(athletics, "Athletics", "+2"), skillRow(insight, "Insight", "+3")
local skillsPanel = node("DockPanel", { Name = "skillsPanel" }, { text("Proficiency Assigned:"), text("0/2", "AssignedValue"),
    node("ItemsControl", {}, { node("ContentPresenter", {}, { athleticsBase }), node("ContentPresenter", {}, { insightBase }) }) })

-- The class tab's inline spell subtab (VMSpellSelector), and its sub panel.
local spellSelector = node("ls.VMSpellSelector", { Id = "wizardSpells", IsComplete = false })
local fireBolt = node("ls.VMSpell", { Name = "Fire Bolt", Id = "Projectile_FireBolt" })
local frost = node("ls.VMSpell", { Name = "Ray of Frost", Id = "Projectile_RayOfFrost" })
local emptySlot = node("ls.LSButton", { Name = "spellButton", DataContext = node("ls.VMSpellReference", {}) })
local fireBoltButton = node("ls.LSButton", { Name = "spellButton", DataContext = node("ls.VMSpellReference", { Spell = fireBolt }) })
local frostButton = node("ls.LSButton", { Name = "spellButton", DataContext = node("ls.VMSpellReference", { Spell = frost, NotAvailable = true }) })
local spellPanel = node("DockPanel", { Name = "base" }, { text("Cantrips", "PanelHeader"), text("Selected", "SelectedTitle"),
    node("ItemsControl", { Name = "chosenSpells" }, { node("ContentPresenter", {}, { emptySlot }) }),
    text("Available"),
    node("ItemsControl", { Name = "availableSpells" }, { node("ContentPresenter", {}, { fireBoltButton }), node("ContentPresenter", {}, { frostButton }) }) })

-- Appearance tab: AppearancePanelTemplate, one list of rows under sub-headers.
local hair3, hair4 = node("ls.VMHair", { Name = "Hair 3", Id = "hair3" }), node("ls.VMHair", { Name = "Hair 4", Id = "hair4" })
local hairName = text("Hair 3", "selectionName")
local hairBase = node("ContentControl", { Name = "base", DataContext = model }, {
    node("ls.LSRepeatButton", { Name = "leftBtn", BoundEvent = "UILeft" }), node("ls.LSRepeatButton", { Name = "rightBtn", BoundEvent = "UIRight" }),
    node("StackPanel", {}, { text("Hairstyle", "title"), node("StackPanel", { Name = "CarouselSelectedLabel" }, { hairName }) }) })
local hairList = node("ListBox", { Name = "hairStyles", Tag = "hair", SelectedItem = hair3, SelectedIndex = 2,
    ItemsSource = node("ls.Collection", { Count = 12 }), DataContext = model }, { hairBase })
local freckles = node("ls.VMSliderRecord", { ListItemType = "Slider", Value = 40, Min = 0, Max = 100 })
local frecklesBase = node("ContentControl", { Name = "base", DataContext = freckles }, {
    node("ls.LSRepeatButton", { Name = "leftBtn" }), text("Freckles", "title"),
    node("Control", { Name = "content", IsEnabled = false }) })
local frecklesList = node("ListBox", { Name = "freckles", Tag = false, InheritedTag = "freckles", DataContext = freckles }, { frecklesBase })
local genitalsValue = text("Off", "displayGenitalsValueText")
local clothesBase = node("ContentControl", { Name = "base", DataContext = model }, {
    node("Grid", { Name = "displayGenitalsToggle", Tag = false }, { text("Hide clothes", "text"), genitalsValue }) })
local clothesList = node("ListBox", { Name = "hideClothes" }, { clothesBase })
local appearanceListBox = node("ListBox", { Name = "appearanceListBox" }, {
    text("Body"), frecklesList, clothesList, text("Hair"), hairList })
local gridItems = { node("ListBoxItem", { DataContext = hair3, IsSelected = true }), node("ListBoxItem", { DataContext = hair4 }) }
local subTitle = text("Hairstyle", "subTitleText")
local grid = node("Control", { Name = "appearanceSelectedContents", Visibility = "Collapsed" },
    { node("ListBox", {}, gridItems) })
local appearanceList = node("Control", { Name = "appearanceList" }, { appearanceListBox })
local appearanceContent = node("DockPanel", {}, { text("Appearance", "headerText"), subTitle, appearanceList, grid })

-- The page: tab bar, left panels, the prompts.
local function tab(name, tag, label, extra, children)
    local props = { Name = name, Tag = tag }
    for k, v in pairs(extra or {}) do props[k] = v end
    local kids = { text(label, "label") }
    for _, child in ipairs(children or {}) do kids[#kids + 1] = child end
    return node("ListBoxItem", props, kids)
end
local spellSubtab = node("ListBoxItem", { DataContext = spellSelector, IsEnabled = true }, { text("Cantrips", "label") })
local subTabs = node("StackPanel", { Name = "subTabs", Visibility = "Collapsed" }, {
    node("ListBox", { Name = "subTabsSpellsList" }, { spellSubtab }) })
local tabs = {
    origin = tab("originTab", "origin", "Origin"),
    race = tab("raceTab", "race", "Race"),
    subrace = tab("subRaceTab", "subrace", "Subrace", { IsEnabled = false }),
    class = tab("classTab", "class", "Class", nil, { subTabs }),
    ability = tab("abilityTab", "ability", "Abilities"),
    skills = tab("skillsTab", "skills", "Skills"),
    appearance = tab("appearanceTab", "appearance", "Appearance"),
}
local tabList = node("ListBox", { Name = "gameplayTabs" }, { tabs.origin, tabs.race, tabs.subrace, tabs.class,
    tabs.ability, tabs.skills, tabs.appearance })
local gameplayPanel = node("Control", { Name = "gameplayPanel" })
local subPanel = node("ContentControl", { Name = "gameplaySubPanel", Tag = "" })
local appearancePanel = node("Control", { Name = "appearancePanel" })
local selectButton = node("ls.LSButton", { Name = "selectButton", Tag = "Select", Visibility = "Collapsed" })
local gamePlayPage = node("Control", { Name = "gamePlayPage" }, {
    node("Grid", { Name = "leftSidePanels" }, { subPanel, gameplayPanel }),
    node("ls.LSButton", { Name = "focusGameplayPanelButton", Tag = " ", BoundEvent = "JumpToFromTab", Visibility = "Hidden" }),
    appearancePanel,
    node("StackPanel", { Name = "tabBar" }, { tabList }),
    node("StackPanel", { Name = "tabBarButtons" }, { node("ls.LSButton", { Name = "prevTabButton", BoundEvent = "UITabPrev" }) }),
    node("ContentControl", { Name = "gotoNamingButton" }, { prompt(nil, "Review Character", "UIDelete", { IsEnabled = false }) }),
    node("Control", { Name = "bottomButtons" }, { selectButton, prompt("ToggleTooltips", "Tooltips", "UIShowInfo") }) })
local nameBox = node("ls.LSTextBox", { Name = "characterName" })
local namingPage = node("Control", { Name = "namingPage", Visibility = "Collapsed" }, {
    text("Enter Character Name", "CharacterNameHeader"), nameBox,
    prompt("focusNaming", "Rename Character", "UIAccept"),
    node("ContentControl", {}, { prompt("gotoDaisyButton", "Next (Choose Guardian)", "UIDelete") }),
    prompt("backFromNamingButton", "Back", "UICancel") })
local daisyAppearance = node("Control", { Name = "appearancePanel" })
local daisyPage = node("Control", { Name = "daisyPage", Visibility = "Collapsed" }, {
    node("ls.LSNineSliceImage", { Name = "daisyHeader" }, { text("You need a guardian. Choose one.", "pageTitle") }),
    daisyAppearance,
    node("ContentControl", {}, { node("ls.LSButton", { Name = "VentureForthButton", Tag = "Venture Forth" }) }),
    prompt("backFromDaisyButton", "Back", "UICancel") })
local readyPage = node("Control", { Name = "readyInfoPage", Visibility = "Collapsed" }, {
    text("Ready"), text("Waiting for other players", "waitingMessage"),
    node("ContentControl", { Name = "cancelButton" }, { prompt(nil, "Back", "UICancel") }) })
local cc = node("ls.UIWidget", { Name = "CharacterCreation_c", ContextName = "CharacterCreation", DataContext = model },
    { gamePlayPage, namingPage, daisyPage, readyPage })
canvas.children = { cc }

-- The game selects a tab and loads its panel; its focus lands on the panel's first row.
local function openTab(which, content, focus)
    for _, item in pairs(tabs) do item.props.IsSelected = item == tabs[which] end
    spellSubtab.props.IsSelected = false
    gameplayPanel.children = content and { content } or {}
    appearancePanel.children = which == "appearance" and { appearanceContent } or {}
    cc.props.FocusedElement = focus
end

openTab("race", racePanel, raceBase)
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "CharacterCreation/raceTab/", "the controller twin is followed, keyed like the keyboard tab")
check(snapshot.title == "Race, 2 of 6", "the tab is the title, with its place among the tabs the bumpers reach")
check(snapshot.focusKey == "carousel/raceCarousel", "the game's focus on the carousel base is the race carousel")
check(entry(snapshot, "carousel/raceCarousel").label == "tr:hadf27237ge191g4922ga84cg055b984c9b1f"
    and entry(snapshot, "carousel/raceCarousel").value == "Elf, 1 of 3", "the carousel says the tab's name, the race and its place")
check(not entry(snapshot, "tab/subRaceTab"), "a disabled tab is not offered: the bumpers skip it")
check(entry(snapshot, "tab/raceTab").value == "Elf" and entry(snapshot, "tab/raceTab").selected, "a tab's value comes from the model")
check(entry(snapshot, "prompt/gotoNamingButton").value == "Y" and entry(snapshot, "prompt/gotoNamingButton").enabled == false,
    "a prompt is its caption and pad button, here not yet available")
check(not entry(snapshot, "prompt/selectButton") and not entry(snapshot, "prompt/focusGameplayPanelButton")
    and not entry(snapshot, "prompt/prevTabButton"), "hidden, blank and uncaptioned buttons are not prompts")
check(entry(snapshot, "row/Darkvision").value == "Racial feature" and entry(snapshot, "row/Darkvision").position.count == 2,
    "a feature row is its name and kind, placed in its list")
for _, e in ipairs(snapshot.entries) do check(not e.activate, "nothing on the controller page is pressed by the graph: " .. e.key) end
check(not Host.perform(snapshot.context, "carousel/raceCarousel", "activate") and #driven == 0, "the host refuses to press anything")

Nav.start()
tick()
check(last() == "Race, 2 of 6. tr:hadf27237ge191g4922ga84cg055b984c9b1f, Elf, 1 of 3", "opening says the tab, then the race under the game's focus")
check(published == nil and not Nav.owns() and Nav.speaks(), "no keys are taken: the game owns the pad")
local count = #spoken
tick()
check(#spoken == count, "nothing is repeated while nothing changes")
-- Right on the d-pad: the game commits the next race to the model at once.
model.props.SelectedRace, raceCarousel.props.SelectedItem, raceCarousel.props.SelectedIndex = dwarf, dwarf, 1
raceText.props.Text = "Dwarf"
tick()
check(last() == "Dwarf, 2 of 3", "a committed press says only the new race and its place")
model.props.SelectedRace, raceCarousel.props.SelectedItem, raceCarousel.props.SelectedIndex = human, human, 2
raceText.props.Text = "Human"
tick()
check(last() == "Human, 3 of 3", "each press is said as it commits")
cc.props.FocusedElement = darkvision
tick()
check(last():find("Darkvision, Racial feature", 1, true) and last():find("1 of 2", 1, true), "down to a feature says the feature")
check(#driven == 0 and published == nil, "following drives nothing")

-- Origin tab: a locked origin says why.
openTab("origin", originPanel, originBase)
tick()
check(last():find("Origin, 1 of 6", 1, true) and last():find("Astarion, 1 of 2", 1, true), "the origin tab and its carousel")
model.props.SelectedOrigin, originCarousel.props.SelectedItem, originCarousel.props.SelectedIndex = karlach, karlach, 1
originText.props.Text = "Karlach"
tick()
check(last():find("Karlach, 2 of 2", 1, true) and last():find("unavailable", 1, true)
    and last():find("Chosen by another player", 1, true), "a locked origin is said unavailable, with the game's reason")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "tab/originTab").reason == "a choice is needed", "the origin tab needs a choice while the origin is locked")
check(entry(snapshot, "prompt/PlayIntroduction").value == "A", "the origin story prompt beside the content is listed")
cc.props.FocusedElement = customBase
tick()
check(last():find("Origin, 2 of 2", 1, true), "Custom or Origin is a two-item carousel")
model.props.SelectedOrigin = astarion

-- Ability tab: bonus carousel, scores and what is left to spend.
openTab("ability", abilityPanel, bonusBase)
tick()
check(last():find("Abilities, 4 of 6, 25/27, a choice is needed", 1, true) and last():find("+2 Bonus, Strength", 1, true),
    "the ability tab says points used and that a choice is needed, then the bonus row")
cc.props.FocusedElement = strengthBase
tick()
check(last():find("tr:hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f, 10", 1, true) and last():find("10, Ability points available, 2", 1, true)
    and last():find("1 of 2", 1, true), "a score row says the score and the points left")
strength.props.Value, strengthValue.props.Text, model.props.UsedAbilityPoints = 11, "11", 26
tick()
check(last() == "11, Ability points available, 1", "raising a score says the new score and what is left")
cc.props.FocusedElement = recommendBase
tick()
check(last():find("Use Recommended", 1, true), "the recommended row")

-- Skills tab: a granted skill and a toggle.
openTab("skills", skillsPanel, athleticsBase)
tick()
check(last():find("Skills, 5 of 6, 0/2, a choice is needed", 1, true) and last():find("Athletics, +2", 1, true),
    "the skills tab counts chosen of allowed and lands on a skill")
athletics.props.Selected = true
tick()
check(last() == "selected", "A on a skill says it is now chosen")
cc.props.FocusedElement = insightBase
tick()
check(last():find("Insight, +3, selected, granted", 1, true) and not last():find("unavailable", 1, true),
    "a proficiency the background grants is said as granted")

-- The class tab's inline spell subtab.
openTab("class", nil, nil)
subTabs.props.Visibility = "Visible"
for _, item in pairs(tabs) do item.props.IsSelected = false end
spellSubtab.props.IsSelected = true
subPanel.props.Tag = "spells"
subPanel.children = { spellPanel }
cc.props.FocusedElement = emptySlot
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/subtab/classTab/subTabsSpellsList/wizardSpells/spells", "a subtab keys the page like the keyboard")
check(snapshot.title == "Cantrips, 4 of 7, a choice is needed", "the subtab counts among the tabs and says it needs a choice")
tick()
check(last():find("Cantrips, 4 of 7", 1, true) and last():find(". empty", 1, true) and not last():find("of 3", 1, true),
    "an empty chosen slot is said empty")
cc.props.FocusedElement = fireBoltButton
tick()
check(last():find("Available. Fire Bolt", 1, true) and last():find("1 of 2", 1, true), "crossing into the available spells names the group")
cc.props.FocusedElement = frostButton
tick()
check(last():find("Ray of Frost, unavailable", 1, true), "a spell the class cannot take is unavailable")
subPanel.children, subPanel.props.Tag, spellSubtab.props.IsSelected = {}, "", false
show(subTabs, false)

-- Appearance tab: rows by Tag, a slider's percent, a toggle, the grid.
openTab("appearance", nil, frecklesBase)
tick()
check(last():find("Appearance, 6 of 6", 1, true) and last():find("Freckles, 40 percent", 1, true),
    "a slider row says its percent, from the record, not the picture")
freckles.props.Value = 41
tick()
check(last() == "41 percent", "moving the slider says only the new percent")
cc.props.FocusedElement = clothesBase
tick()
check(last():find("Hide clothes, Off", 1, true), "a toggle row is a carousel of two words")
cc.props.FocusedElement = hairBase
tick()
check(last():find("Hair. Hairstyle, Hair 3, 3 of 12", 1, true), "crossing a sub-header names the group, then the row by its title")
hairList.props.SelectedItem, hairList.props.SelectedIndex, hairName.props.Text = hair4, 3, "Hair 4"
tick()
check(last() == "Hair 4, 4 of 12", "each held press says the style it committed")
-- A on the row opens the grid of styles.
show(grid, true); show(appearanceList, false)
cc.props.FocusedElement = gridItems[2]
tick()
check(last():find("Hairstyle", 1, true) and last():find("Hair 4, 2 of 2", 1, true), "the grid is titled by its row and says each style")
show(grid, false); show(appearanceList, true)
check(#driven == 0 and published == nil, "the appearance tab is never driven")

-- Naming: no focus until A; the whole page is said, and the name is typed on the keyboard.
show(gamePlayPage, false); show(namingPage, true)
cc.props.FocusedElement = nil
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/Naming" and snapshot.noGameFocus and not snapshot.focusKey, "naming is found by its visible page, not the step")
tick()
check(last() == "Enter Character Name, empty. type with the keyboard. "
    .. "Rename Character, A. Next (Choose Guardian), Y. Back, B", "the naming page is said whole, with the keyboard for the name")
model.props.CharacterName = "Tav"
tick()
check(last() == "Tav", "a name arriving from the keyboard is said")
model.props.Validity.props.Name = false
tick()
check(last() == "Invalid name", "an invalid name says so")
model.props.Validity.props.Name = true

-- Guardian page: the same appearance rows, and the hold prompt.
show(namingPage, false); show(daisyPage, true)
daisyAppearance.children = { appearanceContent }
cc.props.FocusedElement = hairBase
snapshot = assert(Host.snapshot())
check(snapshot.title == "You need a guardian. Choose one." and snapshot.focusKey == "carousel/hairStyles",
    "the guardian page is titled by the game and follows the same rows")
check(entry(snapshot, "prompt/VentureForthButton").value == "hold Y", "venture forth is a held Y")
tick()
check(last():find("You need a guardian", 1, true) and last():find("Hairstyle, Hair 4", 1, true), "the guardian page opens on its row")

-- Ready: read whole.
show(daisyPage, false); show(readyPage, true)
cc.props.FocusedElement = nil
tick()
check(last() == "Ready. Waiting for other players. Back, B", "the ready page is said whole with its prompt")
check(#driven == 0 and published == nil, "no page of the controller character creation is driven")
Nav.stop()
print("graph-follow-character: " .. checks .. " checks passed")
