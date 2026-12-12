-- Mod windows (Ext.IMGUI): the windows other mods draw with the extender's IMGUI, read and
-- pressed through the same screen layer as the game's own screens.
--
-- Trials of Tav draws its whole menu this way (2026-12-12: scenario, difficulty and map lists of
-- radio buttons, pages, a Start button, five tabs), as does the Mod Configuration Menu. Nothing
-- of it is in the game's interface tree, and it takes only the mouse. Every element is a Lua
-- object of the extender, though: its type (Ext.Types.GetObjectType), Label, Visible, Children
-- and its handlers (OnClick, OnChange). The reader walks the open window in drawing order and
-- presses an element the way the extender does when it is clicked (IMGUI.cpp StyledRender:
-- a button calls OnClick, a checkbox flips Checked and calls OnChange, a radio button calls
-- OnChange with Active, a combo sets SelectedIndex and calls OnChange).
--
-- Windows come from Ext.IMGUI.GetWindows (BG3Access's extender); with an older extender they are
-- found from the mods' own globals (Trials keeps its tab bar in Mods.ToT.Tabs).
-- The texts stay as the mod wrote them; only the page arrows and page counts are said in words.

local M = {}

local SKIP = { Image = true, Dummy = true, Spacing = true, NewLine = true, Icon = true,
    Tooltip = true, Popup = true, MenuBar = true }
local CONTAINERS = { Group = true, Table = true, TableRow = true, TableCell = true, ChildWindow = true,
    Window = true, TabItem = true }
local MAX_ENTRIES, MAX_NODES = 600, 3000

function M.new(ui)
    local A = {}
    local currentTab = {}   -- tab bar handle -> the tab item handle the player chose
    local treeOpen = {}     -- tree handle -> expanded (a Tree keeps no Open of its own)
    local openedAt = {}     -- window handle -> when it was first seen open
    local notes = {}        -- window handle -> { text, serial }: the window's own message line
    local lastFound, lastFoundAt = nil, -math.huge

    local function field(object, name)
        local ok, value = pcall(function() return object[name] end)
        if ok then return value end
    end
    local function kind(object)
        local ok, value = pcall(ui.typeOf, object)
        return ok and tostring(value or "") or ""
    end
    local function id(object) return tostring(field(object, "Handle") or object) end
    local function children(object)
        local list = field(object, "Children")
        if type(list) ~= "table" and type(list) ~= "userdata" then return {} end
        local out = {}
        for _, child in ipairs(list) do out[#out + 1] = child end
        return out
    end
    -- What an element shows: an IMGUI label hides everything from "##" on (its ID).
    local function shown(label)
        if type(label) ~= "string" then return nil end
        label = label:gsub("##.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if label == "" then return nil end
        if label == "<" then return ui.translate("ModWindowPrevious", "Previous") end
        if label == ">" then return ui.translate("ModWindowNext", "Next") end
        local page, pages = label:match("^(%d+)%s*/%s*(%d+)$")
        if page then return ui.format("ModWindowPage", "Page %s of %s", page, pages) end
        return label
    end
    local function visible(object) return field(object, "Visible") ~= false end

    -- The windows mods made: the extender's list, or the windows the mods' globals lead to.
    local function windows(now)
        local listed = ui.windows and ui.windows()
        if listed then return listed end
        if lastFound and now - lastFoundAt < 2000 then return lastFound end
        local found, seen = {}, {}
        for _, env in pairs(ui.mods() or {}) do
            if type(env) == "table" then
                for _, value in pairs(env) do
                    if ui.isImgui(value) then
                        local object, depth = value, 0
                        while object and depth < 40 and kind(object) ~= "Window" do
                            object, depth = field(object, "ParentElement"), depth + 1
                        end
                        if object and kind(object) == "Window" and not seen[id(object)] then
                            seen[id(object)] = true
                            found[#found + 1] = object
                        end
                    end
                end
            end
        end
        lastFound, lastFoundAt = found, now
        return found
    end

    -- The open window the player switched to (Ctrl+Tab), else the one opened last.
    local preferred
    local function openWindows(now)
        local open = {}
        for _, window in ipairs(windows(now)) do
            local handle = id(window)
            if field(window, "Open") ~= false and visible(window) then
                openedAt[handle] = openedAt[handle] or now
                open[#open + 1] = window
            else
                openedAt[handle] = nil
                if preferred == handle then preferred = nil end
            end
        end
        return open
    end
    function A.window(now)
        local open = openWindows(now)
        local best, bestAt
        for _, window in ipairs(open) do
            local handle = id(window)
            if handle == preferred then return window, #open end
            if not bestAt or openedAt[handle] > bestAt then best, bestAt = window, openedAt[handle] end
        end
        return best, #open
    end
    -- The next open window after the one read now.
    function A.cycle(now)
        local open = openWindows(now)
        if #open < 2 then return false end
        local current = A.window(now)
        for i, window in ipairs(open) do
            if window == current then preferred = id(open[i % #open + 1]); return true end
        end
        preferred = id(open[1])
        return true
    end

    local function call(handler, ...)
        if type(handler) ~= "function" then return false end
        local ok, err = pcall(handler, ...)
        if not ok then ui.log("mod window handler: " .. tostring(err)) end
        return ok
    end

    function A.inspect(window)
        local title = shown(field(window, "Label")) or ui.translate("ModWindow", "Mod window")
        local snapshot = { key = "ModWindow/" .. title, title = title, entries = {}, noGameFocus = true,
            stopTitles = { tabs = ui.translate("ModWindowTabs", "Tabs"), content = title } }
        local bindings, nodes = {}, 0
        -- A separator line ends what a control's description can be.
        local separated = false
        local function add(entry, binding)
            if #snapshot.entries >= MAX_ENTRIES then return end
            binding.afterSeparator = separated
            separated = false
            snapshot.entries[#snapshot.entries + 1] = entry
            bindings[entry.key] = binding
        end
        local tabSignature = {}
        local function walk(object, parent)
            nodes = nodes + 1
            if nodes > MAX_NODES or #snapshot.entries >= MAX_ENTRIES then return end
            if not visible(object) then return end
            local t = kind(object)
            if SKIP[t] then return end
            if t == "Separator" then separated = true; return end
            local key = "imgui/" .. id(object)
            local label = shown(field(object, "Label"))
            if t == "TabBar" then
                local tabs = {}
                for _, tab in ipairs(children(object)) do
                    if kind(tab) == "TabItem" and visible(tab) then tabs[#tabs + 1] = tab end
                end
                local bar = id(object)
                local chosen
                for _, tab in ipairs(tabs) do if id(tab) == currentTab[bar] then chosen = tab end end
                chosen = chosen or tabs[1]
                if chosen then currentTab[bar] = id(chosen) end
                for i, tab in ipairs(tabs) do
                    add({ key = "imgui/" .. id(tab), label = shown(field(tab, "Label")) or tostring(i), stop = "tabs",
                        role = "Tab", selected = tab == chosen, activate = true },
                        { imgui = tab, tabBar = bar })
                end
                if chosen then
                    tabSignature[#tabSignature + 1] = id(chosen)
                    for _, child in ipairs(children(chosen)) do walk(child, parent) end
                end
                return
            end
            if t == "CollapsingHeader" or t == "Tree" then
                local open
                if t == "CollapsingHeader" then open = field(object, "Open") == true
                else open = treeOpen[id(object)] == true end
                add({ key = key, label = label or "", stop = "content", role = "Button", expandable = true,
                    expanded = open, parent = parent }, { imgui = object, header = t })
                if open then for _, child in ipairs(children(object)) do walk(child, key) end end
                return
            end
            if CONTAINERS[t] then
                for _, child in ipairs(children(object)) do walk(child, parent) end
                return
            end
            local entry = { key = key, label = label or "", stop = "content", parent = parent }
            local binding = { imgui = object, type = t }
            -- Page arrows and page counts are the list's own parts, never a setting's description.
            local raw = tostring(field(object, "Label") or ""):gsub("##.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
            binding.pager = raw == "<" or raw == ">" or raw:match("^%d+%s*/%s*%d+$") ~= nil
            binding.previousPage = raw == "<"
            local _, pageCount = raw:match("^(%d+)%s*/%s*(%d+)$")
            binding.singlePage = pageCount ~= nil and tonumber(pageCount) <= 1
            -- The box it is drawn in: a description belongs to a control in the same box (a table
            -- cell), never to one in the next column.
            local box = field(object, "ParentElement")
            binding.container = box and id(box) or ""
            if t == "Text" or t == "BulletText" or t == "TextLink" then
                if not label then return end
                entry.role = "Text"; binding.passive = true
                if t == "TextLink" then entry.role, entry.activate, binding.passive = "Button", true, nil end
            elseif t == "SeparatorText" then
                if not label then return end
                entry.role = "String"; binding.passive = true
            elseif t == "Button" or t == "ImageButton" or t == "Selectable" or t == "MenuItem" then
                entry.role = "Button"; entry.activate = true
                if t == "Selectable" and field(object, "Selected") == true then entry.selected = true end
                if not label then entry.label = ui.translate("ModWindowButton", "button") end
            elseif t == "Checkbox" then
                entry.role = "TickBox"; entry.value = field(object, "Checked") == true; entry.activate = true
            elseif t == "RadioButton" then
                entry.role = "RadioButton"; entry.selected = field(object, "Active") == true; entry.activate = true
            elseif t == "Combo" then
                local options, index = field(object, "Options"), field(object, "SelectedIndex")
                entry.role = "ComboBox"; entry.adjust = true
                if (type(options) == "table" or type(options) == "userdata") and type(index) == "number" then
                    entry.value = options[index + 1]
                end
            elseif t == "SliderInt" or t == "SliderScalar" or t == "DragInt" or t == "DragScalar"
                or t == "InputInt" or t == "InputScalar" then
                local value = field(object, "Value")
                local number = (type(value) == "table" or type(value) == "userdata") and value[1] or value
                entry.role = "Slider"; entry.adjust = true
                if type(number) == "number" then
                    entry.value = (t:find("Int") and string.format("%d", number)) or string.format("%g", number)
                end
            elseif t == "InputText" then
                entry.role = "Edit"; entry.value = field(object, "Text"); binding.passive = true
            elseif t == "ProgressBar" then
                local value = field(object, "Value")
                entry.role = "Text"; binding.passive = true
                if type(value) == "number" then entry.value = string.format("%d%%", math.floor(value * 100 + 0.5)) end
                if not label then entry.label = ui.translate("ModWindowProgress", "progress") end
            else
                if not label then return end
                entry.role = "Text"; binding.passive = true
            end
            if entry.label == "" and entry.value == nil then return end
            binding.sameLine = field(object, "SameLine") == true
            add(entry, binding)
        end
        for _, child in ipairs(children(window)) do walk(child, nil) end
        -- A control with no label of its own is named by the text beside it, as a sighted player
        -- reads it (MCM: a checkbox, then its name on the same line; a name, then its list).
        local merged, entries = {}, snapshot.entries
        local i = 1
        while i <= #entries do
            local entry = entries[i]
            local binding = bindings[entry.key]
            local control = entry.label == "" and not binding.passive
            local nextEntry = entries[i + 1]
            local nextBinding = nextEntry and bindings[nextEntry.key]
            local previous = merged[#merged]
            local previousBinding = previous and bindings[previous.key]
            if control and nextEntry and nextBinding.passive and nextEntry.role == "Text" and nextBinding.sameLine then
                entry.label = nextEntry.label
                bindings[nextEntry.key] = nil
                merged[#merged + 1] = entry
                i = i + 2
            else
                if control and previous and previousBinding and previousBinding.passive and previous.role == "Text"
                    and previous.parent == entry.parent then
                    entry.label = previous.label
                    bindings[previous.key] = nil
                    merged[#merged] = entry
                else
                    merged[#merged + 1] = entry
                end
                i = i + 1
            end
        end
        -- A line of text right after a control, before the next separator, describes it (Trials:
        -- a separator, a checkbox, its description): said with the control, as one setting.
        local described = {}
        for _, entry in ipairs(merged) do
            local binding = bindings[entry.key]
            local previous = described[#described]
            local previousBinding = previous and bindings[previous.key]
            if binding and binding.passive and entry.role == "Text" and not binding.afterSeparator and previous
                and previousBinding and not previousBinding.passive and not previous.reason
                and not binding.pager and not previousBinding.pager and binding.container == previousBinding.container
                and previous.parent == entry.parent and previous.stop == entry.stop then
                previous.reason = entry.label
                bindings[entry.key] = nil
            else
                described[#described + 1] = entry
            end
        end
        -- A list of one page needs no page arrows nor "page 1 of 1".
        local onePage = {}
        for _, entry in ipairs(described) do
            local binding = bindings[entry.key]
            if binding and binding.singlePage then onePage[binding.container] = true end
        end
        if next(onePage) then
            local kept = {}
            for _, entry in ipairs(described) do
                local binding = bindings[entry.key]
                if binding and binding.pager and onePage[binding.container] then
                    if binding.previousPage then kept.namedList = true end
                    bindings[entry.key] = nil
                    if kept.namedList and #kept > 0 then
                        local before = kept[#kept]
                        if before.role == "Text" and bindings[before.key] and bindings[before.key].passive then before.role = "String" end
                    end
                    kept.namedList = nil
                else
                    kept[#kept + 1] = entry
                end
            end
            kept.namedList = nil
            described = kept
        end
        -- A line of text over a paged list names it (Trials: "Scenarios", then its page arrows).
        for i, entry in ipairs(described) do
            local binding, nextEntry = bindings[entry.key], described[i + 1]
            local nextBinding = nextEntry and bindings[nextEntry.key]
            if binding and binding.passive and entry.role == "Text" and nextBinding and nextBinding.previousPage then
                entry.role = "String"
            end
        end
        -- Headings cut the content into zones: Ctrl+Up and Down jump between them.
        local region
        for _, entry in ipairs(described) do
            if entry.stop == "content" then
                if entry.role == "String" then
                    region = entry.key
                    snapshot.regionTitles = snapshot.regionTitles or {}
                    snapshot.regionTitles[region] = entry.label
                end
                entry.region = region
            end
        end
        snapshot.entries = described
        -- A line of text straight in the window, outside its tabs, is the mod's message line
        -- (Trials: "Templates reset", gone after 2 s): said once each time it says something new,
        -- only the part it added when it grows ("Resetting templates... Templates reset").
        local windowId = id(window)
        local note = {}
        for _, entry in ipairs(described) do
            local binding = bindings[entry.key]
            if binding and binding.passive and entry.role == "Text" and binding.container == windowId then
                note[#note + 1] = entry.label
            end
        end
        local line = table.concat(note, " ")
        local last = notes[windowId] or { text = "", serial = 0 }
        snapshot.passiveScope = "imgui/" .. windowId
        if line ~= "" and line ~= last.text then
            local said = last.text ~= "" and line:sub(1, #last.text) == last.text and line:sub(#last.text + 1):gsub("^%s+", "") or line
            last = { text = line, serial = last.serial + 1, said = said }
        elseif line == "" then
            last = { text = "", serial = last.serial }
        end
        notes[windowId] = last
        if line ~= "" then snapshot.passiveSpeech = { key = last.serial, text = last.said } end
        if #snapshot.entries == 0 then return nil, "empty mod window: " .. title end
        local _, open = A.window(ui.now and ui.now() or 0)
        if (open or 0) > 1 then
            snapshot.switchKey = "imgui/switch"
            bindings["imgui/switch"] = { switch = true }
        end
        -- Escape closes the window, as its own close button does.
        snapshot.back = "imgui/close"
        bindings["imgui/close"] = { close = window }
        snapshot.context = "imgui/" .. id(window) .. "/" .. table.concat(tabSignature, ",")
        return snapshot, bindings
    end

    -- Press, change or open one element as a click does.
    function A.perform(binding, action, direction)
        if binding.switch then return A.cycle(ui.now and ui.now() or 0) end
        if binding.close then
            local window = binding.close
            pcall(function() window.Open = false end)
            call(field(window, "OnClose"), window)
            return true
        end
        local object = binding.imgui
        if not object then return false end
        if action == "focus" then return true end
        if binding.passive then return false end
        local t = binding.type
        if binding.tabBar then
            if action ~= "activate" then return false end
            currentTab[binding.tabBar] = id(object)
            return true
        end
        if binding.header then
            local open
            if binding.header == "CollapsingHeader" then open = field(object, "Open") == true
            else open = treeOpen[id(object)] == true end
            if action == "expand" then open = true elseif action == "collapse" then open = false
            elseif action == "activate" then open = not open else return false end
            pcall(function() object:SetOpen(open) end)
            if binding.header == "Tree" then treeOpen[id(object)] = open end
            call(field(object, open and "OnExpand" or "OnCollapse"), object)
            return true
        end
        if action == "activate" then
            if t == "Checkbox" then
                local checked = not (field(object, "Checked") == true)
                pcall(function() object.Checked = checked end)
                call(field(object, "OnChange"), object, checked)
                call(field(object, "OnClick"), object)
                return true
            elseif t == "RadioButton" then
                local changed = call(field(object, "OnChange"), object, field(object, "Active") == true)
                local clicked = call(field(object, "OnClick"), object)
                return changed or clicked
            elseif t == "Selectable" then
                pcall(function() object.Selected = not (field(object, "Selected") == true) end)
                local clicked = call(field(object, "OnClick"), object)
                return clicked or field(object, "OnClick") == nil
            end
            return call(field(object, "OnClick"), object)
        end
        if action == "adjust" and type(direction) == "number" then
            if t == "Combo" then
                local options, index = field(object, "Options"), field(object, "SelectedIndex")
                local count = (type(options) == "table" or type(options) == "userdata") and #options or 0
                if type(index) ~= "number" or count == 0 then return false end
                local nextIndex = index + direction
                if nextIndex < 0 or nextIndex >= count then return false end
                pcall(function() object.SelectedIndex = nextIndex end)
                call(field(object, "OnChange"), object, nextIndex)
                return true
            end
            local value = field(object, "Value")
            local isVector = type(value) == "table" or type(value) == "userdata"
            local number = isVector and value[1] or value
            if type(number) ~= "number" then return false end
            local low, high = field(object, "Min"), field(object, "Max")
            low = (type(low) == "table" or type(low) == "userdata") and low[1] or low
            high = (type(high) == "table" or type(high) == "userdata") and high[1] or high
            local step = 1
            if not t:find("Int") then
                step = (type(low) == "number" and type(high) == "number" and high > low) and (high - low) / 100 or 0.1
            end
            local nextValue = number + direction * step
            if type(low) == "number" then nextValue = math.max(low, nextValue) end
            if type(high) == "number" then nextValue = math.min(high, nextValue) end
            if nextValue == number then return false end
            local written
            if isVector then
                written = { nextValue, value[2] or 0, value[3] or 0, value[4] or 0 }
            else written = nextValue end
            pcall(function() object.Value = written end)
            call(field(object, "OnChange"), object, written)
            return true
        end
        return false
    end
    return A
end

return M
