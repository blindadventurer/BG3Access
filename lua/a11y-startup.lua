-- Passive announcements from LoadingScreen.xaml and SplashScreen.xaml.
-- No graph nodes, focus changes, commands, or input subscriptions.
local M = {}

local function read(object, name)
    if not object then return nil end
    local found, value = Ext.Graph.Read(object, name)
    if found then return value end
end

local function visible(object)
    local visibility = read(object, "Visibility")
    return read(object, "IsVisible") ~= false and read(object, "Opacity") ~= 0
        and visibility ~= "Collapsed" and visibility ~= "Hidden"
end

local function walk(root, visit, limit, depthLimit)
    local seen, count = {}, 0
    local function visitNode(object, depth)
        if not object or seen[tostring(object)] then return end
        if count >= limit or depth > depthLimit then error("Startup UI scan limit exceeded") end
        seen[tostring(object)] = true
        count = count + 1
        if not visible(object) or visit(object) then return end
        for _, child in ipairs(Ext.Graph.Children(object)) do visitNode(child, depth + 1) end
    end
    visitNode(root, 0)
end

local function isHandle(s)
    if type(s) ~= "string" then return false end
    local h = s:match("^(h[%xg]+);?%d*$")
    return h ~= nil and #h >= 24 and #h <= 48
end
local function rendered(object)
    local value = read(object, "Text")
    if type(value) ~= "string" or value:match("^ResStr_") or value:match("^ls::") then return nil end
    if isHandle(value) then return nil end
    return _G.A11y.unmarkup(value)
end

-- A tip or prompt with the game's input pictures in it: name each picture where it stands, the
-- pad's button on the controller layout and the key's Shortcut on the keyboard one (the shared
-- reader is TutorialGraph.inputGlyphText). Nil when the text has no picture, so every other
-- text keeps its rendered Text exactly as before.
local function glyphText(object, controller)
    local tutorial, source, graph = _G.TutorialGraph, _G.TooltipSource, _G.GraphHost
    if not (tutorial and tutorial.inputGlyphText and source and graph and graph.ui) then return nil end
    local ui = graph.ui()
    local glyphs = { read = read,
        renderedText = function(inline) return source.renderedText(ui, inline) end,
        inputName = function(event)
            if controller then return ui.buttonName and ui.buttonName(read(event, "IEventID")) end
            return ui.text(read(event, "Shortcut"))
        end }
    local ok, value, named = pcall(tutorial.inputGlyphText, glyphs, object)
    if not ok or not value or named == 0 then return nil end
    value = _G.A11y.unmarkup(value):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return value ~= "" and value or nil
end

local function findNamed(root, name)
    local found
    walk(root, function(object)
        if found then return true end
        if read(object, "Name") == name then found = object; return true end
    end, 1024, 32)
    return found
end

