-- The tooltip reader on the pad, on screens the graph follows. The game drives these screens;
-- the graph owns Back alone (open the reader), Back + Y (the game's own Back) and Back + X (the prompts), and the reader's bare
-- buttons only while it is open. Nothing on a keyboard screen, nothing with the chords off.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
local T = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
local P = assert(loadfile(root .. "/lua/a11y-world-keys.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local BACK_Y, BACK_X = P.padChord("Y", "BACK"), P.padChord("X", "BACK")
-- Back alone opens the reader; Back + Y is the game's own Back (pinning a tooltip), tapped through.
local OPEN = P.padChord("BACK")
-- Both triggers: the prompts and the layer's own buttons.
local BOTH = P.padChord("TRIGGERS")
local UP, DOWN, RIGHT = P.padChord("DPAD_UP"), P.padChord("DPAD_DOWN"), P.padChord("DPAD_RIGHT")
local A, B = P.padChord("A"), P.padChord("B")

-- The extender's PadInput as the layer sees it: one published context; a chord reaches the queue
-- only while it is published, and a lone button only when it is bound bare.
local now, spoken, keyPublished = 0, {}, 0
local pad = { enabled = true, published = nil, queue = {}, resets = 0, publishes = 0 }
local function press(chord)
    if pad.published and pad.published.chords[chord] then
        pad.queue[#pad.queue + 1] = { context = pad.published.context, chord = chord }
    end
end
local function owned()
    local list = {}
    for chord in pairs(pad.published and pad.published.chords or {}) do list[#list + 1] = chord end
    table.sort(list)
    return table.concat(list, ",")
end
local function set(...)
    local list = { ... }
    table.sort(list)
    return table.concat(list, ",")
end

local current
local blocks = { { text = "Line one\nLine two has Advantage\nLine three",
    refs = { { id = "adv", label = "Advantage", target = { id = "adv" } } } } }
local nested = { adv = T.page("Advantage", { { text = "Roll twice. Take the higher." } }) }
local host = {
    time = function() return now end,
    speak = function(line) spoken[#spoken + 1] = line end,
    log = function(s) error(s) end,
    trace = function() end,
    translate = function(_, fallback) return fallback end,
    format = function(_, fallback, ...) return string.format(fallback, ...) end,
    snapshot = function() if current then return current end; return nil, "no supported screen" end,
    perform = function() error("a followed screen is never driven") end,
    publish = function() keyPublished = keyPublished + 1; return true end,
    poll = function() end,
    release = function() end,
    subscribe = function() return 1 end,
    unsubscribe = function() end,
    tooltip = function(context, key, target)
        if target then return nested[target.id] end
        if context == current.context and key == "b" then return T.page("Beta", blocks) end
        if context == current.context and key:match("^history/") then return T.page("Line", { { text = "Said before." } }) end
    end,
    padAvailable = function() return pad.enabled end,
    padTap = function(button) pad.taps = pad.taps or {}; pad.taps[#pad.taps + 1] = button; return true end,
    padPublish = function(context, chords)
        local map = {}
        for _, chord in ipairs(chords) do map[chord] = true end
        pad.published, pad.publishes = { context = context, chords = map }, pad.publishes + 1
        return true
    end,
    padPoll = function()
        local event = table.remove(pad.queue, 1)
        if event then return event.context, event.chord end
    end,
    padRelease = function() pad.published, pad.queue, pad.resets = nil, {}, pad.resets + 1 end,
    isPadButton = function(value) return value == "A" or value == "B" end,
}
local n = Nav.new(host, K, T, P)
local function tick() now = now + 100; n.tick() end
local function last() return spoken[#spoken] or "" end
local function has(s, part) return s:find(part, 1, true) ~= nil end
local function starts(s, part) return s:sub(1, #part) == part end

local function screen(focusKey, follow)
    return { key = "Test", context = "test", follow = follow ~= false, focusKey = focusKey, title = "Test screen",
        entries = {
            { key = "a", label = "Alpha", stop = "list" },
            { key = "b", label = "Beta", stop = "list" },
            { key = "button/ok", label = "Accept", value = "A", stop = "actions", role = "Button" },
            { key = "button/back", label = "Back", value = "B", stop = "actions", role = "Button", enabled = false },
        } }
end

-- A followed screen: only the two Back chords, before any reader is open.
current = screen("b")
tick()
check(has(last(), "Test screen") and has(last(), "Beta"), "the followed screen is said on the game's cursor")
check(owned() == set(OPEN, BACK_Y, BACK_X, BOTH), "closed reader: the graph owns Back, Back + Y, Back + X and both triggers only")
check(keyPublished == 0, "a followed screen takes no keyboard keys")
press(DOWN); press(A); press(B)
tick()
check(#pad.queue == 0 and has(last(), "Beta"), "the d-pad, A and B stay the game's while the reader is closed")

-- Back + X: what can I press.
press(BACK_X); tick()
check(last() == "Accept, A. Back, B, unavailable", "Back + X says the prompts with their buttons, in screen order")
press(BOTH); tick()
check(last() == "Accept, A. Back, B, unavailable. View button, tooltip reader. View button + Y, the game's own View button",
    "both triggers say the prompts, then the layer's own buttons: " .. tostring(last()))

-- Back + Y gives the game its own Back.
press(BACK_Y); tick()
check(pad.taps and pad.taps[#pad.taps] == P.padButtons.BACK and n.status().tooltipDepth == 0,
    "Back + Y taps the game's Back and opens nothing")
-- A screen that pins its tooltip (the radial, on R3): Back presses that button instead.
current = screen("b"); current.padPin = "RIGHTSTICK"
tick()
press(OPEN); tick()
check(pad.taps[#pad.taps] == P.padButtons.RIGHTSTICK and n.status().tooltipDepth == 0,
    "Back on a screen that pins taps its pin button and opens nothing")
current = screen("b")
tick()
-- Back alone opens the reader on the entry under the game's cursor.
press(OPEN); tick()
check(n.status().tooltipDepth == 1 and starts(last(), "Beta. Line one"), "Back alone opens the reader on the first line")
check(owned() == set(OPEN, BACK_Y, BACK_X, BOTH, UP, DOWN, P.padChord("DPAD_LEFT"), RIGHT, A, B),
    "an open reader owns the d-pad, A and B as bare buttons")
press(DOWN); tick()
check(starts(last(), "Line two has Advantage"), "d-pad down reads the next line")
press(UP); tick()
check(starts(last(), "Line one"), "d-pad up reads the line before")
press(DOWN); tick()
-- A follows the line's reference into a nested page.
press(A); tick()
check(n.status().tooltipDepth == 2 and starts(last(), "Advantage. Roll twice."), "A follows the reference into a nested page")
press(RIGHT); tick()
check(starts(last(), "Take the higher."), "d-pad right is the last line, as End")
-- B pops one level, back on the line the reference was followed from.
press(B); tick()
check(n.status().tooltipDepth == 1 and starts(last(), "Line two has Advantage"), "B returns one level to the originating line")
-- Back inside the reader follows, as Space does.
press(OPEN); tick()
check(n.status().tooltipDepth == 2, "Back inside the reader follows the line's reference")
press(B); tick()
-- B at the top level closes the reader: the game's control again.
press(B); tick()
check(n.status().tooltipDepth == 0 and has(last(), "Beta"), "B at the top closes the reader and says the entry")
check(owned() == set(OPEN, BACK_Y, BACK_X, BOTH), "a closed reader gives the bare buttons back to the game")
-- An entry with no tooltip says so and opens nothing.
current = screen("a"); tick()
check(has(last(), "Alpha"), "the game's cursor moving is followed")
press(OPEN); tick()
check(n.status().tooltipDepth == 0 and last() == "No tooltip", "an entry without content says so")

-- The game moving its cursor under an open reader discards it.
current = screen("b"); tick()
press(OPEN); tick()
check(n.status().tooltipDepth == 1, "reader open again")
current = screen("a"); tick()
check(n.status().tooltipDepth == 0 and owned() == set(OPEN, BACK_Y, BACK_X, BOTH), "a moved game cursor discards the reader")

-- Chords switched off: nothing is owned and nothing is read from the pad.
pad.enabled = false
local resets = pad.resets
tick()
check(pad.published == nil and pad.resets == resets + 1, "chords off releases the pad context")
local publishes = pad.publishes
tick(); tick()
check(pad.publishes == publishes and pad.published == nil, "chords off publishes nothing")
pad.enabled = true
tick()
check(owned() == set(OPEN, BACK_Y, BACK_X, BOTH), "chords on again: the Back chords return")

-- A keyboard screen: the pad context is released and never published.
current = screen("a", false)
resets, publishes = pad.resets, pad.publishes
tick(); tick()
check(pad.published == nil and pad.resets == resets + 1 and pad.publishes == publishes,
    "a keyboard screen publishes no pad context")
check(keyPublished > 0, "the keyboard screen takes its keys as before")

-- The dialogue history: no cursor of its own, so the d-pad walks the graph's.
local history = { key = "DialogueHistory", context = "history", follow = true, focusKey = "history/3",
    padBrowse = "history", repeatNavigation = true, title = "Dialogue History",
    entries = {
        { key = "history/1", label = "Shadowheart: Who are you?", stop = "history" },
        { key = "history/2", label = "Lae'zel: Tsk'va.", stop = "history" },
        { key = "history/3", label = "Lae'zel: We must reach the helm.", stop = "history" },
        { key = "close", label = "Close", value = "B", stop = "actions" },
    } }
current = history; tick()
check(has(last(), "We must reach the helm"), "the history opens on its latest line")
check(owned() == set(OPEN, BACK_Y, BACK_X, BOTH, UP, DOWN), "the history owns the bare d-pad up and down, not A or B")
press(UP); tick()
check(has(last(), "Tsk'va") and n.status().focus == "history/2", "d-pad up reads the line before")
local count = #spoken
tick(); tick()
check(#spoken == count and n.status().focus == "history/2", "the game's unchanged focus does not pull the cursor back")
press(DOWN); press(DOWN); tick()
check(has(last(), "We must reach the helm") and n.status().focus == "history/3", "d-pad down walks forward, the last line repeats")
press(UP); tick()
press(OPEN); tick()
check(n.status().tooltipDepth == 1 and starts(last(), "Line. Said before."), "Back opens the reader on the history line")
press(B); tick()
check(n.status().tooltipDepth == 0 and n.status().focus == "history/2", "closing it returns to the same line")

-- Leaving: the screen going away and a stop (hot reload) both release the pad.
current = nil
resets = pad.resets
tick()
check(pad.published == nil and pad.resets == resets + 1, "a detached screen releases the pad")
current = screen("b"); tick()
check(pad.published ~= nil, "published again on a followed screen")
n.stop()
check(pad.published == nil, "stop releases the pad context")

-- A wheel the stick turns (the quick menu names its step, padStep): the d-pad is the graph's
-- there, up and left step back, down and right on; A stays the game's.
do
    local performed, steps = host.perform, {}
    host.perform = function(context, key, action, direction)
        steps[#steps + 1] = context .. " " .. key .. " " .. action .. " " .. tostring(direction); return true
    end
    local LEFT = P.padChord("DPAD_LEFT")
    local wheel = Nav.new(host, K, T, P)
    current = screen("a"); current.padStep = "test/step"
    now = now + 100; wheel.tick()
    check(pad.published and pad.published.chords[UP] and pad.published.chords[DOWN] and pad.published.chords[LEFT]
        and pad.published.chords[RIGHT] and not pad.published.chords[A], "a wheel claims the d-pad, never A")
    press(DOWN); now = now + 100; wheel.tick()
    press(LEFT); now = now + 100; wheel.tick()
    check(table.concat(steps, "|") == "test test/step step 1|test test/step step -1",
        "down steps on, left steps back: " .. table.concat(steps, "|"))
    current = screen("a"); now = now + 100; wheel.tick()
    check(not pad.published.chords[DOWN], "a screen without a step leaves the d-pad to the game")
    wheel.stop()
    host.perform = performed
end

-- The action wheel (padBrowse with padUse): the d-pad walks the graph's own cursor over the
-- page's slots, left and right as up and down; A is claimed only once the d-pad has moved, and
-- runs the game's own use command on the slot reached. The stick moving again gives
-- the cursor and A back to the game.
do
    local performed, uses = host.perform, {}
    host.perform = function(context, key, action) uses[#uses + 1] = key .. " " .. action; return true end
    pad.taps = {}
    local wheel = Nav.new(host, K, T, P)
    local function wheelScreen(focusKey)
        local s = screen(focusKey); s.padBrowse, s.padUse = "list", true; return s
    end
    current = wheelScreen(nil)
    now = now + 100; wheel.tick()
    check(pad.published.chords[DOWN] and pad.published.chords[RIGHT] and not pad.published.chords[A],
        "a wheel at rest claims the d-pad, not A")
    press(RIGHT); now = now + 100; wheel.tick()
    check(wheel.status().focus == "b" and has(last(), "Beta"), "right steps on and says the slot: " .. last())
    check(pad.published.chords[A], "after a d-pad step A is the graph's")
    press(A); now = now + 100; wheel.tick()
    check(uses[#uses] == "b use" and #pad.taps == 0, "A runs the game's use on that slot, with no tap")
    current = wheelScreen("a"); now = now + 100; wheel.tick()
    check(wheel.status().focus == "a" and not pad.published.chords[A], "the stick moving takes the cursor and A back")
    wheel.stop()
    host.perform = performed
end

-- Without the pad keys (an older extender) nothing is published at all.
local plain = Nav.new(host, K, T)
pad.published = nil
current = screen("b")
plain.tick()
check(pad.published == nil, "no pad keys, no pad context")

-- A keyboard screen that moves the player on as the game does names the entry the cursor goes
-- to (landKey): the cursor lands there once the entry is listed, once, and the move is said.
do
    local performed = host.perform
    host.perform = function() return true end
    local function bar(keys, land)
        local entries = {}
        for _, key in ipairs(keys) do entries[#entries + 1] = { key = key, label = key, stop = "actions" } end
        return { key = "Bar", context = "Bar:1", title = "Bar", entries = entries, initialKey = keys[1], landKey = land }
    end
    local land = Nav.new(host, K, T)
    current = bar({ "jump", "knowledge" })
    land.tick()
    current = bar({ "jump", "knowledge" }, "missing")
    now = now + 200; land.tick()
    check(land.state.curKey.key == "jump", "a land key not listed yet moves nothing")
    local before = #spoken
    current = bar({ "charisma", "wisdom" }, "charisma")
    now = now + 200; land.tick()
    check(land.state.curKey.key == "charisma" and spoken[#spoken]:find("charisma", 1, true) and #spoken > before,
        "the cursor lands on the named entry and the move is said: " .. tostring(spoken[#spoken]))
    current = bar({ "charisma", "wisdom" }, "charisma")
    now = now + 200; land.tick()
    check(land.state.curKey.key == "charisma", "listed again, it stays where the player is")
    host.perform = performed
end

-- The host: which values are pad buttons, and no pad on an extender without its chords.
Ext = { Graph = {} }
Pad = {}
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
check(Host.isPadButton("A") and Host.isPadButton("hold B") and Host.isPadButton("Left bumper")
    and Host.isPadButton("Right stick press") and Host.isPadButton("Y"), "every button a prompt can carry is one")
check(not Host.isPadButton("Balanced") and not Host.isPadButton(true) and not Host.isPadButton(nil),
    "other values are not prompts")
-- Into a stop by Tab, a screen that asks for it (zoneOnEntry, the level-up's spell lists) names
-- the zone the cursor lands in; a screen that does not (the action bar) keeps its plain line.
do
    local performed, polled, publish = host.perform, host.poll, host.publish
    local keys, context = {}, nil
    host.perform = function() return true end
    host.publish = function(c) context = c; return true end
    host.poll = function() local k = table.remove(keys, 1); if k then return context, k end end
    local function page(zoneOnEntry)
        return { key = "Spells", context = "Spells:1", title = "Level up", initialKey = "tab",
            stopTitles = { tabs = "Sections", choices = "Choices" },
            regionTitles = { ["spells/chosen"] = "Selected" }, zoneOnEntry = zoneOnEntry,
            entries = { { key = "tab", label = "Spells", stop = "tabs" },
                { key = "empty/1", label = "Empty", stop = "choices", region = "spells/chosen" } } }
    end
    for _, zoneOnEntry in ipairs({ true, false }) do
        local spells = Nav.new(host, K, T)
        current = page(zoneOnEntry)
        spells.tick()
        keys[#keys + 1] = "TAB"
        now = now + 200; spells.tick()
        local line = spoken[#spoken]
        if zoneOnEntry then
            check(line:find("Choices. Selected. Empty", 1, true) == 1, "Tab into the chosen spells names their list: " .. line)
        else
            check(line:find("Choices. Empty", 1, true) == 1, "without zoneOnEntry the stop alone is named: " .. line)
        end
    end
    host.perform, host.poll, host.publish = performed, polled, publish
end
-- A page of the layer's own on a screen the game drives (the BG3Access tab on the pad's Options,
-- issue #50): a bumper the screen names an entry for is taken and activates it; on the page the
-- d-pad, A and B are the keyboard's arrows, Enter and Escape, and the other buttons are held back.
do
    local RB, LB, X, Y = P.padChord("RIGHTSHOULDER"), P.padChord("LEFTSHOULDER"), P.padChord("X"), P.padChord("Y")
    local others = { P.padChord("START"), P.padChord("LEFTSTICK"), P.padChord("RIGHTSTICK"),
        P.padChord("LEFTTRIGGER"), P.padChord("RIGHTTRIGGER") }
    local performed, before = {}, host.perform
    host.perform = function(_, key, action) performed[#performed + 1] = key .. ":" .. action; return true end
    local own = Nav.new(host, K, T, P)
    own.start()
    local function step() now = now + 100; own.tick() end
    current = screen("b"); current.context = "shoulder"; current.padShoulders = { RIGHT = "a" }
    step()
    check(pad.published.chords[RB] and not pad.published.chords[LB] and not pad.published.chords[DOWN],
        "on the game's page RB alone is taken, where the screen names an entry for it")
    press(RB); step()
    check(performed[#performed] == "a:activate", "RB activates that entry")
    current = { key = "Own", context = "own", follow = true, padOwn = true, noGameFocus = true, initialKey = "m1",
        title = "Mod page", back = "back", padShoulders = { LEFT = "a" },
        entries = { { key = "m1", label = "One", stop = "mod", activate = true },
            { key = "m2", label = "Two", stop = "mod", activate = true } } }
    step()
    check(has(last(), "Mod page") and has(last(), "One"), "the layer's page opens on its first row: " .. last())
    local c = pad.published.chords
    check(c[UP] and c[DOWN] and c[A] and c[B] and c[X] and c[Y] and c[LB] and not c[RB],
        "on it the layer takes the d-pad, A, B, X, Y and the bumper it names")
    for _, chord in ipairs(others) do check(c[chord], "and Menu, both stick presses and each trigger: " .. chord) end
    press(DOWN); step()
    check(has(last(), "Two"), "the d-pad moves the layer's cursor")
    press(A); step()
    check(performed[#performed] == "m2:activate", "A is Enter")
    step() -- an action renews the context the chords are published under
    local count = #performed
    press(X); press(Y); for _, chord in ipairs(others) do press(chord) end; step()
    check(#performed == count and #pad.queue == 0, "the other buttons are held back from the game's page and do nothing")
    press(B); step()
    check(performed[#performed] == "back:activate", "B is Escape")
    step()
    press(LB); step()
    check(performed[#performed] == "a:activate", "LB activates the entry it is given")
    own.stop()
    host.perform = before
end
check(not Host.padAvailable(), "an extender without pad chords offers none")
Ext.Graph.SetPadContext, Ext.Graph.IsPadEnabled = function() return true end, function() return false end
check(not Host.padAvailable(), "chords switched off: none")

print("graph follow reader: " .. checks .. " checks passed")
