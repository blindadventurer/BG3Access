-- BG3 screen adapter. No Noesis object survives a snapshot or action call.
-- Property names and actions come from MainMenu*.xaml and OptionTemplates*.xaml.
local H = {}
local SETTINGS = {
    GameOptions = true, ControllerOptions = true, VideoOptions = true,
    AudioOptions = true, InterfaceOptions = true, AccessibilityOptions = true, KeybindingOptions = true,
    Options_c = true,
}
local MENUS = { MainMenu = true, MainMenu_c = true }
local ACCOUNT_BUTTONS = { LarianAccountBtn = true, AccountManagementBtn = true }
local MENU_TEXT = {
    LogInTxt = "account", CreateAccountTxt = "account",
    LegalLine = "information", VersionString = "information", UserFeedback = "information",
}
local MENU_PRIMARY = {
    ContinueButton = true, NewGameButton = true, OpenProfileSelectButton = true,
    NewGameButton_NoProfile = true,
}
local MENU_WARNINGS = {
    SettingsHaveUnofficialModWarning = "button/NewGameButton",
    SavegameHasUnofficialModWarning = "button/ContinueButton",
}
local TABS = {
    gameplayButton = true, keybindingButton = true, controllerButton = true,
    videoButton = true, audioButton = true, interfaceButton = true,
    accessibilityButton = true,
}
local PASSIVE = {
    ContentRoot = true, Notification = true, Notification_c = true,
    ModDownloadingWidget = true, MouseCursor = true, Cursor = true,
}
local function api() return Ext.Graph end
local function read(object, name)
    if object == nil then return nil end
    local found, value = api().Read(object, name)
    if found then return value end
end
local function text(value)
    if type(value) ~= "string" or value == "" then return nil end
    -- Runtime localization handles need their arguments to produce display text.
    if value:match("^ResStr_") or value:match("^ls::") then return nil end
    if value:match("^h%x%x%x%x%x%x%x%xg") then
        local translated = Ext.Loca.GetTranslatedString(value)
        if translated == nil or translated == "" or translated == value then return nil end
        return translated
    end
    return value
end
local function visible(object)
    if read(object, "IsVisible") == false then return false end
    if read(object, "Opacity") == 0 then return false end
    local visibility = read(object, "Visibility")
    return visibility ~= "Collapsed" and visibility ~= "Hidden"
