-- Keyboard quest journal, from the installed Game.pak:
--   JournalQuests.xaml  x:Name JournalQuest, ContextName JournalQuests, ls:DCJournalQuests.
--     JournalHeader (JournalTemplates.xaml)  MapButton, QuestsButton, InspirationButton,
--                         DialoguesButton, TutorialsButton: CustomEvent ToggleJournal*; the
--                         current page's button has a null Command.
--     CloseButtonX        CustomEvent CloseWidget (UICancel).
--     chkHideCompleted    CurrentPlayer.HideCompletedQuestsInCurrentList; shown for the
--                         Current filter only.
--     TreeView QuestsTreeView  ItemsSource CurrentPlayer.JournalItemContainers: one
--                         QuestCategoryContainer per category (QuestCategory.Description,
--                         QuestViews, IsExpanded, IsSelected), each QuestView with Item
--                         (Title, IsDisabled), HasPlayerSeenLastUpdate, IsExpanded, IsSelected
--                         and SubQuestViews. Its arrows QuestCategoryExpander / Expander are
--                         TwoWay with the TreeViewItem's IsExpanded; Click also runs
--                         ToggleJournalExpander. The item style binds IsSelected, and
--                         SelectedItemChanged runs QuestsTreeViewSelectionChanged.
--     QuestDetails        the selected item: QuestTitle, ObjectivesLabel ("Quest Completed!"
--                         for a disabled item), QuestObjectiveTitle per objective (IsCompleted)
--                         and DescriptionStep per step.
--     btn                 Show on Map (ShowQuestOnMap), shown when the quest has map markers.
-- Controller page JournalQuests_c.xaml (x:Name JournalQuests_c, the same ContextName and model),
-- followed: the game drives it. Each tree row is one LSToggleButton ExpanderButton, both focus
-- target and arrow; the widget's FocusedElement.DataContext is the game's cursor, and its change
-- runs QuestsTreeViewSelectionChanged. Grid SidePanel shows the focused quest's ObjectivesList,
-- whose objectives are ExpanderButtons too (A shows their steps). Tabs are the carousel ListBox
-- Root (TabQuests...), the buttons prompts in ButtonHints. Hide Completed hides only finished
-- main quests there, and the Archived filter does not exist.
-- The tree virtualizes, so its order and expansion come from the view models (facts checked
-- in ref/bg3 Game/Journal.lua, 2026-09-24); realized TreeViewItems are used to select and
-- toggle, as a click does.
-- Sounds (JournalTemplates.xaml): a row's template Grid plays UI_Shared_Select on
-- MouseLeftButtonDown; the expander arrows are plain ToggleButtons and play nothing; the
-- buttons and the checkbox carry their own SoundID, which Activate plays; the widget plays
-- its open and close sounds itself.
local M = {}
M.WIDGETS = { JournalQuests = true }
M.NAME = "JournalQuest"

local TITLE = "h2732a2b9g5ea6g4391gacd2g0a9e490740bf"
local COMPLETE = "h4e934f08g52c2g4645g9b8dg61882aecfce9"
local OBJECTIVES = "hd8d98f58g7f2ag4621gbf38g92a0d26f29c2"
local NO_QUEST = "h2888ba60g6f1bg4cdeg868dgf6376812822d"
local ACTIONS = "h1988a9a5g8b63g4d67gb237ga5ec8f73f748"
local HIDE_COMPLETED = "hf05f9babg150cg4276gbb9eg80c1e1639989"
local SHOW_ON_MAP = "ha14c2ef4gbeffg4617g8b3cg77e7a637f94b"
-- The X is an icon; this is the journal's own Close caption (JournalDialogues_c.xaml).
local CLOSE = "h6fefa28bg2149g4cacga071gd95b236b2d0b"
local TABS = {
    { name = "MapButton", handle = "h7b064d66g5d48g4f9dg93c7g020e32c40def" },
    { name = "QuestsButton", handle = "h70f42b48g6d94g4fadga21egd28627f404d6", current = true },
    { name = "InspirationButton", handle = "hccf10b5eg7400g48beg8523gb20b5431dd4d" },
    { name = "DialoguesButton", handle = "hc610c4aeg0285g4e2agbc31g4bb458c1c7b3" },
    { name = "TutorialsButton", handle = "h20907681g950fg42f3g844fg251c11592d4d" },
}
local TAB = {}
for i, tab in ipairs(TABS) do TAB[tab.name] = i end
local TOGGLES = { QuestCategoryExpander = true, Expander = true }
M.CONTROLLER = { JournalQuests_c = true }
-- The controller carousel's tabs and prompts, under the keyboard twin's keys where they match.
local CONTROLLER_TABS = { TabQuests = "QuestsButton", TabInspiration = "InspirationButton",
    TabDialogues = "DialoguesButton", TabTutorials = "TutorialsButton" }
