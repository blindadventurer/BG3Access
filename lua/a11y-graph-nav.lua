-- Graph policy and screen lifecycle. Host functions are injected for offline tests.
local M = {}
local BASE_KEYS = { "UP", "DOWN", "LEFT", "RIGHT", "TAB", "HOME", "END", "RETURN", "KP_ENTER", "SPACE" }

function M.new(host, K, T)
    T = T or _G.Tooltips
    local n = { active = false, states = {}, serial = 0, lastScan = -math.huge }
    local openTooltip
    local function trace(message) if host.trace then host.trace(message) end end
    K.hooks.positionText = function(i, count) return i .. host.translate(" of ") .. count end
    K.hooks.expandedStateText = function(expanded) return host.translate(expanded and "expanded" or "collapsed") end
    local roles = { TickBox = "checkbox", Slider = "slider", ComboBox = "list", String = "heading" }

    local function makeRender()
        local snapshot = n.snapshot
        if not snapshot then return nil end
        local b = K.newBuilder(n.state)
        local stop
        for _, entry in ipairs(snapshot.entries) do
            if stop ~= entry.stop then stop = entry.stop; b:beginStop(stop) end
            local parts = { K.part(entry.label, "label") }
            if entry.value ~= nil then
                local value = entry.value
                if type(value) == "boolean" then value = host.translate(value and "on" or "off") end
                parts[#parts + 1] = K.part(tostring(value), "value")
            end
            if roles[entry.role] then parts[#parts + 1] = K.part(host.translate(roles[entry.role]), "role") end
            if entry.selected then parts[#parts + 1] = K.part(host.translate("selected"), "selected") end
            if entry.enabled == false then parts[#parts + 1] = K.part(host.translate("unavailable"), "enabled") end
            b:add(entry.key, { announcements = parts, onTooltip = function() openTooltip(entry.key) end })
        end
        return b:build()
    end

    local function entryFor(key)
        for _, entry in ipairs(n.snapshot.entries) do if entry.key == key then return entry end end
    end

    local function announce(from, title)
        local key = n.state.curKey and n.state.curKey.key
        if not key then return end
        local line = K.compose(n.graph.render, from, key)
        if title and line then line = title .. ". " .. line end
        local entry = entryFor(key)
        local previous = from and entryFor(from)
        if not title and entry and previous and entry.stop ~= previous.stop then
            local group = n.snapshot.stopTitles and n.snapshot.stopTitles[entry.stop]
            if group and line and group ~= entry.label then line = group .. ". " .. line end
        end
        if entry and (entry.role == "ComboBox" or entry.role == "Slider") then
            trace("value screen=" .. n.snapshot.key .. " key=" .. key .. " source=" .. tostring(entry.valueSource)
                .. " value=" .. tostring(entry.value))
        end
        if line then host.speak(line, true) end
        n.lastKey = key
        n.lastText = K.leafText(n.graph:current())
    end

    n.reader = T.reader(K, {
        translate = host.translate, speak = host.speak, log = host.log,
        open = function(target) return host.tooltip(n.tooltipContext, n.tooltipKey, target) end,
    })
    local function renewContext()
        host.release()
        n.serial = n.serial + 1
        n.context = n.snapshot.context .. "/" .. n.serial
    end
    openTooltip = function(key, deadline)
        local page, reason
        if n.waitingFocus then reason = "pending"
        else
            local ok
            ok, page, reason = pcall(host.tooltip, n.snapshot.context, key)
            if not ok then host.log(page); page, reason = nil, nil end
        end
        if reason == "pending" and (not deadline or host.time() < deadline) then
            n.waitingTooltip = { key = key, context = n.snapshot.context, deadline = deadline or host.time() + 1000,
                requestedAt = host.time() }
            return
        end
        n.waitingTooltip = nil
        if page then
            n.tooltipContext, n.tooltipKey = n.snapshot.context, key
            if n.reader.push(page) then renewContext(); trace("tooltip open key=" .. key) end
        else host.speak(host.translate("No tooltip"), true) end
    end

    local function focusAndAnnounce(from, title, deadline)
        local key = n.state.curKey.key
        local focused, reason = host.perform(n.snapshot.context, key, "focus", from)
        local entry = entryFor(key)
        if reason == "pending" or (entry and entry.ready == false) then
            n.waitingFocus = { key = key, from = from, title = title, deadline = deadline or host.time() + 1000 }
            if not deadline then trace("realize key=" .. key) end
            return
        end
        n.waitingFocus = nil
        trace("focus key=" .. key .. " dispatched=" .. tostring(focused))
        announce(from, title)
    end

    local function detach(reason)
        reason = reason or "stopped"
        if n.active or reason ~= n.reason then
            trace("detach screen=" .. tostring(n.snapshot and n.snapshot.key) .. " reason=" .. reason)
        end
        host.release()
        n.active, n.snapshot, n.graph, n.lastKey, n.lastText = false, nil, nil, nil, nil
        n.waitingFocus = nil
        n.waitingTooltip = nil
        n.pendingAttach = nil
        n.reader.clear()
        n.reason = reason
    end

    local function attach(snapshot)
        local changed = not n.snapshot or n.snapshot.context ~= snapshot.context
        local fresh = changed and not n.states[snapshot.key]
        local oldKey = n.lastKey
        if changed then
            host.release()
            n.waitingFocus = nil
            n.waitingTooltip = nil
            n.reader.clear()
            n.serial = n.serial + 1
            n.state = n.states[snapshot.key] or K.newState()
            n.states[snapshot.key] = n.state
            n.graph = K.newGraph(makeRender, n.state)
            oldKey = nil
        end
        n.snapshot = snapshot
        n.context = snapshot.context .. "/" .. n.serial
        if not n.graph:rerender() or not n.graph:current() then detach("empty graph"); return end
        if fresh and snapshot.initialKey then n.graph:focus(snapshot.initialKey) end
        if n.pendingFocus then
            n.graph:focus(n.pendingFocus)
            n.pendingFocus = nil
        end
        n.active = true
        n.reason = nil
        local key = n.state.curKey.key
        local currentText = K.leafText(n.graph:current())
        if n.reader.depth() > 0 then
            if key == n.tooltipKey then
                n.lastKey, n.lastText = key, currentText
                return -- the reader owns speech; the parent is only validated
            end
            n.reader.clear()
            renewContext()
        end
        if changed then
            trace("attach screen=" .. snapshot.key .. " focus=" .. key .. " entries=" .. #snapshot.entries
                .. " options=" .. tostring(snapshot.optionCount) .. " realized=" .. tostring(snapshot.realizedCount))
            local title = snapshot.title or host.translate(snapshot.settings and "Options" or "Main menu")
            focusAndAnnounce(nil, title)
        elseif n.waitingFocus then
            local pending = n.waitingFocus
            if pending.key ~= key then n.waitingFocus = nil
            elseif host.time() >= pending.deadline then
                n.waitingFocus = nil
                host.log("Timed out realizing setting: " .. key)
                host.speak(host.translate("unavailable"), true)
                n.lastKey, n.lastText = key, currentText
            else focusAndAnnounce(pending.from, pending.title, pending.deadline) end
        elseif oldKey ~= key or n.lastText ~= currentText then
            announce(oldKey)
        end
    end

    local function publish()
        if not n.active then return end
        local keys = {}
        for _, key in ipairs(BASE_KEYS) do keys[#keys + 1] = key end
        if n.snapshot.back or n.reader.depth() > 0 then keys[#keys + 1] = "ESCAPE" end
        if not host.publish(n.context, keys) then detach("input policy unavailable") end
    end

    local function operate(key, shift)
        if n.reader.depth() > 0 then
            local depth = n.reader.depth()
            n.reader.key(key)
            if n.reader.depth() ~= depth then
                renewContext()
                if n.reader.depth() == 0 then announce(nil) end
            end
            return false
        end
        local before = n.state.curKey.key
        local entry = entryFor(before)
        if not entry then return end
        local action, direction
        if key == "UP" or key == "DOWN" then
            n.graph:move(key == "UP" and "up" or "down")
        elseif key == "LEFT" or key == "RIGHT" then
            direction = key == "LEFT" and -1 or 1
            if entry.adjust and entry.enabled ~= false then action = "adjust"
            else n.graph:move(direction == -1 and "left" or "right") end
        elseif key == "HOME" or key == "END" then
            n.graph:moveToEdge(key == "HOME" and "up" or "down")
        elseif key == "TAB" then
            local stops, current = n.graph:stopsOf(), n.graph:currentStop()
            for i, stop in ipairs(stops) do
                if stop == current then
                    local nextIndex = ((i - 1 + (shift and -1 or 1)) % #stops) + 1
                    n.graph:focusStop(stops[nextIndex]); break
                end
            end
        elseif key == "RETURN" or key == "KP_ENTER" then
            if entry.activate and entry.enabled ~= false then action = "activate" end
        elseif key == "ESCAPE" and n.snapshot.back then
            before, action = n.snapshot.back, "activate"
        elseif key == "SPACE" then
            n.graph:tooltip()
        end
        if action then
            n.waitingTooltip = nil
            -- Consume the rest of this burst before entering a handler that can
            -- replace the UI. The next tick resolves fresh controls and state.
            host.release()
            n.serial = n.serial + 1
            if action == "activate" and entry.stop == "tabs" and before == entry.key then n.pendingFocus = before end
            local dispatched = host.perform(n.snapshot.context, before, action, direction, shift)
            trace("action=" .. action .. " screen=" .. n.snapshot.key .. " key=" .. before
                .. " dispatched=" .. tostring(dispatched))
            n.lastScan = -math.huge
            if not dispatched then
                host.log("Action unavailable: " .. before)
                host.speak(host.translate("unavailable"), true)
            end
            return true
        end
        if n.state.curKey.key ~= before then
            n.waitingTooltip = nil
            focusAndAnnounce(before)
        end
        return false
    end

    function n.tick()
        local ok, err = pcall(function()
            local context, key, shift = host.poll()
            local now = host.time()
            if key or now - n.lastScan >= 100 then
                local snapshot, reason = host.snapshot()
                n.lastScan = now
                if not snapshot then detach(reason); return end
                if snapshot.attachDelay and (not n.snapshot or n.snapshot.context ~= snapshot.context) then
                    local keys = {}
                    for _, entry in ipairs(snapshot.entries) do keys[#keys + 1] = entry.key end
                    local signature = snapshot.context .. "|" .. table.concat(keys, "|")
                    if not n.pendingAttach or n.pendingAttach.signature ~= signature then
                        n.pendingAttach = { signature = signature, since = now }
                    end
                    if now - n.pendingAttach.since < snapshot.attachDelay then
                        n.active = false
                        host.release()
                        return
                    end
                end
                n.pendingAttach = nil
                attach(snapshot)
            end
            if not n.active then return end
            if key and context == n.context then
                if operate(tostring(key), shift) then return end
            end
            local pending = n.waitingTooltip
            if pending then
                if pending.context ~= n.snapshot.context or pending.key ~= n.state.curKey.key then n.waitingTooltip = nil
                elseif now > pending.requestedAt then openTooltip(pending.key, pending.deadline) end
            end
            publish()
        end)
        if not ok then
            detach("adapter error")
            if n.lastError ~= tostring(err) then host.log(err); n.lastError = tostring(err) end
        else n.lastError = nil end
    end
    function n.start()
        if n.subscription then return true end
        host.release()
        n.subscription = assert(host.subscribe(n.tick), "Graph Tick subscription failed")
        return true
    end
    function n.stop()
        if n.subscription then host.unsubscribe(n.subscription); n.subscription = nil end
        detach()
        n.states = {}
    end
    function n.status()
        return { active = n.active, screen = n.snapshot and n.snapshot.key,
            focus = n.state and n.state.curKey and n.state.curKey.key, error = n.lastError, reason = n.reason,
            tooltipDepth = n.reader.depth(), tooltipFocus = n.reader.focus() }
    end
    return n
end

local instance
function M.start()
    if not Ext.Graph then return false end
    if not instance then instance = M.new(_G.GraphHost, _G.GraphCore) end
    return instance.start()
end
function M.stop() if instance then instance.stop(); instance = nil end end
function M.owns() return instance and instance.active and Ext.Graph.IsKeyboardMode() or false end
function M.status() return instance and instance.status() or { active = false } end
return M