end
local function class(object) return tostring(object.Type or "") end
local function children(object)
    local out, seen = {}, {}
    for _, child in ipairs(api().Children(object)) do
        if child and not seen[tostring(child)] then
            seen[tostring(child)] = true
            out[#out + 1] = child
        end
    end
    return out
end
local function walk(root, visit, cap, maxDepth)
    local seen, count = {}, 0
    local function rec(object, depth, parent)
        if not object or seen[tostring(object)] then return end
        if depth > maxDepth or count >= cap then error("Graph UI scan limit exceeded") end
        seen[tostring(object)] = true
        count = count + 1
        if not visible(object) then return end
        if visit(object, depth, parent) then return end
        for _, child in ipairs(children(object)) do rec(child, depth + 1, object) end
    end
    rec(root, 0)
    return count
end

local function widgets()
    local root = api().GetRoot()
    if not root then return {} end
    local result = {}
    walk(root, function(object)
        if class(object):match("UIWidget$") then
            local name = text(read(object, "ContextName")) or text(read(object, "Name")) or ""
            result[#result + 1] = { object = object, name = name }
            return true
        end
    end, 256, 16)
    return result
end

local function current()
    local all = widgets()
    local candidate
    for _, widget in ipairs(all) do
        -- These screens own their own native input path, including AnyKey on
        -- the splash. A still-visible menu underneath must not claim it.
        if widget.name == "LoadingScreen" or widget.name == "SplashScreen" then
            return nil, "startup screen: " .. widget.name
        end
        if MENUS[widget.name] or SETTINGS[widget.name] then candidate = widget end
    end
    if not candidate then return nil, "no supported screen" end
    -- An unrelated interactive widget can be a modal over a still-visible menu.
    -- Yield to its reader instead of activating the menu behind it.
    for _, widget in ipairs(all) do
        if widget ~= candidate and not MENUS[widget.name] and not SETTINGS[widget.name]
            and not PASSIVE[widget.name] then
            local interactive = false
            walk(widget.object, function(object)
                if interactive then return true end
                local kind = class(object)
                if kind:find("Button", 1, true) or kind:find("TextBox", 1, true)
                    or kind:find("PasswordBox", 1, true) or read(object, "IsKeyboardFocused") == true then
                    interactive = true
                end
            end, 4096, 48)
            if interactive then return nil, "overlay: " .. widget.name end
        end
    end
    return candidate
end

local function label(object)
    local direct = text(read(object, "Tag")) or text(read(object, "Content")) or text(read(object, "Text"))
    if direct then return direct end
    local content = read(object, "Content")
    if content and type(content) ~= "string" and type(content) ~= "number" and type(content) ~= "boolean" then
        direct = text(read(content, "Name"))
        if direct then return direct end
    end
    local words, seen = {}, {}
    walk(object, function(child)
        local word = text(read(child, "Text"))
        if word and not seen[word] then seen[word] = true; words[#words + 1] = word end
    end, 160, 20)
    return #words > 0 and table.concat(words, ", ") or nil
end

local function inspect(widget)
    local root, name = widget.object, widget.name
    local settings = SETTINGS[name] == true
    local model = read(root, "DataContext")
    local tab = model and tostring(read(model, "ActiveOptionsID") or name) or name
    -- This overlay captures arbitrary keys, including our navigation keys. The
    -- rest of the keybindings page remains a normal graph screen.
    if model and read(model, "InputBindingVisible") == true then return nil, "keybinding capture" end
    local scope = name .. ":" .. tostring(root) .. ":" .. tab
    local snapshot = { key = name .. "/" .. tab, context = scope, settings = settings,
        entries = {}, title = nil, back = nil }
    local bindings, rows, order, buttons, editing = {}, {}, {}, {}, false
    local menuText, menuWarnings, hasPrimary = {}, {}, false
    local byModel, optionsList, realized = {}, nil, 0
    local options = settings and read(model, "Options") or nil
    local controllerTemplate = tostring(read(root, "Name") or ""):match("_c$") ~= nil
    local function addModel(dc, index)
        local itemType = read(dc, "ListItemType")
        if not itemType then return end
        itemType = tostring(itemType)
        local rowText = read(dc, "Text")
        local rowLabel = text(rowText)
        if not rowLabel or itemType == "None" then return end
        local optionId = tostring(read(dc, "OptionType") or "")
        -- Match the option styles' authored visibility rules even when a row
        -- has no container yet. Disabled but visible settings remain readable.
        local optionName = optionId:gsub("_", ""):lower()
        if optionName == "uiscaling"
            or (not controllerTemplate and optionId == "HOLD_TO_END_TURN")
            or (controllerTemplate and optionId == "EXTRA_TOOLTIP_DESCRIPTIONS")
            or (controllerTemplate and optionName == "inputmode" and read(model, "IsConsolePlatform") == true) then return end
        -- Rows without OptionType expose an authored Text handle. Distinct
        -- keyboard commands can translate to the same caption (normal camera
        -- and photo mode), so keep the handle as identity and translate only
        -- for speech. It survives virtualization, model rebuilds, and language
        -- changes without depending on the realized row or an object address.
        if itemType == "String" or itemType == "KeyBinding" or optionId == "" or optionId == "None"
            or optionId == "Invalid" or optionId == "0" then optionId = itemType .. "/" .. rowText end
        local key = "option/" .. optionId
        if rows[key] then
            if tostring(bindings[key].model) ~= tostring(dc) then error("Duplicate setting identity: " .. key) end
            return key
        end
        byModel[tostring(dc)] = key
        rows[key] = { key = key, label = rowLabel, role = itemType, stop = "options",
            enabled = read(dc, "Enabled") ~= false }
        bindings[key] = { model = dc, owner = model, index = index }
        order[#order + 1] = key
        if itemType == "KeyBinding" then
            local slots = read(dc, "Bindings")
            if slots and #slots > 0 then
                rows[key].omit = true
                bindings[key].slots = {}
                for i = 1, #slots do
                    local slotKey = key .. "/binding/" .. i
                    bindings[key].slots[tostring(slots[i])] = slotKey
                    rows[slotKey] = { key = slotKey, label = rowLabel, role = "KeyBinding",
                        stop = "options", enabled = rows[key].enabled }
                    bindings[slotKey] = { model = dc, owner = model, index = index, keybinding = true }
                    order[#order + 1] = slotKey
                end
            end
        end
        return key
    end
    if options then
        if #options > 2048 then error("Graph options collection limit exceeded") end
        for i = 1, #options do addModel(options[i], i) end
        snapshot.optionCount = #options
    end
    local function scanRow(object, key)
        local row, binding = rows[key], bindings[key]
        binding.container = object
        realized = realized + 1
        walk(object, function(child, _, parent)
            local kind, id = class(child), read(child, "Name")
            if id == "PART_ValueLabel" then
                row.displayValue = text(read(child, "Text"))
            end
            if (kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true))
                and (read(child, "IsKeyboardFocused") == true or read(child, "IsFocused") == true) then editing = true end
            if id == "Container" then binding.hover = child end
            if row.role == "KeyBinding" and id == "highlight" then binding.hover = parent end
            if row.role == "KeyBinding" then
                if not kind:find("Button", 1, true) then return end
                local argument = read(child, "CommandParameter")
                local slotKey = binding.slots and binding.slots[tostring(argument)]
                if not slotKey then return end
                local slot = bindings[slotKey]
                slot.control, slot.container, slot.hover = child, object, binding.hover
                rows[slotKey].enabled = row.enabled and read(child, "IsEnabled") ~= false
                -- BindingString is a LocaString with a shared ResStr handle and
                -- per-binding arguments. Read the rendered text, including blank,
                -- rather than speaking that handle or translating it without args.
                local rendered
                walk(child, function(part)
                    if class(part) == "TextBlock" then
                        local s = read(part, "Text")
                        if type(s) == "string" then rendered = s; return true end
                    end
                end, 160, 20)
                if rendered ~= nil then rows[slotKey].value = rendered ~= "" and rendered or H.translate("unbound") end
                return true
            end
            if id == "TickBoxButton" or kind:find("TickBox", 1, true) then
                binding.control = child; row.role = "TickBox"
            elseif kind:find("ComboBox", 1, true) then binding.control = child; row.role = "ComboBox"
            elseif kind:match("Slider$") then binding.control = child; row.role = "Slider"
            elseif kind:find("Button", 1, true) and row.role == "Button" then binding.control = child end
        end, 512, 24)
    end
    walk(root, function(object)
        local kind = class(object)
        if (kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true))
            and (read(object, "IsKeyboardFocused") == true or read(object, "IsFocused") == true) then
            editing = true
        end
        local id = read(object, "Name")
        if not settings then
            -- Explicit MainMenu.xaml surfaces; decorative art and hidden
            -- panels never become a generic text-reader fallback.
            if MENU_WARNINGS[id] then menuWarnings[MENU_WARNINGS[id]] = true end
            if id == "CurrentGameInfo" then return true end -- Continue's hover preview
            if MENU_TEXT[id] then
                local value = text(read(object, "Text"))
                if value then
                    local key = "text/" .. id
                    menuText[#menuText + 1] = { key = key, label = value, stop = MENU_TEXT[id] }
                    bindings[key] = { passive = true, control = object }
                end
                return true
            end
        end
        local isRow = settings and kind:find("ListBoxItem", 1, true)
        local dc = isRow and read(object, "DataContext") or nil
        local itemType = dc and read(dc, "ListItemType") or nil
        local event = dc and read(dc, "EventString") or nil
        if settings and id == "Options" and kind:match("ListBox$") then optionsList = object end
        if settings and kind:find("ListBoxItem", 1, true) and type(event) == "string" then
            local title = label(object) or text(read(dc, "Name"))
            if title then
                local key = "tab/" .. event
                local selected = read(object, "IsSelected") == true
                buttons[#buttons + 1] = { key = key, label = title, role = "Button", stop = "tabs",
                    enabled = read(object, "IsEnabled") ~= false, selected = selected }
                bindings[key] = { control = object, tab = event, owner = model }
                if selected then snapshot.title = title end
                return true
            end
        end
        if itemType then
            local key = byModel[tostring(dc)] or (not options and addModel(dc))
            if key then scanRow(object, key) end
            return true
        end
        local parameter = read(object, "CommandParameter")
        if (id == nil or id == "") and type(parameter) == "string" then id = "command/" .. parameter end
        if kind:find("Button", 1, true) and type(id) == "string" and id ~= "" then
            local title = label(object)
            if title then
                local key = "button/" .. id
                if not bindings[key] then
                    local stop = settings and (TABS[id] and "tabs" or "actions")
                        or (ACCOUNT_BUTTONS[id] and "account" or "menu")
                    local enabled = read(object, "IsEnabled") ~= false
                    buttons[#buttons + 1] = { key = key, label = title, stop = stop,
                        enabled = enabled, selected = TABS[id] and not enabled or nil, role = "Button" }
                    bindings[key] = { control = object }
                    if not settings and MENU_PRIMARY[id] then hasPrimary = true end
                    if parameter == "CloseWidget" then snapshot.back = key end
                    if TABS[id] and not enabled then snapshot.title = title end
                end
                return true
            end
        end
    end, 6000, 64)
    if editing then return nil, "text editing" end
    snapshot.realizedCount = realized
    local function add(entry) snapshot.entries[#snapshot.entries + 1] = entry end
    for _, button in ipairs(buttons) do if button.stop == "tabs" then add(button) end end
    for _, key in ipairs(order) do
        local row, binding = rows[key], bindings[key]
        local control = binding.control
        if row.role == "TickBox" then row.value = read(binding.model, "Value")
        elseif row.role == "Slider" then
            row.value = row.displayValue or read(binding.model, "Value")
            row.valueSource = row.displayValue and "PART_ValueLabel.Text" or "model.Value"
        elseif row.role == "ComboBox" then
            local selected = read(binding.model, "SelectedItem")
            local displayed = control and text(read(control, "Text")) or nil
            row.value = displayed or (selected and text(read(selected, "Name")) or nil)
            row.valueSource = displayed and "control.Text" or "model.SelectedItem.Name"
        end
        binding.list = optionsList
        row.ready = binding.container ~= nil and (not binding.keybinding or row.value ~= nil)
        row.activate = row.role == "Button" or row.role == "TickBox" or binding.keybinding
        row.adjust = row.role == "Slider" or row.role == "ComboBox"
        if not row.omit then add(row) end
    end
    for _, button in ipairs(buttons) do
        button.activate = button.key ~= "button/RestoreToDefaultButton" -- controller hold action, not a tap
        if menuWarnings[button.key] then
            -- This is the authored tooltip of the visible warning icon.
            button.value = text("h61df9aeag7c90g43cbgaac8g1c3d458ebcee")
        end
        if button.stop ~= "tabs" and button.stop ~= "account" then
            add(button)
            if not settings and not snapshot.initialKey and button.enabled then snapshot.initialKey = button.key end
        end
    end
    for _, button in ipairs(buttons) do if button.stop == "account" then add(button) end end
    for _, entry in ipairs(menuText) do if entry.stop == "account" then add(entry) end end
    for _, entry in ipairs(menuText) do if entry.stop == "information" then add(entry) end end
    if not settings then
        if not hasPrimary then return nil, "main menu opening" end
        -- The game's main buttons appear 100 ms apart. Wait for their entry
        -- set to settle before taking input or choosing initial focus.
        snapshot.attachDelay = 250
        snapshot.stopTitles = { account = text("hc019bff0g8d60g4131gb9dag0c716bfaf7f6") or H.translate("Larian account"),
            information = H.translate("Information"), menu = H.translate("Main menu") }
    end
    if #snapshot.entries == 0 then return nil, "empty screen: " .. name end
    return snapshot, bindings
end

function H.snapshot()
    if not api().IsAvailable() then return nil, "native UI mappings unavailable" end
    if not api().IsKeyboardMode() then return nil, "controller input" end
    if not api().CanOwnInput() then return nil, "game window unfocused" end
    local widget, reason = current()
    if not widget then return nil, reason end
    local snapshot, details = inspect(widget)
    if not snapshot then return nil, details end
    return snapshot
end

-- Resolve both the owner and its explanation afresh on every Space/follow.
-- In particular, a disabled or virtualized row must never borrow the previous
-- row's preview. Model descriptions are the exact bindings in OptionTemplates;
-- unresolved LocaString parameters must wait for the matching rendered panel.
function H.tooltip(context, key, target)
    local widget = current()
    if not widget then return nil end
    local snapshot, bindings = inspect(widget)
    if not snapshot or snapshot.context ~= context then return nil end
    local binding = bindings[key]
    if not binding then return nil end
    local title
    for _, entry in ipairs(snapshot.entries) do if entry.key == key then title = entry.label; break end end
    if not title then return nil end
    local pages = _G.Tooltips
    local source = _G.TooltipSource.new({ read = read, text = text, visible = visible, children = children }, pages)
    local preview
    if binding.model then
        walk(widget.object, function(object)
            local name = read(object, "Name")
            if (name == "Preview" or name == "PreviewHolder")
                and tostring(read(object, "DataContext")) == tostring(binding.model) then
                preview = object
                return true
            end
        end, 6000, 64)
    elseif key == "button/ContinueButton" then
        walk(widget.object, function(object)
            if read(object, "Name") == "CurrentGameInfo" then preview = object; return true end
        end, 6000, 64)
    end
    local origin = target and target.originKind == "control" and binding.control or preview
    local originKind = target and target.originKind or "preview"
    local page
    if target then
        if not origin or tostring(origin) ~= target.origin or tostring(binding.model) ~= target.model then return nil end
        page = source.follow(origin, target)
    elseif preview then page = source.capture(preview, title) end
    if not target and not page and binding.model then
        local blocks = {}
        local function description(model)
            local value = text(read(model, "Description"))
            -- [1] etc. are arguments filled by the game's formatter, not text
            -- we can correctly reconstruct by translating the handle alone.
            return value and not value:find("%[%d+%]") and value or nil
        end
        local raw = read(binding.model, "Description")
        local desc = description(binding.model)
        if desc then blocks[#blocks + 1] = { text = desc } end
        if read(binding.model, "ShowComboItemsDescriptions") == true then
            local items = read(binding.model, "ComboItems")
            if items then
                if #items > 2048 then error("Tooltip choices limit exceeded") end
                for i = 1, #items do
                    local name, detail = text(read(items[i], "Name")), description(items[i])
                    if name then blocks[#blocks + 1] = { text = name } end
                    if detail then blocks[#blocks + 1] = { text = detail } end
                end
            end
        end
        page = pages.page(title, blocks)
        if not page and raw and raw ~= "" then return nil, "pending" end
    end
    if not target and not page and binding.control then
        origin, originKind = binding.control, "control"
        page = source.control(origin, title)
    end
    if page and origin then
        local function stamp(refs)
            for _, ref in ipairs(refs) do
                ref.target.origin, ref.target.originKind = tostring(origin), originKind
                ref.target.model = tostring(binding.model)
            end
        end
        for _, line in ipairs(page.lines) do stamp(line.refs) end
        stamp(page.refs)
    end
    return page
end

function H.perform(context, key, action, direction, large)
    local widget = current()
    if not widget then return false end
    local snapshot, bindings = inspect(widget)
    if not snapshot or snapshot.context ~= context then return false end
    local binding = bindings[key]
    if not binding then return false end
    if binding.passive then
        if action ~= "focus" then return false end
        local previous = direction and bindings[direction]
        -- Text need not accept native keyboard focus. Still leave the previous
        -- button's hover, so its save preview closes when the graph moves away.
        api().FocusControl(binding.control, nil, binding.control,
            previous and (previous.hover or previous.control or previous.container))
        return true
    end
    if binding.model and not binding.container then
        if not binding.list or not api().ScrollItemIntoView(binding.list, binding.model) then return false end
        return false, "pending" -- resolve new containers on the next client update
    end
    local control = binding.control
    if action == "focus" then
        -- Native focus selects the settings row, scrolls it into view, and
        -- dispatches the game's hover event on the actual template/control.
        if binding.keybinding and not control then return false, "pending" end
        local previous = direction and bindings[direction]
        return api().FocusControl(control or binding.container, binding.container,
            binding.hover or control or binding.container,
            previous and (previous.hover or previous.control or previous.container))
    end
    if not control or read(control, "IsEnabled") == false
        or (binding.model and read(binding.model, "Enabled") == false) then return false end
    if action == "activate" then
        if binding.tab then return api().SelectTab(binding.owner, control, binding.tab) end
        return api().Activate(control)
    end
    if action == "adjust" and binding.model then
        local kind = tostring(read(binding.model, "ListItemType"))
        if kind == "Slider" then
            local value, minimum, maximum = read(control, "Value"), read(control, "Minimum"), read(control, "Maximum")
            local step = read(control, large and "LargeChange" or "SmallChange")
            if type(value) ~= "number" or type(minimum) ~= "number" or type(maximum) ~= "number"
                or type(step) ~= "number" or step <= 0 then return false end
            local nextValue = math.max(minimum, math.min(maximum, value + direction * step))
            return nextValue ~= value and api().SetControlValue(control, "Value", nextValue)
        elseif kind == "ComboBox" then
            local index, items = read(control, "SelectedIndex"), read(binding.model, "ComboItems")
            if type(index) ~= "number" or not items then return false end
            local nextIndex = index + direction
            if nextIndex < 0 or nextIndex >= #items then return false end
            return api().SetControlValue(control, "SelectedIndex", nextIndex)
        end
    end
    return false
end

function H.publish(context, keys) return api().SetInputContext(context, keys) end
function H.poll() return api().PollInput() end
function H.release() if Ext.Graph then api().ResetInput() end end
function H.subscribe(fn) return Ext.Events.Tick:Subscribe(fn) end
function H.unsubscribe(id) Ext.Events.Tick:Unsubscribe(id) end
function H.time() return Ext.Utils.MonotonicTime() end
function H.translate(word) return _G.Lang and _G.Lang.t(word) or word end
function H.speak(line, interrupt)
    local clean = _G.A11y and _G.A11y.unmarkup
    line = clean and clean(line) or line
    if line and line ~= "" then return _G.A11y.say(line, interrupt) end
end
function H.log(message) Ext.Utils.PrintError("[graph] " .. tostring(message)) end
function H.trace(message) Ext.Utils.Print("[graph] " .. tostring(message)) end
return H
