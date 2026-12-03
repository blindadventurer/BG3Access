-- Keyboard save and load screens, from the installed Game.pak:
--   LoadGame.xaml   x:Name LoadGame, ContextName LoadSaveGames, ls:DCSavegames.
--   SaveGame.xaml   x:Name SaveGame, ContextName Savegames, the same data context.
--     ListBox PlaythroughHolder         one ListBoxItem per playthrough (ProtagonistName, Saves,
--                                       PlaythroughString); its Expander "Playthrough" holds
--       LSListBox PlaythroughSavegames  one ListBoxItem per save, SelectedItem bound to the
--                                       widget's SelectedSave; IsSelected is TwoWay with the save
--     PresenterControl                  the selected save's details and its Delete button
--     ButtonsContainer                  CloseBtn (UICancel), LoadSaveBtn (DoLoad) or
--                                       OverwriteSaveBtn (asks first), NewSaveBtn above the list
--   SaveGameInputSaveNameDialog.xaml  x:Name SaveGamePopup, ContextName NewSavegamePopup: the
--                                     TextBox SaveName, CloseBtn and AcceptBtn (DoSaveWithName).
-- The rows' Runs are bound to the save and render nothing readable (a11y-pad.lua, live notes),
-- so the labels come from the save view models: Title, LevelName, TimeString, PlayTimeString,
-- Difficulty, Type, Validity. Focusing a save selects its real ListBoxItem, as a click does;
-- Enter then presses the screen's own Load or Overwrite button for that selection.
--
-- Controller twins, LoadGame_c.xaml and SaveGame_c.xaml (x:Name LoadGame_c / SaveGame_c, the same
-- ContextNames and DCSavegames): the game drives them, and the graph only follows. Every focus
-- change runs SelectSavefileCommand and SelectPlaythroughCommand with the focused element's model,
-- so SelectedPlaythrough (on a character) or SelectedSave (on a save) is the game's cursor. The
-- Noesis focus lags behind it (a11y-pad.lua, live notes). The list ItemsControl SavegamesList
-- virtualises, so a save's place comes from its ListBox PlaythroughSavegames' SelectedIndex and
-- the character's Saves. New save is a ContentControl tagged "NewSave"; the buttons are the
-- StackPanel ButtonPrompts, each captioned by its Tag and pressed by its BoundEvent.
--
-- The name box's twin, SaveGameInputSaveNameDialog_c.xaml, keeps the keyboard's x:Name
-- (SaveGamePopup) and ContextName, so it is told apart by ChangeNameBtn, a prompt only it has.
-- Its buttons are prompts: AcceptBtn (UIAccept) saves, ChangeNameBtn (UIMessageBoxY) puts the
-- game's focus into the TextBox SaveName to type, CloseBtn (UICancel) closes. The box is read
-- whole when it opens, the name in it and the pad's choices included; with the game's focus in
-- the TextBox, the name is the cursor.
local M = {}
M.LOAD = { LoadSaveGames = true, LoadGame = true }
M.SAVE = { Savegames = true, SaveGame = true }
M.POPUP = { NewSavegamePopup = true, SaveGamePopup = true }
M.CONTROLLER = { LoadGame_c = true, SaveGame_c = true, SaveGamePopup = "ChangeNameBtn" }
M.WIDGETS = {}
for _, set in ipairs({ M.LOAD, M.SAVE, M.POPUP }) do for name in pairs(set) do M.WIDGETS[name] = true end end

local LOAD_TITLE = "h591bfe6bg8120g4708gb6f1gb814d019a85f"
local SAVE_TITLE = "h486511b4gb874g4982ga86agabbac4a0f203"
local NEW_SAVE = "hba968e69g5b87g49fdg875dg1f84d53c2b90"
local PLAY_TIME = "hbb2f0430g4914g4a10g8e16g64475b192e02"
local DATE = "hd2d05509gaea8g4d37g9457gf3e226b4baa1"
local DIFFICULTY = "h46616d84g0ebag4586g9230gca30c54e7596"
local TYPES = { Quicksave = "h07880ddcgf66eg4c24g9fd5g6ad2c8cf67c3",
    Autosave = "habeee505g3007g49cag8398gca3ebc53911b" }
