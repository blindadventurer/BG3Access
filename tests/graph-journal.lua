local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
JournalGraph = assert(loadfile(root .. "/lua/a11y-graph-journal.lua"))()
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
local function button(name, label, extra)
    local object = node("ls.LSButton", { Name = name }, label and { text(label) } or {})
    for k, v in pairs(extra or {}) do object.props[k] = v end
    return object
end
local function tr(handle) return "tr:" .. handle end
local COMPLETE = "h4e934f08g52c2g4645g9b8dg61882aecfce9"
local OBJECTIVES = "hd8d98f58g7f2ag4621gbf38g92a0d26f29c2"
local now, published, queue, spoken, activated = 0, nil, {}, {}, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return tr(handle) end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true } }

-- View models, in the shape recorded in ref/bg3 Game/Journal.lua.
local function quest(title, props, objectives)
    local item = node("ls.Quest", { Title = title, IsDisabled = props.done == true, Objectives = objectives or {} })
    local view = node("ls.QuestView", { Item = item, MainItem = item, QuestIsInProgress = not props.done,
        HasPlayerSeenLastUpdate = props.seen ~= false, IsExpanded = false, SubQuestViews = props.subs or {},
        HasMapMarkers = props.markers == true })
    return view
end
local function objective(description, done, steps)
    local list = {}
    for i, step in ipairs(steps or {}) do list[i] = node("ls.QuestStep", { Description = step }) end
    return node("ls.QuestObjective", { Description = description, IsCompleted = done == true, Steps = list })
end
local cure = quest("Find a Cure", { seen = false, markers = true }, {
    objective("Find a healer", false, { "We were taken by mind flayers." }),
    objective("Talk to Nettie", true) })
local artefactSub = quest("The Strange Artefact", {}, { objective("Learn what the artefact is") })
local shadowheart = quest("Shadowheart's Secret", { subs = { artefactSub } }, { objective("Ask Shadowheart") })
local escape = quest("Escape the Nautiloid", { done = true }, { objective("We escaped.", true) })
local function category(name, views, expanded)
    return node("ls.QuestCategoryContainer", { QuestCategory = node("ls.QuestCategory", { Description = name }),
        QuestViews = views, IsExpanded = expanded })
end
local main = category("Main Quest", { cure }, true)
local companions = category("Companion Quests", { shadowheart }, true)
local finished = category("Completed Quests", { escape }, false)
local player = node("ls.JournalPlayer", { JournalItemContainers = { main, companions, finished },
    QuestsFilter = "Current", HideCompletedQuestsInCurrentList = false })
local model = node("ls.DCJournalQuests", { CurrentPlayer = player })

