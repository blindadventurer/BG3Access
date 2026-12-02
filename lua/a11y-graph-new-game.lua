-- Explicit keyboard NewGameSettings.xaml recipes. All handles are local to one
-- inspection; the host resolves them again before every focus or action.
local M = {}
-- Controller dialogs the graph follows (the game drives them): MessageBox_c.xaml and
-- ModVerification_c.xaml. The game presses every button; the graph reads the box whole on
-- arrival, each button with the pad button that raises it, and in the mod check the mod row
-- the game's cursor (the widget's FocusedElement, a ContentControl contentHolder) is on.
M.CONTROLLER = { MessageBox_c = true, ModVerification_c = true }

function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local function display(value)
        local s = text(value)
        if s then return s end
        if type(value) == "userdata" or type(value) == "table" then
            local ok, str = pcall(read, value, "Str") -- VMPreset.Title/Description
            if ok then return text(str) end
        end
    end
    local function inspect(widget)
        local root, name = widget.object, widget.name
        -- Controller custom rows are display-only controls driven by their
        -- parent input bindings. Do not claim them through the keyboard recipe.
        local rootName = tostring(read(root, "Name") or "")
        local controller = M.CONTROLLER[rootName] == true
        if rootName:match("_c$") and not controller then
            return nil, "new game controller template"
        end
        local model = read(root, "DataContext")
        local custom = read(model, "IsInCustomMode") == true
        local dialog = name ~= "DMSettings"
        local phase = dialog and tostring(read(model, "Context") or name) or (custom and "custom" or "presets")
        local snapshot = { key = name .. "/" .. phase, context = name .. ":" .. tostring(root)
            .. ":" .. tostring(model) .. ":" .. phase, entries = {}, title = host.translate("h46616d84g0ebag4586g9230gca30c54e7596", "Difficulty") }
        local bindings, buttons, prose, rows, order, byModel = {}, {}, {}, {}, {}, {}
        local checkboxParents = {}
        local unsupported, list, presetList
        local modRows = {}
        local function add(entry, binding)
            if bindings[entry.key] then error("Duplicate new game control: " .. entry.key) end
            snapshot.entries[#snapshot.entries + 1] = entry
            bindings[entry.key] = binding
        end
        if custom and not dialog then
            local options = read(model, "CustomSettings")
            if not options then return nil, "custom settings not ready" end
            if #options > 512 then error("Custom settings collection limit exceeded") end
            for i = 1, #options do
                local dc = options[i]
                local role, raw = tostring(read(dc, "ListItemType")), read(dc, "Text")
                local title = display(raw)
                if title and (role == "ComboBox" or role == "TickBox" or role == "Slider") then
                    local key = "option/" .. role .. "/" .. (type(raw) == "string" and raw or title)
                    if rows[key] then error("Duplicate custom setting: " .. key) end
                    rows[key] = { key = key, label = title, role = role, stop = "options",
                        ready = false, enabled = read(dc, "Enabled") ~= false,
                        activate = role == "TickBox", adjust = role ~= "TickBox" }
                    bindings[key] = { model = dc, choiceItems = role == "ComboBox" and read(dc, "Options") or nil }
                    order[#order + 1], byModel[tostring(dc)] = key, key
                elseif role ~= "None" then
                    return nil, "unsupported custom setting: " .. role
                end
            end
        end
        walk(root, function(object, _, parent)
            local kind, id = class(object), read(object, "Name")
            -- Both XAML files call the root DMSettings; their action names and
            -- custom row templates, not the root name, distinguish layouts.
            if name == "DMSettings" and (id == "StartGameButton" or id == "CancelButton") then
                unsupported = "new game controller template"; return true
            end
            if kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true) then
                unsupported = "new game text entry"; return true
            end
            if id == "TitleText" then snapshot.title = host.label(object) or snapshot.title end
            if id == "Options" then list = object end
            if id == "PresetList" then
                presetList = object
                if custom then return true end -- carousel still exists behind custom settings
            end
            if id == "SelectedItemDescription" then return true end -- tooltip source, not another control list
            if controller and id == "contentHolder" then
                local title = host.label(object)
                if title then modRows[#modRows + 1] = { label = title, control = object, model = read(object, "DataContext") } end
                return true
            end
            local key = byModel[tostring(read(object, "DataContext"))]
            if key and kind:find("ListBoxItem", 1, true) then
                local row, binding = rows[key], bindings[key]
                binding.container = object
                walk(object, function(child)
                    local childKind, childId = class(child), read(child, "Name")
                    if childId == "Container" then binding.hover = child end
                    if (row.role == "TickBox" and childKind:find("ToggleButton", 1, true))
                        or (row.role == "ComboBox" and childKind:find("ComboBox", 1, true))
                        or (row.role == "Slider" and childKind:match("Slider$")) then
                        binding.control = child
                        row.enabled = row.enabled and read(child, "IsEnabled") ~= false
                        if row.role == "ComboBox" then row.value = text(read(child, "Text")) end
                        return true
                    end
                end, 512, 24)
                row.ready = binding.control ~= nil
                return true
            end
            if kind:find("Button", 1, true) then
                local toggle = kind:find("Toggle", 1, true) or kind:find("TickBox", 1, true)
                local allowed = dialog or id == "ConfirmBtn" or id == "CancelBtn"
                    or id == "DefaultCustom" or id == "MoreInfoButton" or id == "CrossplayBtn"
                if allowed then
                    local checkbox = dialog and id == "CheckBox" and toggle
                    local dc = checkbox and read(object, "DataContext") or nil
                    -- MessageBoxTemplates puts the label beside the icon-only
                    -- toggle. Both fields belong to its DCMessageBox binding.
                    local title = checkbox and display(read(dc, "CheckBoxLabelProperty")) or host.label(object)
                    -- A controller prompt is pressed on the pad, never by the graph: name the button.
                    local pad = controller and not checkbox and host.buttonName and host.buttonName(read(object, "BoundEvent")) or nil
                    local value
                    if checkbox then value = read(dc, "CheckBoxValueProperty")
                    elseif toggle and id == "CrossplayBtn" then value = read(model, "Crossplay")
                    elseif toggle then value = read(object, "IsChecked") end
                    if title then
                        if checkbox and parent then checkboxParents[tostring(parent)] = title end
                        local key = "button/" .. (dialog and tostring(#buttons + 1) or id)
                        buttons[#buttons + 1] = { entry = { key = key, label = title, role = toggle and "TickBox" or "Button",
                            value = value == nil and pad or value,
                            stop = "actions", enabled = read(object, "IsEnabled") ~= false, activate = not controller },
                            binding = { control = object } }
                        local event = tostring(read(object, "BoundEvent") or "")
                        if not toggle and (read(object, "CommandParameter") == "CloseWidget" or id == "CancelBtn"
                            or (dialog and id == "CancelButton")
                            or event == "UICancel" or event == "ToggleInGameMenu") then snapshot.back = key end
                    end
                end
                return true
            end
            if dialog and kind == "TextBlock" then
                local value = host.renderedText(object)
                if value then prose[#prose + 1] = { value = value, control = object, parent = tostring(parent) } end
            end
        end, 6000, 64)
        if unsupported then return nil, unsupported end
        if dialog then
            snapshot.modal = true
            for i = #prose, 1, -1 do
                if checkboxParents[prose[i].parent] == prose[i].value then table.remove(prose, i) end
            end
            if #prose == 0 or #buttons == 0 then return nil, "new game dialog not ready" end
            snapshot.title = prose[1].value
            snapshot.key = snapshot.key .. "/" .. snapshot.title
            local baseContext = snapshot.context .. "/" .. snapshot.title
            snapshot.context = baseContext
            for i, item in ipairs(prose) do
                add({ key = "text/" .. i, label = item.value, stop = "information" },
                    { passive = true, control = item.control })
                snapshot.context = snapshot.context .. "/" .. item.value
            end
            for _, button in ipairs(buttons) do snapshot.context = snapshot.context .. "/" .. button.entry.label end
            if controller then
                -- Nobody can arrow through a box the game drives: say it all when it opens.
                local whole = {}
                for _, item in ipairs(prose) do whole[#whole + 1] = item.value end
                for _, button in ipairs(buttons) do
                    local entry = button.entry
                    whole[#whole + 1] = entry.value ~= nil and host.format("PadPrompt", "%s, %s", entry.label, tostring(entry.value))
                        or entry.label
                end
                snapshot.title = table.concat(whole, ". ")
                if rootName == "ModVerification_c" then
                    -- The rows arrive a moment after the box, and the list's own headers change as
                    -- they do: wait for the rows, and keep the box one screen while they settle
                    -- (heard 2026-12-02: the whole box was said three times).
                    if #modRows == 0 then return nil, "mod check opening" end
                    snapshot.context = baseContext
                end
                local focused = read(root, "FocusedElement")
                local focusedModel = focused and read(focused, "DataContext")
                local seen = {}
                for i, row in ipairs(modRows) do
                    local key = "mod/" .. row.label
                    if seen[key] then key = key .. "/" .. i end
                    seen[key] = true
                    add({ key = key, label = row.label, stop = "mods" }, { passive = true, control = row.control })
                    if focused and (tostring(focused) == tostring(row.control)
                        or (focusedModel and row.model and tostring(focusedModel) == tostring(row.model))) then
                        snapshot.focusKey, snapshot.focusSource = key, "FocusedElement"
                    end
                end
            end
        elseif custom then
            if not list or #order == 0 then return nil, "custom settings opening" end
            for _, key in ipairs(order) do
                local row, binding = rows[key], bindings[key]
                binding.list = list
                if row.role == "ComboBox" then
                    row.value = row.value or display(read(read(binding.model, "SelectedValue"), "Name"))
                else row.value = read(binding.model, "Value") end
                snapshot.entries[#snapshot.entries + 1] = row
            end
        else
            if not presetList then return nil, "difficulty presets not ready" end
            -- The same collection is reflected differently through ItemsSource:
            -- live Noesis returns a BaseComponent there (Count, no Lua indexing),
            -- while the authored Presets property exposes SE's BaseCollection.
            local presets = read(model, "Presets")
            local index = read(presetList, "SelectedIndex")
            if not presets or #presets > 64 or type(index) ~= "number" or index < 0 or index >= #presets then
                return nil, "difficulty selection not ready"
            end
            local selected = presets[index + 1]
            local title, description = display(read(selected, "Title")), display(read(selected, "Description"))
            -- Rendered text wins for formatted localization and its arguments.
            walk(presetList, function(object)
                if class(object):find("ListBoxItem", 1, true) then
                    if tostring(read(object, "DataContext")) == tostring(selected) then
                        walk(object, function(child)
                            local id = read(child, "Name")
                            if id == "Title" then title = host.renderedText(child) or title end
                            if id == "Description" then description = host.renderedText(child) or description end
                        end, 256, 24)
                    end
                    return true
                end
            end, 2048, 32)
            if not title then return nil, "difficulty title not ready" end
            snapshot.stopTitles = { description = host.translate("Description", "Description") }
            add({ key = "preset", label = host.translate("h46616d84g0ebag4586g9230gca30c54e7596", "Difficulty"), value = title, role = "ComboBox",
                speechRole = false, stop = "presets",
                enabled = read(presetList, "IsEnabled") ~= false, nativeAdjust = true },
                { control = presetList, description = description })
            if description then
                add({ key = "preset/description", label = description, stop = "description" },
                    { passive = true, control = presetList, description = description })
            end
        end
        for _, button in ipairs(buttons) do add(button.entry, button.binding) end
        return snapshot, bindings
    end
    return { inspect = inspect }
end
return M
