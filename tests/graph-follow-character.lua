-- Following the game's own focus on CharacterCreation_c (CharacterCreation_c.xaml, CCLib_c.xaml), and on
-- the pages built from the same parts: CharacterLevelUp_c, CharacterRespec_c, CharacterFullRespec_c
-- and CharacterChangeAppearance_c.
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
Pad = { HUD_WIDGETS = {} }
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
-- The prompt draws its caption itself, as the game's do.
originPanel.children[3].children[1].children = { text("Play Introduction") }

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
-- The random appearance row: an unnamed caption over the game's own "index/count" (CCLib_c).
local randomBase = node("ContentControl", { Name = "base", DataContext = model }, { node("Grid", {}, {
    node("ls.LSRepeatButton", { Name = "leftBtn", BoundEvent = "UILeft" }), node("ls.LSRepeatButton", { Name = "rightBtn", BoundEvent = "UIRight" }),
    node("StackPanel", {}, { text("Random appearance"), text("1/0", "cTxt") }) }) })
local randomList = node("ListBox", { Name = "randomAppearancesCarousel" }, { randomBase })
-- "Randomise" is a plain item of the appearance list, here met as the game hands it once scrolled
-- away: straight from the list's items, no list item between. The list, scrolled down, holds more
-- elements than a carousel's dot search may walk (each slider draws a dash per step).
local randomize = node("ls.LSButton", { Name = "newRandomAppearance" }, { text("Randomise", "text") })
local filler = {}
for i = 1, 2100 do filler[i] = node("Rectangle", { Name = "dashLine" }) end
local appearanceListBox = node("ListBox", { Name = "appearanceListBox" }, {
    randomize, randomList, text("Body"), frecklesList, clothesList, text("Hair"), hairList,
    node("ListBoxItem", {}, filler) })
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
local introSaid = 0
for _, row in ipairs(snapshot.entries) do if row.label == "Play Introduction" then introSaid = introSaid + 1 end end
check(introSaid == 1, "a prompt inside a panel is one action, its caption not said again as description")
-- A carousel press turns the value and leaves the focus: said once, never again as an end of a list.
local padSerial = 0
Host.padNavPress = function() return padSerial, "DPadLeft" end
tick(); tick(); tick()
local heardBefore = #spoken
padSerial = 1
model.props.SelectedOrigin, originCarousel.props.SelectedItem, originCarousel.props.SelectedIndex = astarion, astarion, 0
originText.props.Text = "Astarion"
tick(); tick(); tick()
check(#spoken == heardBefore + 1 and last():find("^Astarion"), "a carousel press is said once, as its new value: " .. last())
padSerial = 2; tick()
model.props.SelectedOrigin, originCarousel.props.SelectedItem, originCarousel.props.SelectedIndex = karlach, karlach, 1
originText.props.Text = "Karlach"
tick(); tick(); tick()
check(#spoken == heardBefore + 2 and last():find("^Karlach"), "a value the game turns a frame after the press is said once: " .. last())
padSerial = 3; tick(); tick()
check(#spoken == heardBefore + 3 and last():find("Karlach", 1, true), "a press at the end of the carousel still says the row again")
Host.padNavPress = nil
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
check(last():find("tr:hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f, 10", 1, true) and last():find("10, ability points available, 2", 1, true)
    and last():find("1 of 2", 1, true), "a score row says the score and the points left")
strength.props.Value, strengthValue.props.Text, model.props.UsedAbilityPoints = 11, "11", 26
tick()
check(last() == "11, ability points available, 1", "raising a score says the new score and what is left")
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
local appearanceSnapshot = Host.snapshot()
check(appearanceSnapshot and entry(appearanceSnapshot, "row/Randomise")
    and not entry(appearanceSnapshot, "carousel/appearanceListBox"),
    "an item of the appearance list is a row of its own, not a carousel made of the whole list")
local randomRow = entry(assert(Host.snapshot()), "carousel/randomAppearancesCarousel")
check(randomRow and randomRow.label == "Random appearance" and randomRow.value == "1/0",
    "a carousel with an unnamed caption is named by it, not by its section")
local randomTexts = randomBase.children[1].children[3]
local drawn = randomTexts.children
randomTexts.children = { text("1/0", "cTxt"), text("2/5") }
local strayRow = entry(assert(Host.snapshot()), "carousel/randomAppearancesCarousel")
check(strayRow and strayRow.label ~= "2/5" and strayRow.label ~= "1/0",
    "a line drawn after a carousel's value never names it: " .. tostring(strayRow and strayRow.label))
-- The voice draws its caption over dots; its value is only in the model.
randomTexts.children = { text("Voice") }
randomList.props.SelectedItem = node("ls.VMVoice", { Name = "Voice 2" })
strayRow = entry(assert(Host.snapshot()), "carousel/randomAppearancesCarousel")
check(strayRow and strayRow.label == "Voice" and strayRow.value == "Voice 2",
    "a carousel that draws only its caption is named by it: " .. tostring(strayRow and strayRow.label))
-- The body type's items are declared in the XAML: shown by their number, never their x:Name.
randomList.props.Name, model.props.BodyTypeAndShape = "bodyTypeCarousel", "FemaleStrong"
randomList.props.SelectedItem = node("ListBoxItem", { Name = "femaleStrong", Content = "3" })
randomTexts.children = { text("Body type") }
strayRow = entry(assert(Host.snapshot()), "carousel/bodyTypeCarousel")
check(strayRow and tostring(strayRow.label):find("hc4f5c05bgc2feg4333ga08fg229b33c42437", 1, true)
    and tostring(strayRow.value):find("^3, feminine figure, strong"),
    "a body type is said by its number and figure, not its x:Name: " .. tostring(strayRow and strayRow.label) .. " | " .. tostring(strayRow and strayRow.value))
randomList.props.Name, randomList.props.SelectedItem, model.props.BodyTypeAndShape = "randomAppearancesCarousel", nil, nil
randomTexts.children = drawn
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

-- The other pages built from CCLib_c: level-up, respec, full respec and the appearance page.
-- Their tab bars are dots (gameplayTabTemplate), so nothing in a tab is a word.
local function dot(name, tag, extra, children)
    local props = { Name = name, Tag = tag }
    for k, v in pairs(extra or {}) do props[k] = v end
    local kids = { node("Image", { Name = "tabDot" }) }
    for _, child in ipairs(children or {}) do kids[#kids + 1] = child end
    return node("ListBoxItem", props, kids)
end
local function worded(name, caption, event, extra)
    local props = { Name = name, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props, { node("ls.LSNineSliceImage", { Name = "bg" }, { text(caption, "text") }) })
end

-- CharacterLevelUp_c: the levelUp grid, a sequence of dots, Continue, the held Accept and Exit.
local outFireBolt = node("ls.VMSpellReference", { Spell = fireBolt })
local lvModel = node("ls.DCCharacterLevelUp", { IsLevelUpComplete = false,
    ClassProgressionDetails = node("ls.VMProgressionDetails", { OutSpellReplacement = outFireBolt,
        InSpellReplacement = node("ls.VMSpellReference", {}) }) })
local lvSelector = node("ls.VMSpellSelector", { Id = "wizardLevel2", Title = "Wizard Spells", IsComplete = false })
local lvSubtab = node("ListBoxItem", { DataContext = lvSelector }, { node("Image", { Name = "dot" }) })
local lvTabs = {
    levelup = dot("levelupTab", "levelup", { IsSelected = true }),
    class = dot("classTab", "class", { Visibility = "Collapsed" }),
    feat = dot("featTab", "feat"),
    replace = dot("spellReplaceTab", "spellreplace", nil, { node("StackPanel", { Name = "subTabs" }, {
        node("ListBox", { Name = "subTabsSpellsList" }, { lvSubtab }) }) }),
}
local lvTabList = node("ListBox", { Name = "gameplayTabs", Tag = "levelup" },
    { lvTabs.levelup, lvTabs.class, lvTabs.feat, lvTabs.replace })
local hitPoints = feature("Hit Points", "Increase")
local levelPanel = node("DockPanel", {}, { text("Level 2", "classPanelTitleText"),
    node("ItemsControl", {}, { node("ContentPresenter", {}, { hitPoints }) }) })
local outSpell = node("ls.LSButton", { Name = "outSpell" }, { node("Rectangle") })
local inSpell = node("ls.LSButton", { Name = "inSpell" }, { node("Rectangle") })
local replacePanel = node("StackPanel", {}, { text("Replace a spell you know"),
    node("StackPanel", { Name = "replaceSummary" }, { text("Replace"), outSpell, text("With"), inSpell }) })
local lvGameplayPanel = node("Control", { Name = "gameplayPanel" }, { levelPanel })
local lvSubPanel = node("ContentControl", { Name = "gameplaySubPanel", Tag = "" })
local ventureForth = node("ls.LSNineSliceImage", { Name = "ventureForthButton", Visibility = "Collapsed" },
    { node("ls.LSButton", { Tag = "Accept" }) })
local levelUpWidget = node("ls.UIWidget", { Name = "CharacterLevelUp_c", ContextName = "CharacterLevelUp", DataContext = lvModel }, {
    node("Control", { Name = "levelUpControl" }, { node("Grid", { Name = "levelUp" }, {
        node("Grid", { Name = "leftSidePanels" }, { lvSubPanel, lvGameplayPanel }),
        node("Grid", { Name = "tabNavigation" }, { node("StackPanel", {}, {
            worded("nextButton", "Continue", "UIDelete"), ventureForth, lvTabList }) }),
        node("StackPanel", { Name = "bottomControls" }, { node("ContentControl", { Name = "bottomButtons" }, {
            prompt("CancelLevelUpButton", "Exit", nil) }) }) }) }) })
spoken, driven, published = {}, {}, nil
canvas.children = { levelUpWidget }
levelUpWidget.props.FocusedElement = hitPoints
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "CharacterLevelUp/levelupTab/", "the controller level-up is followed, keyed as its own screen")
check(snapshot.title == "New level, 1 of 4", "a dot is named by its step, a selector dot counts, a collapsed tab does not: " .. tostring(snapshot.title))
check(entry(snapshot, "tab/featTab").label == "tr:h86926dd9g4332g4ae2g9954g29f5fb4b7b26", "the feat step has the game's word")
check(snapshot.focusKey == "row/Hit Points", "the game's focus on a feature of the new level")
check(entry(snapshot, "prompt/nextButton").label == "Continue" and entry(snapshot, "prompt/nextButton").value == "Y",
    "Continue is read from its own template, with its pad button")
check(entry(snapshot, "prompt/CancelLevelUpButton").value == "hold B", "Exit is a held B")
check(not entry(snapshot, "prompt/ventureForthButton") and not entry(snapshot, "levelup/complete"),
    "Accept is not offered before the last step, nor is the level-up said finished")
for _, e in ipairs(snapshot.entries) do check(not e.activate, "nothing on the level-up is pressed by the graph: " .. e.key) end
tick()
check(last():find("New level, 1 of 4", 1, true) and last():find("Hit Points, Increase", 1, true),
    "opening says the step, then the row under the game's focus: " .. last())
-- What the level gives (animatedLevelUpItems): each item says its own text, never the heading
-- above the list (2026-12-03: three items in a row said "You gain the following:").
local hpGain = node("ContentControl", { Name = "base" }, { text("Hit Points"), text("8"), text("15") })
levelPanel.children[#levelPanel.children + 1] = text("You gain the following:")
levelPanel.children[#levelPanel.children + 1] = node("ListBox", { Name = "animatedLevelUpItems" },
    { node("ListBoxItem", {}, { hpGain }) })
levelUpWidget.props.FocusedElement = hpGain
snapshot = assert(Host.snapshot())
check(entry(snapshot, snapshot.focusKey).label == "Hit Points" and entry(snapshot, snapshot.focusKey).value == "8, 15",
    "a gained item is its own text: " .. tostring(entry(snapshot, snapshot.focusKey).label))
tick()
check(last():find("Hit Points, 8, 15", 1, true) and not last():find("You gain", 1, true), "and is said so: " .. last())
-- A feature's card is the one the game opened on the focused row (ManagedTooltip), not the
-- model's description, which keeps its arguments unfilled (2026-12-03, tooltip-miss-3: "No
-- tooltip" on the pad for Evocation Savant while the card stood open and full).
local savantModel = node("ls.VMFeatureBoost", { Description = "Costs [1] gold per spell level." })
local savant = node("ContentControl", { Name = "base", DataContext = savantModel }, { text("Evocation Savant") })
savant.props.ToolTip = node("ls.LSTooltip", { IsOpen = true, PlacementTarget = savant, Content = savantModel,
    DataContext = savantModel }, { node("StackPanel", {}, { text("Evocation Savant"),
    text("Copying Evocation spells costs half the gold (25 gold per spell level).") }) })
levelPanel.children[#levelPanel.children].children[1].children[2] = savant
levelUpWidget.props.FocusedElement = savant
snapshot = assert(Host.snapshot())
local savantTip = Host.tooltip(snapshot.context, "row/Evocation Savant")
check(savantTip and savantTip.lines[1].text == "Copying Evocation spells costs half the gold (25 gold per spell level).",
    "a level-up feature on the pad reads the card the game opened")
-- The game opens a spell selector: the strip loses its selection to the dot of the selector.
for _, item in pairs(lvTabs) do item.props.IsSelected = false end
lvSubtab.props.IsSelected = true
lvSubPanel.props.Tag, lvSubPanel.children = "spells", { spellPanel }
lvGameplayPanel.children = {}
levelUpWidget.props.FocusedElement = emptySlot
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterLevelUp/subtab/spellReplaceTab/subTabsSpellsList/wizardLevel2/spells"
    and snapshot.title == "Wizard Spells, 4 of 4, a choice is needed", "a selector's dot is named by its own title: " .. snapshot.title)
tick()
check(last():find("Wizard Spells, 4 of 4", 1, true) and last():find("empty", 1, true), "the selector's first slot is said")
-- Spell replacement: the spell going out and the one coming in, under their headings.
lvSubtab.props.IsSelected, lvSubPanel.children, lvSubPanel.props.Tag = false, {}, ""
lvTabs.replace.props.IsSelected = true
lvGameplayPanel.children = { replacePanel }
levelUpWidget.props.FocusedElement = outSpell
snapshot = assert(Host.snapshot())
check(entry(snapshot, "replace/outSpell").label == "Replace" and entry(snapshot, "replace/outSpell").value == "Fire Bolt",
    "the spell going out is named from the model under its heading")
check(entry(snapshot, "replace/inSpell").value == "empty" and snapshot.focusKey == "replace/outSpell", "nothing chosen to come in yet")
tick()
check(last():find("Spell replacement, 3 of 4", 1, true) and last():find("Replace, Fire Bolt", 1, true), "the replacement step and its spell")
-- The last step: Accept appears, held Y, and the model says every choice is made.
show(ventureForth, true)
lvModel.props.IsLevelUpComplete = true
snapshot = assert(Host.snapshot())
check(entry(snapshot, "prompt/ventureForthButton").label == "Accept" and entry(snapshot, "prompt/ventureForthButton").value == "hold Y",
    "Accept is a held Y")
check(entry(snapshot, "levelup/complete"), "a finished level-up says so, as on the keyboard")
check(#driven == 0 and published == nil, "the controller level-up is never driven")
-- A spell button's card (CCSpellRefTooltip, shared by every spell button): the pad builds it itself
-- when its cursor lands, placed on something other than the button and bound to the button's data,
-- whole within 0.4 s and kept (2026-12-03, tooltip-watch-1..3: Ice Knife's damage, dice, save and
-- description). The reader reads it where it stands. Taking it over closed it and lost its data:
-- "No tooltip" on every spell.
local spellCard = node("ls.LSTooltip", { IsOpen = true, PlacementTarget = node("ContentPresenter"),
    DataContext = fireBoltButton.props.DataContext, Content = fireBolt },
    { node("StackPanel", {}, { text("Fire Bolt"), text("Hurl a mote of fire.") }) })
fireBoltButton.props.ToolTip = spellCard
for _, item in pairs(lvTabs) do item.props.IsSelected = false end
lvSubtab.props.IsSelected = true
lvSubPanel.props.Tag, lvSubPanel.children = "spells", { spellPanel }
levelUpWidget.props.FocusedElement = fireBoltButton
snapshot = assert(Host.snapshot())
local before = #driven
local card = Host.tooltip(snapshot.context, snapshot.focusKey)
check(card and card.lines[#card.lines].text == "Hurl a mote of fire.",
    "a spell's card, built by the game for the cursor, is read where it stands")
check(#driven == before, "and nothing of it is set: the game's card is not taken over")
fireBoltButton.props.ToolTip = nil

-- CharacterRespec_c (ContextName CharacterCreation): a gamePlayPage of dots ending on the name.
local respecModel = node("ls.DCCharacterCreation", { CharacterName = "Tav", SelectedClass = node("ls.VMClass", { Name = "Wizard" }) })
local respecTabs = { class = dot("classTab", "class", { IsSelected = true }), ability = dot("abilityTab", "ability"),
    naming = dot("namingTab", "naming") }
local respecConfirm = worded("confirmButton", "Confirm", "UIDelete")
local respecNaming = node("Control", { Name = "namingBackground" })
local respecGameplay = node("Control", { Name = "gameplayPanel" }, { node("DockPanel", {}, { (carousel("classCarousel", {}, 1, "Wizard")) }) })
local respec = node("ls.UIWidget", { Name = "CharacterRespec_c", ContextName = "CharacterCreation", DataContext = respecModel }, {
    node("Control", { Name = "gamePlayPage" }, {
        node("Grid", { Name = "leftSidePanels" }, { node("ContentControl", { Name = "gameplaySubPanel", Tag = "" }), respecGameplay }),
        respecNaming,
        node("Grid", { Name = "tabNavigation" }, { worded("nextButton", "Continue", "UIDelete"),
            node("ListBox", { Name = "gameplayTabs" }, { respecTabs.class, respecTabs.ability, respecTabs.naming }) }),
        node("Control", { Name = "bottomButtons" }, { prompt("backButton", "Back", "UICancel") }) }) })
canvas.children = { respec }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "CharacterRespec/classTab/" and snapshot.title == "tr:h4d0d00cfg4edeg42c3gaa4agcc3908351b8d, 1 of 3"
    or false, "the controller respec is followed from its class step: " .. tostring(snapshot.title))
check(entry(snapshot, "prompt/backButton").value == "B", "Back is the game's B")
-- The last step holds no focus: the name is in the title, Confirm is the pressed Y.
respecTabs.class.props.IsSelected, respecTabs.naming.props.IsSelected = false, true
respecGameplay.props.Visibility = "Collapsed"
respecNaming.children = { node("Grid", {}, { text("Tav", "characterName"), respecConfirm }) }
respec.props.FocusedElement = nil
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterRespec/namingTab/" and snapshot.title == "tr:h86ac5591g3822g45f1ga6d1gd39367a8481d, 3 of 3, Tav",
    "the naming step says the name: " .. tostring(snapshot.title))
check(entry(snapshot, "prompt/confirmButton").label == "Confirm" and entry(snapshot, "prompt/confirmButton").value == "Y",
    "respec's Confirm is read from its template and is pressed, not held")
tick()
check(last():find("3 of 3, Tav", 1, true), "arriving on the name says it")
check(#driven == 0 and published == nil, "the controller respec is never driven")

-- CharacterFullRespec_c keeps its own ContextName, which the keyboard page's generic panel
-- answers to; on the pad it is creation's parts again and the character adapter reads it.
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
local fullModel = node("ls.DCCharacterFullRespec", { SelectedSubClass = node("ls.VMClass", { Name = "Evocation" }) })
local fullRespec = node("ls.UIWidget", { Name = "CharacterFullRespec_c", ContextName = "CharacterFullRespec", DataContext = fullModel }, {
    node("Grid", { Name = "fullRespec" }, {
        node("Grid", { Name = "leftSidePanels" }, { node("ContentControl", { Name = "gameplaySubPanel", Tag = "" }),
            node("Control", { Name = "gameplayPanel" }, { node("DockPanel", {}, { (carousel("subclassCarousel", {}, 1, "Evocation")) }) }) }),
        node("Grid", { Name = "tabNavigation" }, { worded("nextButton", "Continue", "UIDelete"),
            node("ListBox", { Name = "gameplayTabs", Tag = "levelup" }, { dot("subClassTab", "subclass", { IsSelected = true }),
                dot("spellPrepTab", "spellprep", { Visibility = "Collapsed" }) }) }) }) })
canvas.children = { fullRespec }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "CharacterFullRespec/subClassTab/"
    and snapshot.title == "tr:h1e67bc9cg0f53g4218g8ce8geb6a6636f141, 1 of 1",
    "the controller full respec is followed by the character adapter, not the keyboard's panel: " .. tostring(snapshot.key))
check(entry(snapshot, "prompt/nextButton").value == "Y", "its Continue is the game's Y")
local keyboardFull = node("ls.UIWidget", { Name = "CharacterFullRespec", ContextName = "CharacterFullRespec", DataContext = fullModel },
    { node("Grid", { Name = "fullRespec" }, { node("ls.LSButton", { Name = "finishFullRespec" }, { text("Finish") }) }) })
canvas.children = { keyboardFull }
Ext.Graph.IsKeyboardMode, Ext.Graph.CanOwnInput = function() return true end, function() return true end
snapshot = assert(Host.snapshot())
check(not snapshot.follow and snapshot.title == "Full respec", "the keyboard full respec is still the generic panel's")
Ext.Graph.IsKeyboardMode, Ext.Graph.CanOwnInput = function() return false end, function() return false end

-- CharacterChangeAppearance_c: creation's appearance panel and two held prompts.
local changeLook = node("ls.UIWidget", { Name = "CharacterChangeAppearance_c", ContextName = "CharacterCreation", DataContext = model }, {
    node("Grid", {}, { node("Control", { Name = "appearancePanel" }, { appearanceContent }),
        node("ContentControl", {}, { prompt("confirmButton", "Confirm", nil) }),
        node("StackPanel", {}, { node("Control", { Name = "bottomButtons" }, { prompt("ToggleTooltips", "Tooltips", "UIShowInfo") }),
            prompt("CancelButton", "Exit", nil) }) }) })
canvas.children = { changeLook }
changeLook.props.FocusedElement = hairBase
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "CharacterChangeAppearance/appearance"
    and snapshot.title == "tr:h261cce55g1d1eg4c09g9675ge5c1be13e820", "the appearance page is followed and titled Appearance")
check(snapshot.focusKey == "carousel/hairStyles", "its rows are creation's appearance rows")
check(entry(snapshot, "prompt/confirmButton").value == "hold Y" and entry(snapshot, "prompt/CancelButton").value == "hold B",
    "Confirm is a held Y and Exit a held B")
tick()
check(last():find("Hairstyle, Hair 4", 1, true), "arriving says the row under the game's focus: " .. last())
check(#driven == 0 and published == nil, "the appearance page is never driven")
Nav.stop()
print("graph-follow-character: " .. checks .. " checks passed")