function M.snapshot()
    if not Ext.Graph then return nil, "absent" end
    local root = Ext.Graph.GetRoot()
    if not root then return nil, "absent" end
    local loading, splash
    walk(root, function(object)
        if tostring(object.Type or ""):match("UIWidget$") then
            local name = read(object, "ContextName")
            if type(name) ~= "string" or name == "" then name = read(object, "Name") end
            if name == "LoadingScreen" then loading = object
            elseif name == "SplashScreen" then splash = object end
            return true
        end
    end, 256, 16)

    -- The loading overlay wins if the underlying splash has already been built.
    local widget = loading or splash
    if not widget then return nil, "absent" end
    local model = read(widget, "DataContext")
    local controller = read(read(model, "Data"), "UIInputMethod") == "Controller"
    if loading then
        local hints = findNamed(widget, "LoadingHints")
        if not hints then return nil, "LoadingScreen: LoadingHints not visible" end
        -- The misspelling is the actual DCLoadingScreen property used by XAML.
        local selected = read(model, "VisibileHintIndex")
        local items = read(model, "LoadingHints")
        local selectedItem
        if items and type(selected) == "number" and selected >= 0 and selected % 1 == 0 then
            if selected < #items then selectedItem = items[selected + 1] end
        end
        local candidates, tags = {}, {}
        walk(hints, function(object)
            if tostring(object.Type or "") == "TextBlock" then
                local tag = read(object, "Tag")
                tags[#tags + 1] = tostring(tag)
                -- The SE boxed-number conversion currently exposes an address
                -- as Tag (live: selected=1, Tag=1624340840). Match the rendered
                -- hint's data object to the selected collection item instead.
                local matches = selectedItem and tostring(read(object, "DataContext")) == tostring(selectedItem)
                if matches or (not items and (selected == nil or tag == selected)) then
                    local value = glyphText(object, controller) or rendered(object)
                    if value then candidates[#candidates + 1] = value end
                end
                return true
            end
        end, 1024, 32)
        -- During a crossfade, never guess between two visible tips if the
        -- authoritative index is temporarily unavailable.
        if #candidates ~= 1 then return nil, "LoadingScreen: selected=" .. tostring(selected)
            .. " item=" .. tostring(selectedItem) .. " visibleTags=" .. table.concat(tags, ",")
            .. " matchingText=" .. #candidates end
        return { screen = "LoadingScreen", context = tostring(widget),
            text = candidates[1], index = selected }
    end

    if read(read(model, "Data"), "SkipSplashScreen") == true then return nil end
    local content = findNamed(widget, "splashContent")
    if not content then return nil end
    local prompt
    walk(content, function(object)
        if prompt then return true end
        if tostring(object.Type or "") == "TextBlock" then prompt = glyphText(object, controller) or rendered(object); return true end
    end, 160, 20)
    if prompt then return { screen = "SplashScreen", context = tostring(widget), text = prompt } end
end

function M.new(host)
    local reader = { lastScan = -math.huge }
    -- A screen already said is looked at once a second: on the loading screen one look took about
    -- 146 ms (live 2026-12-13), ten a second held the game near 7 frames while it loaded. A new
    -- tip is said within that second; until something is said, ten looks a second.
    function reader.tick()
        local now = host.time()
        if now - reader.lastScan < (reader.settled and 1000 or 100) then return end
        reader.lastScan = now
        reader.settled = false
        local ok, snapshot, reason = pcall(host.snapshot)
        if not ok then
            reader.pending = nil
            if reader.error ~= tostring(snapshot) then host.log(tostring(snapshot)) end
            reader.error = tostring(snapshot)
            return
        end
        reader.error = nil
        if not snapshot then
            reader.pending = nil
            if reason == "absent" then reader.spoken = nil end
            if reason and reason ~= "absent" and reason ~= reader.skipReason then host.trace("skip " .. reason) end
            reader.skipReason = reason
            return
        end
        reader.skipReason = nil
        local key = snapshot.context .. "/" .. snapshot.screen .. "/" .. snapshot.text
        if key == reader.spoken then reader.pending = nil; reader.settled = true; return end
        if reader.pending ~= key then
            reader.pending, reader.since = key, now
            return
        end
        -- Give generated inline runs and the fade-in a moment to settle. A
        -- screen that closes before this point must never speak afterward.
        if now - reader.since < 200 then return end
        if host.speak(snapshot.text, true) then
            reader.spoken, reader.pending = key, nil
            host.trace("screen=" .. snapshot.screen .. " hint=" .. tostring(snapshot.index))
        end
    end
    return reader
end

local reader, subscription
function M.start()
    if subscription then return true end
    if not Ext.Graph then return false end
    reader = M.new({
        snapshot = M.snapshot,
        time = Ext.Utils.MonotonicTime,
        speak = function(text, interrupt) return _G.A11y.say(text, interrupt) end,
        log = function(message) Ext.Utils.PrintError("[startup] " .. message) end,
        trace = function(message) Ext.Utils.Print("[startup] " .. message) end,
    })
    subscription = Ext.Events.Tick:Subscribe(reader.tick)
    return subscription ~= nil
end
function M.stop()
    if subscription then Ext.Events.Tick:Unsubscribe(subscription) end
    subscription, reader = nil, nil
end
return M