-- The realized tree: TreeViewItem (header with arrow and title, then its items host).
local tree = node("TreeView", { Name = "QuestsTreeView" })
local rowOf = {}
local function realize(view, owner)
    local isCategory = view.props.QuestCategory ~= nil
    local title = isCategory and text(view.props.QuestCategory.props.Description, "QuestCategoryTitle")
        or node("Control", { Name = "JournalItemTitle" }, { text(view.props.Item.props.Title, "ActiveQuestTitle") })
    local subs = isCategory and view.props.QuestViews or view.props.SubQuestViews
    local toggle = node("ls.LSToggleButton", { Name = isCategory and "QuestCategoryExpander" or "Expander",
        Visibility = #subs > 0 and "Visible" or "Collapsed" })
    toggle.view = view
    local host = node("ItemsPresenter", { Name = "TreeItemsHost", Visibility = view.props.IsExpanded and "Visible" or "Collapsed" })
    -- Journal.SidePanelTreeViewItemTemplate: a Grid holding the background, header and items host.
    local row = node("TreeViewItem", { DataContext = view, IsExpanded = view.props.IsExpanded }, { node("Grid", {},
        { node("Control", { Name = "TreeItemBackground" }), node("ContentPresenter", { Name = "PART_Header" }, { toggle, title }), host }) })
    toggle.host, rowOf[view] = host, row
    owner.children[#owner.children + 1] = row
    return row, host
end
local mainRow, mainHost = realize(main, tree)
realize(cure, mainHost)
local companionsRow, companionsHost = realize(companions, tree)
local shadowheartRow, shadowheartHost = realize(shadowheart, companionsHost)
-- "Completed Quests" lies below the viewport and is not realized yet.

local details = node("ScrollViewer", { Name = "QuestDetails" })
local function showDetails(view)
    local rows = {}
    if not view then
        rows[1] = text("h2888ba60g6f1bg4cdeg868dgf6376812822d", "NoQuestSelectedTitle")
    else
        local item = view.props.Item
        rows[#rows + 1] = text(item and item.props.Title, "QuestTitle")
        rows[#rows + 1] = text(item and item.props.IsDisabled and "h341be749gc6ceg4767gbafdg8bd1747ed1ae" or OBJECTIVES, "ObjectivesLabel")
        for _, o in ipairs(item and item.props.Objectives or {}) do
            rows[#rows + 1] = node("Grid", {}, { node("TextBlock", { Name = "QuestObjectiveTitle", Text = o.props.Description, DataContext = o }) })
            for _, step in ipairs(o.props.Steps) do rows[#rows + 1] = text(step.props.Description, "DescriptionStep") end
        end
    end
    details.children = { node("Grid", {}, rows) }
end
showDetails(nil)
local hideCompleted = node("ls.LSCheckBox", { Name = "chkHideCompleted", IsChecked = false })
local mapButton = button("btn", nil)
local close = button("CloseButtonX", nil, { CommandParameter = "CloseWidget" })
local tabs = {}
for _, name in ipairs({ "MapButton", "QuestsButton", "InspirationButton", "DialoguesButton", "TutorialsButton" }) do
    tabs[name] = button(name, nil)
end
local widget = node("ls.UIWidget", { Name = "JournalQuest", ContextName = "JournalQuests", DataContext = model }, {
    node("Control", { Name = "JournalHeader" }, { tabs.MapButton, tabs.QuestsButton, tabs.InspirationButton,
        tabs.DialoguesButton, tabs.TutorialsButton }),
    close, node("Grid", { Name = "MenuContent" }, { hideCompleted, tree, details }),
    node("StackPanel", {}, { mapButton }) })
local hud = node("ls.UIWidget", { Name = "HotBar" }, { button("EndTurn", "End turn") })
canvas.children = { hud, widget }

-- The game's bindings, as far as the journal uses them.
local function setExpanded(view, value)
    view.props.IsExpanded = value
    local row = rowOf[view]
    row.props.IsExpanded = value
    row.children[1].children[3].props.Visibility = value and "Visible" or "Collapsed"
end
local function applyHide()
    local hide = hideCompleted.props.IsChecked
    player.props.HideCompletedQuestsInCurrentList = hide
    for view, row in pairs(rowOf) do
        local item = view.props.Item
        local hidden = hide and ((item and item.props.IsDisabled)
            or (view == finished))
        row.props.Visibility = hidden and "Collapsed" or "Visible"
    end
end
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "unreadable native button Content avoided")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
local focused, clicks, sounds = nil, {}, {}
-- A TreeViewItem's IsSelected is bound to its item: SelectedItemChanged moves the
-- player's selection and the details panel.
local function select(view)
    for v, row in pairs(rowOf) do row.props.IsSelected = v == view end
    player.props.SelectedJournalItemView = view
    showDetails(view.props.Item and view or nil)
end
function Ext.Graph.FocusControl(control, container)
    focused = control
    if container and container.Type == "TreeViewItem" then select(container.props.DataContext) end
    return true
end
-- MouseLeftButtonDown on a row's template Grid plays UI_Shared_Select, then bubbles to
-- the TreeViewItem, which focuses and so selects itself.
function Ext.Graph.ClickControl(control)
    for view, row in pairs(rowOf) do
        if row.children[1] == control then
            clicks[#clicks + 1] = control
            sounds[#sounds + 1] = "UI_Shared_Select"
            select(view)
            return true
        end
    end
    return false
end
function Ext.Graph.SetControlValue() error("the graph must not set game state directly") end
local scrolled = {}
function Ext.Graph.ScrollItemIntoView(owner, item)
    scrolled[#scrolled + 1] = { owner = owner, item = item }
    if owner == tree and item == finished and not rowOf[finished] then realize(finished, tree) end
    return true
end
function Ext.Graph.Activate(o)
    if o.props.IsEnabled == false then return false end
    activated[#activated + 1] = o
    if o.view then
        local view = o.view
        setExpanded(view, not view.props.IsExpanded)
        -- Expanding realizes the children, as the items host generates its containers.
        local subs = view.props.QuestViews or view.props.SubQuestViews
        if view.props.IsExpanded then
            for _, sub in ipairs(subs) do if not rowOf[sub] then realize(sub, o.host) end end
        end
    end
    if o == hideCompleted then hideCompleted.props.IsChecked = not hideCompleted.props.IsChecked; applyHide() end
    return true
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys, ctrlKeys) published = { context = context, keys = keys, ctrlKeys = ctrlKeys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key, false, e.ctrl end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; nav.tick() end
local function key(nav, value, ctrl)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value, ctrl = ctrl }
    tick(nav)
end
local function last() return spoken[#spoken] or "" end

local mainKey, companionsKey, finishedKey = "category/Main Quest", "category/Companion Quests", "category/Completed Quests"
local cureKey = mainKey .. "/Find a Cure"
local shadowheartKey = companionsKey .. "/Shadowheart's Secret"
local subKey = shadowheartKey .. "/The Strange Artefact"
local escapeKey = finishedKey .. "/Escape the Nautiloid"

local snapshot = assert(Host.snapshot())
check(snapshot.key == "JournalQuests" and snapshot.title == tr("h2732a2b9g5ea6g4391gacd2g0a9e490740bf"),
    "the keyboard journal is a graph screen over the HUD, titled Quest Journal")
check(entry(snapshot, "tab/QuestsButton").selected and not entry(snapshot, "tab/QuestsButton").activate
    and entry(snapshot, "tab/MapButton").activate and entry(snapshot, "tab/MapButton").label == tr("h7b064d66g5d48g4f9dg93c7g020e32c40def"),
    "the journal's page buttons are tabs; Quests is the current one")
check(entry(snapshot, mainKey).expandable and entry(snapshot, mainKey).expanded == true
    and entry(snapshot, mainKey).region == mainKey, "a category is a header reporting the game's expanded state")
check(entry(snapshot, cureKey).parent == mainKey and entry(snapshot, cureKey).region == mainKey
    and entry(snapshot, cureKey).reason == "updated", "a quest sits under its category and says it was updated")
check(entry(snapshot, finishedKey) and entry(snapshot, finishedKey).expanded == false and not entry(snapshot, escapeKey),
    "a collapsed category, even an unrealized one, lists no quests")
check(entry(snapshot, shadowheartKey).expandable and entry(snapshot, shadowheartKey).expanded == false
    and not entry(snapshot, subKey), "a quest with sub-quests is itself a collapsed header")
check(entry(snapshot, "detail/1").label == tr("h2888ba60g6f1bg4cdeg868dgf6376812822d"),
    "without a selection the details say No Quest Selected")
check(entry(snapshot, "button/chkHideCompleted").role == "TickBox" and entry(snapshot, "button/chkHideCompleted").value == false,
    "Hide Completed is a checkbox with its state")
check(entry(snapshot, "button/ShowOnMap") and snapshot.back == "button/Close"
    and entry(snapshot, "button/Close").label == tr("h6fefa28bg2149g4cacga071gd95b236b2d0b"), "Show on Map and Close are actions; Escape closes")
check(snapshot.initialKey == mainKey, "without a selection focus starts on the first category")
local page = Host.tooltip(snapshot.context, cureKey)
local described = {}
for _, line in ipairs(page and page.lines or {}) do described[#described + 1] = line.text end
described = table.concat(described, " ")
check(described:find("Find a healer", 1, true) and described:find("We were taken", 1, true)
    and described:find("Talk to Nettie, " .. tr(COMPLETE), 1, true), "Space reads a quest's objectives and steps")

-- The controller journal shares the ContextName; it is followed (tests/graph-follow-menus.lua).
widget.props.Name = "JournalQuests_c"
check(not JournalGraph.keyboard({ name = "JournalQuests", object = widget }, function(o, k) return o.props[k] end),
    "the keyboard recipe never claims the controller journal")
widget.props.Name = "JournalQuest"

local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(last():find("Main Quest, expanded", 1, true), "opening announces the first category and its state")
local ctrlKeys = {}
for _, k in ipairs(published.ctrlKeys or {}) do ctrlKeys[k] = true end
check(ctrlKeys.UP and ctrlKeys.DOWN, "Ctrl+Up/Down jump between categories")
key(nav, "DOWN")
check(last():find("Find a Cure", 1, true) and last():find("updated", 1, true)
    and player.props.SelectedJournalItemView == nil and focused == nil and #sounds == 0,
    "Down only moves the cursor: the game's selection, focus and sound stay")
check(scrolled[#scrolled].owner == rowOf[main] and scrolled[#scrolled].item == cure,
    "the row under the cursor is scrolled into view through its category")
key(nav, "RETURN")
check(clicks[1] == rowOf[cure].children[1] and sounds[1] == "UI_Shared_Select"
    and player.props.SelectedJournalItemView == cure, "Enter clicks the quest's row: the game selects it with its sound")
tick(nav)
check(last() == "selected", "the new selection is announced")
snapshot = assert(Host.snapshot())
check(entry(snapshot, cureKey).selected == true, "the quest shown in the details reads selected")
check(entry(snapshot, "detail/1").label == "Find a Cure" and entry(snapshot, "detail/2").label == tr(OBJECTIVES)
    and entry(snapshot, "detail/4").label == "We were taken by mind flayers."
    and entry(snapshot, "detail/5").reason == tr(COMPLETE), "the details list the selected quest's objectives")
check(snapshot.initialKey == cureKey, "a reopened journal starts on the game's selection")
key(nav, "DOWN")
check(last():find("Companion Quests", 1, true), "Down reaches the next category")
key(nav, "DOWN")
check(last():find("Shadowheart's Secret, collapsed", 1, true), "a quest with sub-quests reads collapsed")
key(nav, "RIGHT")
check(activated[#activated] == shadowheartRow.children[1].children[2].children[1], "Right presses the quest's own arrow")
tick(nav)
check(shadowheart.props.IsExpanded == true and last() == "expanded", "the game's new state is announced")
key(nav, "RIGHT")
check(last():find("The Strange Artefact", 1, true) and player.props.SelectedJournalItemView == cure,
    "Right on an expanded quest enters its first sub-quest without selecting it")
key(nav, "LEFT")
check(last():find("Shadowheart's Secret", 1, true), "Left on a sub-quest returns to its quest")
key(nav, "RETURN")
check(player.props.SelectedJournalItemView == shadowheart and shadowheart.props.IsExpanded == true,
    "Enter on a quest with sub-quests selects it and leaves its arrow alone")
tick(nav)
local before = #scrolled
key(nav, "DOWN", true)
check(#scrolled == before + 1 and scrolled[#scrolled].owner == tree and scrolled[#scrolled].item == finished,
    "Ctrl+Down to an unrealized category brings it into view through the tree")
tick(nav)
check(last():find("Completed Quests, collapsed", 1, true) and scrolled[#scrolled].owner == tree
    and scrolled[#scrolled].item == finished and #scrolled == before + 2,
    "the realized category is announced once it exists")
key(nav, "RETURN")
tick(nav)
check(finished.props.IsExpanded == true, "Enter on a category presses its arrow")
key(nav, "RIGHT")
check(last():find("Escape the Nautiloid", 1, true) and last():find(tr(COMPLETE), 1, true),
    "a finished quest says Complete")
key(nav, "RETURN")
tick(nav)
check(player.props.SelectedJournalItemView == escape and #sounds == 3, "each Enter on a quest plays the select sound once")
key(nav, "TAB")
check(last():find(tr(OBJECTIVES), 1, true) and last():find("Escape the Nautiloid", 1, true),
    "Tab reaches the details, under the game's Objectives caption")
key(nav, "TAB")
check(last():find(tr("hf05f9babg150cg4276gbb9eg80c1e1639989"), 1, true) and last():find("off", 1, true),
    "the next stop starts on Hide Completed")
key(nav, "RETURN")
tick(nav)
check(hideCompleted.props.IsChecked == true and last():find("on", 1, true), "Enter ticks the game's checkbox")
snapshot = assert(Host.snapshot())
check(not entry(snapshot, finishedKey) and not entry(snapshot, escapeKey) and entry(snapshot, cureKey),
    "hiding completed quests removes them and categories without one in progress")
key(nav, "ESCAPE")
check(activated[#activated] == close, "Escape presses the journal's close button")
nav.stop()

-- The archived list shows only finished quests (keyboard has no switch, but the style supports it).
hideCompleted.props.Visibility = "Hidden"
player.props.QuestsFilter = "Archived"
player.props.HideCompletedQuestsInCurrentList = false
snapshot = assert(Host.snapshot())
check(not entry(snapshot, cureKey) and entry(snapshot, escapeKey) and not entry(snapshot, "button/chkHideCompleted"),
    "the archived filter keeps finished quests only; the hidden checkbox is not listed")

player.props.JournalItemContainers = {}
snapshot = assert(Host.snapshot())
check(entry(snapshot, "empty").label == "No quests", "an empty journal says so")
print("graph-journal: " .. checks .. " checks passed")