local CONTROLLER_PROMPTS = { ExpandBtn = "ExpandBtn", ShowOnMapBtn = "ShowOnMap", SelectBtn = "SelectBtn",
    CompletedBtn = "chkHideCompleted", CloseBtn = "Close", BackBtn = "BackBtn" }

function M.keyboard(widget, read)
    return M.WIDGETS[widget.name] == true and read(widget.object, "Name") == M.NAME
end

function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local S = {}
    local function id(object) return tostring(object) end
    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 4096 then error("Journal list limit exceeded") end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    local function enum(value)
        if value == nil then return nil end
        return tostring(value):match("([%w_]+)$")
    end
    local function item(view) return read(view, "Item") or read(view, "Quest") end

    -- What Space reads for any quest, selected or not: its objectives and their steps.
    local function describe(entry)
        local lines = {}
        local objectives = list(entry, "Objectives")
        if #objectives == 0 then
            for _, step in ipairs(list(entry, "Steps")) do lines[#lines + 1] = text(read(step, "Description")) end
        end
        for _, objective in ipairs(objectives) do
            local line = text(read(objective, "Description"))
            if line and read(objective, "IsCompleted") == true then
                line = host.format("JournalObjectiveDone", "%s, %s", line, text(COMPLETE) or "Complete")
            end
            lines[#lines + 1] = line
            for _, step in ipairs(list(objective, "Steps")) do lines[#lines + 1] = text(read(step, "Description")) end
        end
        local out = {}
        for _, line in ipairs(lines) do if line then out[#out + 1] = line end end
        return #out > 0 and table.concat(out, "\n") or nil
    end

    function S.inspect(widget)
        local root = widget.object
        local controller = M.CONTROLLER[tostring(read(root, "Name") or "")] == true
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        if not player then return nil, "journal model unavailable" end
        local selected = read(player, "SelectedJournalItemView")
        selected = selected and id(selected)
        local filter = enum(read(player, "QuestsFilter")) or "Current"

        -- Realized rows (by their view model) and the screen's own controls, visible only.
        local rows, owners, tree = {}, {}, nil
        local tabs, details, buttons = {}, {}, {}
        local inDetails = {}
        local padTabs, prompts, objectives, inSide = {}, {}, {}, {}
        walk(root, function(object, _, parent)
            local kind, name = class(object), read(object, "Name")
            local owner = parent and owners[id(parent)]
            if parent and inDetails[id(parent)] then inDetails[id(object)] = true end
            if controller then
                if parent and inSide[id(parent)] then inSide[id(object)] = true end
                if name == "SidePanel" then inSide[id(object)] = true end
                if inSide[id(object)] and name == "ExpanderButton" then
                    objectives[#objectives + 1] = { control = object, model = read(object, "DataContext") }
                    return true
                end
                if CONTROLLER_TABS[name] and kind:find("ListBoxItem", 1, true) then
                    padTabs[#padTabs + 1] = { name = name, object = object }
                    return true
                end
                if CONTROLLER_PROMPTS[name] and kind:find("Button", 1, true) then
                    prompts[#prompts + 1] = { name = name, object = object }
                    return true
                end
            end
            if name == "QuestsTreeView" then tree = object end
            if kind:find("TreeViewItem", 1, true) then
                local view = read(object, "DataContext")
                if view then
                    owner = { container = object }
                    rows[id(view)] = owner
                end
            end
            if owner then
                owners[id(object)] = owner
                -- The template root, which carries the row's click sound.
                if not owner.grid and parent and id(parent) == id(owner.container) and kind:find("Grid", 1, true) then
                    owner.grid = object
                end
                if (TOGGLES[name] or (controller and name == "ExpanderButton")) and not owner.toggle then
                    owner.toggle = object; return true
                end
                return
            end
            if name == "QuestDetails" then inDetails[id(object)] = true; return end
            if inDetails[id(object)] then
                if name == "QuestTitle" or name == "NoQuestSelectedTitle" or name == "ObjectivesLabel"
                    or name == "QuestObjectiveTitle" or name == "DescriptionStep" then
                    details[#details + 1] = { name = name, object = object }
                    return true
                end
                return
            end
            if TAB[name] then tabs[TAB[name]] = object; return true end
            if name == "chkHideCompleted" or name == "btn" or name == "CloseButtonX" then
                buttons[name] = object
                return true
            end
        end, 20000, 96)

        local snapshot = { key = "JournalQuests", title = text(TITLE) or host.translate("Journal", "Journal"),
            entries = {},
            stopTitles = { objectives = text(OBJECTIVES), actions = text(ACTIONS) },
            -- Selection, scrolling and expansion change the tree, not the screen.
            context = widget.name .. ":" .. id(root) .. ":" .. id(model) }
        local bindings, used = {}, {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = row.speechRole or false
            if row.enabled == nil then row.enabled = true end
            if used[row.key] then
                local n = 2
                while used[row.key .. "/" .. n] do n = n + 1 end
                row.key = row.key .. "/" .. n
            end
            used[row.key] = true
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            return row.key
        end

        for i, tab in ipairs(TABS) do
            local control = tabs[i]
            if control then
                add({ key = "tab/" .. tab.name, label = text(tab.handle) or host.label(control) or tab.name,
                    stop = "tabs", selected = tab.current or nil, activate = not tab.current },
                    { control = control })
            end
        end
        -- The bumpers turn the carousel; the game's selected item is the page.
        for _, tab in ipairs(padTabs) do
            local label = host.label(tab.object)
            if label then
                add({ key = "tab/" .. CONTROLLER_TABS[tab.name], label = label, stop = "tabs",
                    selected = read(tab.object, "IsSelected") == true or nil, activate = false }, { control = tab.object })
            end
        end

        -- The tree. Filters mirror the item style: the Archived list shows only finished
        -- quests; Hide Completed removes finished quests and categories with none in progress.
        local hide = read(player, "HideCompletedQuestsInCurrentList") == true
        local function hidden(view)
            local entry = item(view)
            if controller then
                return hide and entry ~= nil and read(entry, "IsDisabled") == true and read(entry, "IsMainQuest") == true
            end
            if filter == "Archived" then
                local main = read(view, "MainItem")
                if main and read(main, "IsDisabled") == false then return true end
            end
            return filter == "Current" and hide and entry ~= nil and read(entry, "IsDisabled") == true
        end
        local function shown(views)
            local out = {}
            for _, view in ipairs(views) do if not hidden(view) then out[#out + 1] = view end end
            return out
        end
        local function expanded(view)
            local row = rows[id(view)]
            local value = read(view, "IsExpanded")
            if value == nil and row then value = read(row.container, "IsExpanded") end
            return value == true
        end
        local firstKey
        local byView = {}
        local function quest(view, parentKey, region, chain)
            local entry = item(view)
            local title = entry and text(read(entry, "Title"))
            local row = rows[id(view)]
            if not title and row then title = host.label(row.container) end
            title = title or host.translate("h5368bfb7gdda6g4741ga792g7b15940764d2", "Quest")
            local states = {}
            if entry and read(entry, "IsDisabled") == true then states[#states + 1] = text(COMPLETE) end
            if read(view, "HasPlayerSeenLastUpdate") == false then
                states[#states + 1] = host.translate("JournalUpdated", "updated")
            end
            local subs = shown(list(view, "SubQuestViews"))
            local open = #subs > 0 and expanded(view)
            local path = { table.unpack(chain) }
            path[#path + 1] = view
            local header = #subs > 0
            -- Enter shows the quest in the right panel; Right/Left open and close its sub-quests.
            -- On the pad the selection is the cursor itself: never said as "selected".
            local fields = { key = parentKey .. "/" .. title, label = title, stop = "quests", region = region,
                parent = parentKey, activate = not controller, selected = not controller and selected == id(view) or nil,
                reason = #states > 0 and table.concat(states, ", ") or nil }
            if header then fields.expandable, fields.expanded = true, open end
            local key = add(fields,
                { journal = true, quest = true, view = view, chain = path, rows = rows, tree = tree,
                  toggle = row and row.toggle, description = entry and describe(entry) })
            if selected == id(view) then snapshot.initialKey = key end
            byView[id(view)] = key
            if open then for _, sub in ipairs(subs) do quest(sub, key, region, path) end end
        end
        for _, category in ipairs(list(player, "JournalItemContainers")) do
            local views = list(category, "QuestViews")
            local active = 0
            for _, view in ipairs(views) do if read(view, "QuestIsInProgress") == true then active = active + 1 end end
            if not (hide and active == 0) then
                local row = rows[id(category)]
                local name = text(read(read(category, "QuestCategory"), "Description"))
                    or (row and host.label(row.container)) or host.translate("JournalCategory", "Category")
                local visible = shown(views)
                local open = expanded(category)
                -- Each category is a zone headed by itself: Ctrl+Up/Down jumps between them.
                local header = { key = "category/" .. name, label = name, stop = "quests", expandable = true,
                    expanded = open, activate = not controller and row ~= nil and row.toggle ~= nil }
                local key = add(header, { journal = true, view = category, chain = { category }, rows = rows,
                    tree = tree, toggle = row and row.toggle })
                header.region = key
                firstKey = firstKey or key
                if selected == id(category) then snapshot.initialKey = key end
                byView[id(category)] = key
                if open then for _, view in ipairs(visible) do quest(view, key, key, { category }) end end
            end
        end
        if not firstKey then
            add({ key = "empty", label = host.translate("JournalEmpty", "No quests"), stop = "quests", role = "Text" },
                { passive = true, control = tree or root })
        end

        -- The selected quest as the right panel draws it.
        for i, detail in ipairs(details) do
            local line = host.renderedText(detail.object)
            if line then
                local done = detail.name == "QuestObjectiveTitle"
                    and read(read(detail.object, "DataContext"), "IsCompleted") == true
                add({ key = "detail/" .. i, label = line, stop = "objectives", role = "Text",
                    reason = done and text(COMPLETE) or nil },
                    { passive = true, control = detail.object })
            end
        end
        -- The side panel's objectives as the game draws them for the focused quest. A shows an
        -- objective's steps; they are said with it while shown.
        for i, objective in ipairs(objectives) do
            local line = text(read(objective.model, "Description")) or host.label(objective.control)
            if line then
                local states, steps = {}, {}
                if read(objective.model, "IsCompleted") == true then states[#states + 1] = text(COMPLETE) end
                for _, step in ipairs(list(objective.model, "Steps")) do steps[#steps + 1] = text(read(step, "Description")) end
                local open = read(objective.control, "IsChecked") == true
                if open then for _, step in ipairs(steps) do states[#states + 1] = step end end
                local key = add({ key = "objective/" .. i, label = line, stop = "objectives", role = "Text",
                    expandable = #steps > 0 or nil, expanded = #steps > 0 and open or nil, activate = false,
                    reason = #states > 0 and table.concat(states, ", ") or nil },
                    { passive = true, control = objective.control,
                      description = #steps > 0 and table.concat(steps, "\n") or nil })
                if objective.model then byView[id(objective.model)] = key end
            end
        end
        if not controller and not selected and #details == 0 then
            add({ key = "detail/none", label = text(NO_QUEST) or "No quest selected", stop = "objectives", role = "Text" },
                { passive = true, control = root })
        end

        local check = buttons.chkHideCompleted
        if check then
            add({ key = "button/chkHideCompleted", label = text(HIDE_COMPLETED) or host.label(check) or "Hide completed",
                role = "TickBox", speechRole = true, value = read(check, "IsChecked") == true, stop = "actions",
                activate = true, enabled = read(check, "IsEnabled") ~= false }, { control = check })
        end
        if buttons.btn then
            add({ key = "button/ShowOnMap", label = text(SHOW_ON_MAP) or host.label(buttons.btn) or "Show on map",
                stop = "actions", activate = true, enabled = read(buttons.btn, "IsEnabled") ~= false },
                { control = buttons.btn })
        end
        if buttons.CloseButtonX then
            snapshot.back = add({ key = "button/Close", label = text(CLOSE) or "Close", stop = "actions",
                activate = true }, { control = buttons.CloseButtonX })
        end
        -- A prompt is pressed on the pad, never by the graph: its caption and its button.
        for _, prompt in ipairs(prompts) do
            local label = host.label(prompt.object)
            if label and label:match("%S") then
                local pad = host.promptValue(prompt.object)
                local key = add({ key = "button/" .. CONTROLLER_PROMPTS[prompt.name], label = label, value = pad,
                    stop = "actions", activate = false }, { passive = true, control = prompt.object })
                if prompt.name == "CloseBtn" then snapshot.back = key end
            end
        end
        snapshot.initialKey = snapshot.initialKey or firstKey or snapshot.entries[1].key
        if controller then
            -- The game's cursor: the focused element's view model, a tree row or an objective.
            local focused = read(root, "FocusedElement")
            local key = focused and byView[id(read(focused, "DataContext"))]
            if key then snapshot.focusKey, snapshot.focusSource = key, "FocusedElement"
            elseif selected and byView[selected] then
                snapshot.focusKey, snapshot.focusSource = byView[selected], "SelectedJournalItemView"
            end
            snapshot.noGameFocus = true
        end
        -- The list changes when the player acts or the game's focus moves; a quest the story
        -- updates while the journal is open is heard at the host's one-second reread.
        snapshot.settled = true
        return snapshot, bindings
    end

    -- The arrows move only the reader's cursor: the row is scrolled into view (realized
    -- through its nearest realized owner, the tree or the parent's TreeViewItem) and the
    -- game's selection stays. Enter on a quest clicks its row: the template's
    -- UI_Shared_Select plays and the TreeViewItem selects itself, whose IsSelected binding
    -- moves the game's selection and the right panel. Right/Left, and Enter on a category,
    -- press the row's own arrow; nothing else expands or collapses.
    function S.perform(binding, action, previous)
        local api = host.api()
        local function row(view) return binding.rows[id(view)] end
        if action == "focus" then
            local owner = binding.tree
            for _, view in ipairs(binding.chain) do
                local realized = row(view)
                if not realized or view == binding.view then
                    if not owner or not api.ScrollItemIntoView(owner, view) then return false end
                    if not realized then return false, "pending" end
                    return true
                end
                owner = realized.container
            end
            return false
        end
        if action == "activate" and binding.quest then
            local target = row(binding.view)
            if not target or read(target.container, "IsEnabled") == false then return false end
            if target.grid and api.ClickControl then api.ClickControl(target.grid) end
            if read(target.container, "IsSelected") == true then return true end
            -- The click did not reach the row: select it directly, without the sound.
            if host.log then host.log("journal row click did not select; setting IsSelected") end
            return api.FocusControl(target.container, target.container, target.container, previous)
        end
        if action == "expand" or action == "collapse" or action == "activate" then
            local toggle = binding.toggle
            if not toggle or read(toggle, "IsEnabled") == false then return false end
            if action ~= "activate" then
                local open = read(binding.view, "IsExpanded")
                if open == nil then open = read(toggle, "IsChecked") end
                if (open == true) == (action == "expand") then return true end
            end
            return api.Activate(toggle)
        end
        return false
    end
    return S
end
return M
