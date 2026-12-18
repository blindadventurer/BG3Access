-- Graph policy and screen lifecycle. Host functions are injected for offline tests.
local M = {}
local BASE_KEYS = { "UP", "DOWN", "LEFT", "RIGHT", "TAB", "HOME", "END", "RETURN", "KP_ENTER", "SPACE" }
-- A device change tears one twin's widgets down and builds the other's a few frames later.
-- Within this window the same screen coming back in the other mode is the same screen.
local TWIN_GRACE = 1500

-- The pad on a followed screen, through the extender's PadInput chords and the buttons of
-- a11y-world-keys.lua (P). Back + Y opens the tooltip reader where the game's cursor is, as
-- Space does on the keyboard; Back + X says the screen's prompts, both triggers the prompts and
-- the layer's own buttons (Ctrl+F1 the keys on a keyboard screen). While the reader is open the
-- bare buttons of the navigation settings menu stand for its keys (d-pad, A, B), with d-pad left
-- and right as its Home and End; everything else stays the game's.
local READER_KEY = { LEFT = "HOME", RIGHT = "END" }

local PAD_STEP = { UP = -1, LEFT = -1, DOWN = 1, RIGHT = 1 }
function M.new(host, K, T, P)
    T = T or _G.Tooltips
    local n = { active = false, states = {}, stateContexts = {}, passiveSpeech = {}, gapsNoted = {}, serial = 0,
        lastScan = -math.huge }
    local pad = P and P.padChord and P.padMenu
        -- Back alone opens the reader, as Space does on the keyboard: the game binds it to pinning
        -- a tooltip, which shows a picture and says nothing, so the game's own Back moves to Back + Y.
        and { open = P.padChord("BACK"), gameBack = P.padChord("Y", "BACK"), prompts = P.padChord("X", "BACK"),
            keyHelp = P.padButtons.TRIGGERS and P.padChord("TRIGGERS"),
            back = P.padButtons and P.padButtons.BACK, keys = {} } or nil
    if pad then for button, key in pairs(P.padMenu) do pad.keys[P.padChord(button)] = key end end
    -- A page of the layer's own on a screen the game drives (snapshot.padOwn, the BG3Access tab on
    -- the pad's Options): besides the d-pad, A and B, every other button the game's page underneath
    -- would answer is held back, and does nothing, so no press changes a setting of the game's
    -- that is not said (review of #51, 2026-12-18). The bumpers are taken only where the snapshot
    -- names an entry for them (padShoulders); View stays the reader's, both triggers the key list.
    if pad then
        pad.held = {}
        for _, button in ipairs({ "X", "Y", "START", "LEFTSTICK", "RIGHTSTICK", "LEFTTRIGGER", "RIGHTTRIGGER" }) do
            pad.held[#pad.held + 1] = P.padChord(button)
        end
        pad.shoulders = { [P.padChord("LEFTSHOULDER")] = "LEFT", [P.padChord("RIGHTSHOULDER")] = "RIGHT" }
    end
    local openTooltip
    local function trace(message) if host.trace then host.trace(message) end end
    local function clearTooltips()
        if not host.clearTooltips then return end
        local ok, err = pcall(host.clearTooltips)
        if not ok then host.log(err) end
    end
    K.hooks.positionText = function(i, count) return host.format("PositionOf", "%s of %s", i, count) end
    K.hooks.expandedStateText = function(expanded) return (expanded and host.translate("Expanded", "expanded") or host.translate("Collapsed", "collapsed")) end
    local roles = { TickBox = "checkbox", Slider = "slider", ComboBox = "list", String = "heading", Edit = "text field",
        RadioButton = "radio button", Tab = "tab" }
    local function spokenValue(value)
        if type(value) == "boolean" then return (value and host.translate("On", "on") or host.translate("Off", "off")) end
        return value ~= nil and tostring(value) or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty")
    end

    local function makeRender()
        n.buildProblem = nil
        local snapshot = n.snapshot
        if not snapshot then return nil end
        local b = K.newBuilder(n.state)
        local stop, region, groups = nil, nil, {}
        for _, entry in ipairs(snapshot.entries) do
            -- Tree groups: an expandable header, then its children (entry.parent), which
            -- can be headers of their own. The screen reports the expanded state;
            -- collapsed headers list no children. Close groups until the entry's parent.
            while #groups > 0 and groups[#groups] ~= entry.parent do
                b:endGroup(); groups[#groups] = nil
            end
            if stop ~= entry.stop then stop, region = entry.stop, nil; b:beginStop(stop) end
            -- Regions are zones inside one stop: arrows run through them, Ctrl+Up/Down jumps.
            if region ~= entry.region then region = entry.region; b:setRegion(region) end
            local parts = { K.part(entry.label, "label") }
            if entry.value ~= nil then
                parts[#parts + 1] = K.part(spokenValue(entry.value), "value")
            end
            if entry.speechRole ~= false and roles[entry.role] then
                parts[#parts + 1] = K.part(host.translate("GraphRole" .. entry.role, roles[entry.role]), "role")
            end
            if entry.selected then parts[#parts + 1] = K.part(host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected"), "selected") end
            if entry.enabled == false then parts[#parts + 1] = K.part(host.translate("Unavailableba691ba0", "unavailable"), "enabled") end
            if entry.reason then parts[#parts + 1] = K.part(entry.reason, "reason") end
            -- A list the game virtualises realizes only some rows, and a grid lists its focused
            -- cell last: the screen knows the real place. A grid cell with a row and a column is
            -- placed by those alone; the running count adds nothing there.
            if entry.position then
                local place = entry.position
                parts[#parts + 1] = K.part(place.row and host.format("GridPlace", "row %s, column %s", place.row, place.column)
                    or host.format("PositionOf", "%s of %s", place.index, place.count), "position")
            end
            local vtable = { announcements = parts,
                speaksOwnPosition = entry.speechPosition == false or entry.position ~= nil,
                onTooltip = function() openTooltip(entry.key) end }
            if entry.expandable then
                b:beginGroup(entry.key, vtable, entry.expanded == true)
                groups[#groups + 1] = entry.key
            else
                b:add(entry.key, vtable)
            end
        end
        for _ = 1, #groups do b:endGroup() end
        -- The builder says why it refused a screen (a key made twice); the detach line carries it,
        -- where "empty graph" alone hid the keyboard book's two close buttons (2026-12-08).
        local render, problem = b:build()
        n.buildProblem = problem
        return render
    end

    local function entryFor(key)
        for _, entry in ipairs(n.snapshot.entries) do if entry.key == key then return entry end end
    end
    local function traceValue(entry)
        if entry and (entry.role == "ComboBox" or entry.role == "Slider") then
            trace("value screen=" .. n.snapshot.key .. " key=" .. entry.key .. " source=" .. tostring(entry.valueSource)
                .. " value=" .. tostring(entry.value))
        end
    end

    -- fromStop: the stop the player last heard, when its entry is gone (an item taken).
    local function announce(from, title, fromStop, queued)
        local key = n.state.curKey and n.state.curKey.key
        if not key then return end
        local line = K.compose(n.graph.render, from, key)
        local entry = entryFor(key)
        -- An entry with nothing to say (an empty radial slot, which the game marks with its own
        -- sound) is not said, its place in the list neither; a title still is.
        if entry and entry.label == "" and entry.value == nil then line = nil end
        -- A controller box with no focus of its own (MessageBox_c): its title already holds all of it.
        -- Where the game's cursor is not yet on anything listed (a container still filling), its
        -- first landing is said when it comes: the graph's own guess is not where the game is.
        -- The layer's own page on such a screen (padOwn) has its cursor, and says where it is.
        if title and n.snapshot.follow and not n.snapshot.focusKey and not n.snapshot.padOwn then
            line = nil
            n.focusUnheard = { stop = n.snapshot.titleStop }
        end
        -- A title that names one stop (the loot window names the container) says the stop the
        -- cursor opens on when it is another, such as the player's own bag beside it.
        local titleStop = n.snapshot.titleStop
        if title and line and entry and titleStop and entry.stop ~= titleStop then
            local group = n.snapshot.stopTitles and n.snapshot.stopTitles[entry.stop]
            if group and group ~= entry.label then line = group .. ". " .. line end
        end
        if title and line and (not entry or title ~= entry.label) then line = title .. ". " .. line
        elseif title and not line and n.snapshot.follow then line = title end
        local previous = from and entryFor(from)
        local previousStop = previous and previous.stop or fromStop
        -- A line that already opens with the group's or zone's name (a bag entered from outside
        -- says its owner's header first) is not given that name a second time.
        local function opens(name)
            return line == name or line:sub(1, #name + 1) == name .. "," or line:sub(1, #name + 1) == name .. "."
        end
        if not title and entry and previousStop and entry.stop ~= previousStop then
            -- Into a stop by Tab, a screen that asks for it (snapshot.zoneOnEntry) names the zone the
            -- cursor lands in after the stop: the level-up's chosen spells said only "Empty, 1 of 2"
            -- under "Choices", with no word that these are the slots for what is picked (2026-12-13).
            local zone = n.snapshot.zoneOnEntry and entry.region and n.snapshot.regionTitles
                and n.snapshot.regionTitles[entry.region]
            if zone and line and zone ~= entry.label and not opens(zone) then line = zone .. ". " .. line end
            local group = n.snapshot.stopTitles and n.snapshot.stopTitles[entry.stop]
            if group and line and group ~= entry.label and group ~= zone and not opens(group) then line = group .. ". " .. line end
        elseif not title and entry and previous and entry.region and entry.region ~= previous.region then
            local zone = n.snapshot.regionTitles and n.snapshot.regionTitles[entry.region]
            if zone and line and zone ~= entry.label and not opens(zone) then line = zone .. ". " .. line end
        end
        traceValue(entry)
        if line then host.speak(line, not queued) end
        n.lastKey = key
        n.lastText = K.leafText(n.graph:current())
    end

    n.reader = T.reader(K, {
        translate = host.translate, speak = host.speak, log = host.log, time = host.time,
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
        if host.playtest then
            local asked = entryFor(key)
            host.playtest("tooltip", { screen = n.snapshot.key, key = key, label = asked and asked.label,
                found = page ~= nil })
        end
        if page then
            n.tooltipContext, n.tooltipKey = n.snapshot.context, key
            if n.reader.push(page) then renewContext(); trace("tooltip open key=" .. key) end
        else
            -- Which row had none, and whether the card was asked for and never came ("pending"
            -- past its second) or was never there: the host's trace says why it did not open.
            local asked = key:match("^[^/]+/[^/]+") or key
            trace("tooltip none screen=" .. tostring(n.snapshot.key) .. " key=" .. key .. " last=" .. tostring(reason))
            if host.recordGap then pcall(host.recordGap, "no tooltip: " .. tostring(n.snapshot.key) .. " " .. asked, tostring(reason)) end
            host.speak(host.translate("NoTooltip", "No tooltip"), true)
        end
    end

    local function focusAndAnnounce(from, title, deadline)
        local key = n.state.curKey.key
        -- On a controller screen the game has already put its focus there.
        if n.snapshot.follow then announce(from, title); return end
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

    -- Only a context this graph published is ever reset: the world layer owns the pad otherwise.
    local function releasePad()
        if n.padContext then
            n.padContext = nil
            host.padRelease()
        end
    end

    -- Reasons that are not a screen the layer failed to read.
    local function benign(reason)
        return reason == "no supported screen" or reason == "stopped" or reason == "game window unfocused"
            or reason == "controller input" or reason == "native UI mappings unavailable"
            or reason:find("startup screen", 1, true) ~= nil
    end
    -- A screen the layer gives back to the game because it could not read it is silent for
    -- the player. Record each such reason that lasts more than 1.5 s, so a play session
    -- leaves a list of broken screens to fix (host.recordIssue writes A11y/graph-issues.json).
    local function noteIssue(reason)
        if not host.recordIssue or benign(reason) then n.issueReason = nil; return end
        local now = host.time()
        if n.issueReason ~= reason then n.issueReason, n.issueSince, n.issueSaved = reason, now, false; return end
        if not n.issueSaved and now - n.issueSince >= 1500 then
            n.issueSaved = true
            pcall(host.recordIssue, reason)
        end
    end

    local function detach(reason)
        reason = reason or "stopped"
        noteIssue(reason)
        if n.active or reason ~= n.reason then
            trace("detach screen=" .. tostring(n.snapshot and n.snapshot.key) .. " reason=" .. reason)
            if host.blackbox then host.blackbox("detach", { screen = n.snapshot and n.snapshot.key, reason = reason }) end
        end
        clearTooltips()
        host.release()
        releasePad()
        if n.snapshot then
            n.lastScreen = { key = n.snapshot.key, follow = n.snapshot.follow == true, focus = n.lastKey, at = host.time() }
        end
        n.active, n.snapshot, n.graph, n.lastKey, n.lastText = false, nil, nil, nil, nil
        n.waitingFocus = nil
        n.waitingTooltip = nil
        n.pendingAttach = nil
        n.pendingBrowse = nil
        n.focusUnheard = nil
        if reason == "no supported screen" or reason:find("startup screen", 1, true) or reason == "stopped" then
            n.passiveSpeech = {}
        end
        n.reader.clear()
        n.reason = reason
    end

    -- The graph takes each stop as one run: a stop met again after another one left the whole
    -- screen unbuilt ("empty graph", the character sheet's tabs on 2026-12-03). Entries keep
    -- their order inside a stop and stops the order they first appear in; the adapter that
    -- split it is named once a session in the gaps.
    local function groupStops(snapshot)
        local order, byStop, last, again = {}, {}, nil, nil
        for _, entry in ipairs(snapshot.entries) do
            local stop = entry.stop or false
            if not byStop[stop] then byStop[stop] = {}; order[#order + 1] = stop
            elseif stop ~= last then again = again or stop end
            byStop[stop][#byStop[stop] + 1] = entry
            last = stop
        end
        if not again then return end
        local entries = {}
        for _, stop in ipairs(order) do
            for _, entry in ipairs(byStop[stop]) do entries[#entries + 1] = entry end
        end
        snapshot.entries = entries
        local gap = "stop met twice: " .. tostring(snapshot.key) .. "/" .. tostring(again)
        if host.recordGap and not n.gapsNoted[gap] then
            n.gapsNoted[gap] = true
            pcall(host.recordGap, gap)
        end
    end

    local function attach(snapshot)
        groupStops(snapshot)
        local changed = not n.snapshot or n.snapshot.context ~= snapshot.context
        local fresh = changed and not n.states[snapshot.key]
        -- The same screen rebuilt in place (one roll with a bonus added): the cursor is kept.
        local rebuilt = changed and n.snapshot ~= nil and snapshot.rebuildScope ~= nil
            and n.snapshot.rebuildScope == snapshot.rebuildScope
        local reset = changed and not rebuilt and snapshot.resetFocus and n.stateContexts[snapshot.key] ~= snapshot.context
        local oldKey = n.lastKey
        local oldEntry = n.snapshot and oldKey and entryFor(oldKey)
        local oldEntries = n.snapshot and n.snapshot.entries
        -- The other twin of the screen that was just up is the same screen in the other mode:
        -- no title again, and the entry only if the cursor is somewhere else.
        local before = changed and (n.snapshot and { key = n.snapshot.key, follow = n.snapshot.follow == true,
            focus = n.lastKey, at = host.time() } or n.lastScreen)
        local swap = before and before.key == snapshot.key and before.follow ~= (snapshot.follow == true)
            and host.time() - before.at <= TWIN_GRACE or false
        if changed then
            clearTooltips()
            host.release()
            n.waitingFocus = nil
            n.waitingTooltip = nil
            n.reader.clear()
            n.padBrowsed = nil
            n.focusUnheard = nil
            n.serial = n.serial + 1
            n.state = (not reset and n.states[snapshot.key]) or K.newState()
            n.states[snapshot.key] = n.state
            n.stateContexts[snapshot.key] = snapshot.context
            n.graph = K.newGraph(makeRender, n.state)
            oldKey = nil
        end
        n.snapshot = snapshot
        n.context = snapshot.context .. "/" .. n.serial
        if not n.graph:rerender() or not n.graph:current() then
            detach(n.buildProblem and ("empty graph: " .. n.buildProblem) or "empty graph"); return
        end
        if snapshot.follow then
            -- The game owns the cursor on a controller screen; the graph sits where its focus is,
            -- unless the pad has walked the graph's own cursor on a screen with none (padBrowse).
            -- On a wheel the stick moved again takes the cursor back, and A goes to the game.
            if snapshot.padUse and snapshot.focusKey and snapshot.focusKey ~= n.followKey then n.padBrowsed = nil end
            if snapshot.focusKey and not n.padBrowsed then n.graph:focus(snapshot.focusKey)
            elseif snapshot.padOwn and (fresh or reset) and snapshot.initialKey then n.graph:focus(snapshot.initialKey) end
            n.pendingFocus = nil
            if changed or snapshot.focusKey ~= n.followKey then
                local focused = snapshot.focusKey and entryFor(snapshot.focusKey)
                local place = focused and focused.position
                trace("follow screen=" .. snapshot.key .. " key=" .. tostring(snapshot.focusKey)
                    .. " source=" .. tostring(snapshot.focusSource)
                    .. (place and (" place=" .. place.index .. "/" .. place.count
                        .. (place.row and (" row=" .. place.row .. " column=" .. place.column) or "")) or ""))
            end
            n.followKey = snapshot.focusKey
        else
            if (fresh or reset) and snapshot.initialKey then n.graph:focus(snapshot.initialKey) end
            if n.pendingFocus then
                n.graph:focus(n.pendingFocus)
                n.pendingFocus = nil
            end
            -- A screen that moves the player on as the game does (the action bar's variants deck:
            -- a click on Knowledge of the Ages puts its variants where the actions were) names the
            -- entry the cursor goes to, once: the cursor lands there when the entry is listed, and
            -- the player walks on from it. It is said as any move is.
            if snapshot.landKey and snapshot.landKey ~= n.landedKey and entryFor(snapshot.landKey) then
                n.graph:focus(snapshot.landKey)
                n.landedKey = snapshot.landKey
            elseif not snapshot.landKey then n.landedKey = nil end
        end
        n.active = true
        n.reason = nil
        local spoken
        if snapshot.passiveScope then
            local speech = snapshot.passiveSpeech
            -- Keep only the last record per screen family, so history/roll
            -- overlays do not make an unchanged conversation repeat on return.
            local previous = n.passiveSpeech[snapshot.key]
            if speech and (not previous or previous.scope ~= snapshot.passiveScope or previous.key ~= speech.key) then
                local line = speech.text
                -- A line told in parts (the roll's line, then its prompts) that kept its first part
                -- says only the parts it gained: a prompt the game shows a moment later.
                local said = previous and previous.scope == snapshot.passiveScope and previous.parts
                if speech.parts and said and said[1] == speech.parts[1] then
                    local known, gained = {}, {}
                    for _, part in ipairs(said) do known[part] = true end
                    for _, part in ipairs(speech.parts) do
                        if not known[part] then gained[#gained + 1] = part end
                    end
                    line = #gained > 0 and table.concat(gained, ". ") or nil
                end
                if line then host.speak(line, false); spoken = line end
                n.passiveSpeech[snapshot.key] = { scope = snapshot.passiveScope, key = speech.key, parts = speech.parts }
            elseif not speech then n.passiveSpeech[snapshot.key] = nil end
        end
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
            if host.blackbox then host.blackbox("attach", { screen = snapshot.key, focus = key, entries = #snapshot.entries }) end
            local stopCounts, stopOrder = {}, {}
            for _, entry in ipairs(snapshot.entries) do
                local stop = tostring(entry.stop)
                if not stopCounts[stop] then stopCounts[stop] = 0; stopOrder[#stopOrder + 1] = stop end
                stopCounts[stop] = stopCounts[stop] + 1
            end
            for i, stop in ipairs(stopOrder) do stopOrder[i] = stop .. "=" .. stopCounts[stop] end
            trace("attach screen=" .. snapshot.key .. " focus=" .. key .. " stops=" .. table.concat(stopOrder, ",") .. " entries=" .. #snapshot.entries
                .. " options=" .. tostring(snapshot.optionCount) .. " realized=" .. tostring(snapshot.realizedCount))
            local title = snapshot.title or (snapshot.settings and host.translate("h19d0ff4bgd4d3g4d93gbcdaga7e6a1b1f125", "Options") or host.translate("h7c03e707g0f8cg4bf2g8772g315774fc4fa4", "Main menu"))
            if swap then
                trace("twin screen=" .. snapshot.key .. " follow=" .. tostring(snapshot.follow == true)
                    .. " focus=" .. key .. " was=" .. tostring(before.focus))
                if key ~= before.focus then focusAndAnnounce(before.focus)
                else
                    n.lastKey, n.lastText = key, currentText
                    -- The keyboard twin is built fresh: put the game's hover back on the cursor.
                    if not snapshot.follow then host.perform(snapshot.context, key, "focus") end
                end
            elseif rebuilt then
                -- Said only where the cursor now stands somewhere new: on the pad the game moved
                -- it (the bonus list opened or closed); on either device a bonus it rests on went
                -- from available to added. A row that vanished under the keyboard cursor (Roll
                -- Dice, once pressed) leaves the graph's guess unsaid.
                local now, was = entryFor(key), oldEntry and oldEntry.key
                local moved = snapshot.follow and snapshot.focusKey ~= nil and key ~= was
                local regrouped = key == was and now
                    and (oldEntry.stop ~= now.stop or oldEntry.label ~= now.label)
                -- A row that changed group away from the cursor is said with its new group: the
                -- bonus a press added while the game moved its cursor on. One row in and one out
                -- of the swap stop is a swap, said as one line (the roll's bonuses: one per party
                -- member, heard as a silent swap 2026-12-07).
                local stopOf, shifted, entered, left = {}, {}, {}, {}
                for _, entry in ipairs(oldEntries or {}) do stopOf[entry.key] = entry.stop end
                for _, entry in ipairs(snapshot.entries) do
                    local before = stopOf[entry.key]
                    if before and before ~= entry.stop and entry.label ~= "" then
                        if entry.stop == snapshot.swapStop then entered[#entered + 1] = entry
                        elseif before == snapshot.swapStop then left[#left + 1] = entry end
                        if entry.key ~= key then
                            local group = snapshot.stopTitles and snapshot.stopTitles[entry.stop]
                            shifted[#shifted + 1] = group and (group .. ". " .. entry.label) or entry.label
                        end
                    end
                end
                local swapped = #entered == 1 and #left == 1 and snapshot.swapFormat ~= nil
                    and host.format(snapshot.swapFormat[1], snapshot.swapFormat[2], left[1].label, entered[1].label)
                if swapped then shifted = {} end
                -- The passive line just said (the check, then its difficulty class) is not cut
                -- off by the cursor, nor said again where the cursor rests on it.
                local heard = spoken and now and now.label ~= "" and spoken:find(now.label, 1, true)
                local said = (moved or regrouped) and not (heard and not moved)
                    and not (swapped and key == entered[1].key)
                if swapped then host.speak(swapped, not spoken) end
                if said then announce(nil, nil, oldEntry and oldEntry.stop, spoken ~= nil or swapped ~= false)
                else n.lastKey, n.lastText = key, currentText end
                if #shifted > 0 then host.speak(table.concat(shifted, ". "), not (said or spoken)) end
            elseif snapshot.quietAttach then
                n.lastKey, n.lastText = key, currentText
                n.pendingBrowse = true
            else focusAndAnnounce(nil, title) end
        elseif n.waitingFocus then
            local pending = n.waitingFocus
            if pending.key ~= key then n.waitingFocus = nil
            elseif host.time() >= pending.deadline then
                n.waitingFocus = nil
                host.log("Timed out realizing setting: " .. key)
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
                n.lastKey, n.lastText = key, currentText
            else focusAndAnnounce(pending.from, pending.title, pending.deadline) end
        elseif n.focusUnheard and snapshot.follow and snapshot.focusKey then
            -- The game's cursor lands at last: said even where the graph already sat, with its
            -- stop when that is not the one the player last heard.
            local unheard = n.focusUnheard
            n.focusUnheard = nil
            announce(nil, nil, unheard.stop)
            -- The press that brought it back is answered: not weighed again as one that left the
            -- focus in place (2026-12-07: back on the cloak slot from the experience bar, said twice).
            if host.padNavPress then n.padPressSeen, n.padPressFrom = host.padNavPress(), nil end
        elseif n.focusUnheard and snapshot.follow and not snapshot.noGameFocus then
            -- Still on nothing listed: the graph's own fallback entry is not the game's cursor,
            -- so neither its moves nor its state (a toggle turning "selected") are said. A screen
            -- that holds nothing (an empty container) says so after its title, once. Every such
            -- screen, not the loot window alone: on the pad's Options the fallback is the chosen
            -- tab, and RB said "not selected" as the game let go of it, cut off a moment later
            -- by the next tab's name (heard 2026-12-18). A screen with no game focus at all
            -- (noGameFocus: the naming page, the BG3Access tab) has the graph's cursor as its own.
            local unheard = n.focusUnheard
            if snapshot.emptyText and not unheard.emptySaid then
                unheard.emptySaid = true
                host.speak(snapshot.emptyText, false)
            end
            n.lastKey, n.lastText = key, currentText
        elseif snapshot.quietUpdates then
            n.lastKey, n.lastText = key, currentText
        elseif oldKey == key and n.lastText ~= currentText and oldEntry
            and oldEntry.label == entryFor(key).label and oldEntry.role == entryFor(key).role then
            -- Staying on one control is state feedback, not a fresh landing.
            -- Compare semantic fields so surrounding labels/roles/positions do
            -- not repeat on each adjustment or native value update.
            local current, parts = entryFor(key), {}
            if oldEntry.value ~= current.value then parts[#parts + 1] = spokenValue(current.value) end
            if current.expandable and (oldEntry.expanded == true) ~= (current.expanded == true) then
                parts[#parts + 1] = K.hooks.expandedStateText(current.expanded == true)
            end
            if (oldEntry.selected == true) ~= (current.selected == true) then
                parts[#parts + 1] = (current.selected and host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected") or host.translate("NotSelected", "not selected"))
            end
            if (oldEntry.enabled ~= false) ~= (current.enabled ~= false) then
                parts[#parts + 1] = (current.enabled == false and host.translate("Unavailableba691ba0", "unavailable") or host.translate("h76bfc212gcdd9g4c2ag899eg6bbeaf84f1e5", "available"))
            end
            if oldEntry.reason ~= current.reason and current.reason then parts[#parts + 1] = current.reason end
            if #parts > 0 then host.speak(table.concat(parts, ", "), true) end
            traceValue(current)
            n.lastKey, n.lastText = key, currentText
            -- The game answered the press on this row (a carousel turns, its focus stays): no end
            -- of a list to say again. Weighed as one, it read the whole row a scan after its new
            -- value and cut it off, on every class and race (heard 2026-12-11).
            if snapshot.follow and host.padNavPress then n.padPressSeen, n.padPressFrom = host.padNavPress(), nil end
        elseif snapshot.follow and not snapshot.focusKey and oldKey ~= key and oldEntry and not entryFor(oldKey) then
            -- The entry under the game's cursor is gone (an item taken) and the game's focus is on
            -- nothing listed: the graph's fallback is a guess (an action prompt, the other side),
            -- so nothing is said until the game's cursor lands.
            n.focusUnheard = n.focusUnheard or { stop = oldEntry.stop }
            n.lastKey, n.lastText = key, currentText
        elseif oldKey ~= key or n.lastText ~= currentText then
            announce(oldKey)
        end
        -- A d-pad press the game answers without moving its focus (one element, an end it does
        -- not wrap past; it still clicks) says the element again. The press is weighed on the
        -- frame after the one that saw it, so a focus the game moves a frame late is a move.
        if snapshot.follow and host.padNavPress then
            local serial, button = host.padNavPress()
            if changed then n.padPressSeen, n.padPressFrom = serial, nil
            elseif serial ~= n.padPressSeen then
                n.padPressSeen, n.padPressFrom = serial, (oldKey == key) and key or nil
                n.padPressButton = button
            elseif n.padPressFrom then
                local from = n.padPressFrom
                n.padPressFrom = nil
                if from == key and oldKey == key and snapshot.focusElsewhere then
                    -- The game's cursor is on one of its own empty anchors, where it parks at a
                    -- screen's edge, not on the row the graph last said: repeating that row told the
                    -- player the cursor was still there (heard 2026-12-07 as a trap in the trade
                    -- window), and "no focus" there sounded like an empty field (heard the same
                    -- evening). It stays silent, as an edge does; its next landing is said with its group.
                    trace("pad press with the game's focus on nothing listed, key=" .. key)
                    local entry = entryFor(key)
                    n.focusUnheard = n.focusUnheard or { stop = entry and entry.stop }
                elseif from == key and oldKey == key then
                    trace("pad press left the focus on key=" .. key)
                    -- Up at the first row under a stop the game's cursor never reaches (the roll's
                    -- check and difficulty class, padHead) says that stop instead.
                    local head = {}
                    if n.padPressButton == "DPadUp" and snapshot.padHead then
                        local previous
                        for _, entry in ipairs(snapshot.entries) do
                            if entry.key == key then break end
                            previous = entry
                        end
                        if previous and previous.stop == snapshot.padHead then
                            for _, entry in ipairs(snapshot.entries) do
                                if entry.stop == snapshot.padHead and entry.label ~= "" then head[#head + 1] = entry.label end
                            end
                        end
                    end
                    if #head > 0 then host.speak(table.concat(head, ". "), true)
                    else announce(nil) end
                end
            end
        end
    end

    local function publish()
        if not n.active then return end
        -- A controller screen is driven by the game; the graph takes no keys there, nor on a
        -- keyboard screen up before the extender has seen a keyboard key (host.snapshot).
        if n.snapshot.follow or n.snapshot.awaitingKeys then return end
        local keys = {}
        local entry = entryFor(n.state.curKey.key)
        -- Some screens bind UILeft/UIRight to game-owned controls with their
        -- own pressed events and sounds. Let the real keys reach those handlers;
        -- the next snapshot reads and announces the resulting selection.
        local nativeAdjust = n.reader.depth() == 0 and entry and entry.nativeAdjust and entry.enabled ~= false
        local nativeEdit = n.reader.depth() == 0 and entry and entry.nativeEdit and entry.enabled ~= false
        local nativeSpace = n.reader.depth() == 0 and entry and entry.stop == "line" and n.snapshot.nativeSpace
        for _, key in ipairs(BASE_KEYS) do
            if (not nativeEdit or key == "TAB") and not (nativeAdjust and (key == "LEFT" or key == "RIGHT"))
                and not (nativeSpace and key == "SPACE") then
                keys[#keys + 1] = key
            end
        end
        if n.snapshot.back or n.reader.depth() > 0 then keys[#keys + 1] = "ESCAPE" end
        -- Backspace is the graph's right click: owned only where the entry has one.
        if n.reader.depth() == 0 and entry and entry.secondary and entry.enabled ~= false and not nativeEdit then
            keys[#keys + 1] = "BACKSPACE"
        end
        -- Ctrl+F1 names the keys; Ctrl+Up/Down is owned only where the current stop has zones to jump between.
        local ctrlKeys = { "F1" }
        -- Ctrl+Tab goes to the next open mod window (a11y-graph-imgui).
        if n.snapshot.switchKey and n.reader.depth() == 0 then ctrlKeys[#ctrlKeys + 1] = "TAB" end
        if n.reader.depth() == 0 and entry and entry.region and not nativeEdit then
            ctrlKeys[#ctrlKeys + 1] = "UP"; ctrlKeys[#ctrlKeys + 1] = "DOWN"
        end
        if not host.publish(n.context, keys, ctrlKeys) then detach("input policy unavailable") end
    end

    local function readerKey(key)
        local depth = n.reader.depth()
        n.reader.key(key)
        if n.reader.depth() ~= depth then
            renewContext()
            if n.reader.depth() == 0 then
                clearTooltips()
                announce(nil)
            end
        end
    end

    -- Ctrl+F1: the keys that work on the current entry, from what the graph takes there. The
    -- arrows are left out: moving is the same everywhere.
    local function sayKeys()
        local lines = {}
        local function add(key, fallback) lines[#lines + 1] = host.translate(key, fallback) end
        if n.reader.depth() > 0 then
            add("KeysReader", "Space, follow the line's reference. Escape, back")
        else
            local entry = entryFor(n.state.curKey.key)
            local usable = entry and entry.enabled ~= false
            if usable and entry.nativeEdit then add("KeysEdit", "Typing goes to the field, Tab leaves it")
            else
                if usable and entry.activate then add("KeysEnter", "Enter, activate") end
                if usable and entry.secondary then add("KeysBackspace", "Backspace, right click") end
                if usable and (entry.adjust or entry.nativeAdjust) then add("KeysAdjust", "Left and Right, change the value") end
                if not (entry and entry.stop == "line" and n.snapshot.nativeSpace) then add("KeysSpace", "Space, tooltip") end
                if entry and entry.region then add("KeysZones", "Ctrl+Up and Ctrl+Down, jump between zones") end
            end
            if #n.graph:stopsOf() > 1 then add("KeysTab", "Tab and Shift+Tab, next and previous part of the screen") end
            if n.snapshot.back then add("KeysEscape", "Escape, back") end
            if n.snapshot.switchKey then add("KeysSwitchWindow", "Ctrl+Tab, next mod window") end
        end
        host.speak(table.concat(lines, ". "), true)
    end

    local function operate(key, shift, ctrl)
        if ctrl and key == "F1" then sayKeys(); return false end
        if n.reader.depth() > 0 then
            readerKey(key)
            return false
        end
        local before = n.state.curKey.key
        local entry = entryFor(before)
        if not entry then return end
        if key ~= "UP" and key ~= "DOWN" then n.pendingBrowse = nil end
        if entry.nativeEdit and entry.enabled ~= false and key ~= "TAB" and key ~= "ESCAPE" then return false end
        if ctrl and key == "TAB" and n.snapshot.switchKey then
            host.release()
            n.serial = n.serial + 1
            n.lastScan = -math.huge
            if not host.perform(n.snapshot.context, n.snapshot.switchKey, "activate") then
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return true
        end
        if ctrl then
            if (key == "UP" or key == "DOWN") and entry.region then
                n.pendingBrowse = nil
                n.graph:moveRegion(key == "UP" and -1 or 1)
                if n.state.curKey.key ~= before then
                    clearTooltips()
                    n.waitingTooltip = nil
                    focusAndAnnounce(before)
                end
            end
            return false
        end
        local action, direction
        if key == "UP" or key == "DOWN" then
            if n.pendingBrowse then
                n.pendingBrowse = nil
                focusAndAnnounce(nil)
                return false
            end
            n.graph:move(key == "UP" and "up" or "down")
        elseif key == "LEFT" or key == "RIGHT" then
            if entry.nativeAdjust then return false end -- discard any formerly captured arrow
            direction = key == "LEFT" and -1 or 1
            if entry.expandable or entry.parent then
                -- Trees follow the screen's real state: Right on a collapsed header and
                -- Left on an expanded one press its control; otherwise descend/ascend.
                direction = nil
                if entry.expandable and entry.expanded ~= (key == "RIGHT") then
                    action = key == "RIGHT" and "expand" or "collapse"
                elseif key == "RIGHT" then n.graph:treeRight()
                else n.graph:treeLeft() end
            elseif entry.adjust and entry.enabled ~= false then action = "adjust"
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
        elseif key == "BACKSPACE" then
            if entry.secondary and entry.enabled ~= false then action = "secondary" end
        elseif key == "ESCAPE" and n.snapshot.back then
            before, action = n.snapshot.back, "activate"
        elseif key == "SPACE" then
            if n.snapshot.nativeSpace and entry.stop == "line" then return false end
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
            -- The live test's journal: every press and whether the game took it (focus moves are
            -- not presses and are left out).
            if host.playtest and action ~= "focus" then
                local pressed = entryFor(before)
                host.playtest("activate", { screen = n.snapshot.key, key = before, action = action,
                    label = pressed and pressed.label, ok = dispatched and true or false })
            end
            n.lastScan = -math.huge
            if not dispatched then
                host.log("Action unavailable: " .. before)
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return true
        end
        if n.state.curKey.key ~= before then
            clearTooltips()
            n.waitingTooltip = nil
            focusAndAnnounce(before)
        elseif n.snapshot.repeatNavigation and (key == "UP" or key == "DOWN" or key == "HOME" or key == "END" or key == "TAB") then
            focusAndAnnounce(nil)
        end
        return false
    end

    -- "What can I press": the entries whose value is a pad button, in screen order.
    local function promptLines()
        local said = {}
        for _, entry in ipairs(n.snapshot.entries) do
            if host.isPadButton(entry.value) then
                local line = host.format("PadPrompt", "%s, %s", entry.label, entry.value)
                if entry.enabled == false then line = line .. ", " .. host.translate("Unavailableba691ba0", "unavailable") end
                said[#said + 1] = line
            end
        end
        return said
    end
    local function sayPrompts()
        local said = promptLines()
        host.speak(#said > 0 and table.concat(said, ". ") or host.translate("NoPrompts", "No prompts"), true)
    end
    -- Both triggers: the prompts, then the layer's own buttons here (the reader's while it is open).
    local function sayPadKeys()
        local view = host.translate("PadView", "View button")
        local said
        if n.reader.depth() > 0 then
            said = { host.format("KeysPadReaderOpen", "%s, follow the line's reference. B, back", view) }
        else
            said = promptLines()
            said[#said + 1] = host.format("KeysPadReader", "%s, tooltip reader", view)
            said[#said + 1] = host.format("KeysPadGameBack", "%s + Y, the game's own %s", view, view)
        end
        host.speak(table.concat(said, ". "), true)
    end

    local function padOperate(chord)
        trace("pad chord=" .. chord .. " screen=" .. n.snapshot.key .. " reader=" .. n.reader.depth())
        if chord == pad.prompts then sayPrompts(); return end
        if chord == pad.keyHelp then sayPadKeys(); return end
        if chord == pad.gameBack then
            if pad.back and host.padTap then host.padTap(pad.back) end
            return
        end
        if n.reader.depth() > 0 then
            -- Back inside the reader follows the line's reference, as Space does.
            local key = chord == pad.open and "SPACE" or pad.keys[chord]
            if key then readerKey(READER_KEY[key] or key) end
            return
        end
        -- A bumper the snapshot gives an entry: that entry is activated (a tab of the layer's own).
        local shoulder = pad.shoulders[chord] and n.snapshot.padShoulders and n.snapshot.padShoulders[pad.shoulders[chord]]
        if shoulder then
            host.release()
            n.serial = n.serial + 1
            n.lastScan = -math.huge
            local dispatched = host.perform(n.snapshot.context, shoulder, "activate")
            trace("pad shoulder screen=" .. n.snapshot.key .. " key=" .. shoulder .. " dispatched=" .. tostring(dispatched))
            return
        end
        -- The layer's own page: the d-pad, A and B are the keyboard's keys there.
        if n.snapshot.padOwn then
            local key = pad.keys[chord]
            if key then operate(key) end
            return
        end
        -- A screen whose tooltip the game shows better pinned (the radial, on R3) names that
        -- button, and Back presses it: Back stays the key for a tooltip, as on the game's pages.
        local pin = n.snapshot.padPin and P.padButtons and P.padButtons[n.snapshot.padPin]
        -- A slot the d-pad reached is not under the stick: the game has nothing to pin, so its
        -- description opens in the reader, as Space opens it on the keyboard bar.
        if chord == pad.open and pin and host.padTap and not n.padBrowsed then
            host.padTap(pin)
            return
        end
        if chord == pad.open then
            n.waitingTooltip = nil
            n.graph:tooltip()
            return
        end
        -- A wheel the stick turns (the quick menu): the d-pad steps it, up and left back, down and
        -- right on; the game's follow says the item it lands on.
        local key, entry = pad.keys[chord], entryFor(n.state.curKey.key)
        if n.snapshot.padStep and PAD_STEP[key] then
            host.perform(n.snapshot.context, n.snapshot.padStep, "step", PAD_STEP[key])
            return
        end
        -- A on a wheel's slot the d-pad reached: the game's own A command runs with that slot,
        -- as with the slot under the stick.
        if key == "RETURN" and n.snapshot.padUse and n.padBrowsed then
            if not host.perform(n.snapshot.context, n.state.curKey.key, "use") then
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return
        end
        -- A screen with no cursor of its own (the dialogue history): the d-pad walks the graph's.
        -- On a wheel left and right step too, as up and down.
        if n.snapshot.padUse and (key == "LEFT" or key == "RIGHT") then key = key == "LEFT" and "UP" or "DOWN" end
        if (key == "UP" or key == "DOWN") and entry and entry.stop == n.snapshot.padBrowse then
            local before = entry.key
            n.padBrowsed = true
            n.graph:move(key == "UP" and "up" or "down")
            if n.state.curKey.key ~= before then announce(before)
            elseif n.snapshot.repeatNavigation then announce(nil) end
        end
    end

    -- Published only on a followed screen, and only while the chords are switched on.
    local function padPublish()
        if not (pad and n.active and n.snapshot.follow and host.padAvailable and host.padAvailable()) then
            releasePad()
            return
        end
        local chords = { pad.open, pad.gameBack, pad.prompts, pad.keyHelp }
        for chord, side in pairs(pad.shoulders) do
            if n.snapshot.padShoulders and n.snapshot.padShoulders[side] then chords[#chords + 1] = chord end
        end
        if n.snapshot.padOwn then for _, chord in ipairs(pad.held) do chords[#chords + 1] = chord end end
        for chord, key in pairs(pad.keys) do
            if n.reader.depth() > 0 or n.snapshot.padOwn or (n.snapshot.padBrowse and (key == "UP" or key == "DOWN"))
                or (n.snapshot.padStep and PAD_STEP[key]) or (n.snapshot.padUse and PAD_STEP[key])
                or (n.snapshot.padUse and n.padBrowsed and key == "RETURN") then
                chords[#chords + 1] = chord
            end
        end
        n.padContext = "graph/pad/" .. n.context
        if not host.padPublish(n.padContext, chords) then n.padContext = nil end
    end

    local function padDrain()
        local events = {}
        if not n.padContext then return events end
        for _ = 1, 32 do
            local context, chord = host.padPoll()
            if not context then break end
            events[#events + 1] = { context = context, chord = chord }
        end
        return events
    end

    function n.tick()
        local ok, err = pcall(function()
            local context, key, shift, ctrl = host.poll()
            local pads = padDrain()
            local now = host.time()
            if key or #pads > 0 or now - n.lastScan >= 100 then
                -- A press reads the screen whole, now and while the game answers it (host.snapshot).
                if (key or #pads > 0) and host.inputSeen then host.inputSeen(now) end
                local snapshot, reason = host.snapshot()
                n.lastScan = now
                if not snapshot then detach(reason); return end
                local attachDelay = snapshot.attachDelay
                -- A dismissed confirmation can expose the old parent for a
                -- few frames before loading replaces it. Settle that parent
                -- before announcing it or claiming its input again.
                if n.snapshot and n.snapshot.modal and not snapshot.modal then
                    attachDelay = math.max(attachDelay or 0, 250)
                end
                if attachDelay and (not n.snapshot or n.snapshot.context ~= snapshot.context) then
                    local keys = {}
                    for _, entry in ipairs(snapshot.entries) do keys[#keys + 1] = entry.key end
                    local signature = snapshot.context .. "|" .. table.concat(keys, "|")
                    if not n.pendingAttach or n.pendingAttach.signature ~= signature then
                        n.pendingAttach = { signature = signature, since = now }
                    end
                    if now - n.pendingAttach.since < attachDelay then
                        n.active = false
                        host.release()
                        releasePad()
                        return
                    end
                end
                n.pendingAttach = nil
                attach(snapshot)
            end
            if not n.active then return end
            if key and context == n.context then
                if operate(tostring(key), shift, ctrl) then return end
            end
            for _, event in ipairs(pads) do
                -- A chord from before the reader opened or closed belongs to the old scope.
                if not n.active or event.context ~= n.padContext or n.padContext ~= "graph/pad/" .. n.context then break end
                padOperate(event.chord)
            end
            local pending = n.waitingTooltip
            if pending then
                if pending.context ~= n.snapshot.context or pending.key ~= n.state.curKey.key then n.waitingTooltip = nil
                elseif now > pending.requestedAt then openTooltip(pending.key, pending.deadline) end
            end
            local depth = n.reader.depth()
            n.reader.tick()
            if n.reader.depth() ~= depth then renewContext() end
            publish()
            padPublish()
        end)
        -- The interface was held past the extender's wait (a mod's UI handler waiting on Lua,
        -- 2026-12-12): nothing is wrong with the screen; this update only skips it.
        if not ok and tostring(err):find("interface is busy", 1, true) then return end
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
        n.stateContexts = {}
    end
    function n.status()
        return { active = n.active, screen = n.snapshot and n.snapshot.key, follow = n.snapshot and n.snapshot.follow,
            focus = n.state and n.state.curKey and n.state.curKey.key, error = n.lastError, reason = n.reason,
            tooltipDepth = n.reader.depth(), tooltipFocus = n.reader.focus(), pad = n.padContext }
    end
    return n
end

local instance
function M.start()
    if not Ext.Graph then return false end
    if not instance then instance = M.new(_G.GraphHost, _G.GraphCore, nil, _G.WorldKeys) end
    return instance.start()
end
function M.stop() if instance then instance.stop(); instance = nil end end
-- Owns the keyboard: a keyboard screen. Speaks: any screen the graph reads, including one it
-- follows on the controller, where the legacy pad reader must stay quiet.
function M.owns()
    return instance and instance.active and not instance.snapshot.follow and Ext.Graph.IsKeyboardMode() or false
end
function M.speaks() return instance and instance.active or false end
function M.status() return instance and instance.status() or { active = false } end
return M