local MANUAL = "hc41b7af0g94d7g4e1ag979cg904a9146c941"
-- SaveLoad.xaml SavePresenterTemplate: the reasons the Load button is disabled. PatchNeeded is
-- only in SaveLoad_c.xaml; the keyboard template shows nothing for it.
local INVALID = {
    TooOld = "h4cb97c56g2888g45c4g8b54ga92efe29d05f",
    TooNew = "h1a72f51bg19b8g489cg875dg60e3ca119f57",
    DataNotReady = "hbe37675cg33d5g4f00gbcf0gd82ef213b101",
    LoadHonourModeWhilePlaying = "hb276a3ccg5e63g47fag8820gb751dc159b4e",
    ModdedCrossSaveConsole = "hfa5b8049g1dfag44f8g83e6gb65c58849d71",
    PatchNeeded = "h878832dcg5cd8g42c2g8875gf4674c24c591",
}
-- The small X duplicates CloseBtn; the debug button is never shown to players.
local SKIP = { CloseButton = true, DeleteDeprecatedDbg = true, ExpanderButton = true }
-- Held, not tapped (ControllerHoldButtonStyle, no BoundEvent of its own): delete the whole campaign.
local HOLD = { DelCampaignBtn = "UIMessageBoxX" }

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
        if count > 4096 then error("Save list limit exceeded") end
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

    local function popup(widget)
        local root = widget.object
        local snapshot = { key = "SaveName", entries = {}, stopTitles = {},
            context = "SaveName:" .. id(root) .. ":" .. id(read(root, "DataContext")) }
        local bindings, field, feedback = {}, nil, nil
        local buttons = {}
        walk(root, function(object)
            local kind, name = class(object), read(object, "Name")
            if name == "TitleContainer" then snapshot.title = host.renderedText(object); return true end
            if name == "SubtitleContainer" then snapshot.subtitle = host.renderedText(object); return true end
            if name == "FeedbackContainer" then feedback = host.renderedText(object); return true end
            if kind:find("TextBox", 1, true) then field = object; return true end
            if kind:find("Button", 1, true) then
                buttons[#buttons + 1] = { object = object, name = name }
                return true
            end
        end, 4000, 48)
        if not field then return nil, "save name popup opening" end
        -- The pad twin names its tell (a string claim); a nil claim tells nothing.
        local claim = M.CONTROLLER[tostring(read(root, "Name") or "")]
        local controller = false
        for _, button in ipairs(buttons) do
            if type(claim) == "string" and button.name == claim then controller = true end
        end
        local title = snapshot.title or host.translate("SaveName", "Save name")
        snapshot.title = title
        snapshot.stopTitles.name = title
        snapshot.stopTitles.actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions")
        local value = read(field, "Text")
        value = type(value) == "string" and value or nil
        snapshot.entries[#snapshot.entries + 1] = { key = "name", label = snapshot.subtitle or title,
            value = value, role = "Edit", nativeEdit = not controller, stop = "name",
            enabled = read(field, "IsEnabled") ~= false, reason = feedback, speechPosition = false }
        bindings.name = { control = field }
        local whole = { title }
        if snapshot.subtitle then
            whole[#whole + 1] = value and value ~= "" and host.format("SaveDetail", "%s: %s", snapshot.subtitle, value)
                or snapshot.subtitle
        end
        if feedback then whole[#whole + 1] = feedback end
        for _, button in ipairs(buttons) do
            local label = host.label(button.object)
            if label and button.name then
                local key = "button/" .. button.name
                local row = { key = key, label = label, role = "Button",
                    stop = "actions", activate = not controller, enabled = read(button.object, "IsEnabled") ~= false }
                if controller then
                    -- A prompt is pressed on the pad, never by the graph: name the button.
                    row.value = host.buttonName and host.buttonName(read(button.object, "BoundEvent"))
                    whole[#whole + 1] = row.value and host.format("PadPrompt", "%s, %s", label, row.value) or label
                end
                snapshot.entries[#snapshot.entries + 1] = row
                bindings[key] = { control = button.object }
                if button.name == "CloseBtn" then snapshot.back = key end
            end
        end
        -- Nobody arrows through a box the game drives: say it all when it opens. The name is the
        -- cursor only while the game's focus is in the TextBox (the host's FocusedElement).
        if controller then snapshot.title = table.concat(whole, ". ") else snapshot.initialKey = "name" end
        return snapshot, bindings
    end

    local function describe(save, valid)
        local details = {}
        local function add(handle, fallback, value)
            if value then details[#details + 1] = host.format("SaveDetail", "%s: %s", text(handle) or fallback, value) end
        end
        details[#details + 1] = text(TYPES[enum(read(save, "Type")) or ""] or MANUAL)
        add(PLAY_TIME, "Play time", text(read(save, "PlayTimeString")))
        add(DATE, "Date", text(read(save, "TimeString")))
        add(DIFFICULTY, "Difficulty", text(read(save, "Difficulty")))
        if read(save, "IsHonourMode") == true then details[#details + 1] = host.translate("SaveHonourMode", "Honour mode") end
        if valid then details[#details + 1] = valid end
        return #details > 0 and table.concat(details, ". ") or nil
    end

    function S.inspect(widget)
        if M.POPUP[widget.name] then return popup(widget) end
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "save list model unavailable" end
        if read(model, "RefreshSaveGames") == true then return nil, "save list refreshing" end
        local loading = M.LOAD[widget.name] == true
        local controller = M.CONTROLLER[tostring(read(root, "Name") or "")] == true
        local selected = read(model, "SelectedSave")
        selected = selected and id(selected)
        -- Visible tree only, as a sighted player sees it: a collapsed playthrough
        -- shows its header (the arrow ExpanderButton and the protagonist button), not its saves.
        local holder, headers, containers, buttons = nil, {}, {}, {}
        local savesOrder, owner, shown, newSave = {}, {}, {}, nil
        walk(root, function(object, _, parent)
            local kind, name = class(object), read(object, "Name")
            local playthrough = parent and owner[id(parent)]
            if kind:match("Expander$") then
                playthrough = read(object, "DataContext")
                if playthrough and not headers[id(playthrough)] then
                    headers[id(playthrough)] = { expander = object }
                    shown[#shown + 1] = playthrough
                end
            end
            if playthrough then owner[id(object)] = playthrough end
            local header = playthrough and headers[id(playthrough)]
            if name == "PlaythroughHolder" then holder = object end
            if header and name == "PlaythroughSavegames" then header.list = object end
            if controller and read(object, "Tag") == "NewSave" then newSave = object; return true end
            -- The lists' ItemsSource is a CollectionSortBehavior view that Lua cannot
            -- index (seen live 2026-11-20), so the order is that of the realized rows.
            if kind:find("ListBoxItem", 1, true) then
                local save = read(object, "DataContext")
                if save and read(save, "Title") ~= nil then
                    if playthrough and not containers[id(save)] then
                        local order = savesOrder[id(playthrough)] or {}
                        savesOrder[id(playthrough)] = order
                        order[#order + 1] = save
                    end
                    containers[id(save)] = object
                    return true
                end
            end
            if header and name == "ExpanderButton" then header.toggle = object; return true end
            if header and kind:find("Button", 1, true) and not name then header.button = object; return true end
            if kind:find("Button", 1, true) and name and not SKIP[name] then
                buttons[#buttons + 1] = { object = object, name = name }
                return true
            end
        end, 12000, 64)
        -- Screen order for realized characters, then any the list has not realized yet.
        local playthroughs, listed = {}, {}
        for _, playthrough in ipairs(shown) do playthroughs[#playthroughs + 1] = playthrough; listed[id(playthrough)] = true end
        for _, playthrough in ipairs(list(model, "ExistingPlaythroughs")) do
            if not listed[id(playthrough)] then playthroughs[#playthroughs + 1] = playthrough end
        end
        local title = text(loading and LOAD_TITLE or SAVE_TITLE)
            or (loading and host.translate("LoadGame", "Load game") or host.translate("SaveGame", "Save game"))
        local snapshot = { key = loading and "LoadGame" or "SaveGame", title = title, entries = {},
            stopTitles = { actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions"),
                saves = host.translate("SaveList", "Saves") },
            -- Selection, scrolling and expansion change the tree, not the screen.
            context = widget.name .. ":" .. id(root) .. ":" .. id(model) }
        local bindings, actionButton, firstHeader = {}, nil, nil
        -- On a controller twin the game's cursor: a character while SelectedPlaythrough is set,
        -- else the selected save.
        local followed = { playthrough = controller and read(model, "SelectedPlaythrough") or nil }
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            if row.enabled == nil then row.enabled = true end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
        end
        for _, button in ipairs(buttons) do
            if button.name == (loading and "LoadSaveBtn" or "OverwriteSaveBtn") then actionButton = button.object end
        end
        for _, button in ipairs(buttons) do
            if button.name == "NewSaveBtn" then
                add({ key = "button/NewSaveBtn", label = host.label(button.object) or text(NEW_SAVE) or "New save",
                    stop = "new", activate = true, enabled = read(button.object, "IsEnabled") ~= false },
                    { control = button.object })
                snapshot.stopTitles.new = text(NEW_SAVE)
            end
        end
        if newSave then
            -- The same key as the keyboard's New save button, so one cursor serves both twins.
            add({ key = "button/NewSaveBtn", label = text(NEW_SAVE) or "New save", stop = "new" },
                { passive = true, control = newSave })
            snapshot.stopTitles.new = text(NEW_SAVE)
        end
        -- One stop for the list; each playthrough is a zone headed by its character.
        -- The header mirrors the game's Expander: Right/Left press its arrow, and only
        -- an expanded playthrough lists its saves. Ctrl+Up/Down jumps between headers.
        for p, playthrough in ipairs(playthroughs) do
            local ident = tostring(read(playthrough, "PlaythroughString") or p)
            local region = "playthrough/" .. ident
            local name = text(read(playthrough, "ProtagonistName")) or host.translate("SavePlaythrough", "Playthrough")
            local header = headers[id(playthrough)] or {}
            local expanded = header.expander ~= nil and read(header.expander, "IsExpanded") == true
            local headerKey = "playthrough/" .. ident
            add({ key = headerKey, label = name, stop = "saves", region = region, expandable = true,
                expanded = expanded, activate = header.button ~= nil },
                { header = true, playthrough = playthrough, owner = model, expander = header.expander,
                  toggle = header.toggle, control = header.button, list = holder })
            firstHeader = firstHeader or headerKey
            local playthroughString = read(playthrough, "PlaythroughString")
            if controller and followed.playthrough and (id(followed.playthrough) == id(playthrough)
                or playthroughString ~= nil and read(followed.playthrough, "PlaythroughString") == playthroughString) then
                snapshot.focusKey, snapshot.focusSource = headerKey, "SelectedPlaythrough"
            end
            local saves = {}
            if expanded then
                saves = savesOrder[id(playthrough)] or list(playthrough, "Saves")
            end
            for s, save in ipairs(saves) do
                local saveTitle = text(read(save, "Title")) or host.translate("SaveUnnamed", "Unnamed save")
                local place, time = text(read(save, "LevelName")), text(read(save, "TimeString"))
                local label
                if place and time then label = host.format("SaveEntry", "%s, %s, %s", saveTitle, place, time)
                elseif place or time then label = host.format("SaveEntryShort", "%s, %s", saveTitle, place or time)
                else label = saveTitle end
                local validity = enum(read(save, "Validity"))
                local invalid = loading and validity and INVALID[validity] and text(INVALID[validity]) or nil
                local key = "save/" .. ident .. "/" .. saveTitle
                if bindings[key] then key = key .. "/" .. s end
                local row = { key = key, label = label, stop = "saves", region = region, parent = headerKey,
                    activate = actionButton ~= nil, reason = invalid }
                add(row, { save = save, owner = model, container = containers[id(save)],
                      playthrough = playthrough, list = holder,
                      button = actionButton, description = describe(save, invalid) })
                if selected == id(save) then snapshot.initialKey = key end
                if controller and not followed.playthrough and selected == id(save) then
                    snapshot.focusKey, snapshot.focusSource = key, "SelectedSave"
                    local index = header.list and read(header.list, "SelectedIndex")
                    local count = #list(playthrough, "Saves")
                    if type(index) == "number" and index >= 0 and index < count then
                        row.position = { index = index + 1, count = count }
                    end
                end
            end
        end
        if #playthroughs == 0 then
            add({ key = "empty", label = host.translate("SavesEmpty", "No saves"), stop = "saves", role = "Text" },
                { passive = true, control = holder or root })
        end
        for _, button in ipairs(buttons) do
            if button.name ~= "NewSaveBtn" then
                local label = host.label(button.object)
                if label then
                    local key = "button/" .. button.name
                    if not bindings[key] then
                        local row = { key = key, label = label, stop = "actions", activate = not controller,
                            enabled = read(button.object, "IsEnabled") ~= false }
                        if controller then
                            -- A prompt is pressed on the pad, never by the graph: name the button.
                            local event = HOLD[button.name] or read(button.object, "BoundEvent")
                            local pad = host.buttonName and host.buttonName(event)
                            if pad and HOLD[button.name] then pad = host.format("PadHold", "hold %s", pad) end
                            row.value = pad
                        end
                        add(row, { control = button.object })
                        if read(button.object, "CommandParameter") == "CloseWidget"
                            or (controller and button.name == "BackBtn") then snapshot.back = key end
                    end
                end
            end
        end
        -- Saving usually means a new save; loading starts on the game's selection.
        if not loading and bindings["button/NewSaveBtn"] then snapshot.initialKey = "button/NewSaveBtn" end
        if controller and not snapshot.focusKey and not loading and newSave then
            snapshot.focusKey, snapshot.focusSource = "button/NewSaveBtn", "NewSave"
        end
        -- Otherwise the game's selected save, else the first character.
        snapshot.initialKey = snapshot.initialKey or firstHeader or snapshot.entries[1].key
        return snapshot, bindings
    end

    -- A save: focus selects its real ListBoxItem (its TwoWay IsSelected moves the
    -- list's SelectedItem, bound to the widget's SelectedSave), as the game's own
    -- arrow keys do. An unrealized playthrough is scrolled into view first.
    -- A header: focus only hovers it; Right/Left press its arrow toggle; Enter presses
    -- the protagonist button (SelectPlaythroughCommand), exactly as a click would.
    -- Nothing is expanded or collapsed except on the player's Right/Left.
    function S.perform(binding, action, previous)
        local api = host.api()
        if binding.header then
            if action == "focus" then
                if binding.control then return api.FocusControl(binding.control, nil, binding.control, previous) end
                if binding.list and api.ScrollItemIntoView(binding.list, binding.playthrough) then return false, "pending" end
                return false
            end
            if action == "expand" or action == "collapse" then
                local want = action == "expand"
                if binding.expander and (read(binding.expander, "IsExpanded") == true) == want then return true end
                if not binding.toggle or read(binding.toggle, "IsEnabled") == false then return false end
                return api.Activate(binding.toggle)
            end
            if action ~= "activate" or not binding.control or read(binding.control, "IsEnabled") == false then return false end
            return api.Activate(binding.control)
        end
        local function isSelected()
            local current = read(binding.owner, "SelectedSave")
            return current ~= nil and id(current) == id(binding.save)
        end
        local function select()
            if binding.container then
                local focused = api.FocusControl(binding.container, binding.container, binding.container, previous)
                return focused or isSelected()
            end
            if binding.list and binding.playthrough and api.ScrollItemIntoView(binding.list, binding.playthrough) then
                return false, "pending"
            end
            return false
        end
        if action == "focus" then return select() end
        if action ~= "activate" then return false end
        if not isSelected() and (not select() or not isSelected()) then return false end
        local button = binding.button
        if not button or read(button, "IsEnabled") == false then return false end
        return api.Activate(button)
    end
    return S
end
return M
