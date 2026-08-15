-- The controller side of the layer: pad input, and reading the screen that is actually up.
--
-- Two things force this to exist. The game drops out of controller mode on any keyboard
-- input, Alt+Tab included, so every observation made from outside showed the mouse-mode UI
-- rather than what the tester had on screen (§С4). And the layer's own commands cannot live
-- on the keyboard for the same reason: pressing a key to ask "where am I" would rebuild the
-- interface underneath the question. The pad carries both the game's navigation and ours.
--
-- What a screen is, established by comparing tree outlines with and without a sub-screen up:
-- ls.UIWidget nodes sitting under ContentRoot, one per screen, each with a Name and an
-- IsVisible saying whether it is on display. Opening Load sets MainMenu invisible and adds
-- LoadGame. That is the whole reason the layer used to go quiet on sub-screens - the menu
-- stays in the tree underneath with its own IsFocused still set, and a walk from the root
-- reached that stale focus and the menu's text long before the screen actually on display.
--
-- What a pad run then showed:
--   * in controller mode the screens are a different set of widgets, suffixed _c
--     (MainMenu_c 162 nodes, LoadGame_c 214, Options_c 1087, LobbyBrowser_c 115);
--   * MainMenu_c carries a real Noesis focus and reads perfectly;
--   * Options_c and LoadGame_c carry none at all - the highlight there is not Noesis focus,
--     so a focus watcher can only ever be silent on them;
--   * and the reader cost 50-58 ms per tick against a 16 ms frame, which is what preceded
--     the game falling over. Two full tree walks at 10 Hz, plus SE logging three
--     "Don't know how to fetch property ls.LSButton:TapTime" lines for every button on
--     every GetAllProperties call - 2040 of them in one session.
--
-- So: one scan, of one widget, rate-limited and self-throttling; a review cursor over the
-- text for screens that mark no focus; and every command on a pad chord.
--
--     Pad = load(Ext.IO.LoadFile("A11y/a11y-pad.lua"))()
--     Pad.start()

local A = _G.A11y
if A == nil then
    _P("[pad] a11y-menu is not loaded - push it first")
    error("a11y-pad needs A11y")
end

local M = {}
local try, soft, props = A.try, A.soft, A.props
local Lang, T = A.Lang, A.T

local function now()
    return tonumber(soft(function() return Ext.Utils.MonotonicTime() end)) or 0
end

local function micros()
    return tonumber(soft(function() return Ext.Utils.MicrosecTime() end)) or 0
end

local function str(v)
    return tostring(soft(function() return tostring(v) end))
end
M.str = str

--- A property that is really there, or nil - rather than the string "nil" `str` gives for one
--- that is not. Wanted wherever a value is a symbol to compare against rather than words to
--- say: `if str(p.Mask) == "Filename"` is true of a box with no mask on a bad day.
local function opt(v)
    if v == nil then return nil end
    local s = str(v)
    if s == "nil" or s == "" then return nil end
    return s
end
M.opt = opt

--- A number and the thing it counts, said the way the language counts.
---
--- The word is always the English singular; what happens to it belongs to a11y-lang, because
--- English needs two forms and Russian three, and a screen reader saying "3 вариантов" is the
--- sort of thing that grates on every single utterance.
function M.plural(n, word)
    if Lang ~= nil then return Lang.plural(n, word) end
    if n == 1 then return n .. " " .. word end
    return n .. " " .. word .. "s"
end

-- speech ------------------------------------------------------------------------

M.lastSaid = nil

local function say(text, interrupt)
    if type(text) ~= "string" or text == "" then return end
    M.lastSaid = text
    A.say(text, interrupt ~= false)
end
M.say = say

-- pad input ---------------------------------------------------------------------

-- Only these two exist. ControllerAxis, ControllerButton and ControllerInput were tried and
-- each logged "Attempted to subscribe to nonexistent event", which is noise in the runtime
-- log for nothing - the IDE helper names are not the runtime ones (§А).
M.EVENT_NAMES = { "ControllerButtonInput", "ControllerAxisInput" }

local EVENT_FIELDS = { "Button", "Pressed", "Value", "Value2", "Axis", "Index",
                       "DeviceId", "PlayerIndex", "PlayerId", "Event", "Repeat",
                       "CanPreventAction", "ActionPrevented" }

M.raw = {}
M.log = {}
M.subs = {}
M.lastPad = nil
M.speakPad = false      -- learning mode: name every button as it is pressed
M.unknown = {}
M.queue = {}
M.held = {}
M.cycleNudge = nil

local function describeEvent(e)
    local rec = {}
    for _, f in ipairs(EVENT_FIELDS) do
        local r = try(function() return e[f] end)
        if r.ok and r.value ~= nil then rec[f] = str(r.value) end
    end
    local keys = {}
    soft(function()
        for k, v in pairs(e) do keys[#keys + 1] = tostring(k) .. "=" .. type(v) end
    end)
    table.sort(keys)
    rec._pairs = table.concat(keys, ", ")
    return rec
end

local function buttonName(e)
    local b = soft(function() return e.Button end)
    if b == nil then return nil end
    local s = str(b)
    return (s:match("([^:%.]+)$") or s)
end

local function pressed(e)
    local v = soft(function() return e.Pressed end)
    if type(v) == "boolean" then return v end
    local s = soft(function() return tostring(e.Event) end)
    if type(s) == "string" then return s:lower():find("down") ~= nil end
    return nil
end

-- Controls, take three: **the pad belongs to the game**.
--
-- The first attempt hung commands off a held LeftShoulder and none of them fired - LB
-- switches tabs, so it is tapped, never held. The second took the two stick clicks, and that
-- worked, but the price only became clear once the full layout was read out of the game
-- (§F13): the left stick click is the game's `ToggleInputMode` and the right stick click is
-- `ShowWorldTooltips`, which highlights every interactable object nearby and names it. The
-- layer was suppressing the one button that answers "what can I touch here" - and the D-pad,
-- inside review mode, was suppressing `PrevObject`/`NextObject` and the rest panel with it.
--
-- So the scanner moves to the keyboard entirely, where there are dozens of free keys and no
-- competition, and the pad is left alone. There is no review mode any more either: it existed
-- to lend the D-pad to the cursor, and nothing borrows the D-pad now.
M.BUTTONS = {}                  -- deliberately empty; see above
M.REVIEW_BUTTONS = {}

-- What the pad takes, and only where the screen itself asked for it.
--
-- `RightStick` carries `UIShowInfo`, and the game wires that to
-- `ToggleTooltipOnUIElementCommand` against the focused element - "show me the tooltip for
-- the thing that is selected", which is the same question the details key answers. So on a
-- screen that asks for it the layer answers instead, out loud.
--
-- The condition is `showInfoBound`, not "a screen is up": the same button is
-- `ShowWorldTooltips` in the world, the highlight of everything interactable nearby, and
-- §F13 records taking that away as a real loss. Where the screen does not declare
-- `UIShowInfo`, the press is left alone and the game does whatever it does.
--
-- One button and not two, because a second press walks the answer instead of repeating it.
-- The d-pad is deliberately not taken: on a screen it is the screen's own navigation, and in
-- the world it is `PrevObject`/`NextObject` and the rest panel - which is the collision that
-- reverted the first attempt at a pad review mode.
--
-- The name is `RightStick` and not `RightStickPress`: that is what this runtime reports, the
-- same way Delete arrives as DEL (see M.KEYS). `padName` still tests for the long spelling
-- and so has no word for this button - worth fixing, but not from here.
M.SCREEN_BUTTONS = { RightStick = "detailsStep" }

-- Commands that answer a press without taking it away from the game.
--
-- `detailsStep` is the only one, and it is the whole point of this table. What the game does
-- with `UIShowInfo` is `ToggleTooltipOnUIElementCommand` against the focused element, and
-- that raises a tooltip built for that element specifically - which on a skills tab is the
-- skill's description, on a race tab the passive's, on an inventory the item's. Nothing else
-- on those screens carries that text: measured on character creation, a skill row's record
-- holds `Skill`, `Ability`, `ProficiencyType` and a number, and no prose at all, because the
-- prose lives in the tooltip template and is only built when a tooltip is built.
--
-- So suppressing this press was suppressing the richest sentence on the screen and answering
-- with a scan of the panel instead. The press now goes through, the game puts its tooltip up,
-- and the reader speaks it the way it already speaks any pinned tooltip. The layer's own
-- answer is kept for where the game offers nothing - see `detailsStep` in `perform`.
M.SHARED = { detailsStep = true }

-- How long to let the game have, before the layer answers the details button itself.
--
-- Long enough for a tooltip to be built and reach the widget list, short enough that a screen
-- with no tooltip does not feel like a button that did not register - which is the failure
-- mode this layer has hit most often and the reason nothing here is allowed to end in
-- silence. The reader passes about five times a second, so this is two or three passes.
local TIP_WAIT_MS = 400
M.tipWait = nil

-- Whether the screen now up declares `UIShowInfo`. Worked out once per screen by the tick;
-- never inside the input handler, where the reads it needs are degraded (§9 rule 2).
M.showInfo = false

M.review = false

-- The left stick is the stop button.
--
-- It has to be. A scripted walk is an Osiris task and the layer's own stop key was answering
-- "Стою" without stopping anything (see a11y-nav-server); meanwhile the one reflex a player
-- has when the character runs off somewhere wrong is to push the stick. So that push is now
-- what cancels the walk - no key to remember, and it is the same gesture a sighted player
-- would make.
--
-- Axis events arrive continuously, several a frame, including drift on a stick nobody is
-- touching. Hence a dead zone, and a second between one cancellation and the next.
M.AXIS_DEAD = 0.35
M.AXIS_QUIET_MS = 1000
M.axisNames = {}
M.lastAxis = nil
M.stopSent = nil

local function axisName(e)
    local a = soft(function() return e.Axis end)
    if a == nil then return nil end
    local s = str(a)
    return (s:match("([^:%.]+)$") or s)
end

local function onAxis(e)
    local name = axisName(e) or "?"
    -- Named once each in the log, the same way buttons were learned: the runtime's spelling of
    -- the axes is not documented and the filter below depends on it.
    if M.axisNames[name] == nil then
        M.axisNames[name] = true
        _P("[pad] axis seen: " .. name)
    end

    -- The scale is not documented and both are plausible: a normalised -1..1, or the raw
    -- signed short SDL reports. Anything past the normalised range is taken for the latter and
    -- brought back, so the dead zone means the same thing either way.
    local v = tonumber(soft(function() return e.Value end)) or 0
    if math.abs(v) > 1.5 then v = v / 32767 end
    if math.abs(v) < M.AXIS_DEAD then return end
    M.lastAxis = { name = name, value = v, t = now() }

    -- Only the stick that walks. The right one turns the camera and a trigger is not a stick,
    -- and neither of them means "I am taking over".
    local low = name:lower()
    if low:find("right", 1, true) or low:find("trigger", 1, true) or
       low:find("camera", 1, true) then return end

    local nav = _G.Nav
    -- `nav.walking` used to be the test here, and it was wrong in the one case that matters:
    -- the layer drops that field after sixty seconds of walking, on a false reading of "stuck",
    -- and the moment a stop is sent - so on a long walk the stick went dead exactly when the
    -- player most wanted it. `stopArmed` answers the question actually being asked, which is
    -- whether the layer ever ordered a walk that has not been seen to end.
    if nav == nil or nav.stopArmed == nil or not nav.stopArmed() then return end
    local t = now()
    if M.stopSent ~= nil and (t - M.stopSent) < M.AXIS_QUIET_MS then return end
    M.stopSent = t
    -- Queued like every other command: inside an input handler the reads the layer needs are
    -- degraded (§9 rule 2). Not prevented, either - the stick must still drive the game.
    M.queue[#M.queue + 1] = "stopWalk"
end

local function onPad(eventName)
    return function(e)
        if #M.raw < 12 then
            local rec = describeEvent(e)
            rec._event = eventName
            M.raw[#M.raw + 1] = rec
        end
        local name = buttonName(e) or "?"
        local down = pressed(e)
        M.lastPad = { event = eventName, button = name, pressed = down, t = now() }
        if eventName == "ControllerAxisInput" then
            soft(function() onAxis(e) end)
            return
        end
        if eventName == "ControllerButtonInput" then
            M.log[#M.log + 1] = { t = now(), button = name, pressed = down }
            if #M.log > 120 then table.remove(M.log, 1) end
            -- Which buttons are down right now. `M.held` has been declared and cleared by
            -- padStart/padStop since the beginning and never once written to; filling it in
            -- is finishing what was started rather than inventing a mechanism.
            --
            -- It exists now because something has to be able to ask "is the player in the
            -- middle of a press", and the device hold below has to not write while they are.
            if name ~= "?" then
                if down == true then M.held[name] = true
                elseif down == false then M.held[name] = nil end
            end
            -- The cycle keys, remembered for the reader's next pass. A press that lands
            -- the cycle where it already stood changes nothing targetTick can see, so it
            -- was answered with silence. Only remembered here - the guard on who owns the
            -- d-pad this moment lives in the reader, because inside an input handler the
            -- reads it would need are degraded (§9 rule 2).
            if down == true and (name == "DPadLeft" or name == "DPadRight") then
                M.cycleNudge = M.ticks
            end
        end
        -- Any pad traffic at all, button or stick, as a tick number. A release is processed by
        -- the game a frame or two after it arrives here, so "nothing is held" is not the same
        -- as "the press is finished with".
        M.padSeenAt = M.ticks
        if M.speakPad and down == true then say(name, true) end
        if name == "?" or down ~= true then return end

        local cmd = M.BUTTONS[name]
        if cmd == nil and M.review then cmd = M.REVIEW_BUTTONS[name] end
        if cmd == nil and M.showInfo then cmd = M.SCREEN_BUTTONS[name] end
        if cmd ~= nil then
            -- Suppression is the one thing that cannot be deferred a frame.
            if not M.SHARED[cmd] then soft(function() e:PreventAction() end) end
            -- Everything else is queued: inside an input handler the property read is
            -- degraded and a node looks like it carries nothing (§9 rule 2).
            M.queue[#M.queue + 1] = cmd
            return
        end

        -- The bumpers are how tabs are switched, so a press means the list under the cursor
        -- is about to be a different one, its length has to be counted again, and the tab
        -- itself - the thing the press was for - has to be read and said.
        --
        -- And a tab the game settles by moving the cursor for you is still a tab the player
        -- only asked the name of. `tabTurned` says the last thing they did was turn the page,
        -- so the row the game parks them on is taken as read rather than read out; the next
        -- press of their own clears it and the cursor speaks again.
        if name == "LeftShoulder" or name == "RightShoulder" then
            M.listDirty, M.tabDirty, M.tabTurned = true, true, true
        else
            M.tabTurned = nil
        end

        if M.unknown[name] == nil and eventName == "ControllerButtonInput" then
            M.unknown[name] = true
            _P("[pad] button seen: " .. name)
        end
    end
end

-- The layer's whole control surface: the keyboard.
--
-- The pad plays the game, the keyboard drives the layer, and nothing is shared. These keys
-- reach the layer even in Controller mode, where the game's own keyboard bindings are dead
-- (J does not open the journal there) - because this is a Script Extender hook on the raw key
-- event, not a game binding. Every listed key is suppressed so nothing reaches the game;
-- anything not listed passes through untouched, Alt included.
--
-- Names as this runtime reports them, learned by pressing each key and reading
-- `Pad.unknownKeys`. Delete arrives as DEL, not DELETE, so the binding written from the SDL
-- name never fired once; both spellings are kept so neither runtime can be wrong.
--
-- What is deliberately absent: a key that reads out everything around. Thirty entries of
-- barrels and reeds is not a picture of a room, it is a wall the player has to sit through,
-- and the entry that mattered is somewhere in the middle of it. The list is walked one step
-- at a time, filtered by category, which is how a picture actually gets built.
--
-- Four of these mean one thing in the world and another on a screen, because the question
-- behind them is the same and only its subject changes. End asks "what does all this add up
-- to": the objective in the world, the character sheet on a screen. Delete asks "tell me
-- more about the thing that is selected": close on it out there, read its description here.
-- Insert is not here, and this is the reason, because it will look like an omission otherwise:
-- **Insert is NVDA's modifier key.** The screen reader claims it below the game, so nothing
-- bound to it ever reached this layer - and three things were bound to it for weeks. Repeating
-- the last line, reading a screen, and asking how the fight was going were all unreachable for
-- every NVDA user, which is very nearly every user this is written for. JAWS takes Insert too.
--
-- The lesson is bigger than the key: a binding cannot be assumed to arrive just because the
-- game receives it. Test a new one with the screen reader running, or it is a feature written
-- for nobody. `M.unknownKeys` prints what does arrive - press the key and read the log.
--
-- Pause is under the same suspicion and has not been confirmed either way: the player's
-- keyboard has six keys in that block - PageUp, PageDown, Home, End, Delete, Insert - and no
-- Pause among them. If it turns out to be unreachable as well, `where` needs a home or needs
-- retiring, and Alt+Pause is already covered by the left stick.
M.KEYS = {
    PAGEUP = "prev", PAGEDOWN = "next",     -- with Alt: previous / next category
    -- Home asks "how is the walk going", Alt+Home starts one. That way round because of which
    -- one is pressed more: setting off happens once, and then the question is asked over and
    -- over - are we getting closer, or is the character walking a circle - and it must be the
    -- easier press. Stopping is no longer a key at all: the left stick does it (M.axisTick).
    HOME = "progress",                      -- how far to the target / top of the screen
    END = "quest",                          -- the objective, or the summary of the screen
                                            -- with Alt: how the fight is going
    DELETE = "range", DEL = "range",        -- how far the scanner looks / details of a screen
                                            -- with Alt: where you are
}
-- Pause was `where`, and Pause is the third key in a row to turn out not to exist for the player
-- it was written for: their keyboard has six in that block - PageUp, PageDown, Home, End,
-- Delete, Insert - and Pause is not among them. On the keyboards that do carry it, it sits away
-- from those six and behind Fn as often as not.
--
-- So the layer now uses five keys and their Alt forms, and that is the whole surface. Ten
-- commands is not a limit worth fighting: a key nobody can press is worth less than no key.

-- Alt is a modifier here and a game key everywhere else - BG3 highlights loot while it is
-- held - so it is watched, never suppressed.
M.ALT_KEYS = { LALT = true, RALT = true, ALT = true }
M.altDown = false

M.unknownKeys = {}

local function keyName(e)
    local k = soft(function() return tostring(e.Key) end)
    if k == nil then return nil end
    return k:upper():gsub("^SDLK_", "")
end

local function keyPressed(e)
    local v = soft(function() return e.Pressed end)
    if type(v) == "boolean" then return v end
    local s = soft(function() return tostring(e.Event) end)
    if type(s) == "string" then return s:lower():find("down") ~= nil end
    return nil
end

-- Which command a key means right now. Alt turns the list keys into category keys - one pair
-- of keys for "next thing" and "next kind of thing", which is how a screen reader's own
-- navigation reads and needs no second row of bindings to remember.
local ALT_CMD = { prev = "catPrev", next = "catNext" }
-- Setting off is the rarer press, so it takes the modifier and the bare key reports the walk.
-- Written this way rather than in the table above because "goto" is a Lua keyword and cannot
-- be a key in a constructor.
ALT_CMD["progress"] = "goto"
-- Stopping by hand is gone with Pause and is not being rehoused. The left stick has done it
-- since the stick fix (M.axisTick), that is the reflex a player actually reaches for, and a
-- second way to do it was already described two comments above as no longer a key at all.
-- How the fight is going, on the modifier of the key that already asks "what does all this add
-- up to". It took this slot because Insert - where it used to live - turned out to be NVDA's
-- own modifier and reached the layer never.
ALT_CMD["quest"] = "fight"
-- Delete used to walk to the game's own target - the one its d-pad cycle has picked - which
-- in a fight is a different thing from the scanner's selection and out of one is usually the
-- same thing said twice. So the key now carries how far the scanner looks, which is asked
-- constantly, and closing on the game's target moves to Alt, where it is still there for the
-- fight it was written for.
ALT_CMD["range"] = "approach"

-- The keys the layer must hand back while the cursor is inside a text box.
--
-- Three of the layer's five are editing keys everywhere else in computing: Home and End move
-- the caret to the ends of the line and Delete removes the character in front of it. A player
-- typing a character's name who reaches for Home to fix the first letter would instead be told
-- the top of the screen, and the box would never see the press - `PreventAction` had already
-- taken it. There is no way to notice that from inside the game: the layer answers, so the key
-- is clearly arriving, and the only sign that the box was meant to have it is the name not
-- changing.
--
-- PageUp and PageDown stay with the layer, and that is not an oversight. A Noesis text box does
-- nothing with either, so nothing is being taken from the box - and re-reading the screen is
-- exactly what a player wants most while typing into it.
--
-- Alt makes no difference here. Alt+Home and Alt+Delete are world commands - walk there, close
-- on the target - and there is no world to walk in while a name is being typed.
local EDIT_KEYS = { HOME = true, END = true, DELETE = true, DEL = true }

-- Set by the reader, read here. The input handler cannot ask the tree anything: its reads are
-- degraded (§9 rule 2) and this one has to be right on the first frame of a keypress. So the
-- reader decides once a pass whether the cursor is in a field and leaves the answer here.
M.editing = false

local function onKey(e)
    local k = keyName(e)
    if k == nil then return end

    -- Hold the interface together on the frame it is at risk, not half a second later. This
    -- runs before the game sees the key, which is the only moment early enough to matter.
    --
    -- Removed once, on a measurement that said the flag is never cleared - and put back,
    -- because the build with it kept the interface through twenty-six device thefts in one
    -- character creation and the build without it lost the interface to a single arrow key.
    -- The measurement had two holes: the re-assert counter is zeroed by every hot reload,
    -- of which that day had dozens, and a fall with the flag true is also what a pad going
    -- to standby looks like - a different failure wearing the same symptom. This time every
    -- re-assert is logged the moment it happens.
    if M.holdMixedInput ~= nil then soft(M.holdMixedInput) end
    -- A keystroke is the only thing the device hold exists to undo, so it is also the only
    -- thing that opens the window in which it is allowed to write. Set here and read by the
    -- reader; nothing is written from inside the input handler, which runs before the game
    -- has processed the key and so would be putting the device back too early to matter.
    M.padKeyAt = M.ticks

    -- Tracked on both edges, and never suppressed: holding Alt is how BG3 highlights loot.
    if M.ALT_KEYS[k] then
        M.altDown = (keyPressed(e) == true)
        return
    end

    -- While the controller interface is up and the cursor is not in a text box, no keyboard
    -- key reaches the game at all. There is nothing one could do there: the controller
    -- screens take no keyboard commands, and the one thing a key press does accomplish is
    -- tearing the whole interface down - the flap is measured (probe 10.08.2026 evening:
    -- PlayerDevices[1] runs mouse, then -1, then keyboard within three frames of one arrow
    -- key) and it is decided before anything reactive can answer. The same probe showed the
    -- other half: a key the layer suppresses causes no flap at all, which is why the layer's
    -- own five keys never hurt. Everything reactive was tried first and measured wanting: the
    -- coexistence flag is never cleared (reasserts stood at zero at the moment of loss), and
    -- the device hold wrote six times while the interface fell anyway.
    --
    -- Inside a text box nothing is suppressed - typing needs the keys, and there the game
    -- accepts them without moving the interface, with the device hold mopping up the field.
    -- With the interface down, nothing is suppressed either: the keyboard is then the
    -- player's only way to drive the mouse-and-keyboard screens the game has put up.
    --
    -- `M.editing` follows the reader at 5 Hz, so the first letter typed within a fifth of a
    -- second of focusing a box can still be eaten. The cost of the other order is worse: a
    -- suppression that trusted a stale `editing` through a screen change would hand the game
    -- exactly one interface-tearing key.
    local mute = (M.controllerUi == true) and not M.editing

    if keyPressed(e) ~= true then
        if mute then soft(function() e:PreventAction() end) end
        return
    end
    if M.editing and EDIT_KEYS[k] then return end
    local cmd = M.KEYS[k]
    if cmd ~= nil and M.altDown and ALT_CMD[cmd] then cmd = ALT_CMD[cmd] end
    if cmd == nil then
        -- Learn what this runtime calls its keys, the same way the pad buttons were learned,
        -- and only once each so a held key does not fill the log.
        if M.unknownKeys[k] == nil then
            M.unknownKeys[k] = true
            _P("[pad] key seen: " .. k)
        end
        if mute then soft(function() e:PreventAction() end) end
        return
    end
    -- Suppression is the one thing that cannot wait for the next frame (E1).
    soft(function() e:PreventAction() end)
    M.queue[#M.queue + 1] = cmd
end

function M.keysStart()
    M.keysStop()
    local id = Ext.Events.KeyInput:Subscribe(onKey)
    -- Subscribe returns nil for a wrong event name rather than throwing (§А).
    if id == nil then _P("[pad] FAILED: KeyInput:Subscribe returned nil") return false end
    M.keyId = id
    _G.A11Y_KEYS = id
    _P("[pad] keyboard commands active (" .. tostring(id) .. ")")
    return true
end

function M.keysStop()
    local id = M.keyId or _G.A11Y_KEYS
    if id ~= nil then soft(function() Ext.Events.KeyInput:Unsubscribe(id) end) end
    M.keyId, _G.A11Y_KEYS = nil, nil
end

function M.padStart()
    M.padStop()
    _G.A11Y_PAD = {}
    local ok = {}
    for _, name in ipairs(M.EVENT_NAMES) do
        local ev = Ext.Events[name]
        if ev ~= nil then
            local id = soft(function() return ev:Subscribe(onPad(name)) end)
            if id ~= nil then
                M.subs[name] = id
                _G.A11Y_PAD[name] = id
                ok[#ok + 1] = name
            end
        end
    end
    M.held = {}
    _P("[pad] subscribed: " .. (#ok > 0 and table.concat(ok, ", ") or "NOTHING"))
    return ok
end

function M.padStop()
    if _G.A11Y_PAD ~= nil then
        for name, id in pairs(_G.A11Y_PAD) do
            local ev = Ext.Events[name]
            if ev ~= nil then soft(function() ev:Unsubscribe(id) end) end
        end
    end
    _G.A11Y_PAD = nil
    M.subs = {}
    M.held = {}
end

function M.padDump()
    _P("[pad] " .. #M.raw .. " raw shapes, " .. #M.log .. " logged presses")
    A.write("pad_events", { raw = M.raw, log = M.log, seen = M.unknown })
    return M.raw
end

-- finding the screen --------------------------------------------------------------

--- Walk one subtree rather than the whole root.
local function walkFrom(node, visit, maxNodes)
    local n, seen, stop = 0, {}, false
    local function rec(o, depth)
        if stop or o == nil or n >= (maxNodes or 4000) or depth > 40 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        if visit(o, depth, n) then stop = true return end
        local ch, cn = A.kids(o)
        for i = 1, cn do
            if stop then return end
            rec(ch[i], depth + 1)
        end
    end
    rec(node, 0)
    return n
end
M.walkFrom = walkFrom

--- The screen containers, straight off ContentRoot.
---
--- Deliberately does not descend into the widgets: this runs several times a second, and the
--- point is to pay for reading one screen rather than all of them. About fifteen nodes.
local function findWidgets(maxDepth)
    local root = soft(Ext.ClientUI.GetRoot)
    if root == nil then return {}, 0 end
    local out, n, seen = {}, 0, {}
    local function rec(o, depth)
        if o == nil or depth > (maxDepth or 6) or n > 60 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local cls = select(1, A.splitToString(A.realType(o)))
        if cls:find("UIWidget", 1, true) then
            local p = props(o)
            out[#out + 1] = { node = o, name = str(p.Name), visible = p.IsVisible,
                              order = #out + 1, depth = depth }
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(root, 0)
    return out, n
end
M.findWidgets = findWidgets

--- Read one screen: its visible text in order, and the element it has focused.
---
--- Hidden branches are pruned rather than walked. That is not only cheaper - it is what
--- keeps the readout honest, since BG3 leaves whole panels in the tree with IsVisible false
--- and reading them would announce things that are not on screen.
local function visibleScan(node, nodeCap, textCap)
    local texts, focus, n = {}, nil, 0
    local visited = {}
    nodeCap, textCap = nodeCap or 900, textCap or 40
    local capped = false
    local function rec(o, depth)
        if o == nil or depth > 40 then return end
        if n >= nodeCap then capped = true return end
        local id = tostring(o)
        if visited[id] then return end
        visited[id] = true
        local p = props(o)
        if p.IsVisible == false then return end
        n = n + 1

        if focus == nil and (p.IsFocused == true or p.IsKeyboardFocused == true) then
            local cls = select(1, A.splitToString(A.realType(o)))
            focus = { class = cls, name = str(p.Name), depth = depth,
                      keyboard = p.IsKeyboardFocused == true,
                      text = select(1, A.describe(o)) }
        end
        if #texts < textCap then
            local cls, label = A.splitToString(A.realType(o))
            -- Same reason as in collectText: a nine-slice frame is thirty Image nodes, and
            -- a screen's worth of them eats the node budget before any text is reached.
            if A.NO_TEXT[cls] then return end
            -- Adjacent duplicates only. The visual and logical trees overlap, so a node is
            -- reached twice and its text arrives twice in a row - but `visited` cannot
            -- catch that, because the two references are separate Lua userdata and
            -- tostring() gives different addresses for the same underlying element.
            -- Deduplicating by text outright was the old fix, and it silently deleted real
            -- content: an ability block is a column of numbers, and the second 10 on the
            -- screen belongs to a different ability. That is why Интеллект used to read
            -- with no value at all. Two equal values are never adjacent - the ability's
            -- name sits between them - so collapsing only neighbours separates the cases.
            for _, s in ipairs(A.strings(p.Text, label)) do
                if A.looksLikeText(s) then
                    s = s:gsub("^%s+", ""):gsub("%s+$", "")
                    if texts[#texts] ~= s then texts[#texts + 1] = s end
                end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    return { nodes = n, texts = texts, focus = focus, capped = capped }
end
M.visibleScan = visibleScan

--- "Real content" is not "any text": ModDownloadingWidget sits above the menu permanently
--- and holds a single character (a counter reading "0"), which was enough to make it beat
--- the main menu on a first-with-text rule. Two lines and twenty nodes separates a screen
--- from a badge, without a list of overlay names to keep up to date.
local function hasSubstance(info)
    return #info.texts >= 2 and info.nodes >= 20
end

--- Which screen the player is actually looking at.
---
--- Topmost first: the widgets stack in z-order and the newest is last. A widget holding a
--- focused element wins outright, since that is the game saying where the player is; failing
--- that, the topmost widget with real content does.
function M.active(textCap, nodeCap, wantThin)
    local ws = findWidgets()
    if #ws == 0 then return nil end

    -- A confirmation box is the screen for as long as it is up. It holds no focus of its own
    -- while the screen underneath keeps one, so without this every question about "the
    -- screen" - read it, review it, where am I - is answered by what the box is standing in
    -- front of.
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.MODAL_NAMES[str(w.name)] then
            local info = visibleScan(w.node, nodeCap or M.nodeCap, textCap or 40)
            if #info.texts > 0 then
                return { name = w.name, node = w.node, texts = info.texts,
                         focus = info.focus, nodes = info.nodes, capped = info.capped,
                         widgets = #ws, modal = true }
            end
        end
    end

    -- A panel the player opened is the screen too, and for a stronger reason than the box
    -- above: it holds no focus at all, so without this it loses to whatever HUD widget happens
    -- to sit higher in the stack. Checked before the focus loop, not after - a badge that
    -- claims focus behind an open container is not what the player is looking at.
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.PANEL_NAMES[str(w.name)] then
            local info = visibleScan(w.node, nodeCap or M.nodeCap, textCap or 40)
            if #info.texts > 0 then
                return { name = w.name, node = w.node, texts = info.texts,
                         focus = info.focus, nodes = info.nodes, capped = info.capped,
                         widgets = #ws, panel = true }
            end
        end
    end

    local fallback, thin = nil, nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false then
            local info = visibleScan(w.node, nodeCap or M.nodeCap, textCap or 40)
            local rec = { name = w.name, node = w.node, texts = info.texts,
                          focus = info.focus, nodes = info.nodes, capped = info.capped,
                          widgets = #ws }
            if info.focus ~= nil then return rec end
            -- The widget's own record of where its focus is, which is a different question
            -- from "is a node under it flagged focused" and answers when that one does not.
            -- Measured 2026-08-07 on the Larian sign-up screen: SignUp_c reported
            -- `FocusedElement = UsernameEdit` while nothing under it had IsFocused set, so the
            -- scan found no focus, the loop fell through to the main menu underneath - which
            -- did have one, on a button the player was nowhere near - and every question about
            -- "the screen" was answered by the screen behind the one they were typing into.
            --
            -- Guarded by substance for the same reason the fallback is: a badge that exposes a
            -- focused element must not beat the panel it is floating over.
            if hasSubstance(info) then
                local wf = soft(function() return M.widgetFocus(w.node) end)
                if wf ~= nil then
                    local wp = props(wf)
                    rec.focus = { class = select(1, A.splitToString(A.realType(wf))),
                                  name = str(wp.Name), depth = -1,
                                  keyboard = wp.IsKeyboardFocused == true,
                                  text = select(1, A.describe(wf)) }
                    return rec
                end
            end
            if fallback == nil and hasSubstance(info) then fallback = rec end
            if thin == nil and #info.texts > 0 then thin = rec end
        end
    end
    -- The thin one is returned only when asked for explicitly: during a transition the
    -- badges are briefly all there is, and announcing "ModDownloadingWidget, 1 строка"
    -- between two real screens is worse than saying nothing.
    if fallback ~= nil then return fallback end
    if wantThin then return thin end
    return nil
end

-- commands -------------------------------------------------------------------------

M.cursor = 0            -- review position within the current screen's lines
M.lines = {}
M.lastScreen = nil
M.lastFocus = nil

-- Screens whose first line is not their title.
--
-- The title is normally the first string in the widget, and normally that is right. The
-- journal is not: its first line is the tab strip, so opening it announced "Карта, 24 строк"
-- while the player was looking at the quest log. Named screens are listed here; everything
-- else keeps the first-line rule, which is right far more often than it is wrong.
M.SCREEN_TITLES = {
    JournalQuest = T"Quest journal",
    JournalQuest_c = T"Quest journal",
    Journal = T"Journal",
    Journal_c = T"Journal",
    -- Character creation has no title text of its own at all: the first string in the widget
    -- is the value of the first spinner, so arriving on it announced "По выбору".
    CharacterCreation_c = T"Character creation",
    CharacterCreation = T"Character creation",
    -- Levelling up is built from the same panels and has the same problem: its first string
    -- is the heading of whichever step the sequence happens to be on ("Заклинания"), which
    -- says what the player is choosing and not that a level is being taken at all.
    CharacterLevelUp_c = T"Level up",
    CharacterLevelUp = T"Level up",
    CharacterRespec_c = T"Respec",
    CharacterFullRespec_c = T"Full respec",
    -- The examine sheet has no title text either, and its first string is the first hint in
    -- the strip along the bottom - so opening it on an object announced «Scrollen», which is
    -- the name of a button and not of a screen.
    Examine_c = T"Examine",
    ExamineSurfaces_c = T"Examine",
    -- The loot panel's first string is the weight readout ("49,1"), which as a title says
    -- nothing about what has just opened in front of the player.
    Container_c = T"Container",
    Trade_c = T"Trade",
    Loot_c = T"Loot",
    -- The options screen has no title text either, and its first string is the name of the
    -- first tab - which the tab strip is about to announce in its own right. So arriving
    -- there said "Игра. Игра." and never the word the player pressed to get there.
    Options_c = T"Options",
    Options = T"Options",
    -- A book holds no text in its tree at all - `ls.LSBook` lays the page out itself - so
    -- there is no first string for the rule to take.
    Book_c = T"Book",
    Book = T"Book",
    -- Its first string is the tab strip, so the rule that takes the first line would announce
    -- "Обзор" and never the screen the player has just opened.
    ModBrowser_c = T"Mod manager",
    ModBrowser = T"Mod manager",
}

local function screenTitle(a)
    local named = a.name and M.SCREEN_TITLES[tostring(a.name)]
    if named then return named end
    -- A screen that names its own heading is better than the first-string rule, and it is the
    -- game's own words rather than ours. Shallow on purpose: a `Title` further down belongs to
    -- something inside the screen - the mod browser has one on its tag list - and only a node
    -- near the root is the screen's. The sign-up screen is what asked for this: its first
    -- string is the privacy-policy link, so arriving on it announced "Политика
    -- конфиденциальности" while the player was looking at "СОЗДАТЬ УЧЕТНУЮ ЗАПИСЬ LARIAN".
    if a.node ~= nil then
        local t = soft(function()
            local n = M.namedNode(a.node, "Title", 6, 600, true)
            if n == nil then return nil end
            local s = A.collectText(n, 10, 4)[1]
            if s ~= nil and A.looksLikeText(s) and s ~= "[ForceUpdate]" then return s end
            return nil
        end)
        if t ~= nil then return t end
    end
    return (a.texts and a.texts[1]) or tostring(a.name)
end

-- One tick, one utterance.
--
-- The speech bridge is a single file rewritten per line (E6), so two `say` calls in the same
-- tick are not two lines - the second overwrites the first before the companion has looked,
-- and the first is simply never heard. That is not a theoretical hazard: arriving on a
-- screen said its title and then, a few statements later in the same pass, the focused
-- element, so no screen title has ever been spoken. Switching tabs on the options screen
-- went the same way.
--
-- So everything that wants to be said in a pass is queued instead, and joined at the end
-- into the one line the bridge can carry. Order is arrival order, which is also the order a
-- player needs it: where you are, then what you are on.
M.pending = {}

local function pend(s)
    if type(s) == "string" and s ~= "" then M.pending[#M.pending + 1] = s end
end

local function flush(interrupt)
    if #M.pending == 0 then return false end
    local line = table.concat(M.pending, ". ")
    M.pending = {}
    say(line, interrupt)
    return true
end

--- Say one line of the review cursor.
---
--- This is what makes Options and Load usable at all today: they mark no Noesis focus, so
--- there is nothing to follow, but their text is right there in the widget. The cursor is
--- ours - it moves only on our chord, never on the game's own navigation - so it cannot
--- fight the game's highlight, and it cannot get out of step with it either, because it
--- makes no claim to be it.
--- Re-read the screen before reviewing it.
---
--- The line list used to be captured once, when the screen came up. On character creation
--- the screen never changes - picking a different origin rewrites the whole right-hand
--- panel while CharacterCreation_c stays exactly where it is - so a review taken from the
--- old capture described the character the player had already moved off. The scan is ~20 ms
--- on the largest screen, which is affordable when it happens on a keypress rather than on
--- every tick.
---
--- Which is what it was written for and never did: the refresh was wired into the "top of
--- the list" key alone, and stepping through the lines walked whatever list happened to be
--- in M.lines - the one captured when the screen came up. Character creation is exactly the
--- screen that breaks: it never changes widget, so the capture is from the first moment the
--- player arrived and describes a character they have long moved off.
---
--- The lists a command builds are left alone. Reading the details or the summary puts them
--- under the cursor deliberately, so that PageUp/PageDown walks what was just read; Home
--- brings the screen back.
M.linesFrom = "screen"

local function refreshLines(force)
    -- Through M, not the local: navMode is declared below this point in the file.
    if M.navMode ~= nil and M.navMode() ~= nil then return end
    if M.linesFrom ~= "screen" and not force then return end
    local a = M.active(120, 2500)
    if a == nil then return end
    M.lines, M.linesFrom = M.linesOf(a), "screen"
    if M.cursor > #M.lines then M.cursor = #M.lines end
end

local function sayLine(delta)
    local n = #M.lines
    if n == 0 then say(T"no lines") return end
    local i = M.cursor + delta
    if i < 1 then i = 1 end
    if i > n then i = n end
    M.cursor = i
    say(M.lines[i] .. ", " .. i .. T" of " .. n)
end

--- Say how big a list is and read its first entry - never the list.
---
--- The world reader has worked this way from the start (see "what is deliberately absent" on
--- M.KEYS), and the player's instruction on 2026-08-08 was that a screen is no different:
--- emptying twenty entries into somebody's ear is not information, because it cannot be
--- remembered and cannot be stopped, and the one that mattered is somewhere in the middle. The
--- listener sets the pace with PageUp/PageDown, or with the d-pad where the game owns the list.
---
--- One utterance and not two. The speech bridge is a file rewritten whole, so a second say() in
--- the same tick erases the first (§G2) - the shape and the first line travel together or the
--- shape is never heard at all.
---
--- `head` is optional and is only worth passing when the list has a name the player did not
--- just say themselves: the screen's title is worth hearing, "details" is not - they pressed
--- the key that means details.
local function sayList(head)
    local n = #M.lines
    if n == 0 then
        say(head ~= nil and (head .. T", empty") or T"no lines")
        return
    end
    M.cursor = 1
    local shape = M.plural(n, "line")
    if head ~= nil then shape = head .. ", " .. shape end
    say(shape .. ". " .. M.lines[1] .. ", 1" .. T" of " .. n)
end

--- In a session the review cursor walks the world instead of a screen: there is no panel to
--- read, and the list a player needs is the one of things standing around them.
---
--- Except when there is a panel. Character creation is a screen *inside* a running session -
--- the character exists, so `nav.me()` answers - and every key was therefore handled by the
--- world scanner standing behind it: PageDown listed barrels, End walked to the objective,
--- Delete closed on a target. The screen itself could not be reviewed at all.
---
--- A screen is told from the world by the focus. In a session nothing is focused anywhere
--- (§D12) - that is why in-game reading had to be event-driven in the first place - so a
--- widget that does hold a Noesis focus is a panel the player has opened, and while one is
--- up the keys belong to it.
local function navMode()
    local nav = _G.Nav
    if nav == nil or M.inDialogue then return nil end
    -- A tooltip the player raised is a thing to read, not a room to walk around in. Without
    -- this the list keys went to the world scanner while a tooltip was on screen and answered
    -- "Attrappe, companion, 1 m" to somebody trying to reach the second half of a description.
    --
    -- `M.screenUp` could not catch it. That is `screenBig`, and `screenBig` is "does this
    -- widget have at least eight strings in it", measured by a plain scan - and a tooltip
    -- widget does not: the reader's own walk over `PinnedTooltips_c` returns "AdornerDecorator"
    -- and nothing else, because its text is behind presenters that only `tooltipLines` knows
    -- how to open. So by the only test available it looked like a HUD badge, and the layer
    -- decided the player was outdoors.
    --
    -- `M.lastTip` is the tick's own record of a tooltip being up and having been read, so this
    -- costs nothing and cannot disagree with what was just spoken.
    if M.lastTip ~= nil then return nil end
    if M.screenUp then return nil end
    if soft(function() return nav.me() end) == nil then return nil end
    return nav
end
M.navMode = navMode

local function perform(cmd)
    local nav = navMode()

    if cmd == "goto" then
        -- In the world: walk to what the scanner has selected. On a screen the same key keeps
        -- its old meaning, the top of the list, where "go there" means nothing - and it is
        -- also the way back to the screen after the details or the summary have been put
        -- under the cursor.
        if nav ~= nil then nav.goTo()
        else refreshLines(true) M.cursor = 1 sayLine(0) end
    elseif cmd == "progress" then
        -- The question a walk raises and the layer could not answer: how far is left, and is
        -- that number going down. Without it "иду к рюкзаку" is a promise with no way to check
        -- it, and a character walking a circle sounds exactly like one walking a path.
        -- On a screen the key keeps Home's old meaning, the top of the list.
        if nav ~= nil then nav.progress()
        else refreshLines(true) M.cursor = 1 sayLine(0) end
    elseif cmd == "quest" then
        -- One key for "where does the story want me". It no longer walks: it puts the scanner
        -- on the "задача" category with the cursor on the nearest thing the story is asking
        -- for, and from there the ordinary keys do the rest - Home for how far and whether it
        -- is closing, the go key to set off, the cursor keys to pick a different quest. One
        -- press, one list, and choosing between two quests stops needing a key of its own.
        -- On a screen the same key answers the same question about a character rather than a
        -- map: the summary panel, which is what all the choices so far add up to.
        if nav ~= nil then nav.questGo() else perform("summary") end
    elseif cmd == "approach" then
        -- Closing on what the game's own target cycle has selected is the one move that cycle
        -- cannot make for itself: it selects, it does not walk. On Alt now, because in the
        -- open world it says the same thing as walking to the scanner's own selection.
        if nav ~= nil then nav.approach() else perform("details") end
    elseif cmd == "details" then
        -- Deliberately a key and not an announcement. The description of a value is said
        -- with it, because that is the choice being made; a tooltip, a sub-panel and a whole
        -- settings column are not, and reading them at every step would bury the one word
        -- that changed.
        local lines = M.detailsLines()
        if lines == nil then say(T"No details") return end
        M.lines, M.cursor, M.linesFrom = lines, 0, "details"
        -- Whose answer this is. See `detailsStep`, which will not walk it once the cursor has
        -- moved on to something the list does not describe.
        M.linesFocus = M.lastFocus
        -- No head: the player pressed the details key, so naming the list back to them spends
        -- a word on something they already know.
        sayList(nil)
    elseif cmd == "summary" then
        local lines = M.summaryLines()
        if lines == nil then perform("read") return end
        M.lines, M.cursor, M.linesFrom = lines, 0, "summary"
        sayList(nil)
    elseif cmd == "range" then
        -- How far "around me" reaches - the question a player exploring blind asks most
        -- often, which is why it sits on a key of its own. On a screen the key keeps its old
        -- meaning, the details of what is selected: there distances mean nothing.
        if nav ~= nil then nav.radiusStep(1) else perform("details") end
    elseif cmd == "stopWalk" then
        -- The stick was pushed while the layer had the character walking somewhere. Taken from
        -- _G.Nav rather than navMode(): whatever is on screen, the character is moving and the
        -- player has just said they want it to stop.
        local n = _G.Nav
        if n ~= nil and n.walking ~= nil then n.stop() end
    elseif cmd == "catPrev" or cmd == "catNext" then
        local delta = (cmd == "catNext") and 1 or -1
        if nav ~= nil then nav.categoryStep(delta) else refreshLines() sayLine(delta * 10) end
    elseif cmd == "read" then
        -- Whatever is worth reading at this moment, in that order. In a fight that is the
        -- fight. On a screen it is the screen in full - a menu is text, and reading it out is
        -- the point. In the open world it is neither: "everything around you" is a wall of
        -- barrels that builds no picture, and the category and its count are already
        -- announced by the key that switches them. So there it repeats the last thing said,
        -- which is what a listener actually reaches for when a line goes past.
        if nav ~= nil then
            local c = soft(function() return nav.combat() end)
            if c ~= nil and c.inCombat then nav.combatSay() return end
        end
        local a = M.active(80)
        if a == nil or (nav ~= nil and #a.texts < 8) then
            -- In a session every changing HUD badge looks like a screen (§D12), so a handful
            -- of lines is not one; fall back to repeating rather than reading a badge out.
            perform("repeat")
            return
        end
        M.lines, M.cursor, M.linesFrom = M.linesOf(a), 0, "screen"
        -- The screen's title is worth the word: this key can arrive on a panel the player did
        -- not open deliberately, and "which screen is this" is the first thing to answer.
        sayList(screenTitle(a))
    -- `where` used to be here - the screen, its section and the control under the cursor, said
    -- largest first. It lived on Pause, and the player has no Pause key, so it had never once
    -- been heard. Rather than take a slot off something in daily use, it is gone, and both
    -- halves of what it answered are already answered:
    --
    --   out in the world, by the "локации" category, which is where the player says they look;
    --   on a screen, by the arrival line (title and how many lines) and by the tab and the
    --   focused control, both of which are announced as they change.
    --
    -- What is left over is saying those again on demand, and repeating was retired the same day
    -- for the same reason - nobody asked for it. Removed 2026-08-08.
    elseif cmd == "fight" then
        -- Only what a list cannot answer: whose turn it is, how you are, how many are left.
        -- Who they individually are is the "враги" category, walked one at a time like
        -- everything else. On a screen there is no fight, so the key keeps its plain meaning.
        if nav ~= nil then nav.combatSay() else perform("summary") end
    elseif cmd == "repeat" then
        if M.lastSaid then A.say(M.lastSaid, true) else say(T"nothing to repeat") end
    elseif cmd == "next" then
        if nav ~= nil then nav.step(1) else refreshLines() sayLine(1) end
    elseif cmd == "prev" then
        if nav ~= nil then nav.step(-1) else refreshLines() sayLine(-1) end
    elseif cmd == "detailsStep" then
        -- The details key, and then the way through them, on one button.
        --
        -- A pad has no PageDown, and a player holding one has no hand free for the keyboard.
        -- So the second press means "and then?" rather than "say that again": the first reads
        -- the details and puts them under the cursor, every press after that walks a line.
        --
        -- It wraps instead of stopping at the end. Stopping is silence, and silence on a pad
        -- cannot be told apart from a button that never registered - the one failure mode this
        -- layer has hit most often.
        --
        -- The press is not taken from the game any more (see `M.SHARED`), so by the time this
        -- runs the game is already building its own tooltip for the focused element. Three
        -- outcomes, and the button means the same thing in all of them:
        --
        --   * a tooltip is up  - this press is the one that closes it, and the game is doing
        --     that. Saying anything over it would be answering a question nobody asked.
        --   * a tooltip appears - the reader speaks it, as it speaks any pinned tooltip, and
        --     puts its lines under the cursor so they can be walked.
        --   * nothing appears - the screen had no tooltip to give, and the layer answers for
        --     itself. That is the case the panel scan was written for and it is still right
        --     there: on the ability tab the answer is the whole settings column, which is not
        --     prose and is not in any tooltip.
        --
        -- Which of the three it is cannot be known here - the tooltip is a widget of its own
        -- and it is not up yet - so the fallback is armed and the tick decides.
        -- Through `M` and not the local: `tooltipNode` is declared further down the file, so
        -- the name does not exist yet where this function is compiled.
        local tipUp = soft(function() return M.tooltipNode(findWidgets()) end)
        -- `linesFocus` is what stops this walking last time's answer. The tick now leaves a
        -- tooltip it read under the cursor, and without a subject attached to that list every
        -- later press walked it again, wherever the cursor had gone: the first tooltip read
        -- correctly and then Überlegene Dunkelsicht was the answer to every question on the
        -- screen. An answer belongs to the thing it was asked about, and stops being an
        -- answer when the cursor leaves it.
        if M.linesFrom == "details" and #M.lines > 0 and tipUp == nil
           and M.linesFocus ~= nil and M.linesFocus == M.lastFocus then
            if M.cursor >= #M.lines then M.cursor = 0 end
            sayLine(1)
        else
            M.tipWait = now() + TIP_WAIT_MS
        end
    elseif cmd == "probe" then M.probeSelection("chord")
    end
end

local function drain()
    if #M.queue == 0 then return end
    local pending = M.queue
    M.queue = {}
    for i = 1, #pending do
        local r = try(perform, pending[i])
        if not r.ok then
            _P("[pad] command '" .. tostring(pending[i]) .. "' failed: " .. tostring(r.error))
        end
    end
end

-- the reader -------------------------------------------------------------------------

M.ticks = 0
M.period = 12           -- ticks between scans; 12 is ~5 Hz at 60 fps
M.nodeCap = 900
M.cost = 0
M.slowScans = 0
M.chainMisses = 0

--- The focused element of a screen, asked for directly.
---
--- The screen widget keeps a FocusedElement pointing straight at it. That was found by
--- dumping everything Options_c marks as selected, and it replaces both earlier approaches:
--- searching the subtree for IsFocused cost 19-24 ms and dropped the reader to 1 Hz, and
--- descending the IsKeyboardFocusWithin chain, while far cheaper, still walked the tree. Two
--- property reads now do it.
---
--- Returns nil when the screen holds no focus, which is an answer rather than a failure: it
--- is how a screen that keeps none is told apart from one that was scanned wrong.
--- Follow IsKeyboardFocusWithin down to the element that actually has the focus.
---
--- One walk of the focused path, not of the tree: at each level only the child that claims
--- focus within is descended, so the cost is the depth of the chain rather than the size of
--- the screen. That is why it is affordable as a fallback even though searching for
--- IsFocused outright was not (19-24 ms, which took the reader to 1 Hz).
--- The ancestors of the focused element, newest last. Kept because Noesis `Parent` is the
--- *logical* parent and comes back nil at the first template boundary - climbing it from a
--- control inside a template stops after two levels and never reaches the row it belongs
--- to. The descent below already passes through every ancestor, so recording them costs
--- nothing and is the only reliable ancestry available.
M.focusPath = {}

local function focusChain(node)
    local cur, guard = node, 0
    M.focusPath = { node }
    while cur ~= nil and guard < 40 do
        guard = guard + 1
        local ch, cn = A.kids(cur)
        local nxt = nil
        for i = 1, cn do
            local p = props(ch[i])
            if p.IsFocused == true then
                M.focusPath[#M.focusPath + 1] = ch[i]
                return ch[i]
            end
            if nxt == nil and p.IsKeyboardFocusWithin == true then nxt = ch[i] end
        end
        if nxt == nil then return nil end
        M.focusPath[#M.focusPath + 1] = nxt
        cur = nxt
    end
    return nil
end
M.focusChain = focusChain

--- The ancestors of a known node, root first, found by locating it rather than by
--- following a flag down.
---
--- focusChain takes the first child that reports IsKeyboardFocusWithin, and on character
--- creation more than one does - the flag is set all along the panel, not just on the row
--- in play - so it walks into a neighbouring setting and the caption comes back off by one
--- ("По выбору, Тип тела" for the body type). Searching for the element that actually has
--- the focus cannot drift: it either finds that node or reports nothing.
---
--- Pruned to the branches claiming focus, with one unpruned retry, because the pruned walk
--- is a few dozen nodes and the retry a few hundred - and it only ever runs for a control
--- whose own text was not enough.
local function pathTo(root, target)
    local id = tostring(target)
    local found = nil
    local function rec(o, stack, pruned, budget)
        if o == nil or found ~= nil or budget.n <= 0 then return end
        budget.n = budget.n - 1
        stack[#stack + 1] = o
        if tostring(o) == id then
            found = {}
            for i = 1, #stack do found[i] = stack[i] end
        else
            local ch, cn = A.kids(o)
            for i = 1, cn do
                if found ~= nil then break end
                if not pruned or props(ch[i]).IsKeyboardFocusWithin == true then
                    rec(ch[i], stack, pruned, budget)
                end
            end
        end
        stack[#stack] = nil
    end
    rec(root, {}, true, { n = 400 })
    if found == nil then rec(root, {}, false, { n = 1500 }) end
    M.focusPath = found or {}
    return found ~= nil
end
M.pathTo = pathTo

local function widgetFocus(node)
    local p = props(node)
    if p.FocusedElement ~= nil then
        -- Asking by name is safe here: GetAllProperties just proved it exists, so this
        -- cannot take the throwing path that costs 150x (E5).
        local live = soft(function() return node:GetProperty("FocusedElement") end)
        if type(live) == "userdata" then return live end
    end
    -- LoadGame_c keeps a real focus - its ExpanderButton reports IsFocused and
    -- IsKeyboardFocused - but exposes no FocusedElement on the widget, so the cheap ask
    -- comes back nil and the screen was read as one that holds no focus at all. That, not
    -- an unreachable view, is why the save list never announced anything (retires the
    -- "different device than Options_c" reading of §"что осталось" item 7).
    if p.IsKeyboardFocusWithin == true then return focusChain(node) end
    return nil
end
M.widgetFocus = widgetFocus

-- Reading a list-shaped screen ---------------------------------------------------
--
-- Options_c settled what these screens are made of:
--
--   ListBox HeaderCarouselList        the tabs; the open one is the ListBoxItem with
--     ListBoxItem IsSelected=true     IsSelected, and its text is a loca handle
--   ItemsControl Options              the rows
--     ContentPresenter AlternationIndex=0,1,2…    one per row - and this is what the
--       ls.LSTickBox                             screen's FocusedElement points at, so
--       ls.LSComboBox                            the row index comes free with the focus
--         ListBox RectList
--           ListBoxItem "Метрическая"
--           ListBoxItem "Имперская"  IsSelected=true
--
-- Which makes a proper linear readout possible: caption, value, position, without walking
-- the screen on every tick.

--- Localised text arrives as a handle ("h403a278dg5a07…") wherever the game stores a name
--- rather than a rendered string, exactly as Osi.GetDisplayName does (E10).
local function loca(v)
    if type(v) ~= "string" then return v end
    if v:match("^h%x%x%x%x%x%x%x%xg") == nil then return v end
    local t = soft(function() return Ext.Loca.GetTranslatedString(v) end)
    if type(t) == "string" and t ~= "" then return t end
    return v
end
M.loca = loca

--- One row: its caption, the value of the control in it, and what that control is.
---
--- The value cannot just be the row's text. A combo box keeps every option in the tree, so
--- collecting text from the row of a units setting yields "Метрическая, Имперская" - both of
--- them - when the value is whichever carries IsSelected.
local function readRow(node)
    local labels, value, kind = {}, nil, nil
    local seen = {}
    local function rec(o, depth)
        if o == nil or depth > 10 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        local p = props(o)
        if p.IsVisible == false then return end
        local cls, label = A.splitToString(A.realType(o))

        if cls:find("ListBox", 1, true) and not cls:find("Item", 1, true) then
            kind = kind or T"list"
            local ch, cn = A.kids(o)
            for i = 1, cn do
                local cp = props(ch[i])
                if cp.IsSelected == true then
                    local parts = A.collectText(ch[i], 30, 6)
                    if #parts > 0 then value = loca(parts[1]) end
                end
            end
            return          -- never read the unselected options
        end

        if cls:find("TickBox", 1, true) or cls:find("CheckBox", 1, true) then
            kind = T"checkbox"
            if p.IsChecked ~= nil then
                value = (p.IsChecked == true) and T"on" or T"off"
            end
        elseif cls:find("Slider", 1, true) then
            kind = T"slider"
            if type(p.Value) == "number" then value = tostring(math.floor(p.Value + 0.5)) end
        end

        for _, s in ipairs(A.strings(p.Text, label)) do
            if A.looksLikeText(s) then
                s = loca(s:gsub("^%s+", ""):gsub("%s+$", ""))
                if not seen["t:" .. s] then
                    seen["t:" .. s] = true
                    labels[#labels + 1] = s
                end
            end
        end

        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)

    local out = {}
    for i = 1, math.min(#labels, 3) do out[#out + 1] = labels[i] end
    if value ~= nil then out[#out + 1] = value end
    if kind ~= nil then out[#out + 1] = kind end
    if #out == 0 then return nil end
    return table.concat(out, ", ")
end
M.readRow = readRow

--- How long the current list is, and which tab it belongs to.
---
--- One walk, and only when the list itself has changed - on arriving at a screen, on a
--- bumper, or when the focused index runs past what was counted. The tab strip is the
--- shallowest ListBox on the screen; the value lists inside the rows sit far deeper.
local function listInfo(widgetNode, focusedNode)
    local fid = tostring(focusedNode)
    local byDepth, rowDepth = {}, nil
    local tabNode, tabDepth = nil, 999
    walkFrom(widgetNode, function(o, depth)
        local p = props(o)
        if p.AlternationIndex ~= nil then
            -- Alternation marks the items of every list on the screen, the tab strip and the
            -- combo boxes included, so the row's own level is what separates its siblings
            -- from everyone else's - and the level is found by meeting the focused node.
            byDepth[depth] = (byDepth[depth] or 0) + 1
            if tostring(o) == fid then rowDepth = depth end
        end
        if depth < tabDepth then
            local cls = select(1, A.splitToString(A.realType(o)))
            if cls:find("ListBox", 1, true) and not cls:find("Item", 1, true) then
                tabNode, tabDepth = o, depth
            end
        end
    end, 2500)
    local count = (rowDepth ~= nil) and (byDepth[rowDepth] or 0) or 0

    local tab = nil
    if tabNode ~= nil then
        walkFrom(tabNode, function(o)
            if tab ~= nil then return true end
            local p = props(o)
            if p.IsSelected == true then
                local parts = A.collectText(o, 30, 6)
                if #parts > 0 then tab = loca(parts[1]) end
            end
        end, 400)
    end
    return count, tab
end
M.listInfo = listInfo

-- A screen made of tabs, a panel and a summary ------------------------------------
--
-- Character creation is the first screen the layer meets that is not a list. It is a tab
-- strip along the top, one settings column for whichever tab is open, a sub-panel beside it,
-- and a summary of the character on the right. The bumpers move between tabs and the column
-- underneath is rebuilt each time. Three things were missing from the readout:
--
--   * **the tab itself**, which is the whole reason the bumper was pressed. Not because it
--     could not be found - the shallowest ListBox on a screen is its tab strip, which is
--     what the options screen already relies on - but because that code hangs off the
--     focused row's AlternationIndex, and the focus here is a spinner, which has none. So
--     the tab was read on Options and never on character creation.
--   * **the description beside the choice**. Every origin, race and class carries a
--     paragraph of prose, sitting in the panel as an ordinary text node a few levels from
--     the carousel that selects it - the most characterful text on the screen, and silent.
--   * **the summary**, which is the character sheet: race, class, the six abilities with
--     their values, initiative, hit points, proficiencies and skills.
--
-- All of it is reached from landmarks the game itself names, in one walk that stops at each
-- of them instead of descending: about 190 nodes rather than the screen's 1126, because the
-- panels hold everything and none of them has to be entered in order to be found.
--
--   ls.UIWidget CharacterCreation_c
--     Control gamePlayPage
--       ContentControl gameplaySubPanel       detail beside the column; usually empty
--       Control gameplayPanel                 the open tab's settings, and its prose
--       Control appearancePanel               the same slot on the Внешность tab
--       Grid tabNavigation
--         ListBox gameplayTabs                originTab raceTab subRaceTab classTab …
--           ListBoxItem raceTab IsSelected=true
--       Control summaryPanel                  the character sheet
--       ls.LSButton ToggleTooltips            "Подсказки (вкл)"
--
-- The options screen turns out to be built the same way, and nobody noticed for weeks: it
-- keeps a panel that explains whichever setting the cursor is on, and the layer read caption,
-- value and position off the row and stopped there. So "Кармические кубики, Вкл., флажок" was
-- announced and the sentence that says what karmic dice *are* was on the screen, unread.
--
--   ls.UIWidget Options_c
--     ListBox HeaderCarouselList            the tabs
--     ItemsControl Options                  the 33 rows - and 1050 of the screen's 1284 nodes
--     Grid PreviewScroll
--       StackPanel PreviewHolder
--         Run PreviewName                   the setting's own name, said already
--         TextBlock                         the paragraph, unnamed and unmarked
--
-- Which is why `Options` is a landmark here without anything reading it: a landmark is
-- recorded and not descended into, and pruning the rows is what brings PreviewScroll - past
-- node 1200 in a plain walk - inside the same 400-node budget the panels are found in.

local LANDMARKS = {
    gameplayTabs = "tabs", gameplayPanel = "panel", gameplaySubPanel = "sub",
    summaryPanel = "summary", appearancePanel = "appearance",
    PreviewScroll = "preview", Options = "rows",
}

--- The named panels of a screen, and the shallowest ListBox as a tab strip of last resort.
---
--- Hidden branches are pruned, which is what makes one function serve every tab: the
--- appearance tab swaps `gameplayPanel` for `appearancePanel` and only the live one is
--- returned. A landmark is recorded and not descended into - that pruning is the whole
--- economy here, since the three panels are 970 of the screen's 1126 nodes.
local function landmarks(node, budget)
    local out, n, seen = {}, 0, {}
    local stripDepth = 99
    local function rec(o, depth)
        if o == nil or n >= (budget or 400) or depth > 14 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        local key = LANDMARKS[str(p.Name)]
        if key ~= nil then out[key] = o return end
        if depth < stripDepth then
            local cls = select(1, A.splitToString(A.realType(o)))
            if cls:find("ListBox", 1, true) and not cls:find("Item", 1, true) then
                out.strip, stripDepth = o, depth
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    out.nodes = n
    return out
end
M.landmarks = landmarks

--- The entries of a tab strip, and which one is open.
---
--- Deduplicated by the item's own Name, and never by node identity: the visual and logical
--- trees hand back different Lua userdata for the same element, so a plain walk meets every
--- tab five times and "2 из 13" comes out as "15 из 65". Invisible entries are dropped -
--- the subclass and spell tabs are hidden until they apply, and counting them would put the
--- position out of step with what the bumpers actually visit.
local function tabItems(strip)
    local out, sel, seen = {}, nil, {}
    local function rec(o, depth)
        if o == nil or depth > 6 or #out >= 30 then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local cls = select(1, A.splitToString(A.realType(o)))
        if cls:find("ListBoxItem", 1, true) then
            local text = A.collectText(o, 24, 5)[1]
            if text == nil then return end
            local id = str(p.Name)
            if id == "nil" then id = text end
            if seen[id] then return end
            seen[id] = true
            out[#out + 1] = { text = loca(text), selected = p.IsSelected == true }
            if p.IsSelected == true then sel = #out end
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(strip, 0)
    return out, sel
end
M.tabItems = tabItems

--- Which section of the screen is open, said the way a player asks for it.
function M.tabState(widgetNode, marks)
    marks = marks or landmarks(widgetNode)
    local strip = marks.tabs or marks.strip
    if strip == nil then return nil end
    local items, sel = tabItems(strip)
    if sel == nil or #items < 2 then return nil end
    return { name = items[sel].text, index = sel, count = #items }
end

-- Prose is told from a label by its length, and nothing else works: the description is an
-- ordinary text node with no name, no class and no property to mark it as the important one
-- on the screen. The threshold is in bytes, and Russian costs two of them per letter, so 80
-- is about forty characters - comfortably above the longest caption here ("Случайно
-- выбранный персонаж", 27 letters) and far below the shortest description.
local PROSE_MIN = 80

--- The sentences under a node, in reading order.
local function proseUnder(node, cap, budget)
    local out, n, seen = {}, 0, {}
    local function rec(o, depth)
        if o == nil or #out >= (cap or 4) or n >= (budget or 300) or depth > 24 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        local cls, label = A.splitToString(A.realType(o))
        if A.NO_TEXT[cls] then return end
        for _, s in ipairs(A.strings(p.Text, label)) do
            if A.looksLikeText(s) and #s >= PROSE_MIN then
                s = loca(s:gsub("^%s+", ""):gsub("%s+$", ""))
                -- Adjacent only, for the reason given in visibleScan: the same sentence
                -- arrives twice, once on the text node and once on the Run inside it.
                if out[#out] ~= s then out[#out + 1] = s end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    return out
end
M.proseUnder = proseUnder

--- The name of the setting the preview panel is describing, and the description itself.
---
--- Not `proseUnder`, and the difference is the whole point. That one tells prose from a label
--- by length because on character creation there is nothing else to tell them apart by; here
--- the screen has already done the separating - everything under PreviewScroll is the
--- explanation, except the branch the game names PreviewName, which is the setting's own
--- caption. So the text is taken whole and no threshold is applied, which matters: the
--- shortest description on the Игра tab is "Отрегулировать интенсивность вибрации
--- контроллера." at 96 bytes against a PROSE_MIN of 80, and one shorter would have been
--- silently dropped.
---
--- A node with text of its own is not descended into, and that is the whole of the second
--- attempt at this. A description arrives in one of two layouts and the layer met the easy
--- one first: a single Run, where the TextBlock above it and the Run itself say the same
--- thing and the neighbour test collapses them. The other splits the paragraph across Runs
--- with LineBreaks between - the TextBlock still carries the whole of it - so collapsing
--- neighbours left the whole *and* both halves, and "Общая инициатива на полном экране" was
--- explained twice running. The container is the complete text and its Runs are that same
--- text cut up, so taking the container and stopping is right in both layouts.
---
--- Newlines are collapsed rather than kept. Several descriptions are laid out as a lead-in
--- and one paragraph per option ("Аватар: …", "Предыдущий: …"), and the sentence punctuation
--- already there is what a screen reader pauses on.
local function previewParts(node)
    local name, out, n, seen = nil, {}, 0, {}
    local function rec(o, depth, inName)
        if o == nil or #out >= 8 or n >= 200 or depth > 14 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        -- The caption is a branch, not a node: the game puts the name on the holder and the
        -- text on a Run below it, so this has to be carried down rather than tested once.
        local named = inName or (str(p.Name) == "PreviewName")
        local cls, label = A.splitToString(A.realType(o))
        local said = false
        if not A.NO_TEXT[cls] then
            for _, s in ipairs(A.strings(p.Text, label)) do
                if A.looksLikeText(s) then
                    said = true
                    s = (loca(s):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
                    if s ~= "" then
                        if named then name = name or s
                        elseif out[#out] ~= s then out[#out + 1] = s end
                    end
                end
            end
        end
        if said then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1, named) end
    end
    rec(node, 0, false)
    if #out == 0 then return name, nil end
    return name, table.concat(out, " ")
end
M.previewParts = previewParts

--- The description that belongs to the choice under the cursor.
function M.selectionProse(marks)
    if marks == nil then return nil end
    -- The options screen first: it is the one screen where both could be found at once (the
    -- rows are pruned, but a future tab need not be), and its preview is the more specific
    -- answer - it is bound to the row the cursor is on, where a panel is bound to the screen.
    -- The name is dropped here and kept for the details key: the row has just been announced
    -- and saying "Кармические кубики. Кармические кубики позволяют…" is one word of answer
    -- behind one word of echo.
    if marks.preview ~= nil then
        local _, said = previewParts(marks.preview)
        if said ~= nil then return said end
    end
    local node = marks.panel or marks.appearance
    if node == nil then return nil end
    local parts = proseUnder(node, 4, 300)
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

--- One sentence, not eight.
---
--- Larian's inline markup does not flatten: `<LSTag Tooltip="CampSupplies">припасов</LSTag>`
--- becomes an element of its own between the plain runs, so a walk collects the sentence in
--- pieces -
---
---     "У вас достаточно" · "припасов" · ", чтобы восстановить все" · "ОЗ" · "и" · …
---
--- and every piece said as its own line is a sentence read like a shopping list. Depth-first
--- order is already the reading order, so they only have to be glued: a space between two
--- words, nothing before a comma. That is the whole rule, and it puts the sentence back the
--- way it was written.
local function glue(parts)
    local text = nil
    for _, s in ipairs(parts) do
        if text == nil then text = s
        elseif s:find("^[,%.%!%?%;%:%)]") then text = text .. s
        else text = text .. " " .. s end
    end
    return text
end

--- The game's own tooltip, when the player has asked for one.
---
--- On the pad that is the Back button - `UIPinTooltip` in the binding table, next to
--- `UIShowInfo` on the right stick - and the game answers by putting a whole widget named
--- `PinnedTooltips_c` on ContentRoot. Which is why searching the character-creation screen
--- for a tooltip found nothing: a tooltip here is a screen of its own, and it exists only
--- while it is pinned. `WorldTooltips` is a different thing and is never this - that is the
--- in-world highlight of everything interactable nearby.
local function tooltipNode(ws)
    for i = #ws, 1, -1 do
        local w = ws[i]
        local nm = tostring(w.name)
        if w.visible ~= false and nm:find("Tooltip", 1, true) and nm ~= "WorldTooltips" then
            return w.node, nm
        end
    end
    return nil
end
M.tooltipNode = tooltipNode

--- What a pinned tooltip actually says, section by section.
---
--- Anchored on the `tooltipContent` presenters and never on the widget root, because the root
--- cannot be walked down to them: `TTFrame` wraps the body in an `ls.LSNineSliceImage`, and
--- that class is in `A.NO_TEXT` - a nine-slice is a thirty-Image decorative frame everywhere
--- else in the game, and skipping it is what stopped every spinner reading as its caption
--- alone. Here Larian hangs the content *inside* the frame, so the walk returns at the frame
--- and the whole tooltip goes with it. Read from the root, a full spell tooltip gave up four
--- strings: "AdornerDecorator", a class name that leaked through as text, and the three button
--- hints along the bottom. None of the spell.
---
--- The nesting is already done by the game. A tooltip that opens another does not replace it
--- and does not stack a second window: `ChildTooltips` fills with one `Container` per child,
--- each carrying a `tooltipContent` of its own, all inside the same widget. So there is
--- nothing to follow and no way back to keep - the children are siblings in tree order, and
--- reading them in that order is reading the tooltip. Acid Splash comes out as the spell, then
--- its range, then its saving throw, then what it costs.
---
--- One line per section, glued within it. The sections are separate facts and belong under the
--- review cursor separately; the pieces inside one are a split sentence and belong together.
--- Pass a table as `rows` to collect the same sections unglued, one string per line of the
--- tooltip, for the review cursor to step through.
local function tooltipLines(node, rows)
    local out, n, seen = {}, 0, {}
    local function rec(o, depth)
        if o == nil or n >= 1500 or depth > 40 then return end
        -- The visual and logical trees overlap, so one presenter is reached down a dozen
        -- paths. Without this the walk found the same tooltip 134 times and said it 134
        -- times; with it, four sections. Every other walk in this file keeps the same set.
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        -- The body, and nothing below it: visibleScan takes it from here, and inside the
        -- presenter the nine-slice is a frame again and skipping it is right.
        if str(p.Name) == "tooltipContent" then
            local texts = visibleScan(o, 600, 40).texts
            -- Two shapes of the same section, because two things want it and they want it
            -- differently. Spoken, it has to be one sentence: the bridge rewrites a file
            -- whole, so a section said in six pieces is five pieces erased (§G2). Walked, six
            -- pieces is the point - "Heimlichkeit", "Geschicklichkeit", "+0 auf
            -- Heimlichkeit-Würfe", the description, are four answers to four questions, and a
            -- cursor that steps over all of them in one go is a cursor with two positions.
            if rows ~= nil then
                for i = 1, #texts do rows[#rows + 1] = texts[i] end
            end
            local s = glue(texts)
            if s ~= nil and s ~= "" then out[#out + 1] = s end
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    return out
end
M.tooltipLines = tooltipLines

--- The accessible tooltip for whatever is under the cursor. One source, and every caller.
---
--- Three things ask this question and they used to answer it three different ways: the
--- reader's tick, which notices a tooltip appearing; the details key on the keyboard; and the
--- details button on the pad, which had its own idea again. That is three places to change
--- whenever the game moves a tooltip, and it is why the pad's button spent a release reading
--- a settings column while the description a player wanted was already on screen and already
--- readable. Everything comes here now.
---
--- There is exactly one place a tooltip can be read from, and it is a widget the game has
--- raised: Back on the pad (`UIPinTooltip`), which puts `PinnedTooltips_c` on ContentRoot.
--- Measured on the skills tab, it carries the whole of what a sighted player sees -
--- "Heimlichkeit, Geschicklichkeit, +0 auf Heimlichkeit-Würfe. Bleibe im Verborgenen… "
--- followed by the glossary entry on skill checks.
---
--- The `ToolTip` object a row carries is **not** a second source, and this is written down so
--- nobody tries it twice. It is there - `dataBehind` reaches records through one - and it is
--- empty: measured across a whole character-creation pass, every row reported a live ToolTip
--- object whose content walked to nothing at any budget, because the game does not build a
--- tooltip's content until it shows it. Reading it also invites the worse bug, since
--- `ManagedTooltip` is one StaticResource used fifteen times in CCLib_c.xaml: unguarded, the
--- first row answers correctly and every row after it repeats that answer, confidently and in
--- the right format, about the wrong thing. That was shipped for one afternoon and it is the
--- worst failure this layer can have.
---
--- The kind comes back with the lines because it decides who may speak: a raised tooltip is
--- news, and the tick says it unprompted.
--- `rows`, when a table is passed, is filled with the same text one line at a time, for the
--- review cursor. What is said and what is walked are not the same shape - see `tooltipLines`.
function M.accessibleTip(ws, rows)
    ws = ws or findWidgets()
    local raised = tooltipNode(ws)
    if raised ~= nil then
        local t = tooltipLines(raised, rows)
        if #t > 0 then return t, "raised" end
    end
    return nil
end

--- Everything the game has to say about the choice under the cursor, on demand.
---
--- The settings column whole, and not just the description in it. That is a deliberate
--- change of mind: reading only the prose was right for the origin and race tabs and useless
--- for the ones the screen is really made of. On Способности the column is a table - "Бонус
--- +2, Ловкость, Бонус +1, Интеллект, Очков умений распределено, Сила 8, Ловкость 17…" - and
--- on Навыки it is every skill with its modifier. None of that is prose, none of it is
--- reachable from the focused spinner, and all of it is the answer to "what am I choosing
--- between". A pinned tooltip, when there is one, is more specific still and wins outright.
function M.detailsLines()
    local ws = findWidgets()
    local tip = M.accessibleTip(ws)
    if tip ~= nil and #tip > 0 then return tip end

    local a = M.active(10)
    if a == nil then return nil end

    -- A skill row, where the answer is a sentence the screen does not contain. Without this
    -- the key fell through to the settings column and said "Geschicklichkeit, 0" - the ability
    -- the skill rolls against and the modifier, which is true and is not what "what is
    -- Heimlichkeit" means. Ahead of the column rather than instead of it: the column is still
    -- the answer to "what am I choosing between" and follows underneath.
    -- Both through `M`: `dataBehind` and `skillProse` are declared further down the file, so
    -- the local names do not exist yet where this function is compiled.
    local focused = soft(function() return focusChain(a.node) end)
    local skill = (focused ~= nil)
              and soft(function() return M.skillProse(M.dataBehind(focused)) end) or nil

    --- Whatever this screen answers with, led by the sentence if there is one.
    ---
    --- It has to wrap every return and not sit at the end, and that is a mistake worth writing
    --- down rather than quietly fixing: character creation *is* a level-up screen as far as
    --- `M.LEVELUP_SCREENS` is concerned - the same machine wearing tabs - so the branch below
    --- returned first and the sentence prepared here was never reached. The key went on saying
    --- "Dexterity, 0" while the description sat in a local variable two lines above it.
    local function led(lines)
        if skill == nil or lines == nil then return lines end
        table.insert(lines, 1, skill)
        return lines
    end

    -- On a save screen "tell me more" is about the entry under the cursor: everything the
    -- game keeps about it, and what can be done with it.
    if M.saveScreens[str(a.name)] ~= false then
        local lines = soft(function() return M.saveDetails(a.node, nil, str(a.name)) end)
        if lines ~= nil and #lines > 0 then return led(lines) end
    end
    -- On a level-up the question is about the choice under the cursor and not about the panel
    -- around it: the panel says what kind of thing is being chosen, and the row says nothing
    -- at all without being asked. First, and on its own.
    if M.LEVELUP_SCREENS ~= nil and M.LEVELUP_SCREENS[str(a.name)] then
        local lines = soft(function() return M.levelUpDetails(a.node) end)
        if lines ~= nil and #lines > 0 then return led(lines) end
    end
    -- And on the mod manager, where the row is a record and the screen around it is a filter
    -- tree nobody asked to hear.
    if M.MOD_SCREENS ~= nil and M.MOD_SCREENS[str(a.name)] then
        local lines = soft(function() return M.modDetails(a.node) end)
        if lines ~= nil and #lines > 0 then return led(lines) end
    end
    -- The same on the character panel, where the thing under the cursor is an item and the
    -- panel around it is a paperdoll: the row is the answer, not the screen.
    if M.CHARACTER_PANELS ~= nil and M.CHARACTER_PANELS[str(a.name)] then
        local lines = soft(function() return M.recordDetails(a.node) end)
        if lines ~= nil and #lines > 0 then return led(lines) end
    end

    local marks = landmarks(a.node)
    local out = {}
    if skill ~= nil then out[#out + 1] = skill end          -- led(), for the fall-through
    -- On the options screen this key is the one that answers "say that again, all of it".
    -- The paragraph is spoken with the row, and moving on cuts it off - which is the right
    -- default and no use at all to someone who wanted to hear the end of it. Taken with the
    -- setting's own name, unlike the announcement, because arriving here from four rows
    -- further down needs to say which setting is being explained.
    if marks.preview ~= nil then
        local name, said = previewParts(marks.preview)
        if name ~= nil then out[#out + 1] = name end
        if said ~= nil then out[#out + 1] = said end
    end
    if marks.sub ~= nil then
        for _, s in ipairs(visibleScan(marks.sub, 400, 20).texts) do out[#out + 1] = s end
    end
    local node = marks.panel or marks.appearance
    if node ~= nil then
        for _, s in ipairs(visibleScan(node, 600, 60).texts) do out[#out + 1] = s end
    end
    if #out == 0 then return nil end
    return out
end

--- The character sheet: what the choices made so far add up to.
function M.summaryLines()
    local a = M.active(10)
    if a == nil then return nil end
    -- The same question on a save screen - what does all this add up to - is the campaigns
    -- and how much is in each.
    if M.saveScreens[str(a.name)] ~= false then
        local lines = soft(function() return M.saveSummary(a.node, str(a.name)) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- The character panel has no `summaryPanel`: it *is* the summary, and the question this
    -- key asks there is "what am I carrying and what is on me".
    if M.CHARACTER_PANELS ~= nil and M.CHARACTER_PANELS[str(a.name)] then
        local lines = soft(function() return M.characterSummary(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end

    local marks = landmarks(a.node)
    if marks.summary == nil then return nil end
    local t = visibleScan(marks.summary, 900, 80).texts
    -- On a level-up the character sheet is only half the answer. The other half is what is
    -- still undecided - which is why the button will not let the level be taken, and the one
    -- thing this screen makes unanswerable for somebody who cannot see the red headings.
    if M.LEVELUP_SCREENS ~= nil and M.LEVELUP_SCREENS[str(a.name)] then
        local todo = soft(function() return M.levelUpTodo(a.node) end)
        if todo ~= nil then
            local out = {}
            for i = 1, #todo do out[#out + 1] = todo[i] end
            for i = 1, #t do out[#out + 1] = t[i] end
            return out
        end
    end
    if #t == 0 then return nil end
    return t
end

--- The playthrough's name, which is on a descendant named Title.
---
--- Not the Expander's own ToString: that reads "Expander: ListBox", and not the first text
--- under it either, for the same reason - a text walk from the group header reaches the
--- template's own words before it reaches the save's. The template names the element that
--- holds the caption, so ask for it by name.
local function titleUnder(node)
    local found = nil
    local function rec(o, d)
        if o == nil or found ~= nil or d > 7 then return end
        local p = props(o)
        if str(p.Name) == "Title" then
            -- The caption is the whole of ToString here, not its tail: a node rendering a
            -- name has no class prefix at all ("Лаэзель", not "TextBlock: Лаэзель"), so
            -- splitToString hands it back as the class and the label comes out nil.
            local rt = A.realType(o)
            found = A.firstText(p.Text, select(2, A.splitToString(rt)), rt)
            -- In the journal the same node is a template placeholder ("[ForceUpdate]") with
            -- the words in a Run below it, so the walk has to go one level further before
            -- deciding there is no caption here.
            if found == nil then found = A.collectText(o, 20, 4)[1] end
            if found ~= nil then return end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1) end
    end
    rec(node, 0)
    return found
end

-- Save screens: a list the game navigates itself ------------------------------------
--
-- The load screen is where "read the widget" finally runs out. Its rows are there, realised
-- and visible - `ListBoxItem > ContentControl ControlRoot > Grid GridRoot > Title` with two
-- Runs named TitleName and Location - and every one of them is **empty**: the item template
-- binds to the row's data and the binding leaves nothing in the tree to read. That is why
-- expanding a campaign went silent while the group headers, whose caption is an ordinary text
-- node, read perfectly.
--
-- The data is right there though, and it is richer than the row ever was:
--
--   ls.UIWidget LoadGame_c
--     DataContext ui::DCWidget   SelectedSave, ExistingSaves, ExistingPlaythroughs,
--                                HasSaveGames, IsSaving
--     ...
--       ItemsControl SavegamesList          logical children: one record per campaign -
--         Expander Playthrough                ProtagonistName, Saves, LatestSave, IsSelected
--           ls.LSToggleButton ExpanderButton  the caption, and the Noesis focus
--           ListBox PlaythroughSavegames    logical children: one record per save -
--                                             Title, Type, TimeString, PlayTimeString,
--                                             LevelName, Difficulty, Validity, SaveID,
--                                             HasMods, HasMissingMods, IsHonourMode
--       Control PresenterControl            the detail panel, showing SelectedSave
--       StackPanel ButtonPrompts            LoadBtn / DelBtn / DelCampaignBtn / BackBtn
--
-- Two things follow, and both are why this needs its own reader rather than another patch to
-- the focus watcher.
--
-- **The game's cursor is not the Noesis focus here.** With a group expanded and the focus
-- still sitting on its ExpanderButton, the prompts read "Загрузить игру" and "Удалить
-- сохранение" and the detail panel showed a save - the game had moved on and the focus had
-- not. So the position is taken from the list's own `SelectedIndex` and the content from the
-- widget's `SelectedSave`, and the focus is used for one thing only: telling a header from a
-- row.
--
-- **The prompts are the screen's own answer to "what can I do here".** They change with what
-- is under the cursor - on a collapsed header LoadBtn reads "Вкл/выкл сворачивание списка" -
-- and each carries the input event the game binds to it, which names the pad button. That is
-- the whole set of operations on a save, straight from the game, with nothing hardcoded.

-- Which pad button raises an event, for reading the prompts out loud. Taken from the binding
-- table (§F13): the four face buttons are what the prompt strip ever uses.
local PROMPT_BUTTON = {
    UIAccept = "A", UICancel = "B", UIMessageBoxX = "X", UIMessageBoxY = "Y",
    UIDelete = "Y", UIMessageBoxA = "A", UIMessageBoxB = "B",
}

-- Confirmation boxes ----------------------------------------------------------------
--
-- Deleting a save raises `MessageBox_c`, a widget of its own on top of the screen. Three
-- things about it decide how it has to be read, and the first two are why it was silent:
--
--   * **it holds no focus at all**, while the screen underneath keeps its own - so the focus
--     search answers with the save list behind the box, and `M.active` does too, since a
--     widget with a focus wins there outright;
--   * **nothing in it is marked** - no IsSelected, no IsFocused, no highlight property
--     anywhere; the two buttons differ only in width;
--   * **and there is nothing to mark.** Each action carries a `BoundEvent`
--     (`UIMessageBoxA`, `UIMessageBoxB`), which is to say the box is not a list that is
--     navigated but two buttons that are pressed. "A - Да, B - Нет" is the whole of it, and
--     it is exact rather than a guess about where a highlight sits.
--
--   ls.UIWidget MessageBox_c
--     Grid bgFade > StackPanel
--       Title "Удалить сохранение"
--       ItemsControl ActionsList     logical children: the actions, named by loca handle,
--         ... ls.LSButton Btn > Run "Да"    each with BoundEvent and ActionCommandParameter
--
-- The same widget carries an `ls.LSTextBox Input` and a countdown, so naming a save and the
-- timed prompts land here too.

M.MODAL_NAMES = { MessageBox_c = true, MessageBox = true }
local MODAL_NAMES = M.MODAL_NAMES

-- Panels the player opens on purpose, which hold no Noesis focus of their own.
--
-- Looting was silent and this is why. Standing at an opened rucksack the tree carries
-- `Container_c` with twelve strings in it - the weight, the capacity, eight item names - so
-- nothing was hidden and nothing needed decoding. But the widget claims no focus, and a
-- session is exactly the case where nothing else does either (§D12), so the layer never
-- decided a screen was open: `M.active` walks the stack from the top and stops at the first
-- widget with *substance*, which up there is `Overlay` or `WorldContextMenu`, and the review
-- keys stayed with the world scanner.
--
-- So these win outright while they are visible, the way a message box does - and unlike a
-- message box they are not modal, they are simply what the player is looking at.
M.PANEL_NAMES = {
    Container_c = true,          -- a chest, a crate, a body, a rucksack on the sand
    Trade_c = true,              -- the same panel's other half
    PartyInventory_c = true,
    Inventory_c = true,
    Loot_c = true,
}

--- The confirmation box on top of everything, read whole: what it asks, and what answering
--- it costs a button-press.
-- The world context menu ---------------------------------------------------------------
--
-- X on the pad, and the most useful thing in the game that the layer could not see at all: it is
-- where "Вскрыть" lives - picking a lock with thieves' tools - along with "Использовать",
-- "Осмотреть", "Разделить" and everything else an object will allow. A player found it with OCR
-- and could not read a single line of it.
--
-- It is not in the widget tree, and no depth would have found it. `WorldContextMenu.xaml` is
-- nine lines: one `ls:LSEntityObject` named `WorldContextEntity`, with the menu attached as
--
--     <ls:LSEntityObject.ContextMenu><ls:ContextMenu .../></ls:LSEntityObject.ContextMenu>
--
-- - a **property**, and a popup that renders in a layer of its own. So the widget walks as an
-- empty box while the menu is on screen, which is exactly what it did.
--
-- Through the property it reads cleanly: `IsOpen`, `HasItems`, and a `FocusElement` that says
-- which row the player is on. The rows themselves are duplicated four to sixteen times over by
-- the template - split-screen holders, text and its shadow - so they are deduplicated by value
-- in first-appearance order, which is the order they are shown in.
M.ctxOpen = nil
M.ctxItems = nil
M.ctxFocus = nil
M.ctxSettling = nil
M.ctxFocusSettling = nil
M.ctxMissed = nil

--- The popup object behind the context menu, or nil when there is none open.
function M.contextPopup(ws)
    local node = nil
    for i = 1, #ws do
        if ws[i].visible ~= false and str(ws[i].name) == "WorldContextMenu" then
            node = ws[i].node
            break
        end
    end
    if node == nil then return nil end

    local ent = nil
    local function find(o, d)
        if o == nil or d > 6 or ent ~= nil then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do
            local p = props(ch[i])
            if str(p.Name) == "WorldContextEntity" then ent = ch[i] return end
            find(ch[i], d + 1)
        end
    end
    find(node, 0)
    if ent == nil then return nil end

    local ep = props(ent)
    local menu = ep.ContextMenu
    if menu == nil then return nil end
    local mp = props(menu)
    if mp.IsOpen ~= true then return nil end
    return menu, mp
end

--- A descendant with this exact Name, breadth of the search bounded rather than the whole tree.
---
--- Bounded by node count as well as by depth since 2026-08-07. A *hit* is cheap because the
--- walk stops on it; a **miss** costs every node within the depth, and on a four-thousand-node
--- screen six misses in a row is a visible stutter. The cap is above any screen measured so
--- far, so it changes no answer - it only puts a ceiling on the wrong one.
M.NAMED_CAP = 6000

function M.namedNode(node, name, maxDepth, cap, visibleOnly)
    return (M.namedNodes(node, { name }, maxDepth, cap, visibleOnly) or {})[name]
end

--- Several of them, in one walk.
---
--- Reading a panel field by field is one walk per field, and they are the same walk. This
--- stops as soon as every name asked for has been found.
---
--- `visibleOnly` prunes the branches the game has switched off, and on this screen that is the
--- difference between a stutter and nothing at all: with a mod's card open the whole browse
--- view - the list, the button strip, the filter sidebar - is still in the tree with
--- `IsVisible` false, and it is most of the four thousand nodes. Off by default, because a
--- caller looking for something inside a panel that is currently hidden is a real and
--- deliberate thing to do.
function M.namedNodes(node, names, maxDepth, cap, visibleOnly)
    local want, left = {}, 0
    for _, n in ipairs(names) do
        if want[n] == nil then want[n] = true left = left + 1 end
    end
    local found, budget = {}, tonumber(cap) or M.NAMED_CAP
    local function rec(o, d)
        if o == nil or left <= 0 or budget <= 0 or d > (maxDepth or 8) then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do
            if left <= 0 or budget <= 0 then return end
            budget = budget - 1
            local p = props(ch[i])
            if not (visibleOnly and p.IsVisible == false) then
                local nm = str(p.Name)
                if want[nm] and found[nm] == nil then
                    found[nm] = ch[i]
                    left = left - 1
                    if left <= 0 then return end
                end
                rec(ch[i], d + 1)
            end
        end
    end
    rec(node, 0)
    return found
end

--- The strings under a node, in tree order, each one only the first time.
local function ctxStrings(o, limit)
    local out, seen, left = {}, {}, { n = limit or 2500 }
    local function rec(x, d)
        if x == nil or d > 16 or left.n <= 0 or #out >= 24 then return end
        local ch, cn = A.kids(x)
        for i = 1, cn do
            left.n = left.n - 1
            if left.n <= 0 then return end
            local p = props(ch[i])
            -- The row that names whose menu this is, not one of its actions.
            if not str(p.Name):find("PlayerName", 1, true) then
                local t = p.Text
                if type(t) == "string" and t ~= "" and A.looksLikeText(t) then
                    t = t:gsub("^%s+", ""):gsub("%s+$", "")
                    if not seen[t] then
                        seen[t] = true
                        out[#out + 1] = t
                    end
                end
                rec(ch[i], d + 1)
            end
        end
    end
    rec(o, 0)
    return out
end
M.ctxStrings = ctxStrings

function M.contextTick(ws)
    local menu, mp = M.contextPopup(ws)
    if menu == nil then
        -- Gone - or blinked. The popup is re-found from the tree on every pass, and the world
        -- cursor's header records what such widgets do: they wink for a frame while they are
        -- still up. A pass that misses the menu once must not reset this state, or the same
        -- menu is greeted all over again - "Actions, 4" in the middle of choosing one. One
        -- missed pass is a blink; two is a closed menu.
        if M.ctxOpen and not M.ctxMissed then
            M.ctxMissed = true
            return true
        end
        if M.ctxOpen then
            M.ctxOpen, M.ctxItems, M.ctxFocus = nil, nil, nil
        end
        M.ctxSettling, M.ctxFocusSettling, M.ctxMissed = nil, nil, nil
        return false
    end
    M.ctxMissed = nil

    -- Opened: how many actions there are, and nothing else.
    --
    -- This used to read the whole menu out, on the argument that three or four rows is short
    -- enough to hear whole. The argument does not survive the rule: a list read at somebody is
    -- a list they have to remember, and this one is *already* walkable - the game owns the menu
    -- and moves through it with the d-pad, and the branch below names each row as the player
    -- arrives on it. So the count is the only thing here that stepping cannot tell them.
    --
    -- The row under the cursor is not lost by this: M.ctxFocus starts nil, so the very next
    -- pass reads whatever the menu opened on, in its own utterance a tick later.
    if not M.ctxOpen then
        -- Said once the menu has stopped filling, the way the message box is (see the
        -- reader): the rows arrive over several frames, so the first sighting can count
        -- three actions in a menu that will hold five. Two passes that agree make the
        -- count the true one, and cost a beat.
        local items = ctxStrings(menu)
        local key = table.concat(items, "|")
        if key ~= M.ctxSettling then
            M.ctxSettling = key
            return true
        end
        M.ctxOpen = true
        M.ctxItems = items
        M.ctxFocus = nil
        if #items > 0 then
            say(T"Actions" .. ", " .. #items)
        else
            say(T"Actions, empty")
        end
        return true
    end

    -- And which row the player is on, as they move. `FocusElement` is the menu's own answer, so
    -- no highlight has to be guessed at from colours. Settled the same way the menu is: a row's
    -- text is built over frames too, and reading the first pass spoke a half-made row and then
    -- the finished one - two utterances for one step.
    local focus = mp.FocusElement
    if focus ~= nil then
        local here = ctxStrings(focus, 200)[1]
        if here == nil or here == M.ctxFocus then
            M.ctxFocusSettling = nil
        elseif here == M.ctxFocusSettling then
            M.ctxFocus = here
            M.ctxFocusSettling = nil
            say(here)
        else
            M.ctxFocusSettling = here
        end
    end
    return true
end

-- The examine sheet ---------------------------------------------------------------------
--
-- The game's own answer to "what is this thing": name, race, health, armour class, abilities,
-- resistances, features, statuses - a linear sheet, every row of it focusable, which the
-- player walks with the d-pad like any other screen.
--
-- So the layer does not read it: the ordinary reader already does, and it follows the game's
-- own focus down the sheet. A first attempt gave the sheet a reader of its own, which took
-- the pass whole and announced what a full-widget scan found - the button hints along the
-- bottom, the close button, the model toggle - and it read *worse* than the general path it
-- was standing in front of. That is the lesson worth keeping: a screen the game navigates
-- properly needs the reader to blend in, not to take over.
--
-- What is left here is only what the general path cannot know:
--   * the sheet's content, so PageUp and PageDown walk hp and resistances rather than the
--     hints (see M.linesOf);
--   * what a resistance row means, which is drawn as an icon and exists as words only on
--     the record behind the row.
M.EXAMINE_WIDGETS = { Examine_c = true, ExamineSurfaces_c = true }

-- The parts of the sheet that are not the sheet: the controller hint strip along the bottom
-- and the buttons in it. Named rather than guessed at by position - Larian give them names.
M.EXAMINE_CHROME = {
    ControllerHints = true, ToggleModelButton = true, MoreInfoPrompt = true,
    ToggleTooltips = true,
}

--- What a resistance row hides behind its text. The damage type is the row's only string;
--- whether the thing is resistant, immune or vulnerable - and whether that holds against
--- all of it or splits between magical and non-magical damage - is drawn as an icon, and
--- the words for it exist only in the row's record: Full, NonMagical and Magical, each
--- None, Resistant, Immune or Vulnerable (the values the game's own triggers test for).
--- A value this map has never heard is spoken raw rather than dropped.
local function resistanceWords(rec)
    local function word(v)
        if v == "Resistant" then return T"resistant" end
        if v == "Immune" then return T"immune" end
        if v == "Vulnerable" then return T"vulnerable" end
        -- A state this map has never heard is still a state, and its name said plainly is
        -- better than dropping it. A bare number is not a name in any language: measured on
        -- 15.08.2026 a chest's bludgeoning row carried `Full = 255` in all three fields - the
        -- byte the engine leaves where it has no value - and the row was spoken as «Wucht,
        -- 255, 255 to non-magical, 255 to magical». So it goes to the log rather than to the
        -- player: still found, never silently spoken away. (`DamageType = 14` arrives the same
        -- way, and matters less, because the type is drawn as text and read from the row.)
        if tonumber(v) ~= nil then
            _P("[pad] resistance state has no name: " .. tostring(v))
            return nil
        end
        return tostring(v)
    end
    local full = tostring(rec.Full or "None")
    local nm = tostring(rec.NonMagical or "None")
    local mg = tostring(rec.Magical or "None")
    -- The halves only say something where they differ from the whole. In every row measured
    -- they do not: twenty-two resistance rows across a chest and a mind flayer carried Full,
    -- NonMagical and Magical identical, so the split that exists to tell «resistant to
    -- non-magical bludgeoning» from plain resistance said the same fact three times -
    -- «Stich, resistant, resistant to non-magical, resistant to magical». Kept rather than
    -- removed, because the day a row does split is the day it carries the most.
    if full ~= "None" then
        if nm == full then nm = "None" end
        if mg == full then mg = "None" end
    end
    local parts = {}
    local function add(v, suffix)
        if v == "None" then return end
        local w = word(v)
        if w == nil then return end
        parts[#parts + 1] = (suffix ~= nil) and (w .. " " .. suffix) or w
    end
    add(full, nil)
    add(nm, T"to non-magical")
    add(mg, T"to magical")
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

--- What a row of the sheet says beyond its own words, or nil where it says enough.
---
--- Only the resistances need this, and they need it badly: the row's single string is the
--- damage type, and whether the creature resists it, is immune to it or takes more from it
--- is an icon. The record behind the row is a `VMResistance` and carries the words.
---
--- Called from the ordinary reader on the examine screens only, so it costs nothing anywhere
--- else. `M.dataBehind` through `M`: it is declared further down the file.
function M.examineExtra(focused)
    local rec = soft(function() return M.dataBehind(focused) end)
    if rec == nil or rec.DamageTypeValue == nil then return nil end
    return resistanceWords(rec)
end

--- What the sheet says about the thing itself: its name, its quality, its description.
---
--- The half of an examine sheet that no walk in this file could reach, and the reason a pod
--- read as one word and then silence. The stats - hit points, the resistance rows - are
--- ordinary focusable widgets and the reader already follows the game down them. The rest of
--- the sheet is an `ItemTooltip`, and a tooltip in this engine hangs its body *inside* an
--- `ls.LSNineSliceImage`. That class is in `A.NO_TEXT` because everywhere else in the game it
--- is a thirty-Image decorative frame, so every walk turns back at it and comes home with the
--- hint strip along the bottom. Measured on 15.08.2026: a scan of the whole screen returned
--- four strings - «Scrollen», «Mehr Details», «Tooltips (ein)», «Schließen» - on a chest and
--- on a pod alike, and `screenTitle` fell back to the first of them, which is how a player
--- pressing down on an object came to be told «Scrollen».
---
--- `tooltipLines` is the one walk here that does not turn back, because it anchors on the
--- `tooltipContent` presenters rather than descending from the root. It is what the pinned
--- tooltip already uses, and pointed at the sheet it answers the same way: «Knorpelige Truhe.
--- Robust. Der fleischartige Deckel dieses elastischen Behälters scheint zu erbeben, wenn er
--- berührt wird.»
---
--- A pod really does hold only its name, and that is an answer too - it is what a sighted
--- player gets from the same screen.
function M.examineTooltip(node, rows)
    local lines = soft(function() return M.tooltipLines(node, rows) end)
    if type(lines) ~= "table" or #lines == 0 then return nil end
    return table.concat(lines, ". ")
end

--- The sheet's own content, for the review cursor: everything the panel says, without the
--- hint strip along the bottom.
---
--- The whole widget is the wrong list and this is what the first attempt got wrong. A plain
--- scan of `Examine_c` opens with the model toggle, the tooltip toggle and the close button
--- - the three things on the sheet a player never wanted read - and buries the health, the
--- resistances and the size somewhere after them. So the walk starts at the panel and turns
--- back at the chrome.
---
--- The caps are above the reader's usual ones on purpose: the rows sit deep under templates,
--- and a walk that turns back early hands over a sheet with no resistances on it and calls
--- that the answer.
---
--- The item block leads, because it is what the player opened the sheet to find out and the
--- stats are the qualification on it. Unglued - one line per row rather than the sentence the
--- reader speaks - for the reason `tooltipLines` gives: a cursor that steps over the name, the
--- quality and the description in one go is a cursor with one position.
function M.examineLines(node)
    local panel = M.namedNode(node, "Panel", 8, 1200, true) or node
    local out, n, seen = {}, 0, {}
    soft(function() M.examineTooltip(node, out) end)
    local function rec(o, depth)
        if o == nil or depth > 40 or n >= 2400 or #out >= 80 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        local p = props(o)
        if p.IsVisible == false then return end
        if M.EXAMINE_CHROME[str(p.Name)] then return end
        n = n + 1
        local cls, label = A.splitToString(A.realType(o))
        if A.NO_TEXT[cls] then return end
        for _, s in ipairs(A.strings(p.Text, label)) do
            if A.looksLikeText(s) then
                s = s:gsub("^%s+", ""):gsub("%s+$", "")
                if out[#out] ~= s then out[#out + 1] = s end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(panel, 0)
    return out
end

-- The camp panel ---------------------------------------------------------------------
--
-- The screen a player meets when they use the bedroll, and the one that stopped a tester dead:
-- "открыл окно, понятия не имею как тут выбирать". The layer read seven button captions off it
-- and not one number, so what the panel is *for* - putting food in a pot until there is enough
-- for the night - was invisible.
--
-- Measured on the live panel. The numbers are two text nodes, «Припасы» and «40/40», and that
-- pair is the whole state: supplies selected over supplies needed. Everything else in there is
-- an icon with a record behind it (`Index`, `Object`, `SelectedAmount`), one per stack of food -
-- a hundred and eighty of them, which is why this reads the summary and not the ring.
--
-- What the numbers mean, in the game's own terms: reaching the required amount buys a **long
-- rest**, which restores all health and spell slots and lets the night's scenes play; short of
-- it the game offers a **partial rest** instead, which does less and still spends the day.
--
-- Said on change rather than on a key, because the number is what the player is changing.
M.campKey = nil

function M.campTick(ws)
    local node = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        local n = str(w.name)
        if w.visible ~= false and (n == "MakeCamp" or n == "MakeCamp_c") then node = w.node break end
    end
    if node == nil then
        M.campKey = nil
        return false
    end

    -- Collected without pruning on class, for the reason the message box needed the same: the
    -- numbers hang inside decorative frames, and a walk that turns back at a frame never sees
    -- them.
    local texts, seen, budget = {}, {}, { n = 1200 }
    local function rec(o, depth)
        if o == nil or depth > 16 or budget.n <= 0 then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do
            budget.n = budget.n - 1
            if budget.n <= 0 then return end
            local p = props(ch[i])
            if p.IsVisible ~= false then
                local cls, label = A.splitToString(A.realType(ch[i]))
                if not A.NO_TEXT[cls] then
                    for _, s in ipairs(A.strings(p.Text, label)) do
                        if A.looksLikeText(s) then
                            s = s:gsub("^%s+", ""):gsub("%s+$", "")
                            if not seen[s] then
                                seen[s] = true
                                texts[#texts + 1] = s
                            end
                        end
                    end
                end
                rec(ch[i], depth + 1)
            end
        end
    end
    rec(node, 0)

    local have, need, rest, others = nil, nil, nil, {}
    for _, s in ipairs(texts) do
        local a, b = s:match("^(%d+)%s*/%s*(%d+)$")
        if a ~= nil then
            have, need = tonumber(a), tonumber(b)
        -- The game's own two strings, recognised through their localisation handles so that
        -- the panel reads the same way in every language it is written in.
        elseif Lang ~= nil and Lang.gset("supplies")[s] then   -- the label of the pair above
        elseif Lang ~= nil and s:lower():find(Lang.g("longRest") or "\0", 1, true) then
            rest = s                                     -- what this much food buys
        else others[#others + 1] = s end
    end
    if have == nil and rest == nil then return false end

    local key = tostring(have) .. "/" .. tostring(need) .. "|" .. tostring(rest)
    if key == M.campKey then return true end
    local first = (M.campKey == nil)
    M.campKey = key

    local parts = {}
    if first then parts[#parts + 1] = T"Camp" end
    if have ~= nil then
        parts[#parts + 1] = T"supplies " .. have .. T" of " .. need
        -- The one thing the panel never says out loud and the player has to know: enough food
        -- is the difference between a night that heals everything and a nap.
        if first then
            parts[#parts + 1] = (need ~= nil and have >= need)
                and T"enough for a long rest" or T"not enough for a long rest"
        end
    end
    if rest ~= nil then parts[#parts + 1] = rest end
    if first then
        for i = 1, #others do parts[#parts + 1] = others[i] end
    end
    say(table.concat(parts, ". "))
    return true
end

function M.messageBox(ws)
    ws = ws or findWidgets()
    local node = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and MODAL_NAMES[str(w.name)] then node = w.node break end
    end
    if node == nil then return nil end

    -- Fifteen, not twelve.
    --
    -- Measured on the box the game raises before a long rest: its buttons sit at depth 4 and its
    -- **message sits at fifteen** -
    --
    --     MessageBox_c/bgFade/2/MessageBoxNineSlice/ContentParent/ContentHolder/1/
    --       MessageBoxNineSliceContent/MessageBoxControl/1/MessageScroller/1/1/2/Message/1
    --
    -- so a walk that stopped at twelve found every button and never the question. Which is
    -- exactly what a player met at camp: "A — Да, B — Нет" and no idea what was being asked.
    -- Eighteen leaves room for one more wrapper without inviting the whole screen in.
    local MAX_DEPTH = 18
    local MAX_PARTS = 24

    local title, body, list = nil, {}, nil
    local function rec(o, depth)
        if o == nil or depth > MAX_DEPTH or #body > MAX_PARTS then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local nm = str(p.Name)
        if nm == "ActionsList" then list = o return end
        -- The seconds left on a timed box. A bare "-1" read out in the middle of a question is
        -- worse than nothing, and when it is a real countdown it changes every frame.
        if nm == "CountdownTimer" then return end
        -- A class whose own ToString is noise is skipped, but **not its children**.
        --
        -- Everywhere else in the layer NO_TEXT prunes the whole subtree, and everywhere else
        -- that is right: an Image has no text under it worth the walk. Here it was the single
        -- reason this box has never once been read. The frame around the message is
        -- `MessageBoxNineSlice`, an `ls.LSNineSliceImage`, and the message hangs **inside** it -
        -- so the walk turned back three steps in, found the buttons on the other branch, and
        -- announced a question no one had heard as "A - Да, B - Нет".
        local cls, label = A.splitToString(A.realType(o))
        local quiet = A.NO_TEXT[cls]
        for _, s in ipairs(quiet and {} or A.strings(p.Text, label)) do
            if A.looksLikeText(s) then
                s = loca(s:gsub("^%s+", ""):gsub("%s+$", ""))
                if nm == "Title" and title == nil then title = s
                elseif title ~= s and body[#body] ~= s then body[#body + 1] = s end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)

    local actions = {}
    if list ~= nil then
        local ch, cn = A.kids(list)
        for i = 1, cn do
            local p = props(ch[i])
            if p.BoundEvent ~= nil then
                -- The action's own name is the localisation handle of its caption, which is
                -- steadier than the button template built around it.
                local caption = loca(str(p.Name))
                if type(caption) ~= "string" or caption:find("^h%x") then
                    caption = A.collectText(ch[i], 20, 6)[1]
                end
                local button = PROMPT_BUTTON[str(p.BoundEvent)]
                if caption ~= nil then
                    actions[#actions + 1] = button and (button .. " — " .. caption) or caption
                end
            end
        end
        if #actions == 0 then
            for _, s in ipairs(A.collectText(list, 60, 8)) do actions[#actions + 1] = s end
        end
    end

    -- One sentence, not eight: the walk above collects a prompt in pieces wherever Larian's
    -- inline markup interrupts it, and `glue` puts it back.
    local text = glue(body)

    local lines = {}
    if title ~= nil then lines[#lines + 1] = title end
    if text ~= nil then lines[#lines + 1] = text end
    if #actions > 0 then lines[#lines + 1] = table.concat(actions, ", ") end
    if #lines == 0 then return nil end
    return { node = node, lines = lines, key = table.concat(lines, "|") }
end

local SAVE_KIND = { Autosave = T"Autosave", QuickSave = T"Quicksave" }

--- "31/7/2026 02:19" as a date a voice can read.
---
--- Left alone if it does not parse, and left alone in every language that has no month names
--- in a11y-lang - which is all of them but Russian, on purpose. The order of the numbers in
--- that string is the game's, and the only copy it has ever been read from writes the day
--- first; reading "3/7" as the third of July when the copy that wrote it meant the seventh of
--- March would be a confident lie, and the raw string is not bad to listen to.
local function saveWhen(s)
    if type(s) ~= "string" then return nil end
    local months = Lang ~= nil and Lang.months() or nil
    if months == nil then return s end
    local d, m, y, hh, mm = s:match("^(%d+)/(%d+)/(%d+)%s+(%d+):(%d+)")
    if d == nil then return s end
    local month = months[tonumber(m)]
    if month == nil then return s end
    return tonumber(d) .. " " .. month .. " " .. y .. ", " .. hh .. ":" .. mm
end
M.saveWhen = saveWhen

--- "1ч 39м" spelled out - the game's own form is read as two letters.
---
--- The letters between the numbers are the game's, and they are different in every language,
--- so nothing here looks at them: two numbers in order are hours and minutes.
local function savePlaytime(s)
    if type(s) ~= "string" then return nil end
    local h, m = s:match("^(%d+)%D+(%d+)")
    if h == nil then return s end
    h, m = tonumber(h), tonumber(m)
    local parts = {}
    if h > 0 then parts[#parts + 1] = M.plural(h, "hour") end
    if m > 0 or h == 0 then parts[#parts + 1] = M.plural(m, "minute") end
    return table.concat(parts, " ")
end

--- What a save is called. Autosaves and quicksaves are numbered slots with machine names
--- ("AutoSave_4"), and only a manual save carries something the player chose.
local function saveName(rec)
    local title = tostring(rec.Title or "")
    local word = SAVE_KIND[tostring(rec.Type)]
    if word == nil then
        if title == "" then return T"Save" end
        return title
    end
    local n = title:match("_(%d+)$")
    if n == nil then return word end
    return word .. " " .. n
end

--- The things that decide whether a save can be loaded at all, and the one that says it must
--- not be lost. Said with the entry rather than kept for the details, because a player
--- stepping through a list is choosing, and these are what the choice turns on.
local function saveFlags(rec)
    local out = {}
    if rec.IsHonourMode == true then out[#out + 1] = T"honour mode" end
    if rec.HasMissingMods == true then out[#out + 1] = T"mods missing" end
    if rec.Validity ~= nil and tostring(rec.Validity) ~= "Valid" then
        out[#out + 1] = T"cannot be loaded"
    end
    return out
end

--- The record behind a list item, or nil if this child is not one.
---
--- The logical children of these lists are the data items themselves, with the item presenter
--- among them - so the presence of SaveID is what separates a save from the machinery.
local function saveRecord(o)
    local p = soft(function() return o:GetAllProperties() end)
    if type(p) ~= "table" or p.SaveID == nil then return nil end
    return p
end

--- One entry, said the way a list is stepped through: what it is, where and when, and where
--- in the list it sits.
local function saveLine(rec, index, count)
    local parts = { saveName(rec) }
    local where = loca(rec.LevelName)
    if type(where) == "string" and where ~= "" and not where:find("^h%x") then
        parts[#parts + 1] = where
    end
    local when = saveWhen(rec.TimeString)
    if when ~= nil then parts[#parts + 1] = when end
    for _, f in ipairs(saveFlags(rec)) do parts[#parts + 1] = f end
    if index ~= nil and count ~= nil and count > 1 then
        parts[#parts + 1] = index .. T" of " .. count
    end
    return table.concat(parts, ", ")
end
M.saveLine = saveLine

--- One campaign: whose it is, how much is in it, and whether it is open.
---
--- `short` is for the list of them all, where the word "кампания" before every name and the
--- position of a line being read in order are both noise.
local function groupLine(g, index, count, short)
    local parts = { g.name or T"Playthrough" }
    if not short then parts[#parts + 1] = T"campaign" end
    if g.count ~= nil and g.count > 0 then
        parts[#parts + 1] = M.plural(g.count, "save")
    end
    parts[#parts + 1] = g.expanded and T"expanded" or T"collapsed"
    if not short and index ~= nil and count ~= nil and count > 1 then
        parts[#parts + 1] = index .. T" of " .. count
    end
    return table.concat(parts, ", ")
end
M.groupLine = groupLine

--- Is this widget a save screen? Answered from the model, so it holds for the load screen,
--- the in-game save screen and whatever else is built on the same context.
---
--- Remembered per screen name: the answer cannot change under one name, and the reader asks
--- on every pass.
M.saveScreens = {}

local function saveContext(widget, name)
    if name ~= nil and M.saveScreens[name] == false then return nil end
    local dc = props(widget).DataContext
    if type(dc) ~= "userdata" then
        if name ~= nil then M.saveScreens[name] = false end
        return nil
    end
    local dp = soft(function() return dc:GetAllProperties() end)
    if type(dp) ~= "table" or dp.ExistingSaves == nil then
        if name ~= nil then M.saveScreens[name] = false end
        return nil
    end
    if name ~= nil then M.saveScreens[name] = true end
    return dc, dp
end
M.saveContext = saveContext

--- The campaign groups, without descending into the rows.
---
--- The economy matters: an expanded campaign of 36 saves is 500-odd nodes of realised template
--- and none of it says anything. The walk therefore stops at three names - the expander
--- itself, its header button and its list - and reads the rest as data (the count comes from
--- the campaign's own `Saves` collection, which unlike most proxied userdata answers to `#`).
local function saveGroups(widget, wantSaves)
    local groups, n = {}, 0

    local function inGroup(o, g, depth)
        if o == nil or depth > 6 then return end
        local p = props(o)
        local nm = str(p.Name)
        if nm == "ExpanderButton" then
            if p.IsFocused == true or p.IsKeyboardFocused == true then g.focused = true end
            return
        end
        if nm == "PlaythroughSavegames" then
            local idx = tonumber(p.SelectedIndex)
            if idx ~= nil and idx >= 0 then g.index = idx + 1 end
            local ch, cn = A.kids(o)
            local saves = wantSaves and {} or nil
            local count = 0
            for i = 1, cn do
                local rec = saveRecord(ch[i])
                if rec ~= nil then
                    count = count + 1
                    if saves ~= nil then saves[count] = rec end
                end
            end
            if count > 0 then g.count, g.saves = count, saves end
            return                      -- never descend into the rows: they say nothing
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do inGroup(ch[i], g, depth + 1) end
    end

    local function rec(o, depth)
        if o == nil or depth > 20 or n > 500 then return end
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        if p.IsExpanded ~= nil then
            local g = { expanded = p.IsExpanded == true }
            local dc = p.DataContext
            if type(dc) == "userdata" then
                local dp = soft(function() return dc:GetAllProperties() end)
                if type(dp) == "table" then
                    if type(dp.ProtagonistName) == "string" and dp.ProtagonistName ~= "" then
                        g.name = dp.ProtagonistName
                    end
                    if dp.Saves ~= nil then
                        local coll = soft(function() return dc:GetProperty("Saves") end)
                        local len = tonumber(soft(function() return #coll end))
                        if len ~= nil and len > 0 then g.count = len end
                    end
                end
            end
            -- The campaign's name is on a descendant named Title when the model does not
            -- give it up - the same place the group headers were read from before.
            if g.name == nil then g.name = titleUnder(o) end
            inGroup(o, g, 0)
            groups[#groups + 1] = g
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end

    rec(widget, 0)
    M.saveWalk = n
    return groups
end
M.saveGroups = saveGroups

--- Where the game's cursor is on a save screen, and what it is on.
---
--- `focused` decides only one thing: whether the cursor is on a campaign header or inside its
--- list. Everything else comes from the model, because the focus here lags a step behind the
--- game's own navigation.
function M.saveState(widget, focused, wantSaves, name)
    local dc, dp = saveContext(widget, name)
    if dc == nil then return nil end

    local st = { saving = dp.IsSaving == true, hasSaves = dp.HasSaveGames == true }
    if dp.SelectedSave ~= nil then
        local live = soft(function() return dc:GetProperty("SelectedSave") end)
        if live ~= nil then st.rec = saveRecord(live) end
    end

    st.groups = saveGroups(widget, wantSaves)
    for i, g in ipairs(st.groups) do
        if g.focused then st.group, st.groupIndex = g, i end
    end
    -- With no focus anywhere - the state the screen is in for a moment after it opens - the
    -- campaign the game has selected is the one holding the save it is showing.
    if st.group == nil and st.rec ~= nil then
        for i, g in ipairs(st.groups) do
            if g.index ~= nil then st.group, st.groupIndex = g, i end
        end
    end

    local g = st.group
    st.index = g and g.index
    st.count = g and g.count
    -- On a header the game offers to fold the list; on a row it offers to load it. The
    -- expander state is the honest signal, and the list's own selection confirms it: a
    -- collapsed campaign selects nothing at all (SelectedIndex is -1).
    st.onRow = (g ~= nil and g.expanded and g.index ~= nil)
    if focused ~= nil and str(props(focused).Name) ~= "ExpanderButton" then
        st.onRow = st.onRow or (st.rec ~= nil)
    end
    return st
end

--- What can be done with what is under the cursor, in the game's own words.
---
--- Read rather than hardcoded: the captions change with the cursor, and the button that
--- raises each one is named by its BoundEvent.
function M.savePrompts(widget)
    -- Found by name and read from there, rather than by walking the screen for buttons: the
    -- save list sits before the strip in the tree, and an expanded campaign is enough nodes
    -- to exhaust any sane budget before the prompts are reached - the same trap the
    -- nine-slice frame set on character creation.
    local strip = nil
    local function find(o, depth)
        if o == nil or strip ~= nil or depth > 8 then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local nm = str(p.Name)
        if nm == "ButtonPrompts" then strip = o return end
        if nm == "SavegamesListHolder" or nm == "PlaythroughSavegames" then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do find(ch[i], depth + 1) end
    end
    find(widget, 0)
    if strip == nil then return {} end

    local out, seen = {}, {}
    local ch, cn = A.kids(strip)
    for i = 1, cn do
        local p = props(ch[i])
        if p.IsVisible ~= false and p.IsEnabled ~= false then
            local text = A.collectText(ch[i], 40, 6)[1]
            if text ~= nil and A.looksLikeText(text) and not seen[text] then
                seen[text] = true
                local button = PROMPT_BUTTON[str(p.BoundEvent)]
                out[#out + 1] = button and (button .. " — " .. text) or text
            end
        end
    end
    return out
end

--- Everything the game knows about the save under the cursor, on demand.
function M.saveDetails(widget, st, name)
    st = st or M.saveState(widget, nil, false, name)
    if st == nil then return nil end
    local out = {}
    if st.rec ~= nil then
        local rec = st.rec
        out[#out + 1] = saveName(rec)
        if st.group ~= nil and st.group.name ~= nil then
            out[#out + 1] = T"Campaign " .. st.group.name
        end
        local where = loca(rec.LevelName)
        if type(where) == "string" and not where:find("^h%x") then out[#out + 1] = where end
        local when = saveWhen(rec.TimeString)
        if when ~= nil then out[#out + 1] = when end
        local played = savePlaytime(rec.PlayTimeString)
        if played ~= nil then out[#out + 1] = T"Play time " .. played end
        local diff = loca(rec.Difficulty)
        if type(diff) == "string" and diff ~= "" and not diff:find("^h%x") then
            out[#out + 1] = T"Difficulty " .. diff
        end
        if type(rec.Description) == "string" and rec.Description ~= "" then
            out[#out + 1] = rec.Description
        end
        if rec.HasMods == true or rec.HasUnofficialMods == true then
            out[#out + 1] = T"with mods"
        end
        for _, f in ipairs(saveFlags(rec)) do out[#out + 1] = f end
        if type(rec.Version) == "string" and rec.Version ~= "" then
            out[#out + 1] = T"Version " .. rec.Version
        end
        if st.index ~= nil and st.count ~= nil then
            out[#out + 1] = st.index .. T" of " .. st.count
        end
    end
    local prompts = M.savePrompts(widget)
    if #prompts > 0 then out[#out + 1] = T"Actions: " .. table.concat(prompts, ", ") end
    if #out == 0 then return nil end
    return out
end

--- The screen at a glance: every campaign, how much is in it, and when it was last played.
function M.saveSummary(widget, name)
    local st = M.saveState(widget, nil, false, name)
    if st == nil or #st.groups == 0 then return nil end
    local out = { M.plural(#st.groups, "campaign") }
    for i, g in ipairs(st.groups) do
        out[#out + 1] = groupLine(g, i, #st.groups, true)
    end
    return out
end

--- The whole screen as lines, for the review cursor - which is the only way to survey a save
--- list without moving the game's cursor through it one entry at a time.
function M.saveScreenLines(widget, name)
    local st = M.saveState(widget, nil, true, name)
    if st == nil or #st.groups == 0 then return nil end
    local out = {}
    for i, g in ipairs(st.groups) do
        out[#out + 1] = groupLine(g, i, #st.groups)
        if g.expanded and g.saves ~= nil then
            for j, rec in ipairs(g.saves) do
                out[#out + 1] = saveLine(rec, j, #g.saves)
            end
        end
    end
    return out
end

--- The lines of a screen for the review cursor: the save list where there is one, and the
--- widget's own text everywhere else.
---
--- On a save screen the widget's text is the title, the detail panel and the prompts - the
--- list itself is not in it, because the rows carry no text. Reviewing the screen and never
--- reaching the saves is the same silence as before, one step removed.
function M.linesOf(a)
    if a == nil then return {} end
    if a.node ~= nil and M.saveScreens[str(a.name)] ~= false then
        local lines = soft(function() return M.saveScreenLines(a.node, str(a.name)) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- Levelling up is the other screen whose content is not its text: what is being chosen
    -- between is a list of models with a generated icon each, and reading only the strings
    -- gives the headings and the character sheet and not one of the choices.
    if a.node ~= nil and M.LEVELUP_SCREENS ~= nil and M.LEVELUP_SCREENS[str(a.name)] then
        local lines = soft(function() return M.levelUpLines(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- The examine sheet, where the ordinary capture is not empty but is in the wrong order:
    -- it opens with the hint strip and the close button and reaches the health somewhere
    -- after them. See M.examineLines.
    if a.node ~= nil and M.EXAMINE_WIDGETS[str(a.name)] then
        local lines = soft(function() return M.examineLines(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- And the character panel, for the same reason again: its grid of items is 1422 records
    -- and not one string, so the ordinary capture gives the sheet's labels and no inventory.
    if a.node ~= nil and M.CHARACTER_PANELS ~= nil and M.CHARACTER_PANELS[str(a.name)] then
        local lines = soft(function() return M.panelLines(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- The mod manager, where the strings are worse than absent: every mod is four unlabelled
    -- runs and the hundred and twenty filter categories come with them, so the flat capture is
    -- longer than the list and answers less.
    if a.node ~= nil and M.MOD_SCREENS ~= nil and M.MOD_SCREENS[str(a.name)] then
        local lines = soft(function() return M.modLines(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    -- A book is the extreme of the same thing: its tree holds no strings whatsoever, and all
    -- of it is one property on the record. So a refresh of the review cursor - Home, or a
    -- screen change - rebuilds the text rather than emptying it.
    if a.node ~= nil and M.BOOK_WIDGETS ~= nil and M.BOOK_WIDGETS[str(a.name)] then
        local lines = soft(function() return M.bookLines(a.node) end)
        if lines ~= nil and #lines > 0 then return lines end
    end
    return a.texts or {}
end

--- Is the game writing a save right now?
---
--- Quicksaving and autosaving are the two save operations with no screen at all: the game
--- puts a small panel on the always-on-top overlay and takes it away again, and a player who
--- cannot see it has no way of knowing whether F5 landed. `AlwaysOnTopOverlay > SavingPanel`
--- is that panel, and it is four nodes deep, so this is affordable on every pass.
local function savingNow(ws)
    for i = 1, #ws do
        local w = ws[i]
        if w.visible ~= false and str(w.name) == "AlwaysOnTopOverlay" then
            local found = nil
            local function rec(o, d)
                if o == nil or found ~= nil or d > 4 then return end
                local p = props(o)
                if str(p.Name) == "SavingPanel" then found = (p.IsVisible ~= false) return end
                local ch, cn = A.kids(o)
                for k = 1, cn do rec(ch[k], d + 1) end
            end
            rec(w.node, 0)
            return found
        end
    end
    return nil
end
M.savingNow = savingNow

-- The dice roll, and the tutorial hint --------------------------------------------------
--
-- Two panels that are up for seconds and were both going to be scraped out of the visual
-- tree. Neither needs to be. Mapped 2026-08-04 by recording a live session.

--- The record behind a widget: the model the template is bound to.
---
--- Not a property of the node. It arrives as a *child* that is not an element - it has no
--- size and no visibility, only a domain - which is why a walk that only follows elements
--- never sees it and every reader so far has gone through the tree instead.
local function dataOf(node)
    local ch, cn = A.kids(node)
    for i = 1, cn do
        local p = soft(function() return ch[i]:GetAllProperties() end)
        if type(p) == "table" and p.ActualWidth == nil and p.IsVisible == nil then
            return p
        end
    end
    return nil
end
M.dataOf = dataOf

--- Larian's inline markup, taken out of a sentence meant to be heard.
---
--- `<LSTag Tooltip="AbilityCheck">проверку</LSTag>` has to keep the word and lose the tag;
--- `<br>` is a paragraph break and becomes a full stop, because a screen reader run at speed
--- will otherwise weld the last word of one sentence to the first of the next.
local function unmarkup(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("<[Bb][Rr]%s*/?>", ". ")
    s = s:gsub("<[^<>]->", "")
    s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    -- An ellipsis is one mark and not two full stops, and it has to become one *before* the
    -- doubled-stop cleanup below or that rule eats it: a letter that reads «наша любовь еще
    -- совсем юна… станешь ли ты укорять меня» came out as «юна.. станешь».
    s = s:gsub("%.%.%.", "…")
    s = s:gsub("%.%s*%.", ".")
    if s == "" then return nil end
    return s
end
M.unmarkup = unmarkup

--- A dice roll, read from the model rather than from the dice.
---
--- Everything worth saying is on the widget's record: what is being attempted, the skill, the
--- ability, the number to beat, the bonus, the number rolled, and `Success` as a plain
--- boolean. Three of the fields are loca handles. None of it depends on the animation, and
--- two of the fields the tree does carry - the skill and the ability - are marked *invisible*
--- there, so the ordinary scan would have dropped exactly the two a player wants first.
---
--- The outcome is deliberately not said as soon as it is known. `FinalResult` and `Success`
--- are set while `RollState` is still `StartRoll` - measured at six seconds before the panel
--- showed "НЕУДАЧА!" - and during that window `HasBoostsToAdd` is true and the player can
--- still spend inspiration. Announcing then would call the roll while the move is still
--- theirs to make. `ResultReady` is the line.
---
--- Do not read the outcome off `ResultTxt` against `ResultTxtFail`: in the final state both
--- are visible. That was tried and it is ambiguous.
M.rollKey = nil

function M.rollTick(ws)
    local node = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and str(w.name) == "ActiveRoll" then node = w.node break end
    end
    if node == nil then
        M.rollKey = nil
        return false
    end
    local d = dataOf(node)
    if d == nil then return false end

    local state = str(d.RollState)
    local ready = (state == "ResultReady" or state == "Finished")

    -- The bonus section, which is the half of this panel the player can still change.
    --
    -- Measured on a lockpicking roll: the panel carries «Суммарный бонус», the modifiers that
    -- make it up («Ловкость», «Воровские инструменты»), whatever is on offer («+1d4») and a line
    -- that says whether anything is left to add - «Все доступные усиления применены.» None of it
    -- is in the record the numbers come from, and none of it was ever read, so the player moved
    -- the d-pad left and right and heard nothing move.
    --
    -- Said by difference rather than by understanding the carousel: whatever the player changes
    -- changes these strings, so re-saying them when they change is feedback that cannot be wrong
    -- about which slot the cursor is in.
    if not ready then
        -- Straight to the section rather than over the whole panel. The bonus rows sit under
        -- `BonusModifiers`, several hundred nodes deep into a widget with three hundred records
        -- in it, and a budget small enough to run every pass stopped before reaching them - the
        -- first build heard "Ловкость рук, Воровские инструменты" and never the numbers.
        local strs = ctxStrings(M.namedNode(node, "BonusModifiers", 6) or node, 2500)
        local keep = {}
        for _, s in ipairs(strs) do
            -- The bare number of the difficulty class and its two-word label are already said as
            -- "нужно N" from the record, and "[ForceUpdate]" is a template placeholder.
            -- Kept: sentences, and anything that is a modifier - "+1", "+1d4", "x1". Dropped:
            -- the bare difficulty number, its two-word capital label, and the placeholder. The
            -- first filter here asked for a lowercase letter and threw away every number the
            -- player was there to hear.
            if s ~= "[ForceUpdate]" and not (Lang ~= nil and Lang.gset("rollDice")[s])
               and not s:find("^%-?%d+$")
               and (hasLower(s) or s:find("^[%+%-xх]") ) then
                keep[#keep + 1] = s
            end
        end
        local line = table.concat(keep, ", ")
        if line ~= "" and line ~= M.rollBonusSaid then
            local first = (M.rollBonusSaid == nil)
            M.rollBonusSaid = line
            -- On the first pass it rides with the setup below rather than ahead of it; after
            -- that it is the answer to a button the player just pressed, so it goes on its own.
            if not first then
                _P("[pad] roll bonus: " .. line)
                say(line)
                return true
            end
        end
    else
        M.rollBonusSaid = nil
    end
    local key = state .. "|" .. str(d.TargetNumber) .. "|" .. str(d.FinalResult) ..
                "|" .. str(d.Success) .. "|" .. str(d.SelectedDialogueLine)
    if key == M.rollKey then return true end
    M.rollKey = key

    local parts = {}
    if not ready then
        -- The setup, said once, while the roll is still the player's to shape.
        local line = unmarkup(str(d.SelectedDialogueLine))
        if line ~= nil and line ~= "nil" then parts[#parts + 1] = line end
        local skill = loca(str(d.SkillOrAbility))
        local check = loca(str(d.AbilityCheckText))
        if skill ~= nil and skill ~= "nil" then parts[#parts + 1] = skill end
        if check ~= nil and check ~= "nil" and check ~= skill then parts[#parts + 1] = check end
        local target = tonumber(d.TargetNumber)
        if target ~= nil then parts[#parts + 1] = T"need " .. target end
        local bonus = tonumber(d.MaxBonusValue)
        if bonus ~= nil and bonus > 0 then
            parts[#parts + 1] = T"can add up to " .. bonus
        end
        parts[#parts + 1] = T"roll - button Y"
        -- What the bonus section says, on the pass that first reads the panel. After this it
        -- speaks on its own, whenever the player changes it.
        if M.rollBonusSaid ~= nil then parts[#parts + 1] = M.rollBonusSaid end
    else
        -- The result. The game writes the whole sentence itself, and it is better than one
        -- assembled here because it names the skill in the right case.
        local said = loca(str(d.SkillOrAbilityResultText))
        local rolled = tonumber(d.RolledNumber1)
        local total = tonumber(d.FinalResult)
        local target = tonumber(d.TargetNumber)
        if rolled ~= nil then
            local line = T"rolled " .. rolled
            if total ~= nil and total ~= rolled then line = line .. T", total " .. total end
            if target ~= nil then line = line .. T" against " .. target end
            parts[#parts + 1] = line
        end
        parts[#parts + 1] = (d.Success == true) and T"success" or T"failure"
        if said ~= nil and said ~= "nil" and said ~= "" then parts[#parts + 1] = said end
    end

    if #parts == 0 then return true end
    local text = table.concat(parts, ", ")
    _P("[pad] roll: " .. text)
    say(text)
    return true
end

--- A tutorial hint.
---
--- Two things make this panel unreadable by the ordinary scan, and both had to be met before
--- a word of it came out:
---
---   * **It arrives empty and fills a beat later.** `IsInitialized` goes false → true and the
---     title and body are empty nodes until it does, so reading on the frame the widget
---     appears reads nothing at all.
---   * **Its whole content sits inside an `ls.LSNineSliceImage`**, which `visibleScan` prunes
---     outright as a decorative frame - correctly, everywhere else, since one is thirty Image
---     nodes. Here the frame is the panel, and the scan reports five nodes and no text.
---
--- So the walk here is its own: it does not prune the frame, and it does not descend into a
--- node that has text of its own, because the body arrives both whole on a TextBlock and cut
--- into Runs with LineBreaks between them (the same shape as the options screen's preview).
M.tutorialKey = nil

local TUT_SKIP = { Image = true, Rectangle = true, ColumnDefinition = true,
                   RowDefinition = true, Path = true, Ellipse = true }

local function tutorialText(node)
    local out, n, seen = {}, 0, {}
    local function rec(o, depth)
        if o == nil or #out >= 6 or n >= 300 or depth > 16 then return end
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        n = n + 1
        local p = props(o)
        if p.IsVisible == false then return end
        local cls, label = A.splitToString(A.realType(o))
        if TUT_SKIP[cls] then return end
        local said = false
        for _, s in ipairs(A.strings(p.Text, label)) do
            if A.looksLikeText(s) then
                said = true
                local t = unmarkup(loca(s))
                if t ~= nil and out[#out] ~= t then out[#out + 1] = t end
            end
        end
        if said then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    return out
end
M.tutorialText = tutorialText

function M.tutorialTick(ws)
    local node = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and str(w.name) == "ModalTutorial_c" then node = w.node break end
    end
    if node == nil then
        M.tutorialKey = nil
        return false
    end
    -- Nothing to read yet. Answered from the model rather than from an empty tree, so the
    -- difference between "not filled" and "nothing there" is never guessed at.
    local d = dataOf(node)
    if d ~= nil and d.IsInitialized == false then return true end

    local parts = tutorialText(node)
    if #parts == 0 then return true end

    -- The last part is the dismiss button ("Готово") and it is not the hint; it is said as an
    -- instruction instead, with the button that works, because on the pad this modal takes
    -- the controls until it is answered.
    local key = table.concat(parts, "|")
    if key == M.tutorialKey then return true end
    M.tutorialKey = key

    local body = {}
    for i = 1, #parts do
        -- The category ("General Tutorial") is the same on every hint of this kind, and the
        -- last part is the dismiss button; both are recognised through their handles.
        if not (Lang ~= nil and Lang.gset("tutorialNoise")[parts[i]]) then
            body[#body + 1] = parts[i]
        end
    end
    local text = T"Tutorial. " .. table.concat(body, ". ") .. T". Close - button A"
    _P("[pad] tutorial: " .. text)
    say(text)
    return true
end

--- Is this the list itself under the focus, rather than something standing over it?
---
--- The three shapes the list ever focuses: the campaign header, the row container of a save
--- and the row itself. Anything else on a save screen - a confirmation box, the name field of
--- the save dialog - is not the list, and belongs to the ordinary reader.
local SAVE_LIST_NAMES = { ExpanderButton = true, ControlRoot = true,
                          PlaythroughSavegames = true, SavegamesList = true }

function M.inSaveList(node)
    if node == nil then return false end
    local p = props(node)
    if SAVE_LIST_NAMES[str(p.Name)] then return true end
    local cls = select(1, A.splitToString(A.realType(node)))
    return cls:find("ListBoxItem", 1, true) ~= nil
end

--- Say where the cursor is, when it has moved.
---
--- Two states and one key, because a header and a row are different places and the same
--- campaign is both. Arriving in a list says the campaign as well as the entry: that is the
--- one moment the player needs both, and afterwards the campaign would be noise on every step.
M.saveKey = nil
M.saveGroupKey = nil

function M.saveTick(widget, focused, name)
    local st = M.saveState(widget, focused, false, name)
    if st == nil then return false end

    local g = st.group
    local gkey = tostring(g and g.name) .. "|" .. tostring(g and g.expanded) .. "|" ..
                 tostring(st.groupIndex)
    local place = (st.onRow and st.rec ~= nil) and "s" or "g"
    local key = place .. "|" .. gkey
    if place == "s" then
        key = key .. "|" .. tostring(st.index) .. "|" .. tostring(st.rec.Title) ..
              "|" .. tostring(st.rec.TimeString)
    end
    if key == M.saveKey then return false end

    local movedGroup = (gkey ~= M.saveGroupKey)
    M.saveKey, M.saveGroupKey = key, gkey
    if g == nil then return false end

    -- Arriving in a campaign names it; stepping inside one does not, or the campaign would
    -- be said before every single entry and bury the one thing that changed.
    if place == "g" or movedGroup then
        pend(groupLine(g, st.groupIndex, #st.groups))
    end
    if place == "s" then
        pend(saveLine(st.rec, st.index, st.count))
    end
    return true
end

-- The journal: what the story wants, in words ---------------------------------------
--
-- On the crash-site beach the layer answered "задача не видна", and it was telling the truth:
-- the objective is read out of the Minimap's *text*, the game writes nothing there, the map
-- holds exactly one marker (the player) and the waypoint list is empty. Nothing in the client
-- ECS helps either - the played character carries 142 components and not one is a journal,
-- `MapMarkerStyle` holds no entities at all.
--
-- The journal itself does have it, as data:
--
--   ls.UIWidget JournalQuests_c
--     ls.LSToggleButton ExpanderButton   Title "Основное задание"     ← a category
--       ls.LSToggleButton ExpanderButton Title "Найти лекарство"      ← a quest
--         DATA  IsSelected, IsExpanded, QuestIsInProgress, HasPlayerSeenLastUpdate
--         DATA  Description (a loca handle), IsCompleted, ObjectivePriority   ← the objective
--
-- Two things follow. The objective is a localisation handle, so it reads as text only through
-- `Ext.Loca` - the tree shows the quest's name and never its task. And the widget is
-- destroyed when the journal closes, so it has to be **remembered**: the player opens the
-- journal once and the layer keeps the book, which is what makes `End` in the middle of a
-- field able to say what the story is asking for.

M.JOURNAL_WIDGETS = { JournalQuests_c = true, JournalQuests = true, JournalQuest_c = true }

M.book = nil
M.bookAt = 0

--- The quests and their tasks, read out of the open journal.
---
--- Written against what the screen actually is, which is not what it looks like. There is no
--- expander element to descend: `IsExpanded` exists **only on data records**, the captions sit
--- in a `Run` inside a `[ForceUpdate]` node named Title, and the task does not live under its
--- quest at all - it is in the detail panel on the right, which shows whichever quest is
--- selected. So the walk keeps two things in step: the caption last seen, which names the
--- quest a state record belongs to, and the tasks, which belong to the selected quest
--- wherever in the tree they turn up.
local function journalScan(widget)
    local quests, tasks, lastTitle = {}, {}, nil
    local budget = { n = 2000 }
    -- Measured 2026-08-06 on the open journal: 333 nodes, reached 513 times. Without this the
    -- walk compounds on every node that has more than one path into it - the same dump with
    -- the guard removed and the budget raised to sixty thousand still ran out. Which is why
    -- this used to come back with the quests and none of their tasks: the budget was gone
    -- before the walk ever reached the detail panel. `readRow` further up has carried the
    -- same guard from the start; this walk was written without it.
    local seen = {}

    -- One task per sentence, and the record wins.
    --
    -- With the guard in, the same objective arrives twice: once as a data record, which
    -- carries the loca handle and the game's own ObjectivePriority, and once as a rendered
    -- element in the detail panel, which carries neither. Both are wanted - the element is
    -- what still answers if the record moves again - but two entries for one task made
    -- `bookObjective` choose by priority between duplicates, and it chose the one without the
    -- handle, which costs the exact key and falls back to matching by text. So they are
    -- merged on the sentence, and whichever arrives second fills in what the first lacked.
    local byText = {}
    local function addTask(t)
        local prev = byText[t.text]
        if prev == nil then
            tasks[#tasks + 1] = t
            byText[t.text] = t
            return
        end
        if prev.handle == nil and t.handle ~= nil then
            prev.handle, prev.priority, prev.done = t.handle, t.priority, t.done
        end
    end

    local function rec(o, depth)
        if o == nil or budget.n <= 0 or depth > 24 then return end
        budget.n = budget.n - 1
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        local p = props(o)
        if p.IsVisible == false then return end

        -- A task: the text is a handle, and the priority is the order the game shows them in.
        --
        -- The handle is kept beside the text, not thrown away once it is rendered. It is the
        -- game's own key for this objective, and the shipped journal table (a11y-questdata)
        -- is keyed by it - which is what turns "Соединить нервы передатчика" into the UUID of
        -- the thing that sentence is about. Matching on the rendered text works too and is
        -- the fallback, but it is a string comparison in whatever language the game is in,
        -- and this is an exact key in no language at all.
        if p.ObjectivePriority ~= nil or (p.Description ~= nil and p.IsCompleted ~= nil) then
            local raw = str(p.Description)
            local text = loca(raw)
            if type(text) == "string" and text ~= "" and not text:find("^h%x")
               and not text:find("^ls::") then
                local handle = nil
                if type(raw) == "string" and raw:match("^h%x%x%x%x%x%x%x%xg") ~= nil then
                    handle = raw
                end
                addTask({ text = text, handle = handle,
                          done = p.IsCompleted == true,
                          priority = tonumber(p.ObjectivePriority) or 0 })
            end
            return
        end

        -- A quest's state, which follows its caption in the tree.
        if p.QuestIsInProgress ~= nil then
            quests[#quests + 1] = { title = lastTitle or T"Quest",
                                    selected = p.IsSelected == true,
                                    inProgress = p.QuestIsInProgress == true,
                                    expanded = p.IsExpanded == true }
            return
        end

        if str(p.Name) == "Title" then
            local t = A.collectText(o, 20, 4)[1]
            if t ~= nil then lastTitle = t end
        end

        -- The task as the screen actually draws it.
        --
        -- The branch above wants a data record - Description as a loca handle, next to
        -- IsCompleted and ObjectivePriority - and that is how the panel was read when this was
        -- written. In this build no such record exists anywhere in the tree: the detail panel
        -- carries an element **named** Description with the sentence already rendered inside
        -- it. Measured with the journal open on «Бежать с наутилоида», where the only task on
        -- screen, «Найти способ бежать с наутилоида.», appeared exactly this way and nothing
        -- in the tree held IsCompleted at all.
        --
        -- No handle here, so no exact key - but the shipped journal table is also indexed by
        -- the rendered text, and that index exists for precisely this case.
        if str(p.Name) == "Description" then
            local t = A.collectText(o, 20, 4)[1]
            if type(t) == "string" and t ~= "" and not t:find("^h%x") and t ~= "[ForceUpdate]" then
                -- In the order the game lists them, which is the order it wants them read.
                -- Done-ness is not knowable from here: the completed ones sit under their own
                -- heading and the panel has a "hide completed" toggle, so what is on screen is
                -- what is still to do.
                -- A priority above anything the game issues, so that if the record never
                -- arrives these still order after the real ones rather than in front of them.
                addTask({ text = t, handle = nil, done = false,
                          priority = 100000 + #tasks })
            end
        end

        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(widget, 0)
    return quests, tasks
end
M.journalScan = journalScan

--- Keep the book while the journal is open, and hand it to the world reader.
---
--- Rate-limited rather than per pass: the walk is a thousand nodes, and the journal changes
--- only when the player moves in it. Nothing is said here - the focus reading does the
--- talking; this is only what makes it possible to say anything at all later.
function M.journalRefresh(widget, force)
    local t = now()
    if not force and (t - M.bookAt) < 1000 then return M.book end
    M.bookAt = t
    local quests, tasks = nil, nil
    soft(function() quests, tasks = journalScan(widget) end)
    if quests == nil or (#quests == 0 and (tasks == nil or #tasks == 0)) then return M.book end

    -- The tasks on display belong to the quest the journal has selected, so that is where
    -- they are filed. Without a selection they are still worth keeping: they are what the
    -- screen is showing, whatever it is showing it for.
    local selected = nil
    for _, q in ipairs(quests) do
        if q.selected then selected = q.title break end
    end
    if selected == nil and quests[1] ~= nil then selected = quests[1].title end

    M.book = { quests = quests, tasks = tasks or {}, title = selected, at = t }
    local nav = _G.Nav
    if nav ~= nil then
        nav.questBook = M.book
        -- Folded here rather than left for the world reader to notice.
        --
        -- The panel shows the tasks of the **selected** quest only, so the way the layer comes
        -- to know about more than one is the player walking the list - and that happens with
        -- the journal open, which is exactly when the world reader is not running. Waiting for
        -- it would mean only ever remembering whichever quest was selected when the journal
        -- closed.
        if nav.questFold ~= nil then soft(nav.questFold) end
    end
    _P("[pad] journal: " .. #quests .. " quests, " .. #(tasks or {}) .. " tasks, on '" ..
       tostring(selected) .. "'")
    return M.book
end

--- What the journal is showing about a quest, if this title is the one it has open.
function M.bookQuest(title)
    if M.book == nil or title == nil then return nil end
    for _, q in ipairs(M.book.quests) do
        if q.title == title then return q end
    end
    return nil
end

--- The task still to do, in the order the game lists them.
function M.questTask(q)
    if M.book == nil then return nil end
    -- The tasks belong to whichever quest is selected, so they are only its own to speak.
    if q ~= nil and M.book.title ~= nil and q.title ~= M.book.title then return nil end
    local best = nil
    for _, o in ipairs(M.book.tasks or {}) do
        if not o.done and (best == nil or o.priority < best.priority) then best = o end
    end
    return best and best.text or nil
end

-- What a skill actually does ------------------------------------------------------------
--
-- The wheel names a slot and stops there. "Направленный луч" tells a player nothing about what
-- it costs, how far it reaches, or what happens when it lands - and in a fight the wheel is the
-- whole interface, so the choice was being made from memory of a name.
--
-- None of it is on the widget. It is in the stats entry behind the spell, measured live on
-- 2026-08-06 rather than taken from a wiki:
--
--     Projectile_GuidingBolt
--       DisplayName / Description   loca handles
--       TargetRadius       18       the reach. `Range` is 0 on this spell and is *not* it
--       UseCosts           ActionPoint:1;SpellSlotsGroup:1:1:1
--       TooltipDamageList  DealDamage(4d6,Radiant)
--       TooltipAttackSave  RangedSpellAttack
--       Level 1            SpellSchool Evocation
--
-- The way in runs backwards from the widget. A wheel slot carries a loca handle for its name
-- and no id at all, so the id has to come from the other side: every spell the character knows
-- is in `SpellBook`, each with an id whose stats entry carries that same handle. One map per
-- character, and a slot resolves by the name it already has.
--
-- The English words in these tables are a closed set the engine spells itself - thirteen damage
-- types, eight schools, the attack and save kinds - so they are translated here rather than
-- read from loca, which has no handle for "the word Radiant as it appears inside
-- DealDamage(4d6,Radiant)".

local DAMAGE_RU = {
    Bludgeoning = T"bludgeoning", Piercing = T"piercing", Slashing = T"slashing",
    Acid = T"acid", Cold = T"cold", Fire = T"fire", Force = T"force",
    Lightning = T"lightning", Necrotic = T"necrotic", Poison = T"poison",
    Psychic = T"psychic", Radiant = T"radiant", Thunder = T"thunder",
}

local ATTACK_RU = {
    MeleeSpellAttack = T"melee spell attack",
    RangedSpellAttack = T"ranged spell attack",
    MeleeWeaponAttack = T"melee weapon attack",
    RangedWeaponAttack = T"ranged weapon attack",
    MeleeOffHandWeaponAttack = T"off-hand attack",
    RangedOffHandWeaponAttack = T"ranged off-hand attack",
    MeleeUnarmedAttack = T"unarmed attack",
    Strength = T"Strength saving throw", Dexterity = T"Dexterity saving throw",
    Constitution = T"Constitution saving throw", Intelligence = T"Intelligence saving throw",
    Wisdom = T"Wisdom saving throw", Charisma = T"Charisma saving throw",
}

local SCHOOL_RU = {
    Abjuration = T"abjuration", Conjuration = T"conjuration", Divination = T"divination",
    Enchantment = T"enchantment", Evocation = T"evocation", Illusion = T"illusion",
    Necromancy = T"necromancy", Transmutation = T"transmutation",
}

local COST_RU = {
    ActionPoint = T"action", BonusActionPoint = T"bonus action",
    ReactionActionPoint = T"reaction", Movement = T"movement",
    -- Named as charges, not as the thing they power: "Ярость, бонусное действие, ярость" is
    -- what the plain word gave, and it reads as a stutter rather than as a price.
    WildShape = T"wild shape charge", Rage = T"rage charge",
    SorceryPoint = T"sorcery point",
    KiPoint = T"ki", SuperiorityDie = T"superiority die",
    BardicInspiration = T"bardic inspiration", ChannelDivinity = T"channel divinity",
    ChannelOath = T"channel oath", LayOnHandsCharge = T"lay on hands",
    DeflectMissiles = T"deflect missiles", WarPriestActionPoint = T"war priest action",
    ArcaneRecoveryPoint = T"arcane recovery",
    NaturalRecoveryPoint = T"natural recovery",
}

--- The character whose wheel this is.
local function localChar()
    local nav = _G.Nav
    if nav ~= nil and nav.me ~= nil then
        local me = soft(nav.me)
        if me ~= nil then return me end
    end
    return soft(function() return Ext.Entity.GetLocalPlayer() end)
end

M.spellBy = nil        -- loca handle of the name -> stats id
M.spellBookAt = nil

--- Every spell the character knows, keyed by the handle its name is displayed under.
---
--- Rebuilt on a timer rather than cached forever: the book changes on levelling, on equipping
--- and on swapping who is controlled, and fifteen entries is not worth being clever about.
local function spellIndex()
    local now = tonumber(soft(Ext.Utils.MonotonicTime)) or 0
    if M.spellBy ~= nil and M.spellBookAt ~= nil and (now - M.spellBookAt) < 8000 then
        return M.spellBy
    end
    local me = localChar()
    if me == nil then return M.spellBy end
    local book = soft(function() return me.SpellBook end)
    local list = book ~= nil and soft(function() return book.Spells end) or nil
    if list == nil then return M.spellBy end
    local n = tonumber(soft(function() return #list end)) or 0
    local by = {}
    for i = 1, n do
        local s = soft(function() return list[i] end)
        local id = nil
        if s ~= nil then
            id = soft(function() return s.Id.OriginatorPrototype end)
            if type(id) ~= "string" or id == "" then
                id = soft(function() return s.Id.Prototype end)
            end
        end
        if type(id) == "string" and id ~= "" then
            local e = soft(Ext.Stats.Get, id)
            local h = e ~= nil and soft(function() return e.DisplayName end) or nil
            if type(h) == "string" and h ~= "" and by[h] == nil then by[h] = id end
        end
    end
    M.spellBy, M.spellBookAt = by, now
    return by
end
M.spellIndex = spellIndex

function M.spellIdFor(handle)
    if type(handle) ~= "string" or handle == "" then return nil end
    local by = spellIndex()
    return by ~= nil and by[handle] or nil
end

-- Weapon actions do not carry dice. `Zone_Cleave` says
-- `DealDamage(MainMeleeWeapon/2, MainWeaponDamageType)`, because the numbers are whatever is in
-- the character's hand - and read out raw that came out as "урон MainMeleeWeapon/2
-- MainWeaponDamageType", which is worse than saying less.
local WEAPON_DMG = {
    MainMeleeWeapon = T"melee weapon damage",
    OffhandMeleeWeapon = T"off-hand weapon damage",
    MainRangedWeapon = T"ranged weapon damage",
    OffhandRangedWeapon = T"ranged off-hand weapon damage",
    UnarmedDamage = T"unarmed damage",
    ThrownDamage = T"thrown item damage",
}

-- Half of it is a sentence of its own rather than a prefix, because Russian puts the noun in
-- another case behind "половина" and a translator handed "half " and "melee weapon damage"
-- separately cannot write either of them correctly.
local WEAPON_DMG_HALF = {
    MainMeleeWeapon = T"half melee weapon damage",
    OffhandMeleeWeapon = T"half off-hand weapon damage",
    MainRangedWeapon = T"half ranged weapon damage",
    OffhandRangedWeapon = T"half ranged off-hand weapon damage",
    UnarmedDamage = T"half unarmed damage",
    ThrownDamage = T"half thrown item damage",
}

--- "DealDamage(4d6,Radiant)" and the several of them a spell can carry.
---
--- Returns the whole phrase, the word "damage" included, because half weapon damage does not
--- fit behind a fixed prefix: "половина урона оружия ближнего боя" and "урон 4к6 излучением"
--- are different shapes, not one shape with a different tail - so the two shapes are two
--- sentences for a translator rather than a prefix glued onto a noun.
local function damageWords(s)
    if type(s) ~= "string" or s == "" then return nil end
    local out = {}
    for raw, kind in s:gmatch("DealDamage%(([^,%)]+)%s*,?%s*([^%)]*)%)") do
        local dice = raw:gsub("%s+", "")
        local half = false
        local base = dice:match("^(.+)/2$")
        if base ~= nil then half, dice = true, base end

        local kw = DAMAGE_RU[kind]
        local phrase
        -- Anything built out of digits and dice is a number, however many terms it has.
        -- The first version asked for exactly `NdM` or a plain number, and `3d4+3` - which
        -- is Magic Missile, and the shape of most damage in the game - matched neither, so it
        -- fell through to the branch for weapon symbols and came out as "урон оружия,
        -- силовой". Found on the level-up screen, where a spell is chosen on what it does.
        if dice:match("^%d") and dice:match("^[%dd%+%-]+$") then
            -- Russian writes 2к6 where English writes 2d6, and a screen reader saying "two
            -- dee six" to a Russian player is a foreign word in the middle of our own
            -- sentence.
            local what = dice:gsub("d", (Lang ~= nil and Lang.dice()) or "d")
            if kw ~= nil then what = what .. " " .. kw end
            phrase = string.format(half and T"half %s damage" or T"%s damage", what)
        else
            -- A symbol rather than a number. Named if it is one of the handful the engine
            -- uses, and called plainly the weapon's if it is not - never spelled out.
            phrase = (half and WEAPON_DMG_HALF[dice] or WEAPON_DMG[dice])
                     or (half and T"half weapon damage" or T"weapon damage")
            if kw ~= nil then phrase = phrase .. ", " .. kw end
        end
        out[#out + 1] = phrase
    end
    if #out == 0 then return nil end
    return table.concat(out, T" and ")
end
M.damageWords = damageWords

--- "ActionPoint:1;SpellSlotsGroup:1:1:1" - the action economy and the slot it burns.
---
--- Returns the phrase and whether it named a spell level, because the caller decides on that
--- rather than by searching its own sentence for a word - which is a test that only ever
--- worked in the language the word happened to be written in.
local function costWords(s)
    if type(s) ~= "string" or s == "" then return nil end
    local out, saidLevel = {}, false
    for part in s:gmatch("[^;]+") do
        local bits = {}
        for b in part:gmatch("[^:]+") do bits[#bits + 1] = b end
        local kind = bits[1]
        if kind == "SpellSlotsGroup" then
            -- The last number is the ring the slot comes from.
            local lvl = tonumber(bits[#bits])
            if lvl ~= nil then
                out[#out + 1] = string.format(T"level %d slot", lvl)
                saidLevel = true
            else
                out[#out + 1] = T"spell slot"
            end
        elseif COST_RU[kind] ~= nil then
            local n = tonumber(bits[2]) or 1
            out[#out + 1] = n > 1 and (COST_RU[kind] .. " ×" .. n) or COST_RU[kind]
        end
    end
    if #out == 0 then return nil end
    return table.concat(out, ", "), saidLevel
end
M.costWords = costWords

--- What a spell is *for*, in one sentence, or nothing.
---
--- The mechanical facts say a great deal about Guiding Bolt and nothing at all about Rage,
--- whose whole meaning is prose - which is exactly what the player found: "услышал что-то про
--- бонусное действие, но не слишком понятно для чего она нужна".
---
--- Two texts exist and they are not interchangeable. Measured on `Shout_Rage`:
---
---   ExtraDescription  "Получить устойчивость к физическому урону и преимущество при
---                      проверках и испытаниях силы."          ← what it is for
---   Description       "Вы наносите дополнительно [1] оружием ближнего боя…"
---                     with DescriptionParams = LevelMapValue(RageDamage)
---
--- **A sentence with an unfilled hole in it is not said at all.** `[1]` is substituted by the
--- tooltip engine from `DescriptionParams`, which this layer cannot evaluate, and "вы наносите
--- дополнительно оружием ближнего боя" is worse than silence. So the text is rejected when a
--- placeholder survives, and the other one is tried instead.
local function purpose(e, limit)
    local function clean(h)
        if type(h) ~= "string" or h == "" then return nil end
        local t = unmarkup(loca(h))
        if type(t) ~= "string" then return nil end
        t = t:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if t == "" or t == h then return nil end
        if t:find("%[%d+%]") then return nil end        -- a hole the tooltip engine fills
        return t
    end
    -- The short "what it does" first; the numeric one only if that is missing or holed.
    local t = clean(soft(function() return e.ExtraDescription end))
          or clean(soft(function() return e.Description end))
    if t == nil then return nil end
    if #t <= (limit or 200) then return t end
    -- Cut on a sentence if there is one inside the budget, on a word otherwise.
    local cut = nil
    for i = 1, #t do
        local c = t:sub(i, i)
        if (c == "." or c == "!" or c == "?") and i <= (limit or 200) then cut = i end
    end
    if cut ~= nil and cut > 40 then return t:sub(1, cut) end
    local s = t:sub(1, limit or 200)
    return (s:gsub("%s+%S*$", "") .. "…")
end
M.purpose = purpose

--- "ApplyStatus(RAGE,100,10)" - the last number is how many turns it lasts.
local function durationWords(s)
    if type(s) ~= "string" then return nil end
    local turns = s:match("ApplyStatus%([^,]+,%s*%d+%s*,%s*(-?%d+)%s*%)")
    turns = tonumber(turns)
    if turns == nil or turns <= 0 then return nil end
    if turns >= 100 then return nil end          -- the engine's "until something else" numbers
    return M.plural(turns, "turn")
end
M.durationWords = durationWords

--- The hard facts about a spell, in the order a player choosing one needs them.
---
--- Costs and reach first, because in a fight those decide whether the slot can be used at all;
--- what it does to whoever it hits after that. The prose description is deliberately not in
--- here - it is long, it carries unresolved `[1]` placeholders the tooltip engine fills in, and
--- it goes under the review cursor instead.
function M.spellFacts(id)
    local e = soft(Ext.Stats.Get, id)
    if e == nil then return nil end
    local f = function(name) return soft(function() return e[name] end) end
    local out = {}

    local cost, costSaidLevel = costWords(str(f("UseCosts")))
    if cost ~= nil then out[#out + 1] = cost end

    -- `TargetRadius` is the reach on every spell measured so far; `Range` was 0 on the one that
    -- prompted this. Both are looked at, the larger wins, and a melee reach is named as such
    -- rather than read out as "дальность 1 м".
    local reach = tonumber(str(f("TargetRadius"))) or 0
    local range = tonumber(str(f("Range"))) or 0
    if range > reach then reach = range end
    if reach > 0 then
        if reach <= 2 then out[#out + 1] = T"melee range"
        else out[#out + 1] = T"range " .. math.floor(reach + 0.5) .. T" m" end
    end

    local area = tonumber(str(f("AreaRadius"))) or 0
    if area > 0 then out[#out + 1] = T"area " .. math.floor(area + 0.5) .. T" m" end

    local how = ATTACK_RU[str(f("TooltipAttackSave"))]
    if how ~= nil then out[#out + 1] = how end

    local dmg = damageWords(str(f("TooltipDamageList")))
    if dmg ~= nil then out[#out + 1] = dmg end

    local lvl = tonumber(str(f("Level")))
    local school = SCHOOL_RU[str(f("SpellSchool"))]
    if lvl ~= nil and lvl > 0 then
        -- The cost has usually said the level already ("level 1 slot"), and on a screen that
        -- is nothing but spells - which is what levelling up is - hearing "level 1" twice in
        -- every row is the kind of noise a listener stops parsing.
        if costSaidLevel then
            if school ~= nil then out[#out + 1] = school end
        else
            out[#out + 1] = string.format(T"level %d spell", lvl) ..
                            (school and (", " .. school) or "")
        end
    elseif school ~= nil then
        out[#out + 1] = T"cantrip, " .. school
    end

    local cd = str(f("Cooldown"))
    if cd == "OncePerRest" then out[#out + 1] = T"once per rest"
    elseif cd == "OncePerShortRest" then out[#out + 1] = T"once per short rest"
    elseif cd == "OncePerTurn" then out[#out + 1] = T"once per turn" end

    local dur = durationWords(str(f("TooltipStatusApply")))
    if dur ~= nil then out[#out + 1] = dur end

    -- What it is for, last and in a sentence of its own. The facts are what a player scans
    -- past; this is the part they stay for, and on a spell like Rage it is the only part that
    -- means anything. The whole text is under the review cursor either way.
    local why = purpose(e, 180)

    if #out == 0 and why == nil then return nil end
    local line = table.concat(out, ", ")
    if why ~= nil then line = (line ~= "" and (line .. ". ") or "") .. why end
    return line
end

--- The same spell at length, for the review cursor: the facts, then the game's own prose.
function M.spellLines(id)
    local out = {}
    local facts = M.spellFacts(id)
    if facts ~= nil then out[#out + 1] = facts end
    local e = soft(Ext.Stats.Get, id)
    if e == nil then
        if #out == 0 then return nil end
        return out
    end
    -- Both texts, and in the order they answer questions in: what it is for, then the numbers.
    -- Here the one with an unfilled `[1]` is kept rather than dropped - the review cursor is
    -- read deliberately, a line at a time, and a sentence missing one value still says more
    -- than no sentence. In the spoken line it is dropped; the two places want different things.
    for _, field in ipairs({ "ExtraDescription", "Description" }) do
        local h = soft(function() return e[field] end)
        if type(h) == "string" and h ~= "" then
            local text = unmarkup(loca(h))
            if type(text) == "string" then
                text = text:gsub("%[%d+%]", "…"):gsub("%s+", " ")
                            :gsub("^%s+", ""):gsub("%s+$", "")
                local dup = false
                for i = 1, #out do if out[i] == text then dup = true end end
                if text ~= "" and text ~= h and not dup then out[#out + 1] = text end
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

-- Levelling up ----------------------------------------------------------------------
--
-- `CharacterLevelUp_c` is the screen where a wrong choice is permanent, and until now it was
-- the least readable one in the game. Half of it was already spoken, because the panel's
-- headings and the character sheet beside it are ordinary text; the other half - what the
-- player is actually choosing between - is not text at all.
--
-- The markup says why. A spell on offer is
--
--     <DataTemplate x:Key="selectableSpell" DataType="{x:Type ls:VMSpellReference}">
--       <ls:LSButton x:Name="spellButton" Template="{StaticResource availableSpellTemplate}"
--
-- and `availableSpellTemplate` is an icon, a highlight and a focus frame. There is no caption
-- anywhere in the row, in the template, or in the panel: the name lives on the record the
-- template is bound to, as `Spell.Name`, and that is a loca handle. So the focus landed on a
-- control whose entire readable content was its own `x:Name`, and the layer said
-- "spellButton" or, more often, nothing.
--
-- The screen's own shape, from `Mods/MainUI/GUI/Pages/CharacterLevelUp_c.xaml`:
--
--   ls.UIWidget CharacterLevelUp_c        its data context is the whole level-up model
--     Control levelUpControl > Grid levelUp
--       Grid leftSidePanels
--         ContentControl gameplaySubPanel   the step in play - VMSpellSelector and friends
--         Control gameplayPanel             the tab's own panel, when a tab is selected
--       Grid tabNavigation > ListBox gameplayTabs
--         ListBoxItem levelupTab classTab subClassTab raceTab deityTab skillsTab
--                     expertiseTab spellReplaceTab featTab featDetailsTab spellPrepTab
--       Grid summary > … summaryPanel       the character sheet
--
-- Two things about that strip are worth writing down, because both cost a wrong guess first.
-- Its items carry **no text**, only `Tag="skills"`, `Tag="feat"` and so on - the tab is an
-- icon - so `tabItems`, which drops anything it cannot read a string out of, comes back
-- empty and `tabState` returns nil. And while a sub-selector is open the strip reports
-- `SelectedIndex = -1`, because level-up is a *sequence* driven by `SubListBoxBehavior` and
-- not a set of tabs the player flips between. Which is why the step is named from the
-- sub-panel's own record here, and the tab strip only used when the game has selected one.

-- The steps of levelling up, named by the Tag the markup keys every panel off. Used when the
-- strip has a selection; the sub-selectors name themselves.
local LEVELUP_TABS = {
    levelup = T"New level", class = T"Class", subclass = T"Subclass",
    race = T"Race", deity = T"Deity", draconic = T"Draconic ancestry",
    draconicDragonborn = T"Draconic ancestry", skills = T"Skills",
    expertise = T"Expertise", spellreplace = T"Spell replacement",
    feat = T"Feat", featdetails = T"Feat", spellprep = T"Spell preparation",
}

--- What each skill is actually for, as the game words it.
---
--- Every skill has a real description and none of it is anywhere the layer could reach. The
--- row's record carries `Skill`, `Ability`, `ProficiencyType` and a number, and no prose at
--- all; the prose lives in the game's tooltip template, keyed on the same `Skill` enum, and is
--- only built when a tooltip is built. So "tell me about Heimlichkeit" answered with the
--- ability it rolls against and the modifier - true, cryptic, and not what was asked.
---
--- Handles and not sentences, so this stays right in all fifteen languages: `loca` resolves
--- them through the game's own table and a German game hears German. Read out of
--- `Public/Game/GUI/Library/Tooltips.xaml`, where each is a `DataTrigger` on the skill's enum
--- value setting the tooltip's `Description`. Eighteen skills, eighteen entries, complete.
---
--- This is the small specific answer beside the general one. `accessibleTip` is the general
--- one and it is better - the game's own tooltip says the ability, the modifier, the
--- description *and* the glossary entry on skill checks - but it exists only while the game is
--- showing a tooltip, which happens only when the player raises one. This needs nothing
--- raised, so the details key answers on its own.
local SKILL_DESC = {
    Acrobatics     = "h241bfb0fgffa2g4ccega96fgb26da384ecf8",
    AnimalHandling = "hfa186a8cg869cg4ecdgadf3gb7326ab444c4",
    Arcana         = "hda75bbd8g5613g4f40g8b8dgb8d3f4f6855d",
    Athletics      = "ha90cb8b6g3aa7g4b94ga7e3gfa0823672af1",
    Deception      = "h5febcaf6g13f4g4662g9c68ge24ec3c2d80a",
    History        = "ha31089eegb95fg44d8gb191g302341c0b57a",
    Insight        = "h2eb576b5gc088g40e6gad9ag52751e1f9be7",
    Intimidation   = "h5e849499g23bfg4e5dga9f3gb6ce36f9abc2",
    Investigation  = "h2a7019efgfaf7g455fg8fd9g4b7c275fbbfa",
    Medicine       = "h0eb7380bg4477g4d04ga797ge577e24aa856",
    Nature         = "h94f2954eg8a71g49c9ga9bdg66b65a04a23c",
    Perception     = "h7896bd12g83b9g4058gbc2cg477ba13c728a",
    Performance    = "ha6c0ffb0g73ccg4435g9d7ag8a24ee90a849",
    Persuasion     = "h3d5ecb16g20f8g4febgba03g41ae11b9ddf2",
    Religion       = "h3adc18e5gc8c3g459dgbe82gb27aca09da54",
    SleightOfHand  = "ha18e79b2g111ag441egb532g3ff79d4ba842",
    Stealth        = "hb2487d1bga7a8g4a2dgb6a8g447842179f6d",
    Survival       = "had65a34cg53b1g4d6ag86d2g04258e4ed338",
}

--- The description of the skill a row is about, if it is about one.
function M.skillProse(rec)
    if type(rec) ~= "table" then return nil end
    local h = SKILL_DESC[str(rec.Skill)]
    if h == nil then return nil end
    local t = unmarkup(loca(h))
    if type(t) ~= "string" or t == "" or t == h then return nil end
    return t
end

local ABILITY_RU = {
    Strength = T"Strength", Dexterity = T"Dexterity", Constitution = T"Constitution",
    Intelligence = T"Intelligence", Wisdom = T"Wisdom", Charisma = T"Charisma",
}

--- The six abilities as the game names them, rather than as this layer does.
---
--- `ABILITY_RU` is the layer's own word for each, translated by `a11y-lang`, and it is right
--- for the two languages that are written and wrong for the other thirteen: a German game was
--- being told "Dexterity, 0" where every other word on the screen was German. The game has the
--- name already, keyed on the same enum, in `AbilityDisplayName` in DataTemplates.xaml - the
--- same shape the skill descriptions come from - so it is read through `loca` and comes out
--- German on a German game and Polish on a Polish one, with nothing to translate.
---
--- `ABILITY_RU` stays as the test for "is this record about an ability", which is what its
--- callers actually use it for; only the spoken word changes.
local ABILITY_NAME = {
    Strength     = "hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f",
    Dexterity    = "hc30ef867gedecg4c22ga387g648ea8224248",
    Constitution = "hcd19f46ag85bcg41f2gb8fbg1dc69843d250",
    Intelligence = "h33d41553g12cag401eg8c71g640d3d654054",
    Wisdom       = "hfb735304g4b35g49e2gbabeg05b183cb6de1",
    Charisma     = "habf9df38g5018g44c4gbb6fga77177a64218",
}

--- What to call the ability a record is about. The game's word, with the layer's as a fallback
--- for a modded ability the table has never heard of.
local function abilityName(a)
    local key = str(a)
    local h = ABILITY_NAME[key]
    if h ~= nil then
        local t = loca(h)
        if type(t) == "string" and t ~= "" and t ~= h then return t end
    end
    return ABILITY_RU[key]
end
M.abilityName = abilityName

M.LEVELUP_SCREENS = {
    CharacterLevelUp_c = true, CharacterLevelUp = true,
    CharacterRespec_c = true, CharacterFullRespec_c = true,
    -- Character creation is the same machine wearing tabs. Thirteen of them are static and
    -- read fine; the ones that do not are built at runtime, one per selector the character's
    -- class and race grant, out of three strips - subTabsSpellsList, subTabsPassivesList and
    -- subTabsEquipmentList. A Wizard raises two spell selectors, a Warlock a different set,
    -- which is why the tabs between the class and the spellbook change with the character and
    -- why a bumper pressed there landed on nothing at all.
    --
    -- They could not have been read as tabs. The whole of the tab item is
    --
    --     <DataTemplate x:Key="gameplayTabSpellSelectorTemplate" DataType="ls:VMSpellSelector">
    --       <Image x:Name="dot" Style="{StaticResource tabDotStyle}">
    --
    -- one picture and not a word, so tabItems drops it; and selecting one sets
    -- gameplayTabs.SelectedIndex to -1, so the strip reports nothing selected either. That is
    -- the level-up sequence's behaviour exactly, and the answer is the same one: the trigger
    -- that empties the strip also hands the selector to gameplaySubPanel as its DataContext,
    -- so levelUpStep finds a VMSpellSelector where it always looks and names the step off its
    -- own record.
    --
    -- Which is also why nothing here needs a fallback to gameplayPanel. On the static tabs the
    -- sub-panel is genuinely empty and levelUpStep returns nil, quietly and correctly; it has
    -- something to say on exactly the tabs that had nothing.
    --
    -- Read out of Public/Game/GUI/Library/CCLib_c.xaml in Game.pak, where the panels of this
    -- screen actually live - CharacterCreation_c.xaml is the shell and names almost none of
    -- them, which is why walking the live tree found lists the page file has never heard of.
    CharacterCreation_c = true, CharacterCreation = true,
}

M.spellByName = nil     -- loca handle of a spell's name -> its stats id

--- Every spell in the game, keyed by the handle its name is displayed under.
---
--- Not `spellIndex`, and the difference is the whole point of having both: that one is built
--- from the character's own spell book, which on this screen holds precisely the spells that
--- are *not* on offer. The choice is between spells they have never had.
---
--- Measured before it was written, because a second-long freeze on a keypress is not
--- something to ship without knowing about: 4614 `SpellData` entries listed in 18 ms and
--- 2265 of them named in another 21 ms. So it is built once and kept - stats do not change
--- inside a session - and the first press that needs it pays 40 ms.
---
--- The handles differ by a version suffix: stats say `h5c7a28e3…;3` where the interface says
--- `h5c7a28e3…`, so the key is the part before the semicolon.
local function spellByName()
    if M.spellByName ~= nil then return M.spellByName end
    local ids = soft(Ext.Stats.GetStats, "SpellData")
    if ids == nil then return nil end
    local n = tonumber(soft(function() return #ids end)) or 0
    local by = {}
    for i = 1, n do
        local id = soft(function() return ids[i] end)
        local e = id ~= nil and soft(Ext.Stats.Get, id) or nil
        local h = e ~= nil and soft(function() return e.DisplayName end) or nil
        if type(h) == "string" and h ~= "" then
            local bare = h:match("^([^;]+)") or h
            if by[bare] == nil then by[bare] = id end
        end
    end
    M.spellByName = by
    return by
end
M.spellsByName = spellByName

--- The record behind a control that has none of its own children to give it away.
---
--- `dataOf` works where the model arrives as a non-element child, which is how an
--- `ItemsControl` exposes its items and how the roll panel keeps its numbers. A generated row
--- is not like that: its context is *inherited*, so it appears in neither its properties nor
--- its children, and `GetProperty("DataContext")` on the button comes back nil.
---
--- The way through is the tooltip. Every one of these rows carries one, and a tooltip is an
--- object with a `TemplatedParent` - the row as the tooltip sees it - which does carry
--- `DataContext`. Nothing is asked for by a guessed name: the button's own properties already
--- hand back `ToolTip`, and two `GetAllProperties` calls do the rest.
---
--- Kept as a fallback rather than the answer, because a tooltip declared as a StaticResource
--- could in principle be shared between rows, and a name that is confidently one row off is
--- worse on this screen than no name at all. `rowAt` is what is trusted; this is what answers
--- when there is no list to count within.
local function dataBehind(o)
    if o == nil then return nil end
    local p = props(o)
    if type(p.DataContext) == "userdata" then
        local d = soft(function() return p.DataContext:GetAllProperties() end)
        if type(d) == "table" then return d end
    end
    local own = dataOf(o)
    if own ~= nil then return own end
    if type(p.ToolTip) ~= "userdata" then return nil end
    local tip = soft(function() return p.ToolTip:GetAllProperties() end)
    if type(tip) ~= "table" or type(tip.TemplatedParent) ~= "userdata" then return nil end
    local tp = soft(function() return tip.TemplatedParent:GetAllProperties() end)
    if type(tp) ~= "table" or type(tp.DataContext) ~= "userdata" then return nil end
    local d = soft(function() return tp.DataContext:GetAllProperties() end)
    if type(d) == "table" then return d end
    return nil
end
M.dataBehind = dataBehind

--- Is this a model rather than an element: no size, no visibility, only a domain.
local function isRecord(p)
    return type(p) == "table" and p.ActualWidth == nil and p.IsVisible == nil
end

--- The row under the cursor, taken from where it sits rather than from what it is bound to.
---
--- An `ItemsControl` hands back its items as non-element children, after the one visual child
--- that holds the generated rows, and the rows are generated in that same order. So the index
--- of the focused row among its siblings in the panel is the index of its record in the list -
--- which is a fact about how the control is built rather than about any one template, and
--- gives the position ("3 из 12") in the same walk.
---
--- Unavailable spells are still generated: the list's `ItemContainerStyle` collapses them on
--- `NotAvailable`, so they keep their place among the siblings and the indices still line up -
--- but the player never lands on one, so they are left out of the count. Otherwise a grid of
--- twelve reachable spells would announce itself as thirty.
local function rowAt(widgetNode, focused)
    -- The descent before the search. `focusChain` follows IsKeyboardFocusWithin down one
    -- branch per level and returns only when it lands on a node that reports IsFocused - and
    -- exactly one element on a screen does, so whatever it hands back *is* the focused row and
    -- the path it recorded is that row's ancestry. `pathTo` searches for the node instead:
    -- correct where the descent drifts, and 400 property reads where this is a few dozen.
    -- Measured on the spell grid, that difference is 10 ms a pass against 2.
    if focusChain(widgetNode) == nil and not pathTo(widgetNode, focused) then return nil end
    local chain = M.focusPath
    local idx = nil
    for i = #chain - 1, 1, -1 do
        local parent, kid = chain[i], chain[i + 1]
        local cls = select(1, A.splitToString(A.realType(parent)))
        local ch, cn = A.kids(parent)
        if idx == nil and cls:find("Panel", 1, true) then
            for j = 1, cn do
                if tostring(ch[j]) == tostring(kid) then idx = j break end
            end
        end
        -- A ListBox is an ItemsControl by behaviour and not by name: the inventory grid is
        -- one ("ListBox PlayerInventory") and a class test for "ItemsControl" alone missed
        -- every cell in it. `ListBoxItem` has to be excluded or a row matches its own list.
        if cls:find("ItemsControl", 1, true)
           or (cls:find("ListBox", 1, true) and not cls:find("Item", 1, true)) then
            local recs = {}
            for j = 1, cn do
                local kp = props(ch[j])
                if isRecord(kp) then recs[#recs + 1] = kp end
            end
            local mine = idx ~= nil and recs[idx] or nil
            local pos, total = nil, 0
            for j = 1, #recs do
                if recs[j].NotAvailable ~= true then
                    total = total + 1
                    if j == idx then pos = total end
                end
            end
            if pos == nil then pos, total = idx, #recs end
            return mine, pos, total, str(props(parent).Name)
        end
    end
    return nil
end
M.rowAt = rowAt

--- One spell on offer, said the way somebody choosing between thirty of them needs it.
---
--- The name is a handle on the record and translates directly. Everything else - what it
--- costs, how far it reaches, whether it is an attack or a save, what it does - comes from
--- the stats entry, which is the same source the hotbar's wheel already reads, so a spell
--- says the same things here as it will when it is cast.
local function spellRefLine(rec, short)
    if type(rec) ~= "table" then return nil end
    local spell = rec.Spell
    if type(spell) ~= "userdata" then
        -- An empty slot in the chosen row. `Additions` is a fixed-length list of places, so
        -- this is not a missing spell but a choice not yet made, and saying so is the point.
        return T"empty"
    end
    local sp = soft(function() return spell:GetAllProperties() end)
    if type(sp) ~= "table" then return nil end
    if sp.IsEmpty == true then return T"empty" end

    local handle = str(sp.Name)
    local name = loca(handle)
    if type(name) ~= "string" or name == "" or name:find("^h%x") then name = nil end
    local parts = {}
    if name ~= nil then parts[#parts + 1] = name end
    if rec.Selected == true then parts[#parts + 1] = T"chosen" end
    if rec.NotAvailable == true then parts[#parts + 1] = T"unavailable" end
    if short then
        if #parts == 0 then return nil end
        return table.concat(parts, ", ")
    end

    local by = spellByName()
    local id = by ~= nil and by[handle] or M.spellIdFor(handle)
    local facts = id ~= nil and M.spellFacts(id) or nil
    if facts ~= nil then
        parts[#parts + 1] = facts
    else
        -- No stats entry behind it. The record still knows the two things that place a spell
        -- for somebody deciding: which circle it belongs to and which school it is of.
        local lvl = tonumber(str(sp.Level))
        local school = SCHOOL_RU[str(sp.SpellSchool)]
        if lvl ~= nil and lvl > 0 then
            parts[#parts + 1] = string.format(T"level %d spell", lvl) ..
                                (school and (", " .. school) or "")
        elseif school ~= nil then
            parts[#parts + 1] = T"cantrip, " .. school
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end
M.spellRefLine = spellRefLine

--- Every passive the game knows, by the name it shows the player.
---
--- The way back from a row to the rulebook. A feature row carries its name already translated
--- and no identifier at all - `TypeId` is empty and `ShortName` is an unset handle - so the
--- name is the only thing both halves have in common. Matched through `loca` on the stats
--- side rather than against English text, so a German screen matches German names and the
--- index is right in all fifteen languages.
---
--- Built once, on the first description that needs it, and kept. That is `spellByName`'s
--- bargain and it is the same one: a walk of every entry is not something to do on a tick, and
--- the answer never changes while the game runs.
---
--- First writer wins on a collision, which is a real if rare risk - two passives may show the
--- same name - and the cost of getting it wrong is one sentence describing the wrong thing.
--- Accepted because the alternative is no sentence at all, and because the name is the only
--- key on offer.
local function passiveByName()
    if M.passiveIndex ~= nil then return M.passiveIndex end
    local by = {}
    local ids = soft(Ext.Stats.GetStats, "PassiveData")
    local n = (ids ~= nil) and (tonumber(soft(function() return #ids end)) or 0) or 0
    for i = 1, n do
        local id = soft(function() return ids[i] end)
        local e = (id ~= nil) and soft(Ext.Stats.Get, id) or nil
        local h = (e ~= nil) and soft(function() return e.DisplayName end) or nil
        if type(h) == "string" and h ~= "" then
            local nm = loca(h:match("^([^;]+)") or h)
            if type(nm) == "string" and nm ~= "" and not nm:find("^h%x") and by[nm] == nil then
                by[nm] = id
            end
        end
    end
    M.passiveIndex = by
    _P("[pad] passives indexed: " .. n)
    return by
end
M.passivesByName = passiveByName

--- What one entry of `DescriptionParams` comes to, in words.
---
--- These are the arguments the tooltip engine substitutes for `[1]`, `[2]` and so on, and the
--- vocabulary is far smaller than it looks. Counted over the 423 passives in Shared: 87 carry
--- parameters at all, and between them they use five function forms and a scattering of plain
--- numbers and dice. So this is not an expression evaluator and does not pretend to be - it
--- knows the forms the game actually writes and says so when it meets one it does not.
---
--- `nil` is the honest answer for the rest. `LevelMapValue(RageDamage)` is a table lookup
--- against the character's level, which this layer has no way to perform, and a sentence with
--- a guess in it is worse than one that was never said.
local function paramWord(p)
    if type(p) ~= "string" then return nil end
    p = p:gsub("^%s+", ""):gsub("%s+$", "")
    if p == "" then return nil end

    local d = p:match("^Distance%(([%d%.]+)%)$")
    if d ~= nil then return math.floor(tonumber(d) + 0.5) .. T" m" end

    local hp = p:match("^RegainHitPoints%(([^%)]+)%)$")
            or p:match("^GainTemporaryHitPoints%(([^%)]+)%)$")
    if hp ~= nil then return (hp:gsub("%s+", "")) end

    -- Through the reader the spell facts already use, so "1d6 Feuer" is worded the same
    -- wherever it is met and the dice letter follows the language.
    if p:find("^DealDamage%(") then return damageWords(p) end

    -- A number or a roll, written through unchanged: that is what the tooltip engine does
    -- with it too.
    if p:match("^[%d%.]+$") or p:match("^%d*d%d+[%d%+%-d]*$") then return p end
    return nil
end
M.paramWord = paramWord

--- The rulebook's own description of a passive, with its holes filled in.
---
--- The row's description and the stats entry's are two different sentences - measured on
--- Superior Darkvision, the row says "Kann in der Dunkelheit bis zu [2] weit sehen" and the
--- entry says "Du kannst in der Dunkelheit bis zu [1] sehen" - so the row's text cannot be
--- filled from the entry's parameters: the numbering does not line up and nothing says how it
--- would. The entry is taken whole instead, text and parameters together, which is the one
--- pairing that is certainly consistent.
---
--- All or nothing. A description with one hole left in it is the case the layer already
--- refuses to say, and filling three of four holes does not make it sayable.
local function filledDescription(id)
    local e = soft(Ext.Stats.Get, id)
    if e == nil then return nil end
    local text = unmarkup(loca(str(soft(function() return e.Description end))))
    if type(text) ~= "string" or text == "" or text:find("^h%x") then return nil end
    if not text:find("%[%d+%]") then return text end

    local params, raw = {}, str(soft(function() return e.DescriptionParams end))
    if type(raw) == "string" and raw ~= "nil" then
        for part in raw:gmatch("[^;]+") do params[#params + 1] = part end
    end

    local missing = false
    local filled = text:gsub("%[(%d+)%]", function(n)
        local w = paramWord(params[tonumber(n)])
        if w == nil then missing = true return "" end
        return w
    end)
    if missing then return nil end
    return (filled:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end
M.filledDescription = filledDescription

--- The name a record shows the player, whichever way it keeps it.
---
--- Same split as the description below: some models keep a loca handle in a plain field and
--- the feature rows keep an object with the translated name on `.Text`.
local function recordName(rec)
    if type(rec) ~= "table" then return nil end
    for _, field in ipairs({ "NameCTS", "Name", "Title", "DisplayName", "Label" }) do
        local v = rec[field]
        if type(v) == "userdata" then
            v = soft(function() return v.Text end)
        else
            v = loca(str(v))
        end
        if type(v) == "string" and v ~= "" and v ~= "nil" and not v:find("^h%x")
           and not v:find("^ls::") and not v:find("^ResStr_") then
            return v
        end
    end
    return nil
end
M.recordName = recordName

--- What a record says its thing is *for*, whichever of the two ways it says it.
---
--- The description arrives in two shapes and only one of them was being read. Most records
--- keep a loca handle in a plain field, and `loca()` turns that into a sentence. A racial
--- feature does not: measured on the elf tab of character creation, the row behind
--- "Dunkelsicht" carries `Description` as an *object* with the sentence already translated on
--- `.Text`, beside `NameCTS.Text` holding the name and `IsDescriptionMissing` saying whether
--- there is one at all. Read as a handle it is userdata and comes back as nothing, which is
--- why every racial trait announced itself as a bare name - "Dunkelsicht", "Feenblut",
--- "Geübt mit Elfenwaffen" - with the sentence explaining it sitting one field away.
---
--- Both shapes here, so a caller asks once and does not care which kind of record it has.
---
--- A sentence with a hole in it is still not said - but it is no longer the end of the road.
--- `Description.Text` on Superior Darkvision is "Kann in der Dunkelheit bis zu [2] weit
--- sehen", and `[2]` is a number the tooltip engine substitutes and the row does not carry.
--- Saying it with the hole closed up - "bis zu weit sehen" - is worse than silence, and that
--- was the whole of the answer until now: every passive that quotes a number said nothing,
--- which is most of the ones worth hearing.
---
--- The number is not lost, it is one table away. `Ext.Stats` has the same passive with its own
--- description and the parameters that fill it, so the row is matched back to the rulebook by
--- name and the rulebook's sentence is said instead. Where that fails too, the silence stands.
local function recordProse(rec, limit)
    if type(rec) ~= "table" then return nil end
    local cap = limit or 220
    local function fits(v)
        return (#v > cap) and (v:sub(1, cap) .. "…") or v
    end

    local holed = false
    for _, field in ipairs({ "Description", "ExtraDescription", "Tooltip" }) do
        local v = rec[field]
        -- The object form first: its `.Text` is already in the player's language, so there is
        -- no handle to look up and nothing to translate.
        if type(v) == "userdata" then
            v = soft(function() return v.Text end)
        else
            v = loca(str(v))
        end
        v = unmarkup(v)
        if type(v) == "string" and v ~= "" and v ~= "nil"
           and not v:find("^h%x") and not v:find("^ls::") and not v:find("^ResStr_") then
            if not v:find("%[%d+%]") then return fits(v) end
            -- Worth going to the rulebook for. A record with no description at all is not:
            -- there is nothing to be missing.
            holed = true
        end
    end
    if not holed then return nil end

    local name = recordName(rec)
    if name == nil then return nil end
    local id = passiveByName()[name]
    if id == nil then return nil end
    local filled = filledDescription(id)
    if filled == nil then return nil end
    return fits(filled)
end
M.recordProse = recordProse

--- A row of this screen, whatever kind of row it is, from the fields the record carries.
---
--- Deliberately dispatched on the fields present rather than on the view model's class. The
--- screen has a dozen of them - spells, passives, feats, skills, abilities, equipment - and
--- they are not all reachable in one session to be measured; a reader keyed to the fields
--- names whichever of them the player reaches, and degrades to the name alone where the shape
--- is one nobody has seen yet.
local function recordLine(rec, short)
    if type(rec) ~= "table" then return nil end

    if rec.Spell ~= nil or (rec.Selected ~= nil and rec.NotAvailable ~= nil) then
        local line = spellRefLine(rec, short)
        if line ~= nil then return line end
    end

    -- An inventory cell: a slot number and a game object. Through M, because the item reader
    -- belongs to the character panel and is written further down the file.
    if rec.Index ~= nil and type(rec.Object) == "userdata" then
        local obj = soft(function() return rec.Object:GetAllProperties() end)
        local line = (type(obj) == "table") and M.itemLine(obj, short) or nil
        if line ~= nil then return line end
    end

    -- An equipment slot of the paperdoll, full or empty. Both matter: a player who cannot see
    -- it has no other way to learn they are walking around with no boots on.
    if rec.SlotType ~= nil and rec.EquippedType ~= nil then
        local line = M.slotLine(rec, short)
        if line ~= nil then return line end
    end

    local parts = {}

    -- A skill, before the ability branch below, and for the reason `rowFacts` gives at its own
    -- first line: a skill row carries an `Ability` too - the one it rolls against - and a
    -- `Value`, so without this it was read as an ability score and came out as "Dexterity, 0".
    -- Two true numbers with the wrong labels on them: `Ability` is not what this row *is*, it
    -- is what the roll uses, and `Value` is the bonus on that roll and not a score out of 20.
    -- Nothing here was missing; it was mislabelled, which is worse, because it sounds like an
    -- answer.
    if rec.Skill ~= nil then
        local rolls = abilityName(rec.Ability)
        if rolls ~= nil then parts[#parts + 1] = T"rolls against " .. rolls end
        local v = tonumber(str(rec.Value))
        if v ~= nil then
            v = math.floor(v + 0.5)
            parts[#parts + 1] = T"bonus " .. ((v >= 0) and "+" or "") .. tostring(v)
        end
        if rec.IsProficient == true then parts[#parts + 1] = T"trained" end
        if rec.IsExpert == true then parts[#parts + 1] = T"expertise" end
        if #parts == 0 then return nil end
        return table.concat(parts, ", ")
    end

    -- An ability: the value, what it modifies, and whether the cursor can still change it.
    -- Measured shape - Ability, BaseValue, Value, Modifier, Improvement, CanIncrease,
    -- CanDecrease, IsPrimary, HasSavingThrowProficiency.
    local ability = abilityName(rec.Ability)
    if ability ~= nil and (rec.Value ~= nil or rec.BaseValue ~= nil) then
        local v = tonumber(str(rec.Value)) or tonumber(str(rec.BaseValue))
        parts[#parts + 1] = ability
        if v ~= nil then parts[#parts + 1] = tostring(math.floor(v + 0.5)) end
        local mod = tonumber(str(rec.Modifier))
        if mod ~= nil then
            parts[#parts + 1] = T"modifier " .. (mod >= 0 and "+" or "") .. tostring(mod)
        end
        if rec.CanIncrease == true then parts[#parts + 1] = T"can be raised" end
        if rec.CanDecrease == true then parts[#parts + 1] = T"can be lowered" end
        return table.concat(parts, ", ")
    end

    -- Everything else that has a name: passives, feats, skills, classes, subclasses. The
    -- record's own name field is a handle, and which field it is depends on the model, so
    -- the first one that translates wins.
    local name = recordName(rec)
    if name == nil then return nil end
    parts[#parts + 1] = name

    -- Whether it is already taken, and whether it can be. Three different models spell the
    -- same two facts three different ways, so all of them are looked at.
    if rec.Selected == true or rec.IsSelected == true or rec.Value == 1.0 then
        parts[#parts + 1] = T"chosen"
    end
    if rec.Enabled == false or rec.NotAvailable == true or rec.IsEnabled == false then
        parts[#parts + 1] = T"unavailable"
    end
    local ab = abilityName(rec.Ability)
    if ab ~= nil then parts[#parts + 1] = ab end

    if not short then
        local why = recordProse(rec)
        if why ~= nil then parts[#parts + 1] = why end
    end
    return table.concat(parts, ", ")
end
M.recordLine = recordLine

--- What the next point on an ability costs.
---
--- The prices rise, and nothing on the screen says so. A score starts at 8 and each step to
--- 13 costs one point; 14 and 15 cost two each, and 15 is the cap - which is why the pot is
--- 27 and why a recommended spread of 15/14/13/12/10/8 spends exactly 27 (9+7+5+4+2+0).
--- Confirmed twice over: against every class preset in
--- `Public/Shared/CharacterCreationPresets/AbilityDistributionPresets.lsx`, and against
--- `TotalAbilityPoints`, which the model reports as 27.
---
--- Taken from `BaseValue`, never `Value`: `Value` includes the bonus assigned by the pickers
--- at the top of the tab, and a Strength showing 17 is a 15 that was bought and a 2 that was
--- given. Priced off the total it would look past the cap and say nothing.
---
--- Not read from the model, because it is not in the model - the engine spends the points
--- itself and exposes only `CanIncrease`. So this is the rulebook written down, and it is
--- wrong the moment a mod rewrites the rulebook. It says nothing at the cap, which is the
--- case that would mislead rather than merely misinform.
local POINT_CAP, POINT_STEEP = 15, 13
local function pointPrice(base)
    if base == nil or base >= POINT_CAP then return nil end
    return (base >= POINT_STEEP) and 2 or 1
end

--- Is this screen spending a pool of ability points at all?
---
--- Creation and respec are, and report the size of the pot in `TotalAbilityPoints`. A
--- level-up is not: its ability increases arrive with a feat, two or three points at a time,
--- from no pot and at no price. So the price is a fact about the screen as much as about the
--- row, and saying it where there is no pot would be inventing a rule the game is not
--- applying. Asked of the screen rather than assumed from the record, because the record for
--- an ability looks the same on all three.
local function abilityPool(node)
    local rec = dataOf(node)
    if type(rec) ~= "table" then return nil end
    local total = tonumber(str(rec.TotalAbilityPoints))
    if total ~= nil and total > 0 then return total end
    return nil
end

--- What a character-creation row carries that its own text does not say.
---
--- Both point-spending tabs read as a name and a number - "Stärke, 17" on the abilities,
--- "Athletisch, +5" among the skills - and both drop the one thing the player is there to
--- decide. Two skills read "Akrobatik, +1" and "Athletisch, +5" and sound like the same kind
--- of row; measured, one is `IsProficient` and the other is not `Enabled` at all, so pressing
--- on it does nothing and nothing says why.
---
--- Only the facts, never the name. The caller has already taken the name and the value out of
--- the widget tree, where the game has translated them; this record spells the same ability
--- `Strength` and the same skill `Athletics` whatever the screen language is, so a name taken
--- from here would speak English over a German screen.
local function rowFacts(rec, pool)
    if type(rec) ~= "table" then return nil end
    local out = {}

    -- A skill row is checked first because it also carries an `Ability` - the one the skill
    -- rolls against - and would otherwise be read as an ability score.
    if rec.Skill ~= nil then
        if rec.IsProficient == true then out[#out + 1] = T"trained"
        elseif rec.IsProficient == false then out[#out + 1] = T"not trained" end
        if rec.IsExpert == true then out[#out + 1] = T"expertise" end
        -- Not "unavailable": the row is not broken, it is simply not this tab's to give. The
        -- skills a class grants cannot be changed from the racial tab and the other way round.
        if rec.Enabled == false then out[#out + 1] = T"cannot be chosen here" end

    -- An ability row. `Value` is the total and `BaseValue` is what the points bought; the
    -- difference is the bonus assigned by the pickers at the top of the same tab, and it is
    -- the only thing that explains a 17 when the points themselves stop at 15. It arrives in
    -- `Improvement` - `RaceBonus` is present too and is measured at 0 even when a bonus is
    -- applied, so it is the wrong field to read.
    elseif ABILITY_RU[str(rec.Ability)] ~= nil and rec.BaseValue ~= nil then
        local mod = tonumber(str(rec.Modifier))
        if mod ~= nil then
            out[#out + 1] = T"modifier " .. (mod >= 0 and "+" or "") .. tostring(mod)
        end
        local imp = tonumber(str(rec.Improvement))
        if imp ~= nil and imp > 0 then
            out[#out + 1] = T"including a bonus of +" .. tostring(math.floor(imp + 0.5))
        end
        if rec.IsPrimary == true then out[#out + 1] = T"primary ability" end
        -- What the next point costs, which is the one thing about this screen a player cannot
        -- work out by listening. Nothing states it and nothing in the model carries it: the
        -- engine enforces it through CanIncrease alone. Only where there is a pot to spend
        -- from - see `abilityPool`.
        if pool ~= nil then
            local price = pointPrice(tonumber(str(rec.BaseValue)))
            if price ~= nil then out[#out + 1] = T"price " .. price end
        end
    end

    if #out == 0 then return nil end
    return table.concat(out, ", ")
end
M.rowFacts = rowFacts

--- Where a setting stands, when the setting is a bar rather than a list of words.
---
--- Ten of these sit on the appearance page - Reife, the two freckle counts, the vitiligo
--- pigmentation, and every colour intensity - and they are the same control as the carousels
--- around them with one difference that makes them unreadable: `AppearanceSliderCarousel`
--- draws its value with a `Control` carrying `IsEnabled="False"` and `Focusable="False"`,
--- from `SliderTemplate`. That is a picture of a bar. There is no text under it at all, so
--- the walks that read every other row find the caption and stop, and the number the arrows
--- are moving is never said. Measured: the row came out as "ListBox, Reife", which is a
--- caption borrowed from the ListBoxItem above it and no value whatsoever.
---
--- The record says what the tree does not: `ListItemType` is `Slider`, with `Min`, `Max` and
--- a live `Value` - live because the game hangs its own `AppearanceValueChanged` trigger off
--- it. Captured across nine of them, all of them run 0..100 and the values seen were 0, 1,
--- 40 and 100.
---
--- Said as a percentage of the control's own range rather than as the raw number. 0..100 is
--- what this screen happens to use today; a range that is not that would make "40 of 100" a
--- lie, and a share of the way along is true whatever the endpoints are.
local function sliderPercent(rec)
    if type(rec) ~= "table" or str(rec.ListItemType) ~= "Slider" then return nil end
    local v = tonumber(str(rec.Value))
    if v == nil then return nil end
    local lo = tonumber(str(rec.Min)) or 0
    local hi = tonumber(str(rec.Max)) or 100
    if hi <= lo then return nil end
    if v < lo then v = lo elseif v > hi then v = hi end
    return math.floor((v - lo) / (hi - lo) * 100 + 0.5)
end
M.sliderPercent = sliderPercent

--- What the focused row of a level-up screen is, name and place in its list.
---
--- Returned as two values: the line to say, and a key that changes whenever the cursor moves.
--- They differ on purpose - two empty slots read alike and are not the same slot, so the key
--- carries the position even when the wording does not need to.
--- Which part of the screen the cursor is in, said when it crosses from one to the other.
---
--- The player's words: «где граница между сумкой и самим персонажем». There is nothing in the
--- rows to tell the two apart - a breastplate in a bag and a breastplate on the body read the
--- same - and the panel marks the boundary with a gap on screen and nothing else.
---
--- Told from the record rather than from the tree, which needs no knowledge of whatever the
--- equipment area happens to be called: a slot carries `SlotType`, an inventory cell carries
--- `Object`, and a bag belongs to whoever the `Expander` above it names.
local function sectionOf(rec, chain)
    if type(rec) ~= "table" then return nil end
    if rec.SlotType ~= nil then return T"Equipment" end
    if rec.Object == nil then return nil end
    for i = #chain, 1, -1 do
        local cls = select(1, A.splitToString(A.realType(chain[i])))
        if cls:find("Expander", 1, true) then
            local who = titleUnder(chain[i])
            if who ~= nil then return T"Bag: " .. who end
            break
        end
    end
    return T"Bag"
end

function M.levelUpFocus(widgetNode, focused)
    local rec, pos, total, list = rowAt(widgetNode, focused)
    if rec == nil then
        rec = dataBehind(focused)
        if rec == nil then return nil end
        local line = recordLine(rec)
        if line == nil then return nil end
        return line, line, sectionOf(rec, M.focusPath or {})
    end
    local section = sectionOf(rec, M.focusPath or {})
    local line = recordLine(rec)
    if line == nil then return nil end
    -- The chosen row and the row of what is on offer read alike and mean opposite things:
    -- one is what the character will have, the other is what they might. The panel names both
    -- ("Выбрано", "Доступно") and the cursor crossing between them is silent otherwise.
    if list == "chosenSpells" and line ~= T"empty" and not line:find(T"chosen", 1, true) then
        line = line .. T", chosen"
    end
    if pos ~= nil and total ~= nil and total > 1 then
        line = line .. ", " .. pos .. T" of " .. total
    end
    return line, tostring(list) .. "|" .. tostring(pos) .. "|" .. line, section
end

--- The step of levelling up the player is on, and how much of it is left to do.
---
--- Said when it changes, and it changes on its own: this screen is a sequence, so finishing
--- one selection puts the next one in front of the player with no key pressed and nothing
--- said. The header and the paragraph under it are ordinary text and were already being read
--- as part of the screen; what was missing is that they had *changed*.
---
--- The count comes from the model rather than from the panel. `AddedCount` against the length
--- of `Additions` is how many of the slots are filled, and it is the one number that answers
--- "can I move on yet" - which on a screen with no visible progress is otherwise unanswerable
--- except by trying.
function M.levelUpStep(widgetNode)
    local marks = landmarks(widgetNode, 400)
    local sub = marks.sub
    if sub == nil then return nil end
    local rec = dataOf(sub)
    if type(rec) ~= "table" then return nil end

    -- `opt`, not `str`. A step with no `Title` - the origin tab is one - gave `str(nil)`, which
    -- is the four-letter string "nil", and nothing below rejects it: it is not empty and it
    -- does not start with a loca handle, so it went through as the name of the step and the
    -- screen announced itself as "Character creation. nil. Herkunft, 1 of 13". Caught in the
    -- speech log 10.08.2026; it had been said on every arrival at the screen.
    local raw = opt(rec.Title)
    local title = (raw ~= nil) and loca(raw) or nil
    if type(title) ~= "string" or title == "" or title:find("^h%x") then title = nil end
    local parts = {}
    if title ~= nil then parts[#parts + 1] = title end

    -- How many places there are to fill, counted off the list the panel draws them from,
    -- because the record carries how many are taken and not how many there are.
    local chosen = M.namedNode(sub, "chosenSpells", 8)
    local slots, filled = 0, tonumber(str(rec.AddedCount)) or 0
    if chosen ~= nil then
        local ch, cn = A.kids(chosen)
        for i = 1, cn do
            if isRecord(props(ch[i])) then slots = slots + 1 end
        end
    end
    if slots > 0 then
        parts[#parts + 1] = T"chosen " .. filled .. T" of " .. slots
    elseif rec.IsComplete == false then
        parts[#parts + 1] = T"a choice is needed"
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", "), (title or "") .. "|" .. filled .. "/" .. slots
end

M.lvlStepKey = nil
M.lvlStepWait = 0
M.lvlDone = nil
M.ccReady = nil

-- Every screen built on the character view model, all of which spend one budget or another.
M.BUDGET_SCREENS = {
    CharacterCreation_c = true, CharacterCreation = true,
    CharacterLevelUp_c = true, CharacterLevelUp = true,
    CharacterRespec_c = true, CharacterFullRespec_c = true,
}

--- The budgets a screen is spending, as they stand.
---
--- Built at call time and never cached: `T` resolves against the language in force, and a
--- table of sentences built once at load speaks whatever language it was built in for the
--- rest of the session - the mistake the level index already made.
local function budgetLines(rec)
    if type(rec) ~= "table" then return nil end
    local out = {}

    -- What is left, not what is spent. Both were on the screen and the spent form was tried
    -- first; it inverts. Lowering a score frees a point, and "26 of 27" going to "25 of 27"
    -- sounds like losing one at the moment you have just got one back. What a player is
    -- deciding with is how much is left to spend, so that is the number said.
    local used  = tonumber(str(rec.UsedAbilityPoints))
    local total = tonumber(str(rec.TotalAbilityPoints))
    if used ~= nil and total ~= nil and total > 0 then
        out[#out + 1] = { key = "ability",
                          line = T"Ability points available, " .. (total - used) ..
                                 T" of " .. total }
    end

    if type(rec.AllSkills) == "userdata" then
        local all = soft(function() return rec.AllSkills:GetAllProperties() end)
        if type(all) == "table" then
            for _, g in ipairs({ { "ClassProficientSkills", T"Class skills" },
                                 { "RaceProficientSkills",  T"Race skills" },
                                 { "ExpertiseSkills",       T"Expertise" } }) do
                local o = all[g[1]]
                if type(o) == "userdata" then
                    local p = soft(function() return o:GetAllProperties() end)
                    if type(p) == "table" then
                        local max = tonumber(str(p.MaxSelectedSkillCount)) or 0
                        local sel = tonumber(str(p.SelectedSkillCount)) or 0
                        if max > 0 then
                            out[#out + 1] = { key = g[1],
                                              line = g[2] .. ", " .. sel .. T" of " .. max }
                        end
                    end
                end
            end
        end
    end

    if #out == 0 then return nil end
    return out
end

--- Say a budget the moment it moves.
---
--- Neither point-spending tab announces one. The abilities carry "27/27" and the skills
--- "2/2", both on a panel above the rows and neither focusable, so the cursor never visits
--- them and the player spends a pot whose size was never stated. This is also the only way
--- the rising price is audible: the points cost one each to 13 and two after it, so pressing
--- right on a 13 moves the number by two, and hearing that is hearing the rule.
---
--- Change only. The first pass on a screen records where the numbers stand without speaking,
--- because announcing every budget the moment a tab opens would talk over the tab's own name.
function M.budgetTick(widget)
    if widget == nil or not M.BUDGET_SCREENS[str(widget.name)] then
        M.budgetSeen = nil
        return false
    end
    local lines = budgetLines(dataOf(widget.node))
    if lines == nil then M.budgetSeen = nil return false end

    local was, said = M.budgetSeen, false
    M.budgetSeen = {}
    for _, b in ipairs(lines) do
        M.budgetSeen[b.key] = b.line
        if was ~= nil and was[b.key] ~= nil and was[b.key] ~= b.line then
            pend(b.line)
            said = true
        end
    end
    return said
end

--- Watch the sequence move. Speaks the new step, behind whatever is being said.
---
--- Not on every pass: the landmark walk behind it is ~130 nodes, which is nothing for a
--- keypress and too much for a tick, and the step only ever changes when a selection is
--- finished. Every fourth pass is about a second, and the row the cursor lands on is
--- announced by the ordinary reader in the meantime.
function M.levelUpTick(widget)
    if widget == nil or not M.LEVELUP_SCREENS[str(widget.name)] then
        M.lvlStepKey, M.lvlStepWait, M.lvlDone, M.ccReady = nil, 0, nil, nil
        return false
    end
    -- Except the first pass on the screen, which is the one the player is waiting on.
    if M.lvlStepKey ~= nil then
        M.lvlStepWait = M.lvlStepWait + 1
        if M.lvlStepWait % 4 ~= 0 then return false end
    end
    -- The moment the last choice is made, which is the moment the button at the bottom
    -- starts working. Nothing announces it: the screen turns a heading from red to white and
    -- enables a control the player cannot see, so without this the only way to find out is to
    -- press the button and listen for whether anything happened.
    local vm = dataOf(widget.node)
    if type(vm) == "table" then
        local done = (vm.IsLevelUpComplete == true)
        if done ~= M.lvlDone then
            local was = M.lvlDone
            M.lvlDone = done
            if done and was ~= nil then
                pend(T"Every choice is made. The level-up can be finished")
                M.lvlStepKey = "<done>"
                return true
            end
        end
        -- The same moment on character creation, which has no `IsLevelUpComplete` at all -
        -- its gate is `IsCharacterCompleteExceptName`, and it is the property that decides
        -- whether Y does anything. Nothing announces it: the game turns a heading from red to
        -- white and enables a button, so without this the only way to find out is to press Y
        -- and listen for whether the screen changed.
        if vm.IsCharacterCompleteExceptName ~= nil then
            local ready = (vm.IsCharacterCompleteExceptName == true)
            if ready ~= M.ccReady then
                local was = M.ccReady
                M.ccReady = ready
                if was ~= nil then
                    -- Both ways round. Going backwards matters as much: undoing a choice is
                    -- how a player finds out they had finished, and hearing nothing when the
                    -- way forward closes again is how they press Y at a dead button.
                    pend(ready and T"Everything is chosen. Y goes on to the name"
                               or T"The choices are not finished")
                    M.lvlStepKey = "<ccready>"
                    return true
                end
            end
        end
    end

    local line, key = M.levelUpStep(widget.node)
    if key == nil or key == M.lvlStepKey then return false end
    M.lvlStepKey = key
    _P("[pad] level-up step: " .. tostring(line))
    -- Queued into the pass's own utterance rather than spoken here. The bridge carries one
    -- line per tick (E6), so a `say` of its own would be overwritten by the focus line a few
    -- statements later - which is exactly how no screen title was ever heard.
    pend(line)
    -- The step changed under the cursor, so whatever the cursor is on has to be said again
    -- even if it happens to read the same as the last step's first row.
    M.lastFocus = nil
    -- And said at all. Turning a tab suppresses the row the game parks the cursor on, because
    -- on a tab that names itself that row is one utterance too many. A step is the opposite
    -- case: it names the panel and not what is under the cursor, so the row is the other half
    -- of the answer and belongs in the same breath - "Hochelf-Zaubertrick, chosen 1 of 1" and
    -- then the cantrip the cursor is actually on, rather than a name and silence.
    M.tabTurned = nil
    return true
end

-- What a carousel has chosen, asked of the list instead of the walk --------------------
--
-- Every appearance setting is a `ListBox` whose whole template is one focusable
-- `ContentControl base`, a title, and a row of dashes - one dash per option, drawn by an
-- `ItemContainerStyle` that renders no text at all. So the option *names* reach a text walk
-- only as the `ToString` labels of the containers, all of which are in the tree at once, and
-- which one a budgeted walk reaches first is luck. Reading them that way gave a different
-- voice every pass; pruning to the selected one gave, on some rows, no value at all.
--
-- Both of those are the same mistake: asking the drawing what the model already knows. The
-- list carries `SelectedIndex` and `SelectedItem`, and `base` is declared inside
-- `<ListBox.Template>`, so its `TemplatedParent` *is* that list. One property read reaches the
-- selection, and the answer cannot be unstable because nothing about it depends on traversal.
--
-- Returns nil where there is no list behind the node, which is most rows, and the walk that
-- has always read them carries on doing so.
M.chosenSeen = {}

function M.chosenOption(node)
    local p = props(node)
    local list = p.TemplatedParent
    if type(list) ~= "userdata" then return nil end
    local lp = props(list)
    if lp.SelectedIndex == nil and lp.SelectedItem == nil then return nil end

    local idx = tonumber(str(lp.SelectedIndex))

    -- The records the list was given, in order, deduplicated by identity because `A.kids`
    -- hands back the visual children and then the logical ones without merging them.
    local records = {}
    do
        local ch, cn = A.kids(list)
        local seen = {}
        for i = 1, cn do
            local id = tostring(ch[i])
            if not seen[id] then
                seen[id] = true
                if isRecord(props(ch[i])) then records[#records + 1] = ch[i] end
            end
        end
    end
    local count = (#records > 0) and #records or nil

    local label = nil
    local item = lp.SelectedItem

    -- `SelectedItem` is only there for a list whose options are declared as containers in the
    -- markup - the body type, the identity, "Eigener". Where the options come from a binding,
    -- as the voices and the heads do, `GetAllProperties` does not hand the property over at
    -- all and this reads nil. Measured 10.08.2026: `voices` answered `SelectedIndex = 1`,
    -- `SelectedItem = nil` and eight records.
    --
    -- So the index is what to trust, and the record it points at is the option. Position into
    -- the list's own children, which is the same relationship `rowAt` already relies on: an
    -- ItemsControl generates its rows in the order of the records it was given.
    if type(item) ~= "userdata" and idx ~= nil and idx >= 0 then
        item = records[idx + 1]
    end

    if type(item) == "userdata" then
        -- The record's own ToString tail first: that is where a bound item puts its caption,
        -- and it is the same string the containers were handing back at random.
        local _, tail = A.splitToString(A.realType(item))
        if tail ~= nil then
            local s = loca(tail)
            if A.looksLikeText(s) then label = s end
        end
        if label == nil then
            local ip = soft(function() return item:GetAllProperties() end)
            if type(ip) == "table" then
                for _, k in ipairs({ "Text", "Label", "DisplayName", "Caption", "Name" }) do
                    if type(ip[k]) == "string" then
                        local s = loca(ip[k])
                        if A.looksLikeText(s) then label = s break end
                    end
                end
            end
        end
    end

    -- Written to disk once per distinct row, and to disk rather than to the console for the
    -- reason §E7 gives: the extender console renders non-Latin text as question marks and a
    -- busy screen pushes a line out of the buffer faster than it can be read. A file is the
    -- channel that works, and this file is what says which of the four ways of naming an
    -- option a given carousel actually answers to.
    local key = str(lp.Name) .. "|" .. str(p.Name)
    if M.chosenSeen[key] == nil then
        local rec = {
            list = str(lp.Name), listClass = str(A.realType(list)),
            focusName = str(p.Name),
            selectedIndex = str(lp.SelectedIndex),
            itemType = type(item),
            itemClass = (type(item) == "userdata") and str(A.realType(item)) or "-",
            label = tostring(label), count = tostring(count),
            walkChosen = table.concat(A.collectText(node, 400, 12, true), " | "),
            walkPlain = table.concat(A.collectText(node, 60, 8), " | "),
            kids = tostring(select(2, A.kids(list))),
        }
        if type(item) == "userdata" then
            local ip = soft(function() return item:GetAllProperties() end)
            local fields = {}
            if type(ip) == "table" then
                for k, v in pairs(ip) do
                    local t = type(v)
                    if t == "string" or t == "number" or t == "boolean" then
                        fields[tostring(k)] = str(v) .. ((t == "string" and loca(v) ~= v)
                                                         and ("  -> " .. tostring(loca(v))) or "")
                    else
                        fields[tostring(k)] = "<" .. t .. ">"
                    end
                end
            else
                fields["<no properties>"] = "GetAllProperties answered " .. type(ip)
            end
            rec.item = fields
        end
        M.chosenSeen[key] = rec
        A.write("carousel_log", M.chosenSeen)
    end
    return label, idx, count
end

-- Pages that swap inside one widget -----------------------------------------------------
--
-- Character creation is not one screen. It is three, and they take turns inside a single
-- `CharacterCreation_c`: `gamePlayPage` for the tabs, `namingPage` for the name, `daisyPage`
-- for the companion. The screen flips their `Visibility` and nothing else changes - same
-- widget, same name, same node - so the reader's "the screen changed" branch never fires and
-- two of the three arrived in total silence. That is the whole of "the name character screen
-- does nothing yet": not an unreadable page, an unnoticed one.
--
-- The page is not worked out from the tree. The same triggers that flip the visibilities also
-- invoke `SetCharacterCreationStep`, and the result sits on the screen's own view model as
-- `CharacterCreationStep` - one property read, already made by `budgetTick` on the same pass,
-- and a symbol rather than a caption, so it reads the same in all fifteen languages.
--
--   Origin      pick a ready-made hero or your own
--   Class       the class column
--   Appearance  the appearance column
--   Naming      the box this was written for
--   Companion   the tressym, and the last page before the game starts
--   Finish
--
-- Two of those hold a Noesis focus and are read by the ordinary reader as the cursor moves.
-- The other two hold none at all - the naming page has one control on it and the player has
-- to press A to reach it - and a page with no cursor can only be read whole. Which is which
-- is a fact about the page, so it is written down as a page and not guessed from a count.
M.CC_WHOLE_PAGE = { Naming = true, Companion = true, Finish = true }

M.ccStep = nil

--- What can be pressed here, from the game's own bindings, wherever they hang.
---
--- `savePrompts`, `modPrompts` and the message-box reader each find their strip by the name
--- of the container it lives in - `ButtonPrompts`, `BottomButtonsPanel`, `ActionsList` - which
--- is right on those screens and useless on a page that has no such container. The naming
--- page's buttons sit in an unnamed StackPanel and in the middle of the column, so the thing
--- to search for is the property that makes a button a prompt at all: `BoundEvent`, the input
--- event the game itself binds it to, which doubles as the name of the pad button.
--- The budget is `M.NAMED_CAP`, and it is not generous by accident.
---
--- At 2000 the naming page came back with two of its four prompts: A and Y were found, and
--- "hide summary" and "back" were not, because the summary panel is declared before the
--- bottom button strip and is most of the page's nodes. Caught by reading the speech log
--- against the page text on 10.08.2026 - the two missing captions were in the text and absent
--- from the actions, which is the only way a truncated walk ever shows itself.
---
--- A prompt list that is quietly short is worse than none: it reads as the complete set of
--- things that can be done here, so the player stops looking. Hence the counter is reported
--- rather than swallowed.
function M.boundPrompts(node, cap)
    local out, seen, budget = {}, {}, { n = cap or M.NAMED_CAP }
    local function rec(o, depth)
        if o == nil or depth > 24 then return end
        if budget.n <= 0 then budget.hit = true return end
        budget.n = budget.n - 1
        local p = props(o)
        if p.IsVisible == false then return end
        if p.BoundEvent ~= nil and p.IsEnabled ~= false then
            local text = A.collectText(o, 40, 6)[1]
            if text ~= nil and A.looksLikeText(text) and not seen[text] then
                seen[text] = true
                local button = PROMPT_BUTTON[str(p.BoundEvent)]
                out[#out + 1] = button and (button .. " — " .. text) or text
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(node, 0)
    if budget.hit then
        _P("[pad] boundPrompts ran out at " .. (cap or M.NAMED_CAP) ..
           " nodes on " .. str(props(node).Name) .. " - the list below is INCOMPLETE")
    end
    return out
end

--- A page of character creation that keeps no cursor, as lines for the review cursor.
---
--- The visible text in order and then what the buttons do. `visibleScan` prunes anything
--- `IsVisible == false`, and the pages that are not up are exactly that, so this comes back
--- with the page in front of the player and nothing from the other two.
local function ccPageLines(widget)
    local info = visibleScan(widget.node, M.nodeCap, 80)
    local lines = M.linesOf({ name = widget.name, node = widget.node, texts = info.texts })
    local prompts = M.boundPrompts(widget.node)
    if #prompts > 0 then lines[#lines + 1] = T"Actions: " .. table.concat(prompts, ", ") end
    return lines
end

--- The one sentence worth hearing on arriving at such a page.
---
--- Not the page. The first build of this spoke every line of it, and on the naming page that
--- is fifty-two: the question, the name, and then the entire character summary - class, every
--- ability score, every proficiency, every skill - before the two words that say what to
--- press. Measured in the speech log 10.08.2026. That is the wall this project's own reading
--- rules exist to prevent, and it was self-inflicted.
---
--- What a page like this is actually asking is answered by three things: what it wants, what
--- is in the box, and what the buttons do. The rest stays under PageUp and PageDown, where a
--- listener can reach it at their own pace, which is the whole point of the review cursor.
local function ccPageLine(widget, lines)
    local parts = {}
    local box = soft(function() return M.findField(widget.node) end)

    if box ~= nil then
        local f = soft(function() return M.fieldFacts(box) end)
        if f ~= nil then
            local label = soft(function()
                return M.fieldLabel(widget.node, f.name, box, f.trimmed, str(widget.name))
            end)
            if label ~= nil then parts[#parts + 1] = label end
            for _, s in ipairs(M.fieldValue(f, box)) do parts[#parts + 1] = s end
        end
        -- The one blocker that belongs on a page with a name box on it. The rest - which
        -- selectors are unfinished - belong to the page the choices are made on, and the
        -- player has already passed it.
        local vm = dataOf(widget.node)
        local val = type(vm) == "table" and type(vm.Validity) == "userdata"
                    and soft(function() return vm.Validity:GetAllProperties() end) or nil
        if type(val) == "table" and val.Name == false then
            parts[#parts + 1] = T"The name is not accepted"
        end
    elseif lines ~= nil and #lines > 0 then
        -- No box: say the page's own first words and how much there is, the way every other
        -- screen that keeps no focus is announced.
        parts[#parts + 1] = lines[1]
        parts[#parts + 1] = M.plural(#lines, "line")
    end

    local prompts = M.boundPrompts(widget.node)
    if #prompts > 0 then parts[#parts + 1] = T"Actions: " .. table.concat(prompts, ", ") end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

--- Notice the page turning, and read the new one.
---
--- Handed the widget list rather than the focused widget, and that is the whole reason this
--- works. Two of the three pages hold no Noesis focus, so on those the reader never gets as
--- far as naming a widget - and turning from a page that has a focus to one that has none
--- changes nothing in the widget set either, so the "settled tree" shortcut returns before
--- anything is looked at. A page turn is invisible from both of the reader's usual vantage
--- points; it is visible from the model, and the model is reachable from the widget alone.
function M.ccStepTick(ws)
    local widget = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.LEVELUP_SCREENS[str(w.name)] then widget = w break end
    end
    -- Recorded whether or not there is anything to say, because the reader needs it for a
    -- different question: whose the review keys are. See where it is read.
    M.ccUp = (widget ~= nil)
    if widget == nil then
        M.ccStep = nil
        return false
    end
    local vm = dataOf(widget.node)
    if type(vm) ~= "table" then return false end
    local step = opt(vm.CharacterCreationStep)
    if step == nil or step == M.ccStep then return false end
    local first = (M.ccStep == nil)
    M.ccStep = step
    -- The first pass on the screen records where it already is and says nothing. Arriving at
    -- character creation announces itself, and the step would talk over its own screen.
    if first then return false end

    -- The page under the cursor is a different page now, so whatever the cursor is on has to
    -- be said again even where it happens to read the same, and the review keys have to be
    -- looking at the new page rather than the one before it.
    M.lastFocus, M.saidCaption, M.lastProse, M.lastSection = nil, nil, nil, nil
    -- The page is a different form with different captions, and both of these are keyed by
    -- the screen - which has not changed and will not, because the pages share one widget.
    M.formOrder, M.formSaidTyping, M.fieldLabels = nil, nil, nil

    -- Only the pages that get read whole pay for the scan.
    --
    -- The step also changes every time a tab is turned - `Origin`, `Class` and `Appearance`
    -- each invoke `SetCharacterCreationStep` when their panel loads - and on those there is
    -- nothing to say, because the tab strip and the focused row already say it. Building the
    -- lines there anyway cost a `visibleScan`, a 4000-node `levelUpLines` and a 2000-node
    -- prompt walk on every bumper press, to produce a list that `refreshLines` rebuilds from
    -- scratch on the next PageUp regardless.
    if not M.CC_WHOLE_PAGE[step] then
        _P("[pad] character creation step -> " .. step)
        return false
    end

    local lines = ccPageLines(widget)
    M.lines, M.cursor, M.linesFrom = lines, 0, "screen"
    _P("[pad] character creation step -> " .. step .. " (" .. #lines .. " lines)")

    local line = ccPageLine(widget, lines)
    if line == nil then return false end
    pend(line)
    if not M.hintGiven then
        M.hintGiven = true
        pend(T"Review with PageUp and PageDown")
    end
    -- Said here rather than left for the caller. The pages this fires on are the ones that
    -- hold no focus, and the reader's no-focus path returns on a settled tree without ever
    -- reaching a flush - which is exactly the path a page turn arrives on.
    flush()
    return true
end

--- The choice under the cursor at length: the facts, then the game's own prose about it.
---
--- The spoken line is one utterance and has to stay one; this is what the "tell me more" key
--- is for, and on a screen where the choice is permanent it is the difference between picking
--- a spell by its name and picking it knowing what it does.
function M.levelUpDetails(node)
    local focused = widgetFocus(node)
    if focused == nil then return nil end
    local rec = select(1, rowAt(node, focused)) or dataBehind(focused)
    if type(rec) ~= "table" then return nil end

    local out = {}
    if type(rec.Spell) == "userdata" then
        local sp = soft(function() return rec.Spell:GetAllProperties() end)
        if type(sp) == "table" then
            local handle = str(sp.Name)
            local name = loca(handle)
            if type(name) == "string" and name ~= "" and not name:find("^h%x") then
                out[#out + 1] = name
            end
            local by = spellByName()
            local id = by ~= nil and by[handle] or M.spellIdFor(handle)
            if id ~= nil then
                local lines = M.spellLines(id)
                if lines ~= nil then
                    for i = 1, #lines do out[#out + 1] = lines[i] end
                end
            end
        end
    end
    if #out == 0 then
        local line = recordLine(rec)
        if line ~= nil then out[#out + 1] = line end
    end
    -- An empty slot has nothing of its own to say, and "пусто" is what the player already
    -- heard. What they are asking for there is what the slot is waiting to be filled with,
    -- which is the step's own question.
    if #out == 1 and out[1] == T"empty" then
        local step = M.levelUpStep(node)
        if step ~= nil then out[#out + 1] = step end
        local marks = landmarks(node, 400)
        if marks.sub ~= nil then
            local prose = proseUnder(marks.sub, 2, 300)
            for i = 1, #prose do out[#out + 1] = prose[i] end
        end
    end
    if #out == 0 then return nil end
    return out
end

-- The lists a level-up panel is made of, and what to call each of them. The panel labels its
-- own sections in text ("Выбрано", "Доступно"), but those are separate nodes several levels
-- from the list they belong to, so a list read on its own would arrive unlabelled.
--
-- Taken from the markup rather than from what a session happened to show, because a list only
-- appears when something grants it and a table built by walking into screens is a table of
-- whatever was played. Every ItemsControl in `Mods/MainUI/GUI/Pages/CharacterLevelUp_c.xaml`
-- is here now; the three `subclassProgression*` were the ones missing, and they belong to a
-- subclass that grants on level - Circle of the Land, Battle Master - so the list nobody had
-- seen was the one a second subclass feature draws itself from.
local LEVELUP_LISTS = {
    chosenSpells = T"Chosen", availableSpells = T"Available",
    availableSpellsByLevel = T"Available", classPassiveActions = T"Actions",
    classPassiveCantrips = T"Cantrips", classPassiveSpells = T"Spells",
    classProgressionActions = T"Actions", classProgressionCantrips = T"Cantrips",
    classProgressionSpells = T"Spells", subclassPassiveActions = T"Actions",
    subclassPassiveCantrips = T"Cantrips", subclassPassiveSpells = T"Spells",
    subclassProgressionActions = T"Actions", subclassProgressionCantrips = T"Cantrips",
    subclassProgressionSpells = T"Spells",
    featureSpells = T"Features", subRaceFeatureSpells = T"Features",
}

--- The whole screen as lines to walk with the review cursor.
---
--- The ordinary capture is every string in the widget, and on this screen that is the
--- headings, the paragraph and the character sheet - true, and missing the only part the
--- player came for. What is being chosen between is not text: it is a list of records with a
--- generated icon each. So the lists are read from the models and put in front of the text.
---
--- Which makes PageUp and PageDown the way to survey a level-up without moving the cursor
--- through thirty spells one at a time - and the way to hear a spell that is greyed out,
--- which the cursor cannot reach at all.
function M.levelUpLines(node)
    local out, seen = {}, {}
    local function add(s)
        if type(s) ~= "string" or s == "" or seen[s] then return end
        seen[s] = true
        out[#out + 1] = s
    end

    local step = M.levelUpStep(node)
    if step ~= nil then add(step) end

    local marks = landmarks(node, 400)
    local left = { n = 4000 }
    local function rec(o, d)
        if o == nil or d > 20 or left.n <= 0 then return end
        left.n = left.n - 1
        local p = props(o)
        if p.IsVisible == false then return end
        local cls = select(1, A.splitToString(A.realType(o)))
        -- A generated row is an icon and a frame - thirty of them are most of the panel's
        -- nodes and none of them holds a word. The models are read off the list instead.
        if cls:find("LSButton", 1, true) or A.NO_TEXT[cls] then return end
        if cls:find("ItemsControl", 1, true) then
            local label = LEVELUP_LISTS[str(p.Name)]
            local ch, cn = A.kids(o)
            -- Numbered the way the cursor counts, which means numbering only what the cursor
            -- can reach: an unavailable spell is collapsed by the list's own container style,
            -- so it is on the screen in no sense at all and giving it a number would put every
            -- row after it out of step with "3 из 16". It is still listed - "недоступно" on a
            -- spell the character already knows is an answer - just not counted.
            local rows, avail, hidden = {}, 0, {}
            for i = 1, cn do
                local kp = props(ch[i])
                if isRecord(kp) then
                    local line = recordLine(kp, true)
                    if line ~= nil then
                        if kp.NotAvailable == true then
                            hidden[#hidden + 1] = line
                        else
                            avail = avail + 1
                            rows[#rows + 1] = avail .. ". " .. line
                        end
                    end
                end
            end
            if #rows > 0 or #hidden > 0 then
                if label ~= nil then add(label .. ": " .. avail) end
                for i = 1, #rows do add(rows[i]) end
                for i = 1, #hidden do add(hidden[i]) end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1) end
    end
    for _, key in ipairs({ "sub", "panel" }) do
        if marks[key] ~= nil then rec(marks[key], 0) end
    end

    -- And then the screen's own words, which say what the step is asking for.
    local info = visibleScan(node, M.nodeCap, 80)
    for i = 1, #info.texts do add(info.texts[i]) end

    local todo = M.levelUpTodo(node)
    if todo ~= nil then for i = 1, #todo do add(todo[i]) end end

    if #out == 0 then return nil end
    return out
end

--- Everything still to be decided before the level can be taken.
---
--- The widget's own model holds it all, and it is the answer to the question this screen
--- makes hardest for somebody who cannot see it: not "what am I on" but "why will it not let
--- me finish". Read on the screen-summary key alongside the character sheet.
function M.levelUpTodo(widgetNode)
    local rec = dataOf(widgetNode)
    if type(rec) ~= "table" then return nil end
    local out = {}

    local from = tonumber(str(rec.CurrentCharacterLevel))
    local to = tonumber(str(rec.AvailableCharacterLevel))
    if from ~= nil and to ~= nil and to > from then
        out[#out + 1] = T"Level " .. from .. T", raising to " .. to
    end

    -- The step in play first: it is the one thing on the list the player can act on right now.
    local step = M.levelUpStep(widgetNode)
    if step ~= nil then out[#out + 1] = step end

    local function group(o, what)
        if type(o) ~= "userdata" then return end
        local p = soft(function() return o:GetAllProperties() end)
        if type(p) ~= "table" then return end
        local max = tonumber(str(p.MaxSelectedSkillCount)) or 0
        local sel = tonumber(str(p.SelectedSkillCount)) or 0
        if max > 0 then out[#out + 1] = what .. ": " .. sel .. T" of " .. max end
    end
    if type(rec.AllSkills) == "userdata" then
        local all = soft(function() return rec.AllSkills:GetAllProperties() end)
        if type(all) == "table" then
            group(all.ClassProficientSkills, T"Class skills")
            group(all.RaceProficientSkills, T"Race skills")
            group(all.ExpertiseSkills, T"Expertise")
        end
    end

    local unused = tonumber(str(rec.UnusedAbilityPoints))
    if unused ~= nil and unused > 0 then
        out[#out + 1] = T"Unspent ability points: " .. unused
    end
    if rec.CanSelectFeat == true then out[#out + 1] = T"A feat can be chosen" end
    if rec.IsLevelUpComplete == true then out[#out + 1] = T"Every choice is made"
    elseif rec.IsLevelUpComplete == false then out[#out + 1] = T"The choices are not finished" end

    for _, line in ipairs(M.ccBlockers(rec)) do out[#out + 1] = line end

    if #out == 0 then return nil end
    return out
end

-- Why the button will not let you past ---------------------------------------------------
--
-- Character creation gates the whole flow on one property. `gotoNamingButton` - Y on the
-- gameplay page, the way to the name and to the rest of the game - carries
-- `IsEnabled="{Binding IsCharacterCompleteExceptName}"`, so with one choice unmade the press
-- does *nothing at all*. Not a refusal, not a sound, nothing. The game does say why: it turns
-- a tab heading red and shows `MissingRequirementsMainError`, a red exclamation mark beside
-- one line of text. Both of those are invisible here, so the whole of the experience is a
-- button that has stopped working, and there is no way from inside the game to tell that from
-- the layer having gone quiet - which is this project's most-repeated failure.
--
-- The answer is on the model as `Validity`, and it needed measuring rather than reading,
-- because two of its fields are traps. Taken from a live capture of the screen
-- (`logs/focus-2026-08-09-2248`, 09.08.2026), the tree is:
--
--   Validity.Overall                       false while anything below is unsatisfied
--   Validity.Name                          whether what is typed is accepted
--   Validity.SameOriginSelectedByMultiplePlayers
--   Validity.ClassSelectors.*              one set per source of choices
--   Validity.RacialSelectors.*             the same names again
--
-- and each selector set carries `AbilitySelectors`, `AbilityBonusSelectors`,
-- `SkillProficiencySelectors`, `SkillExpertiseSelectors`, `SpellSelectors`,
-- `PassiveSelectors`, `EquipmentSelectors` - plus `AbilityBonusSelectorFirst` and
-- `AbilityBonusSelectorSecond`.
--
-- **Those last two are not blockers and must not be read as ones.** In every sample of that
-- capture both are `false` on both sets, including samples where `AbilityBonusSelectors` next
-- to them is `true` and the character is complete. Reporting every false field would therefore
-- announce two permanent phantom requirements that no amount of play can satisfy, on every
-- character, forever. They are skipped, and this paragraph is why - so that the next reader
-- who sees two obviously-relevant booleans being ignored does not put them back.
--
-- `SkillProficiencySelectors` is the one observed changing from false to true across the
-- capture as the player made choices, which is what confirms the aggregates are the real
-- flags.
local CC_SELECTORS = {
    { "AbilitySelectors", T"ability scores" },
    { "AbilityBonusSelectors", T"ability bonuses" },
    { "SkillProficiencySelectors", T"skills" },
    { "SkillExpertiseSelectors", T"expertise" },
    { "SpellSelectors", T"spells" },
    { "PassiveSelectors", T"features" },
    { "EquipmentSelectors", T"equipment" },
}

--- What is still unchosen, and whether that is what is stopping the screen.
---
--- Returns lines rather than one sentence, because the caller decides: the summary key reads
--- them all, and the completion watcher speaks only the verdict.
function M.ccBlockers(rec)
    local out = {}
    if type(rec) ~= "table" then return out end
    local done = rec.IsCharacterCompleteExceptName
    if done == nil then return out end

    -- The game's own sentence about the appearance, where it has one. Said verbatim and
    -- first: it is the only blocker that names a specific thing rather than a category.
    local appearance = opt(rec.AppearanceValidationError)
    if appearance ~= nil then out[#out + 1] = appearance end

    local val = type(rec.Validity) == "userdata"
                and soft(function() return rec.Validity:GetAllProperties() end) or nil
    if type(val) == "table" then
        local missing = {}
        for _, set in ipairs({ { "ClassSelectors", T"Class" },
                               { "RacialSelectors", T"Race" } }) do
            local o = val[set[1]]
            local p = type(o) == "userdata"
                      and soft(function() return o:GetAllProperties() end) or nil
            if type(p) == "table" then
                for _, s in ipairs(CC_SELECTORS) do
                    if p[s[1]] == false then missing[#missing + 1] = set[2] .. " " .. s[2] end
                end
            end
        end
        if #missing > 0 then
            out[#out + 1] = T"Still to choose: " .. table.concat(missing, ", ")
        end
        if val.SameOriginSelectedByMultiplePlayers == false then
            out[#out + 1] = T"Another player has taken this origin"
        end
        -- Only once the rest is settled. Before the name page is reached the name is empty
        -- and invalid by definition, and saying so at every step is noise about a box the
        -- player cannot even reach yet.
        if done == true and val.Name == false then
            out[#out + 1] = T"The name is not accepted"
        end
    end

    if done == true then
        out[#out + 1] = T"Everything is chosen. Y goes on to the name"
    elseif #out == 0 then
        -- Incomplete, and `Validity` said nothing about why. Better than silence: the player
        -- still needs to know the button is not going to work.
        out[#out + 1] = T"The choices are not finished"
    end
    return out
end

-- Books, notes and letters -------------------------------------------------------------
--
-- The one screen in the game whose whole content is a single property, and which was silent
-- for exactly that reason. `Mods/MainUI/GUI/Pages/Book_c.xaml` is nine tenths page-turning
-- animation and one line that matters:
--
--     <ls:LSBook x:Name="BookMain" Text="{Binding BookFullText}" .../>
--
-- `ls.LSBook` lays the text out into pages itself, so the widget tree holds no strings at
-- all - a walk of it finds an empty box - and the text is not paginated in the model either:
-- `BookFullText` is the whole thing, however many pages the game draws it across. Which means
-- a reader does not have to turn pages to read a book, and does not have to know how.
--
-- The record carries the rest of what is worth saying: `SourceItem` is the item the book was
-- opened from, and its `Name` is the title; `BookType`, `Edition` and `IllustrationNames`
-- are there and say nothing a listener wants.
--
-- Larian's line breaks are `<br>`, singly between the lines of a list and doubled between
-- paragraphs. Both are reading units - a list item is one, and so is a signature - so the
-- text is split on every one of them rather than on the doubles.

M.BOOK_WIDGETS = { Book_c = true, Book = true }

--- The book as lines to read one at a time.
local function bookParagraphs(text)
    if type(text) ~= "string" or text == "" then return nil end
    local out = {}
    for piece in (text .. "<br>"):gmatch("(.-)<[Bb][Rr]%s*/?>") do
        local s = unmarkup(piece)
        if type(s) == "string" and s ~= "" then
            -- A paragraph longer than a breath is cut at a sentence end. 600 bytes is about
            -- 300 Cyrillic letters, which is where a single utterance stops being something
            -- a listener can hold and starts being something they have to replay.
            while #s > 600 do
                local cut = nil
                for p in s:gmatch("()[%.%!%?%…]%s") do
                    if p > 600 then break end
                    cut = p
                end
                if cut == nil then break end
                out[#out + 1] = s:sub(1, cut)
                s = (s:sub(cut + 1):gsub("^%s+", ""))
            end
            if s ~= "" then out[#out + 1] = s end
        end
    end
    if #out == 0 then return nil end
    return out
end
M.bookParagraphs = bookParagraphs

--- What the book is called, taken from the item it was opened from.
local function bookTitle(d)
    local v = d.SourceItem
    if type(v) ~= "userdata" then return nil end
    local p = soft(function() return v:GetAllProperties() end)
    if type(p) ~= "table" then return nil end
    local n = loca(str(p.Name))
    if type(n) ~= "string" or n == "" or n:find("^h%x") or n:find("^ls::") then return nil end
    return n
end

--- The title and then the text, as the review cursor walks them.
function M.bookLines(node)
    local d = dataOf(node)
    if type(d) ~= "table" then return nil end
    local paras = bookParagraphs(str(d.BookFullText))
    if paras == nil then return nil end
    local title = bookTitle(d)
    local out = {}
    if title ~= nil then out[1] = title end
    for i = 1, #paras do out[#out + 1] = paras[i] end
    return out, title
end

M.bookKey = nil

--- An open book takes the pass whole.
---
--- Not because it is urgent the way a roll is, but because while one is up there is nothing
--- else on the screen and nothing else the buttons do. The first paragraph is read with the
--- title, and the rest is under the review cursor - which is also why the text is *not* read
--- out in one utterance: a book is several minutes of speech, and a listener needs to stop,
--- go back a paragraph, and hear one again.
function M.bookTick(ws)
    local node = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.BOOK_WIDGETS[str(w.name)] then node = w.node break end
    end
    if node == nil then
        M.bookKey = nil
        return false
    end

    local lines, title = M.bookLines(node)
    if lines == nil then return false end
    -- The keys belong to the book while it is open: PageUp and PageDown walk its paragraphs
    -- and not the barrels standing around the character.
    M.screenUp = true

    local key = tostring(title) .. "|" .. #lines .. "|" .. tostring(lines[#lines])
    if key == M.bookKey then return true end
    M.bookKey = key

    M.lines, M.linesFrom = lines, "book"
    local start = (title ~= nil) and 2 or 1
    M.cursor = start
    -- Quoted rather than after a colon: half the titles in this game have a colon of their
    -- own, and «Книга: Талис: прорицание без магии» is a stutter a listener has to unpick.
    local head = (title ~= nil) and (T"Book: " .. title) or T"Note"
    local rest = #lines - start
    if rest > 0 then head = head .. string.format(T", %s more", M.plural(rest, "paragraph")) end
    _P("[pad] book: " .. tostring(title) .. ", " .. #lines .. " lines")
    say(head .. ". " .. tostring(lines[start]))
    return true
end

-- The character panel: what you carry, what you wear, what is on you ------------------
--
-- `CharacterPanel_c` is what the quick menu opens, and it is three screens at once: a shared
-- inventory, a paperdoll of what is worn, and a character sheet on five tabs (Инвентарь,
-- Характеристики, Ответные действия, Умения, Показатели).
--
-- Nothing in the grid is text. Measured with the panel open: **1422 records of the shape
-- `{Index, Object}`** and not one string among them - a cell is a slot number and a game
-- object, and every word about the item is on that object:
--
--     Name / Description   loca handles       Count            Rarity     ItemType
--     Equipped             NotEquipped        IsEquipment      IsNew      IsStolen
--     IsStoryItem  IsWare  Gold  TradePrice   CampSupplies     IsContainer NewItemsInside
--     Stats.Weight.Value   Stats.ArmorClass.Value (-1 when it does not apply)
--     Stats.Range.Value    IsMartial  IsRanged  IsVersatile    EntityUUID
--
-- The cell control is an `ls.LSEntityObject` named `CellRoot`, it is focusable, its own text
-- is empty and `dataOf` finds nothing on it - the context is inherited, exactly as on the
-- level-up screen, so `dataBehind` is what reaches it and `rowAt` gives the position.
--
-- A party member's bag is an `Expander` whose header is an `ls.LSToggleButton` named
-- `ExpanderButton`, which is the same shape the save-game list uses - and that is why the
-- layer announced «Гейл, группа сохранений, развёрнуто, 1 из 3» over an inventory.
--
-- The characters are named `ResStr_1732220843`, a runtime string reference and not a loca
-- handle, so `Ext.Loca` cannot translate it; the header's `Title` node carries the readable
-- name, which is what `titleUnder` already finds.
--
-- Statuses are the one thing the interface will not give up: `StatusEffects` on the record is
-- a collection `GetAllProperties` refuses to open. The client ECS hands them over plainly -
-- `Ext.Entity.Get(uuid).StatusContainer.Statuses` is a map of handle to status name, and the
-- name is a stats id whose `DisplayName` is the word to say.

M.CHARACTER_PANELS = {
    CharacterPanel_c = true, CharacterPanel = true,
}

-- Screens whose rows are models rather than text. The record reader runs on these and
-- nowhere else - it is cheap but not free, and on a screen whose focus reads fine it would
-- only be a chance to say something worse.
M.RECORD_SCREENS = {
    CharacterLevelUp_c = true, CharacterLevelUp = true,
    CharacterRespec_c = true, CharacterFullRespec_c = true,
    CharacterPanel_c = true, CharacterPanel = true,
    -- Character creation picks the first spells a character will ever have, and it picked them
    -- in silence. It builds that page out of the same controls a level-up does: the focus lands
    -- on `spellButton` inside an `ItemsControl chosenSpells`, which is the ancestry `rowAt` was
    -- written against, one screen earlier in the game than anybody thought to look.
    --
    -- The rest of the screen is untouched, and not by care taken here - every other tab focuses
    -- a control named `base` that says its own value, so `text` is never nil on them and the
    -- record reader is never reached. Only the spell grid ever asks.
    CharacterCreation_c = true, CharacterCreation = true,
}

local RARITY_RU = {
    Uncommon = T"uncommon", Rare = T"rare", VeryRare = T"very rare",
    Legendary = T"legendary", Divine = T"divine", Unique = T"unique",
}

-- What kind of thing an item is, and where that answer comes from.
--
-- Not from `ItemType` alone, which is what the first build did and which is wrong in a way a
-- listener cannot correct for: a shovel carries `ItemType = Scroll`, and «Лопата, свиток» is
-- worse than «Лопата». What is reliable is `EquipmentSlotType` - the slot an item goes in -
-- for anything wearable, and a short list of `ItemType` values for the rest. Where neither is
-- certain, nothing is said; the name is doing the work anyway.
--
-- Measured over 41 distinct items in a real party's bags.
local SLOTKIND_RU = {
    MeleeMainHand = T"weapon", MeleeOffHand = T"weapon",
    RangedMainHand = T"ranged weapon", RangedOffHand = T"ranged weapon",
    Helmet = T"helmet", Breast = T"chest", Cloak = T"cloak", Gloves = T"gloves",
    Boots = T"boots", Amulet = T"amulet", Ring = T"ring", Ring2 = T"ring",
    Underwear = T"underwear", MusicalInstrument = T"instrument",
    VanityBody = T"vanity", VanityBoots = T"vanity",
}

local ITEMKIND_RU = {
    Container = T"container", Tool = T"tool", Book = T"book", Shield = T"shield",
    Consumable = T"consumable",
}

-- The slots of the paperdoll, as the model names them. `SlotType` is the same word in the
-- character's `Equipment` map and on the control the cursor lands on, so one table serves
-- both the "what am I wearing" list and the row under the cursor.
local SLOT_RU = {
    Helmet = T"helmet", Breast = T"chest", Cloak = T"cloak", Gloves = T"gloves",
    Boots = T"boots", Amulet = T"amulet", Ring = T"ring", Ring2 = T"second ring",
    Underwear = T"underwear", MeleeMainHand = T"melee, main hand",
    MeleeOffHand = T"melee, off hand",
    RangedMainHand = T"ranged, main hand",
    RangedOffHand = T"ranged, off hand",
    LightSource = T"light source", MusicalInstrument = T"instrument",
    VanityBody = T"vanity clothes", VanityBoots = T"vanity boots",
}

--- A number said the way a listener takes it: one decimal, and a comma for the point.
local function num1(v)
    local n = tonumber(str(v))
    if n == nil then return nil end
    if math.abs(n - math.floor(n + 0.5)) < 0.05 then return tostring(math.floor(n + 0.5)) end
    return (string.format("%.1f", n):gsub("%.", ","))
end

--- What one item is. `obj` is the properties table of an `Object`, not the userdata.
---
--- Short is what the cursor says while it moves - a name and the handful of facts that change
--- a decision at a glance. The rest (what it is for, what it weighs, what it is worth, what
--- it does in a fight) is the "tell me more" key, because a player walking forty slots wants
--- forty short lines and not forty paragraphs.
local function itemLine(obj, short, noKind)
    if type(obj) ~= "table" then return nil end
    local name = loca(str(obj.Name))
    if type(name) ~= "string" or name == "" or name:find("^h%x") or name:find("^ls::") then
        name = nil
    end
    if name == nil then return nil end

    local parts = { name }
    local count = tonumber(str(obj.Count))
    if count ~= nil and count > 1 then parts[#parts + 1] = "×" .. math.floor(count) end
    if str(obj.Equipped) ~= "NotEquipped" and str(obj.Equipped) ~= "nil" then
        parts[#parts + 1] = T"equipped"
    end
    if obj.IsNew == true then parts[#parts + 1] = T"new" end
    if obj.IsStolen == true then parts[#parts + 1] = T"stolen" end
    local rare = RARITY_RU[str(obj.Rarity)]
    if rare ~= nil then parts[#parts + 1] = rare end
    if obj.IsStoryItem == true then parts[#parts + 1] = T"story item" end
    -- A shield is a shield before it is a thing worn in the off hand, so ItemType wins where
    -- it is one of the certain ones; otherwise the slot says it, and where neither does,
    -- nothing is said.
    local kind = ITEMKIND_RU[str(obj.ItemType)] or SLOTKIND_RU[str(obj.EquipmentSlotType)]
    if str(obj.ItemType) == "Consumable" and str(obj.UseType) == "Potion" then
        kind = T"potion"
    end
    if kind ~= nil and not noKind then parts[#parts + 1] = kind end
    -- A bag with something unread in it is worth opening, and nothing else says so.
    if obj.NewItemsInside == true then parts[#parts + 1] = T"new inside" end
    local supplies = tonumber(str(obj.CampSupplies))
    if supplies ~= nil and supplies > 0 then
        parts[#parts + 1] = T"supplies " .. math.floor(supplies)
    end
    if short then return table.concat(parts, ", ") end

    -- The numbers, and only the ones that apply: the model uses -1 for "not this kind of
    -- thing", so an armour class of -1 on a keyring must not be read out as a number.
    local ac = tonumber(str(obj["Stats.ArmorClass.Value"]))
    if ac == nil and type(obj.Stats) == "userdata" then
        local st = soft(function() return obj.Stats:GetAllProperties() end)
        if type(st) == "table" then
            if type(st.ArmorClass) == "userdata" then
                local a = soft(function() return st.ArmorClass:GetAllProperties() end)
                ac = a and tonumber(str(a.Value)) or nil
            end
            if type(st.Weight) == "userdata" then
                local w = soft(function() return st.Weight:GetAllProperties() end)
                local wv = w and num1(w.Value) or nil
                if wv ~= nil and wv ~= "0" then parts[#parts + 1] = T"weight " .. wv end
            end
            if type(st.Range) == "userdata" then
                local r = soft(function() return st.Range:GetAllProperties() end)
                local rv = r and tonumber(str(r.Value)) or nil
                if rv ~= nil and rv > 0 then
                    parts[#parts + 1] = T"range " .. math.floor(rv + 0.5) .. T" m"
                end
            end
        end
    end
    if ac ~= nil and ac > 0 then parts[#parts + 1] = T"armour class " .. math.floor(ac + 0.5) end
    if obj.IsMartial == true then parts[#parts + 1] = T"martial" end
    if obj.IsVersatile == true then parts[#parts + 1] = T"versatile" end
    local gold = tonumber(str(obj.Gold))
    if gold ~= nil and gold > 0 then parts[#parts + 1] = T"price " .. math.floor(gold) end

    local why = unmarkup(loca(str(obj.Description)))
    if type(why) == "string" and why ~= "" and not why:find("^h%x") and not why:find("^ls::") then
        return table.concat(parts, ", ") .. ". " .. why
    end
    return table.concat(parts, ", ")
end
M.itemLine = itemLine

--- The properties of an item held on a record, whichever field it arrived in.
local function itemProps(rec, field)
    local v = rec[field]
    if type(v) ~= "userdata" then return nil end
    local p = soft(function() return v:GetAllProperties() end)
    if type(p) == "table" then return p end
    return nil
end

--- One equipment slot: which slot it is, and what is in it.
---
--- The empty ones matter as much as the full: a player who cannot see the paperdoll has no
--- other way to learn that they have been walking around with no boots on.
local function slotLine(rec, short, key)
    -- `key` is the name the caller already knows this slot by, and it wins. `SlotType` is an
    -- enum and does not always survive being turned into a string: the light-source slot came
    -- back as the word "Max", which is what an out-of-range enum stringifies to, and the
    -- paperdoll announced «Max, пусто».
    local slot = SLOT_RU[str(key)] or SLOT_RU[str(rec.SlotType)] or loca(str(rec.SlotType))
    if type(slot) ~= "string" or slot == "" or slot == "nil" or slot == "Max" then slot = nil end
    -- The slot has already said what kind of thing goes in it, so the item does not repeat
    -- it: «нагрудник, Простая мантия, надето» and not «…, надето, нагрудник».
    local item = itemProps(rec, "Item")
    local what = item and itemLine(item, short, slot ~= nil) or nil
    if what == nil then
        if slot == nil then return nil end
        return slot .. T", empty"
    end
    if slot == nil then return what end
    return slot .. ", " .. what
end
M.slotLine = slotLine

--- The states on a character, out of the entity rather than out of the interface.
---
--- `StatusEffects` on the view model is a collection `GetAllProperties` will not open, so the
--- panel is a dead end for this and the ECS is not: `StatusContainer.Statuses` maps an entity
--- handle to a status name, and the name is a stats id whose `DisplayName` is the word.
---
--- The engine's own bookkeeping is filtered out. A save carries things like
--- `PLAYER_BONUSES_EASYMODE`, which is the difficulty setting wearing a status's clothes, and
--- reading it out as a condition would be worse than saying nothing.
function M.statusLines(uuid)
    local ent = nil
    if type(uuid) == "string" and uuid ~= "" and uuid ~= "nil" then
        ent = soft(Ext.Entity.Get, uuid)
    end
    if ent == nil then ent = soft(function() return Ext.Entity.GetLocalPlayer() end) end
    if ent == nil then return nil end
    local container = soft(function() return ent.StatusContainer end)
    if container == nil then return nil end
    local list = soft(function() return container.Statuses end)
    if list == nil then return nil end

    local out, seen = {}, {}
    for _, name in pairs(list) do
        local id = str(name)
        if id ~= "" and id ~= "nil" and not seen[id] and #out < 24 then
            seen[id] = true
            local e = soft(Ext.Stats.Get, id)
            local said = e and loca(str(soft(function() return e.DisplayName end)):match("^([^;]+)") or "") or nil
            if type(said) ~= "string" or said == "" or said:find("^h%x") or said:find("^ls::") then
                said = nil
            end
            -- Only what the game would show a sighted player. An id with no display name of
            -- its own is engine bookkeeping - the difficulty bonus, a script flag - and is
            -- not a condition anybody is in.
            if said ~= nil then out[#out + 1] = said end
        end
    end
    if #out == 0 then return nil end
    return out
end

--- Everything the panel knows about the character it is showing.
local function selectedCharacter(widgetNode)
    local vm = dataOf(widgetNode)
    if type(vm) ~= "table" or type(vm.CurrentPlayer) ~= "userdata" then return nil end
    local cp = soft(function() return vm.CurrentPlayer:GetAllProperties() end)
    if type(cp) ~= "table" or type(cp.SelectedCharacter) ~= "userdata" then return nil end
    local sc = soft(function() return cp.SelectedCharacter:GetAllProperties() end)
    if type(sc) ~= "table" then return nil end
    return sc, cp
end

--- What is worn, slot by slot, empty ones included.
function M.equipLines(widgetNode)
    local sc = selectedCharacter(widgetNode)
    if sc == nil or type(sc.Equipment) ~= "userdata" then return nil end
    local eq = soft(function() return sc.Equipment:GetAllProperties() end)
    if type(eq) ~= "table" then return nil end

    -- In the order a person dresses rather than the order the table iterates, which is
    -- arbitrary and would put the boots between the two rings.
    local ORDER = { "MeleeMainHand", "MeleeOffHand", "RangedMainHand", "RangedOffHand",
                    "Helmet", "Breast", "Cloak", "Gloves", "Boots",
                    "Amulet", "Ring", "Ring2", "LightSource", "MusicalInstrument" }
    local out = {}
    for _, key in ipairs(ORDER) do
        if type(eq[key]) == "userdata" then
            local slot = soft(function() return eq[key]:GetAllProperties() end)
            if type(slot) == "table" then
                local line = slotLine(slot, true, key)
                if line ~= nil then out[#out + 1] = line end
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

--- The character the panel is showing, in one line: who, how hurt, how loaded.
function M.characterLine(rec)
    if type(rec) ~= "table" then return nil end
    local parts = {}
    -- Never `Name`: on this panel it is `ResStr_1732220843`, a runtime string reference that
    -- `Ext.Loca` cannot translate. The header's own Title node carries the readable name and
    -- the caller supplies it.
    local st = itemProps(rec, "Stats")
    if st ~= nil then
        local hp = itemProps(st, "Health")
        if hp ~= nil then
            local v, m = tonumber(str(hp.Value)), tonumber(str(hp.Max))
            if v ~= nil and m ~= nil and m > 0 then
                parts[#parts + 1] = T"health " .. math.floor(v) .. T" of " .. math.floor(m)
            end
        end
        local ac = itemProps(st, "ArmorClass")
        local av = ac and tonumber(str(ac.Value)) or nil
        if av ~= nil and av > 0 then parts[#parts + 1] = T"armour class " .. math.floor(av) end
    end
    local enc = itemProps(rec, "EncumbranceStats")
    if enc ~= nil then
        local w, max = num1(enc.CurrentWeight), num1(enc.WeightMaximum)
        if w ~= nil and max ~= nil then parts[#parts + 1] = T"weight " .. w .. T" of " .. max end
        if enc.IsOverEncumbared == true then parts[#parts + 1] = T"overloaded" end
    end
    local inv = itemProps(rec, "Inventory")
    local gold = inv and tonumber(str(inv.Gold)) or nil
    if gold ~= nil and gold > 0 then parts[#parts + 1] = T"gold " .. math.floor(gold) end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

-- What the buttons do here, which is the game answering "how do I put this on".
--
-- `ls:AlignableWrapPanel x:Name="Hints"` holds one control per action the screen offers, every
-- one of them `Visibility="Collapsed"` in the markup and shown by a trigger - so **whichever
-- are visible are exactly the actions available for the thing under the cursor**, and their
-- captions change with it. `ItemActionButton`'s caption is bound through
-- `GetUseActionConverter`, which is the verb for this particular item: «Надеть», «Выпить»,
-- «Использовать». On an equipment slot `ToggleEquipmentSelectorButton` takes its place with
-- «Выбрать»; on a party member's header it is «Вкл/выкл».
--
-- The player's question was exactly this - «я не понимаю как надевать предметы» - and the
-- answer was on screen the whole time, as a row of icons with a word beside each.
--
-- The buttons are named from a fixed table and not from the player's bindings. `InputEvents`
-- on the model does map an event to a physical button - `UIToggleCharacterOverview` to
-- `ButtonY`, `UICallAllies` to `ButtonX` - but the interface's own four (`UIAccept`,
-- `UICancel`, `UICreate`, `UIMessageBoxY`) are not in that table at all, and BG3 does not let
-- the face buttons be remapped in menus. Anything not in the table is said as its caption
-- alone rather than with a button that might be wrong.
local HINT_BUTTON = {
    UIAccept = "A", UICancel = "B", UICreate = "X", ContextMenu = "X", UIMessageBoxY = "Y",
}

--- Does this screen ask for `UIShowInfo` itself?
---
--- The game declares where the button belongs, so the layer follows the declaration instead
--- of keeping a list of screens. A screen that wants it puts a button on the strip with
--- `BoundEvent="UIShowInfo"` and `Command="ls:UIWidget.ToggleTooltipOnUIElementCommand"`,
--- pointed at the focused element - character creation does it twice in `CCLib_c.xaml`, and
--- twenty XAML files do it altogether. That is the game saying "here, this button means tell
--- me about the selected thing", which is the same question the details key answers.
---
--- Where the screen does not ask for it, the button is left alone and does whatever the game
--- does with it. Out in the world that is `ShowWorldTooltips`, the highlight of everything
--- interactable nearby, and §F13 records taking that away as a real loss.
---
--- Names are not matched: the button is `ToggleTooltips` in character creation, `TooltipBtn`
--- on one screen, `SplitScreenDetailsBtn` on another. Only the event is stable.
---
--- Run once per screen, not per press. Inside an input handler the property reads this needs
--- are degraded and every node looks like it carries nothing (§9 rule 2), so the answer is
--- worked out on the tick that notices the screen and remembered until the screen changes.
--- Running out of budget answers "no", which leaves the button with the game - the safe way
--- round for a guess.
local function showInfoBound(node)
    local found, budget, seen = false, 4000, {}
    local function rec(o, d)
        if o == nil or found or budget <= 0 or d > 14 then return end
        -- The visual and logical trees overlap, so without this the same branch is walked
        -- over and over and the budget is gone long before the button strip. Character
        -- creation is 2147 nodes and hides `ToggleTooltips` at depth 9.
        local id = tostring(o)
        if seen[id] then return end
        seen[id] = true
        budget = budget - 1
        local p = props(o)
        if p.IsVisible == false then return end
        if str(p.BoundEvent) == "UIShowInfo" then found = true return end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1) end
    end
    rec(node, 0)
    return found
end
M.showInfoBound = showInfoBound

--- The visible hints, as "button — what it does".
---
--- Not on every pass: the bar is a few hundred nodes and the answer only changes when the
--- cursor does, so callers run it on a focus change or on a keypress.
function M.hintLines(node)
    -- Shallow on purpose. `Hints` sits directly under the widget's template root, a few
    -- levels down; searching fourteen deep for it walks the whole inventory on the way and
    -- cost 24 ms, which tripped the reader's own back-off to a quarter of its rate.
    local bar = M.namedNode(node, "Hints", 6)
    if bar == nil then return nil end
    local out, seen = {}, {}
    local function rec(o, d)
        if o == nil or d > 8 or #out >= 8 then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local ev = str(p.BoundEvent)
        if ev ~= "nil" and ev ~= "" then
            local cap = (A.collectText(o, 40, 6) or {})[1]
            if type(cap) == "string" and cap ~= "" and not seen[cap] then
                seen[cap] = true
                local btn = HINT_BUTTON[ev]
                out[#out + 1] = { event = ev, caption = cap,
                                  said = btn and (btn .. " — " .. cap) or cap }
            end
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1) end
    end
    rec(bar, 0)
    if #out == 0 then return nil end
    return out
end

--- The verb bound to the accept button right now, which is what the thing under the cursor
--- will do if the player presses A.
function M.acceptHint(node)
    local hints = M.hintLines(node)
    if hints == nil then return nil end
    for i = 1, #hints do
        if hints[i].event == "UIAccept" then return hints[i].caption end
    end
    return nil
end

--- The thing under the cursor at length: what it is for, what it weighs, what it is worth.
---
--- The spoken line is one utterance and has to stay one - a player walking forty slots wants
--- forty short lines, not forty paragraphs - so everything that does not change a decision at
--- a glance lives here, on the key that asks for it.
function M.recordDetails(node)
    local focused = widgetFocus(node)
    if focused == nil then return nil end
    local rec = select(1, rowAt(node, focused)) or dataBehind(focused)
    if type(rec) ~= "table" then return nil end

    local out = {}
    local item = itemProps(rec, "Object") or itemProps(rec, "Item")
    if item ~= nil then
        local long = itemLine(item, false)
        if long ~= nil then
            -- The facts and the prose as two lines, because the review cursor is walked a
            -- line at a time and a paragraph welded to a list of numbers cannot be re-heard
            -- without hearing the numbers again.
            local facts, why = long:match("^(.-)%. (.*)$")
            if facts ~= nil then
                out[#out + 1] = facts
                out[#out + 1] = why
            else
                out[#out + 1] = long
            end
        end
    end
    if #out == 0 then
        local line = recordLine(rec, false)
        if line ~= nil then out[#out + 1] = line end
    end
    -- The cursor is on a party member's header rather than on an item. Their record has no
    -- readable name of its own - it is a `ResStr_` reference - so there is nothing for
    -- `recordLine` to build on, and the question "tell me more about this" means the
    -- character: what is on them, and what they are wearing.
    if #out == 0 and rec.CharacterType ~= nil then
        local who = M.characterSummary(node)
        if who ~= nil then return who end
    end
    -- And what can be done with it, which on this screen is half the question.
    local hints = M.hintLines(node)
    if hints ~= nil then
        for i = 1, #hints do out[#out + 1] = hints[i].said end
    end
    if #out == 0 then return nil end
    return out
end

--- Who the panel is showing, what is on them, and what they are wearing.
function M.characterSummary(node)
    local sc = selectedCharacter(node)
    if sc == nil then return nil end
    local out = {}
    local who = M.characterLine(sc)
    if who ~= nil then out[#out + 1] = who end
    local st = M.statusLines(str(sc.EntityUUID))
    if st ~= nil then out[#out + 1] = T"Conditions: " .. table.concat(st, ", ")
    else out[#out + 1] = T"No conditions" end
    local eq = M.equipLines(node)
    if eq ~= nil then for i = 1, #eq do out[#out + 1] = eq[i] end end
    if #out == 0 then return nil end
    return out
end

--- The panel as lines to walk with the review cursor.
---
--- Same reason as the level-up screen: what is on it is not what is written on it. The
--- ordinary capture is the character sheet's labels and numbers as separate strings and not
--- one item name, because the items are a grid of icons bound to models.
function M.panelLines(node)
    local out, seen = {}, {}
    -- The key is separate from the line because two party members carry the same things and
    -- the rows are numbered: deduplicating on the text alone deleted «1. Брелок» from the
    -- second bag because the first had one, and that bag then began at «5.».
    local function add(s, key)
        if type(s) ~= "string" or s == "" then return end
        key = key or s
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = s
    end

    local marks = landmarks(node, 2000)
    local strip = marks.tabs or marks.strip
    if strip ~= nil then
        local items, sel = tabItems(strip)
        if sel ~= nil and #items > 1 then
            add(items[sel].text .. ", " .. sel .. T" of " .. #items)
        end
    end

    -- What the buttons do, first: on a screen nobody can see, "what can I even press here"
    -- comes before anything the screen contains.
    local hints = M.hintLines(node)
    if hints ~= nil then
        for i = 1, #hints do add(hints[i].said) end
    end

    local sc = selectedCharacter(node)
    if sc ~= nil then
        local who = M.characterLine(sc)
        if who ~= nil then add(who) end
        local st = M.statusLines(str(sc.EntityUUID))
        if st ~= nil then add(T"Conditions: " .. table.concat(st, ", ")) end
    end

    local eq = M.equipLines(node)
    if eq ~= nil then
        add(T"Equipment: " .. #eq)
        for i = 1, #eq do add(eq[i]) end
    end

    -- Then the bags, in the order the panel draws them, each led by whose it is. The owner is
    -- read off the `Expander` and carried down - not off its `ExpanderButton`, because that
    -- one is a sibling of the list and setting a local there is lost by the time the walk
    -- reaches it, which is how every bag came out called «Сумка».
    local left = { n = 20000 }
    local function rec(o, d, owner)
        if o == nil or d > 26 or left.n <= 0 then return end
        left.n = left.n - 1
        local p = props(o)
        if p.IsVisible == false then return end
        local cls = select(1, A.splitToString(A.realType(o)))
        if A.NO_TEXT[cls] then return end
        if cls:find("Expander", 1, true) then
            local name = titleUnder(o)
            if name ~= nil then owner = name end
        end
        if cls:find("ListBox", 1, true) and not cls:find("Item", 1, true) then
            local ch, cn = A.kids(o)
            local rows = {}
            for i = 1, cn do
                local kp = props(ch[i])
                if kp.ActualWidth == nil and kp.IsVisible == nil then
                    local item = itemProps(kp, "Object")
                    local line = item and itemLine(item, true) or nil
                    if line ~= nil then rows[#rows + 1] = #rows + 1 .. ". " .. line end
                end
            end
            if #rows > 0 then
                local who = owner or T"Bag"
                add(who .. ": " .. M.plural(#rows, "item"), who .. "|head")
                for i = 1, #rows do add(rows[i], who .. "|" .. i) end
            end
            return
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1, owner) end
    end
    rec(node, 0, nil)

    -- And the screen's own words last: the sheet's labels and numbers are worth having, they
    -- are simply not what the panel is for. A cap of its own, because the panel is far bigger
    -- than the default budget and the ability scores sit past it.
    local info = visibleScan(node, 6000, 120)
    for i = 1, #info.texts do add(info.texts[i]) end

    if #out == 0 then return nil end
    return out
end

-- Radial menus ----------------------------------------------------------------------
--
-- Two of them, and the pad opens both: a bumper raises `ActionRadials` (the hotbar as three
-- pages of a wheel, the bumpers turning the pages) and a trigger raises `shortcutsMenu` (the
-- character sheet, the spellbook, resting, the camp, waypoints, quicksave and quickload).
-- Neither can be read the way a list is.
--
--   ls.UIWidget ActionRadials
--     Grid MainHotbarListHolder > ListBox HotBarList
--       ListBoxItem            one per page; the one with the focus is the page in play
--         ls.PagedList > Canvas > ls.PageView > Grid radialRoot
--           ls.Radial HotBarRadial   SelectedIndex, -1 while the stick is centred
--             Canvas PART_ContentHolder
--               ls.LSRadialListItem  one per slot; its DataContext is the action -
--                                    Name (a loca handle), IconName, MainCost, SpellType…
--     StackPanel ActionButton        the panel describing whatever is pointed at
--
--   ls.UIWidget shortcutsMenu
--     ls.Radial MenuRadial       SelectedIndex, and the pointed item carries IsSelected
--       ls.LSRadialListItem ShortCutCharacterSheet / LongRestItem / WaypointsItem / …
--     StackPanel shortCutInfo    ActionTitle, Description, ExtraInfo
--     StackPanel SaveLoadErrors  SaveError, LoadError - why saving is refused right now
--
-- What makes them readable at all is that `SelectedIndex` is the stick: it is 0-based, it
-- matches the item marked IsSelected (measured: selIdx=11 against the twelfth item), and it
-- returns to -1 the moment the stick is let go. So the announcement follows the index, and
-- the resting state says nothing rather than repeating itself.

M.RADIAL_WIDGETS = { ActionRadials = T"Radial menu", shortcutsMenu = T"Quick menu" }

-- The action economy, as the model spells it.
local RADIAL_COST = {
    Action = T"action", BonusAction = T"bonus action",
    Movement = T"movement", ReactionActionPoint = T"reaction",
}

--- The wheel the stick is turning.
---
--- `ActionRadials` holds one per page and only the focused page answers to the stick, so the
--- page is decided by the focus of the ListBoxItem around it - overwritten at each one rather
--- than inherited, because IsKeyboardFocusWithin is set along the whole path from the root
--- and would otherwise make every page look current.
local function findRadial(node)
    local best, bestPage, page, pages = nil, nil, 0, 0
    local function rec(o, depth, current)
        if o == nil or depth > 16 then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local cls = select(1, A.splitToString(A.realType(o)))
        -- `pages` is a key, not a number to say out loud. Measured 2026-08-06 with the wheel
        -- open: the tree holds **384** `ls.Radial` nodes and every one of them carries
        -- `SelectedIndex`, so no test on the node tells the page the player is on from the 383
        -- they are not. The count changes when the page does, which is all the key needs; what
        -- it is not is a page number, and it used to be announced as one.
        if cls:find("Radial", 1, true) and not cls:find("RadialListItem", 1, true) then
            pages = pages + 1
            if best == nil or (current and bestPage ~= true) then
                best, bestPage, page = o, current, pages
            end
            return                      -- never descend into the slots from here
        end
        if cls:find("ListBoxItem", 1, true) or cls:find("PageView", 1, true) then
            current = (p.IsKeyboardFocusWithin == true) or (p.IsFocused == true)
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1, current) end
    end
    rec(node, 0, false)
    return best, page, pages
end
M.findRadial = findRadial

--- The slots of a wheel, in order.
local function radialItems(radial)
    local holder = nil
    local function find(o, d)
        if o == nil or holder ~= nil or d > 5 then return end
        local p = props(o)
        if str(p.Name) == "PART_ContentHolder" then holder = o return end
        local ch, cn = A.kids(o)
        for i = 1, cn do find(ch[i], d + 1) end
    end
    find(radial, 0)
    if holder == nil then return {} end

    local out = {}
    local ch, cn = A.kids(holder)
    for i = 1, cn do
        local cls = select(1, A.splitToString(A.realType(ch[i])))
        if cls:find("RadialListItem", 1, true) then out[#out + 1] = ch[i] end
    end
    return out
end
M.radialItems = radialItems

--- What one slot is, from the model behind it.
---
--- The name is a localisation handle on the item's own data context - the visual slot is an
--- icon and nothing else, exactly like a save row.
local function radialSlot(item)
    if item == nil then return nil end
    local p = props(item)
    local rec = nil
    local dc = p.DataContext
    if type(dc) == "userdata" then
        local dp = soft(function() return dc:GetAllProperties() end)
        if type(dp) == "table" then rec = dp end
    end
    if rec == nil then return nil end

    -- The action is not on the slot, it is one level inside it. Measured 2026-08-06 with the
    -- wheel held open: the slot's own record carries `SlotType`, `SlotIndex`, `CanUse` and a
    -- `Content` - and **no `Name` at all**. Everything worth saying is on `Content`, including
    -- `PrototypeID`, which is the stats id itself, so no matching by name is needed:
    --
    --     Content.PrototypeID = Shout_Rage      Content.Name = hd0473bcf…  (the display name)
    --     Content.MainCost = BonusAction        Content.IconName = Action_Barbarian_Rage
    --     Content.PassiveName = NonLethal       on a passive slot instead
    --
    -- The layer looked for `rec.Name`, which has never existed, so a slot was announced by
    -- whatever the panel beside the wheel happened to say and nothing else.
    local content = nil
    if type(rec.Content) == "userdata" then
        content = soft(function() return rec.Content:GetAllProperties() end)
    end
    if type(content) ~= "table" then content = {} end

    local name = loca(content.Name or rec.Name)
    if type(name) ~= "string" or name == "" or name:find("^h%x") then name = nil end
    local parts = {}
    if name ~= nil then parts[#parts + 1] = name end

    -- Why it cannot be used, before what it does: in a fight that is the difference between a
    -- slot worth hearing out and one to move past.
    if rec.CanUse == false then parts[#parts + 1] = T"unavailable" end

    -- What it does. The facts already carry the cost, so the wheel's own one-word version is
    -- only used when there is no stats entry behind the slot.
    local id = str(content.PrototypeID)
    if id == "" or id == "nil" then id = nil end
    if id == nil then id = M.spellIdFor(str(content.Name or rec.Name)) end

    local facts = id ~= nil and M.spellFacts(id) or nil
    if facts == nil then
        local passive = str(content.PassiveName)
        if passive ~= "" and passive ~= "nil" then
            id = passive
            facts = T"passive feature"
        end
    end
    if facts ~= nil then
        parts[#parts + 1] = facts
    else
        local cost = RADIAL_COST[str(content.MainCost or rec.MainCost)]
        if cost ~= nil then parts[#parts + 1] = cost end
    end

    if type(rec.Count) == "number" and rec.Count > 1 then
        parts[#parts + 1] = rec.Count .. T" pcs"
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", "), rec, id
end
M.radialSlot = radialSlot

--- The panel beside the wheel: the name of what is pointed at, its description, and why it
--- cannot be used. `shortcutsMenu` names these; `ActionRadials` calls its own ActionButton.
local RADIAL_INFO = { shortCutInfo = "info", ActionTitle = "title", Description = "desc",
                      ExtraInfo = "extra", SaveLoadErrors = "errors",
                      ActionButtonDescription = "desc", RadialActionErrorMessage = "error",
                      AdditionalErrors = "errors", UpcastInfo = "extra" }

local function radialInfo(widget)
    local out = {}
    local function rec(o, depth)
        if o == nil or depth > 8 or #out > 6 then return end
        local p = props(o)
        if p.IsVisible == false then return end
        local key = RADIAL_INFO[str(p.Name)]
        if key ~= nil then
            for _, s in ipairs(A.collectText(o, 60, 6)) do
                if out[#out] ~= s then out[#out + 1] = s end
            end
            return
        end
        local cls = select(1, A.splitToString(A.realType(o)))
        if cls:find("Radial", 1, true) and not cls:find("RadialListItem", 1, true) then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(widget, 0)
    return out
end
M.radialInfo = radialInfo

--- Where the stick points, and on what.
function M.radialState(widget)
    local radial, page, pages = findRadial(widget)
    if radial == nil then return nil end
    local p = props(radial)
    local idx = tonumber(p.SelectedIndex)
    local items = radialItems(radial)
    local st = { page = page, pages = pages, count = #items,
                 index = (idx ~= nil and idx >= 0) and (idx + 1) or nil }
    if st.index ~= nil and items[st.index] ~= nil then
        st.text, st.rec, st.spell = radialSlot(items[st.index])
    end
    -- The panel is the other half of the answer, and for the shortcut wheel it is the only
    -- one: its slots carry no record, only a name like ShortCutCharacterSheet.
    st.info = radialInfo(widget)
    if st.text == nil and st.info[1] ~= nil then st.text = st.info[1] end
    return st
end

M.radialKey = nil

--- Say the wheel as it turns: the page when it changes, the slot when the stick moves.
function M.radialTick(ws)
    local widget, name = nil, nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.RADIAL_WIDGETS[str(w.name)] then
            widget, name = w.node, str(w.name)
            break
        end
    end
    if widget == nil then
        if M.radialKey ~= nil then
            M.radialKey = nil
            -- Coming back out of a wheel, whatever is underneath has to name itself again.
            M.lastFocus, M.saveKey, M.lastScreen = nil, nil, nil
        end
        return false
    end

    local st = M.radialState(widget)
    if st == nil then return true end
    -- Under the review cursor: the game's own prose about the spell first, then whatever the
    -- panel beside the wheel says. The spoken line has to stay short enough to hear between two
    -- turns of the stick, so the long form lives on PageUp and PageDown instead of in it.
    local lines = st.info
    if st.spell ~= nil then
        local sl = M.spellLines(st.spell)
        if sl ~= nil then
            lines = {}
            for i = 1, #sl do lines[#lines + 1] = sl[i] end
            for i = 1, #st.info do lines[#lines + 1] = st.info[i] end
        end
    end
    M.lines, M.linesFrom = lines, "screen"

    local pageKey = name .. "|" .. tostring(st.page) .. "|" .. tostring(st.count)
    if pageKey ~= M.radialPage then
        M.radialPage = pageKey
        local parts = { M.RADIAL_WIDGETS[name] }
        -- No page number. See findRadial: the number that used to be said here counted 384
        -- controls the player has no way to be on.
        if st.count > 0 then parts[#parts + 1] = M.plural(st.count, "entry") end
        pend(table.concat(parts, ", "))
    end

    -- Nothing under the stick: the wheel is at rest and has already said where it is.
    local key = pageKey .. "|" .. tostring(st.index) .. "|" .. tostring(st.text)
    if st.index == nil or st.text == nil then
        M.radialKey = key
        flush()
        return true
    end
    if key ~= M.radialKey then
        M.radialKey = key
        local line = st.text
        if st.count > 1 then line = line .. ", " .. st.index .. T" of " .. st.count end
        _P("[pad] radial -> " .. line)
        pend(line)
    end
    flush()
    return true
end

-- The slot under the d-pad ------------------------------------------------------------
--
-- A panel now announces itself and can be read end to end, and that is still not looting. The
-- player opens a rucksack, hears "Контейнер, 12 строк", moves the d-pad - and nothing. What is
-- missing is not the text, which was all spoken on opening; it is **which** of it the game has
-- highlighted now.
--
-- There is no Noesis focus to follow in a controller panel, so the selection lives on the slot
-- itself. The dialogue answer list above shows the shape the game uses for exactly this:
-- `ls.LSListBoxItem IsSelected=true` among siblings that are all false. The wheel shows the
-- other shape, `SelectedIndex` on the control. Both are looked for, because the panel is not
-- required to pick the same one, and which answered is written to the log so the next panel
-- costs no guessing.
--
-- Cost is the reason this is on a timer rather than on every pass: the walk is the same one
-- that measured 12 ms over the container's 138 nodes, and a d-pad press does not need
-- answering sixty times a second.
M.SLOT_FLAGS = { "IsSelected", "IsCurrent", "IsHighlighted", "IsActive" }
M.SLOT_MS = 120
M.slotKey = nil
M.slotPanel = nil
M.slotAt = 0
M.slotState = nil
M.slotItems = nil       -- what the open container holds, from the ECS
M.slotItemsAt = nil

--- What was in the container a moment ago and is not now, by name.
---
--- Taking something is the one event in looting that makes a sound and no words: the game
--- plays a clink, the item is gone from the panel, and a player who cannot see the inventory
--- has no way to know what they just picked up. Compared by name rather than by entity,
--- because a stack that shrinks is the same entity with a different count.
local function itemGone(was, now)
    if was == nil or now == nil or was.items == nil or now.items == nil then return nil end
    local have = {}
    for i = 1, #now.items do
        local n = now.items[i].name
        if n ~= nil then have[n] = (have[n] or 0) + 1 end
    end
    for i = 1, #was.items do
        local n = was.items[i].name
        if n ~= nil then
            if (have[n] or 0) > 0 then have[n] = have[n] - 1 else return n end
        end
    end
    return nil
end
M.itemGone = itemGone

--- The selected slot inside a panel: which one, out of how many, and what it says.
---
--- Down the focus chain, not across the tree. Searching the panel for a marked slot was the
--- first attempt and it cannot work here: the container's tree carries **3037** nodes claiming
--- a selection-shaped property, and any budget that survives a frame runs out among the
--- chrome, hundreds of nodes above the items. The chain is twenty-two levels long and costs
--- one child scan each.
---
--- The last link is a node with `IsFocused` and no text of its own, so the name is looked for
--- by climbing back up: the nearest ancestor that says anything is the slot. And the position
--- is taken from the widest level on the chain - among two hundred nodes of layout, the one
--- with eleven siblings is the row of items, and its index is the one that moves.
function M.slotFind(node)
    local chain, cur, guard = {}, node, 0
    while cur ~= nil and guard < 40 do
        guard = guard + 1
        local ch, cn = A.kids(cur)
        local nxt, ni, done = nil, nil, false
        for i = 1, cn do
            local p = props(ch[i])
            if type(p) == "table" then
                if p.IsFocused == true then nxt, ni, done = ch[i], i, true break end
                if nxt == nil and p.IsKeyboardFocusWithin == true then nxt, ni = ch[i], i end
            end
        end
        if nxt == nil then break end
        chain[#chain + 1] = { node = nxt, index = ni, count = cn }
        if done then break end
        cur = nxt
    end
    if #chain == 0 then return nil end

    -- The deepest level with more than one sibling, not the widest one. Measured on an opened
    -- pouch: the chain runs 1/2 2/6 1/4 1/6 1/2 2/4 1/2 1/1 3/11 … 1/1 1/3, and pressing the
    -- d-pad moved only the **last** of those - 1/3, 2/3, 3/3. The eleven-sibling level nine
    -- deep never moved at all; it is layout. So the widest level was exactly the wrong pick.
    local sig, pos = {}, nil
    for i = 1, #chain do
        sig[#sig + 1] = chain[i].index .. "/" .. chain[i].count
    end
    for i = #chain, 1, -1 do
        if chain[i].count > 1 then pos = chain[i] break end
    end
    pos = pos or chain[#chain]

    -- Climbing back up for the words, and stopping at the first level that has any.
    --
    -- Up to the widest level and no further. That level is the row of items - eleven siblings
    -- among two hundred nodes of layout - so its subtree is the slot and nothing but; one step
    -- above it is the whole panel, and reading the panel back on every d-pad press is exactly
    -- what the review keys already do better.
    --
    -- The budget is the second argument, the *node* count, and the first attempt passed ten -
    -- which is less than a slot is made of, so the search came back empty from a subtree that
    -- had the name in it all along.
    local texts, from = nil, 1
    for i = 1, #chain do if chain[i] == pos then from = i break end end
    for i = #chain, from, -1 do
        local info = visibleScan(chain[i].node, 400, 8)
        if info ~= nil and #info.texts > 0 then texts = info.texts break end
    end
    texts = texts or {}

    -- A slot is an icon, a stack count and a name, in no dependable order. The longest string
    -- is the one being listened for; the numbers ride behind it.
    local text = nil
    for i = 1, #texts do
        if text == nil or #texts[i] > #text then text = texts[i] end
    end
    return { sig = table.concat(sig, " "), index = pos.index, count = pos.count,
             texts = texts, text = text, depth = #chain, how = "focus" }
end

-- Panels whose slots are read the same way but which must **not** join `PANEL_NAMES`.
--
-- The character sheet holds the player's own inventory and the slot reader never looked at it,
-- so the sheet answered with tab names, the weight and nothing else: 1451 nodes, eight strings,
-- and every item on it an icon.
--
-- A second table rather than an entry in the first, and that is the whole care here.
-- `PANEL_NAMES` also decides who owns the reader's pass and whether the review keys leave the
-- world scanner - and unlike a container, the character sheet already claims a Noesis focus of
-- its own, which is read today and works. Putting it there would trade a reading that works for
-- one still to be proven.
M.SLOT_PANELS = { CharacterPanel_c = true }

-- Widgets nobody has taught the layer about yet ------------------------------------
--
-- Two whole classes of thing turned out to be unread - the tutorial cards, and the dice rolls
-- with their results - and they share the shape that makes them hard to chase: each is up for a
-- moment, in the middle of play, and by the time anyone can ask what the thing was called it is
-- gone again. Asking the player to reproduce one on demand is asking them to fail a check on
-- purpose.
--
-- So every widget the game raises is written down the first time it is ever seen, with whatever
-- text it had, into a file that outlives the session. The next roll answers the question by
-- itself, with nobody watching at the moment it happens.

M.WIDGET_FILE = "A11y/widgets.json"
M.WIDGET_TRIES = 5          -- how many passes a name gets to produce its words

M.widgetSeen = nil

function M.widgetWatch(ws)
    if M.widgetSeen == nil then
        M.widgetSeen = {}
        local body = soft(function() return Ext.IO.LoadFile(M.WIDGET_FILE) end)
        if type(body) == "string" and #body > 0 then
            local t = soft(function() return Ext.Json.Parse(body) end)
            if type(t) == "table" then M.widgetSeen = t end
        end
    end

    local fresh = false
    for i = 1, #ws do
        local w = ws[i]
        if w.visible ~= false then
            local name = str(w.name)
            local rec = M.widgetSeen[name]
            -- A card is often drawn a frame before its words arrive, so an empty first sighting
            -- is not the answer. It gets a few more passes and then stops costing anything -
            -- without the cap this would rescan every wordless HUD badge forever.
            if rec == nil or ((rec.texts == nil or #rec.texts == 0) and
                              (tonumber(rec.tries) or 0) < M.WIDGET_TRIES) then
                local info = soft(function() return visibleScan(w.node, 300, 20) end)
                M.widgetSeen[name] = {
                    texts = info and info.texts or {},
                    nodes = info and info.nodes or 0,
                    tries = ((rec and tonumber(rec.tries)) or 0) + 1,
                }
                fresh = true
            end
        end
    end

    if fresh then
        local body = soft(function()
            return Ext.Json.Stringify(M.widgetSeen, { Beautify = true, MaxDepth = 6 })
        end)
        if body ~= nil then soft(function() Ext.IO.SaveFile(M.WIDGET_FILE, body) end) end
    end
    return fresh
end

--- Say the slot as the d-pad moves it.
function M.slotTick(ws)
    local panel = nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        local n = str(w.name)
        if w.visible ~= false and (M.PANEL_NAMES[n] or M.SLOT_PANELS[n]) then panel = w break end
    end
    if panel == nil then
        if M.slotPanel ~= nil then
            -- Out of the panel and back to the world: whatever is underneath has to name
            -- itself again, the same way it does on leaving a wheel.
            M.slotPanel, M.slotKey, M.slotState = nil, nil, nil
            M.lastFocus, M.lastScreen = nil, nil
        end
        return false
    end

    local t = now()
    if (t - M.slotAt) < M.SLOT_MS then return false end
    M.slotAt = t

    local pname = str(panel.name)
    local st = soft(function() return M.slotFind(panel.node) end)
    M.slotState = st
    if st == nil then return false end
    local first = (M.slotPanel ~= pname)

    -- The contents come first, and before the "has anything changed" test, because taking an
    -- item is a change the widget need not show at all: the clink plays, the panel keeps the
    -- same shape, and the only evidence is that the container is one item lighter.
    --
    -- The name is not in the panel either - the slot is an icon over a stack count - so both
    -- the announcement and this comparison come from Nav.openContainer.
    local nav, took = _G.Nav, nil
    if nav ~= nil and (first or M.slotItemsAt == nil or (t - M.slotItemsAt) > 400) then
        local was = M.slotItems
        M.slotItems = soft(function()
            -- Whose list this is. See SLOT_PANELS: the sheet is about the character, and asking
            -- the world for the nearest open container while a sheet is up answers with a crate.
            if M.SLOT_PANELS[pname] then return nav.myInventory() end
            return nav.openContainer()
        end)
        M.slotItemsAt = t
        if not first then took = itemGone(was, M.slotItems) end
    end

    -- The whole chain, not just the slot's own index: a panel can move the selection at any
    -- level of it - a column, a tab, a row - and every one of those is a move the player made
    -- and must hear about.
    local key = pname .. "|" .. st.sig .. "|" .. tostring(st.text)
    if key == M.slotKey and took == nil then return false end
    M.slotPanel, M.slotKey = pname, key

    local label = nil
    local c = M.slotItems
    if c ~= nil and c.items ~= nil and c.items[st.index] ~= nil then
        -- The index is a position in a grid; the list is what the ECS holds. On a container
        -- panel those line up, because the panel *is* the container. On the character sheet the
        -- grid is one of several - tabs, equipment, filters, the camp stash - so the join is
        -- trusted only when the row is exactly as long as the inventory.
        --
        -- Naming the wrong item is worse than naming none. The player cannot see the mistake and
        -- will act on it, and a layer that is confidently wrong is the one failure this whole
        -- thing exists to remove.
        if not M.SLOT_PANELS[pname] or st.count == #c.items then
            label = c.items[st.index].name
        end
    end
    -- A slot past the end of the contents is an empty square, and saying so keeps the d-pad
    -- audible: silence at the edge of a grid is indistinguishable from a layer that stopped.
    label = label or st.text or T"empty"

    -- Kept for calibration, not for the player. Whether the widget's slot index really lines up
    -- with the order the ECS hands the inventory back in is a claim about a grid nobody here can
    -- see, and it has to be checked against what the game highlights rather than assumed. The
    -- console is ANSI, so the names cannot be printed - they are read out of this instead.
    M.slotLast = { panel = pname, sig = st.sig, index = st.index, count = st.count,
                   label = label, widget = st.text, ecs = c and #c.items or nil,
                   names = (function()
                       if c == nil or c.items == nil then return nil end
                       local n = {}
                       for i = 1, #c.items do n[i] = c.items[i].name end
                       return n
                   end)() }
    -- And a short history of them. Calibrating the join means comparing a *sequence* of d-pad
    -- presses against what the game highlighted, and reading one value per round trip would cost
    -- the player a press and a wait for each. Twelve is enough to see whether the index walks.
    --
    -- The **whole chain**, not the level this pass happened to pick. The first calibration
    -- recorded only the chosen level and answered nothing: the rows came back 4, 47, 2 and 19
    -- long while the player walked a ten-item inventory, which proves the pick is wrong and says
    -- nothing about which level is right. With every level written down, the one that steps 1, 2,
    -- 3 as the d-pad moves is visible in a single sitting instead of one guess per round trip.
    M.slotSeen = M.slotSeen or {}
    M.slotSeen[#M.slotSeen + 1] = { i = st.index, n = st.count, label = label,
                                    widget = st.text, panel = pname, sig = st.sig }
    while #M.slotSeen > 12 do table.remove(M.slotSeen, 1) end

    _P("[pad] slot " .. st.sig .. " [" .. tostring(st.index) .. "/" .. tostring(st.count) ..
       "] (ecs " .. tostring(c and #c.items or "-") .. ")" ..
       (took and " took" or ""))

    -- Taken is said whatever else happened, including on the pass that opened the panel: it is
    -- the one thing here the player cannot find out any other way.
    if took ~= nil then pend(T"Taken: " .. took) end
    -- The pass that opens the panel says the panel, not the slot: the title and the line count
    -- are what the player needs first, and the selection has not moved yet. Recorded silently
    -- so the first press of the d-pad is heard as a change.
    if not first and label ~= nil then
        local line = label
        if st.count > 1 then line = line .. ", " .. st.index .. T" of " .. st.count end
        pend(line)
    end
    return flush()
end

-- Lines nobody is saying to us -----------------------------------------------------
--
-- A companion remarks on something as you walk past it, a guard shouts across a room, somebody
-- barks in a fight. All of it is subtitled on screen, and none of it was ever read: the
-- dialogue reader only runs while `Dialogue_c` is up, and none of this is that. For a player
-- whose game is in English and whose language is not, this is the half of the writing that was
-- simply missing.
--
-- Measured 2026-08-06, and it is not in the tree at all - `OverheadInfo_c` walks 67 nodes and
-- carries no strings. The line is on the shared data context that every widget hangs off:
--
--     CurrentSpeaker            who is talking
--     CurrentSubtitle           the line itself, already rendered
--     CurrentSubtitleDuration   how long it will be up
--
-- A record rather than a tree, which makes this cheap, exact and language-independent - the
-- same shape the tutorial bank and the roll panel turned out to have.

M.lastSubtitle = nil

--- The shared data context, taken off whichever widget is nearest.
---
--- Every widget hangs off the same one, so the first that answers is as good as any; the test
--- is that the field is there at all, because a widget with its own local context would answer
--- with something else entirely.
local function uiData(ws)
    for i = 1, #ws do
        local p = props(ws[i].node)
        local dc = p ~= nil and p.DataContext or nil
        if type(dc) == "userdata" then
            local d = soft(function() return dc:GetAllProperties() end)
            if type(d) == "table" and d.CurrentSubtitle ~= nil then return d end
        end
    end
    return nil
end
M.uiData = uiData

function M.subtitleTick(ws)
    -- The conversation belongs to the dialogue reader, and this record carries its lines too.
    -- Reading both would say every line of every dialogue twice.
    --
    -- Two tests, not one. The flag is what the dialogue reader last decided; the widget is what
    -- is on screen now. The box blinks out for a pass on some transitions, and one pass is all
    -- it takes to say a line the dialogue reader is about to say again.
    if M.inDialogue then M.lastSubtitle = nil return false end
    for i = 1, #ws do
        if ws[i].visible ~= false and str(ws[i].name):find("Dialogue", 1, true) then
            M.lastSubtitle = nil
            return false
        end
    end

    local d = uiData(ws)
    if d == nil then return false end
    local line = str(d.CurrentSubtitle)
    if line == "" or line == "nil" then
        M.lastSubtitle = nil
        return false
    end
    if line == M.lastSubtitle then return false end
    M.lastSubtitle = line

    local who = str(d.CurrentSpeaker)
    local what = unmarkup(line) or line
    if who ~= "" and who ~= "nil" then what = who .. ". " .. what end
    _P("[pad] subtitle: " .. what)
    -- Behind whatever is being said rather than over it. Somebody talking in the world is news,
    -- not an answer to a question the player just asked, and cutting off a row readout to
    -- deliver a passing remark is how the last round of this went wrong.
    say(what, false)
    return true
end

-- Dialogue -------------------------------------------------------------------------
--
-- The one thing that has to work for the game to be playable at all, and it turned out to
-- be readable straight off the widget - which retires the §E8 dead end, where the server's
-- dialogue manager gave the right number of answer nodes but their text could not be pulled
-- out of the proxied userdata.
--
--   ls.UIWidget Dialogue_c
--     Run "Лаэзель:"                             the speaker
--     Run "Не сейчас. Нам нужно попасть в рубку." the line
--     ls.LSListBox answerList
--       ls.LSListBoxItem IsSelected=true   → "Кто ты и почему ты мне помогаешь?"
--       ls.LSListBoxItem IsSelected=false  → "Трудно удержаться от вопросов…"
--       ls.LSListBoxItem IsSelected=false  → "Уйти."
--     ls.LSButton SelectButton / DialogueHistoryButton / SkipDialoguePrompt
--
-- IsSelected on the answer items is what makes moving through them announceable.

-- Fragments the template leaves in the tree: an update marker, the two debug captions, the
-- engine version, and the pieces a skill-check line is assembled from.
local DIALOGUE_NOISE = {
    ["[ForceUpdate]"] = true, ["%"] = true, ["."] = true, [".."] = true,
    ["DIALOG:"] = true, ["CONTEXT:"] = true,
}

-- Branches of the dialogue widget that are not the spoken line: the answers (read
-- separately), the buttons under the box, the trade notice that stays in the tree while
-- hidden, and the two debug captions.
local DIALOGUE_SKIP = {
    ButtonsContainer = true, TradeNotification = true, SkipDialoguePrompt = true,
    TooltipHolder = true, DialogueFilename = true, DialogueContext = true,
    StopListeningButton = true,
    -- The echo of the answer just chosen ("Выбранный ответ: …"), which belongs to the
    -- history rather than to what is being said now.
    AnswerSelected = true,
    -- Button captions ("Выбрать", "История диалогов", "Пропустить").
    ContentString = true,
}

-- This node's own ToString is the whole line, and its children are the same line split into
-- speaker and text - so taking both gives every line twice.
local DIALOGUE_COMBINED = { TextBodyContainer = true }

-- The captions of the buttons under the box. `DIALOGUE_SKIP` catches them by node name where
-- they are on a node with a name, and "Продолжить" is the one that gets through: it arrives as
-- a fragment of its own and is joined onto the end of nearly every line, which is the phrase
-- the player kept hearing appear out of nowhere and which broke the scene every time.
--
-- Dropped from the **line** only, and never from the answers - "Продолжить." is a legitimate
-- answer, the one that carries a conversation forward, so putting it in `DIALOGUE_NOISE` would
-- blank out the option the player is being asked to choose.
--
-- The captions themselves come from a11y-lang, which resolves the game's own handles for
-- them: written down in one language they matched in one language, and on an English game
-- every line ended in "Continue" again.
local function isDialogueButton(s)
    if Lang == nil then return false end
    return Lang.gset("dialogueButtons")[s] == true
end

local function dialogueNoise(s)
    if DIALOGUE_NOISE[s] then return true end
    if s:find("^DIALOG:") or s:find("^CONTEXT:") then return true end
    if s:find("^v%d+%.%d+") then return true end
    if s:find("^%s*%%?%s*$") then return true end
    return false
end

--- Visible text of a subtree in reading order, optionally skipping one branch.
---
--- Visibility is not pruned here the way it is elsewhere: the dialogue box hangs its lines
--- under a BackgroundDialogue that is itself marked invisible while its children are not, so
--- pruning on the parent would throw the whole conversation away.
local function textsOf(root, skip, cap)
    local out, seen, visited = {}, {}, {}
    skip = skip or {}
    local function rec(o, depth)
        if o == nil or #out >= (cap or 24) or depth > 24 then return end
        local id = tostring(o)
        if visited[id] or skip[id] then return end
        visited[id] = true
        local p = props(o)
        local _, label = A.splitToString(A.realType(o))
        for _, s in ipairs(A.strings(p.Text, label)) do
            if A.looksLikeText(s) then
                s = loca(s:gsub("^%s+", ""):gsub("%s+$", ""))
                if not seen[s] and not dialogueNoise(s) then
                    seen[s] = true
                    out[#out + 1] = s
                end
            end
        end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1) end
    end
    rec(root, 0)
    return out
end
M.textsOf = textsOf

--- The conversation as it stands: who is talking, what was said, and the answers on offer.
---
--- One pass over the widget. Three passes (find the landmarks, read the answers, read the
--- line) cost 13 ms and drove the reader's own throttle down to 1 Hz, which is useless for
--- following a conversation - so everything is collected in a single descent, with the
--- answers filled in while inside the answer list and the line outside it.
function M.dialogue()
    local ws = findWidgets()
    local node = nil
    for i = 1, #ws do
        if ws[i].visible ~= false and tostring(ws[i].name):find("Dialogue", 1, true) then
            node = ws[i].node
        end
    end
    if node == nil then return nil end

    local out = { answers = {}, selected = 0 }
    local said, visited = {}, {}
    local saidSeen = {}
    -- The strict reading, alongside the broad one. Measured 2026-08-06 by dumping the whole box
    -- with every node named: the line and the speaker have nodes of their own -
    --
    --   BodyAndAnswersContainer > DialogueContainer > TextBodyContainer > speakerName
    --
    -- - so the line can be taken from where it lives instead of collected from the whole widget
    -- and filtered afterwards. That is what finally gets rid of "Продолжить" on the end of every
    -- line: a button caption is not under `TextBodyContainer`, whatever language it is in.
    --
    -- Both are collected because the strict one is only known to be right for the shape that was
    -- measured. If it comes back empty the broad reading is used exactly as before, so a box
    -- built differently still speaks rather than going silent.
    local bodyParts, bodySeen = {}, {}
    local speakerParts, speakerSeen = {}, {}

    -- Deduplication is per destination, not global. Sharing one set let a line collected
    -- first swallow the identical text of an answer, and the answers came out blank.
    local function take(s, into, seen)
        if not A.looksLikeText(s) then return end
        s = loca(s:gsub("^%s+", ""):gsub("%s+$", ""))
        if dialogueNoise(s) or seen[s] then return end
        seen[s] = true
        into[#into + 1] = s
    end

    local function rec(o, depth, inAnswers, current, inBody, inSpeaker)
        -- The answers sit deep: the text of one is a Run at depth 28 under a span inside a
        -- wrap panel inside the list item. A cap of 24 cut every one of them off and the
        -- options came out blank.
        if o == nil or depth > 40 or #said > 20 then return end
        local id = tostring(o)
        if visited[id] then return end
        visited[id] = true

        local p = props(o)
        local name = str(p.Name)
        if DIALOGUE_SKIP[name] then return end

        local cls, label = A.splitToString(A.realType(o))
        if name == "answerList" then inAnswers = true end
        if name == "TextBodyContainer" then inBody = true end
        if name == "speakerName" then inSpeaker = true end
        if inAnswers and current == nil and cls:find("ListBoxItem", 1, true) then
            current = { parts = {}, seen = {}, selected = p.IsSelected == true }
            out.answers[#out.answers + 1] = current
            if current.selected then out.selected = #out.answers end
        end

        local into = current and current.parts or said
        local seen = current and current.seen or saidSeen
        if not DIALOGUE_COMBINED[name] then
            take(p.Text, into, seen)
            take(label, into, seen)
            -- The speaker branch is tested first: `speakerName` sits *inside*
            -- `TextBodyContainer`, so both flags are true there and the name would otherwise be
            -- collected as part of the line it introduces.
            if current == nil and inSpeaker then
                take(p.Text, speakerParts, speakerSeen)
                take(label, speakerParts, speakerSeen)
            elseif current == nil and inBody then
                take(p.Text, bodyParts, bodySeen)
                take(label, bodyParts, bodySeen)
            end
        end

        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], depth + 1, inAnswers, current, inBody, inSpeaker) end
    end
    rec(node, 0, false, nil, false, false)

    for i = 1, #out.answers do
        out.answers[i].text = table.concat(out.answers[i].parts, ", ")
        out.answers[i].parts, out.answers[i].seen = nil, nil
    end
    if out.answers[#out.answers] ~= nil and out.answers[#out.answers].text == "" then
        table.remove(out.answers)
    end

    -- The same line turns up twice, once split across runs and once whole on the node above
    -- them, so anything contained in another fragment is dropped.
    local function longest(list)
        local keep = {}
        for i = 1, #list do
            local contained = false
            for j = 1, #list do
                if i ~= j and #list[j] > #list[i] and list[j]:find(list[i], 1, true) then
                    contained = true break
                end
            end
            if not contained then keep[#keep + 1] = list[i] end
        end
        return keep
    end

    if #bodyParts > 0 then
        -- The strict reading. Nothing has to be filtered out of it because nothing else was
        -- ever let in: the line is what stands under the node the line lives on.
        if #speakerParts > 0 then
            local who = table.concat(longest(speakerParts), " "):gsub("%s*:%s*$", "")
            if who ~= "" then out.speaker = who end
        end
        out.line = table.concat(longest(bodyParts), " ")
    else
        -- The reading for a box shaped some way that has not been measured. The speaker is
        -- whichever fragment ends in a colon - not necessarily the first, since the box also
        -- carries an echo of the answer just chosen - and the button captions have to be taken
        -- out by name afterwards.
        local rest = {}
        for i = 1, #said do
            local s = said[i]
            if out.speaker == nil and s:find(":%s*$") then
                out.speaker = s:gsub("%s*:%s*$", "")
            else
                rest[#rest + 1] = s
            end
        end
        local keep = longest(rest)
        local spoken = {}
        for i = 1, #keep do
            local bare = keep[i]:gsub("^%s+", ""):gsub("[%s%.]+$", "")
            if not isDialogueButton(bare) then spoken[#spoken + 1] = keep[i] end
        end
        out.line = table.concat(spoken, " ")
    end

    if out.line == "" then out.line = nil end
    return out
end

--- What makes two readings of the box the same line.
---
--- The speaker is not always a fragment of its own. The same sentence came out of the tree
--- three passes running as `speaker="Шэдоухарт"` + line, then as no speaker and
--- `"Шэдоухарт: …"` in one piece, then as the first form again - and keyed on speaker and line
--- separately that is three different lines, so it was announced three times over. Stripping
--- punctuation and case collapses both shapes onto one key: the colon, the trailing full stop
--- and the split all stop mattering.
local function lineKeyOf(speaker, line)
    local s = (tostring(speaker or "") .. " " .. tostring(line or "")):lower()
    return (s:gsub("[%s%p]+", " "):gsub("^ ", ""):gsub(" $", ""))
end
M.lineKeyOf = lineKeyOf

--- Speak the conversation as it changes: the line when it is new, the highlighted answer
--- when it moves. Nothing here is focus-driven - in a session no element is focused at all.
function M.dialogueTick()
    local d = M.dialogue()
    if d == nil then
        if M.inDialogue then
            M.inDialogue = false
            M.lastLine, M.lastAnswer, M.answerSet = nil, nil, nil
            _P("[pad] dialogue ended")
            say(T"Dialogue over")
        end
        return false
    end
    M.inDialogue = true

    -- The answers as they stand, as a set and as a position in it. Keeping the set apart from
    -- the position is the whole fix for answers talking over the line: the game puts the
    -- options up the moment the node is entered and the voice runs on for seconds after that,
    -- so "an option is highlighted" is not the same event as "the player chose to look at it".
    local answerSet = {}
    for i = 1, #d.answers do answerSet[i] = d.answers[i].text end
    local setKey = table.concat(answerSet, "|")
    local here = d.selected > 0 and (d.selected .. "|" .. tostring(answerSet[d.selected])) or nil

    -- An empty speaker is no speaker. It comes out as "" rather than nil when the fragment the
    -- name was in held only the colon, and "" is truthy in Lua - which is how lines got
    -- announced with a full stop in front of them.
    local speaker = d.speaker
    if type(speaker) ~= "string" or speaker == "" then speaker = nil end

    local lineKey = lineKeyOf(speaker, d.line)
    if d.line ~= nil and lineKey ~= M.lastLine then
        M.lastLine = lineKey
        -- Whatever is highlighted at this moment counts as already announced. It was not the
        -- player who put it there.
        M.lastAnswer, M.answerSet = here, setKey
        if #answerSet > 0 then M.lines, M.cursor, M.linesFrom = answerSet, 0, "screen" end
        local what = speaker and (speaker .. ". " .. d.line) or d.line
        _P("[pad] dialogue: " .. what)
        say(what)
        return true
    end

    -- The options arrived after the line - the usual case, and the one that cut the subtitle in
    -- half. Nothing is said here at all.
    --
    -- Saying how many there are was the first attempt and it was wrong twice over: it landed in
    -- the middle of the voice-over, and it answers a question the player can answer themselves
    -- by walking the list, which they have to do anyway to choose. The count now rides on the
    -- announcement of each option instead, where it costs no separate utterance. The options go
    -- under the review cursor here so PageUp and PageDown read them without choosing anything.
    if setKey ~= "" and setKey ~= M.answerSet then
        M.answerSet, M.lastAnswer = setKey, here
        M.lines, M.cursor, M.linesFrom = answerSet, 0, "screen"
        _P("[pad] answers up: " .. tostring(#answerSet))
        return true
    end

    -- Only a move speaks, and a move interrupts: the player asked for this one by pressing a
    -- direction, so it is an answer to them and goes in front of anything still being read.
    if d.selected > 0 and here ~= M.lastAnswer then
        M.lastAnswer = here
        M.cursor = d.selected
        local text = d.answers[d.selected].text
        local where = #answerSet > 1 and (d.selected .. T" of " .. #answerSet) or tostring(d.selected)
        _P("[pad] answer " .. where .. ": " .. text)
        say(where .. ". " .. text)
    end
    return true
end

-- The mod manager, read as data ----------------------------------------------------
--
-- `ModBrowser_c` is 3062 nodes, and through the ordinary review cursor it reads as 210
-- strings: two tab names, a memory counter, then every mod on the page flattened into four
-- unlabelled runs - a title, a download count, a size and a number - and after them a hundred
-- and twenty filter categories. Everything is said and nothing is answerable. Which of those
-- numbers belongs to which mod, which row the cursor is on, whether a mod is already
-- installed: none of it survives being read as a list of strings.
--
-- The screen is MVVM like the save list, so the answer is the same one. Measured 2026-08-07 by
-- dumping the widget with probes/probe-screens.lua:
--
--     Grid accountPanel > accountStateLabel   "Ограниченный доступ: вход не выполнен"
--     ListBox ModList  selIdx=0
--       …ListBoxItem SEL alt=0 > ContentControl ContentHolder    ← where the Noesis focus sits
--       DATA  Name=ImpUI (ImprovedUI)  InstallState=Uninstalled  IsInstalled=false
--             TotalDownloads=11228832  PositiveRating=10202  FileSize=384294  Version=2.1.0.82
--       DATA  …one per mod, thirty of them, in the order of the rows
--     StackPanel BottomButtonsPanel
--       ls.LSButton detailsButton   DATA ControllerInput=ButtonA  IEventID=UIAccept
--       ls.LSButton subscribeButton DATA ControllerInput=ButtonY  IEventID=UIDelete
--     DATA  ActiveTabID=Browse  PageCount=348  InDetailsView=false  IsUpdatingModList=false
--
-- So the row under the cursor is `SelectedIndex`, everything worth saying about it is a
-- record, and which pad button does what is a record too rather than a guess. **No text is
-- taken off this screen at all**, which is why it reads the same in every language - and the
-- filter tree, which is most of what made the flat reading useless, is simply never visited.
--
-- The focus is no help here and that is why following it was not enough: it sits on a
-- `ContentControl` called ContentHolder whose own text is the word "Grid".

M.MOD_SCREENS = { ModBrowser_c = true, ModBrowser = true }

--- Every data child of a node, in the order the rows are in.
---
--- `dataOf` answers with the first one, which is right for a widget that has a model and
--- wrong for a list whose children *are* the models.
local function recordsOf(node)
    local out = {}
    local ch, cn = A.kids(node)
    for i = 1, cn do
        local p = soft(function() return ch[i]:GetAllProperties() end)
        if type(p) == "table" and p.ActualWidth == nil and p.IsVisible == nil then
            out[#out + 1] = p
        end
    end
    return out
end
M.recordsOf = recordsOf

--- "11228832" as something a voice reads rather than spells.
local function bigNumber(n)
    n = tonumber(n)
    if n == nil then return nil end
    local s
    if n >= 1000000 then s = string.format(T"%.1f million", n / 1000000)
    elseif n >= 1000 then s = string.format(T"%d thousand", math.floor(n / 1000))
    else return tostring(math.floor(n)) end
    -- A full stop inside a number is read as the word "point" by a Russian voice.
    local dec = (Lang ~= nil) and Lang.decimal() or "."
    if dec ~= "." then s = s:gsub("%.", dec) end
    return s
end

--- Thousands, not kibibytes: the game's own row says "384 КБ" for 384294 bytes, and a layer
--- that answers "375 КБ" beside it is arguing with the screen the player is standing on.
local function fileSize(n)
    n = tonumber(n)
    if n == nil then return nil end
    if n >= 1000000 then return string.format(T"%d MB", math.floor(n / 1000000 + 0.5)) end
    return string.format(T"%d KB", math.floor(n / 1000 + 0.5))
end

-- What the game calls a pad control, said the way a player names it.
local PAD_NAME = {
    ButtonA = "A", ButtonB = "B", ButtonX = "X", ButtonY = "Y",
}

local function padName(s)
    if s == nil then return nil end
    s = str(s)
    if PAD_NAME[s] ~= nil then return PAD_NAME[s] end
    if s == "LeftShoulder" then return T"left bumper" end
    if s == "RightShoulder" then return T"right bumper" end
    if s == "LeftTrigger" then return T"left trigger" end
    if s == "RightTrigger" then return T"right trigger" end
    if s == "LeftStickPress" then return T"left stick" end
    if s == "RightStickPress" then return T"right stick" end
    return nil
end

--- What the buttons along the bottom would do, from the game's own bindings.
---
--- Each button carries its binding as its data context - `ControllerInput=ButtonA` beside the
--- caption the player can see - so this is the screen answering "what can I press here"
--- itself, with nothing hardcoded and nothing to keep up to date.
function M.modPrompts(node)
    local strip = M.namedNode(node, "BottomButtonsPanel", 8, 3000, true)
    if strip == nil then return {} end
    -- Deduplicated by caption, because `A.kids` hands back the visual children and then the
    -- logical ones without merging them, and a button is in both - which is how the first
    -- build read the whole strip out twice in one breath.
    local out, seen = {}, {}
    local ch, cn = A.kids(strip)
    for i = 1, cn do
        local p = props(ch[i])
        if p.IsVisible ~= false and p.IsEnabled ~= false then
            local text = A.collectText(ch[i], 40, 6)[1]
            if text ~= nil and A.looksLikeText(text) and text ~= "[ForceUpdate]"
               and not seen[text] then
                seen[text] = true
                local d = dataOf(ch[i])
                local button = d and padName(d.ControllerInput) or nil
                out[#out + 1] = button and (text .. T" - " .. button) or text
            end
        end
    end
    return out
end

--- One mod, said the way a player chooses between them.
--- One row of the mod list. `tab` is the screen's own ActiveTabID.
---
--- The two tabs are different screens wearing the same list, and reading them the same way is
--- what made the installed one hard to use. On **Installed** the only question is which mods
--- are on: downloads, rating and file size are facts about choosing a mod, and the choosing was
--- done. Four extra facts per row is not detail, it is four things to listen past on every row
--- while looking for the word that changes.
---
--- Worth knowing where "on" comes from, because there is no text for it anywhere: the state is
--- an `ls:LSCheckBox` named `modEnableCheckBox` bound `IsChecked="{Binding EnabledCurrent}"`,
--- and its whole template is one `Image`. A sighted player sees a tick; the tree carries not a
--- word. Same for the update: an `Image` shown by a trigger on `VersionState == "Older"`.
--- (`Mods/ModBrowser/GUI/Pages/ModBrowserInstalled_c.xaml`, read out of Game.pak 2026-08-08.)
function M.modLine(rec, index, count, tab)
    local installed = (tab == "Installed")
    local parts = { str(rec.Name) }

    -- First after the name, and by itself. On the installed tab "installed," in front of it was
    -- a word that is true of every row there and pushed the one that is not further back.
    if installed then
        parts[#parts + 1] = (rec.EnabledCurrent == true) and T"on" or T"off"
    elseif rec.IsInstalled == true then
        parts[#parts + 1] = (rec.EnabledCurrent == true) and T"installed, on" or T"installed, off"
    else
        parts[#parts + 1] = T"not installed"
    end

    -- The game draws this as a second icon and never says it. It belongs on the installed tab,
    -- where it is the other thing a player is looking down the list for.
    if str(rec.VersionState) == "Older" then parts[#parts + 1] = T"update available" end
    if rec.IsDeprecated == true then parts[#parts + 1] = T"deprecated" end

    if not installed then
        local d = bigNumber(rec.TotalDownloads)
        if d ~= nil then parts[#parts + 1] = string.format(T"%s downloads", d) end
        local sz = fileSize(rec.FileSize)
        if sz ~= nil then parts[#parts + 1] = sz end
        local r = tonumber(rec.PositiveRating)
        if r ~= nil and r > 0 then parts[#parts + 1] = string.format(T"rating %d", r) end
    end

    if rec.Version ~= nil then parts[#parts + 1] = T"version " .. str(rec.Version) end
    if count ~= nil and count > 1 and index ~= nil then
        parts[#parts + 1] = index .. T" of " .. count
    end
    return table.concat(parts, ", ")
end

--- The screen as it stands: which tab, which row, and what the account is allowed to do.
function M.modState(node)
    -- One walk for both, pruned to what is on display. This runs on every pass of the reader
    -- while the browse list is up, so what it does not do matters as much as what it does: an
    -- unpruned pair of walks measured 14 ms against a 16 ms frame, which is the shape of every
    -- performance mistake this layer has made.
    local nodes = M.namedNodes(node, { "ModList", "accountStateLabel" }, 10, 3000, true)
    local list = nodes.ModList
    if list == nil then return nil end
    local scr = dataOf(node) or {}
    local recs = recordsOf(list)
    local idx = tonumber(props(list).SelectedIndex)
    local index = (idx ~= nil and idx >= 0) and (idx + 1) or nil

    -- The account line is a named node rather than a phrase to recognise: signed out it reads
    -- "limited access", signed in it is empty and the name sits beside it. Either way it is
    -- the difference between browsing and being able to install anything, and it is the one
    -- thing on this screen a player has to be told without asking.
    local account = nil
    local label = nodes.accountStateLabel
    if label ~= nil then
        local t = A.collectText(label, 20, 4)[1]
        if t ~= nil and A.looksLikeText(t) and t ~= "[ForceUpdate]" then account = t end
    end

    -- How many of them are on. Counted here because the answer is the whole reason the installed
    -- tab exists, and stepping seven rows to work it out is not an answer - "3 мода, включено 2"
    -- says before the first press whether anything needs doing at all.
    local on = 0
    for i = 1, #recs do
        if recs[i] ~= nil and recs[i].EnabledCurrent == true then on = on + 1 end
    end

    return {
        tab = str(scr.ActiveTabID),
        pages = tonumber(scr.PageCount),
        details = scr.InDetailsView == true,
        updating = scr.IsUpdatingModList == true,
        count = #recs,
        enabled = on,
        index = index,
        rec = index and recs[index] or nil,
        account = account,
    }
end

-- The card of one mod ---------------------------------------------------------------
--
-- Pressing A on a row opens a card, and the description a player actually chooses on is only
-- there. It is not in the list's model - that carries a name, a size, two counters and an
-- install state and nothing to read - and it is not fetched until the card is opened.
--
-- Measured 2026-08-07 on the card of "Extra encounters and Minibosses", by walking the widget
-- for models and then for text, because the first walk found nine models and a description in
-- none of them. The card renders its text instead, and every field of it hangs off a **named**
-- node, which is as good as a model for our purposes and just as language-independent:
--
--     SelectedModName      Extra encounters and Minibosses
--     authorLabel          Автор: rellamod
--     versionValue         2.0.0.62          versionHint       Версия
--     lastUpdatedValue     21/2/2026 18:48   originalUploadValue  13/11/2024 18:25
--     tagsList             models with Name= …, ten of them
--     modDescription       the whole description, 5037 bytes, in one string
--
-- So the description is the same problem as a book and gets the same answer: one property
-- holding all of it, cut into paragraphs, walked with the review cursor. A card is minutes of
-- speech and a listener has to be able to stop and go back.

--- The description, cut where a listener can breathe.
---
--- The card writes real newlines where a book writes `<br>`, so it is turned into the book's
--- shape and handed to the book's splitter - which already knows to cut a paragraph longer
--- than a breath at a sentence end.
function M.modParagraphs(text)
    if type(text) ~= "string" or text == "" then return nil end
    local paras = bookParagraphs((text:gsub("[\r\n]+", "<br>")))
    if paras == nil then return nil end
    -- Mod pages are written for eyes and rule themselves off with lines of dashes. Read out,
    -- the first thing this card said was twenty-five hyphens; kept in the list, a third of the
    -- paragraphs a player steps through are separators. A paragraph with no letter and no digit
    -- in it - counting any byte outside ASCII as a letter, since `%w` does not - is a rule.
    local out = {}
    for i = 1, #paras do
        if paras[i]:find("[%w\128-\255]") ~= nil then out[#out + 1] = paras[i] end
    end
    if #out == 0 then return nil end
    return out
end

-- Everything the card is made of, found in one walk instead of seven.
local CARD_FIELDS = { "SelectedModName", "authorLabel", "versionValue", "lastUpdatedValue",
                      "originalUploadValue", "enabledLabel", "tagsList", "modDescription" }

--- Which mod the open card is about, cheaply.
---
--- `SelectedModName` sits four levels down, so this is a few dozen nodes - which matters
--- because it runs on every pass while a card is up, and the card itself does not.
function M.modCardName(node)
    local n = M.namedNode(node, "SelectedModName", 5)
    if n == nil then return nil end
    local t = A.collectText(n, 10, 3)[1]
    if t ~= nil and A.looksLikeText(t) then return t end
    return nil
end

--- Everything on the open card. Expensive, and built once per card - see `modCardFor`.
function M.modCard(node)
    -- Visible branches only, and capped. The card's own fields are visible by definition, and
    -- the browse view behind it - list, buttons, filters - is switched off and is most of the
    -- screen: 81 ms of walking on the build that shipped this an hour ago.
    local nodes = M.namedNodes(node, CARD_FIELDS, 16, 3000, true)
    local function textOf(name)
        local n = nodes[name]
        if n == nil then return nil end
        local t = A.collectText(n, 40, 6)[1]
        if t == nil or not A.looksLikeText(t) or t == "[ForceUpdate]" then return nil end
        return t
    end

    local out = {
        name      = textOf("SelectedModName"),
        author    = textOf("authorLabel"),
        version   = textOf("versionValue"),
        updated   = textOf("lastUpdatedValue"),
        published = textOf("originalUploadValue"),
        enabled   = textOf("enabledLabel"),
    }

    local tl = nodes.tagsList
    if tl ~= nil then
        local tags = {}
        for _, r in ipairs(recordsOf(tl)) do
            if r.Name ~= nil then tags[#tags + 1] = str(r.Name) end
        end
        if #tags > 0 then out.tags = tags end
    end

    local d = nodes.modDescription
    if d ~= nil then
        local text = nil
        local p = props(d)
        if type(p.Text) == "string" and p.Text ~= "" then text = p.Text end
        if text == nil then
            -- The string is on a `Run` inside it, and it is the long one.
            for _, s in ipairs(A.collectText(d, 40, 6)) do
                if type(s) == "string" and (text == nil or #s > #text) then text = s end
            end
        end
        out.paras = M.modParagraphs(text)
    end
    if out.name == nil and out.paras == nil then return nil end
    return out
end

--- The head of the card: what it is, who wrote it, and how long the description runs.
function M.modCardHead(card)
    local out = {}
    if card.name ~= nil then out[#out + 1] = card.name end
    if card.author ~= nil then out[#out + 1] = card.author end
    if card.version ~= nil then out[#out + 1] = T"version " .. card.version end
    if card.updated ~= nil then out[#out + 1] = T"updated " .. card.updated end
    if card.published ~= nil then out[#out + 1] = T"published " .. card.published end
    if card.tags ~= nil then out[#out + 1] = T"tags: " .. table.concat(card.tags, ", ") end
    if card.paras ~= nil then out[#out + 1] = M.plural(#card.paras, "paragraph") end
    return out
end

-- The card as built, kept until a different one is opened.
--
-- This is why the first build stuttered: `modCard` ran on every pass of the reader, and every
-- pass was seven walks of a four-thousand-node widget plus a five-kilobyte string cut into
-- paragraphs. A card does not change while it is open, and the name of the mod it is about is
-- forty nodes away - so that is what the pass looks at, and the card is built the once.
M.cardCache = nil

function M.modCardFor(node, name)
    name = name or M.modCardName(node)
    if name == nil then return nil end
    if M.cardCache ~= nil and M.cardCache.name == name then return M.cardCache.card end
    local card = soft(function() return M.modCard(node) end)
    M.cardCache = { name = name, card = card }
    return card
end

--- What the review cursor walks: the page of mods, or the open card.
function M.modLines(node)
    local scr = dataOf(node)
    if type(scr) == "table" and scr.InDetailsView == true then
        local card = M.modCardFor(node)
        if card ~= nil then
            local out = M.modCardHead(card)
            for _, p in ipairs(card.paras or {}) do out[#out + 1] = p end
            if #out > 0 then return out end
        end
    end
    local list = M.namedNode(node, "ModList", 10)
    if list == nil then return nil end
    local recs = recordsOf(list)
    local out = {}
    -- The tab decides what a row is worth saying; `scr` is this screen's own record and is
    -- already in hand.
    local tab = (type(scr) == "table") and str(scr.ActiveTabID) or nil
    for i = 1, #recs do out[#out + 1] = M.modLine(recs[i], i, #recs, tab) end
    return out
end

--- Everything about the mod under the cursor, on demand.
function M.modDetails(node)
    -- With a card open the question is about the mod and not about the page behind it, and
    -- the description is already under the review cursor - so this is the head of the card,
    -- which is the part a listener wants repeated rather than walked. Asked of the screen's
    -- own model before anything is walked, so a card never pays for reading the list.
    local scr = dataOf(node)
    if type(scr) == "table" and scr.InDetailsView == true then
        local card = M.modCardFor(node)
        if card ~= nil then
            local out = M.modCardHead(card)
            if #out > 0 then return out end
        end
    end
    local st = soft(function() return M.modState(node) end)
    if st == nil then return nil end
    local out = {}
    out[#out + 1] = (st.tab == "Installed") and T"Installed" or T"Browse"
    if st.count > 0 then out[#out + 1] = M.plural(st.count, "mod") end
    if st.pages ~= nil and st.pages > 1 then out[#out + 1] = M.plural(st.pages, "page") end
    if st.account ~= nil then out[#out + 1] = st.account end
    if st.rec ~= nil then out[#out + 1] = M.modLine(st.rec, st.index, st.count, st.tab) end
    local prompts = M.modPrompts(node)
    if #prompts > 0 then out[#out + 1] = T"Actions: " .. table.concat(prompts, ", ") end
    return out
end

M.modKey = nil

--- Said when the cursor moves, and once when the screen comes up.
function M.modTick(widget)
    if not M.MOD_SCREENS[str(widget.name)] then
        M.modKey, M.cardCache = nil, nil
        return false
    end

    -- Opening a card does not change the widget, so the review cursor would still be holding
    -- the page of mods while the player is standing in front of a description. Rebuilt on every
    -- change of what is up, which is the only moment it can be wrong.
    local function retakeLines()
        M.lines, M.cursor, M.linesFrom =
            M.linesOf({ name = widget.name, node = widget.node, texts = {} }), 0, "screen"
    end

    -- The screen's own model first, and it is one property read: with a card open the list
    -- behind it has not changed, is not what the player is looking at, and reading it anyway is
    -- what made this stutter.
    local scr = dataOf(widget.node)
    if type(scr) == "table" and scr.IsUpdatingModList == true then return false end

    -- The card, while one is open.
    if type(scr) == "table" and scr.InDetailsView == true then
        local name = M.modCardName(widget.node)
        local key = "card|" .. tostring(name or "-")
        if key == M.modKey then return false end
        M.modKey = key
        local card = M.modCardFor(widget.node, name)
        retakeLines()
        if card == nil then return false end
        for _, s in ipairs(M.modCardHead(card)) do pend(s) end
        -- The first paragraph with the head, the rest under the cursor - a card runs to
        -- minutes of speech and reading it in one breath is the same mistake a book would be.
        if card.paras ~= nil and card.paras[1] ~= nil then pend(card.paras[1]) end
        pend(T"Review with PageUp and PageDown")
        flush()
        return true
    end

    -- No card, so the list is what the player is on and is worth the walk it costs.
    local st = soft(function() return M.modState(widget.node) end)
    if st == nil then return false end

    local rec = st.rec
    local key = tostring(st.tab) .. "|" .. tostring(st.index) .. "|" .. tostring(st.count) ..
                "|" .. (rec ~= nil and (str(rec.Name) .. "|" .. str(rec.InstallState) ..
                                        "|" .. str(rec.EnabledCurrent)) or "-")
    if key == M.modKey then return false end
    local first = (M.modKey == nil)
    -- Coming back out of a card, the cursor has to be handed the list again.
    if M.modKey ~= nil and M.modKey:sub(1, 5) == "card|" then retakeLines() end
    M.modKey = key

    if first then
        local head = { (st.tab == "Installed") and T"Installed" or T"Browse" }
        if st.count > 0 then head[#head + 1] = M.plural(st.count, "mod") end
        -- And how many of them are switched on, which on this tab is the question the screen is
        -- open for. Said only when it is not all of them: "8 модов, включено 8" spends a phrase
        -- to say nothing, while "8 модов, включено 6" is the whole reason to start stepping.
        if st.tab == "Installed" and st.enabled ~= nil and st.count > 0
           and st.enabled < st.count then
            head[#head + 1] = string.format(T"%d on", st.enabled)
        end
        if st.pages ~= nil and st.pages > 1 then head[#head + 1] = M.plural(st.pages, "page") end
        pend(table.concat(head, ", "))
        -- Before the list and not after it: without an account the browser is something to
        -- read and not something to install from, and finding that out at the end of a
        -- paragraph is finding it out too late.
        if st.account ~= nil then pend(st.account) end
    end
    -- The mod ahead of the button strip. The strip is four phrases long and the same four
    -- every time; the row is what the player came for, and putting it last means waiting
    -- through the strip to hear it.
    if rec ~= nil then pend(M.modLine(rec, st.index, st.count, st.tab)) end
    if first then
        local prompts = M.modPrompts(widget.node)
        if #prompts > 0 then pend(T"Actions: " .. table.concat(prompts, ", ")) end
    end
    flush()
    return true
end

-- Form fields ------------------------------------------------------------------------
--
-- A screen that asks to be typed into is a different question from a list: not "which of these
-- am I on" but "what is being asked for, is there anything in it yet, and can I type now". The
-- Larian sign-up screen forced this - four inputs, two checkboxes and a button, none of which
-- the layer said a word about, partly because it was reading the main menu behind them (see
-- `active`) and partly because a text box has no AlternationIndex and so reached no branch.
--
-- Measured on `SignUp_c` 2026-08-07. Every control is named, and every label is the control's
-- own name without its suffix, carrying the game's own words:
--
--     Username         "Имя пользователя*"     UsernameEdit         ls.LSTextBox
--     Email            "Эл. почта*"            EmailEdit            ls.LSTextBox
--     Password         "Пароль*"               PasswordEdit         ls.LSPasswordBox
--     ConfirmPassword  "Подтвердить пароль*"   ConfirmPasswordEdit  ls.LSPasswordBox
--     TermsCheck, SubscribeCheck               ls.LSCheckBox, carrying their own label
--     CreateAccountBtn                         ls.LSButton
--
-- So a label is found by name and never by position, which is what makes this read the same in
-- every language - and it is general rather than a list of this screen's fields, so any screen
-- built the same way reads without being named here.
--
-- **A password is never read out.** Not the characters, not the length: only whether there is
-- something in it. A screen reader speaks aloud, often into a room, and the one thing this
-- layer must not do is say a password back.

M.INPUT_KINDS = {
    LSTextBox = "text", LSPasswordBox = "password", LSCheckBox = "check",
    LSRadioButton = "radio",
}

--- Matched as a substring, not by equality: `ToString` gives `ls.LSTextBox` and the namespace
--- is not always there. `kindOf` above learnt this first; an exact lookup here found nothing at
--- all on the sign-up screen and the whole reader answered nil.
local function inputKind(cls)
    for name, kind in pairs(M.INPUT_KINDS) do
        if cls:find(name, 1, true) then return kind end
    end
    return nil
end

--- The words above a field, taken from where a sighted player reads them.
---
--- The name rule below covers the forms Larian built as forms and nothing else. Every other
--- box in the game is a box with a caption over it and no relationship between the two beyond
--- the layout: `characterName` on the naming page of character creation sits under a
--- `CharacterNameHeader`, `SaveName` under `SubtitleContainer`, and neither name can be
--- derived from the other.
---
--- What they do have in common is the arrangement, and it is the same arrangement in every
--- language, because it is not words: the caption is the nearest thing *before* the field in
--- reading order. So this climbs from the field, and at each level looks back through the
--- siblings the field's branch was reached from, nearest first, taking the first that says
--- anything. On the naming page the first level is a Grid holding a backing rectangle and the
--- box; the second is the StackPanel, where the sibling before is the header.
---
--- Six levels and no more. A caption is close by definition, and past that the walk starts
--- finding the previous *section* of the screen and lending its title to a field it has
--- nothing to do with - which is worse than saying nothing, because the player cannot tell.
local function labelBefore(widgetNode, node, own)
    if not pathTo(widgetNode, node) then return nil end
    local chain = M.focusPath
    for i = #chain - 1, math.max(1, #chain - 6), -1 do
        local parent, kid = chain[i], chain[i + 1]
        local ch, cn = A.kids(parent)
        local idx = nil
        for j = 1, cn do
            if tostring(ch[j]) == tostring(kid) then idx = j break end
        end
        if idx ~= nil then
            for j = idx - 1, 1, -1 do
                local t = A.collectText(ch[j], 40, 6)[1]
                -- Not the field's own content read back as its caption, which is what a box
                -- whose value has been copied into a heading beside it would otherwise give.
                if t ~= nil and A.looksLikeText(t) and t ~= own then return t end
            end
        end
    end
    return nil
end

-- Found once per field and kept until the screen changes. Both routes below are walks - the
-- named one up to 2000 nodes, the positional one a `pathTo` - and the caller runs on every
-- pass of the reader while the cursor sits in the box, which is the whole time the player is
-- typing. A caption does not move while a screen is up.
M.fieldLabels = nil

--- The words beside a field: by name where the screen was built that way, by position
--- otherwise.
local function fieldLabel(widgetNode, name, node, own, screen)
    if M.fieldLabels == nil or M.fieldLabels.screen ~= screen then
        M.fieldLabels = { screen = screen, at = {} }
    end
    local hit = M.fieldLabels.at[name]
    -- `false` is "looked and there is nothing", which has to be remembered as firmly as a
    -- caption or the expensive walk runs again on every pass for exactly the fields that
    -- cost the most to fail at.
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end

    local found = nil
    if type(name) == "string" then
        -- Two naming conventions, both Larian's. A form field is `<Caption>Edit` and its
        -- caption element is `<Caption>`; a captioned box is `<thing>` with a
        -- `<Thing>Header` beside it - `characterName` and `CharacterNameHeader` on the naming
        -- page, which is camelCase for the control and PascalCase for the heading. Neither
        -- can be derived from the other without knowing both, so both are tried.
        local pascal = name:sub(1, 1):upper() .. name:sub(2)
        -- Appended one at a time and never as a constructor with holes in it: three of these
        -- are `match` results and `match` returns nil, and `ipairs` over a table whose first
        -- entry is nil stops immediately. That is §E5 rule 1, written down after it silenced
        -- every field in the game once already.
        local names = {}
        local function want(s) if s ~= nil then names[#names + 1] = s end end
        want(name:match("^(.+)Edit$"))
        want(name:match("^(.+)Input$"))
        want(name:match("^(.+)Field$"))
        want(name .. "Header")
        want(pascal .. "Header")
        want(name .. "Title")
        want(pascal .. "Title")
        for _, candidate in ipairs(names) do
            local n = M.namedNode(widgetNode, candidate, 14, 3000, true)
            if n ~= nil then
                local t = A.collectText(n, 20, 6)[1]
                if t ~= nil and A.looksLikeText(t) and t ~= own then found = t break end
            end
        end
    end
    if found == nil and node ~= nil then found = labelBefore(widgetNode, node, own) end
    M.fieldLabels.at[name] = found or false
    return found
end
-- Reachable from the character-creation reader, which is declared earlier in the file and
-- has to name a box nothing is focused on.
M.fieldLabel = fieldLabel

-- The fields of the open form, in the order they are walked, so a player knows how far down
-- the column they are. Counted once per screen: a form does not grow.
M.formOrder = nil

local function formFields(widgetNode, screen)
    if M.formOrder ~= nil and M.formOrder.screen == screen then return M.formOrder.names end
    -- Deduplicated by name rather than by node identity. `A.kids` hands back the visual
    -- children and then the logical ones, a control is in both, and `tostring` gives two
    -- different addresses for the same element - which is why the first build of this counted
    -- twelve fields on a form of nine, ran out of budget before the last one, and told the
    -- player they were on "5 of 12". Two controls of a form never share a name.
    local names, seen, n = {}, {}, 0
    -- And by node identity as well, which is what the cost turns on rather than the count:
    -- without it the same subtree is descended twice at every level and one pass over this
    -- form measured 86 ms. It is not a complete dedup - two references to one element can
    -- stringify differently - but it catches the common case, which is the whole of the
    -- expense.
    local visited = {}
    local function rec(o, d)
        if o == nil or d > 14 or n >= 6000 then return end
        local ch, cn = A.kids(o)
        for i = 1, cn do
            if n >= 6000 then return end
            local id = tostring(ch[i])
            if visited[id] then goto continue end
            visited[id] = true
            n = n + 1
            local p = props(ch[i])
            if p.IsVisible ~= false then
                local cls = select(1, A.splitToString(A.realType(ch[i])))
                if (inputKind(cls) ~= nil or cls:find("LSButton", 1, true)) and p.Focusable == true then
                    local nm = str(p.Name)
                    if nm ~= "nil" and nm ~= "" and not seen[nm] then
                        seen[nm] = true
                        names[#names + 1] = nm
                    end
                end
                rec(ch[i], d + 1)
            end
            ::continue::
        end
    end
    rec(widgetNode, 0)
    M.formOrder = { screen = screen, names = names }
    return names
end
M.formFields = formFields

M.formSaidTyping = nil

-- What the box will accept, where the game has said so.
--
-- `Mask` is Larian's own restriction on a field and it is set on exactly the boxes where
-- getting it wrong wastes a whole attempt: the save name refuses the characters a filename
-- cannot hold, the sign-up address wants an address, the split-stack box wants a number.
-- Hearing that before typing is the difference between one attempt and three.
local FIELD_MASK = {
    Filename = T"file name", Email = T"email address", Integer = T"number",
}

--- The placeholder a box shows while it is empty, which is the game's own words for what it
--- wants put in it.
---
--- Bound as `noesis:Text.Placeholder`, an attached property, and an attached property is not
--- reliably a key in `GetAllProperties`. So the value is taken and, when it is not there, the
--- template's own `Placeholder` element is asked instead - which is where it is drawn, and is
--- therefore true whichever way the binding is exposed.
local function fieldHint(node, p)
    p = p or props(node)
    local direct = opt(p["Text.Placeholder"]) or opt(p.Placeholder)
    if direct ~= nil then return direct end
    local n = M.namedNode(node, "Placeholder", 6, 200, false)
    if n == nil then return nil end
    local t = A.collectText(n, 20, 6)[1]
    if t ~= nil and A.looksLikeText(t) then return t end
    return nil
end

--- What is actually in the box, which is not on the box.
---
--- `ls.LSTextBox` does not hand back `Text`. Not "returns empty" - the key is absent from
--- `GetAllProperties` altogether, and asking for it by name answers nil as well. Measured
--- 10.08.2026 on the naming page with seven characters typed into it: every other property of
--- the control was there, including `MaxLength`, `CaretIndex`, `SelectionStart` and
--- `SelectedText`, and `Text` was not among them. The echo was reading `p.Text`, getting nil,
--- calling it "" and diffing "" against "" forever, which is why typing was silent.
---
--- The content is in the control's subtree, where the template renders it, and that is where
--- the review cursor has been reading it from all along - which is why PageUp could say the
--- name back while the field reader thought the box was empty. Two readers, two answers, and
--- the one that was wrong was the one being spoken.
---
--- Pruned to what is visible, because an empty box shows its placeholder and a walk that does
--- not prune would hand back the placeholder as the content - so the box would report the
--- words "enter a name" as the name. The placeholder is compared against as well, for the
--- templates that draw it without hiding it.
local function fieldText(node, p)
    local t = p.Text
    if type(t) == "string" then return t end
    local parts = visibleScan(node, 200, 4).texts
    local s = parts[1]
    if type(s) ~= "string" then return "" end
    local hint = fieldHint(node, p)
    if hint ~= nil and s == hint then return "" end
    return s
end

--- Everything a text field is and holds, or nil when the node is not one.
---
--- The one place any of this is read. `fieldLine` says it when the cursor arrives, `editTick`
--- watches it while the player types, and the naming page reads it without a cursor on it at
--- all - three callers that would otherwise each grow their own idea of what a box is.
function M.fieldFacts(node, p)
    if node == nil then return nil end
    p = p or props(node)
    local cls = select(1, A.splitToString(A.realType(node)))
    local kind = inputKind(cls)
    if kind == nil then return nil end
    local text = (kind == "text" or kind == "password") and fieldText(node, p) or ""
    local max = tonumber(str(p.MaxLength))
    if max ~= nil and max <= 0 then max = nil end
    return {
        node = node, kind = kind, name = str(p.Name),
        text = text,
        trimmed = (text:gsub("^%s+", ""):gsub("%s+$", "")),
        empty = (text:gsub("%s", "") == ""),
        enabled = (p.IsEnabled ~= false),
        readOnly = (p.IsReadOnly == true),
        focused = (p.IsFocused == true),
        maxLength = max,
        mask = opt(p.Mask),
        checked = p.IsChecked,
        -- The caret, which this control does expose - and which decides whether a name can be
        -- corrected or only retyped. `CaretIndex` counts from zero.
        caret = tonumber(str(p.CaretIndex)),
        selLen = tonumber(str(p.SelectionLength)),
        -- Larian's own verdict on what has been typed, on the boxes that have a `Mask`.
        valid = p.InputIsValid,
    }
end

--- What a field is holding, said the way a listener needs it.
---
--- Split out of `fieldLine` because it is the half that is true wherever the box is: with the
--- cursor in it, with the cursor merely near it, and on a page that never focuses it at all.
function M.fieldValue(f, node)
    local parts = {}
    if f.kind == "password" then
        -- Whether, never what. A screen reader speaks aloud, often into a room.
        parts[#parts + 1] = T"password box"
        parts[#parts + 1] = f.empty and T"empty" or T"filled in"
        return parts
    end
    if f.kind == "check" or f.kind == "radio" then
        parts[#parts + 1] = T"checkbox"
        parts[#parts + 1] = (f.checked == true) and T"on" or T"off"
        return parts
    end

    parts[#parts + 1] = T"text box"
    if f.empty then
        -- What the box is asking for, when it is empty and the game has said. Better than
        -- "empty" alone, which answers a question nobody asked.
        local hint = (node ~= nil) and fieldHint(node, nil) or nil
        parts[#parts + 1] = (hint ~= nil) and (T"empty, " .. hint) or T"empty"
    else
        parts[#parts + 1] = f.trimmed
    end
    -- A box that cannot be typed into at all. The origin characters are the case: their name
    -- is fixed, and a player pressing A at it and hearing nothing has no way to know whether
    -- the game refused or the layer went quiet.
    if not f.enabled or f.readOnly then parts[#parts + 1] = T"cannot be changed" end
    return parts
end

--- One field of a form, or nil when the focus is not on one.
function M.fieldLine(widgetNode, focused, fp, screen)
    fp = fp or props(focused)
    local f = M.fieldFacts(focused, fp)
    if f == nil then return nil end

    local parts = {}

    -- A checkbox carries its own words; an edit box has none and takes them from its label.
    local label = nil
    if f.kind == "check" or f.kind == "radio" then
        label = A.collectText(focused, 20, 6)[1]
    else
        label = fieldLabel(widgetNode, f.name, focused, f.trimmed, screen)
    end
    if label ~= nil and A.looksLikeText(label) then parts[#parts + 1] = label end

    for _, s in ipairs(M.fieldValue(f, focused)) do parts[#parts + 1] = s end

    local names = formFields(widgetNode, screen)
    if #names > 1 then
        for i = 1, #names do
            if names[i] == f.name then
                parts[#parts + 1] = i .. T" of " .. #names
                break
            end
        end
    end

    -- Said once per screen. On a form the game takes typed characters straight into the field,
    -- and a player who has been told for hours that the keyboard belongs to the layer has no
    -- reason to assume it.
    if (f.kind == "text" or f.kind == "password") and M.formSaidTyping ~= screen
       and f.enabled and not f.readOnly then
        M.formSaidTyping = screen
        local how = T"type with the keyboard"
        if f.mask ~= nil and FIELD_MASK[f.mask] ~= nil then
            how = how .. ", " .. FIELD_MASK[f.mask]
        end
        if f.maxLength ~= nil then
            how = how .. ", " .. M.plural(f.maxLength, "character") .. T" at most"
        end
        parts[#parts + 1] = how
    end

    return table.concat(parts, ", ")
end

-- Hearing what you typed --------------------------------------------------------------
--
-- A field is the one control in this game whose value changes while the cursor stands still,
-- one character at a time, and the whole of using it is hearing each one land. The reader
-- polls at 5 Hz and follows the *focus*; neither is enough here, so typing gets its own pass.
--
-- **The echo is a diff, not a keystroke.** Reading the key that was pressed would be the
-- obvious route - `Ext.Events.KeyInput` is already subscribed - and it is wrong on this
-- machine and most others: the event carries an SDL scancode, and a scancode is a position on
-- the keyboard rather than a letter. On the German layout the player is testing with, the key
-- SDL calls `Z` types a y, `Y` types a z, and the whole right-hand side of the alphabet row
-- types characters SDL has no name for at all. What actually went in is what the box now says
-- it holds, so the echo compares the text against the text of the last pass and speaks the
-- difference. That is layout-proof, dead-key-proof and paste-proof, and it costs one property
-- read per pass.
--
-- The difference is taken from both ends. Comparing only the front handles typing and
-- backspacing at the end of a line, and says the whole name again for an edit in the middle -
-- which is what the first build did, and it makes fixing a typo unbearable. Trimming the
-- common head *and* the common tail names exactly the characters that changed, wherever in
-- the string they were, and does it without a caret - which is fortunate, because whether this
-- binding exposes one is not yet known (`probes/probe-input.lua` is the measurement).

M.edit = nil                -- { key, text } for the field the cursor is in
M.EDIT_EVERY = 3            -- ticks between echo passes: 20 Hz, well ahead of any typist

--- Back off to the start of a UTF-8 character, so a diff never splits one in half.
---
--- Not a nicety. Every language this layer speaks has characters outside ASCII, the German
--- test keyboard puts three of them on the home row, and half of a two-byte character handed
--- to the speech bridge is not a quiet failure - it is a broken file write.
local function utf8Back(s, i)
    while i > 0 do
        local b = s:byte(i + 1)
        if b == nil or b < 0x80 or b >= 0xC0 then return i end
        i = i - 1
    end
    return 0
end

--- What changed between two states of a field, as a sentence.
function M.editEcho(was, now)
    if now == "" then return T"empty" end

    local head, n = 0, math.min(#was, #now)
    while head < n and was:byte(head + 1) == now:byte(head + 1) do head = head + 1 end
    head = utf8Back(now, head)

    local tail, m = 0, math.min(#was, #now) - head
    while tail < m and was:byte(#was - tail) == now:byte(#now - tail) do tail = tail + 1 end
    -- The tail is counted from the end, so the boundary to respect is the one in front of it.
    while tail > 0 do
        local b = now:byte(#now - tail + 1)
        if b == nil or b < 0x80 or b >= 0xC0 then break end
        tail = tail - 1
    end

    local added = now:sub(head + 1, #now - tail)
    local gone  = was:sub(head + 1, #was - tail)

    if gone == "" and added ~= "" then return added end
    if added == "" and gone ~= "" then return T"deleted " .. gone end
    -- Both, which is a replacement - a selection typed over, or a paste. Neither half alone
    -- is the truth, so the field is read as it now stands.
    return now
end

--- Where the caret has landed, said the way a screen reader says it.
---
--- The character in front of the caret, because that is the one every editing key is about:
--- Backspace removes what is behind it, Delete removes this one, and a typed letter goes
--- before it. At the end of the line there is no such character, and "end" is a better answer
--- than silence - silence is indistinguishable from a key that never arrived, which is the
--- failure this layer meets more than any other.
---
--- Counted in characters and not in bytes. `CaretIndex` is a character offset, and on a
--- keyboard with umlauts on the home row a byte offset would name the wrong letter within
--- three keystrokes.
function M.caretEcho(text, caret, was)
    if type(text) ~= "string" or text == "" then return T"empty" end
    local n = tonumber(soft(function() return utf8.len(text) end))
    if n == nil then return text end
    if caret >= n then return T"end" end
    if caret <= 0 and was ~= nil and was > caret then
        -- Arriving at the very front is worth saying as well as reading the first character:
        -- "start, f" answers "have I gone as far as I can" in the same breath.
        local first = soft(function()
            return text:sub(utf8.offset(text, 1), (utf8.offset(text, 2) or 0) - 1)
        end)
        return (first ~= nil) and (T"start" .. ", " .. first) or T"start"
    end
    local ch = soft(function()
        local from = utf8.offset(text, caret + 1)
        local to = utf8.offset(text, caret + 2)
        if from == nil then return nil end
        return text:sub(from, (to ~= nil) and (to - 1) or #text)
    end)
    if ch == nil or ch == "" then return T"end" end
    if ch == " " then return T"space" end
    return ch
end

--- The field the cursor is in, cheaply, or nil.
---
--- Deliberately not the reader's own pass: this runs four times as often, so it pays for
--- `findWidgets` (about fifteen nodes) and two property reads and nothing else. Re-found
--- every time rather than kept, because a node handle does not survive to the next tick
--- (§9 rule 1).
--- The pad button pressed most recently, from the log the button handler already keeps.
local function lastButton()
    for i = #M.log, 1, -1 do
        local e = M.log[i]
        if e.pressed == true then return e.button end
    end
    return nil
end

local function focusedField()
    local ws = findWidgets()
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false then
            local node = widgetFocus(w.node)
            if node ~= nil then
                local p = props(node)
                local f = M.fieldFacts(node, p)
                if f == nil then return nil end
                return f, w, p
            end
        end
    end

    -- The other way a box is engaged, because the focus mark is not a promise. Measured
    -- 10.08.2026, twice in one evening on code that did not change between: one session set
    -- `IsFocused` on the naming box the moment A engaged it, and the reader followed the
    -- typing; the next session set it on nothing, ever, while the box took every letter all
    -- the same. Which of the two a session will be is decided somewhere in the game and
    -- nothing observable from here says where.
    --
    -- So on the pages known to hold one box and no cursor, the box is found by what it is
    -- (`findField`) rather than by a mark it may not carry, and "engaged" is read from the
    -- pad instead: A is the button that enters the box on these pages and B the one that
    -- leaves it, so the last button pressed says which side of that door the player is on.
    if M.ccStep ~= nil and M.CC_WHOLE_PAGE[M.ccStep] and lastButton() == "A" then
        for i = #ws, 1, -1 do
            local w = ws[i]
            if w.visible ~= false and M.LEVELUP_SCREENS[str(w.name)] then
                local node = M.findField(w.node)
                if node ~= nil then
                    local p = props(node)
                    local f = M.fieldFacts(node, p)
                    if f ~= nil then return f, w, p end
                end
                break
            end
        end
    end
    return nil
end

--- The first text field on a page, whether or not anything is focused on it.
---
--- `fieldLine` answers "what is the cursor on"; this answers "is there a box here at all",
--- which is the question a page with no cursor raises. The naming page is the case it was
--- written for - one box that nothing can focus until A is pressed - and the save-name dialog
--- and the generic input message box are built the same way.
---
--- Visible branches only, and the budget is small on purpose: a field the player is meant to
--- type into is never buried, and the pages this runs on are hundreds of nodes, not thousands.
function M.findField(node, cap, maxDepth)
    local found, budget = nil, tonumber(cap) or 800
    local function rec(o, d)
        if o == nil or found ~= nil or budget <= 0 or d > (maxDepth or 20) then return end
        budget = budget - 1
        local p = props(o)
        if p.IsVisible == false then return end
        local cls = select(1, A.splitToString(A.realType(o)))
        if A.NO_TEXT[cls] then return end
        local kind = inputKind(cls)
        if kind == "text" or kind == "password" then found = o return end
        local ch, cn = A.kids(o)
        for i = 1, cn do rec(ch[i], d + 1) end
    end
    rec(node, 0)
    return found
end

--- Is this a box that will take typing? The one test, so that the key handler and the echo
--- can never disagree about whose the keyboard is.
function M.isTyping(f)
    return f ~= nil and (f.kind == "text" or f.kind == "password")
           and f.enabled and not f.readOnly
end

--- Say what has just been typed. Runs between the reader's passes.
function M.editTick()
    local f, w = focusedField()
    if not M.isTyping(f) then
        M.editing = false
        M.edit = nil
        return false
    end
    M.editing = true

    local key = str(w.name) .. "/" .. f.name
    local st = M.edit
    if st == nil or st.key ~= key then
        -- Arriving in a field is the reader's announcement to make, not this one's: it has the
        -- label and the position and this has neither. Take the state as read and stay quiet.
        M.edit = { key = key, text = f.text }
        -- Unless no announcement is coming. A box that holds no focus mark (the fallback in
        -- `focusedField`) is a box the reader's own pass will never land on, so the player
        -- who just pressed A would hear nothing at all - and silence after a press is the
        -- one failure this layer never accepts. Said from here, in the field's own words.
        if f.focused ~= true and f.kind == "text" then
            say(table.concat(M.fieldValue(f, f.node), ", "), true)
        end
        return false
    end
    if f.text ~= st.text then
        local was = st.text
        st.text = f.text
        st.caret = f.caret
        -- A password echoes nothing at all. Not the characters, not their count: a count is a
        -- length, and a length said out loud in a room is worth having.
        if f.kind ~= "text" then return false end
        -- Interrupting, and that is the point. A typist ahead of the voice wants the last
        -- character, not a queue of every one before it read out in order.
        say(M.editEcho(was, f.text), true)
        return true
    end

    -- The text stood still and the caret moved: an arrow key, or Home, or End. What a screen
    -- reader says here is the character the caret has landed in front of, which is the one
    -- about to be deleted by Backspace and the one a replacement would go before.
    if f.caret ~= nil and st.caret ~= nil and f.caret ~= st.caret and f.kind == "text" then
        local was = st.caret
        st.caret = f.caret
        say(M.caretEcho(f.text, f.caret, was), true)
        return true
    end
    st.caret = f.caret
    return false
end

-- Keeping the input scheme ---------------------------------------------------------
--
-- The whole keyboard story rests on the game's control scheme being set to Controller, and
-- the game drops back to Auto whenever the physical pad is unplugged - after which the
-- keyboard cannot navigate, so the setting cannot be reached by keyboard to fix it.
--
-- `GlobalSwitches.ControllerMode` is read-only ("Cannot set property
-- GlobalSwitches::ControllerMode - property is read-only"), unlike the boolean switches
-- next to it, so it cannot simply be written back. What is left is the control the options
-- screen itself binds to: set the selection on that list and the game applies the value
-- through its own binding.

-- The row and the value are found through the game's own localisation handles rather than by
-- their Russian captions, which is what they were until 2026-08-07. On any copy of the game
-- not in Russian the row was simply never found, `setInputScheme` returned "row not found",
-- and the one thing that puts the keyboard back was silently dead - on exactly the copies a
-- first international test would run on.
--
-- Keyed by ASCII because the console input buffer is ANSI and a non-Latin argument arrives as
-- question marks (§9 rule 3).
M.SCHEME_KEYS = { auto = "schemeAuto", keyboard = "schemeKeyboard",
                  controller = "schemeController" }

function M.schemeRow()
    return (Lang ~= nil and Lang.g("inputModeRow")) or "Input Mode"
end

function M.schemeWanted()
    return (Lang ~= nil and Lang.g("schemeController")) or "Controller"
end

function M.scheme(key)
    local want = M.SCHEME_KEYS[key]
    want = (want ~= nil and Lang ~= nil and Lang.g(want)) or M.schemeWanted()
    return M.setInputScheme(want)
end

--- Find a row of the open screen by caption, and the value list inside it.
function M.findRow(caption)
    local a = M.active(10)
    if a == nil then return nil, "no active screen" end
    local found = nil
    walkFrom(a.node, function(o, depth)
        if found ~= nil then return true end
        local p = props(o)
        if p.AlternationIndex == nil or p.IsVisible == false then return end
        local text = readRow(o)
        if text ~= nil and text:find(caption, 1, true) then
            found = { node = o, alt = p.AlternationIndex, text = text, depth = depth }
            return true
        end
    end, 2500)
    if found == nil then return nil, "row not found" end

    -- The control that holds the value, and the options it offers. The combo box is what
    -- carries SelectedIndex; the ListBox inside it only presents the items, and those sit
    -- three levels further down through an ItemsPresenter rather than as direct children -
    -- reading the children of the list itself returned one entry and three blanks.
    local combo, items = nil, {}
    walkFrom(found.node, function(o)
        local cls = select(1, A.splitToString(A.realType(o)))
        if combo == nil and cls:find("ComboBox", 1, true) then combo = o end
        if cls:find("ListBoxItem", 1, true) then
            local cp = props(o)
            local parts = A.collectText(o, 30, 6)
            if parts[1] ~= nil then
                items[#items + 1] = { node = o, text = loca(parts[1]),
                                      selected = cp.IsSelected, index = #items + 1 }
            end
        end
    end, 400)
    found.combo = combo
    found.items = items
    return found
end

--- Put the control scheme back to Controller by driving the options control itself.
---
--- Every write form is tried and recorded rather than assumed: Noesis binds SetProperty on
--- nodes, but whether a dependency property accepts a write - and whether the game's binding
--- notices - is exactly the kind of thing that returns ok and does nothing (§С1).
function M.setInputScheme(wanted)
    wanted = wanted or M.schemeWanted()
    local row, err = M.findRow(M.schemeRow())
    if row == nil then
        _P("[pad] setInputScheme: " .. tostring(err))
        return nil, err
    end

    local out = { row = row.text, alt = row.alt, hasCombo = row.combo ~= nil, items = {},
                  attempts = {} }
    local target = nil
    for i, it in ipairs(row.items) do
        out.items[i] = tostring(it.text) .. (it.selected == true and " *" or "")
        if it.text == wanted then target = it end
    end
    if row.combo == nil or target == nil then
        _P("[pad] setInputScheme: combo=" .. tostring(row.combo ~= nil) ..
           " items=" .. #row.items .. " target=" .. tostring(target ~= nil))
        A.write("scheme_probe", out)
        return nil, "no target"
    end

    out.before = tostring(props(row.combo).SelectedIndex)
    out.targetIndex = target.index
    local forms = {
        { "combo.SelectedIndex", function() row.combo:SetProperty("SelectedIndex", target.index - 1) end },
        { "item.IsSelected", function() target.node:SetProperty("IsSelected", true) end },
        { "combo.SelectedItem", function() row.combo:SetProperty("SelectedItem", target.node) end },
    }
    for _, f in ipairs(forms) do
        local r = try(f[2])
        local idx = soft(function() return props(row.combo).SelectedIndex end)
        local mode = soft(function() return Ext.Utils.GetGlobalSwitches().ControllerMode end)
        out.attempts[f[1]] = { ok = r.ok, err = r.error, selectedIndex = tostring(idx),
                               controllerMode = tostring(mode) }
        _P("[pad] scheme via " .. f[1] .. " ok=" .. tostring(r.ok) ..
           " idx=" .. tostring(idx) .. " mode=" .. tostring(mode) ..
           " err=" .. tostring(r.error))
    end
    A.write("scheme_probe", out)
    return out
end

-- What a control is, said out loud. Larian's class names carry the role, so the type comes
-- for free from ToString() - and for the ones that hold a value, the value is a property.
local KIND = {
    LSComboBox = T"list", LSCheckBox = T"checkbox", LSRadioButton = T"radio button",
    LSSlider = T"slider", LSTextBox = T"text box", LSListBoxItem = nil,
    LSButton = nil, LSMenuButton = nil,
}

local function kindOf(cls)
    for name, word in pairs(KIND) do
        if cls:find(name, 1, true) then return word, name end
    end
    return nil, nil
end

--- What to say about the focused node: its label, what kind of control it is, and its value.
---
--- A focused row often has no text of its own - LoadGame_c announced "ExpanderButton", which
--- is a Name and not a label - because the text lives in the template around it. And a row
--- in Options_c reads as its value alone ("NVIDIA GeForce RTX 3060") with the label sitting
--- one level up, so the parent supplies the missing half.
--- A save-list group header, said as something other than "ExpanderButton".
---
--- The load screen is a list of playthroughs, each an Expander whose header is a toggle
--- button with no text of its own - its caption is the playthrough's name, and that sits on
--- the Expander a few levels up, in the ToString tail rather than in any Text property.
--- Without this the focus lands on a control that announces its own class name, which is
--- the whole of what the screen used to say.
local function expanderText(o, p)
    for i = #M.focusPath, 1, -1 do
        local q = M.focusPath[i]
        local qcls = select(1, A.splitToString(A.realType(q)))
        if qcls:find("Expander", 1, true) then
            local qp = props(q)
            local name = titleUnder(q) or T"Playthrough"
            local state = (qp.IsExpanded == true) and T"expanded" or T"collapsed"

            -- The same control, a different thing entirely. A party member's bag on the
            -- character panel is an Expander with an ExpanderButton header, exactly like a
            -- save-game playthrough - which is how an inventory came to announce itself as
            -- «Гейл, группа сохранений, развёрнуто, 1 из 3». Here the second half of the line
            -- is not what kind of control this is but what the bag holds and what it weighs.
            if M.CHARACTER_PANELS[str(M.lastScreen)] then
                local parts = { name, T"inventory", state }
                local rec = dataBehind(o)
                local who = (type(rec) == "table") and M.characterLine(rec) or nil
                if who ~= nil then parts[#parts + 1] = who end
                return table.concat(parts, ", ")
            end

            -- The journal is built from the same control, and a quest announced as "группа
            -- сохранений" is worse than no wording at all. Here the useful second half is
            -- not what kind of thing this is but what it is asking for.
            local quest = M.bookQuest(name)
            if quest ~= nil then
                local parts = { name, state }
                local task = M.questTask(quest)
                if task ~= nil then parts[#parts + 1] = task end
                return table.concat(parts, ", ")
            end

            -- Position among the groups. The expanders are siblings inside the list's
            -- panel, one ContentPresenter each, so counting them is a single level.
            local where = ""
            local holder = M.focusPath[i - 1]
            local panel = M.focusPath[i - 2]
            if holder ~= nil and panel ~= nil then
                local ch, cn = A.kids(panel)
                local n, idx = 0, nil
                for k = 1, cn do
                    n = n + 1
                    if tostring(ch[k]) == tostring(holder) then idx = n end
                end
                if idx ~= nil and n > 1 then where = ", " .. idx .. T" of " .. n end
            end
            return name .. T", save group, " .. state .. where
        end
    end
    return nil
end

local function focusText(o)
    local p = props(o)
    local cls = select(1, A.splitToString(A.realType(o)))
    local own = select(1, A.describe(o))
    if own == str(p.Name) then own = nil end

    if str(p.Name) == "ExpanderButton" then
        local t = expanderText(o, p)
        if t ~= nil then return t end
    end

    -- No label from the parent. The idea was to pick up the caption of an options row whose
    -- focused half is only the value, but it cannot be told apart from a list this way: the
    -- text walk is capped at 40 nodes, so a menu of eighteen buttons comes back as two or
    -- three strings and reads as a row - which is how every entry ended up announced as
    -- "Продолжить, <the actual item>". A row needs to be identified from the structure
    -- (VisualParent, AlternationIndex), not guessed from how much text a capped walk found,
    -- and that is the next piece of work rather than a heuristic to keep patching.
    local label = nil
    if own == nil then
        local parent = p.Parent
        if parent ~= nil then
            local parts = A.collectText(parent, 40, 5)
            local take = {}
            for i = 1, math.min(#parts, 3) do take[i] = parts[i] end
            own = #take > 0 and table.concat(take, ", ") or nil
        end
    end

    local word = kindOf(cls)
    local value = nil
    if p.IsChecked ~= nil then value = (p.IsChecked == true) and T"on" or T"off"
    elseif type(p.Value) == "number" then value = tostring(math.floor(p.Value + 0.5)) end

    local out = {}
    if label ~= nil then out[#out + 1] = label end
    if own ~= nil then out[#out + 1] = own end
    if value ~= nil then out[#out + 1] = value end
    if word ~= nil then out[#out + 1] = word end
    if #out == 0 then return nil end
    return table.concat(out, ", ")
end
M.focusText = focusText

--- The landmarks of the screen on display, with screens that have none asked only once.
---
--- The walk is bounded but it is not free, and on a screen with no panel of prose - the save
--- list - paying for it on every focus change buys nothing. So the answer "there is nothing
--- of the sort here" is remembered per screen and the walk skipped. The options screen used
--- to be the example given here and is now the opposite one: it has a panel of prose, per
--- row, and skipping the walk on it was what kept the explanations silent.
M.proseScreen = nil
M.proseHere = nil
M.proseWatch = 0
M.lastProse = nil

local function panelMarks(widget)
    if M.proseScreen ~= widget.name then
        M.proseScreen, M.proseHere = widget.name, nil
    end
    if M.proseHere == false then return nil end
    local marks = landmarks(widget.node)
    M.proseHere = (marks.panel ~= nil or marks.appearance ~= nil or marks.preview ~= nil)
    return marks
end

--- Rate-limit by measured cost, not by hope.
---
--- The previous version ran two full walks at 10 Hz and took 50-58 ms per tick against a
--- 16 ms frame; the game did not survive the session. A scan that overruns halves its own
--- rate and says so, so no screen - however heavy - can drag the game down again.
local function throttle(cost)
    M.cost = cost
    if cost > 15000 then
        M.slowScans = M.slowScans + 1
        if M.period < 60 then
            M.period = math.min(60, M.period * 2)
            _P("[pad] scan took " .. math.floor(cost / 1000) .. " ms - backing off to every " ..
               M.period .. " ticks")
        end
    elseif cost < 6000 and M.period > 12 then
        M.period = math.max(12, math.floor(M.period / 2))
    end
end

-- Diagnosis carried by the reader itself.
--
-- The screen widgets are destroyed when the screen closes - Options_c is simply not in the
-- tree a moment later - so its structure can only be captured while the tester is standing
-- on it. Rather than ask for another button press, the reader takes one structural snapshot
-- per screen the first time it sees it. That is what the linear item list has to be built
-- from: which nodes are focusable, how the tabs are marked, and where the row boundaries are.
-- Off by default: it did its job (Options_c gave up the tab strip, the row container and the
-- alternation index that the linear readout is built on) and it is not cheap - one dump of
-- 1439 nodes cost 64 ms and tripped the reader's own throttle. Turn it on deliberately,
-- for a screen not yet understood.
M.autoDump = false
M.dumped = {}
M.focusTrace = {}

local function dumpStructure(widget, forced)
    if not forced and (not M.autoDump or M.dumped[widget.name]) then return end
    M.dumped[widget.name] = true
    local rows = {}
    walkFrom(widget.node, function(o, depth, i)
        local p = props(o)
        local cls, label = A.splitToString(A.realType(o))
        local text = nil
        if A.looksLikeText(p.Text) then text = p.Text
        elseif A.looksLikeText(label) then text = label end
        rows[#rows + 1] = { i = i, depth = depth, class = cls, name = str(p.Name),
                            visible = p.IsVisible, focusable = p.Focusable,
                            focused = p.IsFocused, within = p.IsKeyboardFocusWithin,
                            selected = p.IsSelected, alt = p.AlternationIndex,
                            opacity = p.Opacity, text = text }
    end, 1600)
    _P("[pad] structure of " .. tostring(widget.name) .. ": " .. #rows .. " nodes")
    A.write("struct_" .. tostring(widget.name), { screen = widget.name, count = #rows, rows = rows })
end

--- Dump the structure of whatever is on screen right now, on demand.
---
--- The automatic snapshot fires once per screen name, which is right for a run but useless
--- while iterating on the same screen - and the screen widget is gone the moment the screen
--- closes, so re-entering to get a second look is not free either.
function M.dumpNow(tag)
    local a = M.active(10)
    if a == nil then _P("[pad] dumpNow: no active screen") return nil end
    dumpStructure({ name = (tag and (a.name .. "_" .. tag)) or a.name, node = a.node }, true)
    return a.name
end

--- The chain from the focused node up to the screen, which is what says where the current
--- list begins and which container the tabs live in.
local function ancestry(o, maxUp)
    local out, cur = {}, o
    for _ = 1, maxUp or 14 do
        local p = props(cur)
        local cls = select(1, A.splitToString(A.realType(cur)))
        local ch, cn = A.kids(cur)
        out[#out + 1] = cls .. "/" .. str(p.Name) .. " kids=" .. cn ..
                        (p.AlternationIndex ~= nil and (" alt=" .. tostring(p.AlternationIndex)) or "") ..
                        (p.IsSelected ~= nil and (" sel=" .. tostring(p.IsSelected)) or "")
        if p.Parent == nil then break end
        cur = p.Parent
    end
    return out
end
M.ancestry = ancestry

-- Watching the interface, not the setting.
--
-- What the layer reads is the controller UI - the screens suffixed _c - and the game raises
-- those by itself the moment the pad is touched, which is what the input option's default
-- "Auto" means. So there is nothing to force and nothing to restore: pick up the pad and the
-- layer has something to read, reach for the mouse and it has not. Earlier this watched
-- GlobalSwitches.ControllerMode and demanded 2, which made every ordinary launch look broken
-- - 0 is Auto, and Auto is the normal state of an installed game. The mode is still recorded
-- for the log, never required; tools/set-input-mode.ps1 still pins it to 2, which is useful
-- only for driving the game from outside with a keyboard and no pad in hand.
--
-- Said once per change, never repeated: silence with no explanation reads as a crash, and a
-- line every half-second reads as a broken mod.
M.MODE_CONTROLLER = 2
M.lastMode = nil
M.controllerUi = nil

-- The _c widgets blink out for a moment on ordinary menu transitions - measured on the main
-- menu, where moving the focus between entries produced "no controller screens" followed by
-- "controller screens up" within a second. Announcing the loss immediately turned that into a
-- stutter of "Геймпадный интерфейс выключен / Геймпадный интерфейс". A loss therefore has to
-- hold for a few passes to count; a return is believed at once, because that direction is
-- never wrong and the player is waiting to hear it.
M.uiMisses = 0
M.UI_GRACE = 3

--- Whether the controller interface has ever been seen this session, and whether the player has
--- been told it is missing.
---
--- The layer used to open every session by announcing "нужен геймпад" and then, a second later,
--- "геймпадный интерфейс" - because at startup the menu's `_c` screens are built a beat after
--- the layer is, so the first settled observation is almost always "not up" and the second is
--- "up". Neither is a change the player asked about, and both landed on top of the loading
--- screen's tip, which is the one thing on that screen worth hearing. So the first observation
--- of a session is now silent in both directions.
---
--- The genuine case it used to cover - a machine where the interface never comes up at all,
--- which is the whole layer failing - is answered instead by silence that lasts: a count of
--- passes rather than a transition, said once, and only if the interface has never been up.
M.UI_ALARM = 40
M.uiEverUp = false
M.uiAlarmed = false

--- Every interface loss this boot and, once seeded from disk, the boots before it - the list
--- behind `A11y/inputmode.json`. Built lazily on the first fall; nil until then.
M.lossLog = nil

--- Is there a screen on the tree that the layer can read?
---
--- Cheap on purpose - the widget list straight off ContentRoot, about fifteen nodes, none of
--- them descended into. Returns nil, not false, while there are no widgets at all: that is a
--- loading screen or a client state still being built, and "no controller interface" said
--- there would be an announcement about nothing.
local function controllerUiUp()
    local ws = findWidgets()
    if #ws == 0 then return nil end
    for i = 1, #ws do
        local w = ws[i]
        if w.visible ~= false and type(w.name) == "string" and w.name:sub(-2) == "_c" then
            return true
        end
    end
    return false
end

--- Keep `ControllerAllowKeyboardMouseInput` true, and say so every time that took a write.
---
--- The flag Larian named for keyboard-and-controller coexistence. Whether the game clears it
--- is the open question this instrumentation exists to answer: the counter below resets with
--- every reload, so only the log line is trustworthy across a session of hot pushes. What is
--- no longer open is whether the assert belongs here at all - the 13:00 build of 10.08.2026
--- held it on every keypress and survived character creation; the 14:36 build dropped it and
--- fell to the first arrow key with the device hold watching. Asserted from the key hook
--- (before the game processes the key) and from `watchMode` (for drift between keys).
M.mixedReasserts = 0

local function holdMixedInput()
    local im = soft(Ext.ClientInput.GetInputManager)
    if im == nil then return end
    if soft(function() return im.ControllerAllowKeyboardMouseInput end) ~= true then
        M.mixedReasserts = M.mixedReasserts + 1
        _P("[pad] re-asserted ControllerAllowKeyboardMouseInput (" ..
           M.mixedReasserts .. " since reload, tick " .. tostring(M.ticks) .. ")")
        soft(function() im.ControllerAllowKeyboardMouseInput = true end)
    end
end
-- Reachable from the key handler, which is declared long before this point in the file and
-- is the one place that has to be able to run it.
M.holdMixedInput = holdMixedInput

-- Holding the pad as the device the player is driving with -----------------------------
--
-- The real shape of the problem, found by dumping the input manager on 10.08.2026:
--
--     PerDeviceData   DeviceId 0  ControllerMapping 0   InputPlayerIndex -1    keyboard
--                     DeviceId 1  ControllerMapping 1   InputPlayerIndex -1    mouse
--                     DeviceId 3  ControllerMapping 2   InputPlayerIndex  0    the pad
--     PlayerDevices   { 0, -1, -1, -1 }
--
-- "Auto" is not a setting the game consults. It is that integer: `PlayerDevices[1]` is which
-- device player one is currently driving with, and it read **0** - the keyboard - at a moment
-- when the interface was in mouse mode. Every keystroke rewrites it, the interface follows,
-- and the `_c` widgets are torn down and rebuilt with whatever the player was doing inside
-- them. That is the whole mechanism, and none of the three things tried before this went near
-- it: `GlobalSwitches.ControllerMode` is read-only, the options combo moves the widget and not
-- the setting, and `ControllerAllowKeyboardMouseInput` turns out not to govern it at all.
--
-- The field **is writable and it holds**: measured, 0 to 3, and still 3 a second later. What
-- is not known is whether the game reads it or only writes it - the write was made with the
-- game window in the background, where the game processes no input and repaints nothing, so
-- it proves the write and nothing about the effect. That is the experiment this switch exists
-- to run, and it has to be run by somebody sitting at the game.
--
-- **On, and under test.** Without it every text field in the game is unusable: a keystroke
-- moves the interface, the widgets are rebuilt, and the letter goes nowhere. With it, typing
-- a character's name works. What is not yet settled is whether it also disturbs the pad -
-- a single d-pad press on the voice carousel was seen shuffling through the options and
-- playing their samples, which means the game was genuinely switching, and this is the only
-- thing the layer does that writes into the input manager.
--
-- The layer's own keys survive either way, because they come from the extender's raw hook
-- rather than from the game's binding table, so it can always be switched off:
--
--     Pad.holdPad(false)   -- give the game its device back
--     Pad.holdPad(true)    -- take it again
--     Pad.holdPad()        -- what is it doing
M.padHold = true
M.padWrites = 0
M.padDeviceId = nil

--- The devices, sorted into the pad and the ones that steal it from us.
---
--- `ControllerMapping` is the kind: 0 keyboard, 1 mouse, 2 gamepad, measured off
--- `PerDeviceData` on this machine. `InputPlayerIndex >= 0` means the game has actually given
--- the device to somebody rather than leaving the slot open, which is how a pad that is
--- plugged in is told from one of the ten empty entries the array always carries.
---
--- Re-scanned rather than cached forever. A pad can be unplugged mid-session - it is the
--- thing that goes wrong most often with this layer - and a cached device id would then have
--- the reader writing a dead number into the input manager sixty times a second. Twelve
--- entries every five seconds is nothing.
M.PAD_RESCAN = 300

local function padDevices(im)
    M.padScanAt = (M.padScanAt or 0) + 1
    if M.padKinds ~= nil and M.padScanAt % M.PAD_RESCAN ~= 0 then
        return M.padDeviceId, M.padKinds
    end
    local pad, kinds = nil, {}
    soft(function()
        local pd = im.PerDeviceData
        for i = 1, #pd do
            local d = pd[i]
            local id = tonumber(str(d.DeviceId))
            local map = tonumber(str(d.ControllerMapping))
            local who = tonumber(str(d.InputPlayerIndex))
            if id ~= nil and id ~= 65535 and map ~= nil then
                kinds[id] = map
                if map == 2 and who ~= nil and who >= 0 and pad == nil then pad = id end
            end
        end
    end)
    M.padDeviceId, M.padKinds = pad, kinds
    return pad, kinds
end

--- Put the pad back as player one's device, when a keyboard or a mouse has taken it.
---
--- Deliberately narrow, and each of the three refusals below is a case where writing would be
--- inventing a state rather than restoring one.
-- How long after a keystroke the device may be put back, and how long after any pad traffic
-- it may not be. Half a second either way at 60 fps: the interface flips within a frame or two
-- of the keystroke that caused it, so the window only has to be long enough to catch that, and
-- the quiet period only long enough for the game to finish with a release.
M.PAD_WINDOW = 30
M.PAD_QUIET = 30

local function holdPadDevice()
    if not M.padHold then return end

    -- Never while the pad is in use, and this is the whole of the bug it was written for.
    --
    -- Pressing d-pad right once on the voice carousel set it shuffling through every voice
    -- and playing their samples - the game genuinely switching, not the reader misreading.
    -- `ls:LSRepeatButton` is what that carousel is built from and it fires *while held*, so
    -- what went missing was the release. `PlayerDevices[1]` is which device player one is
    -- driving with, and the game routes an input event through it; rewriting it between the
    -- press and the release is asking the game to look for the end of a press somewhere the
    -- press never started. Everything else was fine because nothing else in this interface
    -- cares whether a button is still down.
    --
    -- So: not while anything is held, and not for half a second after the last pad event of
    -- any kind, because the release is processed a frame or two after it arrives here.
    if next(M.held) ~= nil then return end
    if M.padSeenAt ~= nil and (M.ticks - M.padSeenAt) < M.PAD_QUIET then return end

    -- And only in the window a keystroke opens. A keystroke is the only thing this undoes, so
    -- outside that window there is nothing to undo and no reason to be writing at all - which
    -- also means the pad is never touched during ordinary play.
    if M.padKeyAt == nil or (M.ticks - M.padKeyAt) > M.PAD_WINDOW then return end

    local im = soft(Ext.ClientInput.GetInputManager)
    if im == nil then return end
    local pad, kinds = padDevices(im)
    -- No pad plugged in is not a failure to report on every frame; it is the ordinary state
    -- of a machine with no pad, and the layer already says so through `controllerUiUp`.
    if pad == nil then return end

    -- Somebody else is playing on this machine. Split-screen gives player two a device of
    -- their own, and a reader that reaches into the input manager on a shared game had better
    -- confine itself to the seat it belongs to - especially since the second seat is the one
    -- likely to be holding the pad we would be claiming.
    local other = tonumber(str(soft(function() return im.PlayerDevices[2] end)))
    if other ~= nil and other >= 0 then return end

    local now = tonumber(str(soft(function() return im.PlayerDevices[1] end)))
    if now == nil or now == pad then return end

    -- Only take it back from a keyboard or a mouse, which is the whole of what this is for.
    -- Measured 10.08.2026: the field also spends time at -1, and it did so while the layer
    -- was holding it, three thousand writes in. -1 is not the keyboard having stolen the
    -- interface; it is the game saying player one has no device at all, which it means at the
    -- main menu and through a load. Overwriting that is asserting something nobody asked for,
    -- and it was the layer writing sixty times a second into a field the game had deliberately
    -- cleared. What this fixes is a keystroke moving the interface, so a keystroke - or a
    -- mouse - is the only thing it takes it back from.
    local kind = kinds ~= nil and kinds[now] or nil
    if kind ~= 0 and kind ~= 1 then return end

    M.padWrites = M.padWrites + 1
    soft(function() im.PlayerDevices[1] = pad end)
end
M.holdPadDevice = holdPadDevice

--- Turn the experiment on or off, and say what it has done.
function M.holdPad(on)
    if on ~= nil then
        M.padHold = (on == true)
        M.padDeviceId, M.padKinds, M.padScanAt = nil, nil, nil
        if not M.padHold then
            -- Not put back to the keyboard on the way out. The player is about to touch
            -- something, and whatever they touch is the honest answer to which device they
            -- are driving with - which is exactly what this was overriding.
            _P("[pad] pad hold off after " .. M.padWrites .. " writes")
        else
            local im = soft(Ext.ClientInput.GetInputManager)
            _P("[pad] pad hold on, pad device = " ..
               tostring(im ~= nil and padDevices(im) or nil))
        end
    end
    say(M.padHold and T"Holding the controller" or T"Not holding the controller")
    return M.padHold, M.padWrites, M.padDeviceId
end

local function watchMode()
    holdMixedInput()
    holdPadDevice()

    local up = controllerUiUp()
    if up == nil then return end
    if up then
        M.uiMisses = 0
        M.uiEverUp = true
    else
        M.uiMisses = M.uiMisses + 1
        -- Never up, and it has gone on long enough to be the layer being broken rather than
        -- one screen replacing another. Said once, behind whatever is being read.
        if not M.uiEverUp and not M.uiAlarmed and M.uiMisses >= M.UI_ALARM then
            M.uiAlarmed = true
            _P("[pad] controller interface never came up")
            say(T"The controller interface is not on. Plug in a controller and press a button on it; the input mode can stay on Auto", false)
        end
        if M.uiMisses < M.UI_GRACE then return end
    end
    if up == M.controllerUi then return end
    local was = M.controllerUi
    M.controllerUi = up
    M.lastMode = tonumber(soft(function()
        return Ext.Utils.GetGlobalSwitches().ControllerMode
    end))

    -- The starting state is not news. Only a change from a state that was actually observed
    -- is, and it is said behind what is being read rather than over it: the player is in the
    -- middle of a tip or a line, and this is a note about the layer, not an answer to them.
    if was == nil then
        _P("[pad] controller screens " .. (up and "up" or "not up") ..
           " at start (ControllerMode " .. tostring(M.lastMode) .. ")")
        return
    end

    if not up then
        -- Everything known about the moment it went, written where it can be read from
        -- outside. The spoken line says the interface is gone and nothing about why; the
        -- record answers "why" for whoever reads it later. Two different falls wear this
        -- symptom and the record has to tell them apart, because conflating them is exactly
        -- how the flag assert got deleted once: a keystroke fall (flag and device work to
        -- prevent it; hold state, writes and reasserts are the diagnosis) and a pad that has
        -- vanished - gone to standby, unplugged - where there is nothing to prevent and
        -- `padPresent` false is the whole story.
        local im = soft(Ext.ClientInput.GetInputManager)
        local flag = im ~= nil
                     and soft(function() return im.ControllerAllowKeyboardMouseInput end) or nil
        local pad = im ~= nil and padDevices(im) or nil
        _P("[pad] no controller screens (ControllerMode " .. tostring(M.lastMode) ..
           ", allowKbm " .. tostring(flag) .. ", hold " .. tostring(M.padHold) ..
           ", writes " .. tostring(M.padWrites) .. ", reasserts " .. tostring(M.mixedReasserts) ..
           ", pad " .. tostring(pad) .. ")")
        -- Appended, never overwritten. An evening of play is several boots and several falls,
        -- and a file that keeps only the last one answers for the last flap while the session
        -- it was written to diagnose goes unrecorded - which is what happened on 10.08: five
        -- falls, one record. On the first fall of a boot the list is seeded from what earlier
        -- boots left on disk, so one file carries the whole story. The old single-record shape
        -- parses as a table with no [1] and seeds an empty list, which retires it quietly.
        if M.lossLog == nil then
            local old = soft(Ext.Json.Parse, soft(Ext.IO.LoadFile, A.DIR .. "inputmode.json") or "")
            M.lossLog = (type(old) == "table" and old[1] ~= nil) and old or {}
        end
        M.lossLog[#M.lossLog + 1] = { at = now(), controllerMode = tostring(M.lastMode),
                                      allowKeyboardMouse = tostring(flag),
                                      padHold = M.padHold == true, padWrites = M.padWrites,
                                      reasserts = M.mixedReasserts, padPresent = pad ~= nil,
                                      everUp = M.uiEverUp == true }
        A.write("inputmode", M.lossLog)
        say(T"Controller interface off", false)
    else
        _P("[pad] controller screens up (ControllerMode " .. tostring(M.lastMode) .. ")")
        -- The record of the fall gains its other half: how long the interface stayed down.
        -- `at` and `backAt` are the same monotonic clock, so a reader subtracts; a fall with
        -- no `backAt` is one the session ended inside, which is its own finding.
        if M.lossLog ~= nil then
            local last = M.lossLog[#M.lossLog]
            if last ~= nil and last.backAt == nil then
                last.backAt = now()
                A.write("inputmode", M.lossLog)
            end
        end
        say(T"Controller interface", false)
    end
end

--- The per-tick pass: which widget is up, and where its focus is.
---
--- Deliberately does not collect text. Reading a screen's text is what costs milliseconds,
--- and the text only changes when the screen does - so it is gathered once on arrival and
--- reused, while the tick itself walks the widget list and one focus chain.
local function readerTick()
    drain()
    M.ticks = M.ticks + 1
    if M.ticks % 30 == 0 then watchMode() end

    -- Every frame, and it has to be every frame.
    --
    -- Measured 10.08.2026: the game had taken `PlayerDevices[1]` back twenty-six times in one
    -- character creation, and the layer had put it back all twenty-six - but only from the key
    -- handler, which runs *before* the game processes the key, and from `watchMode`, which runs
    -- twice a second. So the order was: we write the pad, the game processes the letter and
    -- writes the keyboard, and the field stays wrong for up to half a second. Half a second is
    -- ample: the interface tears itself down, rebuilds as mouse-and-keyboard, and the player
    -- hears "Controller interface off" and lands back on the tab page with the letter they
    -- typed gone. The speech log has it twice over, two seconds apart each time.
    --
    -- One array read per frame, and a write only when it differs.
    if M.padHold then soft(M.holdPadDevice) end

    -- Typing gets its own pass, ahead of the gate below and four times as often.
    --
    -- The reader runs at 5 Hz and that is the right rate for a cursor: a press moves it once
    -- and the answer can afford a fifth of a second. Typing is not like that. Characters
    -- arrive faster than five a second from anyone who can touch-type, and at 5 Hz they arrive
    -- in clumps - "nad", "ar" - which is not a name being spelled back, it is noise.
    --
    -- Gated on `M.editing`, which the pass below sets, so this costs one boolean test on every
    -- frame the player is not inside a box - which is all but a handful of frames in a
    -- playthrough. Entering a box is noticed at the reader's own rate; leaving one is noticed
    -- here, which is the way round that matters, because leaving is what hands the keyboard
    -- back to the layer.
    if M.editing and M.ticks % M.EDIT_EVERY == 0 then soft(M.editTick)
    -- Entering a box is normally noticed by the reader's pass on the focused node, which a
    -- session that grants no focus mark never has. On the one-box pages the echo pass itself
    -- checks for engagement at the reader's own rate - cheap, because `focusedField` only
    -- reaches its fallback walk there - and flips `M.editing` on, after which the fast pass
    -- above carries the typing.
    elseif not M.editing and M.ccStep ~= nil and M.CC_WHOLE_PAGE[M.ccStep]
           and M.ticks % M.period == 0 then soft(M.editTick) end

    if M.ticks % M.period ~= 0 then return end

    -- A conversation takes precedence over everything else on screen, and it is read on its
    -- own terms: in a session nothing is focused, so there is no focus to follow.
    local t0 = micros()
    if M.dialogueTick() then throttle(micros() - t0) return end

    -- A fight announces itself: the turn passing and the target cursor are the two things
    -- that cannot be asked for after the fact. The target especially - the player presses
    -- left and right exactly to hear what comes next, so it is checked every pass, while the
    -- turn is checked twice a second.
    -- Silent while a panel is open. These are the world's own announcements - the target
    -- cursor, the world cursor, the turn order - and they went on talking underneath
    -- character creation, which is a screen inside a running session: "Манекен, спутник,
    -- 2 из 2, назад, 1 м" between two rows of the character sheet.
    local nav = _G.Nav
    -- And only while there is a character to have a world around. At the main menu and through
    -- a loading screen there is none, and every tick below is about the played character's
    -- surroundings.
    --
    -- Most of them answer nil on their own and were harmless. questTick is not: it falls back
    -- to the quest store kept on disk, so with no session at all the layer announced the
    -- objective from the last save - "задача, осмотреть руины" - at every launch, over the
    -- loading screen's own tip, before anything had been loaded. Reported 2026-08-08.
    --
    -- ClientControl marks exactly one entity, so asking is a single component query and not a
    -- search; the ticks below ask for it themselves anyway.
    if nav ~= nil and not M.screenUp and soft(function() return nav.me() ~= nil end) then
        -- Did the walk the layer ordered actually get anywhere: arrival, or a stop short of
        -- it. Silence after "иду" is the same to a listener as a layer that has died.
        soft(function() nav.walkTick() end)
        -- And whether "стоп" was obeyed: an order to stand still that queued behind a walk is
        -- indistinguishable, from the inside, from one that worked.
        soft(function() nav.stopTick() end)
        -- The world list, kept true as the player walks through it rather than as of the last
        -- key they pressed. Silent: it rebuilds, it never speaks.
        if M.ticks % 15 == 0 then soft(function() nav.scanTick() end) end
        -- A cycle press that landed where it stood still deserves its answer (see onPad).
        -- Honoured only while the world owns the d-pad - on a context menu, a wheel, an
        -- examine sheet or a box the same keys are the screen's navigation - and only
        -- fresh, so a press remembered from under a screen does not speak after it closes.
        if M.cycleNudge ~= nil then
            local fresh = (M.ticks - M.cycleNudge) <= 2 * M.period
            M.cycleNudge = nil
            if fresh and not M.ctxOpen and M.modalKey == nil
               and M.radialKey == nil and M.lastTip == nil then
                soft(function() nav.targetNudge() end)
            end
        end
        local saidTarget = soft(function() return nav.targetTick() end)
        -- What the game writes under the world cursor, for the same reason: the player is
        -- aiming in order to hear where the aim landed, and the game has already worked out
        -- the verb, the distance and whether the move is even possible.
        --
        -- But never in the same breath as the target. Stepping the d-pad through a fight
        -- rewrites both, and the cursor's version - "Урон:, Атака основной рукой, Недостаточно
        -- движения" - arrived second and overwrote the one that names who is being aimed at.
        -- The speech bridge carries one line per tick (E6), so second means instead of.
        if not saidTarget then soft(function() nav.cursorTick() end) end
        if M.ticks % 30 == 0 then
            -- Before anything that reads the world: a level change invalidates the index, and
            -- an index from the level before is what sends a character through a door they
            -- never opened.
            soft(function() nav.levelWatch() end)
            -- Walking into a named place is what the game puts on screen and the layer never
            -- said. It goes with the level watch because it answers the same question at the
            -- next scale down: not "which region" but "which part of it".
            soft(function() nav.placeTick() end)
            -- And whether the view has drifted off the character, which takes the footsteps
            -- with it. Silent unless it has, and silent altogether where the camera's position
            -- cannot be read.
            soft(function() nav.cameraTick() end)
            soft(function() nav.combatTick() end)
            -- One objective finishing and the next appearing is the one thing in a quest a
            -- blind player cannot notice at all, and it is exactly when the navigator button
            -- starts leading somewhere else.
            soft(function() nav.questTick() end)
        end
    end

    local ws = findWidgets()

    -- A raised tooltip takes the whole pass. It is the one thing on screen the player asked
    -- for by name - Back on the pad - and answering it a beat later, behind a row readout,
    -- would be answering a different question. Only when its text is new: it stays up and
    -- follows the focus, so it would otherwise be repeated every pass.
    --
    -- Through `accessibleTip`, which is the one place that answers this question, and only
    -- for the kind that is news.
    local rows = {}
    local lines, kind = M.accessibleTip(ws, rows)
    if kind ~= "raised" then
        M.lastTip = nil
    else
        local joined = table.concat(lines, ". ")
        if joined ~= "" and joined ~= M.lastTip then
            M.lastTip = joined
            -- The game answered, so the fallback is not needed and must not fire behind it.
            M.tipWait = nil
            _P("[pad] tooltip: " .. joined)
            -- Under the review cursor as well as out loud, the same way the details key
            -- leaves what it read. A tooltip is the longest thing this layer says and the
            -- first hearing of it goes past at speaking speed; PageUp and PageDown are how
            -- the sentence that mattered is found again without pinning it a second time.
            --
            -- The unglued rows and not the spoken sections: a skill tooltip is two sections
            -- and a dozen lines, and a cursor with two positions in it is not a cursor.
            M.lines, M.cursor, M.linesFrom = (#rows > 0) and rows or lines, 0, "details"
            M.linesFocus = M.lastFocus
            say(joined)
            throttle(micros() - t0)
            return
        end
    end

    -- The details button was pressed, the game was given its beat, and it put nothing up.
    -- So the screen has no tooltip for what is under the cursor and the layer answers for
    -- itself - the settings column, the save entry, the mod row, whichever this screen is.
    if M.tipWait ~= nil and now() >= M.tipWait then
        M.tipWait = nil
        soft(function() perform("details") end)
        throttle(micros() - t0)
        return
    end

    -- Saving, when it happens without a screen: F5 and the autosaves. Said behind whatever is
    -- being spoken rather than over it - it is news, not an answer to anything the player just
    -- asked - and only the finish is announced when a start was seen, so a panel that is
    -- already down when the layer starts says nothing.
    local saving = savingNow(ws)
    if saving ~= nil and saving ~= M.saving then
        if saving then
            M.saving = true
            say(T"Saving", false)
        elseif M.saving == true then
            M.saving = false
            say(T"Saved", false)
        end
    end

    -- Somebody talking in the world. Not a pass of its own: a remark does not stop the player
    -- doing what they were doing, so this speaks and lets the rest of the pass run.
    soft(function() return M.subtitleTick(ws) end)

    -- An open book takes the pass whole: while one is up there is nothing else on the screen
    -- and nothing else the buttons do. Ahead of the tutorial and the box only in the sense
    -- that it never competes with them - a book cannot be open at the same time as either.
    if soft(function() return M.bookTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- A tutorial modal takes the pass whole, and takes it before the confirmation box does,
    -- because on the pad it is one: it holds the controls until it is answered with A, and
    -- nothing underneath it can be acted on meanwhile.
    if soft(function() return M.tutorialTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- A roll takes the pass for the plainest reason there is: it is a decision with a number
    -- attached and a button waiting, and everything else on screen at that moment is scenery.
    if soft(function() return M.rollTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- The world context menu takes the pass whole, for the same reason a modal does: it holds
    -- the input until it is answered, and it is a popup rather than a screen, so nothing else in
    -- this pass would ever mention it.
    if soft(function() return M.contextTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- A confirmation box takes the pass whole. It is the one thing on screen that must be
    -- heard before anything else - answering "удалить сохранение?" costs one button - and
    -- neither the focus search below nor M.active would ever reach it: the box holds no
    -- focus and the screen under it keeps one.
    local box = soft(function() return M.messageBox(ws) end)
    if box ~= nil then
        -- Said once the wording has stopped moving.
        --
        -- The box is built over several frames: the runs of the sentence arrive one at a time,
        -- so the key changes on every pass while it fills, and keying on the text alone read the
        -- same question six times over - measured at camp, six utterances for one press of A.
        -- Waiting for two passes that agree costs about a tenth of a second and ends it.
        if box.key ~= M.modalKey then
            if box.key == M.modalSettling then
                M.modalKey = box.key
                M.modalSettling = nil
                M.lines, M.cursor, M.linesFrom = box.lines, 0, "screen"
                _P("[pad] message box: " .. table.concat(box.lines, ". "))
                say(table.concat(box.lines, ". "))
            else
                M.modalSettling = box.key
            end
        end
        throttle(micros() - t0)
        return
    end
    M.modalSettling = nil

    -- The camp panel: how many supplies are in the pot, and what that buys.
    --
    -- Not a pass of its own - the player is moving a cursor over a ring of food and wants to
    -- keep hearing what is under it - so this speaks the state and lets the rest of the pass
    -- run. See M.campTick for why it is worth saying at all.
    soft(function() return M.campTick(ws) end)
    if M.modalKey ~= nil then
        -- The box is gone. Where the player stands has not been said since it went up, and
        -- after an answer to a question about deleting something it is the first thing they
        -- need: forget what was last announced so this pass says it again.
        M.modalKey = nil
        M.saveKey, M.saveGroupKey, M.lastFocus, M.lastScreen = nil, nil, nil, nil
    end

    -- A wheel takes the pass for the same reason a box does: the stick moves a selection that
    -- lives in the control's own SelectedIndex, and the focus - which sits on the page, not
    -- on the slot - has nothing to say about it.
    if soft(function() return M.radialTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- A panel takes the pass for the same reason: its selection moves inside a tree that does
    -- not otherwise change, so nothing below would ever notice.
    if soft(function() return M.slotTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    -- The journal is remembered while it is open, because it is gone the moment it closes and
    -- what it holds is the only answer to "where does the story want me" the game gives.
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.JOURNAL_WIDGETS[str(w.name)] then
            soft(function() M.journalRefresh(w.node, w.name ~= M.lastScreen) end)
            break
        end
    end

    -- Character creation turns whole pages inside one widget, and neither of the reader's two
    -- ways of noticing a change can see it: the widget set does not change, so the tree below
    -- is settled and the pass returns early, and two of the three pages hold no focus, so
    -- there is no focused widget to notice one on either. Asked here, ahead of both - and
    -- ahead of `M.screenUp` being cleared for recalculation, because returning past that
    -- point would hand the keyboard to the world scanner for a pass, on exactly the pass
    -- where the player has just been told a new page is up.
    if soft(function() return M.ccStepTick(ws) end) then
        throttle(micros() - t0)
        return
    end

    local widget, focused = nil, nil
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false then
            local f = widgetFocus(w.node)
            if f ~= nil then widget, focused = w, f break end
        end
    end
    -- Whether a screen is up at all, which is what decides whose the keyboard commands are
    -- this moment (see navMode). Cleared here and confirmed below, after the size of the
    -- focused widget is known: "something reports focus" is not the same claim as "a screen
    -- is open", and getting that wrong the other way would take the world scanner away from
    -- a player standing in a field.
    M.screenUp = false

    -- A panel the player opened owns the pass, and owns it before anything is asked about
    -- focus. Two things had to be true at once for looting to be silent, and this fixes both:
    -- the panel loses the focus race to whatever badge is above it in the stack, and the
    -- no-focus branch below returns early on a settled tree - so a container that stayed open
    -- and unchanged never got another chance to claim the keys. Set here, ahead of both.
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.PANEL_NAMES[str(w.name)] then
            widget, focused = nil, nil
            M.screenUp = true
            break
        end
    end

    -- Character creation keeps the review keys whether or not anything on it holds a focus,
    -- and this line is the whole of a bug the speech log caught on 10.08.2026: standing on
    -- the naming page, PageDown answered "Attrappe, companion, 2 m, 3 of 7". The keys had gone
    -- to the world scanner, because `screenUp` is set from the *focused* widget and that page
    -- focuses nothing - while character creation is a screen inside a running session, so
    -- `nav.me()` answers and `navMode` hands the keyboard to the world. Unlike the panels
    -- above, the widget is not cleared: on the pages that do hold a focus the ordinary reader
    -- is still the right one, and only the claim on the keys is being made here.
    if M.ccUp then M.screenUp = true end

    -- The examine sheet claims the review keys the moment it is up, and for the same reason
    -- as character creation: it is a screen inside a running session, so `nav.me()` answers
    -- and without this PageUp and PageDown walk the field outside while the player is reading
    -- what a thing is. Only the claim is made here - the focus is left alone, because the
    -- ordinary reader following the game down the sheet is exactly what should happen.
    for i = #ws, 1, -1 do
        local w = ws[i]
        if w.visible ~= false and M.EXAMINE_WIDGETS[str(w.name)] then
            M.screenUp = true
            break
        end
    end

    -- Which screens exist and which are up. Cheap, and it is what says whether anything has
    -- happened at all - without it, a screen that keeps no focus would be scanned in full on
    -- every single tick, which is the cost that took the reader down to 1 Hz.
    local sig = ""
    for i = 1, #ws do
        sig = sig .. tostring(ws[i].name) .. (ws[i].visible == false and "0" or "1") .. ","
    end
    local settled = (sig == M.lastWidgetSig)
    M.lastWidgetSig = sig

    -- Only when the set of widgets changed, which is exactly when a card, a roll or a panel has
    -- appeared. On a settled tree this costs nothing at all.
    if not settled then soft(function() M.widgetWatch(ws) end) end

    if widget == nil then
        -- A save screen is read whether or not anything on it holds a focus: its cursor is
        -- the list's own selection and it moves while the tree stands still, so the settled
        -- shortcut below would sit on it. Only for screens already known to be one - the
        -- probe costs two property reads and the answer never changes for a given name.
        for i = #ws, 1, -1 do
            local w = ws[i]
            if w.visible ~= false and M.saveScreens[str(w.name)] == true then
                if soft(function() return M.saveTick(w.node, nil, str(w.name)) end) then
                    flush()
                    throttle(micros() - t0)
                    return
                end
                break
            end
        end

        -- Nothing focused anywhere: name the screen by its content instead, the only way to
        -- read one that keeps no focus at all (Options_c, LoadGame_c). Once.
        if settled then throttle(micros() - t0) return end
        local a = M.active(40)
        throttle(micros() - t0)
        if a == nil then
            -- Transitions pass through a moment where only the badges are up. Waiting a beat
            -- before calling a screen unreadable keeps that from being announced every time
            -- one screen replaces another.
            M.blank = (M.blank or 0) + 1
            if M.blank == 5 and M.lastScreen ~= "<none>" then
                M.lastScreen, M.lastFocus = "<none>", nil
                M.lines, M.cursor, M.linesFrom = {}, 0, "screen"
                -- Nothing to ask about, so the button goes back to the game.
                M.showInfo = false
                _P("[pad] no readable screen")
                say(T"This screen cannot be read")
            end
            return
        end
        M.blank = 0

        -- In a session nothing is focused, so every HUD widget that changes looks like a
        -- new screen: quick-saving announced "Лаэзель, 4 строк" and "Осмотреть, 3 строк",
        -- and walking around does the same continuously. The panels a player actually opens
        -- - inventory, journal, character sheet - are far larger than a badge, so the size
        -- of what is on it separates a screen worth naming from HUD chatter. Out of a
        -- session this does not apply: menus are announced however short they are.
        if M.navMode ~= nil and M.navMode() ~= nil and #a.texts < 8 then
            M.lastScreen = a.name
            return
        end

        if a.name ~= M.lastScreen then
            M.lastScreen, M.lastFocus = a.name, nil
            M.lines, M.cursor, M.linesFrom = M.linesOf(a), 0, "screen"
            M.showInfo = showInfoBound(a.node)
            M.chainMisses = M.chainMisses + 1
            _P("[pad] screen -> " .. tostring(a.name) .. " (" .. a.nodes .. " nodes, " ..
               #a.texts .. " strings, no focus, " .. math.floor(M.cost / 1000) .. " ms)")
            -- No focus to follow here. Say the title, and the once-per-session reminder that
            -- the review cursor is how such a screen gets read at all.
            pend(screenTitle(a) .. ", " .. M.plural(#M.lines, "line"))
            if not M.hintGiven then
                M.hintGiven = true
                pend(T"Review with PageUp and PageDown")
            end
            -- A save screen names where its cursor already is, in the same breath as the
            -- screen: arriving on it and hearing only "Загрузить игру" is arriving nowhere.
            soft(function() M.saveTick(a.node, nil, str(a.name)) end)
            flush()
            -- The screens that keep no focus are exactly the ones whose structure is needed
            -- most, and they never reach the branch below, which is why Options_c went
            -- undumped through a whole pass.
            dumpStructure({ name = a.name, node = a.node })
        end
        return
    end
    M.blank = 0

    if widget.name ~= M.lastScreen then
        M.lastScreen = widget.name
        M.lastFocus = nil
        M.saidCaption = nil
        M.tab, M.lastProse, M.lastSection = nil, nil, nil
        -- One expensive pass per screen, for the review cursor and the title.
        local info = visibleScan(widget.node, M.nodeCap, 80)
        M.lines, M.cursor, M.linesFrom =
            M.linesOf({ name = widget.name, node = widget.node, texts = info.texts }), 0, "screen"
        -- The same measure the no-focus branch uses to tell a screen from a HUD badge, and
        -- taken here for the same reason: a panel a player has opened is many lines, a badge
        -- that happens to claim focus is a handful. Measured once per screen - it is the
        -- expensive scan above - and reused until the screen changes.
        M.screenBig = (#info.texts >= 8)
        M.showInfo = showInfoBound(widget.node)
        _P("[pad] screen -> " .. tostring(widget.name) .. " (" .. info.nodes ..
           " nodes, " .. #info.texts .. " strings, showInfo=" ..
           tostring(M.showInfo) .. ")")
        pend(screenTitle({ name = widget.name, node = widget.node, texts = info.texts }))
        dumpStructure(widget)
    end
    M.screenUp = (M.screenBig == true)

    -- Levelling up is a sequence, not a set of tabs: finishing one selection puts the next in
    -- front of the player with no key pressed. Checked before the focus is read, so the step
    -- leads the row it moved the cursor onto.
    soft(function() return M.levelUpTick(widget) end)

    -- The mod manager is read from its model for the same reason the save list is: the focus
    -- sits on a container, and the rows carry no text of their own worth hearing.
    if M.MOD_SCREENS[str(widget.name)] then
        local said = soft(function() return M.modTick(widget) end)
        throttle(micros() - t0)
        -- Whether it spoke or not, the ordinary reader has nothing to add here: what it would
        -- find is the filter tree and four unlabelled numbers per row.
        if said then flush() end
        return
    end

    -- A save screen is read from its model before anything else on it is considered. The
    -- focus here is a step behind the game - with a campaign expanded it stays on the header
    -- while the cursor is already three saves down the list - so following it would announce
    -- the wrong place, and the rows it points at carry no text to announce anyway.
    if M.saveScreens[str(widget.name)] ~= false then
        local said = soft(function() return M.saveTick(widget.node, focused, str(widget.name)) end)
        throttle(micros() - t0)
        if said then flush() return end
        -- Nothing new about the list. Whether that is the end of it depends on what holds the
        -- focus: a campaign header is the list and was just read from the model, so falling
        -- through would only announce it again as "ExpanderButton". Anything else - a
        -- confirmation box over the screen, the name field of the save dialog - is not part
        -- of the list at all and is exactly what the ordinary reader is for.
        if M.saveScreens[str(widget.name)] == true and M.inSaveList(focused) then
            flush()
            return
        end
    else
        throttle(micros() - t0)
    end

    -- A row in a list announces itself as caption, value and position. The index comes from
    -- the focused node's own AlternationIndex, so nothing has to be searched for; the length
    -- and the tab are counted once and reused until the list actually changes.
    local fp = props(focused)
    local alt = tonumber(fp.AlternationIndex)
    local text
    local dedup, pendingCaption = nil, nil
    local marks = nil
    -- A form field first. It carries no AlternationIndex, so without this it fell through to
    -- the tab branch below and the player heard nothing at all while moving down a column of
    -- boxes they were meant to type into.
    local field = soft(function()
        return M.fieldLine(widget.node, focused, fp, str(widget.name))
    end)
    -- Whether the keyboard belongs to the box this moment, decided here because this is the
    -- pass that already knows what the cursor is on. Two things read it: the fast echo pass at
    -- the top of the tick, and the key handler, which has to hand Home, End and Delete back to
    -- a box that is being typed into and cannot ask the tree anything to find that out.
    do
        local f = soft(function() return M.fieldFacts(focused, fp) end)
        local typing = M.isTyping(f)
        if typing and not M.editing then
            -- Seed the echo with what is already in the box, so arriving in a field with a
            -- name in it does not read the name twice - once as the field and once as a
            -- change that never happened.
            M.edit = { key = str(widget.name) .. "/" .. f.name, text = f.text }
            -- And throw away what was learnt about this field's caption while nothing was
            -- focused on it. `labelBefore` finds the row by walking the branches that claim
            -- keyboard focus, and before the box is focused none of them do - so the walk
            -- falls back to an unpruned search that the naming page is too big for, fails,
            -- and the failure is cached. That is why the box announced itself as "text box,
            -- empty" with no caption even after the caption became findable.
            M.fieldLabels = nil
        end
        M.editing = typing
    end
    if field ~= nil then
        text = field
    elseif alt ~= nil then
        -- Recount only when the list can have changed: a new screen, a bumper (which is how
        -- tabs are switched), or an index that runs past what was counted.
        if M.listScreen ~= widget.name or M.listCount == nil
           or alt + 1 > M.listCount or M.listDirty then
            local count, tab = listInfo(widget.node, focused)
            M.listCount = (count > 0) and count or nil
            M.listScreen, M.listDirty, M.tabDirty = widget.name, false, false
            if tab ~= nil and tab ~= M.tab then
                M.tab = tab
                pend(tab)
            end
        end
        text = readRow(focused)
        if text ~= nil and M.listCount and M.listCount > 1 then
            text = text .. ", " .. (alt + 1) .. T" of " .. M.listCount
        end
    elseif M.tabDirty or widget.name ~= M.tabScreen or M.ticks % 120 == 0 then
        -- The same question for a screen whose focus is not a list row. Character creation is
        -- the case: the focused element is a spinner with no AlternationIndex, so the branch
        -- above never ran and thirteen sections were switched between in silence.
        --
        -- Asked when a bumper has been pressed, when the screen has changed, and on a slow
        -- heartbeat for the tabs the game turns over by itself - never on every pass, since
        -- the walk is ~190 nodes, which is nothing for a keypress and too much for a tick.
        M.tabDirty, M.tabScreen = false, widget.name
        marks = landmarks(widget.node)
        local t = M.tabState(widget.node, marks)
        if t ~= nil and t.name ~= M.tab then
            M.tab = t.name
            pend(t.name .. ", " .. t.index .. T" of " .. t.count)
            -- The column under the tab is a different one now, so its first control has to
            -- be said again even if it happens to read the same as the last tab's.
            M.lastFocus, M.lastProse = nil, nil
        end
    end
    -- Controls whose own text is not the whole story: a save group's header does carry the
    -- playthrough name, but not that it is a group, whether it is open, or which of them it
    -- is. Those come from the row it sits in, so the focused path is walked first.
    if text == nil and str(fp.Name) == "ExpanderButton" then focusChain(widget.node) end

    -- A setting whose value is a picture of a bar. Ahead of both walks below, because neither
    -- can win here: the first wants two strings out of the subtree and this row has one, and
    -- the second then takes the row's own caption for a value and borrows "ListBox" from the
    -- container above it for a caption. See `sliderPercent` for what the record carries.
    --
    -- The caption is said once, for the same reason the walk below says it once: holding the
    -- arrow moves the value several times a second, and "Reife, 41 percent. Reife, 42
    -- percent." buries the only part that changed. Moving to another setting brings it back.
    if text == nil and str(fp.Name) == "base" then
        local pct = sliderPercent(dataBehind(focused))
        if pct ~= nil then
            local caption = A.collectText(focused, 60, 8)[1]
            local value = tostring(pct) .. T" percent"
            if caption ~= nil and caption ~= M.saidCaption then
                text = caption .. ", " .. value
            else
                text = value
            end
            -- What was read and not what was said, so that dropping the caption is not itself
            -- a change - the same trap the walk below documents.
            dedup = tostring(caption) .. "|" .. value
            pendingCaption = caption
        end
    end

    -- Character creation is a column of spinners: a caption, then a control holding the
    -- current value between two arrows. The focused element is the spinner, so on its own
    -- it reads "1" or "Женщина" - true, and useless. The caption belongs to an ancestor,
    -- and it does not change while the focus stays put, so it is found once per element
    -- and the value is re-read every pass (the arrows change it without moving the focus).
    if text == nil and str(fp.Name) == "base" then
        -- A `base` node is not always a spinner with its caption elsewhere. Plenty of them
        -- already read whole, because both halves are inside: "Интеллект, 10" in the summary,
        -- "Раса, Эльф" and "Лицо, Голова 3" on their carousels, "Атлетика, (×2)" among the
        -- skills. Running the walk below on one of those takes its first word for the value
        -- and then borrows a caption from the row above - which is how standing on Интеллект
        -- in the character sheet came out as "Сила, Интеллект".
        --
        -- Exactly two, and not "two or more". A carousel leaves its unselected options in the
        -- tree, so the body type reads [Тип тела | 1 | 2 | 3 | 4] and the voice reads all
        -- eight voices; those belong to the walk below, which finds the value the game has
        -- selected instead of listing what it could be. Two parts is a caption and a value
        -- and cannot be a menu.
        --
        -- The budget is 60 nodes and 8 levels, and it is load-bearing in both directions.
        -- Raising it to 200/10 - measured - turns "Идентифицирует себя как, Мужчина" into
        -- that plus Женщина and Иное, and "Голос" into all eight. Lowering the reach is what
        -- leaves the ability-bonus pickers on the Способности tab reading "Бонус +1" without
        -- the ability they apply to: their name sits deeper than this.
        -- A carousel names its own selection, and is asked before any walk is attempted.
        --
        -- This is the third answer to the same row. The first read whatever option the walk
        -- reached first and said a different voice every pass; the second pruned to the
        -- selected container and, on the rows whose containers are drawn as bare dashes,
        -- pruned the value away with them - stable and silent, which is not better. Neither
        -- was going to work, because both were reading the *drawing* for something only the
        -- model holds. `chosenOption` asks the list.
        --
        -- Additive: where there is no list behind the node it answers nil and the walk below
        -- runs exactly as it did.
        local chosen, cidx, ccount = M.chosenOption(focused)
        if chosen ~= nil then
            local head = A.collectText(focused, 400, 12, true)[1]
            if head ~= nil and head ~= chosen then
                text = head .. ", " .. chosen
            else
                text = chosen
            end
            -- The position as well, because a carousel gives no other sense of how far along
            -- it is and "Stimme 4" alone does not say whether there are five or fifty.
            if cidx ~= nil and ccount ~= nil and ccount > 1 then
                text = text .. ", " .. (cidx + 1) .. T" of " .. ccount
            end
            dedup = text
        end

        -- The chosen-only walk leads, and this order is the fix for a row that used to read a
        -- different value every pass.
        --
        -- The voice carousel is the case. Its options are not drawn as text at all - the
        -- template renders one dash per voice as a pagination indicator - so the names reach
        -- the reader only as the `ToString` labels of the eight `ListBoxItem`s, and all eight
        -- are in the tree at once. A 60-node walk therefore returned the caption plus
        -- *whichever option it happened to reach first*, and which one that was moved between
        -- passes as the list realised its containers. Standing still on the row, the reader
        -- said "Stimme, Stimme 4", "Stimme, Stimme 7", "Stimme, Stimme 3" - three a second, in
        -- no order, none of them necessarily the voice actually selected. Caught in the speech
        -- log 10.08.2026; the same thing was happening on the identity carousel beside it.
        --
        -- `onlyChosen` does not descend into a `ListBoxItem` whose `IsSelected` is false, and
        -- the paginated carousels key their own dash off exactly that property, so what comes
        -- back is the caption and the option in force. Deterministic, which is the whole
        -- point: a value that changes while nothing is being pressed is not a reading, it is
        -- noise that sounds like one.
        --
        -- The comment two paragraphs down already said `onlyChosen` was what made a deep walk
        -- safe. It was only ever reached as a retry for rows that came back with one string,
        -- so the rows that came back with two - the broken ones - never got it.
        local own = (text == nil) and A.collectText(focused, 400, 12, true) or {}

        -- And the plain walk as the fallback, for a row where pruning the unselected costs
        -- the answer rather than finding it: a deeper reach can drag in a neighbour, and a
        -- row that reads as a clean pair at 60 nodes is a row that was already right.
        if text == nil and #own ~= 2 then
            local plain = A.collectText(focused, 60, 8)
            if #plain == 2 then own = plain end
        end

        if text == nil and #own == 2 then
            text = table.concat(own, ", ")
            -- The name and the value come from the tree because the game has already
            -- translated them there; the record carries the same ability as `Strength` and
            -- the same skill as `Athletics`, which would speak English on a German screen.
            -- So the record is asked only for the facts that have no text of their own.
            local facts = M.rowFacts(dataBehind(focused), abilityPool(widget.node))
            if facts ~= nil then text = text .. ", " .. facts end
            dedup = text
        end
    end
    if text == nil and str(fp.Name) == "base" then
        -- One walk up the focused path: the first ancestor that says anything is the value
        -- (the spinner's own subtree is chrome - a frame, a fill, two arrow buttons - and
        -- the text sits below all of it), and the first one after that which says something
        -- *different* is the caption. Taking "the first ancestor with two strings" instead
        -- reads the row above when a value happens to stand alone.
        --
        -- Recomputed every pass, never cached: a node handle does not survive to the next
        -- tick (§9 rule 1), and the arrows change the value without moving the focus, so a
        -- cached reading would go stale exactly when the player is changing it.
        pathTo(widget.node, focused)
        local value, vi = nil, nil
        for i = #M.focusPath, 1, -1 do
            local parts = A.collectText(M.focusPath[i], 60, 8)
            if parts[1] ~= nil then value, vi = parts[1], i break end
        end

        -- The caption is on the row, and the row has to be told apart from the panel that
        -- holds every row: both are ancestors and both start with a caption, but the panel
        -- starts with the *first* row's. A row is small - a caption and a handful of
        -- options - so the size of what an ancestor says is the discriminator. Without it
        -- the random-character button, which is a row of its own with no caption at all,
        -- borrowed "Тип тела" from the setting above it.
        local caption = nil
        if vi ~= nil then
            for i = vi - 1, math.max(1, vi - 4), -1 do
                local parts = A.collectText(M.focusPath[i], 200, 10)
                if parts[1] ~= nil and parts[1] ~= value then
                    if #parts <= 8 then caption = parts[1] end
                    break
                end
            end
        end
        -- Say the caption once. Moving along a carousel repeats the same row, and
        -- "Играть за существующего персонажа Baldur's Gate 3, Лаэзель" for every character
        -- in the list buries the one word that changed. The caption comes back as soon as
        -- the focus moves to a different setting.
        if value ~= nil then
            if caption ~= nil and caption ~= M.saidCaption then
                text = caption .. ", " .. value
            else
                text = value
            end
            -- What was read, not what was said: suppressing the caption shortens the
            -- utterance, and if that shortened form were the change key then dropping the
            -- caption would itself look like a change and every row would be said twice.
            dedup = tostring(caption) .. "|" .. value
            pendingCaption = caption
            -- And what the thing under the cursor is for, where the row itself carries it.
            -- The racial features are the case: a trait row reads as its bare name and the
            -- sentence explaining it is on the record beside it, so "Feenblut" arrives
            -- without the one fact a player needs to choose a race over another.
            --
            -- After the caption and only on a row that read as a name alone, because a row
            -- that already said a caption and a value said what it had; and shorter than the
            -- 220 the record reader allows, since this one lands on every step down the list
            -- rather than on a key that asked for it.
            local why = recordProse(dataBehind(focused), 160)
            if why ~= nil and why ~= value then text = text .. ". " .. why end
        end
    end
    -- A row of a level-up screen or of the character panel carries no text at all - it is an
    -- icon, a highlight and a focus frame - so everything sayable about it is on the record
    -- the template is bound to. Ahead of focusText, which would otherwise announce the
    -- control's own x:Name ("spellButton", "CellRoot").
    if text == nil and M.RECORD_SCREENS[str(widget.name)] then
        local line, key, section = M.levelUpFocus(widget.node, focused)
        if line ~= nil then
            -- Two empty slots read the same and are not the same slot, so the key carries
            -- the position where the wording does not.
            dedup = key
            -- Turning a tab clears lastFocus, so that the new column names itself even when it
            -- happens to read like the old one. On character creation that had a second effect
            -- nobody wanted: several of its tabs carry the spells a choice already granted, the
            -- game settles the cursor onto one of them a beat after the tab arrives, and a
            -- bumper press came out as the tab and then a spell - two answers to a question
            -- that was only "where am I now". The row is taken as read here and said the moment
            -- the player moves onto it themselves.
            if not M.tabTurned then
                text = line
                -- Crossing from a bag onto the body, or from one party member's bag to another,
                -- is invisible in the rows: a breastplate reads the same in either place. Said
                -- once on the crossing, ahead of the row it landed on.
                if section ~= nil and section ~= M.lastSection then
                    M.lastSection = section
                    pend(section)
                end
            else
                -- Silent, but not unnoticed: the section is where the cursor now is, and
                -- letting it go stale would announce the crossing on the next move instead.
                M.lastSection = section or M.lastSection
            end
        end
    end
    if text == nil then text = focusText(focused) end
    -- Still nothing sayable. Walk the path and try once more - the same ancestry, reached
    -- the other way round. Lazy on purpose: the descent is cheap but not free, and on a
    -- screen whose focus reads fine it is waste.
    if text == nil then
        focusChain(widget.node)
        text = focusText(focused)
    end
    -- On the examine sheet a row can be a damage type whose whole meaning - resistant,
    -- immune, vulnerable, and to which half of the damage - is drawn as an icon beside it.
    -- Added to what the row says rather than replacing it: the type itself is already there
    -- and already in the player's language.
    if text ~= nil and M.EXAMINE_WIDGETS[str(widget.name)] then
        local more = soft(function() return M.examineExtra(focused) end)
        if more ~= nil then text = text .. ", " .. more end
    -- And where the sheet gives the focus nothing to say at all. On an item the game parks the
    -- cursor on the `ItemTooltip` and leaves it there - six presses of down moved it not once -
    -- and that control carries no text at any budget, so following the focus is following
    -- nothing. What the player asked for is in the tooltip block behind it (see
    -- M.examineTooltip), and this is the one screen where reading it unprompted is right:
    -- there is no row coming afterwards to say it instead.
    elseif text == nil and M.EXAMINE_WIDGETS[str(widget.name)] then
        text = soft(function() return M.examineTooltip(widget.node) end)
    end
    local key = str(fp.Name) .. "|" .. tostring(dedup or text)
    if key ~= M.lastFocus then
        M.lastFocus = key
        M.saidCaption = pendingCaption
        if #M.focusTrace < 60 then
            M.focusTrace[#M.focusTrace + 1] = { screen = widget.name, text = text,
                                                chain = ancestry(focused) }
        end
        if text ~= nil then
            -- What pressing A here would do, taken from the screen's own hint bar. The
            -- caption is bound to the thing under the cursor - «Надеть» on a breastplate,
            -- «Выпить» on a potion, «Выбрать» on an empty slot - so it is the answer to "how
            -- do I put this on" said in the same breath as what the thing is.
            --
            -- Only on a focus change, never per pass: the bar is a few hundred nodes.
            if M.CHARACTER_PANELS ~= nil and M.CHARACTER_PANELS[str(widget.name)] then
                local verb = soft(function() return M.acceptHint(widget.node) end)
                if verb ~= nil then text = text .. ", A — " .. verb end
            end
            _P("[pad] focus -> " .. tostring(text) .. " [" .. tostring(widget.name) .. "]")
            pend(text)
            -- The description that belongs to the choice, said with it and only when it is
            -- new. This is the prose the screen is really made of - every origin, race and
            -- class has a paragraph - and it changes with the value, not with the focus, so
            -- moving down the column does not repeat it. It is long on purpose: a player
            -- flipping past a race they know cuts it off by pressing again, which is what
            -- interrupting speech is for.
            local prose = M.selectionProse(marks or panelMarks(widget))
            if prose ~= nil and prose ~= M.lastProse then
                M.lastProse = prose
                pend(prose)
            end
            -- The description is bound separately from the value and can be a frame behind
            -- it. Watch it for a moment after every change, and speak it on its own if it
            -- catches up late - queued, not interrupting, so it falls in after the value
            -- rather than cutting it in half.
            M.proseWatch = 4
        end
    elseif M.proseWatch > 0 then
        M.proseWatch = M.proseWatch - 1
        local prose = M.selectionProse(marks or panelMarks(widget))
        if prose ~= nil and prose ~= M.lastProse then
            M.lastProse, M.proseWatch = prose, 0
            say(prose, false)
        end
    end
    -- A budget moves on a panel the cursor never visits, so it has to be noticed rather than
    -- focused. Queued last, and that ordering is the whole point: the row that changed is the
    -- answer to "what did I just do", and the pot is the answer to "what have I got left".
    -- Said the other way round - which is how it was first built - the number arrives before
    -- the thing it is about and the player has to hold it until the row catches up.
    soft(function() return M.budgetTick(widget) end)
    -- No click of our own: in controller mode the game moves the focus itself and plays its
    -- own move and select sounds (§С4). Ours would double them.
    flush()
end

function M.readerStart(quiet)
    M.readerStop()
    local id = Ext.Events.Tick:Subscribe(readerTick)
    if id == nil then _P("[pad] FAILED: Tick:Subscribe returned nil") return false end
    M.readerId = id
    _G.A11Y_READER = id
    M.lastScreen, M.lastFocus, M.ticks, M.period = nil, nil, 0, 12
    _P("[pad] reader running (" .. tostring(id) .. ")")
    -- Silent on the ordinary path. The bootstrap says "Доступность включена" a tick later and
    -- means the same thing; two lines at startup only meant the first was cut off by the
    -- second, and both landed on the loading screen's tip. Started by hand from the console it
    -- still answers, because then it is the answer to a question somebody just asked.
    if quiet ~= true then say(T"Screen reading on") end
    return true
end

function M.readerStop()
    local id = M.readerId or _G.A11Y_READER
    if id ~= nil then soft(function() Ext.Events.Tick:Unsubscribe(id) end) end
    M.readerId = nil
    _G.A11Y_READER = nil
end

-- diagnosis ---------------------------------------------------------------------------

-- Property names that could carry a highlight. Options_c and LoadGame_c mark no Noesis
-- focus at all, so something else has to be tracking the selected row - and rather than
-- guess which, take everything truthy whose name points that way and let two dumps at two
-- positions say which one moved.
local SELECT_HINTS = { "focus", "select", "highlight", "current", "active", "checked",
                       "ispressed", "mouseover", "hover", "index" }

--- Everything the active screen marks as selected, whatever it calls it.
function M.probeSelection(tag)
    local a = M.active(60, 2000)
    if a == nil then _P("[pad] probeSelection: no active screen") say(T"Nothing to capture") return nil end

    local hits = {}
    walkFrom(a.node, function(o, depth, i)
        local p = props(o)
        if p.IsVisible == false then return end
        for k, v in pairs(p) do
            local lk = tostring(k):lower()
            local interesting = false
            for j = 1, #SELECT_HINTS do
                if lk:find(SELECT_HINTS[j], 1, true) then interesting = true break end
            end
            if interesting and v ~= false and v ~= nil and v ~= 0 and v ~= "" then
                local cls, label = A.splitToString(A.realType(o))
                hits[#hits + 1] = { i = i, depth = depth, class = cls, name = str(p.Name),
                                    prop = tostring(k), value = str(v),
                                    label = label, text = p.Text }
            end
        end
    end, 2000)

    M.probes = M.probes or {}
    M.probes[#M.probes + 1] = { tag = tostring(tag), screen = a.name, count = #hits, hits = hits }
    _P("[pad] probeSelection(" .. tostring(tag) .. ") on " .. tostring(a.name) .. ": " ..
       #hits .. " marks")
    A.write("selection_" .. tostring(a.name) .. "_" .. #M.probes,
            { screen = a.name, tag = tag, index = #M.probes, count = #hits, hits = hits,
              texts = a.texts })
    say(T"Captured, " .. #hits .. T" marks")
    return hits
end

--- Compare two selection probes: whatever moved between them is the highlight.
function M.probeDiff(a, b)
    local x, y = (M.probes or {})[a or 1], (M.probes or {})[b or 2]
    if x == nil or y == nil then _P("[pad] need two probes") return nil end
    local function key(h) return h.class .. "|" .. h.name .. "|" .. h.prop .. "|" .. tostring(h.text) end
    local inX = {}
    for _, h in ipairs(x.hits) do inX[key(h)] = h.value end
    local changed, added = {}, {}
    for _, h in ipairs(y.hits) do
        local k = key(h)
        if inX[k] == nil then added[#added + 1] = k .. " = " .. h.value
        elseif inX[k] ~= h.value then changed[#changed + 1] = k .. ": " .. inX[k] .. " -> " .. h.value end
        inX[k] = nil
    end
    local removed = {}
    for k, v in pairs(inX) do removed[#removed + 1] = k .. " = " .. v end
    table.sort(changed) table.sort(added) table.sort(removed)
    _P("[pad] probeDiff: " .. #changed .. " changed, " .. #added .. " added, " ..
       #removed .. " removed")
    for i = 1, math.min(#added, 20) do _P("   + " .. added[i]) end
    for i = 1, math.min(#changed, 20) do _P("   ~ " .. changed[i]) end
    A.write("selection_diff", { changed = changed, added = added, removed = removed })
    return changed, added, removed
end

--- The shape of the tree down to a few levels, with the weight of each branch.
function M.outline(tag, maxDepth)
    maxDepth = maxDepth or 6
    local rows = {}
    local total = A.walk(function(o, depth, i)
        if depth > maxDepth then return end
        local p = props(o)
        local cls, label = A.splitToString(A.realType(o))
        local rec = { i = i, depth = depth, class = cls, name = str(p.Name),
                      visible = p.IsVisible }
        if A.looksLikeText(label) then rec.label = label end
        if A.looksLikeText(p.Text) then rec.text = p.Text end
        if depth == maxDepth then
            local info = visibleScan(o, 2500, 4)
            rec.subtree = info.nodes
            rec.first = info.texts[1]
        end
        rows[#rows + 1] = rec
    end, 8000)
    _P("[pad] outline(" .. tostring(tag) .. "): " .. #rows .. " rows over " .. total .. " nodes")
    A.write("outline_" .. tostring(tag or "now"),
            { tag = tag, nodes = total, depth = maxDepth, count = #rows, rows = rows })
    return rows
end

--- The screen widgets, with what each one holds.
function M.screens(tag)
    local ws = findWidgets()
    local rows = {}
    for i = 1, #ws do
        local w = ws[i]
        local info = visibleScan(w.node, 1500, 8)
        rows[#rows + 1] = { i = i, name = w.name, visible = w.visible, nodes = info.nodes,
                            focus = info.focus and info.focus.text, texts = info.texts }
        _P("   " .. i .. ". " .. tostring(w.name) .. " vis=" .. tostring(w.visible) ..
           " nodes=" .. info.nodes .. " focus=" .. tostring(info.focus and info.focus.text) ..
           " first=" .. tostring(info.texts[1]))
    end
    A.write("screens_" .. tostring(tag or "now"), { count = #ws, rows = rows })
    return rows
end

--- Every node the tree flags as focused, anywhere - including the stale focus of the screen
--- hidden underneath, which is the trap this whole module exists to avoid.
function M.focusAll(tag)
    local hits = {}
    local total = A.walk(function(o, depth, i)
        local p = props(o)
        if p.IsFocused == true or p.IsKeyboardFocused == true then
            local cls, label = A.splitToString(A.realType(o))
            hits[#hits + 1] = { i = i, depth = depth, class = cls, name = str(p.Name),
                                text = select(1, A.describe(o)),
                                isFocused = p.IsFocused, isKeyboardFocused = p.IsKeyboardFocused,
                                focusWithin = p.IsKeyboardFocusWithin, visible = p.IsVisible }
        end
    end, 6000)
    _P("[pad] focusAll(" .. tostring(tag) .. "): " .. #hits .. " over " .. total .. " nodes")
    A.write("focus_all_" .. tostring(tag or "now"), { nodes = total, count = #hits, hits = hits })
    return hits
end

-- entry points --------------------------------------------------------------------------

function M.start()
    M.padStart()
    M.keysStart()
    M.readerStart(true)
    -- The world half listens for the server's answers - a destination it refused, above all,
    -- which the player has to hear rather than infer from a character that did not move.
    local nav = _G.Nav
    if nav ~= nil and nav.listen ~= nil then soft(nav.listen) end
    return true
end

function M.stop()
    M.readerStop()
    M.keysStop()
    M.padStop()
    _P("[pad] stopped")
end

function M.status()
    local a = M.active(60)
    local out = { reader = tostring(M.readerId), period = M.period,
                  lastScanMs = math.floor(M.cost / 1000), slowScans = M.slowScans,
                  screen = a and a.name, nodes = a and a.nodes,
                  focus = a and a.focus and a.focus.text,
                  lines = a and #a.texts, cursor = M.cursor, review = M.review,
                  tab = M.tab, listCount = M.listCount,
                  chainMisses = M.chainMisses, lastSaid = M.lastSaid,
                  buttonsSeen = M.unknown, texts = a and a.texts,
                  dumped = M.dumped, focusTrace = M.focusTrace }
    A.write("pad_status", out)
    _P("[pad] status: screen=" .. tostring(out.screen) .. " nodes=" .. tostring(out.nodes) ..
       " focus=" .. tostring(out.focus) .. " scan=" .. out.lastScanMs .. " ms period=" ..
       M.period)
    return out
end

_P("[pad] a11y-pad loaded. Pad.start() / Pad.status() / Pad.probeSelection('tag')")
return M
